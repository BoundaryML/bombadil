// Real PTY + Ghostty end-to-end integration tests.
// Port of `lib/bombadil-terminal/tests/integration_test.rs`.

const MAX_SCROLLBACK: int = 1_000;
const TEST_TIMEOUT: baml.time.Duration = baml.time.Duration.from_seconds(10n);

/// Strategy used by integration tests: stops as soon as all properties are
/// definite or the child process exits, counting any property violations.
class _IntegrationTestStrategy {
    rng: baml.random.Rng,
    violations_count: int,

    implements bombadil.runner.RunStrategy<
        root.state.TerminalAction,
        root.state.TerminalActionTemplate,
        root.state.TerminalState,
    > {
        type StopValue = void;

        function on_new_state(
            self,
            state: root.state.TerminalState,
            leaves: bombadil.tree.Leaves<root.state.TerminalActionTemplate>,
            last_action: root.state.TerminalAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: bombadil.runner.PropertiesState,
        ) -> bombadil.runner.ControlFlow<void, bombadil.model.Picked<root.state.TerminalAction>>
            throws bombadil.driver.DriverError
        {
            self.violations_count += properties.violations.length();
            if (properties.all_definite) {
                return bombadil.runner.ControlFlowStop { value: null };
            }
            if (state.exit_status != null) {
                return bombadil.runner.ControlFlowStop { value: null };
            }
            let chosen = leaves.pick(self.rng) catch (e) {
                let te: bombadil.tree.TreeError =>
                    throw bombadil.driver.DriverError.new(te.message),
            };
            bombadil.runner.ControlFlowContinue {
                value: bombadil.model.Picked.generate<
                    root.state.TerminalAction,
                    root.state.TerminalActionTemplate,
                >(chosen, self.rng),
            }
        }

        function deadline(self) -> bombadil_schema.Time? {
            null
        }

        function on_time_limit(self) -> void {
            return;
        }

        function on_stalled(self) -> void {
            return;
        }

        function on_interrupted(self) -> void {
            return;
        }
    }
}

class _TerminalIntegrationTest {
    seed: int,
    program: string,
    arguments: string[],
    size: bombadil_schema.terminal.TerminalSize,
    max_scrollback: int,
    specification_source: string,

    function new(program: string, arguments: string[]) -> _TerminalIntegrationTest throws never {
        _TerminalIntegrationTest {
            seed: baml.random.SystemRandom.get().random_int(),
            program: program,
            arguments: arguments,
            size: bombadil_schema.terminal.TerminalSize {
                columns: 80,
                rows: 24,
            },
            max_scrollback: MAX_SCROLLBACK,
            specification_source: "",
        }
    }

    function specification(self, source: string) -> _TerminalIntegrationTest throws never {
        self.specification_source = source;
        self
    }

    /// Runs the specification against the program and asserts zero property
    /// violations within `TEST_TIMEOUT`.
    function run(self) -> void
        throws baml.errors.Io | baml.errors.InvalidArgument | bombadil.driver.DriverError
    {
        let dir = baml.fs.make_temp_dir("bombadil-term-int-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let spec_path = baml.path.join([dir, "spec.ts"]);
        baml.fs.write(spec_path, self.specification_source);

        let specification_bundle = bombadil.specification.bundler.bundle(".", spec_path) catch (e) {
            let se: bombadil.specification.result.SpecificationError =>
                throw bombadil.driver.DriverError.new(se.to_string()),
        };
        let driver = root.driver.TerminalDriver {
            specification_bundle: specification_bundle,
            program_options: root.driver.TerminalProgramOptions {
                size: self.size,
                scrollback_lines_max: self.max_scrollback,
                quiescence_timeout: baml.time.Duration.from_milliseconds(10n),
                program: self.program,
                arguments: self.arguments,
            },
        };
        let strategy = _IntegrationTestStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(self.seed)),
            violations_count: 0,
        };
        let verifier = bombadil.specification.verifier.Verifier.new<
            root.state.TerminalActionTemplate,
        >(specification_bundle, root.js.decode_generated_action) catch (e) {
            let se: bombadil.specification.result.SpecificationError =>
                throw bombadil.driver.DriverError.new(se.to_string()),
        };
        let session = driver.new_session(bombadil.driver.RunId.default());
        let trace_writer = bombadil.driver.NoopTraceWriter.new<
            root.state.TerminalAction,
            root.state.TerminalActionTemplate,
            root.state.TerminalState,
        >();
        let interrupted = bombadil.driver.AtomicBool.new(false);
        let timed_out = bombadil.driver.AtomicBool.new(false);

