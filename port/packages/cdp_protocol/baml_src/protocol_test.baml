function _find_repo_root() -> string {
    let dir: string? = baml.sys.current_dir();
    while let current: string = dir {
        let marker = baml.path.join([
            current,
            "lib",
            "cdp",
            "protocol",
            "pdl",
            "browser_protocol.pdl",
        ]);
        if (baml.fs.exists(marker)) {
            return current;
        }
        let next = baml.path.parent(current);
        if (next == current) {
            break;
        }
        dir = next;
    }
    baml.sys.panic(
        "could not locate repo root containing lib/cdp/protocol/pdl/browser_protocol.pdl",
    )
}

function _pdl_path(filename: string) -> string {
    baml.path.join([
        _find_repo_root(),
        "lib",
        "cdp",
        "protocol",
        "pdl",
        filename,
    ])
}

function _protocol_src_dir() -> string {
    baml.path.join([
        _find_repo_root(),
        "port",
        "packages",
        "cdp_protocol",
        "baml_src",
    ])
}

function _strip_whitespace(src: string) -> string {
    // Matches one or more whitespace characters (spaces, tabs, newlines), e.g. "  \n  ".
    // Stripping whitespace compares generated sources cleanly after `baml fmt` line-wrapping.
    baml.regex.new(`\\s+`).split(src).join("")
}

test "Page.NavigateParams metadata and JSON roundtrip" {
    assert.equal(
        root.browser_protocol.page.NavigateParams.method_id(),
        "Page.navigate",
    );

    let minimal = root.browser_protocol.page.NavigateParams {
        url: "https://example.com",
    };
    assert.equal(minimal.identifier(), "Page.navigate");
    assert.equal(minimal.domain_name(), "Page");
    assert.equal(minimal.method_name(), "navigate");
    // @@json.omit_nulls omits optional fields that are null.
    assert.equal(
        baml.json.stringify(minimal),
        `{"url":"https://example.com"}`,
    );

    let full = root.browser_protocol.page.NavigateParams {
        url: "https://example.com/app",
        referrer: "https://example.com",
        transition_type: "typed",
        frame_id: "FRAME-1",
        referrer_policy: "strictOriginWhenCrossOrigin",
    };
    let encoded = baml.json.from(full);
    let obj = match (encoded) {
        let m: map<string, baml.json.json> => m,
        _ => baml.sys.panic("expected JSON object"),
    };
    assert.equal(obj.get("url"), "https://example.com/app");
    assert.equal(obj.get("referrer"), "https://example.com");
    assert.equal(obj.get("transitionType"), "typed");
    assert.equal(obj.get("frameId"), "FRAME-1");
    assert.equal(obj.get("referrerPolicy"), "strictOriginWhenCrossOrigin");

    let decoded = baml.json.to<root.browser_protocol.page.NavigateParams>(encoded);
    assert.equal(decoded, full);

    let nav_ret = baml.json.decode<root.browser_protocol.page.NavigateReturns>(
        `{"frameId":"FRAME-1","loaderId":"LOADER-9"}`,
    );
    assert.equal(nav_ret.frame_id, "FRAME-1");
    assert.equal(nav_ret.loader_id, "LOADER-9");
    assert.equal(nav_ret.error_text, null);
    assert.equal(nav_ret.is_download, null)
}

// Direct port of `test_event_deserialize_f64` from `lib/cdp/protocol/src/lib.rs`.
test "Page.lifecycleEvent f64 timestamp deserializes through Message<CdpEventMessage>" {
    let raw = `{"method":"Page.lifecycleEvent","params":{"frameId":"B0FCF18A982213C9947D313EAA8F934A","loaderId":"547DA6CC3D4A41314EA08A88BFA62B21","name":"commit","timestamp":1531.878478},"sessionId":"E0BCD37484373226136272710B8CB432"}`;

    let msg = cdp_types.decode_message<CdpEventMessage>(raw);
    let event_msg = match (msg) {
        let ev: CdpEventMessage => ev,
        _ => baml.sys.panic("expected CdpEventMessage, got Response"),
    };
    assert.equal(event_msg.identifier(), "Page.lifecycleEvent");
    assert.equal(event_msg.session_id(), "E0BCD37484373226136272710B8CB432");

    let lifecycle = match (event_msg.params) {
        let ev: root.browser_protocol.page.EventLifecycleEvent => ev,
        _ => baml.sys.panic("expected Page.EventLifecycleEvent"),
    };
    assert.equal(lifecycle.frame_id, "B0FCF18A982213C9947D313EAA8F934A");
    assert.equal(lifecycle.loader_id, "547DA6CC3D4A41314EA08A88BFA62B21");
    assert.equal(lifecycle.name, "commit");
    assert.approx_equal(lifecycle.timestamp, 1531.878478, 0.000001);

    let json_ev = event_msg.to_json_event_message();
    let typed = json_ev.try_from_method<root.browser_protocol.page.EventLifecycleEvent>();
    assert.not_null(typed);
    if let parsed: root.browser_protocol.page.EventLifecycleEvent = typed {
        assert.equal(parsed.name, "commit");
        assert.approx_equal(parsed.timestamp, 1531.878478, 0.000001);
    }
}

