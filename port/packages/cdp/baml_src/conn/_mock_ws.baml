// Test-only mock WebSocket server powered by native `baml.http.Server` and `baml.ws.WebSocket`.

/// Server-side WebSocket wrapper exposing handshake headers and frame helpers for CDP tests.
class _MockWsSocket {
    ws: baml.ws.WebSocket,
    headers: map<string, string>,

    function next(self) -> string | uint8array | baml.ws.CloseEvent throws baml.errors.Io {
        self.ws.next()
    }

    function next_prefix(self, max_bytes: int) -> (string, int) | baml.ws.CloseEvent
        throws baml.errors.Io
    {
        match (self.ws.next()) {
            let s: string => {
                let total = s.to_utf8().length();
                let take = if (s.length() < max_bytes) {
                    s.length()
                } else {
                    max_bytes
                };
                (s.slice(0, take), total)
            },
            let b: uint8array => {
                let total = b.length();
                let take = if (total < max_bytes) {
                    total
                } else {
                    max_bytes
                };
                (b.slice(0, take).to_string(), total)
            },
            let c: baml.ws.CloseEvent => c,
        }
    }

    function send(self, data: string | uint8array) -> void throws baml.errors.Io {
        self.ws.send(data);
    }

    function close(self) -> void throws never {
        self.ws.close(1000, "") catch (_) {
            baml.errors.InvalidArgument => {},
        };
    }
}

class _MockWsServer {
    url: string,
    server: baml.http.Server,
    cancel: baml.spawn.CancelToken,
    script_done: baml.sync.Channel<bool>,
    server_task: baml.future.Future<void, never>,

    function start(script: (ws: _MockWsSocket) -> void throws never) -> Self throws baml.errors.Io {
        let server = baml.http.Server.bind("127.0.0.1:0");
        let url = `ws://${server.addr()}`;
        let cancel = baml.spawn.CancelToken.new();
        let script_done = _bounded_channel<bool>(1);

        let server_task = spawn with cancel {
            server.serve(
                (_req) -> { baml.http.Response.new(404, {}, "".to_utf8()) },
                websocket = (req) -> {
                    let req_headers = req.headers;
                    (ws: baml.ws.WebSocket) -> void throws never {
                        defer {
                            script_done.try_send(true) catch (_) {
                                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
                            };
                            script_done.close();
                        }
                        script(_MockWsSocket {
                            ws: ws,
                            headers: req_headers,
                        });
                    }
                },
            ) catch (_) {
                baml.errors.Io => {},
            };
        };

        _MockWsServer {
            url: url,
            server: server,
            cancel: cancel,
            script_done: script_done,
            server_task: server_task,
        }
    }

    function stop(self) -> void throws never {
        self.script_done.recv_timeout(baml.time.Duration.from_seconds(2)) catch (_) {
            baml.errors.Timeout | baml.sync.ChannelClosed => false,
        };
        self.cancel.cancel();
        await self.server_task catch (_) {
            baml.panics.Cancelled => {},
        };
    }
}
