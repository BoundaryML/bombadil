// ============================================================================
// Tests for `root.conn` (unit tests + live WebSocket tests via `baml.http.Server`)
// ============================================================================

class _TestResponse {
    received: bool,
}

class _TestCommand {
    payload: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Test.command"
        }
    }

    implements cdp_types.Command {
        type Response = _TestResponse;
    }
}

class _NumberCommand {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Test.number"
        }
    }

    implements cdp_types.Command {
        type Response = int;
    }
}

class _StringResponse {
    text: string,
}

class _StringCommand {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Test.string"
        }
    }

    implements cdp_types.Command {
        type Response = _StringResponse;
    }
}

class _ConnTestEvent {
    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Test.event"
        }
    }
}

class _MessageEvent {
    text: string,

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Test.message"
        }
    }
}

function _test_command() -> _TestCommand {
    _TestCommand { payload: "small" }
}

function _ws_read_command(ws: _MockWsSocket) -> map<string, baml.json.json> {
    let frame = ws.next() catch (e) {
        baml.errors.Io => baml.sys.panic(`server ws.next failed: ${e.message}`),
    };
    let text = match (frame) {
        let s: string => s,
        _ => baml.sys.panic("expected text command frame on mock server"),
    };
    let parsed = baml.json.parse(text) catch (e) {
        baml.json.ParseError => baml.sys.panic(`server json parse failed: ${e.message}`),
    };
    match (parsed) {
        let obj: map<string, baml.json.json> => obj,
        _ => baml.sys.panic("expected JSON object command on mock server"),
    }
}

function _ws_send_text(ws: _MockWsSocket, text: string) -> void {
    ws.send(text) catch (e) {
        baml.errors.Io => baml.sys.panic(`server ws.send failed: ${e.message}`),
    };
}

function _ws_respond(
    ws: _MockWsSocket,
    command: map<string, baml.json.json>,
    result: baml.json.json,
) -> void {
    let payload: map<string, baml.json.json> = { "id": command.get("id"), "result": result };
    let encoded = baml.json.stringify(payload) catch (e) {
        baml.json.SerializationError => baml.sys.panic(`server stringify failed: ${e.message}`),
    };
    _ws_send_text(ws, encoded);
}

function _ws_drain_until_close(ws: _MockWsSocket) -> void {
    while (true) {
        let frame = ws.next() catch (_) {
            baml.errors.Io => {
                return;
            },
        };
        if (frame is baml.ws.CloseEvent) {
            return;
        }
    }
}

function _repeat_string(chunk: string, count: int) -> string {
    let parts: string[] = [];
    let i = 0;
    while (i < count) {
        parts.push(chunk);
        i += 1;
    }
    parts.join("")
}

function _connect_error_kind(url: string) -> root.error.CdpErrorKind? {
    let conn = Connection.connect(url) catch (e) {
        root.error.CdpError => {
            return e.kind;
        },
    };
    conn.close();
    null
}