test "Runtime.EvaluateParams metadata, JSON roundtrip, and CallFunctionOnParams conversion" {
    assert.equal(
        root.js_protocol.runtime.EvaluateParams.method_id(),
        "Runtime.evaluate",
    );

    let params = root.js_protocol.runtime.EvaluateParams {
        expression: "1 + 2",
        object_group: "console",
        silent: true,
        context_id: 7,
        return_by_value: true,
        generate_preview: false,
        user_gesture: true,
        await_promise: true,
    };
    assert.equal(params.identifier(), "Runtime.evaluate");

    let raw_json = baml.json.from(params);
    let obj = match (raw_json) {
        let m: map<string, baml.json.json> => m,
        _ => baml.sys.panic("expected JSON object"),
    };
    assert.equal(obj.get("expression"), "1 + 2");
    assert.equal(obj.get("objectGroup"), "console");
    assert.equal(obj.get("contextId"), 7);
    assert.equal(obj.get("returnByValue"), true);
    assert.equal(obj.get("awaitPromise"), true);
    assert.equal(obj.has("replMode"), false);

    let decoded = baml.json.to<root.js_protocol.runtime.EvaluateParams>(raw_json);
    assert.equal(decoded, params);

    let call_fn = call_function_on_from_evaluate(params);
    assert.equal(call_fn.identifier(), "Runtime.callFunctionOn");
    assert.equal(call_fn.function_declaration, "1 + 2");
    assert.equal(call_fn.execution_context_id, 7);
    assert.equal(call_fn.object_group, "console");
    assert.equal(call_fn.silent, true);
    assert.equal(call_fn.return_by_value, true);
    assert.equal(call_fn.generate_preview, false);
    assert.equal(call_fn.user_gesture, true);
    assert.equal(call_fn.await_promise, true);
    assert.equal(call_fn.object_id, null);
    assert.equal(call_fn.arguments, null)
}

test "Target.AttachToTargetParams and default CreateTargetParams" {
    assert.equal(
        root.browser_protocol.target.AttachToTargetParams.method_id(),
        "Target.attachToTarget",
    );

    let attach = root.browser_protocol.target.AttachToTargetParams {
        target_id: "TARGET-42",
        flatten: true,
    };
    assert.equal(attach.identifier(), "Target.attachToTarget");
    assert.equal(
        baml.json.stringify(attach),
        `{"targetId":"TARGET-42","flatten":true}`,
    );

    let attach_minimal = root.browser_protocol.target.AttachToTargetParams {
        target_id: "TARGET-42",
    };
    assert.equal(
        baml.json.stringify(attach_minimal),
        `{"targetId":"TARGET-42"}`,
    );

    let decoded = baml.json.decode<root.browser_protocol.target.AttachToTargetParams>(
        `{"targetId":"TARGET-42","flatten":true}`,
    );
    assert.equal(decoded, attach);

    let ret = baml.json
        .decode<root.browser_protocol.target.AttachToTargetReturns>(`{"sessionId":"SESSION-99"}`);
    assert.equal(ret.session_id, "SESSION-99");

    let create_default = default_create_target_params();
    assert.equal(create_default.url, "about:blank");
    assert.equal(create_default.identifier(), "Target.createTarget")
}

