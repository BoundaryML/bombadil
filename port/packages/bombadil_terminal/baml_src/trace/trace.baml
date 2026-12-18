// Terminal traces: `trace.bin` files written by the terminal driver.
// Port of `lib/bombadil-terminal/src/trace.rs`.
//
// Each state's metadata is a `TerminalTraceEntry` (action, cursor, exit
// status, extractor snapshots, violations), and its payload is Ghostty's
// binary snapshot of the whole terminal (`GHOSTSNP`), holding the grid,
// scrollback and modes.

/// Conventional trace filename (`"trace.bin"`). Readers accept any name.
const TRACE_FILE_NAME: string = bombadil_trace.TRACE_FILE_NAME;

/// Error raised by terminal trace reading, writing, or snapshot rendering.
class TerminalTraceError {
    message: string,

    function new(message: string) -> TerminalTraceError throws never {
        TerminalTraceError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Streaming reader of terminal trace states.
type TerminalStates = bombadil_trace.StateReader<bombadil_schema.terminal.TerminalTraceEntry>;

/// Creates numbered `TerminalTraceWriter` files per fuzz run.
class TerminalOutputWriter {
    root_path: string,
    overwrite: bool,

    implements bombadil.driver.OutputWriter<
        root.state.TerminalAction,
        root.state.TerminalActionTemplate,
        root.state.TerminalState,
    > {
        type Writer = TerminalTraceWriter;

        function trace_writer(self, run_id: bombadil.driver.RunId) -> TerminalTraceWriter
            throws bombadil.driver.DriverError
        {
            let run_path = bombadil_trace.numbered_trace_path(self.root_path, run_id.value);
            TerminalTraceWriter.initialize(run_path, self.overwrite) catch (e) {
                let err: TerminalTraceError => throw bombadil.driver.DriverError.new(err.message),
            }
        }
    }
}

/// Asynchronous writer of `TerminalTraceEntry` states and Ghostty binary snapshots.
class TerminalTraceWriter {
    _inner: bombadil_trace.TraceFileWriter<bombadil_schema.terminal.TerminalTraceEntry>,

    /// Creates the trace file at `run_path`, replacing an existing file only
    /// when `overwrite` is set. Parent directories must exist.
    function initialize(run_path: string, overwrite: bool) -> TerminalTraceWriter
        throws TerminalTraceError
    {
        let writer = bombadil_trace.TraceFileWriter.create<
            bombadil_schema.terminal.TerminalTraceEntry,
        >(run_path, bombadil_trace.TraceDriverTerminal {}, overwrite) catch (e) {
            let err: bombadil_trace.TraceError => throw TerminalTraceError.new(err.to_string()),
        };
        TerminalTraceWriter { _inner: writer }
    }

    implements bombadil.driver.TraceWriter<
        root.state.TerminalAction,
        root.state.TerminalActionTemplate,
        root.state.TerminalState,
    > {
        function write(
            self,
            state: root.state.TerminalState,
            snapshots: bombadil_schema.Snapshot[],
            violations: bombadil.runner.PropertyViolation[],
            actions_available: bombadil.tree.Leaves<root.state.TerminalActionTemplate>,
            action_previous: bombadil.model.Picked<root.state.TerminalAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let last_action: bombadil_schema.terminal.TerminalAction? =
                if let picked: bombadil.model.Picked<root.state.TerminalAction> = action_previous {
                    picked.action.to_schema()
                } else {
                    null
                };
            let action_taken: bombadil_schema.ActionKey? = if let picked: bombadil.model.Picked<
                root.state.TerminalAction,
            > = action_previous {
                picked.template
            } else {
                null
            };
            let model = bombadil.model.StepModel.new<
                root.state.TerminalAction,
                root.state.TerminalActionTemplate,
            >(actions_available, action_taken);
            let entry = bombadil_schema.TraceEntry {
                timestamp: bombadil_schema.Time.from_system_time(state.timestamp),
                action: last_action,
                state: bombadil_schema.terminal.TerminalStateSummary {
                    scroll_offset: state.scroll_offset,
                    cursor: state.cursor,
                    exit_status: state.exit_status,
                    actions_available: model.actions_available,
                    action_taken: model.action_taken,
                },
                snapshots: [...snapshots],
                violations: violations.map((v) -> { v.to_schema() }),
            };
            self._inner.write_state(entry, state.terminal_snapshot) catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw bombadil.driver.DriverError.new(err.to_string()),
            };
        }

        function write_error(
            self,
            error: bombadil.model.StepError,
            action: bombadil.model.Picked<root.state.TerminalAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let schema_action: bombadil_schema.terminal.TerminalAction? =
                if let picked: bombadil.model.Picked<root.state.TerminalAction> = action {
                    picked.action.to_schema()
                } else {
                    null
                };
            let template_key: bombadil_schema.ActionKey? = if let picked: bombadil.model.Picked<
                root.state.TerminalAction,
            > = action {
                picked.template
            } else {
                null
            };
            self._inner.write_error(bombadil.model.TraceError {
                action: schema_action,
                action_template_key: template_key,
                error: error,
            }) catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw bombadil.driver.DriverError.new(err.to_string()),
            };
        }

        function finish(self) -> void throws bombadil.driver.DriverError {
            self._inner.finish() catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw bombadil.driver.DriverError.new(err.to_string()),
            };
        }
    }
}

