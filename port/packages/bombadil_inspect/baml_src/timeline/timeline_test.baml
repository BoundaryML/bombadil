function _tl_time(us: int) -> bombadil_schema.Time {
    bombadil_schema.Time.from_micros(us) catch (e) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

function _tl_entry(
    us: int,
    heap_used: int,
    res_ts: float,
    thread_time: float,
    violations: bombadil_schema.PropertyViolation[] = [],
) -> bombadil_schema.browser.BrowserTraceEntry {
    bombadil_schema.browser.BrowserTraceEntry {
        timestamp: _tl_time(us),
        action: if (us > 0) {
            bombadil_schema.browser.BrowserActionWait {}
        } else {
            null
        },
        state: bombadil_schema.browser.BrowserStateSummary {
            url: "https://example.com",
            screenshot: "/api/screenshots/1/0.png",
            resources: bombadil_schema.browser.Resources {
                js_heap_used: heap_used,
                js_heap_total: heap_used,
                dom_nodes: 10,
                documents: 1,
                js_event_listeners: 2,
                layout_objects: 5,
                timestamp: res_ts,
                thread_time: thread_time,
                task_duration: 0.0,
                script_duration: 0.0,
            },
        },
        snapshots: [],
        violations: violations,
    }
}

testset "timeline" {
    test "format_bytes formats all units including sub-10 whole digits" {
        assert.equal(format_bytes(0), "0B");
        assert.equal(format_bytes(512), "512B");
        assert.equal(format_bytes(1024), "1.0K");
        assert.equal(format_bytes(1536), "1.5K");
        assert.equal(format_bytes(2560), "2.5K");
        assert.equal(format_bytes(10 * 1024), "10K");
        assert.equal(format_bytes(5 * 1024 * 1024), "5.0M");
        assert.equal(format_bytes(10 * 1024 * 1024), "10M");
        assert.equal(format_bytes(50 * 1024 * 1024), "50M");
        assert.equal(format_bytes(100 * 1024 * 1024 * 1024), "100G");
        assert.equal(format_bytes(10 * 1024 * 1024 * 1024 * 1024), "10T")
    }

    test "format_percent formats normalized ratios" {
        assert.equal(format_percent(0.0), "0%");
        assert.equal(format_percent(0.5), "50%");
        assert.equal(format_percent(0.456), "46%");
        assert.equal(format_percent(1.0), "100%")
    }

    test "build_timeline_data computes offsets, heap, clamped CPU, and x_max" {
        let entries = [
            _tl_entry(1_000_000, 2_000_000, 10.0, 1.0),
            _tl_entry(2_000_000, 4_000_000, 12.0, 2.0), // wall=2.0, cpu=1.0 -> 0.5
            _tl_entry(3_000_000, 6_000_000, 12.0, 3.0), // wall=0.0 -> 0.0
            _tl_entry(5_000_000, 8_000_000, 13.0, 6.0), // wall=1.0, cpu=3.0 -> clamped 1.0
        ];
        let data = build_timeline_data(entries, _tl_time(1_000_000));
        assert.equal(data.x_max, 4_000_000.0);
        assert.equal(data.series_heap.length(), 4);
        assert.equal(data.series_heap[0], FloatPoint {
            x: 0.0,
            y: 2_000_000.0,
        });
        assert.equal(data.series_heap[3], FloatPoint {
            x: 4_000_000.0,
            y: 8_000_000.0,
        });
        assert.equal(data.series_cpu[0].y, 0.0);
        assert.approx_equal(data.series_cpu[1].y, 0.5, 0.0001);
        assert.equal(data.series_cpu[2].y, 0.0);
        assert.equal(data.series_cpu[3].y, 1.0)
    }

    test "build_timeline_data returns null x_max when total span is zero" {
        let entries = [_tl_entry(1_000_000, 1_000_000, 1.0, 0.0)];
        let data = build_timeline_data(entries, _tl_time(1_000_000));
        assert.equal(data.x_max, null)
    }

    test "compute_heap_y_max rounds cleanly to 1x/5x/10x order with 1M floor" {
        assert.equal(compute_heap_y_max([]), null);
        assert.equal(compute_heap_y_max([FloatPoint { x: 0.0, y: 0.0 }]), null);
        // Sub-1M value clamps up to 1M
        assert.equal(
            compute_heap_y_max([
                FloatPoint {
                    x: 1.0,
                    y: 500_000.0,
                },
            ]),
            M,
        );
        // 5 MB -> value_in_unit = 5, order = 10, normalized = 0.5 <= 1 -> 10M
        assert.equal(
            compute_heap_y_max([FloatPoint { x: 1.0, y: 5.0 * M }]),
            10.0 * M,
        );
        // 25 MB -> value_in_unit = 25, order = 10, normalized = 2.5 <= 5 -> 50M
        assert.equal(
            compute_heap_y_max([
                FloatPoint {
                    x: 1.0,
                    y: 25.0 * M,
                },
            ]),
            50.0 * M,
        );
        // 75 MB -> value_in_unit = 75, order = 10, normalized = 7.5 > 5 -> 100M
        assert.equal(
            compute_heap_y_max([
                FloatPoint {
                    x: 1.0,
                    y: 75.0 * M,
                },
            ]),
            100.0 * M,
        )
    }

    test "select_index_at_x maps left, interior, and right clicks to exact transitions" {
        // 4 entries at 0s, 1s, 3s, 4s; total width = 456 -> axis_x_width = 400 (24..424).
        let entries = [
            _tl_entry(0, 1_000_000, 0.0, 0.0),
            _tl_entry(1_000_000, 2_000_000, 1.0, 0.5),
            _tl_entry(3_000_000, 3_000_000, 3.0, 1.0),
            _tl_entry(4_000_000, 4_000_000, 4.0, 1.5),
        ];
        let data = build_timeline_data(entries, _tl_time(0));
        let width = 456.0;
        // Left of chart -> first transition (index 1)
        assert.equal(select_index_at_x(data, width, 0.0), 1);
        assert.equal(select_index_at_x(data, width, SPACING_LEFT), 1);
        // Inside [0s, 1s): x = 24 + 0.125 * 400 = 74 -> index 1
        assert.equal(select_index_at_x(data, width, 74.0), 1);
        // Inside [1s, 3s): x = 24 + 0.5 * 400 = 224 -> index 2
        assert.equal(select_index_at_x(data, width, 224.0), 2);
        // Inside [3s, 4s): x = 24 + 0.875 * 400 = 374 -> index 3
        assert.equal(select_index_at_x(data, width, 374.0), 3);
        // Right of chart -> last transition (index 3)
        assert.equal(select_index_at_x(data, width, 424.0), 3);
        assert.equal(select_index_at_x(data, width, 999.0), 3)
    }

    test "render_line_chart returns empty for zero-only series and renders polyline otherwise" {
        let empty_html = render_line_chart(LineChartProps {
            name: "CPU",
            series: [FloatPoint { x: 0.0, y: 0.0 }, FloatPoint { x: 1.0, y: 0.0 }],
            width: 456.0,
            height: 60.0,
            print_y: format_percent,
            x_max: 1.0,
            y_max: 1.0,
        });
        assert.equal(empty_html, "");

        let html = render_line_chart(LineChartProps {
            name: "CPU",
            series: [
                FloatPoint { x: 0.0, y: 0.0 },
                FloatPoint { x: 10.0, y: 0.5 },
            ],
            width: 456.0,
            height: 100.0,
            print_y: format_percent,
            x_max: 10.0,
            y_max: 1.0,
        });
        assert.contains(html, `<text class="label">CPU</text>`);
        assert.contains(html, `<text class="tick-label max">100%</text>`);
        assert.contains(html, `<text class="tick-label min">0%</text>`);
        assert.contains(html, `points="0,100 400,50"`)
    }

    test "render_timescale spans exact action seconds without 1000x unit mismatch (#171)" {
        let pv = bombadil_schema.PropertyViolation {
            name: "p",
            violation: bombadil_schema.ViolationFalse {
                time: _tl_time(6_000_000),
                condition: "ok",
                snapshots: [],
            },
        };
        let html = render_timescale(TimescaleProps {
            series: [
                ViolationPoint {
                    x: 0.0,
                    violations: [],
                },
                ViolationPoint {
                    x: 6_000_000.0,
                    violations: [pv],
                },
                ViolationPoint {
                    x: 12_000_000.0,
                    violations: [],
                },
            ],
            width: 456.0,
            height: TIMESCALE_HEIGHT,
            x_max: 12_000_000.0,
            x_max_time: baml.time.Duration.from_microseconds(12_000_000),
        });
        // 5 ticks for 12s: 00:00, 00:03, 00:06, 00:09, 00:12
        assert.contains(html, `>00:00</text>`);
        assert.contains(html, `>00:03</text>`);
        assert.contains(html, `>00:06</text>`);
        assert.contains(html, `>00:09</text>`);
        assert.contains(html, `>00:12</text>`);
        assert.contains(html, `<title>1 violations in state</title>`);
        assert.contains(html, `transform="translate(200, 11)"`)
    }

    test "render_timeline guards invalid selected_index and renders full SVG when sized" {
        let entries = [
            _tl_entry(0, 5_000_000, 0.0, 0.0),
            _tl_entry(2_000_000, 10_000_000, 2.0, 1.0),
            _tl_entry(4_000_000, 15_000_000, 4.0, 2.0),
        ];
        // selected_index == 0 -> empty
        assert.equal(
            render_timeline(TimelineProps.new(entries, _tl_time(0), 0)),
            "",
        );
        // selected_index out of bounds -> empty
        assert.equal(
            render_timeline(TimelineProps.new(entries, _tl_time(0), 5)),
            "",
        );

        // No container size -> wrapper div without SVG
        let unsized = render_timeline(TimelineProps.new(entries, _tl_time(0), 1));
        assert.equal(
            unsized,
            `<div class="timeline" data-observe-size="timeline"></div>`,
        );

        // Sized -> full SVG with Heap, CPU, Timescale, and cursor over [2s, 4s]
        let sized = render_timeline(TimelineProps.new(
            entries,
            _tl_time(0),
            2,
            container_size = root.container_size.Size.new(456.0, 200.0),
        ));
        assert.contains(sized, `<svg class="timeline" viewBox="0 0 456 200"`);
        assert.contains(sized, `<text class="label">Heap</text>`);
        assert.contains(sized, `<text class="label">CPU</text>`);
        assert.contains(sized, `<g class="timescale"`);
        assert.contains(sized, `<g transform="translate(224, 0)" class="cursor">`);
        assert.contains(sized, `width="200"`)
    }

    test "build_timeline_data handles negative wall time and negative thread delta" {
        let entries = [
            _tl_entry(0, 1_000_000, 10.0, 5.0),
            _tl_entry(1_000_000, 1_000_000, 9.0, 6.0), // wall < 0 -> 0.0
            _tl_entry(2_000_000, 1_000_000, 11.0, 4.0), // cpu < 0 -> clamped 0.0
        ];
        let data = build_timeline_data(entries, _tl_time(0));
        assert.equal(data.series_cpu[1].y, 0.0);
        assert.equal(data.series_cpu[2].y, 0.0)
    }

    test "compute_heap_y_max scales cleanly for GB and TB ranges" {
        assert.equal(
            compute_heap_y_max([FloatPoint { x: 1.0, y: 2.0 * G }]),
            10.0 * G,
        );
        assert.equal(
            compute_heap_y_max([
                FloatPoint {
                    x: 1.0,
                    y: 30.0 * G,
                },
            ]),
            50.0 * G,
        );
        assert.equal(
            compute_heap_y_max([FloatPoint { x: 1.0, y: 2.0 * T }]),
            10.0 * T,
        )
    }

    test "select_index_at_x returns null for empty or single-entry traces" {
        let empty = build_timeline_data([], _tl_time(0));
        assert.equal(select_index_at_x(empty, 400.0, 100.0), null);

        let single = build_timeline_data([_tl_entry(0, 100, 0.0, 0.0)], _tl_time(0));
        assert.equal(select_index_at_x(single, 400.0, 100.0), null)
    }

    test "render_line_chart uses data_max when y_max override is null" {
        let html = render_line_chart(LineChartProps {
            name: "Custom",
            series: [
                FloatPoint { x: 0.0, y: 0.0 },
                FloatPoint { x: 10.0, y: 0.5 },
            ],
            width: 456.0,
            height: 100.0,
            print_y: format_percent,
            x_max: 10.0,
            y_max: null,
        });
        assert.contains(html, `<text class="tick-label max">50%</text>`);
        assert.contains(html, `points="0,100 400,0"`)
    }
}
