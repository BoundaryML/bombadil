function _make_time(us: int) -> bombadil_schema.Time {
    bombadil_schema.Time.from_micros(us) catch (e) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

function _empty_resources() -> bombadil_schema.browser.Resources {
    bombadil_schema.browser.Resources {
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
    }
}

function _make_entry(
    us: int,
    action: bombadil_schema.browser.BrowserAction?,
) -> bombadil_schema.browser.BrowserTraceEntry {
    bombadil_schema.browser.BrowserTraceEntry {
        timestamp: _make_time(us),
        action: action,
        state: bombadil_schema.browser.BrowserStateSummary {
            url: "https://example.com",
            screenshot: "/api/screenshots/1/0.png",
            resources: _empty_resources(),
        },
        snapshots: [],
        violations: [],
    }
}

function _button_fp(text: string? = "Submit") -> bombadil_schema.browser.Fingerprint {
    bombadil_schema.browser.Fingerprint {
        tag: "button",
        text_content: text,
    }
}

testset "actions" {
    test "format_point formats coordinates with one decimal" {
        assert.equal(
            format_point(bombadil_schema.Point { x: 10.0, y: 20.56 }),
            "10.0, 20.6",
        );
        assert.equal(
            format_point(bombadil_schema.Point { x: -1.24, y: 0.0 }),
            "-1.2, 0.0",
        )
    }

    test "format_action_display handles Back, Forward, Reload, Wait" {
        let back = format_action_display(bombadil_schema.browser.BrowserActionBack {});
        assert.equal(back.header_html, `<span class="action-name">Back</span>`);
        assert.equal(back.details, null);

        let fwd = format_action_display(bombadil_schema.browser.BrowserActionForward {});
        assert.equal(fwd.header_html, `<span class="action-name">Forward</span>`);
        assert.equal(fwd.details, null);

        let reload = format_action_display(bombadil_schema.browser.BrowserActionReload {});
        assert.equal(
            reload.header_html,
            `<span class="action-name">Reload</span>`,
        );
        assert.equal(reload.details, null);

        let wait = format_action_display(bombadil_schema.browser.BrowserActionWait {});
        assert.equal(wait.header_html, `<span class="action-name">Wait</span>`);
        assert.equal(wait.details, null)
    }

    test "format_action_display handles Click, DoubleClick, Hover" {
        let pt = bombadil_schema.Point { x: 12.34, y: 56.78 };
        let click = format_action_display(bombadil_schema.browser.BrowserActionClick {
            fingerprint: _button_fp(text = "Go"),
            point: pt,
        });
        assert.equal(
            click.header_html,
            `<span class="action-name">Click</span><span class="element-tag">&lt;<span class="element-name">button</span> /&gt;</span>`,
        );
        assert.equal(click.details, [
            ActionDetail {
                name: "Position",
                value: "12.3, 56.8",
            },
            ActionDetail {
                name: "Content",
                value: `"Go"`,
            },
        ]);

        let dbl = format_action_display(bombadil_schema.browser.BrowserActionDoubleClick {
            fingerprint: _button_fp(text = null),
            point: pt,
            delay_millis: 50,
        });
        assert.contains(dbl.header_html, "Double-click");
        assert.equal(dbl.details, [
            ActionDetail {
                name: "Position",
                value: "12.3, 56.8",
            },
            ActionDetail {
                name: "Content",
                value: `""`,
            },
        ]);

        let hover = format_action_display(bombadil_schema.browser.BrowserActionHover {
            fingerprint: _button_fp(text = "Menu"),
            point: pt,
        });
        assert.contains(hover.header_html, "Hover")
    }

    test "format_action_display handles TypeText with escaping" {
        let disp = format_action_display(bombadil_schema.browser.BrowserActionTypeText {
            text: "a\"<b>\n",
            delay_millis: null,
        });
        assert.equal(
            disp.header_html,
            `<span class="action-name">Type</span><span class="text">&quot;a\\&quot;&lt;b&gt;\\n&quot;</span>`,
        );
        assert.equal(disp.details, [
            ActionDetail {
                name: "Text",
                value: `"a\\"<b>\\n"`,
            },
        ])
    }

    test "format_action_display handles PressKey known and unknown codes" {
        let enter =
            format_action_display(bombadil_schema.browser.BrowserActionPressKey { code: 13 });
        assert.equal(
            enter.header_html,
            `<span class="action-name">Press</span><span>Enter</span>`,
        );
        assert.equal(enter.details, [
            ActionDetail {
                name: "Code",
                value: "13",
            },
        ]);

        let unknown =
            format_action_display(bombadil_schema.browser.BrowserActionPressKey { code: 255 });
        assert.equal(
            unknown.header_html,
            `<span class="action-name">Press</span><span>Unknown</span>`,
        )
    }

    test "format_action_display handles Scroll, ScrollUp, ScrollDown" {
        let scroll = format_action_display(bombadil_schema.browser.BrowserActionScroll {
            origin: bombadil_schema.Point { x: 100.0, y: 200.0 },
            delta: bombadil_schema.Point { x: 0.0, y: -120.5 },
        });
        assert.equal(
            scroll.header_html,
            `<span class="action-name">Scroll</span>`,
        );
        assert.equal(scroll.details, [
            ActionDetail {
                name: "Origin",
                value: "100.0, 200.0",
            },
            ActionDetail {
                name: "Delta",
                value: "0.0, -120.5",
            },
        ]);

        let up = format_action_display(bombadil_schema.browser.BrowserActionScrollUp {
            origin: bombadil_schema.Point { x: 10.0, y: 20.0 },
            distance: 150.0,
        });
        assert.equal(up.header_html, `<span class="action-name">Scroll up</span>`);
        assert.equal(up.details, [
            ActionDetail {
                name: "Origin",
                value: "10.0, 20.0",
            },
            ActionDetail {
                name: "Distance",
                value: "150px",
            },
        ]);

        let down = format_action_display(bombadil_schema.browser.BrowserActionScrollDown {
            origin: bombadil_schema.Point { x: 10.0, y: 20.0 },
            distance: 75.5,
        });
        assert.equal(
            down.header_html,
            `<span class="action-name">Scroll down</span>`,
        );
        assert.equal(down.details, [
            ActionDetail {
                name: "Origin",
                value: "10.0, 20.0",
            },
            ActionDetail {
                name: "Distance",
                value: "75.5px",
            },
        ])
    }

    test "format_action_display handles SetFileInputFiles, MouseDrag, SetViewport, Custom" {
        let files = format_action_display(bombadil_schema.browser.BrowserActionSetFileInputFiles {
            selector: "input[type=file]",
            files: ["a.png", "b.png"],
        });
        assert.equal(
            files.header_html,
            `<span class="action-name">Set file input</span>`,
        );
        assert.equal(files.details, [
            ActionDetail {
                name: "Selector",
                value: "input[type=file]",
            },
            ActionDetail {
                name: "Files",
                value: "2 file(s)",
            },
        ]);

        let drag = format_action_display(bombadil_schema.browser.BrowserActionMouseDrag {
            from: bombadil_schema.Point { x: 1.0, y: 2.0 },
            to: bombadil_schema.Point { x: 30.0, y: 40.0 },
            steps: 5,
            delay_millis: 10,
        });
        assert.equal(
            drag.header_html,
            `<span class="action-name">Mouse drag</span>`,
        );
        assert.equal(drag.details, [
            ActionDetail {
                name: "From",
                value: "1.0, 2.0",
            },
            ActionDetail {
                name: "To",
                value: "30.0, 40.0",
            },
            ActionDetail {
                name: "Steps",
                value: "5",
            },
            ActionDetail {
                name: "Delay",
                value: "10ms",
            },
        ]);

        let vp = format_action_display(bombadil_schema.browser.BrowserActionSetViewport {
            width: 1280,
            height: 720,
        });
        assert.equal(
            vp.header_html,
            `<span class="action-name">Set viewport</span>`,
        );
        assert.equal(vp.details, [
            ActionDetail {
                name: "Size",
                value: "1280x720",
            },
        ]);

        let custom = format_action_display(bombadil_schema.browser.BrowserActionCustom {
            name: "login<user>",
            arguments: ["alice", 42],
        });
        assert.equal(
            custom.header_html,
            `<span class="action-name">login&lt;user&gt;</span>`,
        );
        assert.equal(custom.details, [
            ActionDetail {
                name: "Arguments",
                value: `["alice", 42]`,
            },
        ])
    }

    test "render_action_entry returns empty string when action is null" {
        let e = _make_entry(0, null);
        assert.equal(render_action_entry(_make_time(0), e, 0, true), "")
    }

    test "render_action_entry hides details and dither when unselected, shows when selected" {
        let t0 = _make_time(1_000_000);
        let e = _make_entry(2_250_000, bombadil_schema.browser.BrowserActionPressKey {
            code: 32,
        });
        let unsel = render_action_entry(t0, e, 1, false);
        assert.is_true(!unsel.includes(`class="selected"`));
        assert.is_true(!unsel.includes(`<table class="details">`));
        assert.is_true(!unsel.includes(`url(#dither)`));
        assert.contains(unsel, `00:01.250`);

        let sel = render_action_entry(
            t0,
            e,
            1,
            true,
            container_size = root.container_size.Size.new(280.0, 64.0),
        );
        assert.contains(sel, `<li class="selected">`);
        assert.contains(sel, `<rect width="280" height="64" fill="url(#dither)" />`);
        assert.contains(
            sel,
            `<table class="details"><tr><th>Code</th><td>32</td></tr></table>`,
        )
    }

    test "render_actions_list handles empty and multi-entry traces" {
        assert.equal(render_actions_list(ActionsListProps.new([], 1)), "");
        let trace = [
            _make_entry(1_000_000, null),
            _make_entry(2_000_000, bombadil_schema.browser.BrowserActionBack {}),
            _make_entry(3_500_000, bombadil_schema.browser.BrowserActionReload {}),
        ];
        let html = render_actions_list(ActionsListProps.new(trace, 2));
        assert.contains(html, `<ol data-autoscroll-list="actions">`);
        assert.contains(html, `<button data-action-index="1">`);
        assert.contains(html, `<li class="selected"><button data-action-index="2">`);
        assert.contains(html, `00:02.500`)
    }

    test "render_action_entry clamps timestamp earlier than test_start to zero" {
        let e = _make_entry(500_000, bombadil_schema.browser.BrowserActionWait {});
        let html = render_action_entry(_make_time(1_000_000), e, 1, false);
        assert.contains(html, `>00:00.000</time>`)
    }

    test "format_action_display escapes HTML in element tag and empty custom args" {
        let click = format_action_display(bombadil_schema.browser.BrowserActionClick {
            fingerprint: bombadil_schema.browser.Fingerprint {
                tag: "x<y>",
                text_content: "a & b",
            },
            point: bombadil_schema.Point { x: 0.0, y: 0.0 },
        });
        assert.contains(
            click.header_html,
            `<span class="element-name">x&lt;y&gt;</span>`,
        );

        let custom_empty = format_action_display(bombadil_schema.browser.BrowserActionCustom {
            name: "noop",
            arguments: [],
        });
        assert.equal(custom_empty.details, [
            ActionDetail {
                name: "Arguments",
                value: "[]",
            },
        ]);

        let zero_files = format_action_display(
            bombadil_schema.browser.BrowserActionSetFileInputFiles {
                selector: "#upload",
                files: [],
            },
        );
        assert.equal(zero_files.details, [
            ActionDetail {
                name: "Selector",
                value: "#upload",
            },
            ActionDetail {
                name: "Files",
                value: "0 file(s)",
            },
        ])
    }
}
