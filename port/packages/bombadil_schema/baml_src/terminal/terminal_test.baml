// Tests for root.terminal (including port of Rust hegel test in terminal.rs).

function _base_terminal_summary_json() -> map<string, baml.json.json> {
    {
        "scroll_offset": 0,
        "cursor": {
            "position": { "column": 0, "row": 0 },
            "visible": true,
            "blinking": false,
            "visual_style": "Block",
            "color": "None",
        },
        "exit_status": null,
    }
}

test "state_summary_step_model_is_optional" {
    let k1 = root.schema.ActionKey.new(0x0011223344556677n);
    let k2 = root.schema.ActionKey.new(0xfedcba9876543210n);
    let action_cases: (root.schema.ActionKey, float)[]?[] = [null, [], [(k1, 0.5), (k2, 0.5)]];
    let taken_cases: root.schema.ActionKey?[] = [null, k2];

    for (let actions in action_cases) {
        for (let taken in taken_cases) {
            let written = _base_terminal_summary_json();
            if let acts: (root.schema.ActionKey, float)[] = actions {
                written.set("actions_available", baml.json.from(acts));
            }
            if let tk: root.schema.ActionKey = taken {
                written.set("action_taken", baml.json.from(tk));
            }
            let summary = baml.json.to<TerminalStateSummary>(written);
            assert.equal(summary.actions_available, actions);
            assert.equal(summary.action_taken, taken);
            let rewritten = root._json_expect_object(baml.json.from(summary));
            assert.equal(
                rewritten.get("actions_available"),
                written.get("actions_available"),
            );
            assert.equal(rewritten.get("action_taken"), written.get("action_taken"));
            assert.equal(rewritten.has("exit_status"), true);
            assert.equal(rewritten["exit_status"], null);
        }
    }
}

test "terminal_action all 5 variants serde json wire format" {
    let all: TerminalAction[] = [
        TerminalActionTypeText { text: "ls -la\n" },
        TerminalActionResize {
            size: TerminalSize {
                columns: 80,
                rows: 24,
            },
        },
        TerminalActionClick { row: 3, column: 12 },
        TerminalActionScrollUp {},
        TerminalActionScrollDown {},
    ];

    assert.equal(
        baml.json.stringify(TerminalActionScrollUp {}),
        `{"ScrollUp":{}}`,
    );
    assert.equal(
        baml.json.stringify(TerminalActionScrollDown {}),
        `{"ScrollDown":{}}`,
    );

    for (let action in all) {
        let s = baml.json.stringify(action);
        assert.equal(baml.json.decode<TerminalAction>(s), action);
    }
}

test "terminal_size and terminal_grid indexing and mutation" {
    let size = TerminalSize {
        columns: 4,
        rows: 3,
    };
    assert.equal(size.cell_count(), 12);

    let grid = TerminalGrid.with_size(size);
    assert.equal(grid.iter().length(), 12);
    assert.equal(grid[(0, 0)], TerminalCellEmpty {
        style: TerminalStyle.default(),
    });

    let occupied = TerminalCellOccupied {
        contents: "A",
        wide: false,
        style: TerminalStyle.default(),
    };
    grid.set(2, 3, occupied);
    assert.equal(grid[(2, 3)], occupied);
    assert.equal(grid.get(2, 3), occupied);

    let grid2 = TerminalGrid.from_cells(size, grid.iter());
    assert.equal(grid2, grid);
    assert.equal(
        baml.json.decode<TerminalGrid>(baml.json.stringify(grid)),
        grid,
    );

    let ranged = TerminalSizeOf<(int, int)> {
        columns: (40, 120),
        rows: (10, 50),
    };
    assert.equal(ranged.columns.0, 40)
}

test "terminal_grid panics on mismatched cell count and out-of-bounds" {
    let size = TerminalSize {
        columns: 2,
        rows: 2,
    };
    let bad_from_cells = false;
    TerminalGrid.from_cells(size, []) catch (p) {
        baml.panics.Panic => {
            bad_from_cells = true;
            TerminalGrid.with_size(size)
        },
    };
    assert.is_true(bad_from_cells);

    let grid = TerminalGrid.with_size(size);
    let oob_read = false;
    grid[(2, 0)] catch (p) {
        baml.panics.Panic => {
            oob_read = true;
            TerminalCellEmpty {
                style: TerminalStyle.default(),
            }
        },
    };
    assert.is_true(oob_read)
}