        let cancel_timer = baml.spawn.CancelToken.new();
        let timer = spawn with cancel_timer {
            baml.sys.sleep(TEST_TIMEOUT);
            timed_out.store(true);
            interrupted.store(true);
        };
        defer {
            cancel_timer.cancel();
            await timer catch (e) {
                baml.panics.Cancelled => null,
            };
        }

        bombadil.runner
            .run<
                root.state.TerminalAction,
                root.state.TerminalActionTemplate,
                root.state.TerminalState,
                root.driver.TerminalSession,
                _IntegrationTestStrategy,
                bombadil.driver.NoopTraceWriter<
                    root.state.TerminalAction,
                    root.state.TerminalActionTemplate,
                    root.state.TerminalState,
                >,
            >(
                session,
                strategy,
                verifier,
                trace_writer,
                null,
                null,
                interrupted,
            );

        if (timed_out.load()) {
            baml.sys.panic(
                `terminal integration test hung past ${TEST_TIMEOUT.to_seconds()}s (seed=${self.seed})`,
            );
        }
        assert.equal(strategy.violations_count, 0);
    }
}

function _write_noop_spec(dir: string) -> string throws baml.errors.Io {
    let spec_path = baml.path.join([dir, "spec.ts"]);
    baml.fs.write(spec_path, `
        import { actions } from "@antithesishq/bombadil/terminal";
        export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
    `);
    spec_path
}

function _row0_text(state: root.state.TerminalState) -> string throws never {
    state.row_text(0)
}

