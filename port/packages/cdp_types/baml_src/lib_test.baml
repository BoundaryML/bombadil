class _TestEvent {
    value: int,

    implements MethodType {
        function method_id() -> MethodId {
            "Test.event"
        }
    }
}

class _TestCommandResult {
    frame_id: string,
}

class _TestCommand {
    url: string,

    implements Method {
        function identifier(self) -> MethodId {
            "Page.navigate"
        }
    }

    implements MethodType {
        function method_id() -> MethodId {
            "Page.navigate"
        }
    }

    implements Command {
        type Response = _TestCommandResult;
    }
}

function _make_event(method: MethodId, params_json: string) -> CdpJsonEventMessage {
    let params = baml.json.parse(params_json) catch_all (e) {
        _ => baml.sys.panic(`invalid test JSON: ${e}`),
    };
    CdpJsonEventMessage {
        method: method,
        session_id: null,
        params: params,
    }
}

function _match_test_event(event: CdpJsonEventMessage) -> int? throws baml.json.DecodeError {
    if let ev: _TestEvent = event.try_from_method<_TestEvent>() {
        ev.value
    } else {
        null
    }
}

function _execute_command_decode<C extends Command>(
    cmd: C,
    resp: Response,
) -> CommandResult<C.Response> throws baml.json.DecodeError {
    resp.into_command_result<C.Response>(cmd.identifier())
}

// ---------------------------------------------------------------------------
// Oracle unit tests (ported 1:1 from lib/cdp/types/src/lib.rs)
// ---------------------------------------------------------------------------

test "event_deserialization_preserves_session_id" {
    let event = baml.json.decode<CdpJsonEventMessage>(
        `{"method":"Debugger.resumed","sessionId":"page-session","params":{}}`,
    );
    let as_event: EventMessage = event;
    assert.equal(event.session_id, "page-session");
    assert.equal(as_event.session_id(), "page-session")
}

test "event_deserialization_accepts_browser_events_without_session" {
    let event = baml.json.decode<CdpJsonEventMessage>(
        `{"method":"Target.targetDestroyed","params":{"targetId":"page"}}`,
    );
    let as_event: EventMessage = event;
    assert.equal(event.session_id, null);
    assert.equal(as_event.session_id(), null)
}

test "matching_event_parse_error_is_returned" {
    let event = _make_event(_TestEvent.method_id(), `{"value":"wrong"}`);
    let threw = _match_test_event(event) catch (e) {
        baml.json.DecodeError => -1,
    };
    assert.equal(threw, -1)
}

test "unrelated_event_does_not_parse_params" {
    let event = _make_event("Other.event", `"wrong shape"`);
    assert.equal(_match_test_event(event), null)
}

// ---------------------------------------------------------------------------
// Comprehensive unit tests for all CDP types, interfaces, and JSON codecs
// ---------------------------------------------------------------------------

test "try_from_method decodes matching event" {
    let event = _make_event(_TestEvent.method_id(), `{"value":42}`);
    assert.equal(_match_test_event(event), 42)
}

test "event json roundtrip and missing params error" {
    let with_session = CdpJsonEventMessage {
        method: "Debugger.paused",
        session_id: "sess-1",
        params: { "reason": "other" },
    };
    let encoded = baml.json.stringify(with_session);
    assert.contains(encoded, `"sessionId":"sess-1"`);
    let decoded = baml.json.decode<CdpJsonEventMessage>(encoded);
    assert.equal(decoded, with_session);

    let without_session = CdpJsonEventMessage {
        method: "Target.targetCreated",
        session_id: null,
        params: { "targetId": "t1" },
    };
    let encoded_no_session = baml.json.stringify(without_session);
    assert.is_true(!encoded_no_session.includes("sessionId"));
    assert.equal(
        baml.json.decode<CdpJsonEventMessage>(encoded_no_session),
        without_session,
    );

    let missing_params_threw = (baml.json
        .decode<CdpJsonEventMessage>(`{"method":"Page.load"}`) catch (e) {
            baml.json.DecodeError => null,
        })
        == null;
    assert.is_true(missing_params_threw)
}

