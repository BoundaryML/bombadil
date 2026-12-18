// PTY child process and non-blocking output reader wrapping `pty_ghostty.RawPty`.
// Port of `lib/bombadil-terminal/src/pty.rs`.

/// Result of a PTY output read: a data chunk, a timeout (`PtyEmpty`), or EOF (`PtyEnded`).
type ReadResult = pty_ghostty.PtyReadResult;

type ReadResultChunk = pty_ghostty.PtyChunk;

type ReadResultEmpty = pty_ghostty.PtyEmpty;

type ReadResultEnded = pty_ghostty.PtyEnded;

/// Converts a `pty_ghostty.ProcessExitStatus` into `bombadil_schema.terminal.ProcessExitStatus`.
function _to_schema_exit_status(
    status: pty_ghostty.ProcessExitStatus,
) -> bombadil_schema.terminal.ProcessExitStatus throws never {
    bombadil_schema.terminal.ProcessExitStatus {
        signal: status.signal,
        code: status.code,
    }
}

/// Converts a `baml.time.Duration` to non-negative milliseconds for `RawPty.read_timeout`,
/// rounding any sub-millisecond positive duration up to 1ms so short waits never turn into 0ms.
function _duration_to_timeout_ms(timeout: baml.time.Duration) -> int throws never {
    let nanos = timeout.to_nanoseconds();
    if (nanos <= 0n) {
        return 0;
    }
    let ms = (nanos + 999_999n) / 1_000_000n;
    ms.to_int() catch (e) {
        baml.errors.InvalidArgument => 2_147_483_647,
    }
}

/// Live PTY child process with bounded non-blocking writes and lifecycle controls.
class PtyProcess {
    _raw: pty_ghostty.RawPty?,
    _input_dropped_at: baml.time.Instant?,

    /// Spawns `command` with `args` inside a PTY of `size` (`TERM=xterm-256color`).
    function start(
        size: bombadil_schema.terminal.TerminalSize,
        command: string,
        args: string[],
    ) -> (PtyProcess, PtyOutput) throws bombadil.driver.DriverError {
        let raw = pty_ghostty.RawPty.start(pty_ghostty.PtySpawnConfig {
            command: command,
            args: args,
            rows: size.rows,
            cols: size.columns,
            env: { "TERM": "xterm-256color" },
            cwd: null,
        }) catch (e) {
            let err: pty_ghostty.PtyError => throw bombadil.driver.DriverError.new(err.message),
        };
        (
            PtyProcess {
                _raw: raw,
                _input_dropped_at: null,
            },
            PtyOutput { _raw: raw },
        )
    }

    /// Enqueues raw input bytes for the PTY master without blocking the caller.
    /// Drops bytes and records the timestamp if the input queue is full.
    function write(self, input: uint8array) -> void throws never {
        let raw = self._raw ?? return;
        let queued = raw.write(input) catch (e) {
            let err: pty_ghostty.PtyError => {
                log.warn(`PTY write error: ${err.message}`);
                return;
            },
        };
        if (!queued) {
            self._input_dropped_at = baml.time.Instant.now();
            log.warn(`PTY input queue full, dropped ${input.length()} bytes`);
        }
    }

    /// Timestamp when input was most recently dropped due to a full queue, if ever.
    function last_input_dropped(self) -> baml.time.Instant? throws never {
        self._input_dropped_at
    }

    /// Resizes the PTY window to `size`.
    function resize(self, size: bombadil_schema.terminal.TerminalSize) -> void
        throws bombadil.driver.DriverError
    {
        let raw = self._raw ?? throw bombadil.driver.DriverError.new("pty is not running");
        raw.resize(size.rows, size.columns) catch (e) {
            let err: pty_ghostty.PtyError => throw bombadil.driver.DriverError.new(err.message),
        };
    }

    /// Waits for the child process to exit and closes the PTY handle.
    function wait(self) -> bombadil_schema.terminal.ProcessExitStatus
        throws bombadil.driver.DriverError
    {
        let raw = self._raw ?? throw bombadil.driver.DriverError.new("pty is not running");
        self._raw = null;
        let status = raw.wait() catch (e) {
            let err: pty_ghostty.PtyError => throw bombadil.driver.DriverError.new(err.message),
        };
        _to_schema_exit_status(status)
    }

    /// Terminates and reaps the child process, closing the PTY. Idempotent.
    function kill(self) -> void throws never {
        if let raw: pty_ghostty.RawPty = self._raw {
            self._raw = null;
            raw.kill();
        }
    }

    /// Non-blocking poll for child exit status; returns `null` if still running or already stopped.
    function exit_status(self) -> bombadil_schema.terminal.ProcessExitStatus?
        throws bombadil.driver.DriverError
    {
        let raw = self._raw ?? return null;
        let status = raw.try_wait() catch (e) {
            let err: pty_ghostty.PtyError => throw bombadil.driver.DriverError.new(err.message),
        };
        if let s: pty_ghostty.ProcessExitStatus = status {
            _to_schema_exit_status(s)
        } else {
            null
        }
    }

    /// Finalizer ensuring the child process is killed when dropped.
    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.kill();
        }
    }
}

/// Output stream of a spawned `PtyProcess`.
class PtyOutput {
    _raw: pty_ghostty.RawPty,

