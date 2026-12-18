function _app_time(us: int) -> bombadil_schema.Time {
    bombadil_schema.Time.from_micros(us) catch (e) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

function _app_entry(
    us: int,
    screenshot: string,
    action: bombadil_schema.browser.BrowserAction?,
    heap: int,
    res_ts: float,
    thread_time: float,
    snapshots: bombadil_schema.Snapshot[] = [],
    violations: bombadil_schema.PropertyViolation[] = [],
) -> bombadil_schema.browser.BrowserTraceEntry {
    bombadil_schema.browser.BrowserTraceEntry {
        timestamp: _app_time(us),
        action: action,
        state: bombadil_schema.browser.BrowserStateSummary {
            url: "https://app.test",
            screenshot: screenshot,
            resources: bombadil_schema.browser.Resources {
                js_heap_used: heap,
                js_heap_total: heap,
                dom_nodes: 20,
                documents: 1,
                js_event_listeners: 3,
                layout_objects: 8,
                timestamp: res_ts,
                thread_time: thread_time,
                task_duration: 0.0,
                script_duration: 0.0,
            },
        },
        snapshots: snapshots,
        violations: violations,
    }
}

function _sample_trace() -> bombadil_schema.browser.BrowserTraceEntry[] {
    let click = bombadil_schema.browser.BrowserActionClick {
        fingerprint: bombadil_schema.browser.Fingerprint {
            tag: "button",
            text_content: "Save",
        },
        point: bombadil_schema.Point { x: 200.0, y: 100.0 },
    };
    let pv = bombadil_schema.PropertyViolation {
        name: "saved_ok",
        violation: bombadil_schema.ViolationFalse {
            time: _app_time(4_000_000),
            condition: "saved == true",
            snapshots: [],
        },
    };
    let snap = bombadil_schema.Snapshot {
        index: 0,
        name: "form",
        value: { "dirty": true },
        time: _app_time(2_000_000),
        excluded: false,
    };
    [
        _app_entry(0, "/api/screenshots/1/0.png", null, 4_000_000, 0.0, 0.0),
        _app_entry(
            2_000_000,
            "/api/screenshots/1/1.png",
            click,
            8_000_000,
            2.0,
            1.0,
            snapshots = [snap],
        ),
        _app_entry(
            4_000_000,
            "/api/screenshots/1/2.png",
            bombadil_schema.browser.BrowserActionWait {},
            12_000_000,
            4.0,
            2.0,
            violations = [pv],
        ),
    ]
}

testset "app_state_and_reducer" {
    test "AppState.new initializes with 1-based selected_index and Loading status" {
        let s = AppState.new();
        assert.equal(s.selected_index, 1);
        assert.equal(s.load_status, LoadStatus.Loading);
        assert.equal(s.entry_count(), 0);
        assert.equal(s.test_start(), null);
        assert.equal(s.before_entry(), null);
        assert.equal(s.after_entry(), null);
        assert.is_true(s.before_violations_open);
        assert.is_true(!s.before_snapshots_open);
        assert.is_true(s.after_violations_open);
        assert.is_true(!s.after_snapshots_open)
    }

    test "reduce ActionLoadTrace loads trace, flags metadata, and schedules autoscroll" {
        let s0 = AppState.new();
        let s1 = reduce(s0, ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: true,
            trace_error: "truncated at state 3",
        });
        assert.equal(s1.load_status, LoadStatus.Ready);
        assert.equal(s1.entry_count(), 3);
        assert.equal(s1.selected_index, 1);
        assert.is_true(s1.unfinished);
        assert.equal(s1.trace_error, "truncated at state 3");
        assert.equal(s1.autoscroll.pending_index, 1);
        assert.equal(
            s1.before_entry()?.state.screenshot,
            "/api/screenshots/1/0.png",
        );
        assert.equal(
            s1.after_entry()?.state.screenshot,
            "/api/screenshots/1/1.png",
        );
        assert.not_null(s1.selected_action())
    }

    test "reduce ActionAppendTraceEntry supports live SSE updates" {
        let s0 = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: true,
            trace_error: null,
        });
        let live_entry = _app_entry(
            6_000_000,
            "/api/screenshots/1/3.png",
            bombadil_schema.browser.BrowserActionReload {},
            16_000_000,
            6.0,
            3.0,
        );
        let s1 = reduce(s0, ActionAppendTraceEntry { entry: live_entry });
        assert.equal(s1.entry_count(), 4);
        let s2 = reduce(s1, ActionSelectIndex { index: 3 });
        assert.equal(
            s2.after_entry()?.state.screenshot,
            "/api/screenshots/1/3.png",
        )
    }

    test "reduce ActionLoadError records error state" {
        let s = reduce(AppState.new(), ActionLoadError {
            message: "network failed",
        });
        assert.equal(s.load_status, LoadStatus.Error);
        assert.equal(s.error_message, "network failed");
        assert.contains(render_app_html(s), "Error: network failed")
    }

    test "reduce ActionSelectIndex, SelectPrev, SelectNext clamp bounds and track autoscroll" {
        let s0 = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: false,
            trace_error: null,
        });
        let s1 = reduce(s0, ActionSelectPrev {});
        assert.equal(s1.selected_index, 1);

        let s2 = reduce(s1, ActionSelectNext {});
        assert.equal(s2.selected_index, 2);
        assert.equal(s2.autoscroll.pending_index, 2);

        let s3 = reduce(s2, ActionSelectNext {});
        assert.equal(s3.selected_index, 2);

        let s4 = reduce(s3, ActionSelectIndex { index: 99 });
        assert.equal(s4.selected_index, 2);

        let s5 = reduce(s4, ActionConsumeAutoscroll {});
        assert.equal(s5.autoscroll.pending_index, null)
    }

    test "reduce timeline mouse down, move, and up scrubs selection only while dragging" {
        let s0 = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: false,
            trace_error: null,
        });
        let s1 = reduce(s0, ActionResizeContainer {
            container_id: "timeline",
            width: 456.0,
            height: 200.0,
        });
        // Move before mouse down does nothing
        let s_ignored = reduce(s1, ActionTimelineMouseMove { client_x: 350.0 });
        assert.equal(s_ignored.selected_index, 1);
        assert.is_true(!s_ignored.is_timeline_dragging);

        // Mouse down in second half selects index 2
        let s_down = reduce(s1, ActionTimelineMouseDown { client_x: 350.0 });
        assert.is_true(s_down.is_timeline_dragging);
        assert.equal(s_down.selected_index, 2);

        // Dragging back to left selects index 1
        let s_drag = reduce(s_down, ActionTimelineMouseMove { client_x: 50.0 });
        assert.equal(s_drag.selected_index, 1);

        // Mouse up stops dragging
        let s_up = reduce(s_drag, ActionTimelineMouseUp {});
        assert.is_true(!s_up.is_timeline_dragging);
        let s_after = reduce(s_up, ActionTimelineMouseMove { client_x: 350.0 });
        assert.equal(s_after.selected_index, 1)
    }

    test "reduce toggles details sections and JSON collapse paths" {
        let s0 = AppState.new();
        let s1 = reduce(s0, ActionToggleDetailsSection {
            pane: "before",
            section: "snapshots",
            open: true,
        });
        assert.is_true(s1.before_snapshots_open);

        let s2 = reduce(s1, ActionToggleDetailsSection {
            pane: "after",
            section: "violations",
            open: false,
        });
        assert.is_true(!s2.after_violations_open);

        let s3 = reduce(s2, ActionToggleJsonPath {
            path: "after:snapshot:0",
        });
        assert.equal(s3.collapsed_json_paths.get("after:snapshot:0"), true);

        let s4 = reduce(s3, ActionToggleJsonPath {
            path: "after:snapshot:0",
        });
        assert.equal(s4.collapsed_json_paths.get("after:snapshot:0"), false)
    }

    test "decode_trace_json and decode_trace_entry_json roundtrip valid JSON" {
        let entry_json = `{"timestamp":1000000,"action":"Reload","state":{"url":"https://example.com","screenshot":"/api/screenshots/1/0.png","resources":{"js_heap_used":1024,"js_heap_total":2048,"dom_nodes":5,"documents":1,"js_event_listeners":0,"layout_objects":2,"timestamp":1.0,"thread_time":0.2,"task_duration":0.1,"script_duration":0.05}},"snapshots":[],"violations":[]}`;
        let single = decode_trace_entry_json(entry_json);
        assert.equal(single.state.url, "https://example.com");
        assert.equal(
            single.action,
            bombadil_schema.browser.BrowserActionReload {},
        );

        let arr = decode_trace_json(`[${entry_json}]`);
        assert.equal(arr.length(), 1);
        assert.equal(arr[0].state.resources.js_heap_used, 1024)
    }

    test "decode_trace_json throws on malformed JSON" {
        let failed = false;
        let empty: bombadil_schema.browser.BrowserTraceEntry[] = [];
        decode_trace_json("not json") catch (e) {
            baml.json.ParseError => {
                failed = true;
                empty
            },
            baml.json.DecodeError => {
                failed = true;
                empty
            },
        };
        assert.is_true(failed)
    }

    test "render_loading_html matches index.html loading markup" {
        assert.equal(
            render_loading_html(),
            `<p class="loading"><span>Loading <strong>bombadil inspect</strong>...</span></p>`,
        )
    }

    test "render_app_html renders complete interactive inspector grid" {
        let s = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: true,
            trace_error: null,
        });
        let s = reduce(s, ActionResizeContainer {
            container_id: "timeline",
            width: 456.0,
            height: 200.0,
        });
        let s = reduce(s, ActionResizeContainer {
            container_id: "screenshot-before",
            width: 400.0,
            height: 300.0,
        });
        let s = reduce(s, ActionScreenshotLoaded {
            role: "before",
            natural_width: 800.0,
            natural_height: 600.0,
        });
        let s = reduce(s, ActionResizeActionItem {
            index: 1,
            width: 240.0,
            height: 52.0,
        });
        let html = render_app_html(s);

        // SVG pattern defs
        assert.contains(html, `<pattern id="dither"`);
        assert.contains(html, `<pattern id="violation"`);
        // Header and status
        assert.contains(html, `<h1>Bombadil Inspect</h1>`);
        assert.contains(html, `<span class="status">Unfinished trace</span>`);
        // Actions pane with selected dither & Click details
        assert.contains(html, `<li class="selected"><button data-action-index="1">`);
        assert.contains(html, `<rect width="240" height="52" fill="url(#dither)" />`);
        assert.contains(html, `<span class="action-name">Click</span>`);
        // Before screenshot has annotation overlay; after screenshot does not
        assert.contains(html, `<svg class="annotation">`);
        assert.contains(html, `src="/api/screenshots/1/0.png"`);
        assert.contains(html, `src="/api/screenshots/1/1.png"`);
        // Footer timeline has ticks 00:00..00:04 matching final action time
        assert.contains(html, `<svg class="timeline" viewBox="0 0 456 200"`);
        assert.contains(html, `>00:00</text>`);
        assert.contains(html, `>00:04</text>`)
    }

    test "reduce ActionLoadTrace clamps selected_index when reloaded trace is shorter" {
        let s0 = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: false,
            trace_error: null,
        });
        let s1 = reduce(s0, ActionSelectIndex { index: 2 });
        assert.equal(s1.selected_index, 2);

        let shorter = [_sample_trace()[0], _sample_trace()[1]];
        let s2 = reduce(s1, ActionLoadTrace {
            entries: shorter,
            unfinished: false,
            trace_error: null,
        });
        assert.equal(s2.selected_index, 1)
    }

    test "reduce ActionAppendTraceEntry initializes trace when initially null" {
        let entry = _sample_trace()[0];
        let s = reduce(AppState.new(), ActionAppendTraceEntry { entry: entry });
        assert.equal(s.load_status, LoadStatus.Ready);
        assert.equal(s.entry_count(), 1);
        assert.equal(s.test_start(), entry.timestamp)
    }

    test "reduce ActionSelectIndex clamps negative index to zero" {
        let s = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: false,
            trace_error: null,
        });
        let clamped = reduce(s, ActionSelectIndex { index: -5 });
        assert.equal(clamped.selected_index, 0)
    }

    test "decode_trace_entry_json throws DecodeError on invalid schema" {
        let decoded_err = false;
        let fallback = _sample_trace()[0];
        decode_trace_entry_json(`{"timestamp":0}`) catch (e) {
            baml.json.DecodeError => {
                decoded_err = true;
                fallback
            },
            baml.json.ParseError => fallback,
        };
        assert.is_true(decoded_err)
    }

    test "render_app_html joins unfinished and truncated status messages" {
        let s = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: true,
            trace_error: "corrupt record",
        });
        assert.contains(
            render_app_html(s),
            `<span class="status">Unfinished trace · Truncated: corrupt record</span>`,
        )
    }

    test "embedded assets expose HTML, CSS, and thin WASM DOM bridge JS" {
        assert.contains(INDEX_HTML, `<title>Bombadil Inspect</title>`);
        assert.contains(INDEX_HTML, `<link rel="stylesheet" href="/style.css" />`);
        assert.contains(
            INDEX_HTML,
            `<script type="module" src="/inspect.js"></script>`,
        );
        assert.contains(STYLE_CSS, `--color-heritage-purple`);
        assert.contains(CLIENT_JS, `/inspect_wasm.mjs`);
        assert.contains(CLIENT_JS, `/api/trace`);
        assert.contains(CLIENT_JS, `wasm_load_trace`);
        assert.contains(CLIENT_JS, `wasm_dispatch`);
        assert.is_true(!CLIENT_JS.includes("/api/ui/action"));
        assert.is_true(!CLIENT_JS.includes("KEY_NAMES"));
        assert.is_true(!CLIENT_JS.includes("formatDuration"));
        assert.is_true(!CLIENT_JS.includes("renderTimeline"))
    }

    test "wasm_load_trace, wasm_dispatch, and wasm_load_error drive stateful client UI" {
        _reset_wasm_store();
        let e0 = `{"timestamp":0,"action":null,"state":{"url":"https://example.com/","screenshot":"/api/screenshots/1/0.jpeg","resources":{"js_heap_used":0,"js_heap_total":0,"dom_nodes":0,"documents":0,"js_event_listeners":0,"layout_objects":0,"timestamp":0.0,"thread_time":0.0,"task_duration":0.0,"script_duration":0.0}},"snapshots":[],"violations":[]}`;
        let e1 = `{"timestamp":2000000,"action":"Reload","state":{"url":"https://example.com/next","screenshot":"/api/screenshots/1/1.jpeg","resources":{"js_heap_used":1536,"js_heap_total":2048,"dom_nodes":0,"documents":0,"js_event_listeners":0,"layout_objects":0,"timestamp":2.0,"thread_time":0.0,"task_duration":0.0,"script_duration":0.0}},"snapshots":[],"violations":[]}`;
        let e2 = `{"timestamp":4000000,"action":"Wait","state":{"url":"https://example.com/done","screenshot":"/api/screenshots/1/2.jpeg","resources":{"js_heap_used":4096,"js_heap_total":4096,"dom_nodes":0,"documents":0,"js_event_listeners":0,"layout_objects":0,"timestamp":4.0,"thread_time":0.0,"task_duration":0.0,"script_duration":0.0}},"snapshots":[],"violations":[]}`;

        let loaded = wasm_load_trace(
            `[${e0},${e1},${e2}]`,
            unfinished = false,
            trace_error = null,
        );
        assert.equal(loaded.selected_index, 1);
        assert.equal(loaded.entry_count, 3);
        assert.equal(loaded.autoscroll_index, 1);
        assert.contains(loaded.html, `<span class="action-name">Reload</span>`);

        let next = wasm_dispatch(
            `[{"type":"resize_container","container_id":"timeline","width":456,"height":200},{"type":"select_next"}]`,
        );
        assert.equal(next.selected_index, 2);
        assert.equal(next.autoscroll_index, 2);
        assert.contains(next.html, `<svg class="timeline" viewBox="0 0 456 200"`);
        assert.contains(
            next.html,
            `<li class="selected"><button data-action-index="2">`,
        );

        let err = wasm_load_error("HTTP 500");
        assert.contains(err.html, "Error: HTTP 500")
    }

    test "decode_ui_actions decodes single and batched actions and rejects invalid payloads" {
        let single = decode_ui_actions(`{"type":"select_next"}`);
        assert.equal(single.length(), 1);
        assert.is_true(single[0] is ActionSelectNext);

        let batch = decode_ui_actions(
            `[{"type":"resize_container","container_id":"timeline","width":456,"height":200},{"type":"select_index","index":2},{"type":"toggle_details_section","pane":"before","section":"snapshots","open":true},{"type":"toggle_json_path","path":"after:snapshot:0"}]`,
        );
        assert.equal(batch.length(), 4);
        assert.is_true(batch[0] is ActionResizeContainer);
        assert.is_true(batch[1] is ActionSelectIndex);
        assert.is_true(batch[2] is ActionToggleDetailsSection);
        assert.is_true(batch[3] is ActionToggleJsonPath);

        let bad_kind = false;
        let empty: AppAction[] = [];
        let _ = decode_ui_actions(`{"type":"nope"}`) catch (_) {
            baml.errors.InvalidArgument => {
                bad_kind = true;
                empty
            },
        };
        assert.is_true(bad_kind)
    }

    test "apply_ui_actions reduces state, consumes autoscroll, and renders HTML" {
        let s0 = reduce(AppState.new(), ActionLoadTrace {
            entries: _sample_trace(),
            unfinished: false,
            trace_error: null,
        });
        let (let s1, let resp1) = render_ui_response(s0);
        assert.equal(resp1.selected_index, 1);
        assert.equal(resp1.entry_count, 3);
        assert.equal(resp1.autoscroll_index, 1);
        assert.equal(s1.autoscroll.pending_index, null);
        assert.contains(resp1.html, `<span class="action-name">Click</span>`);

        let actions = decode_ui_actions(
            `[{"type":"resize_container","container_id":"timeline","width":456,"height":200},{"type":"select_next"}]`,
        );
        let (let s2, let resp2) = apply_ui_actions(s1, actions);
        assert.equal(s2.selected_index, 2);
        assert.equal(resp2.selected_index, 2);
        assert.equal(resp2.autoscroll_index, 2);
        assert.contains(resp2.html, `<svg class="timeline" viewBox="0 0 456 200"`)
    }
}
