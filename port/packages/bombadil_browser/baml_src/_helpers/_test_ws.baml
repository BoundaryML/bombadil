// Shared test-only mock CDP WebSocket server helper powered by native
// `baml.http.Server` and `baml.ws.WebSocket`.

/// Server-side WebSocket wrapper for mock CDP tests.
class _TestWsSocket {
    ws: baml.ws.WebSocket,

    /// Reads the next text frame, or returns `null` when closed.
    function next_text(self) -> string? throws baml.errors.Io {
        while (true) {
            match (self.ws.next()) {
                baml.ws.CloseEvent => return null,
                let s: string => return s,
                let b: uint8array => return b.to_string(),
            }
        }
    }

    function send_text(self, text: string) -> void throws baml.errors.Io {
        self.ws.send(text);
    }

    function send_json(self, value: baml.json.json) -> void throws baml.errors.Io {
        let text = baml.json.stringify(value) catch (e) {
            baml.json.SerializationError => baml.sys.panic(e.message),
        };
        self.send_text(text);
    }

    function close(self) -> void throws never {
        self.ws.close(1000, "") catch (_) {
            baml.errors.InvalidArgument => {},
        };
    }
}

/// Reusable mock CDP WebSocket server for tests across `bombadil_browser`.
class _TestWsServer {
    url: string,
    server: baml.http.Server,
    cancel: baml.spawn.CancelToken,
    done: baml.sync.Channel<bool>,
    task: baml.future.Future<void, never>,

    function start(script: (_TestWsSocket) -> void throws never) -> _TestWsServer
        throws baml.errors.Io
    {
        let server = baml.http.Server.bind("127.0.0.1:0");
        let url = `ws://${server.addr()}`;
        let cancel = baml.spawn.CancelToken.new();
        let done = baml.sync.Channel.bounded<bool>(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };

        let task = spawn with cancel {
            server.serve(
                (_req) -> { baml.http.Response.new(404, {}, "".to_utf8()) },
                websocket = (_req) -> {
                    (ws: baml.ws.WebSocket) -> void throws never {
                        defer {
                            done.try_send(true) catch (_) {
                                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
                            };
                            done.close();
                        }
                        script(_TestWsSocket { ws: ws });
                    }
                },
            ) catch (_) {
                baml.errors.Io => {},
            };
        };

        _TestWsServer {
            url: url,
            server: server,
            cancel: cancel,
            done: done,
            task: task,
        }
    }

    function stop(self) -> void throws never {
        self.done.recv_timeout(baml.time.Duration.from_seconds(2n)) catch (_) {
            baml.errors.Timeout | baml.sync.ChannelClosed => false,
        };
        self.cancel.cancel();
        await self.task catch (_) {
            baml.panics.Cancelled => {},
        };
    }
}
