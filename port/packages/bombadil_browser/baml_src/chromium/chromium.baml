// Launching and connecting to Chrome / Chromium with CDP remote debugging.
// Uses `baml.sync.Channel<string>.bounded(1)` + `recv_timeout`.
// Port of `lib/bombadil-browser/src/chromium.rs`.

/// Error raised when launching or connecting to Chrome / Chromium fails.
class ChromiumError {
    message: string,

    function new(message: string) -> ChromiumError throws never {
        ChromiumError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Options controlling how a Chromium subprocess is spawned.
class LaunchOptions {
    executable: string,
    headless: bool,
    no_sandbox: bool,
}

class _TempDir {
    path: string,
    _removed: bool,

    function create(prefix: string) -> _TempDir
        throws baml.errors.Io | baml.errors.InvalidArgument
    {
        _TempDir {
            path: baml.fs.make_temp_dir(prefix),
            _removed: false,
        }
    }

    function remove(self) -> void throws never {
        let should_remove = baml.sync.atomic(self, () -> bool {
            if (self._removed) {
                false
            } else {
                self._removed = true;
                true
            }
        });
        if (should_remove) {
            baml.fs.remove_dir_all(self.path) catch_all (_) {
                _ => null,
            };
        }
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.remove();
        }
    }
}

class _ChromiumProcess {
    child: baml.sys.Subprocess,
    user_data_directory: _TempDir,
    crash_dumps_dir: _TempDir,
    _closed: bool,

    function stop(self) -> void throws never {
        let should_stop = baml.sync.atomic(self, () -> bool {
            if (self._closed) {
                false
            } else {
                self._closed = true;
                true
            }
        });
        if (!should_stop) {
            return;
        }
        // Kill the process group if possible, plus the child handle.
        if (baml.sys.platform() != "windows") {
            let pid = self.child.pid();
            if (pid > 0) {
                baml.sys.run("kill", args = ["-9", `-${pid}`]) catch (_) {
                    baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => null,
                };
            }
        }
        let killed = {
            self.child.kill();
            true
        } catch (e) {
            baml.errors.Io => {
                log.error(`failed to kill chromium/chrome process: ${e.message}`);
                false
            },
        };
        if (killed) {
            log.info("killed chromium/chrome process");
        }
        self.child.wait(timeout = baml.time.Duration.from_seconds(5n)) catch (e) {
            baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => {
                log.error(
                    `failed to await killed chromium/chrome process: ${e.to_string()}`,
                );
                null
            },
        };
        self.child.close();
        self.user_data_directory.remove();
        self.crash_dumps_dir.remove();
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.stop();
        }
    }
}

/// A running or connected Chrome / Chromium DevTools endpoint.
class Chromium {
    web_socket_remote_debugger: baml.url.Url,
    /// Whether the browser was launched with the rendering flags that begin
    /// frame control needs. Whether targets actually get it is probed when
    /// they're created.
    begin_frame_control: bool,
    _process: _ChromiumProcess?,

    function connect(remote_debugger: baml.url.Url) -> Chromium throws ChromiumError {
        let ws_url = _web_socket_remote_debugger_get_with_attempts(remote_debugger, 5);
        Chromium {
            web_socket_remote_debugger: ws_url,
            begin_frame_control: false,
            _process: null,
        }
    }