/// Opens a terminal trace file, verifying it was written by the terminal driver.
function open_terminal_trace(path: string) -> TerminalStates throws TerminalTraceError {
    let reader = bombadil_trace
        .open_trace<bombadil_schema.terminal.TerminalTraceEntry>(path) catch (e) {
            let err: bombadil_trace.TraceError => throw TerminalTraceError.new(err.to_string()),
        };
    reader.expect_driver(bombadil_trace.TraceDriverTerminal {}) catch (e) {
        let err: bombadil_trace.TraceError => {
            reader.close();
            throw TerminalTraceError.new(err.to_string());
        },
    }
}

function _record_trace_entry(
    entry: bombadil_schema.terminal.TerminalTraceEntry,
    actions: bombadil.model.Recorded<bombadil_schema.terminal.TerminalAction>[],
    violations_earliest: map<string, int>,
) -> void throws never {
    if let action: bombadil_schema.terminal.TerminalAction = entry.action {
        actions.push(bombadil.model.Recorded {
            action: action,
            template: entry.state.action_taken,
        });
    }
    for (let violation in entry.violations) {
        if (!violations_earliest.has(violation.name)) {
            violations_earliest.set(violation.name, actions.length());
        }
    }
}

function _read_trailing_error_action(
    reader: TerminalStates,
) -> bombadil.model.Recorded<bombadil_schema.terminal.TerminalAction>? throws TerminalTraceError {
    let raw_error = reader.error<baml.json.json>() catch (e) {
        let err: bombadil_trace.TraceError => throw TerminalTraceError.new(err.to_string()),
    };
    if (raw_error == null) {
        return null;
    }
    let trace_err = bombadil.model
        .trace_error_from_json<bombadil_schema.terminal.TerminalAction>(raw_error) catch (e) {
            baml.json.DecodeError => throw TerminalTraceError.new(e.message),
        };
    trace_err.recorded()
}

/// Loads the actions of a terminal trace file and the earliest violation of each
/// property, for reproducing and shrinking.
function load_trace_actions(
    path: string,
) -> bombadil.shrink.TraceActions<bombadil_schema.terminal.TerminalAction>
    throws TerminalTraceError
{
    let actions: bombadil.model.Recorded<bombadil_schema.terminal.TerminalAction>[] = [];
    let violations_earliest: map<string, int> = {};
    let states = 0;

    let reader = open_terminal_trace(path).without_payloads();
    defer {
        reader.close();
    }

    while (true) {
        let maybe_state = reader.next_state() catch (e) {
            let err: bombadil_trace.TraceError => throw TerminalTraceError.new(err.to_string()),
        };
        let state = maybe_state ?? break;
        states += 1;
        _record_trace_entry(state.metadata, actions, violations_earliest);
    }

    if (states == 0) {
        throw TerminalTraceError.new(`${path} holds no states`);
    }

    if let recorded: bombadil.model.Recorded<
        bombadil_schema.terminal.TerminalAction,
    > = _read_trailing_error_action(reader) {
        actions.push(recorded);
    }

    bombadil.shrink.TraceActions {
        actions: actions,
        violations_earliest: violations_earliest,
    }
}