    /// Blocks for up to `timeout` waiting for the next output chunk.
    /// Returns `PtyEmpty` only if no chunk arrived in that window, or `PtyEnded` on EOF.
    function read_until(self, timeout: baml.time.Duration) -> ReadResult throws never {
        let timeout_ms = _duration_to_timeout_ms(timeout);
        self._raw.read_timeout(timeout_ms) catch (e) {
            pty_ghostty.PtyError => pty_ghostty.PtyEnded {},
        }
    }
}

testset "pty" {
    test "spawn_reads_output_and_wait_returns_exit_status" {
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 80,
            rows: 24,
        };
        let (let proc, let output) = PtyProcess.start(size, "sh", ["-c", "printf 'hello-pty'"]);
        let collected: string[] = [];
        let deadline = baml.time.Instant.now() + baml.time.Duration.from_seconds(5n);
        while (deadline.elapsed().to_nanoseconds() < 0n) {
            match (output.read_until(baml.time.Duration.from_milliseconds(100n))) {
                let chunk: pty_ghostty.PtyChunk => {
                    let text = string.from_utf8(chunk.data) catch (e) {
                        baml.errors.InvalidArgument => "",
                    };
                    collected.push(text);
                },
                pty_ghostty.PtyEmpty => {},
                pty_ghostty.PtyEnded => break,
            }
        }
        let status = proc.wait();
        assert.equal(status.code, 0);
        assert.equal(status.signal, null);
        assert.contains(collected.join(""), "hello-pty")
    }

    test "write_resize_and_kill" {
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 40,
            rows: 10,
        };
        let (let proc, let output) =
            PtyProcess.start(size, "sh", ["-c", "read line; printf \"GOT:%s\" \"$line\""]);
        defer {
            proc.kill();
        }
        proc.resize(bombadil_schema.terminal.TerminalSize {
            columns: 60,
            rows: 15,
        });
        assert.equal(proc.last_input_dropped(), null);
        proc.write("ping\n".to_utf8());

        let collected: string[] = [];
        let deadline = baml.time.Instant.now() + baml.time.Duration.from_seconds(5n);
        while (deadline.elapsed().to_nanoseconds() < 0n) {
            match (output.read_until(baml.time.Duration.from_milliseconds(100n))) {
                let chunk: pty_ghostty.PtyChunk => {
                    let text = string.from_utf8(chunk.data) catch (e) {
                        baml.errors.InvalidArgument => "",
                    };
                    collected.push(text);
                },
                pty_ghostty.PtyEmpty => {},
                pty_ghostty.PtyEnded => break,
            }
        }
        assert.contains(collected.join(""), "GOT:ping");
        proc.kill();
        assert.equal(proc.exit_status(), null)
    }

    test "duration_to_timeout_ms_rounds_up_sub_ms" {
        assert.equal(
            _duration_to_timeout_ms(baml.time.Duration.from_nanoseconds(0n)),
            0,
        );
        assert.equal(
            _duration_to_timeout_ms(baml.time.Duration.from_nanoseconds(-5n)),
            0,
        );
        assert.equal(
            _duration_to_timeout_ms(baml.time.Duration.from_nanoseconds(1n)),
            1,
        );
        assert.equal(
            _duration_to_timeout_ms(baml.time.Duration.from_milliseconds(25n)),
            25,
        )
    }

    test "start_rejects_empty_command" {
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 80,
            rows: 24,
        };
        let failed = {
            PtyProcess.start(size, "", []);
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        assert.is_true(failed)
    }

    test "exit_status_reports_non_zero_code" {
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 80,
            rows: 24,
        };
        let (let proc, _) = PtyProcess.start(size, "sh", ["-c", "exit 42"]);
        let status = proc.wait();
        assert.equal(status.code, 42);
        assert.equal(status.signal, null)
    }

    test "read_until_returns_empty_on_timeout_then_chunk" {
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 40,
            rows: 10,
        };
        let (let proc, let output) =
            PtyProcess.start(size, "sh", ["-c", "sleep 0.15; printf 'delayed'"]);
        defer {
            proc.kill();
        }
        let first = output.read_until(baml.time.Duration.from_milliseconds(15n));
        assert.is_true(first is pty_ghostty.PtyEmpty);

        let collected: string[] = [];
        let deadline = baml.time.Instant.now() + baml.time.Duration.from_seconds(5n);
        while (deadline.elapsed().to_nanoseconds() < 0n) {
            match (output.read_until(baml.time.Duration.from_milliseconds(100n))) {
                let chunk: pty_ghostty.PtyChunk => {
                    let text = string.from_utf8(chunk.data) catch (e) {
                        baml.errors.InvalidArgument => "",
                    };
                    collected.push(text);
                },
                pty_ghostty.PtyEmpty => {},
                pty_ghostty.PtyEnded => break,
            }
        }
        assert.contains(collected.join(""), "delayed")
    }

    test "resize_and_wait_after_kill_return_error" {
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 40,
            rows: 10,
        };
        let (let proc, _) = PtyProcess.start(size, "sh", ["-c", "sleep 5"]);
        proc.kill();
        let resize_err = {
            proc.resize(size);
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        let wait_err = {
            proc.wait();
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        assert.is_true(resize_err);
        assert.is_true(wait_err)
    }
}