    function launch(launch_options: LaunchOptions) -> Chromium throws ChromiumError {
        let user_data_dir = _TempDir.create("chrome_user_data_") catch (e) {
            baml.errors.Io | baml.errors.InvalidArgument =>
                throw ChromiumError.new(`failed creating chrome user data dir: ${e.to_string()}`),
        };
        log.info(`storing chromium/chrome user data in ${user_data_dir.path}`);

        let crash_dumps_dir = _TempDir.create("chrome_chrash_dumps_") catch (e) {
            baml.errors.Io | baml.errors.InvalidArgument =>
                throw ChromiumError.new(`failed creating chrome crash dumps dir: ${e.to_string()}`),
        };

        let begin_frame_control = is_headless_shell(launch_options.executable);
        let args = _build_launch_args(
            launch_options,
            begin_frame_control,
            user_data_dir.path,
            crash_dumps_dir.path,
        );
        log.info(`spawning: ${launch_options.executable} ${args.join(" ")}`);

        let child = baml.sys.subprocess(
            launch_options.executable,
            args = args,
            stdin = "ignore",
            stdout = "ignore",
            stderr = "pipe",
            detached = true,
        ) catch (e) {
            baml.errors.Io | baml.errors.InvalidArgument =>
                throw ChromiumError.new(`failed spawning chromium: ${e.to_string()}`),
        };

        let proc = _ChromiumProcess {
            child: child,
            user_data_directory: user_data_dir,
            crash_dumps_dir: crash_dumps_dir,
            _closed: false,
        };

        let listening_ch: baml.sync.Channel<string> = baml.sync.Channel.bounded(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let stderr = proc.child.stderr ?? {
            proc.stop();
            throw ChromiumError.new("failed to get stderr from chromium/chrome process");
        };

        let _reader = spawn with baml.spawn.Root.new() {
            defer {
                listening_ch.close();
            }
            let lines = stderr.lines();
            while (true) {
                let next: string | baml.iter.Done = lines.next() catch (_) {
                    baml.errors.Io => break,
                };
                match (next) {
                    baml.iter.Done => break,
                    let line: string => {
                        log.debug(`chromium stderr: ${line}`);
                        if (line.starts_with("DevTools listening on ")) {
                            let url = line.slice("DevTools listening on ".length(), line.length());
                            listening_ch.send(url) catch (e) {
                                baml.sync.ChannelClosed => {
                                    log.error(`failed sending listening signal: ${e.to_string()}`);
                                },
                            };
                        }
                    },
                }
            }
        };

        let raw_url = listening_ch.recv_timeout(baml.time.Duration.from_seconds(30n)) catch (_) {
            baml.errors.Timeout | baml.sync.ChannelClosed => {
                proc.stop();
                throw ChromiumError.new(
                    "timed out while waiting for chrome/chromium to log 'DevTools listening on ...' message",
                );
            },
        };

        let ws_url = baml.url.parse(raw_url.trim()) catch (e) {
            baml.url.Error => {
                proc.stop();
                throw ChromiumError.new(
                    `parsing the DevTools URL chrome/chromium logged: ${e.to_string()}`,
                );
            },
        };

        Chromium {
            web_socket_remote_debugger: ws_url,
            begin_frame_control: begin_frame_control,
            _process: proc,
        }
    }

    /// Terminates any launched Chromium subprocess and removes its temporary directories.
    function close(self) -> void throws never {
        if let proc: _ChromiumProcess = self._process {
            proc.stop();
        }
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.close();
        }
    }
}

function _build_launch_args(
    opts: LaunchOptions,
    begin_frame_control: bool,
    user_data_dir: string,
    crash_dumps_dir: string,
) -> string[] throws never {
    let args: string[] = [];
    if (opts.no_sandbox) {
        args.push("--no-sandbox");
        args.push("--disable-setuid-sandbox");
        args.push("--disable-dev-shm-usage");
    }
    if (opts.headless) {
        args.push("--headless");
    }
    if (begin_frame_control) {
        args.push("--run-all-compositor-stages-before-draw");
        args.push("--disable-new-content-rendering-timeout");
        args.push("--disable-threaded-animation");
        args.push("--disable-threaded-scrolling");
        args.push("--disable-checker-imaging");
    }
    args.push(`--user-data-dir=${user_data_dir}`);
    args.push(`--crash-dumps-dir=${crash_dumps_dir}`);
    // Scroll instantly instead of animating, so scroll actions settle within a single frame.
    args.push("--disable-smooth-scrolling");
    args.push("--enable-logging");
    args.push("--v=1");
    args.push("--no-crashpad");
    args.push("--disable-background-networking");
    args.push("--disable-component-update");
    args.push("--disable-domain-reliability");
    args.push("--no-pings");
    args.push("--disable-crash-reporter");
    args.push("--use-mock-keychain");
    args.push("--disable-background-timer-throttling");
    args.push("--disable-backgrounding-occluded-windows");
    args.push("--disable-renderer-backgrounding");
    args.push("--block-new-web-contents");
    args.push("--remote-debugging-port=0");
    args
}

class _ChromiumVersionResponse {
    browser: string @alias("Browser"),
    protocol_version: string @alias("Protocol-Version"),
    user_agent: string @alias("User-Agent"),
    v8_version: string @alias("V8-Version"),
    webkit_version: string @alias("WebKit-Version"),
    web_socket_remote_debugger: baml.url.Url @alias("webSocketDebuggerUrl"),
}

function _parse_version_response(body: string) -> baml.url.Url throws ChromiumError {
    let parsed = baml.json
        .decode<_ChromiumVersionResponse>(body, naming = baml.json.Naming.Aliased) catch (e) {
            baml.json.ParseError | baml.json.DecodeError =>
                throw ChromiumError.new(`parsing /json/version response: ${e.to_string()}`),
        };
    parsed.web_socket_remote_debugger
}