/// Renders the screen of a Ghostty binary terminal snapshot as text, one line per
/// row of the viewport, blank rows included. If `scroll_offset` is `null`, renders
/// the active screen at the bottom of scrollback. Trailing spaces are trimmed from
/// each line; colors and styles are emitted as ANSI escape sequences if `color` is set.
function render_screen(snapshot: uint8array, scroll_offset: int?, color: bool) -> string[]
    throws TerminalTraceError
{
    pty_ghostty.render_snapshot_screen(snapshot, scroll_offset, color) catch (e) {
        let err: pty_ghostty.TerminalError => throw TerminalTraceError.new(err.message),
    }
}

// ============================================================================
// Unit Tests (port of `trace.rs` `mod tests`)
// ============================================================================

function _test_state(terminal_snapshot: uint8array?) -> root.state.TerminalState throws never {
    let size = bombadil_schema.terminal.TerminalSize {
        columns: 10,
        rows: 2,
    };
    root.state.TerminalState.from_grids(
        baml.time.Instant.now(),
        bombadil_schema.terminal.TerminalGrid.with_size(size),
        bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
            columns: 10,
            rows: 0,
        }),
        3,
        bombadil_schema.terminal.TerminalCursor {
            position: bombadil_schema.terminal.TerminalCursorPosition { column: 5, row: 0 },
            visible: true,
            blinking: false,
            visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
            color: bombadil_schema.terminal.TerminalColorNone {},
        },
        null,
        null,
        terminal_snapshot,
    )
}

function _encode_test_snapshot(input: uint8array) -> uint8array throws pty_ghostty.TerminalError {
    let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
    terminal.set_continuation_max_bytes(1024);
    terminal.feed(input);
    terminal.encode_snapshot()
}

function _make_trace_state_json(action_json: string, violated: string[]) -> string throws never {
    let violations = violated
        .map((name) -> {
            `{"name":"${name}","violation":{"False":{"time":0,"condition":"c","snapshots":[]}}}`
        })
        .join(",");
    `{"timestamp":0,"action":${action_json},"state":{"scroll_offset":0,"cursor":{"position":{"column":0,"row":0},"visible":true,"blinking":false,"visual_style":"Block","color":"None"},"exit_status":null},"snapshots":[],"violations":[${violations}]}`
}