test "call_id display ordering and json codec" {
    let id1 = CallId.new(1);
    let id2 = CallId.new(42);
    assert.equal(id1.to_string(), "CallId(1)");
    assert.equal(`${id2}`, "CallId(42)");
    assert.is_true(id1 < id2);
    assert.is_true(id2 > id1);
    assert.equal(id1, CallId.new(1));

    assert.equal(baml.json.stringify(id2), "42");
    assert.equal(baml.json.decode<CallId>("42"), id2);

    let neg_failed = (baml.json.decode<CallId>("-1") catch (e) {
        baml.json.DecodeError => null,
    }) == null;
    assert.is_true(neg_failed);

    let str_failed = (baml.json.decode<CallId>(`"42"`) catch (e) {
        baml.json.DecodeError => null,
    }) == null;
    assert.is_true(str_failed)
}

test "method interface domain_name method_name and split" {
    let event = _make_event("DOM.removeNode", `{}`);
    let as_method: Method = event;
    assert.equal(as_method.identifier(), "DOM.removeNode");
    assert.equal(as_method.domain_name(), "DOM");
    assert.equal(as_method.method_name(), "removeNode");
    assert.equal(as_method.split(), ("DOM", "removeNode"));

    let cmd = _TestCommand {
        url: "https://example.com",
    };
    assert.equal(cmd.identifier(), "Page.navigate");
    assert.equal(cmd.domain_name(), "Page");
    assert.equal(cmd.method_name(), "navigate");
    assert.equal(cmd.split(), ("Page", "navigate"))
}

test "method_call json serialization omits null sessionId and keeps params" {
    let call_no_session = MethodCall.new(CallId.new(7), "Page.reload", { "ignoreCache": true });
    let raw_no_session = baml.json.stringify(call_no_session);
    assert.is_true(!raw_no_session.includes("sessionId"));
    assert.contains(raw_no_session, `"id":7`);
    assert.contains(raw_no_session, `"method":"Page.reload"`);
    assert.equal(
        baml.json.decode<MethodCall>(raw_no_session),
        call_no_session,
    );

    let call_with_session =
        MethodCall.new(CallId.new(8), "Runtime.evaluate", null, session_id = "s-99");
    let raw_with_session = baml.json.stringify(call_with_session);
    assert.contains(raw_with_session, `"sessionId":"s-99"`);
    assert.contains(raw_with_session, `"params":null`);
    assert.equal(
        baml.json.decode<MethodCall>(raw_with_session),
        call_with_session,
    )
}

test "request constructors and json codec" {
    let req = Request.new("Network.enable", {});
    assert.equal(req.session_id, null);
    let raw = baml.json.stringify(req);
    assert.is_true(!raw.includes("sessionId"));
    assert.equal(baml.json.decode<Request>(raw), req);

    let scoped = Request.with_session("DOM.getDocument", { "depth": 1 }, "tab-1");
    assert.equal(scoped.session_id, "tab-1");
    let scoped_raw = baml.json.stringify(scoped);
    assert.contains(scoped_raw, `"sessionId":"tab-1"`);
    assert.equal(baml.json.decode<Request>(scoped_raw), scoped)
}

test "response json codec and into_command_result" {
    let ok_resp = baml.json.decode<Response>(`{"id":3,"result":{"frame_id":"F1"}}`);
    assert.equal(ok_resp.id, CallId.new(3));
    assert.equal(ok_resp.error, null);
    let ok_res: CommandResult<_TestCommandResult> =
        ok_resp.into_command_result<_TestCommandResult>("Page.navigate");
    match (ok_res) {
        let cr: CommandResponse<_TestCommandResult> => {
            assert.equal(cr.id, CallId.new(3));
            assert.equal(cr.method, "Page.navigate");
            assert.equal(cr.result.frame_id, "F1");
        },
        Error => assert.is_true(false),
    };

    let err_resp = baml.json.decode<Response>(
        `{"id":4,"error":{"code":-32601,"message":"Method not found"}}`,
    );
    assert.equal(err_resp.result, null);
    let err_res: CommandResult<_TestCommandResult> =
        err_resp.into_command_result<_TestCommandResult>("Unknown.method");
    match (err_res) {
        CommandResponse<_TestCommandResult> => assert.is_true(false),
        let err: Error => {
            assert.equal(err.code, -32601);
            assert.equal(err.message, "Method not found");
        },
    };

    let bad_resp = baml.json.decode<Response>(`{"id":5,"result":{"frame_id":123}}`);
    let bad_threw = (bad_resp.into_command_result<_TestCommandResult>("Page.navigate") catch (e) {
        baml.json.DecodeError => null,
    }) == null;
    assert.is_true(bad_threw)
}