test "terminal_cell and terminal_color serde json wire format" {
    let style = TerminalStyle {
        foreground_color: TerminalColorRgb {
            r: 255,
            g: 128,
            b: 0,
        },
        background_color: TerminalColorPalette { index: 16 },
        underline_color: TerminalColorNone {},
        underline: TerminalUnderline.Curly,
        attributes: TerminalAttributes.bold() | TerminalAttributes.italic(),
    };

    assert.equal(baml.json.stringify(TerminalColorNone {}), `"None"`);
    assert.equal(
        baml.json.stringify(TerminalColorPalette { index: 7 }),
        `{"Palette":7}`,
    );
    assert.equal(
        baml.json.stringify(TerminalColorRgb { r: 1, g: 2, b: 3 }),
        `{"RGB":{"r":1,"g":2,"b":3}}`,
    );

    let cells: TerminalCell[] = [
        TerminalCellOccupied {
            contents: "🚀",
            wide: true,
            style: style,
        },
        TerminalCellEmpty {
            style: TerminalStyle.default(),
        },
        TerminalCellContinuation { style: style },
    ];
    for (let cell in cells) {
        assert.equal(
            baml.json.decode<TerminalCell>(baml.json.stringify(cell)),
            cell,
        );
    }

    let bad_palette = baml.json.decode<TerminalColor>(`{"Palette":256}`) catch (e) {
        baml.json.DecodeError => null,
    };
    assert.equal(bad_palette, null)
}

test "terminal_attributes bitflags operations and json integer format" {
    let a = TerminalAttributes.empty();
    assert.is_true(a.is_empty());
    assert.equal(a.bits(), 0);

    a.insert(TerminalAttributes.bold());
    a.insert(TerminalAttributes.italic());
    a.insert(TerminalAttributes.overline());
    assert.is_true(a.contains(TerminalAttributes.bold()));
    assert.is_true(a.contains(TerminalAttributes.overline()));
    assert.is_true(
        a.intersects(TerminalAttributes.bold() | TerminalAttributes.dim()),
    );

    a.remove(TerminalAttributes.bold());
    assert.equal(a.contains(TerminalAttributes.bold()), false);

    a.toggle(TerminalAttributes.blink());
    assert.is_true(a.contains(TerminalAttributes.blink()));
    a.set(TerminalAttributes.blink(), false);
    assert.equal(a.contains(TerminalAttributes.blink()), false);

    let combo = TerminalAttributes.bold()
        | TerminalAttributes.italic()
        | TerminalAttributes.blink()
        | TerminalAttributes.inverse()
        | TerminalAttributes.strikethrough()
        | TerminalAttributes.dim()
        | TerminalAttributes.invisible()
        | TerminalAttributes.overline();
    assert.is_true(combo.is_all());
    assert.equal(combo, TerminalAttributes.all());
    assert.equal(combo.complement(), TerminalAttributes.empty());
    assert.equal(combo & TerminalAttributes.dim(), TerminalAttributes.dim());
    assert.equal(
        combo ^ TerminalAttributes.dim(),
        combo.difference(TerminalAttributes.dim()),
    );

    assert.equal(TerminalAttributes.from_bits(255), TerminalAttributes.all());
    assert.equal(TerminalAttributes.from_bits(256), null);
    assert.equal(TerminalAttributes.from_bits(-1), null);
    assert.equal(
        TerminalAttributes.from_bits_truncate(257),
        TerminalAttributes.bold(),
    );

    let attrs = TerminalAttributes.bold() | TerminalAttributes.strikethrough();
    assert.equal(baml.json.stringify(attrs), "17");
    assert.equal(baml.json.decode<TerminalAttributes>("17"), attrs);
    let bad = baml.json.decode<TerminalAttributes>("300") catch (e) {
        baml.json.DecodeError => null,
    };
    assert.equal(bad, null)
}

test "terminal enums exit_status and terminal_trace_entry roundtrip" {
    let exit = ProcessExitStatus {
        signal: "SIGTERM",
        code: 143,
    };
    assert.equal(
        baml.json.decode<ProcessExitStatus>(baml.json.stringify(exit)),
        exit,
    );

    let styles = [
        TerminalCursorVisualStyle.Bar,
        TerminalCursorVisualStyle.Block,
        TerminalCursorVisualStyle.Underline,
        TerminalCursorVisualStyle.BlockHollow,
        TerminalCursorVisualStyle.Unknown,
    ];
    for (let st in styles) {
        assert.equal(
            baml.json.decode<TerminalCursorVisualStyle>(baml.json.stringify(st)),
            st,
        );
    }

    let ansi = [ANSIColor.Black, ANSIColor.Default, ANSIColor.BrightWhite];
    for (let c in ansi) {
        assert.equal(baml.json.decode<ANSIColor>(baml.json.stringify(c)), c);
    }

    let entry: TerminalTraceEntry = root.schema.TraceEntry<TerminalAction, TerminalStateSummary> {
        timestamp: root.schema.Time.from_micros(500),
        action: TerminalActionClick { row: 1, column: 2 },
        state: baml.json.to<TerminalStateSummary>(_base_terminal_summary_json()),
        snapshots: [],
        violations: [],
    };
    assert.equal(
        baml.json.decode<TerminalTraceEntry>(baml.json.stringify(entry)),
        entry,
    )
}
