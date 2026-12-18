// Dual-port HTTP + SSE + WebSocket + static-file test server powered by
// native `baml.http.Server` and `baml.ws.WebSocket`.

/// Two identical HTTP/SSE/WS/static test servers bound on consecutive ports `port` and `port + 1`
/// to facilitate multi-domain integration tests.
class DualTestServer {
    port: int,
    _server_primary: baml.http.Server,
    _server_secondary: baml.http.Server,
    _cancel: baml.spawn.CancelToken,
    _task_primary: baml.future.Future<void, never>,
    _task_secondary: baml.future.Future<void, never>,
    _stopped: bool,

    function start(test_dir: string) -> DualTestServer throws baml.errors.Io {
        let (let primary, let secondary, let port) = _bind_consecutive_ports();
        let cancel = baml.spawn.CancelToken.new();
        let task_primary = spawn with cancel {
            primary.serve(
                (req) -> { _handle_http(req, test_dir, cancel) },
                websocket = (req) -> { _handle_ws_upgrade(req) },
            ) catch (_) {
                baml.errors.Io => {},
            };
        };
        let task_secondary = spawn with cancel {
            secondary.serve(
                (req) -> { _handle_http(req, test_dir, cancel) },
                websocket = (req) -> { _handle_ws_upgrade(req) },
            ) catch (_) {
                baml.errors.Io => {},
            };
        };
        DualTestServer {
            port: port,
            _server_primary: primary,
            _server_secondary: secondary,
            _cancel: cancel,
            _task_primary: task_primary,
            _task_secondary: task_secondary,
            _stopped: false,
        }
    }

    function stop(self) -> void throws never {
        let should_stop = baml.sync.atomic(self, () -> bool {
            if (self._stopped) {
                false
            } else {
                self._stopped = true;
                true
            }
        });
        if (!should_stop) {
            return;
        }
        self._cancel.cancel();
        await self._task_primary catch (_) {
            baml.panics.Cancelled => {},
        };
        await self._task_secondary catch (_) {
            baml.panics.Cancelled => {},
        };
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.stop();
        }
    }
}

function _parse_local_port(addr: string) -> int throws baml.errors.Io {
    let colon = addr.last_index_of(":")
        ?? throw baml.errors.Io {
            message: `missing port in listener address: ${addr}`,
        };
    int.parse(addr.slice(colon + 1, addr.length())) catch (e) {
        baml.errors.ParseError => throw baml.errors.Io {
            message: `invalid port in listener address ${addr}: ${e.message}`,
        },
    }
}

function _bind_consecutive_ports() -> (baml.http.Server, baml.http.Server, int)
    throws baml.errors.Io
{
    while (true) {
        let primary = baml.http.Server.bind("127.0.0.1:0");
        let port = _parse_local_port(primary.addr());
        let secondary: baml.http.Server? = baml.http.Server.bind(
            `127.0.0.1:${port + 1}`,
        ) catch (_) {
            baml.errors.Io => null,
        };
        if let sec: baml.http.Server = secondary {
            return (primary, sec, port);
        }
    }
}

function _split_target(target: string) -> (string, string?) throws never {
    if let q_idx: int = target.index_of("?") {
        (
            target.slice(0, q_idx),
            target.slice(q_idx + 1, target.length()),
        )
    } else {
        (target, null)
    }
}

function _empty_response(status: int, headers: map<string, string> = {}) -> baml.http.Response
    throws never
{
    baml.http.Response.new(status, headers, "".to_utf8())
}

function _text_response(
    status: int,
    content_type: string,
    body: string,
    extra_headers: map<string, string> = {},
) -> baml.http.Response throws never {
    let headers: map<string, string> = { "content-type": content_type };
    for (let k in extra_headers.keys()) {
        headers.set(k, extra_headers[k]);
    }
    baml.http.Response.new(status, headers, body.to_utf8())
}

function _handle_http(
    req: baml.http.ServerRequest,
    test_dir: string,
    cancel: baml.spawn.CancelToken,
) -> baml.http.Response throws never {
    let (let path, let query) = _split_target(req.url);
    if (path == "/sse") {
        return _handle_sse(cancel);
    }
    if (path == "/test-file") {
        return _text_response(
            200,
            "application/octet-stream",
            "test file contents",
            extra_headers = { "content-disposition": "attachment; filename=\"test-file\"" },
        );
    }
    if (path.starts_with("/delay/")) {
        return _delay_handler(path.slice("/delay/".length(), path.length()), cancel);
    }
    if (path.starts_with("/secret/")) {
        return _secret_handler(path.slice("/secret/".length(), path.length()), req.headers);
    }
    if (path.starts_with("/redirect-to-port/")) {
        return _redirect_to_port_handler(path.slice("/redirect-to-port/".length(), path.length()));
    }
    _serve_dir(test_dir, path, query)
}

function _sleep_cancellable(millis: int, cancel: baml.spawn.CancelToken) -> void throws never {
    let remaining = millis;
    while (remaining > 0 && !cancel.is_cancelled()) {
        let step = if (remaining < 50) { remaining } else { 50 };
        baml.sys.sleep(baml.time.Duration.from_milliseconds(step + 0n));
        remaining -= step;
    }
}