test "command interface associated response type projection" {
    let cmd = _TestCommand {
        url: "https://antithesis.com",
    };
    let resp = baml.json.decode<Response>(`{"id":10,"result":{"frame_id":"main"}}`);
    let res = _execute_command_decode(cmd, resp);
    match (res) {
        let cr: CommandResponse<_TestCommandResult> => {
            assert.equal(cr.id, CallId.new(10));
            assert.equal(cr.method, "Page.navigate");
            assert.equal(cr.result.frame_id, "main");
        },
        Error => assert.is_true(false),
    }
}

test "command_response generic json decode" {
    let raw = `{"id":12,"method":"Page.navigate","result":{"frame_id":"f-12"}}`;
    let via_helper = decode_command_response<_TestCommandResult>(raw);
    assert.equal(via_helper.id, CallId.new(12));
    assert.equal(via_helper.method, "Page.navigate");
    assert.equal(via_helper.result.frame_id, "f-12");

    let via_direct = baml.json.decode<CommandResponse<_TestCommandResult>>(raw);
    assert.equal(via_direct, via_helper)
}

test "message union decodes responses and events" {
    let resp_msg: Message<CdpJsonEventMessage> =
        decode_message<CdpJsonEventMessage>(`{"id":9,"result":{"ok":true}}`);
    match (resp_msg) {
        let r: Response => {
            assert.equal(r.id, CallId.new(9));
            assert.equal(r.error, null);
        },
        CdpJsonEventMessage => assert.is_true(false),
    };

    let err_msg: Message<CdpJsonEventMessage> =
        decode_message<CdpJsonEventMessage>(`{"id":10,"error":{"code":-32000,"message":"boom"}}`);
    match (err_msg) {
        let r: Response => {
            assert.equal(r.id, CallId.new(10));
            assert.equal(r.error, Error {
                code: -32000,
                message: "boom",
            });
        },
        CdpJsonEventMessage => assert.is_true(false),
    };

    let ev_msg: Message<CdpJsonEventMessage> = decode_message<CdpJsonEventMessage>(
        `{"method":"Debugger.resumed","sessionId":"s1","params":{}}`,
    );
    match (ev_msg) {
        Response => assert.is_true(false),
        let ev: CdpJsonEventMessage => {
            assert.equal(ev.method, "Debugger.resumed");
            assert.equal(ev.session_id, "s1");
        },
    };

    // Also verify direct baml.json.decode on the generic type alias Message<CdpJsonEventMessage>
    let direct_ev = baml.json.decode<Message<CdpJsonEventMessage>>(
        `{"method":"Page.loadEventFired","params":{"timestamp":123.5}}`,
    );
    assert.is_true(direct_ev is CdpJsonEventMessage);

    let direct_resp = baml.json.decode<Message<CdpJsonEventMessage>>(`{"id":11,"result":{}}`);
    assert.is_true(direct_resp is Response)
}

test "message union with custom event type" {
    let custom = decode_message<_TestEvent>(`{"value":99}`);
    match (custom) {
        Response => assert.is_true(false),
        let ev: _TestEvent => assert.equal(ev.value, 99),
    };

    let resp = decode_message<_TestEvent>(`{"id":1,"result":null}`);
    assert.is_true(resp is Response)
}

