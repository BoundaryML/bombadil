function _sd_time(us: int) -> bombadil_schema.Time {
    bombadil_schema.Time.from_micros(us) catch (e) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

function _sd_entry(
    snapshots: bombadil_schema.Snapshot[],
    violations: bombadil_schema.PropertyViolation[],
) -> bombadil_schema.browser.BrowserTraceEntry {
    bombadil_schema.browser.BrowserTraceEntry {
        timestamp: _sd_time(1_000_000),
        action: null,
        state: bombadil_schema.browser.BrowserStateSummary {
            url: "https://example.com",
            screenshot: "/api/screenshots/1/0.png",
            resources: bombadil_schema.browser.Resources {
                js_heap_used: 0,
                js_heap_total: 0,
                dom_nodes: 0,
                documents: 0,
                js_event_listeners: 0,
                layout_objects: 0,
                timestamp: 0.0,
                thread_time: 0.0,
                task_duration: 0.0,
                script_duration: 0.0,
            },
        },
        snapshots: snapshots,
        violations: violations,
    }
}

testset "state_details" {
    test "is_json_inline identifies scalars and empty collections" {
        assert.is_true(is_json_inline(null));
        assert.is_true(is_json_inline(true));
        assert.is_true(is_json_inline(123));
        assert.is_true(is_json_inline("abc"));
        assert.is_true(is_json_inline([]));
        assert.is_true(is_json_inline({}));
        assert.is_true(!is_json_inline([1]));
        assert.is_true(!is_json_inline({ "a": 1 }))
    }

    test "render_json respects literal_strings option" {
        let lit = render_json("hello", JsonRenderOptions.literal());
        assert.equal(
            lit,
            `<code class="json-literal" title="hello">&quot;hello&quot;</code>`,
        );

        let printable = render_json("hello", JsonRenderOptions.printable());
        assert.equal(printable, `<span class="json-string">hello</span>`);

        let ctrl = render_json("a\rb", JsonRenderOptions.printable());
        assert.equal(
            ctrl,
            `<code class="json-literal" title="a\rb">&quot;a\\rb&quot;</code>`,
        )
    }

    test "render_json renders empty and nested arrays and sorted objects" {
        assert.equal(
            render_json([], JsonRenderOptions.literal()),
            `<code class="json-literal">[]</code>`,
        );
        assert.equal(
            render_json({}, JsonRenderOptions.literal()),
            `<code class="json-literal">{}</code>`,
        );
        let obj: baml.json.json = { "b": [1, 2], "a": "ok" };
        let html = render_json(obj, JsonRenderOptions.literal());
        assert.equal(
            html,
            `<dl class="json-object"><div class="json-entry inline"><dt>a</dt><dd><code class="json-literal" title="ok">&quot;ok&quot;</code></dd></div><div class="json-entry"><dt>b</dt><dd><ul class="json-array"><li><code class="json-literal">1</code></li><li><code class="json-literal">2</code></li></ul></dd></div></dl>`,
        )
    }

    test "render_json supports interactive path collapse for arrays and objects" {
        let val: baml.json.json = { "items": [10, 20, 30], "meta": { "x": 1, "y": 2 } };
        let collapsed: map<string, bool> = { "root.items": true, "root.meta": true };
        let html = render_json(
            val,
            JsonRenderOptions.literal(),
            collapsed_paths = collapsed,
            path = "root",
        );
        assert.contains(
            html,
            `<code class="json-literal json-collapsed" data-json-path="root.items">[… 3 items]</code>`,
        );
        assert.contains(
            html,
            `<code class="json-literal json-collapsed" data-json-path="root.meta">{… 2 keys}</code>`,
        )
    }

    test "render_state_details renders clean empty state" {
        let entry = _sd_entry([], []);
        let html = render_state_details(StateDetailsProps.new(entry, _sd_time(0), role = "before"));
        assert.contains(html, `<summary>Violations (0)</summary><ol></ol>`);
        assert.contains(
            html,
            `<summary>Snapshots</summary><dl class="snapshots"></dl>`,
        );
        assert.is_true(!html.includes(`has-violations`));
        assert.is_true(!html.includes(`url(#violation)`))
    }

    test "render_state_details renders violations with background SVG and markup" {
        let pv = bombadil_schema.PropertyViolation {
            name: "no_crash<1>",
            violation: bombadil_schema.ViolationFalse {
                time: _sd_time(1_000_000),
                condition: "alive",
                snapshots: [],
            },
        };
        let entry = _sd_entry([], [pv]);
        let html = render_state_details(StateDetailsProps.new(
            entry,
            _sd_time(0),
            role = "after",
            container_size = root.container_size.Size.new(320.0, 90.0),
        ));
        assert.contains(html, `class="has-violations"`);
        assert.contains(
            html,
            `<rect width="320" height="90" fill="url(#violation)" />`,
        );
        assert.contains(html, `<summary>Violations (1)</summary>`);
        assert.contains(
            html,
            `<div class="violation-name">no_crash&lt;1&gt;:</div><p><code>!(alive)</code></p>`,
        )
    }

    test "render_state_details renders named and unnamed snapshots with collapse support" {
        let snaps = [
            bombadil_schema.Snapshot {
                index: 0,
                name: null,
                value: 42,
                time: _sd_time(1_000_000),
                excluded: false,
            },
            bombadil_schema.Snapshot {
                index: 1,
                name: "state",
                value: { "k": "v" },
                time: _sd_time(1_000_000),
                excluded: false,
            },
        ];
        let entry = _sd_entry(snaps, []);
        let expanded = render_state_details(StateDetailsProps.new(
            entry,
            _sd_time(0),
            role = "before",
            violations_open = false,
            snapshots_open = true,
        ));
        assert.contains(
            expanded,
            `<dt>&lt;unnamed&gt;</dt><dd><code class="json-literal">42</code></dd>`,
        );
        assert.contains(
            expanded,
            `<dt data-json-path="before:snapshot:1">state</dt>`,
        );
        assert.contains(
            expanded,
            `<details open data-details-pane="before" data-details-section="snapshots">`,
        );

        let collapsed_map: map<string, bool> = { "before:snapshot:1": true };
        let collapsed = render_state_details(StateDetailsProps.new(
            entry,
            _sd_time(0),
            role = "before",
            snapshots_open = true,
            collapsed_paths = collapsed_map,
        ));
        assert.contains(collapsed, `{… 1 keys}`)
    }
}