function _delay_handler(millis_raw: string, cancel: baml.spawn.CancelToken) -> baml.http.Response
    throws never
{
    let millis = int.parse(millis_raw) catch (_) {
        baml.errors.ParseError => return _empty_response(400),
    };
    _sleep_cancellable(millis, cancel);
    _text_response(200, "text/html", "<p>delayed</p>")
}

function _redirect_to_port_handler(rest: string) -> baml.http.Response throws never {
    let slash = rest.index_of("/") ?? return _empty_response(400);
    let port = int.parse(rest.slice(0, slash)) catch (_) {
        baml.errors.ParseError => return _empty_response(400),
    };
    let path = rest.slice(slash + 1, rest.length());
    _empty_response(302, headers = {
        "location": `http://localhost:${port}/${path}`,
    })
}

function _secret_handler(path: string, headers: map<string, string>) -> baml.http.Response
    throws never
{
    if (headers.get("authorization") != "Bearer bombadil") {
        return _empty_response(401);
    }
    match (path) {
        "app.js" => _text_response(
            200,
            "application/javascript",
            "var el = document.createElement('div'); el.id = 'secret-loaded'; document.body.appendChild(el);",
        ),
        _ => _empty_response(404),
    }
}

function _handle_sse(cancel: baml.spawn.CancelToken) -> baml.http.Response throws never {
    let resp = baml.http.Response.new_streaming(200, {
        "content-type": "text/event-stream",
        "cache-control": "no-cache",
    });
    spawn {
        defer {
            let _ = resp.end() catch (_) {
                baml.errors.Io => null,
            };
        }
        while (!cancel.is_cancelled()) {
            _sleep_cancellable(1000, cancel);
            if (cancel.is_cancelled()) {
                return;
            }
            let ok = {
                let _ = resp.write("data: hi!\n\n: A message\n\n".to_utf8());
                true
            } catch (_) {
                baml.errors.Io => false,
            };
            if (!ok) {
                return;
            }
        }
    };
    resp
}

function _handle_ws_upgrade(req: baml.http.ServerRequest) -> baml.http.Response | baml.http.WsAccept
    throws never
{
    let (let path, _) = _split_target(req.url);
    if (path != "/ws") {
        return _empty_response(404);
    }
    (socket: baml.ws.WebSocket) -> void throws never {
        let greeted = {
            socket.send("What's your name?: ");
            true
        } catch (_) {
            baml.errors.Io => false,
        };
        if (!greeted) {
            return;
        }
        while (true) {
            let frame = socket.next() catch (_) {
                baml.errors.Io => return,
            };
            match (frame) {
                baml.ws.CloseEvent => return,
                let text: string => {
                    let reply = if (text.starts_with("My name is ")) {
                        `Nice to meet you ${text.slice("My name is ".length(), text.length())}`
                    } else {
                        "Sorry, I did not understand that"
                    };
                    let sent = {
                        socket.send(reply);
                        true
                    } catch (_) {
                        baml.errors.Io => false,
                    };
                    if (!sent) {
                        return;
                    }
                },
                uint8array => {},
            }
        }
    }
}

function _serve_dir(test_dir: string, raw_path: string, query: string?) -> baml.http.Response
    throws never
{
    let decoded = baml.url.percent_decode(raw_path);
    let segments = decoded.split("/").filter((s) -> { s.length() > 0 });
    if (segments.some((s) -> { s is "." | ".." || s.includes("\\") })) {
        return _empty_response(404);
    }
    let rel = segments.join("/");
    let full_path = if (rel) {
        `${test_dir}/${rel}`
    } else {
        test_dir
    };
    let meta = baml.fs.metadata(full_path) catch (_) {
        baml.errors.Io => return _empty_response(404),
    };
    if (meta.is_dir) {
        if (!raw_path.ends_with("/")) {
            let loc = match (query) {
                let q: string => `${raw_path}/?${q}`,
                null => `${raw_path}/`,
            };
            return _empty_response(307, headers = { "location": loc });
        }
        return _serve_file(`${full_path}/index.html`);
    }
    _serve_file(full_path)
}

function _serve_file(path: string) -> baml.http.Response throws never {
    let meta = baml.fs.metadata(path) catch (_) {
        baml.errors.Io => return _empty_response(404),
    };
    if (!meta.is_file) {
        return _empty_response(404);
    }
    let bytes = {
        let file = baml.fs.open(path, "r");
        defer {
            file.close() catch (_) {
                baml.errors.Io => {},
            };
        }
        file.bytes()
    } catch (_) {
        baml.errors.Io | baml.errors.InvalidArgument => return _empty_response(500),
    };
    baml.http.Response.new(200, { "content-type": _mime_type(path) }, bytes)
}

function _mime_type(path: string) -> string throws never {
    let lower = path.to_lower_case();
    let dot = lower.last_index_of(".") ?? return "application/octet-stream";
    let ext = lower.slice(dot + 1, lower.length());
    match (ext) {
        "html" | "htm" => "text/html; charset=utf-8",
        "js" | "mjs" => "application/javascript; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "xml" => "application/xml; charset=utf-8",
        "json" | "map" => "application/json; charset=utf-8",
        "txt" => "text/plain; charset=utf-8",
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        _ => "application/octet-stream",
    }
}
