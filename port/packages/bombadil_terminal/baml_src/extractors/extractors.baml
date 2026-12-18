// Terminal specification extractor runner backed by `boa_js.JsRuntime`.
// Port of `lib/bombadil-terminal/src/extractors.rs`.

function _flush_console_logs(runtime: boa_js.JsRuntime) -> void throws never {
    for (let entry in runtime.drain_console_logs()) {
        match (entry.level) {
            boa_js.ConsoleLevel.Log => log.info(entry.message),
            boa_js.ConsoleLevel.Warn => log.warn(entry.message),
            boa_js.ConsoleLevel.Error => log.error(entry.message),
        }
    }
}

function _decode_partial_snapshot(
    raw: baml.json.json,
    time: bombadil_schema.Time,
) -> bombadil_schema.Snapshot throws bombadil.driver.DriverError {
    let obj = match (raw) {
        let m: map<string, baml.json.json> => m,
        _ => throw bombadil.driver.DriverError.new("expected object for extractor snapshot"),
    };
    let index_raw = obj.get("index")
        ?? throw bombadil.driver.DriverError.new("extractor snapshot missing `index`");
    let index = baml.json.to<int>(index_raw) catch (e) {
        baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
    };
    let name: string? = if (obj.has("name") && obj["name"] != null) {
        baml.json.to<string>(obj["name"]) catch (e) {
            baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
        }
    } else {
        null
    };
    let value: baml.json.json = if (obj.has("value")) {
        obj["value"]
    } else {
        null
    };
    let excluded = if (obj.has("excluded")) {
        baml.json.to<bool>(obj["excluded"]) catch (e) {
            baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
        }
    } else {
        false
    };
    bombadil_schema.Snapshot {
        index: index,
        name: name,
        value: value,
        time: time,
        excluded: excluded,
    }
}

/// Evaluates terminal specification `extract(...)` callbacks in an embedded Boa JS context.
class Extractors {
    _runtime: boa_js.JsRuntime,

    /// Initializes a fresh Boa runtime and evaluates the bundled specification code.
    function initialize(bundle_code: string) -> Extractors throws bombadil.driver.DriverError {
        let runtime = boa_js.JsRuntime.new() catch (e) {
            let je: boa_js.JsError =>
                throw bombadil.driver.DriverError.new(`Boa build: ${je.to_string()}`),
        };
        runtime.load_bombadil_runtime(bundle_code) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(runtime);
                throw bombadil.driver.DriverError.new(je.to_string());
            },
        };
        _flush_console_logs(runtime);
        Extractors { _runtime: runtime }
    }

    /// Runs every registered extractor against `state` and returns timestamped `Snapshot`s.
    /// Passes `state.frame` zero-copy into `boa_js` (`RustObject::get::<GridSnapshot>()`)
    /// so Boa reads rows lazily straight out of the shared `Arc<GridSnapshot>` without copying.
    function run_extractors(self, state: root.state.TerminalState) -> bombadil_schema.Snapshot[]
        throws bombadil.driver.DriverError
    {
        let time = bombadil_schema.Time.from_system_time(state.timestamp);
        let result_json = self._runtime.run_terminal_extractors(
            state.frame,
            root.js.exit_status_to_js_json(state.exit_status),
            root.js.last_action_to_js_json(state.last_action),
        ) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(self._runtime);
                throw bombadil.driver.DriverError.new(je.to_string());
            },
        };
        _flush_console_logs(self._runtime);
        let items = match (result_json) {
            let arr: baml.json.json[] => arr,
            _ => throw bombadil.driver.DriverError.new("runExtractors did not return a JSON array"),
        };
        items.map((item) -> { _decode_partial_snapshot(item, time) })
    }
}

testset "extractors" {
    test "runs_terminal_extractors_against_state" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const row0 = extract((state) => state.grid.rowText(0).trimEnd());
            export const cellCount = extract((state) => state.grid.row(0).length);
            export const cursorPos = extract((state) => ({
                row: state.cursor.position.row,
                col: state.cursor.position.column,
                style: state.cursor.visualStyle,
            }));
            export const exited = extract((state) => state.exitStatus);
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);

        let extractors = Extractors.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 5,
            rows: 1,
        };
        let style = bombadil_schema.terminal.TerminalStyle.default();
        let grid = bombadil_schema.terminal.TerminalGrid.from_cells(size, [
            bombadil_schema.terminal.TerminalCellOccupied {
                contents: "h",
                wide: false,
                style: style,
            },
            bombadil_schema.terminal.TerminalCellOccupied {
                contents: "i",
                wide: false,
                style: style,
            },
            bombadil_schema.terminal.TerminalCellEmpty { style: style },
            bombadil_schema.terminal.TerminalCellEmpty { style: style },
            bombadil_schema.terminal.TerminalCellEmpty { style: style },
        ]);
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            grid,
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 5,
                rows: 0,
            }),
            0,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 2, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Underline,
                color: bombadil_schema.terminal.TerminalColorRgb { r: 1, g: 2, b: 3 },
            },
            bombadil_schema.terminal.ProcessExitStatus {
                signal: null,
                code: 0,
            },
            root.state.TerminalAction.type_text("hi"),
            null,
        );

        let snapshots = extractors.run_extractors(state);
        assert.equal(snapshots.length(), 4);
        assert.equal(snapshots[0].value, "hi");
        assert.equal(snapshots[1].value, 5);
        assert.equal(snapshots[2].value, {
            "row": 0,
            "col": 2,
            "style": "Underline",
        });
        assert.equal(snapshots[3].value, { "code": 0, "signal": null })
    }

    test "extractor_receives_scroll_offset_and_last_action" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const offset = extract((state) => state.scrollOffset);
            export const lastAct = extract((state) => state.lastAction);
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);
        let extractors = Extractors.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 4,
            rows: 1,
        };
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 4,
                rows: 0,
            }),
            12,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 0, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            root.state.TerminalAction.click(1, 2),
            null,
        );
        let snapshots = extractors.run_extractors(state);
        assert.equal(snapshots.length(), 2);
        assert.equal(snapshots[0].value, 12);
        assert.equal(snapshots[1].value, { "Click": { "row": 1, "column": 2 } })
    }

    test "extractor_out_of_bounds_row_returns_undefined" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const oobText = extract((state) => state.grid.rowText(99) === undefined);
            export const oobRow = extract((state) => state.grid.row(99) === undefined);
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);
        let extractors = Extractors.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 4,
            rows: 1,
        };
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 4,
                rows: 0,
            }),
            0,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 0, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            null,
            null,
        );
        let snapshots = extractors.run_extractors(state);
        assert.equal(snapshots[0].value, true);
        assert.equal(snapshots[1].value, true)
    }

    test "extractor_console_logging_does_not_fail" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const ping = extract((state) => {
                console.log("extractor info");
                console.warn("extractor warn");
                return state.grid.size.columns;
            });
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);
        let extractors = Extractors.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 8,
            rows: 1,
        };
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 8,
                rows: 0,
            }),
            0,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 0, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            null,
            null,
        );
        let snapshots = extractors.run_extractors(state);
        assert.equal(snapshots.length(), 1);
        assert.equal(snapshots[0].value, 8)
    }

    test "initialize_rejects_invalid_js_bundle" {
        let failed = {
            Extractors.initialize("function broken(");
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        assert.is_true(failed)
    }

    test "decode_partial_snapshot_rejects_missing_index" {
        let failed = {
            _decode_partial_snapshot({ "name": "x", "value": 1 }, bombadil_schema.Time.epoch());
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        assert.is_true(failed)
    }
}