function _web_socket_remote_debugger_get_with_attempts(
    remote_debugger: baml.url.Url,
    attempts: int,
) -> baml.url.Url throws ChromiumError {
    let n = 1;
    while (n <= attempts) {
        baml.sys.sleep(baml.time.Duration.from_milliseconds((n * 200) + 0n));
        let url: baml.url.Url? = _web_socket_remote_debugger_get(remote_debugger) catch (e) {
            ChromiumError => {
                log.debug(
                    `get web_socket_remote_debugger (${remote_debugger}) attempt ${n} failed: ${e}`,
                );
                null
            },
        };
        if let found: baml.url.Url = url {
            return found;
        }
        n += 1;
    }
    throw ChromiumError.new(
        `failed to get web_socket_remote_debugger URL (${remote_debugger}) after ${attempts} attempts`,
    );
}

function _web_socket_remote_debugger_get(remote_debugger: baml.url.Url) -> baml.url.Url
    throws ChromiumError
{
    if (remote_debugger.path() != "/") {
        baml.sys.panic(
            "remote_debugger url must be an HTTP scheme URL without a path, e.g. http://localhost:9222",
        );
    }
    let version_url = remote_debugger.join("/json/version") catch (e) {
        baml.url.Error => throw ChromiumError.new(e.to_string()),
    };
    let resp = baml.http
        .fetch(version_url, timeout = baml.time.Duration.from_seconds(5n)) catch (e) {
            baml.errors.Io | baml.errors.Timeout => throw ChromiumError.new(e.to_string()),
        };
    let body = resp.text() catch (e) {
        baml.errors.Io | baml.errors.Timeout => throw ChromiumError.new(e.to_string()),
    };
    let ws_url = _parse_version_response(body);
    log.debug(`got /json/version response: ${ws_url}`);
    ws_url
}

// ============================================================================
// Tests
// ============================================================================

testset "chromium" {
    test "parse_version_response_extracts_ws_url" {
        let body = `
            {
                        "Browser": "Chrome/130.0.0.0",
                        "Protocol-Version": "1.3",
                        "User-Agent": "Mozilla/5.0",
                        "V8-Version": "13.0",
                        "WebKit-Version": "537.36",
                        "webSocketDebuggerUrl": "ws://127.0.0.1:9222/devtools/browser/abc-123"
                    }
        `;
        let ws = _parse_version_response(body);
        assert.equal(ws.as_str(), "ws://127.0.0.1:9222/devtools/browser/abc-123")
    }

    test "build_launch_args_includes_headless_shell_flags" {
        let opts = LaunchOptions {
            executable: "/usr/bin/chrome-headless-shell",
            headless: true,
            no_sandbox: true,
        };
        let args = _build_launch_args(opts, true, "/tmp/ud", "/tmp/cd");
        assert.is_true(args.includes("--no-sandbox"));
        assert.is_true(args.includes("--headless"));
        assert.is_true(args.includes("--run-all-compositor-stages-before-draw"));
        assert.is_true(args.includes("--user-data-dir=/tmp/ud"));
        assert.is_true(args.includes("--crash-dumps-dir=/tmp/cd"));
        assert.is_true(args.includes("--remote-debugging-port=0"))
    }

    test "launch_reads_devtools_url_from_stderr_and_cleans_up" {
        let tmp = baml.fs.make_temp_dir("bombadil_fake_chrome_");
        defer {
            baml.fs.remove_dir_all(tmp) catch (_) {
                baml.errors.Io => {},
            };
        }
        let script = `${tmp}/fake-chrome`;
        baml.fs.write(
            script,
            "#!/bin/sh\necho 'DevTools listening on ws://127.0.0.1:43210/devtools/browser/test' >&2\nsleep 30\n",
        );
        baml.fs.chmod(script, 0o755);

        let chrome = Chromium.launch(LaunchOptions {
            executable: script,
            headless: true,
            no_sandbox: false,
        });
        defer {
            chrome.close();
        }
        assert.equal(
            chrome.web_socket_remote_debugger.as_str(),
            "ws://127.0.0.1:43210/devtools/browser/test",
        );
        assert.is_true(!chrome.begin_frame_control)
    }

    test "temp_dir_remove_deletes_directory_idempotently" {
        let dir = _TempDir.create("bombadil_temp_dir_test_");
        let path = dir.path;
        assert.is_true(baml.fs.exists(path));
        dir.remove();
        assert.is_true(!baml.fs.exists(path));
        // Second remove is a no-op.
        dir.remove();
        assert.is_true(!baml.fs.exists(path))
    }
}