test "error display throw and json codec" {
    let err = Error {
        code: -32602,
        message: "Invalid params",
    };
    assert.equal(err.to_string(), "Error -32602: Invalid params");
    let raw = baml.json.stringify(err);
    assert.equal(baml.json.decode<Error>(raw), err);

    let caught: int = ({
        throw err;
    }) catch (e) {
        let cdp_err: Error => cdp_err.code,
    };
    assert.equal(caught, -32602)
}

test "response_error json codec validates non-negative code" {
    let re = ResponseError {
        id: CallId.new(5),
        code: 404,
        message: "Not found",
    };
    let raw = baml.json.stringify(re);
    assert.equal(raw, `{"id":5,"code":404,"message":"Not found"}`);
    assert.equal(baml.json.decode<ResponseError>(raw), re);

    let neg_code_failed = (baml.json
        .decode<ResponseError>(`{"id":5,"code":-1,"message":"bad"}`) catch (e) {
            baml.json.DecodeError => null,
        })
        == null;
    assert.is_true(neg_code_failed)
}

test "binary conversions and json codec" {
    let bin = Binary.new("SGVsbG8=");
    assert.equal(bin.as_str(), "SGVsbG8=");
    assert.equal(bin.into_string(), "SGVsbG8=");
    assert.equal(bin.to_string(), "SGVsbG8=");
    assert.equal(bin.as_bytes(), "SGVsbG8=".to_utf8());
    assert.equal(baml.json.stringify(bin), `"SGVsbG8="`);
    assert.equal(baml.json.decode<Binary>(`"SGVsbG8="`), bin);

    let non_str_failed = (baml.json.decode<Binary>("123") catch (e) {
        baml.json.DecodeError => null,
    }) == null;
    assert.is_true(non_str_failed)
}

class _StringIdEvent {
    id: string,
    value: int,
}

test "response preserves falsy result values on roundtrip" {
    let falsy_results: baml.json.json[] = [false, 0, "", {}, []];
    for (let res in falsy_results) {
        let resp = Response {
            id: CallId.new(1),
            result: res,
            error: null,
        };
        let encoded = baml.json.stringify(resp);
        assert.contains(encoded, `"result":`);
        assert.equal(baml.json.decode<Response>(encoded), resp);
    }
}

test "message fallback when non-numeric id matches event type and rejects invalid" {
    let fallback = decode_message<_StringIdEvent>(`{"id":"evt-1","value":7}`);
    match (fallback) {
        Response => assert.is_true(false),
        let ev: _StringIdEvent => {
            assert.equal(ev.id, "evt-1");
            assert.equal(ev.value, 7);
        },
    };

    let invalid_threw = (decode_message<CdpJsonEventMessage>(`{}`) catch (e) {
        baml.json.DecodeError => null,
    }) == null;
    assert.is_true(invalid_threw)
}

test "session_id preserves empty string and rejects non-string" {
    let ev =
        baml.json.decode<CdpJsonEventMessage>(`{"method":"Page.load","sessionId":"","params":{}}`);
    assert.equal(ev.session_id, "");
    assert.contains(baml.json.stringify(ev), `"sessionId":""`);

    let bad_sid = (baml.json.decode<CdpJsonEventMessage>(
        `{"method":"Page.load","sessionId":123,"params":{}}`,
    ) catch (e) {
        baml.json.DecodeError => null,
    }) == null;
    assert.is_true(bad_sid)
}

test "method split edge cases and call_id map keys" {
    let multi_dot = _make_event("A.B.C", `{}`);
    assert.equal(multi_dot.split(), ("A", "B"));

    let missing_dot = _make_event("NoDot", `{}`);
    let panicked = ({
        let _ = missing_dot.split();
        false
    }) catch (e) {
        baml.panics.Panic => true,
    };
    assert.is_true(panicked);

    let in_flight: map<CallId, string> = {};
    in_flight.set(CallId.new(1), "Page.navigate");
    in_flight.set(CallId.new(2), "Runtime.evaluate");
    assert.equal(in_flight.get(CallId.new(1)), "Page.navigate");
    assert.equal(in_flight.get(CallId.new(2)), "Runtime.evaluate");
    assert.equal(in_flight.get(CallId.new(3)), null)
}