test "CdpEventMessage decode covers typed events, fallback CdpEventOther, and Message Response" {
    let raw_load = `{"method":"Page.loadEventFired","params":{"timestamp":42.5}}`;
    let load_msg = baml.json.decode<CdpEventMessage>(raw_load);
    assert.equal(load_msg.identifier(), "Page.loadEventFired");
    assert.equal(load_msg.session_id(), null);
    let load_ev = match (load_msg.params) {
        let ev: root.browser_protocol.page.EventLoadEventFired => ev,
        _ => baml.sys.panic("expected Page.EventLoadEventFired"),
    };
    assert.approx_equal(load_ev.timestamp, 42.5, 0.000001);

    let raw_cleared = `{"method":"Runtime.executionContextsCleared","params":{},"sessionId":"S1"}`;
    let cleared_msg = baml.json.decode<CdpEventMessage>(raw_cleared);
    assert.equal(cleared_msg.identifier(), "Runtime.executionContextsCleared");
    assert.equal(cleared_msg.session_id(), "S1");
    assert.is_true(
        cleared_msg.params is root.js_protocol.runtime.EventExecutionContextsCleared,
    );

    let raw_custom = `{"method":"Custom.syntheticEvent","params":{"ok":true}}`;
    let custom_msg = baml.json.decode<CdpEventMessage>(raw_custom);
    assert.equal(custom_msg.identifier(), "Custom.syntheticEvent");
    let other = match (custom_msg.params) {
        let ev: CdpEventOther => ev,
        _ => baml.sys.panic("expected CdpEventOther"),
    };
    assert.equal(baml.json.stringify(other.raw), `{"ok":true}`);
    let roundtripped = baml.json.decode<CdpEventMessage>(baml.json.stringify(custom_msg));
    assert.equal(roundtripped, custom_msg);

    let raw_response = `{"id":1,"result":{"frameId":"F1"}}`;
    let response_msg = cdp_types.decode_message<CdpEventMessage>(raw_response);
    let resp = match (response_msg) {
        let r: cdp_types.Response => r,
        _ => baml.sys.panic("expected cdp_types.Response"),
    };
    assert.equal(resp.id.value, 1)
}

test "REVISION constants, formatting, ordering, and protocol versions" {
    assert.equal(CHROMIUM_REVISION, 1727723);
    assert.equal(root.revision.CHROMIUM_REVISION, 1727723);
    assert.equal(REVISION, CURRENT_REVISION);
    assert.equal(REVISION, root.revision.Revision.new(1727723));
    assert.equal(REVISION.to_string(), "v0.0.1727723");
    assert.equal(`${REVISION}`, "v0.0.1727723");

    let older = root.revision.Revision.new(1000000);
    let newer = root.revision.Revision.new(2000000);
    assert.is_true(older < REVISION);
    assert.is_true(REVISION < newer);
    assert.equal(REVISION.cmp(CURRENT_REVISION), baml.ops.Ordering.Equal);

    assert.equal(root.browser_protocol.VERSION, "1.3");
    assert.equal(root.js_protocol.VERSION, "1.3")
}

test "CookieParam conversion and Runtime exception/stack trace formatting" {
    let cookie = root.browser_protocol.network.CookieParam {
        name: "session",
        value: "secret",
        url: "https://example.com",
        domain: "example.com",
        path: "/",
        secure: true,
    };
    let delete_params = delete_cookies_from_cookie(cookie);
    assert.equal(delete_params.identifier(), "Network.deleteCookies");
    assert.equal(delete_params.name, "session");
    assert.equal(delete_params.url, "https://example.com");
    assert.equal(delete_params.domain, "example.com");
    assert.equal(delete_params.path, "/");
    assert.equal(delete_params.partition_key, null);

    let stack = root.js_protocol.runtime.StackTrace {
        description: "async task",
        call_frames: [
            root.js_protocol.runtime.CallFrame {
                function_name: "run",
                script_id: "1",
                url: "https://example.com/app.js",
                line_number: 10,
                column_number: 4,
            },
        ],
    };
    assert.equal(
        format_stack_trace(stack),
        "async task\nrun@https://example.com/app.js:10:4\n",
    );

    let details = root.js_protocol.runtime.ExceptionDetails {
        exception_id: 1,
        text: "Uncaught ReferenceError",
        line_number: 10,
        column_number: 4,
        stack_trace: stack,
    };
    assert.equal(
        format_exception_details(details),
        "10:4: Uncaught ReferenceError\nasync task\nrun@https://example.com/app.js:10:4\n",
    );

    let details_no_stack = root.js_protocol.runtime.ExceptionDetails {
        exception_id: 2,
        text: "SyntaxError",
        line_number: 0,
        column_number: 1,
    };
    assert.equal(
        format_exception_details(details_no_stack),
        "0:1: SyntaxError\n",
    )
}

// Port of `generated_code_is_fresh` from `lib/cdp/protocol/tests/generate.rs`.
test "PDL generation parity: all 18 generated files are fresh" {
    let generated = cdp_pdl.generate_baml_protocol(
        _pdl_path("browser_protocol.pdl"),
        _pdl_path("js_protocol.pdl"),
    );
    assert.equal(generated.length(), 18);

    let protocol_src_dir = _protocol_src_dir();
    for (let rel_path in generated.keys()) {
        let expected = generated.get(rel_path) ?? baml.sys.panic(`missing generated ${rel_path}`);
        let disk_path = baml.path.join([protocol_src_dir, rel_path]);
        assert.is_true(baml.fs.exists(disk_path));
        let on_disk = baml.fs.read(disk_path);
        assert.equal(_strip_whitespace(on_disk), _strip_whitespace(expected));
    }
}