testset "conn" {
    test "response_payload_stays_raw_until_typed_wait" {
        let subscribers = root.events.Subscribers.new();
        let reply_ch = _bounded_channel<Reply>(1);
        let id = cdp_types.CallId.new(7);
        let calls = CallsInFlight.new();
        calls.insert(id, reply_ch);

        // This unused number cannot be represented by a JSON float, yet the
        // frame scanner preserves the exact raw payload through the queue.
        let payload = `{ "received": true, "unused": 1e999 }`;
        let text = `{"result":${payload},"id":7}`;
        handle_message(text, calls, subscribers);
        assert.is_true(calls.is_empty());

        let reply = reply_ch.recv();
        let raw_payload = match (reply.outcome) {
            let ok: ReplyOk => ok.payload,
            let err: ReplyErr => baml.sys.panic(`unexpected ReplyErr: ${err.error}`),
        };
        assert.equal(raw_payload.get(), payload);
        assert.equal(raw_payload.start, 10);
        assert.equal(raw_payload.end, 10 + payload.byte_length());

        // Typed wait decodes a payload with extra unused fields cleanly.
        let decode_ch = _bounded_channel<Reply>(1);
        let decodable = `{ "received": true, "unused": 999999999999999999999999999999 }`;
        let decodable_text = `{"result":${decodable},"id":7}`;
        calls.insert(id, decode_ch);
        handle_message(decodable_text, calls, subscribers);
        let pending = PendingResponse<_TestCommand> {
            call_id: id,
            method: "Test.command",
            _deadline: baml.time.Instant.now() + baml.time.Duration.from_seconds(1),
            reply_ch: decode_ch,
        };
        assert.equal(pending.wait(), _TestResponse { received: true })
    }

    test "polling_keeps_response_received_after_poll_deadline" {
        let subscribers = root.events.Subscribers.new();
        let reply_ch = _bounded_channel<Reply>(1);
        let id = cdp_types.CallId.new(7);
        let calls = CallsInFlight.new();
        calls.insert(id, reply_ch);

        let pending = PendingResponse<_TestCommand> {
            call_id: id,
            method: "Test.command",
            _deadline: baml.time.Instant.now() + baml.time.Duration.from_seconds(1),
            reply_ch: reply_ch,
        };

        // The reply is stamped after this poll's deadline, but it is received
        // by the poll, so it must be returned rather than dropped.
        let poll_deadline = baml.time.Instant.now();
        baml.sys.sleep(baml.time.Duration.from_milliseconds(5));
        handle_message(`{"result":{"received":true},"id":7}`, calls, subscribers);
        assert.equal(pending.wait_deadline(poll_deadline), _TestResponse {
            received: true,
        })
    }

    test "response_ranges_preserve_unicode_escapes_and_null_defaults" {
        let subscribers = root.events.Subscribers.new();
        let cases: (string, string)[] = [
            (
                `{"sessionId":"ø","id":7,"result":{"data":"é\\n\\""}}`,
                `{"data":"é\\n\\""}`,
            ),
            (`{"result":"é","id":7}`, `"é"`),
            (`{"id":7,"result":null}`, "null"),
            (`{"id":7}`, "null"),
        ];

        for (let pair in cases) {
            let reply_ch = _bounded_channel<Reply>(1);
            let calls = CallsInFlight.new();
            calls.insert(cdp_types.CallId.new(7), reply_ch);
            handle_message(pair.0, calls, subscribers);
            let reply = reply_ch.recv();
            let payload = match (reply.outcome) {
                let ok: ReplyOk => ok.payload,
                let err: ReplyErr => baml.sys.panic(`unexpected error: ${err.error}`),
            };
            assert.equal(payload.get(), pair.1);
            assert.equal(baml.json.parse(payload.get()), baml.json.parse(pair.1));
        }
        assert.equal(cases.length(), 4)
    }

    test "post_response_skips_unused_payload" {
        let subscribers = root.events.Subscribers.new();
        let calls = CallsInFlight.new();
        calls.insert(cdp_types.CallId.new(7), null);

        handle_message(`{"result":{"unused":1e999},"id":7}`, calls, subscribers);
        assert.is_true(calls.is_empty());

        let err_msg = "";
        handle_message(`{"result":{},"id":8}`, calls, subscribers) catch (e) {
            root.error.CdpError => {
                err_msg = e.to_string();
            },
        };
        assert.contains(err_msg, "no corresponding request")
    }

    test "selected_events_keep_order_session_and_params" {
        let subscribers = root.events.Subscribers.new();
        let events = root.events.Events.from_subscribers(subscribers);
        let selected = events.methods(["Test.first", "Test.second", "Test.first"]);
        let calls = CallsInFlight.new();

        for (let method in ["Test.first", "Test.ignored", "Test.second"]) {
            handle_message(
                `{"params":{"seq":1,"nested":[true,null]},"sessionId":"session","method":"${method}"}`,
                calls,
                subscribers,
            );
        }

        assert.equal(selected.len(), 2);
        for (let method in ["Test.first", "Test.second"]) {
            let event = selected.recv();
            assert.equal(event.method, method);
            assert.equal(event.session_id, "session");
            assert.equal(event.params, { "seq": 1, "nested": [true, null] });
        }

        events.close();
        let closed = false;
        selected.try_recv() catch (_) {
            baml.sync.ChannelClosed => {
                closed = true;
                cdp_types.CdpJsonEventMessage {
                    method: "",
                    session_id: null,
                    params: null,
                }
            },
            baml.sync.ChannelEmpty => baml.sys.panic("expected ChannelClosed"),
        };
        assert.is_true(closed)
    }

    test "uninterested_events_skip_payload_decoding" {
        let subscribers = root.events.Subscribers.new();
        let calls = CallsInFlight.new();

        // Valid JSON envelope with no params field succeeds when uninterested.
        handle_message(`{"method":"Test.ignored"}`, calls, subscribers);
        // Valid JSON envelope with out-of-range float also succeeds when uninterested.
        handle_message(
            `{"method":"Test.ignored","params":{"unused":1e999}}`,
            calls,
            subscribers,
        );

        // Malformed JSON still fails validation even when uninterested.
        let failed = false;
        handle_message(
            `{"method":"Test.ignored","params":invalid}`,
            calls,
            subscribers,
        ) catch (e) {
            root.error.CdpError => {
                failed = e.kind == root.error.CdpErrorKind.Parse;
            },
        };
        assert.is_true(failed)
    }

    test "handle_message_replaces_lone_surrogates" {
        let subscribers = root.events.Subscribers.new();
        let events = root.events.Events.from_subscribers(subscribers);
        let sub = events.subscribe<_MessageEvent>();
        let calls = CallsInFlight.new();

        // Event containing a lone UTF-16 high surrogate escape
        handle_message(
            `{"method":"Test.message","params":{"text":"bad \\ud83d surrogate"}}`,
            calls,
            subscribers,
        );
        let ev = sub.next();
        assert.equal(ev, _MessageEvent {
            text: "bad \ufffd surrogate",
        });

        // Command response containing a lone UTF-16 low surrogate escape
        let reply_ch = _bounded_channel<Reply>(1);
        let id = cdp_types.CallId.new(1);
        calls.insert(id, reply_ch);
        handle_message(
            `{"id":1,"result":{"text":"low \\ude00 end"}}`,
            calls,
            subscribers,
        );
        let pending = PendingResponse<_StringCommand> {
            call_id: id,
            method: "Test.string",
            _deadline: baml.time.Instant.now() + baml.time.Duration.from_seconds(1),
            reply_ch: reply_ch,
        };
        assert.equal(pending.wait(), _StringResponse {
            text: "low \ufffd end",
        })
    }

    test "handle_message_rejects_binary_close_and_missing_method" {
        let subscribers = root.events.Subscribers.new();
        let calls = CallsInFlight.new();

        let bin_kind: root.error.CdpErrorKind? = null;
        handle_message(uint8array.from_array([1, 2, 3]), calls, subscribers) catch (e) {
            root.error.CdpError => {
                bin_kind = e.kind;
            },
        };
        assert.equal(bin_kind, root.error.CdpErrorKind.UnexpectedMessage);

        let close_msg = "";
        handle_message(
            baml.ws.CloseEvent {
                code: 1000,
                reason: "",
            },
            calls,
            subscribers,
        ) catch (e) {
            root.error.CdpError => {
                close_msg = e.to_string();
            },
        };
        assert.contains(close_msg, "closed by the peer");

        let missing_msg = "";
        handle_message(`{"params":{}}`, calls, subscribers) catch (e) {
            root.error.CdpError => {
                missing_msg = e.to_string();
            },
        };
        assert.equal(missing_msg, "event is missing its method");

        let trailing_kind: root.error.CdpErrorKind? = null;
        handle_message(`{"method":"Test.ignored"} trailing`, calls, subscribers) catch (e) {
            root.error.CdpError => {
                trailing_kind = e.kind;
            },
        };
        assert.equal(trailing_kind, root.error.CdpErrorKind.Parse)
    }

    test "worker_panic_wakes_subscribers" {
        let subscribers = root.events.Subscribers.new();
        let events = root.events.Events.from_subscribers(subscribers);
        let receiver = events.subscribe<_ConnTestEvent>();

        supervise_worker(subscribers, () -> {
            baml.sys.panic("injected worker panic");
        });

        let err_msg = "";
        receiver.next() catch (e) {
            root.error.CdpError => {
                err_msg = e.to_string();
                null
            },
        };
        assert.equal(err_msg, "websocket worker panicked")
    }

    test "connect_rejects_invalid_and_non_ws_urls" {
        let bad_urls = [
            "http://127.0.0.1:9222/devtools/browser",
            "https://example.com/ws",
            "ftp://example.com/ws",
            "not a valid url",
        ];
        for (let bad in bad_urls) {
            assert.equal(_connect_error_kind(bad), root.error.CdpErrorKind.InvalidUrl);
        }
        assert.equal(bad_urls.length(), 4)
    }

    test "pending_requests_route_out_of_order_heterogeneous_responses" {
        let server = _MockWsServer.start((ws) -> {
            // No response is sent until both requests arrive. A serialized
            // implementation cannot make progress through this barrier.
            let first = _ws_read_command(ws);
            let second = _ws_read_command(ws);
            assert.equal(first.get("method"), "Test.command");
            assert.equal(second.get("method"), "Test.number");
            assert.equal(first.get("sessionId"), "test-session");
            assert.equal(second.get("sessionId"), "test-session");
            _ws_respond(ws, second, 42);
            _ws_respond(ws, first, { "received": true });
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let first = connection.request<_TestCommand>(_test_command(), session_id = "test-session");
        let second =
            connection.request<_NumberCommand>(_NumberCommand {}, session_id = "test-session");
        assert.equal(first.wait(), _TestResponse { received: true });
        assert.equal(second.wait(), 42);
        connection.close();
        assert.is_true(true)
    }

    test "dropped_and_failed_requests_do_not_disrupt_other_responses" {
        let server = _MockWsServer.start((ws) -> {
            let dropped = _ws_read_command(ws);
            let failed = _ws_read_command(ws);
            let survivor = _ws_read_command(ws);
            _ws_respond(ws, dropped, { "received": true });
            let err_frame: map<string, baml.json.json> = {
                "id": failed.get("id"),
                "error": { "code": -32000, "message": "injected failure" },
            };
            let encoded = baml.json.stringify(err_frame) catch (e) {
                baml.json.SerializationError => baml.sys.panic(e.message),
            };
            _ws_send_text(ws, encoded);
            _ws_respond(ws, survivor, 42);
            let subsequent = _ws_read_command(ws);
            _ws_respond(ws, subsequent, { "received": true });
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let _discarded = connection.request<_TestCommand>(_test_command());
        let failed = connection.request<_TestCommand>(_test_command());
        let survivor = connection.request<_NumberCommand>(_NumberCommand {});

        let err_msg = "";
        failed.wait() catch (e) {
            root.error.CdpError => {
                err_msg = e.to_string();
                _TestResponse { received: false }
            },
        };
        assert.contains(err_msg, "Test.command");
        assert.contains(err_msg, "injected failure");
        assert.equal(survivor.wait(), 42);
        assert.equal(
            connection.send<_TestCommand>(_test_command()),
            _TestResponse { received: true },
        );
        connection.close();
        assert.is_true(true)
    }

    test "response_deadlines_start_at_submission_not_collection" {
        let release = _bounded_channel<bool>(1);
        let server = _MockWsServer.start((ws) -> {
            let early = _ws_read_command(ws);
            let late = _ws_read_command(ws);
            let _unanswered = _ws_read_command(ws);
            _ws_respond(ws, early, { "received": true });
            let barrier1 = _ws_read_command(ws);
            _ws_respond(ws, barrier1, 1);
            release.recv_timeout(baml.time.Duration.from_seconds(10)) catch (_) {
                baml.errors.Timeout | baml.sync.ChannelClosed => false,
            };
            _ws_respond(ws, late, { "received": true });
            let barrier2 = _ws_read_command(ws);
            _ws_respond(ws, barrier2, 2);
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let early = connection.request<_TestCommand>(_test_command());
        let late = connection.request<_TestCommand>(_test_command());
        let unanswered = connection.request<_TestCommand>(_test_command());

        // Receiving barrier 1 proves the worker already delivered the early reply.
        assert.equal(connection.send<_NumberCommand>(_NumberCommand {}), 1);
        baml.sys.sleep(baml.time.Duration.from_milliseconds(5100));
        release.send(true);
        // Barrier 2 ensures the late reply is queued before collecting it.
        assert.equal(connection.send<_NumberCommand>(_NumberCommand {}), 2);

        assert.equal(early.wait(), _TestResponse { received: true });

        let start = baml.time.Instant.now();
        let late_err = "";
        late.wait() catch (e) {
            root.error.CdpError => {
                late_err = e.to_string();
                _TestResponse { received: false }
            },
        };
        let unanswered_err = "";
        unanswered.wait() catch (e) {
            root.error.CdpError => {
                unanswered_err = e.to_string();
                _TestResponse { received: false }
            },
        };
        assert.contains(late_err, "timed out");
        assert.contains(unanswered_err, "timed out");
        assert.is_true(start.elapsed().to_milliseconds() < 1000n);
        connection.close();
        assert.is_true(true)
    }

    test "closing_connection_wakes_pending_responses" {
        let received = _bounded_channel<bool>(1);
        let server = _MockWsServer.start((ws) -> {
            let _ = _ws_read_command(ws);
            received.try_send(true) catch (_) {
                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
            };
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let pending = connection.request<_TestCommand>(_test_command());
        received.recv_timeout(baml.time.Duration.from_seconds(2));
        connection.close();

        let err_msg = "";
        pending.wait() catch (e) {
            root.error.CdpError => {
                err_msg = e.to_string();
                _TestResponse { received: false }
            },
        };
        assert.contains(err_msg, "disconnected")
    }

    test "large_write_survives_socket_backpressure" {
        let saw_large = _bounded_channel<int>(1);
        let server = _MockWsServer.start((ws) -> {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(250));
            while (true) {
                let frame = ws.next_prefix(256) catch (_) {
                    baml.errors.Io => {
                        return;
                    },
                };
                match (frame) {
                    let pair: (string, int) => {
                        let prefix = pair.0;
                        let total_len = pair.1;
                        if (total_len > 1024 * 1024) {
                            saw_large.try_send(total_len) catch (_) {
                                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
                            };
                            _ws_send_text(ws, `{"id":0,"result":{"received":true}}`);
                        } else {
                            let parsed = baml.json.parse(prefix) catch (e) {
                                baml.json.ParseError => baml.sys.panic(e.message),
                            };
                            match (parsed) {
                                let obj: map<string, baml.json.json> => {
                                    _ws_respond(ws, obj, { "received": true });
                                },
                                _ => {},
                            }
                        }
                    },
                    baml.ws.CloseEvent => {
                        return;
                    },
                }
            }
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        defer {
            connection.close();
        }
        let kb1 = _repeat_string("x", 1024);
        let mb1 = _repeat_string(kb1, 1024);
        let mb15 = _repeat_string(mb1, 15);

        connection.post<_TestCommand>(_TestCommand { payload: mb15 });
        let response = connection.send<_TestCommand>(_test_command());
        assert.equal(response, _TestResponse { received: true });
        assert.is_true(
            saw_large.recv_timeout(baml.time.Duration.from_seconds(2)) > 14 * 1024 * 1024,
        );
        connection.close();
        assert.is_true(true)
    }

    test "worker_failure_disconnects_event_subscribers_with_error" {
        let server = _MockWsServer.start((_ws) -> {
            // Returning immediately closes the server WebSocket without notice.
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let subscriber = connection.events.subscribe<_ConnTestEvent>();
        let result_ch = _bounded_channel<bool>(1);

        let reader = spawn {
            let failed = false;
            subscriber.next() catch (e) {
                root.error.CdpError => {
                    failed = true;
                    null
                },
            };
            result_ch.try_send(failed) catch (_) {
                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
            };
        };

        let failed = result_ch.recv_timeout(baml.time.Duration.from_seconds(2));
        await reader;
        connection.close();
        assert.is_true(failed)
    }

    test "live_websocket_events_sessions_and_lifecycle_logging" {
        let server = _MockWsServer.start((ws) -> {
            let cmd = _ws_read_command(ws);
            // Push ignored, lifecycle, debugger, and subscribed events before responding
            _ws_send_text(
                ws,
                `{"method":"Test.unsubscribed","params":{"ignored":true}}`,
            );
            _ws_send_text(
                ws,
                `{"method":"Debugger.paused","sessionId":"s1","params":{"reason":"other"}}`,
            );
            _ws_send_text(
                ws,
                `{"method":"Page.frameNavigated","sessionId":"s1","params":{"frame":{"id":"f1"}}}`,
            );
            _ws_send_text(
                ws,
                `{"method":"Test.message","sessionId":"s1","params":{"text":"hello-cdp"}}`,
            );
            _ws_respond(ws, cmd, { "received": true });
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let sub = connection.events.subscribe<_MessageEvent>();
        let lifecycle = connection.events.methods(["Debugger.paused", "Page.frameNavigated"]);

        let resp = connection.send<_TestCommand>(_test_command(), session_id = "s1");
        assert.equal(resp, _TestResponse { received: true });

        let ev = sub.next();
        assert.equal(ev, _MessageEvent { text: "hello-cdp" });

        let dbg = lifecycle.recv_timeout(baml.time.Duration.from_seconds(2));
        assert.equal(dbg.method, "Debugger.paused");
        assert.equal(dbg.session_id, "s1");

        let nav = lifecycle.recv_timeout(baml.time.Duration.from_seconds(2));
        assert.equal(nav.method, "Page.frameNavigated");
        assert.equal(nav.session_id, "s1");

        connection.close();
        assert.equal(sub.next(), null)
    }

    test "live_websocket_lone_surrogate_roundtrip" {
        let server = _MockWsServer.start((ws) -> {
            let cmd = _ws_read_command(ws);
            let id = baml.json.to<int>(cmd.get("id")) catch (e) {
                baml.json.DecodeError => baml.sys.panic(e.message),
            };
            _ws_send_text(ws, `{"id":${id},"result":{"text":"hi \\ud83d there"}}`);
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let resp = connection.send<_StringCommand>(_StringCommand {});
        assert.equal(resp, _StringResponse {
            text: "hi \ufffd there",
        });
        connection.close();
        assert.is_true(true)
    }

    test "live_websocket_wait_deadline_polling_then_succeeds" {
        let server = _MockWsServer.start((ws) -> {
            let cmd = _ws_read_command(ws);
            baml.sys.sleep(baml.time.Duration.from_milliseconds(120));
            _ws_respond(ws, cmd, { "received": true });
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let pending = connection.request<_TestCommand>(_test_command());
        assert.is_true(
            (pending.deadline() - baml.time.Instant.now()).to_seconds() >= 3n,
        );

        // First poll expires before the server responds
        let first_poll = pending.wait_deadline(
            baml.time.Instant.now() + baml.time.Duration.from_milliseconds(20),
        );
        assert.equal(first_poll, null);

        // Subsequent wait receives the response cleanly
        assert.equal(pending.wait(), _TestResponse { received: true });
        connection.close();
        assert.is_true(true)
    }

    test "connect_accepts_baml_url_and_custom_headers" {
        let seen_header = _bounded_channel<string>(1);
        let server = _MockWsServer.start((ws) -> {
            let val = ws.headers.get("x-cdp-test") ?? "";
            seen_header.try_send(val) catch (_) {
                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
            };
            let cmd = _ws_read_command(ws);
            _ws_respond(ws, cmd, { "received": true });
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let parsed = baml.url.parse(server.url);
        let connection = Connection.connect(parsed, headers = { "x-cdp-test": "bombadil" });
        assert.equal(
            connection.send<_TestCommand>(_test_command()),
            _TestResponse { received: true },
        );
        assert.equal(
            seen_header.recv_timeout(baml.time.Duration.from_seconds(2)),
            "bombadil",
        );
        connection.close();
        assert.is_true(true)
    }

    test "close_is_idempotent_and_rejects_subsequent_commands" {
        let server = _MockWsServer.start((ws) -> {
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        connection.close();
        connection.close();

        let send_kind: root.error.CdpErrorKind? = null;
        connection.send<_TestCommand>(_test_command()) catch (e) {
            root.error.CdpError => {
                send_kind = e.kind;
                _TestResponse { received: false }
            },
        };
        assert.equal(send_kind, root.error.CdpErrorKind.Disconnected);

        let post_kind: root.error.CdpErrorKind? = null;
        connection.post<_TestCommand>(_test_command()) catch (e) {
            root.error.CdpError => {
                post_kind = e.kind;
            },
        };
        assert.equal(post_kind, root.error.CdpErrorKind.Disconnected)
    }

    test "live_server_malformed_frame_disconnects_subscribers_and_pending" {
        let server = _MockWsServer.start((ws) -> {
            let _ = _ws_read_command(ws);
            _ws_send_text(ws, `{"id":0, malformed`);
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let sub = connection.events.subscribe<_ConnTestEvent>();
        let pending = connection.request<_TestCommand>(_test_command());

        let pending_err = "";
        pending.wait() catch (e) {
            root.error.CdpError => {
                pending_err = e.to_string();
                _TestResponse { received: false }
            },
        };
        assert.contains(pending_err, "disconnected");

        let sub_err = "";
        sub.next() catch (e) {
            root.error.CdpError => {
                sub_err = e.to_string();
                null
            },
        };
        assert.contains(sub_err, "failed to parse ws text frame");
        connection.close();
        assert.is_true(true)
    }

    test "live_server_unexpected_response_id_fails_worker" {
        let server = _MockWsServer.start((ws) -> {
            _ws_send_text(ws, `{"id":999,"result":{}}`);
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let sub = connection.events.subscribe<_ConnTestEvent>();
        let sub_err = "";
        sub.next() catch (e) {
            root.error.CdpError => {
                sub_err = e.to_string();
                null
            },
        };
        assert.contains(sub_err, "no corresponding request");
        connection.close();
        assert.is_true(true)
    }

    test "live_server_unexpected_binary_frame_fails_worker" {
        let server = _MockWsServer.start((ws) -> {
            let bytes = uint8array.from_array([0xDE, 0xAD, 0xBE, 0xEF]) catch (_) {
                baml.errors.InvalidArgument => baml.sys.panic("unreachable"),
            };
            ws.send(bytes) catch (_) {
                baml.errors.Io => {},
            };
            _ws_drain_until_close(ws);
        });
        defer {
            server.stop();
        }

        let connection = Connection.connect(server.url);
        let sub = connection.events.subscribe<_ConnTestEvent>();
        let sub_err = "";
        sub.next() catch (e) {
            root.error.CdpError => {
                sub_err = e.to_string();
                null
            },
        };
        assert.contains(sub_err, "Received unexpected ws message");
        connection.close();
        assert.is_true(true)
    }
}
