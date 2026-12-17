// Dual-port HTTP/1.1 + SSE + WebSocket + static-file test server built on `baml.net.TcpListener`.
// Uses the 25ms `CancelToken` retry loop around `accept()` for macOS kqueue reliability.

class _HttpRequest {
    method: string,
    path: string,
    query: string?,
    headers: map<string, string>,
    leftover: uint8array,
}

class _HttpResponse {
    status: int,
    reason: string,
    headers: (string, string)[],
    body: uint8array,

    function empty(status: int, reason: string, headers: (string, string)[] = []) -> _HttpResponse
        throws never
    {
        let body = uint8array.zeroes(0) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        _HttpResponse {
            status: status,
            reason: reason,
            headers: headers,
            body: body,
        }
    }

    function text(
        status: int,
        reason: string,
        content_type: string,
        body: string,
        extra_headers: (string, string)[] = [],
    ) -> _HttpResponse throws never {
        _HttpResponse {
            status: status,
            reason: reason,
            headers: [("Content-Type", content_type), ...extra_headers],
            body: body.to_utf8(),
        }
    }
}

/// Two identical HTTP/SSE/WS/static test servers bound on consecutive ports `port` and `port + 1`
/// to facilitate multi-domain integration tests.
class DualTestServer {
    port: int,
    _listener_primary: baml.net.TcpListener,
    _listener_secondary: baml.net.TcpListener,
    _cancel: baml.spawn.CancelToken,
    _task_primary: baml.future.Future<void, never>,
    _task_secondary: baml.future.Future<void, never>,
    _stopped: bool,