testset "trace" {
    test "test_trace_round_trip" {
        // End mid-escape-sequence so the snapshot has to carry it.
        let snap = _encode_test_snapshot("hello\u{001b}[3".to_utf8());
        let dir = baml.fs.make_temp_dir("bombadil-term-trace-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let action = root.state.TerminalAction.type_text("hi");
        let type_text = root.state.TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 8),
            ),
        );
        let scroll_up = root.state.TerminalActionTemplate.scroll_up();
        let type_text_key = bombadil.model
            .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(type_text);
        let scroll_up_key = bombadil.model
            .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(scroll_up);

        let writer = TerminalTraceWriter.initialize(path, false);
        let tree = bombadil.tree.Tree.branch([
            (1, bombadil.tree.Tree.leaf(type_text)),
            (1, bombadil.tree.Tree.leaf(scroll_up)),
        ]);
        writer.write(
            _test_state(snap),
            [],
            [],
            tree.leaves(),
            bombadil.model.Picked {
                action: action,
                template: type_text_key,
            },
        );
        writer.write(_test_state(null), [], [], tree.leaves(), null);
        writer.finish();

        let reader = open_terminal_trace(path);
        defer {
            reader.close();
        }
        let states = reader.collect_states();
        assert.is_true(reader.finished());
        assert.equal(states.length(), 2);
        assert.equal(
            states[0].metadata.action,
            bombadil_schema.terminal.TerminalActionTypeText { text: "hi" },
        );
        assert.equal(states[0].metadata.state.scroll_offset, 3);
        assert.equal(states[0].metadata.state.actions_available, [
            (type_text_key, 0.5),
            (scroll_up_key, 0.5),
        ]);
        assert.equal(states[0].metadata.state.action_taken, type_text_key);
        assert.equal(states[1].metadata.state.action_taken, null);
        assert.equal(states[1].payload, null);

        let restored_snapshot = states[0].payload ?? baml.sys.panic("missing snapshot payload");
        assert.equal(restored_snapshot, snap);
        let restored = pty_ghostty.GhosttyTerminal.from_snapshot(restored_snapshot);
        assert.equal(restored.cursor().col, 5);
        restored.feed(b"1mX");
        assert.equal(restored.cursor().col, 6)
    }

    // Written, loaded and reproduced: the action keeps its template,
    // though an earlier one accepts it too.
    test "test_reproduced_action_keeps_its_recorded_template" {
        let wide = root.state.TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 8),
            ),
        );
        let narrow = root.state.TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(2, 4),
            ),
        );
        let picked = bombadil.model.Picked {
            action: root.state.TerminalAction.type_text("hi"),
            template: bombadil.model
                .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(narrow),
        };
        let leaves = bombadil.tree.Tree.branch([
            (1, bombadil.tree.Tree.leaf(wide)),
            (1, bombadil.tree.Tree.leaf(narrow)),
        ])
        .leaves();

        let dir = baml.fs.make_temp_dir("bombadil-term-repro-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let writer = TerminalTraceWriter.initialize(path, false);
        writer.write(_test_state(null), [], [], leaves, null);
        writer.write(_test_state(null), [], [], leaves, picked);
        writer.finish();

        let actions = load_trace_actions(path).map_actions((a) -> {
            root.state.TerminalAction.from_schema(a)
        }).actions;
        let strategy = root.TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
            mode: root.TerminalTestModeReproduce { actions: actions },
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            states_seen: 0,
            quiet: true,
        };
        assert.equal(strategy.pick_action(leaves), picked)
    }

    // A sibling browser trace is neither a conflict nor cleanup material.
    test "test_leaves_sibling_browser_traces_alone" {
        let dir = baml.fs.make_temp_dir("bombadil-term-sibling-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let browser_trace = baml.path.join([dir, "trace.jsonl"]);
        baml.fs.write(browser_trace, "previous");
        let path = baml.path.join([dir, "arbitrary.custom"]);
        for (let overwrite in [false, true]) {
            let writer = TerminalTraceWriter.initialize(path, overwrite);
            writer.finish();
            assert.equal(baml.fs.read(browser_trace), "previous");
            assert.is_true(baml.fs.exists(path));
        }
        assert.is_true(true)
    }

    test "test_rejects_other_drivers" {
        let dir = baml.fs.make_temp_dir("bombadil-term-driver-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let file = baml.fs.open(path, "w");
        bombadil_trace.write_envelope(file, bombadil_trace.TraceDriverBrowser {});
        file.close();

        let err_msg = {
            open_terminal_trace(path);
            ""
        } catch (e) {
            let te: TerminalTraceError => te.to_string(),
        };
        assert.contains(
            err_msg,
            "not a terminal trace (written by the browser driver)",
        )
    }

    test "test_load_trace_actions_for_shrinking" {
        let dir = baml.fs.make_temp_dir("bombadil-term-shrink-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let file = baml.fs.open(path, "w");
        bombadil_trace.write_envelope(file, bombadil_trace.TraceDriverTerminal {});
        let entries = [
            _make_trace_state_json("null", []),
            _make_trace_state_json(`{"ScrollUp":{}}`, ["p"]),
            _make_trace_state_json(`{"ScrollDown":{}}`, ["q"]),
            _make_trace_state_json(`{"ScrollUp":{}}`, ["p"]),
        ];
        for (let metadata in entries) {
            bombadil_trace.write_record(file, bombadil_trace.tag.STATE, [metadata.to_utf8()]);
        }
        let err_rec =
            `{"action":{"ScrollDown":{}},"action_template_key":null,"error":{"kind":"stalled"}}`;
        bombadil_trace.write_record(file, bombadil_trace.tag.ERROR, [err_rec.to_utf8()]);
        bombadil_trace.write_record(file, bombadil_trace.tag.END, []);
        file.close();

        let trace = load_trace_actions(path);
        assert.equal(trace.actions.length(), 4);
        assert.equal(trace.select_property("p"), ("p", 1));
        assert.equal(trace.select_property("q"), ("q", 2));

        // A trace file of any name, as `--trace` and `--reproduce` take.
        let renamed = baml.path.join([dir, "run-k2.bin"]);
        baml.fs.rename(path, renamed);
        assert.equal(load_trace_actions(renamed).actions.length(), 4)
    }

    test "test_render_screen" {
        let snap = _encode_test_snapshot("hello\r\n\u{001b}[31mred\u{001b}[0m".to_utf8());
        assert.equal(render_screen(snap, 0, false), ["hello", "red"]);
        let colored = render_screen(snap, 0, true);
        assert.equal(colored.length(), 2);
        assert.contains(colored[1], "red");
        assert.contains(colored[1], "\u{001b}[")
    }

    // Marks on blank cells, which the properties see, are kept.
    test "test_render_screen_keeps_marks_on_blank_cells" {
        let snap = _encode_test_snapshot("B: \u{0301}|\r\nD: \u{202e}|".to_utf8());
        let expected = ["B: \u{0301}|", "D: \u{202e}|"];
        assert.equal(render_screen(snap, 0, false), expected);
        assert.equal(render_screen(snap, 0, true), expected)
    }

    test "test_render_screen_shows_the_viewport_only" {
        // Two rows of screen below two of scrollback.
        let snap = _encode_test_snapshot(b"one\r\ntwo\r\nthree\r\nfour");
        assert.equal(render_screen(snap, 2, false), ["three", "four"]);
        assert.equal(render_screen(snap, 1, false), ["two", "three"])
    }

    // Without a recorded scroll offset, the screen is the active one at
    // the bottom of the scrollback, not the top.
    test "test_render_screen_defaults_to_the_bottom" {
        let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
        terminal.feed(b"one\r\ntwo\r\nthree\r\nfour");
        // Scrolled away when encoded, which the snapshot doesn't keep.
        terminal.scroll_top();
        let snap = terminal.encode_snapshot();
        assert.equal(render_screen(snap, null, false), ["three", "four"]);
        assert.equal(render_screen(snap, 0, false), ["one", "two"])
    }

    // Every row of the viewport is a line, blank rows at the top and
    // bottom included, with trailing spaces trimmed; soft-wrapped rows stay apart.
    test "test_render_screen_is_full_height" {
        let terminal = pty_ghostty.GhosttyTerminal.new(6, 6);
        terminal.feed(b"\r\n a  \r\n\r\nabcdefgh");
        let snap = terminal.encode_snapshot();
        let expected = ["", " a", "", "abcdef", "gh", ""];
        assert.equal(render_screen(snap, null, false), expected);
        assert.equal(render_screen(snap, null, true).length(), 6);
        // Blank.
        let blank = _encode_test_snapshot(b"");
        assert.equal(render_screen(blank, null, false), ["", ""])
    }

    // A file that isn't a binary trace is reported with its path, and a
    // trace with no states is refused, as there is nothing to reproduce or shrink.
    test "test_load_trace_actions_refuses_non_traces_and_empty_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-term-bad-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        for (let name in ["random.dat", "package.json", TRACE_FILE_NAME]) {
            let file_path = baml.path.join([dir, name]);
            baml.fs.write(file_path, "{\"name\":\"p\"}\n");
            let err_msg = {
                load_trace_actions(file_path);
                ""
            } catch (e) {
                let te: TerminalTraceError => te.to_string(),
            };
            assert.contains(err_msg, `failed to read ${file_path}`);
            assert.contains(err_msg, "not a bombadil trace");
        }

        // A binary trace with no states.
        let trace_path = baml.path.join([dir, TRACE_FILE_NAME]);
        let file = baml.fs.open(trace_path, "w");
        bombadil_trace.write_envelope(file, bombadil_trace.TraceDriverTerminal {});
        file.close();

        let dir_failed = {
            load_trace_actions(dir);
            false
        } catch (e) {
            TerminalTraceError => true,
        };
        assert.is_true(dir_failed);

        let empty_err = {
            load_trace_actions(trace_path);
            ""
        } catch (e) {
            let te: TerminalTraceError => te.to_string(),
        };
        assert.equal(empty_err, `${trace_path} holds no states`)
    }

    test "terminal_output_writer_creates_numbered_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-term-out-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let base_path = baml.path.join([dir, TRACE_FILE_NAME]);
        let output_writer = TerminalOutputWriter {
            root_path: base_path,
            overwrite: false,
        };
        let w0 = output_writer.trace_writer(bombadil.driver.RunId.new(0));
        w0.write(
            _test_state(null),
            [],
            [],
            bombadil.tree.Tree.leaf(root.state.TerminalActionTemplate.scroll_up()).leaves(),
            null,
        );
        w0.finish();

        let w2 = output_writer.trace_writer(bombadil.driver.RunId.new(2));
        w2.write(
            _test_state(null),
            [],
            [],
            bombadil.tree.Tree.leaf(root.state.TerminalActionTemplate.scroll_down()).leaves(),
            null,
        );
        w2.finish();

        assert.is_true(baml.fs.exists(baml.path.join([dir, "trace-0.bin"])));
        assert.is_true(baml.fs.exists(baml.path.join([dir, "trace-2.bin"])))
    }

    test "trace_writer_writes_error_record_and_loads_pending_action" {
        let dir = baml.fs.make_temp_dir("bombadil-term-errrec-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let tmpl = root.state.TerminalActionTemplate.scroll_down();
        let key = bombadil.model
            .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(tmpl);
        let leaves = bombadil.tree.Tree.leaf(tmpl).leaves();

        let writer = TerminalTraceWriter.initialize(path, false);
        writer.write(_test_state(null), [], [], leaves, null);
        writer.write_error(
            bombadil.model.StepErrorFailed { message: "boom" },
            bombadil.model.Picked {
                action: root.state.TerminalAction.scroll_down(),
                template: key,
            },
        );
        writer.finish();

        let loaded = load_trace_actions(path);
        assert.equal(loaded.actions.length(), 1);
        assert.equal(
            loaded.actions[0].action,
            bombadil_schema.terminal.TerminalActionScrollDown {},
        );
        assert.equal(loaded.actions[0].template, key)
    }

    test "trace_writer_refuses_overwrite_when_false" {
        let dir = baml.fs.make_temp_dir("bombadil-term-noow-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let w1 = TerminalTraceWriter.initialize(path, false);
        w1.finish();

        let refused = {
            TerminalTraceWriter.initialize(path, false);
            false
        } catch (e) {
            TerminalTraceError => true,
        };
        assert.is_true(refused)
    }

    test "render_screen_rejects_corrupt_snapshot" {
        let err_msg = {
            render_screen(b"not-a-ghostty-snapshot", null, false);
            ""
        } catch (e) {
            let te: TerminalTraceError => te.to_string(),
        };
        assert.contains(err_msg, "failed to decode terminal snapshot")
    }

    test "trace_writer_records_violations_and_snapshots" {
        let dir = baml.fs.make_temp_dir("bombadil-term-viols-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, TRACE_FILE_NAME]);
        let leaves =
            bombadil.tree.Tree.leaf(root.state.TerminalActionTemplate.scroll_up()).leaves();
        let snap = bombadil_schema.Snapshot {
            index: 0,
            name: "screen",
            value: "ok",
            time: bombadil_schema.Time.epoch(),
            excluded: false,
        };
        let viol = bombadil.runner.PropertyViolation {
            name: "no_crash",
            violation: bombadil_schema.ViolationFalse {
                time: bombadil_schema.Time.epoch(),
                condition: "ok",
                snapshots: [snap],
            },
        };

        let writer = TerminalTraceWriter.initialize(path, false);
        writer.write(_test_state(null), [snap], [viol], leaves, null);
        writer.finish();

        let reader = open_terminal_trace(path);
        defer {
            reader.close();
        }
        let states = reader.collect_states();
        assert.equal(states.length(), 1);
        assert.equal(states[0].metadata.snapshots.length(), 1);
        assert.equal(states[0].metadata.snapshots[0].name, "screen");
        assert.equal(states[0].metadata.violations.length(), 1);
        assert.equal(states[0].metadata.violations[0].name, "no_crash")
    }
}
