function _ss_entry(src: string) -> bombadil_schema.browser.BrowserTraceEntry {
    bombadil_schema.browser.BrowserTraceEntry {
        timestamp: bombadil_schema.Time.epoch(),
        action: null,
        state: bombadil_schema.browser.BrowserStateSummary {
            url: "https://example.com",
            screenshot: src,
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
        snapshots: [],
        violations: [],
    }
}

testset "screenshot" {
    test "ContainTransform chooses limiting scale factor" {
        // Width-limited: 400/1000 = 0.4 vs 600/500 = 1.2 -> 0.4
        let w_limited = ContainTransform.new(400.0, 600.0, 1000.0, 500.0);
        assert.approx_equal(w_limited.scale, 0.4, 0.0001);

        // Height-limited: 1000/1000 = 1.0 vs 250/500 = 0.5 -> 0.5
        let h_limited = ContainTransform.new(1000.0, 250.0, 1000.0, 500.0);
        assert.approx_equal(h_limited.scale, 0.5, 0.0001)
    }

    test "action_point extracts coordinates for pointer and scroll actions" {
        let p = bombadil_schema.Point { x: 42.0, y: 84.0 };
        let fp = bombadil_schema.browser.Fingerprint { tag: "a" };
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionClick {
                fingerprint: fp,
                point: p,
            }),
            p,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionDoubleClick {
                fingerprint: fp,
                point: p,
                delay_millis: null,
            }),
            p,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionHover {
                fingerprint: fp,
                point: p,
            }),
            p,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionScroll {
                origin: p,
                delta: bombadil_schema.Point { x: 0.0, y: 100.0 },
            }),
            p,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionScrollUp {
                origin: p,
                distance: 50.0,
            }),
            p,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionScrollDown {
                origin: p,
                distance: 50.0,
            }),
            p,
        )
    }

    test "action_point returns null for non-pointer actions" {
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionBack {}),
            null,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionWait {}),
            null,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionTypeText {
                text: "hi",
                delay_millis: null,
            }),
            null,
        );
        assert.equal(
            action_point(bombadil_schema.browser.BrowserActionPressKey { code: 13 }),
            null,
        )
    }

    test "render_annotation_svg builds evenodd spotlight path and circle" {
        let svg = render_annotation_svg(
            400.0,
            200.0,
            bombadil_schema.Point { x: 200.0, y: 100.0 },
            0.5,
        );
        // Scaled: x=100, y=50, r=20, x-r=80, d=40.
        assert.contains(
            svg,
            `d="M0,0H400V200H0Z M80,50 a20,20 0 1,0 40,0 a20,20 0 1,0 -40,0Z"`,
        );
        assert.contains(
            svg,
            `<circle cx="100" cy="50" r="20" fill="none" stroke="var(--color-selected)" stroke-width="3" />`,
        )
    }

    test "render_screenshot without measured sizes omits style and overlay" {
        let html = render_screenshot(
            ScreenshotProps.new(_ss_entry("/api/screenshots/1/0.jpeg"), role = "before"),
        );
        assert.contains(
            html,
            `<div class="screenshot" data-observe-size="screenshot-before">`,
        );
        assert.contains(
            html,
            `<div class="img-container"><img src="/api/screenshots/1/0.jpeg"`,
        );
        assert.is_true(!html.includes(`style="`));
        assert.is_true(!html.includes(`class="annotation"`))
    }

    test "render_screenshot with sizes and Click renders style and annotation overlay" {
        let click = bombadil_schema.browser.BrowserActionClick {
            fingerprint: bombadil_schema.browser.Fingerprint { tag: "button" },
            point: bombadil_schema.Point { x: 400.0, y: 200.0 },
        };
        let html = render_screenshot(ScreenshotProps.new(
            _ss_entry("/api/screenshots/1/0.png?a=1&b=2"),
            role = "before",
            action = click,
            container_size = root.container_size.Size.new(500.0, 500.0),
            natural_size = root.container_size.Size.new(1000.0, 500.0),
        ));
        assert.contains(html, `style="width: 500px; height: 250px;"`);
        assert.contains(html, `src="/api/screenshots/1/0.png?a=1&amp;b=2"`);
        assert.contains(html, `<svg class="annotation">`);
        assert.contains(html, `<circle cx="200" cy="100" r="20"`)
    }

    test "render_screenshot with sizes and non-point action renders style without overlay" {
        let html = render_screenshot(ScreenshotProps.new(
            _ss_entry("/api/screenshots/1/1.png"),
            role = "after",
            action = bombadil_schema.browser.BrowserActionReload {},
            container_size = root.container_size.Size.new(400.0, 300.0),
            natural_size = root.container_size.Size.new(800.0, 600.0),
        ));
        assert.contains(html, `style="width: 400px; height: 300px;"`);
        assert.is_true(!html.includes(`class="annotation"`))
    }
}