    function start(test_dir: string) -> DualTestServer throws baml.errors.Io {
        let (let primary, let secondary, let port) = _bind_consecutive_ports();
        let cancel = baml.spawn.CancelToken.new();
        let task_primary = spawn with cancel {
            _accept_loop(primary, test_dir, cancel);
        };
        let task_secondary = spawn with cancel {
            _accept_loop(secondary, test_dir, cancel);
        };
        DualTestServer {
            port: port,
            _listener_primary: primary,
            _listener_secondary: secondary,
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
        self._listener_primary.close() catch (_) {
            baml.errors.Io => {},
        };
        self._listener_secondary.close() catch (_) {
            baml.errors.Io => {},
        };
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

function _bind_consecutive_ports() -> (baml.net.TcpListener, baml.net.TcpListener, int)
    throws baml.errors.Io
{
    while (true) {
        let primary = baml.net.TcpListener.bind("127.0.0.1:0");
        let port = _parse_local_port(primary.local_addr());
        let secondary: baml.net.TcpListener? = baml.net.TcpListener.bind(
            `127.0.0.1:${port + 1}`,
        ) catch (_) {
            baml.errors.Io => null,
        };
        if let sec: baml.net.TcpListener = secondary {
            return (primary, sec, port);
        }
        primary.close() catch (_) {
            baml.errors.Io => {},
        };
    }
}

function _accept_with_retry(
    listener: baml.net.TcpListener,
    cancel: baml.spawn.CancelToken,
) -> baml.net.TcpStream? throws never {
    while (!cancel.is_cancelled()) {
        let attempt_cancel = baml.spawn.CancelToken.new();
        let combined = baml.spawn.CancelToken.any([cancel, attempt_cancel]);
        let accept_task = spawn with combined {
            listener.accept() catch (_) {
                baml.errors.Io => null,
            }
        };
        let timer = spawn with attempt_cancel {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(25n));
            attempt_cancel.cancel();
        };
        let stream = await accept_task catch (_) {
            baml.panics.Cancelled => null,
        };
        attempt_cancel.cancel();
        await timer catch (_) {
            baml.panics.Cancelled => {},
        };
        if let s: baml.net.TcpStream = stream {
            return s;
        }
    }
    null
}

function _accept_loop(
    listener: baml.net.TcpListener,
    test_dir: string,
    cancel: baml.spawn.CancelToken,
) -> void throws never {
    while (!cancel.is_cancelled()) {
        let stream = _accept_with_retry(listener, cancel) ?? return;
        let _conn = spawn with baml.spawn.Root.new() {
            _handle_connection(stream, test_dir, cancel);
        };
    }
}

function _handle_connection(
    stream: baml.net.TcpStream,
    test_dir: string,
    cancel: baml.spawn.CancelToken,
) -> void throws never {
    defer {
        stream.close() catch (_) {
            baml.errors.Io => {},
        };
    }
    let req = _read_http_request(stream) catch (_) {
        baml.errors.Io => return,
    };
    let request = req ?? return;

    if (request.path == "/ws") {
        _handle_ws(stream, request);
        return;
    }
    if (request.path == "/sse") {
        _handle_sse(stream, cancel);
        return;
    }

    let response = _route_http(request, test_dir, cancel);
    let head_only = request.method == "HEAD";
    _write_http_response(stream, response, head_only) catch (_) {
        baml.errors.Io => {},
    };
}

function _find_header_end(bytes: uint8array) -> int throws never {
    let limit = bytes.length() - 3;
    let i = 0;
    while (i < limit) {
        if (
            bytes[i] == 0x0D && bytes[i + 1] == 0x0A && bytes[i + 2] == 0x0D && bytes[i + 3] == 0x0A
        ) {
            return i;
        }
        i += 1;
    }
    -1
}

function _read_http_request(stream: baml.net.TcpStream) -> _HttpRequest? throws baml.errors.Io {
    let raw = uint8array.zeroes(0) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let end = -1;
    while (end < 0) {
        let chunk = stream.read(4096) ?? return null;
        raw = raw.concat(chunk);
        end = _find_header_end(raw);
        if (raw.length() > 65536) {
            return null;
        }
    }
    let header_text = string.from_utf8(raw.slice(0, end)) catch (e) {
        baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
    };
    let lines = header_text.split("\r\n");
    let first_line = lines.at(0) ?? return null;
    let parts = first_line.split(" ");
    let method = parts.at(0) ?? return null;
    let target = parts.at(1) ?? return null;
    let (let path, let query) = _split_target(target);
    let headers = _parse_http_headers(lines);
    _HttpRequest {
        method: method,
        path: path,
        query: query,
        headers: headers,
        leftover: raw.slice(end + 4, raw.length()),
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

function _parse_http_headers(lines: string[]) -> map<string, string> throws never {
    let headers: map<string, string> = {};
    let i = 1;
    while (i < lines.length()) {
        let line = lines[i];
        if let colon: int = line.index_of(":") {
            headers.set(
                line.slice(0, colon).trim().to_lower_case(),
                line.slice(colon + 1, line.length()).trim(),
            );
        }
        i += 1;
    }
    headers
}

function _write_http_response(
    stream: baml.net.TcpStream,
    resp: _HttpResponse,
    head_only: bool,
) -> void throws baml.errors.Io {
    let header_lines: string[] = [
        `HTTP/1.1 ${resp.status} ${resp.reason}`,
        `Content-Length: ${resp.body.length()}`,
        "Connection: close",
    ];
    for (let pair in resp.headers) {
        header_lines.push(`${pair.0}: ${pair.1}`);
    }
    let head = `${header_lines.join("\r\n")}\r\n\r\n`;
    stream.write(head);
    if (!head_only && resp.body.length() > 0) {
        stream.write(resp.body);
    }
}

function _route_http(
    req: _HttpRequest,
    test_dir: string,
    cancel: baml.spawn.CancelToken,
) -> _HttpResponse throws never {
    if (req.path == "/test-file") {
        return _download_testfile();
    }
    if (req.path.starts_with("/delay/")) {
        return _delay_handler(
            req.path.slice("/delay/".length(), req.path.length()),
            cancel,
        );
    }
    if (req.path.starts_with("/secret/")) {
        return _secret_handler(
            req.path.slice("/secret/".length(), req.path.length()),
            req.headers,
        );
    }
    if (req.path.starts_with("/redirect-to-port/")) {
        return _redirect_to_port_handler(
            req.path.slice("/redirect-to-port/".length(), req.path.length()),
        );
    }
    _serve_dir(test_dir, req.path, req.query)
}

function _download_testfile() -> _HttpResponse throws never {
    _HttpResponse.text(
        200,
        "OK",
        "application/octet-stream",
        "test file contents",
        extra_headers = [
            ("Content-Disposition", "attachment; filename=\"test-file\""),
        ],
    )
}

function _sleep_cancellable(millis: int, cancel: baml.spawn.CancelToken) -> void throws never {
    let remaining = millis;
    while (remaining > 0 && !cancel.is_cancelled()) {
        let step = if (remaining < 50) { remaining } else { 50 };
        baml.sys.sleep(baml.time.Duration.from_milliseconds(step + 0n));
        remaining -= step;
    }
}

function _delay_handler(millis_raw: string, cancel: baml.spawn.CancelToken) -> _HttpResponse
    throws never
{
    let millis = int.parse(millis_raw) catch (_) {
        baml.errors.ParseError => return _HttpResponse.empty(400, "Bad Request"),
    };
    _sleep_cancellable(millis, cancel);
    _HttpResponse.text(200, "OK", "text/html", "<p>delayed</p>")
}

function _redirect_to_port_handler(rest: string) -> _HttpResponse throws never {
    let slash = rest.index_of("/") ?? return _HttpResponse.empty(400, "Bad Request");
    let port = int.parse(rest.slice(0, slash)) catch (_) {
        baml.errors.ParseError => return _HttpResponse.empty(400, "Bad Request"),
    };
    let path = rest.slice(slash + 1, rest.length());
    _HttpResponse.empty(302, "Found", headers = [
        ("Location", `http://localhost:${port}/${path}`),
    ])
}

function _secret_handler(path: string, headers: map<string, string>) -> _HttpResponse throws never {
    if (headers.get("authorization") != "Bearer bombadil") {
        return _HttpResponse.empty(401, "Unauthorized");
    }
    match (path) {
        "app.js" => _HttpResponse.text(
            200,
            "OK",
            "application/javascript",
            "var el = document.createElement('div'); el.id = 'secret-loaded'; document.body.appendChild(el);",
        ),
        _ => _HttpResponse.empty(404, "Not Found"),
    }
}

function _handle_sse(stream: baml.net.TcpStream, cancel: baml.spawn.CancelToken) -> void
    throws never
{
    let wrote_headers = {
        stream.write(
            "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n",
        );
        true
    } catch (_) {
        baml.errors.Io => false,
    };
    if (!wrote_headers) {
        return;
    }
    while (!cancel.is_cancelled()) {
        _sleep_cancellable(1000, cancel);
        if (cancel.is_cancelled()) {
            return;
        }
        let ok = {
            stream.write("data: hi!\n\n: A message\n\n");
            true
        } catch (_) {
            baml.errors.Io => false,
        };
        if (!ok) {
            return;
        }
    }
}

function _handle_ws(stream: baml.net.TcpStream, req: _HttpRequest) -> void throws never {
    let socket = TestWsSocket.accept_upgrade(stream, req.headers, req.leftover) catch (_) {
        baml.errors.Io => return,
    };
    let greeted = {
        socket.send_text("What's your name?: ");
        true
    } catch (_) {
        baml.errors.Io => false,
    };
    if (!greeted) {
        return;
    }
    while (true) {
        let message: string? = socket.next_text() catch (_) {
            baml.errors.Io => return,
        };
        let text = message ?? return;
        let reply = if (text.starts_with("My name is ")) {
            `Nice to meet you ${text.slice("My name is ".length(), text.length())}`
        } else {
            "Sorry, I did not understand that"
        };
        let sent = {
            socket.send_text(reply);
            true
        } catch (_) {
            baml.errors.Io => false,
        };
        if (!sent) {
            return;
        }
    }
}

function _serve_dir(test_dir: string, raw_path: string, query: string?) -> _HttpResponse
    throws never
{
    let decoded = baml.url.percent_decode(raw_path);
    let segments = decoded.split("/").filter((s) -> { s.length() > 0 });
    if (segments.some((s) -> { s is "." | ".." || s.includes("\\") })) {
        return _HttpResponse.empty(404, "Not Found");
    }
    let rel = segments.join("/");
    let full_path = if (rel) {
        `${test_dir}/${rel}`
    } else {
        test_dir
    };
    let meta = baml.fs.metadata(full_path) catch (_) {
        baml.errors.Io => return _HttpResponse.empty(404, "Not Found"),
    };
    if (meta.is_dir) {
        if (!raw_path.ends_with("/")) {
            let loc = match (query) {
                let q: string => `${raw_path}/?${q}`,
                null => `${raw_path}/`,
            };
            return _HttpResponse.empty(307, "Temporary Redirect", headers = [("Location", loc)]);
        }
        return _serve_file(`${full_path}/index.html`);
    }
    _serve_file(full_path)
}

function _serve_file(path: string) -> _HttpResponse throws never {
    let meta = baml.fs.metadata(path) catch (_) {
        baml.errors.Io => return _HttpResponse.empty(404, "Not Found"),
    };
    if (!meta.is_file) {
        return _HttpResponse.empty(404, "Not Found");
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
        baml.errors.Io | baml.errors.InvalidArgument =>
            return _HttpResponse.empty(500, "Internal Server Error"),
    };
    _HttpResponse {
        status: 200,
        reason: "OK",
        headers: [("Content-Type", _mime_type(path))],
        body: bytes,
    }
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