testset "integration_tests" {
    test "test_eventually_ready" {
        _TerminalIntegrationTest
            .new("sh", ["-c", "printf 'ready\\n'"])
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/terminal";

                // Exercises the fast rowText path.
                const screen = extract((state) => {
                    const lines = [];
                    for (let index = 0; index < state.grid.size.rows; index++) {
                        lines.push(state.grid.rowText(index));
                    }
                    return lines.join("\\n");
                });

                // Exercises the cell-level row path so both grid APIs stay covered.
                const screenFromCells = extract((state) => {
                    const lines = [];
                    for (let index = 0; index < state.grid.size.rows; index++) {
                        lines.push(state.grid.row(index).map((cell) => cell.contents).join(""));
                    }
                    return lines.join("\\n");
                });

                export const eventuallyReady = eventually(
                    () => screen.current.includes("ready"),
                );

                export const eventuallyReadyFromCells = eventually(
                    () => screenFromCells.current.includes("ready"),
                );

                export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
            `)
            .run();
        assert.is_true(true)
    }

    test "test_yes" {
        _TerminalIntegrationTest.new("yes", []).specification(`
            import { eventually } from "@antithesishq/bombadil";
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            const lines = extract((state) => {
                const lines = [];
                for (let index = 0; index < state.grid.size.rows; index++) {
                    lines.push(state.grid.rowText(index));
                }
                return lines;
            });

            export const eventuallyReady = eventually(() =>
                // Last line may be blank.
                lines.current.slice(0, lines.current.length - 1)
                    .every(line => line.includes("y")),
            );

            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `).run();
        assert.is_true(true)
    }

    test "test_colored_segments" {
        _TerminalIntegrationTest
            .new("sh", [
                "-c",
                "printf '\\033[31mred hot ❤️ chili peppers\\033[0m'; sleep 0.005; printf '\\033[32mgrant 緑 green\\033[0m'; sleep 0.005; printf '\\033[33myellow submarine 👨‍👩‍👧‍👦\\033[0m'; sleep 0.005; printf '\\033[34mkind of blue 😎\\033[0m\\n'",
            ])
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/terminal";

                function colorKey(color) {
                    if (color === "None") return "None";
                    if ("Palette" in color) return "Palette:" + color.Palette;
                    return \`RGB:\${color.RGB.r},\${color.RGB.g},\${color.RGB.b}\`;
                }

                const segments = extract((state) => {
                    const result = [];
                    let current = null;
                    for (let row = 0; row < state.grid.size.rows; row++) {
                        for (const cell of state.grid.row(row)) {
                            const key = colorKey(cell.style.foregroundColor);
                            if (current !== null && current.key === key) {
                                current.text += cell.contents;
                            } else {
                                current = {
                                    key,
                                    color: cell.style.foregroundColor,
                                    text: cell.contents,
                                };
                                result.push(current);
                            }
                        }
                    }
                    return result
                        .filter((segment) => segment.text.trim() !== "")
                        .map((segment) => ({ color: segment.color, text: segment.text }));
                });

                function isPalette(color, index) {
                    return (
                        typeof color === "object" &&
                        "Palette" in color &&
                        color.Palette === index
                    );
                }

                export const eventuallyColoredSegments = eventually(() => {
                    const found = segments.current;
                    return (
                        found.length === 4 &&
                        found[0].text === "red hot ❤️ chili peppers" &&
                        isPalette(found[0].color, 1) &&
                        found[1].text === "grant 緑 green" &&
                        isPalette(found[1].color, 2) &&
                        found[2].text === "yellow submarine 👨‍👩‍👧‍👦" &&
                        isPalette(found[2].color, 3) &&
                        found[3].text === "kind of blue 😎" &&
                        isPalette(found[3].color, 4)
                    );
                });

                export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
            `)
            .run();
        assert.is_true(true)
    }

    test "test_cursor_state" {
        _TerminalIntegrationTest
            .new("sh", [
                "-c",
                "printf 'abc\\033[2;5H\\033[3 q\\033]12;#010203\\007'",
            ])
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/terminal";

                const cursor = extract((state) => state.cursor);

                function isRGB(color, r, g, b) {
                    return (
                        typeof color === "object" &&
                        "RGB" in color &&
                        color.RGB.r === r &&
                        color.RGB.g === g &&
                        color.RGB.b === b
                    );
                }

                export const eventuallyCursorState = eventually(() => {
                    const current = cursor.current;
                    return (
                        current.position.row === 1 &&
                        current.position.column === 4 &&
                        current.visible &&
                        current.visualStyle === "Underline" &&
                        isRGB(current.color, 1, 2, 3)
                    );
                });

                export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
            `)
            .run();
        assert.is_true(true)
    }

    test "test_wide_char_wraps_at_right_margin" {
        // Emoji doesn't fit first line as it's wide, so it wraps and ends up on second line.
        _TerminalIntegrationTest
            .new("sh", [
                "-c",
                "i=0; while [ $i -lt 79 ]; do printf x; i=$((i+1)); done; printf '😎\\n'",
            ])
            .specification(`
                import { always, eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/terminal";

                const screen = extract((state) => ({
                    row0: state.grid.rowText(0),
                    row1: state.grid.rowText(1),
                }));

                export const wideCharNeverOnFirstRow = always(() => {
                    const { row0 } = screen.current;
                    return !row0.includes("😎") && row0.length === 80;
                });

                export const eventuallyWrapped = eventually(() => {
                    const { row0, row1 } = screen.current;
                    return row0 === "x".repeat(79) + " " && row1.startsWith("😎");
                });

                export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
            `)
            .run();
        assert.is_true(true)
    }

    // A state sampled while the program is in the middle of an escape
    // sequence still has a terminal snapshot.
    test "test_snapshot_mid_escape_sequence" {
        let dir = baml.fs.make_temp_dir("bombadil-term-esc-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let spec_path = _write_noop_spec(dir);
        let specification_bundle = bombadil.specification.bundler.bundle(".", spec_path);
        let driver = root.driver.TerminalDriver {
            specification_bundle: specification_bundle,
            program_options: root.driver.TerminalProgramOptions {
                size: bombadil_schema.terminal.TerminalSize {
                    columns: 10,
                    rows: 2,
                },
                scrollback_lines_max: MAX_SCROLLBACK,
                quiescence_timeout: baml.time.Duration.from_milliseconds(10n),
                program: "sh",
                arguments: ["-c", "printf 'abc\\033[3'; sleep 10"],
            },
        };
        let session = driver.new_session(bombadil.driver.RunId.default());
        defer {
            session.terminate() catch (e) {
                bombadil.driver.DriverError => null,
            };
        }
        let deadline = baml.time.Instant.now() + TEST_TIMEOUT;
        let matched_state: root.state.TerminalState? = null;
        while (matched_state == null) {
            assert.is_true(deadline.elapsed().to_nanoseconds() < 0n);
            let event =
                session.next_event(root.driver.STALL_TIMEOUT) ?? baml.sys.panic("expected a state");
            let state = match (event) {
                let sc: bombadil.driver.DriverEventStateChanged<root.state.TerminalState> =>
                    sc.state,
                _ => baml.sys.panic("expected a state"),
            };
            match (state.cell_at(0, 2)) {
                let occ: bombadil_schema.terminal.TerminalCellOccupied if occ.contents == "c" => {
                    matched_state = state;
                },
                _ => {},
            }
        }
        session.terminate();
        let final_state = matched_state ?? baml.sys.panic("never saw the output");
        assert.not_null(final_state.terminal_snapshot)
    }

    // Exercise the real PTY and verify that the observed complete frame and
    // its recorded native snapshot agree.
    test "test_synchronized_redraws" {
        let dir = baml.fs.make_temp_dir("bombadil-term-sync-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let spec_path = _write_noop_spec(dir);
        let specification_bundle = bombadil.specification.bundler.bundle(".", spec_path);
        let driver = root.driver.TerminalDriver {
            specification_bundle: specification_bundle,
            program_options: root.driver.TerminalProgramOptions {
                size: bombadil_schema.terminal.TerminalSize {
                    columns: 10,
                    rows: 2,
                },
                scrollback_lines_max: MAX_SCROLLBACK,
                quiescence_timeout: baml.time.Duration.from_milliseconds(10n),
                program: "sh",
                arguments: [
                    "-c",
                    "stty -echo; printf READY; read input; printf '\\033[H\\033[2J\\033[?2026hPART'; sleep 0.05; printf '\\rFINAL\\033[?2026l'; read input",
                ],
            },
        };
        let session = driver.new_session(bombadil.driver.RunId.default());
        defer {
            session.terminate() catch (e) {
                bombadil.driver.DriverError => null,
            };
        }
        let initial_event = session.next_event(root.driver.STALL_TIMEOUT)
            ?? baml.sys.panic("expected initial state");
        let initial = match (initial_event) {
            let sc: bombadil.driver.DriverEventStateChanged<root.state.TerminalState> => sc.state,
            _ => baml.sys.panic("expected initial state"),
        };
        session.apply(root.state.TerminalAction.type_text("\n"), initial);

        let deadline = baml.time.Instant.now() + TEST_TIMEOUT;
        let final_state: root.state.TerminalState? = null;
        while (final_state == null) {
            assert.is_true(deadline.elapsed().to_nanoseconds() < 0n);
            let event = session.next_event(root.driver.STALL_TIMEOUT)
                ?? baml.sys.panic("expected terminal state");
            let state = match (event) {
                let sc: bombadil.driver.DriverEventStateChanged<root.state.TerminalState> =>
                    sc.state,
                _ => baml.sys.panic("expected terminal state"),
            };
            let text = _row0_text(state);
            assert.is_true(!text.starts_with("PART"));
            if (text.starts_with("FINAL")) {
                final_state = state;
            }
        }
        session.terminate();

        let state = final_state ?? baml.sys.panic("missing FINAL state");
        let snapshot = state.terminal_snapshot ?? baml.sys.panic("missing snapshot");
        let lines = root.trace.render_screen(snapshot, null, false);
        assert.equal(lines[0], "FINAL");
        let restored = pty_ghostty.GhosttyTerminal.from_snapshot(snapshot);
        assert.is_true(!restored.is_synchronized_output())
    }

    // The state in which the program has exited includes all its output, also
    // output not yet read when the exit is seen (#474). Here the program
    // draws a frame, shows the cursor and exits during the session's startup
    // delay. Collecting the first state stops at the completed frame, so the
    // exit is seen with the cursor still unread.
    test "test_exit_state_includes_final_output" {
        _TerminalIntegrationTest
            .new("sh", [
                "-c",
                "printf '\\033[?25l\\033[?2026hFRAME\\033[?2026l'; sleep 0.2; printf '\\033[?25h'",
            ])
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/terminal";

                const exited = extract((state) => state.exitStatus != null);
                const cursorVisible = extract((state) => state.cursor.visible);

                export const cursorVisibleAfterExit = always(
                    () => !exited.current || cursorVisible.current,
                );

                export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
            `)
            .run();
        assert.is_true(true)
    }
}
