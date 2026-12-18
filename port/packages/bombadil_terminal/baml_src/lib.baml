// Terminal driver, strategy, and trace support for Antithesis Bombadil.
// Port of `lib/bombadil-terminal/src/lib.rs`.
//
// Sub-namespaces:
// - `root.driver`            — `TerminalDriver`, `TerminalSession`, `TerminalProgramOptions`, Ghostty conversions
// - `root.extractors`        — `Extractors` (Boa JS extractor execution against `TerminalState`)
// - `root.js`                — JS action decoding and terminal state JSON serialization
// - `root.pty`               — `PtyProcess`, `PtyOutput`, `ReadResult`
// - `root.state`             — `TerminalAction`, `TerminalActionTemplate`, `TerminalState`, `TerminalViewport`
// - `root.trace`             — `TerminalTraceWriter`, `TerminalOutputWriter`, `load_trace_actions`, `render_screen`
// - `root.integration_tests` — Real PTY + Ghostty end-to-end integration tests

// --- Convenience root re-exports ---

type TerminalAction = root.state.TerminalAction;

type TerminalActionTemplate = root.state.TerminalActionTemplate;

type TerminalState = root.state.TerminalState;

type TerminalViewport = root.state.TerminalViewport;

type TerminalProgramOptions = root.driver.TerminalProgramOptions;

type TerminalDriver = root.driver.TerminalDriver;

type TerminalSession = root.driver.TerminalSession;

type TerminalOutputWriter = root.trace.TerminalOutputWriter;

type TerminalTraceWriter = root.trace.TerminalTraceWriter;

type TerminalTraceError = root.trace.TerminalTraceError;

type Extractors = root.extractors.Extractors;

type PtyProcess = root.pty.PtyProcess;

type PtyOutput = root.pty.PtyOutput;

const TRACE_FILE_NAME: string = root.trace.TRACE_FILE_NAME;

// ============================================================================
// TerminalTestMode & ExitReason
// ============================================================================

/// Random walk exploration mode.
class TerminalTestModeRandomWalk {}

/// Deterministic replay of a recorded action sequence.
class TerminalTestModeReproduce {
    actions: bombadil.model.Recorded<root.state.TerminalAction>[],
}

/// Strategy execution mode for `TerminalStrategy`.
type TerminalTestMode = TerminalTestModeRandomWalk | TerminalTestModeReproduce;

class ExitReasonExitOnViolation {}

class ExitReasonTimeLimit {}

class ExitReasonStalled {}

class ExitReasonInterrupted {}

class ExitReasonTerminated {
    status: bombadil_schema.terminal.ProcessExitStatus,
}

class ExitReasonReproduced {}

class ExitReasonAllDefinite {}

/// Variant payload of `ExitReason`.
type ExitReasonKind = ExitReasonExitOnViolation
    | ExitReasonTimeLimit
    | ExitReasonStalled
    | ExitReasonInterrupted
    | ExitReasonTerminated
    | ExitReasonReproduced
    | ExitReasonAllDefinite;

/// Reason a terminal test run stopped.
class ExitReason {
    kind: ExitReasonKind,

    function exit_on_violation() -> ExitReason throws never {
        ExitReason {
            kind: ExitReasonExitOnViolation {},
        }
    }

    function time_limit() -> ExitReason throws never {
        ExitReason {
            kind: ExitReasonTimeLimit {},
        }
    }

    function stalled() -> ExitReason throws never {
        ExitReason {
            kind: ExitReasonStalled {},
        }
    }

    function interrupted() -> ExitReason throws never {
        ExitReason {
            kind: ExitReasonInterrupted {},
        }
    }

    function terminated(status: bombadil_schema.terminal.ProcessExitStatus) -> ExitReason
        throws never
    {
        ExitReason {
            kind: ExitReasonTerminated { status: status },
        }
    }

    function reproduced() -> ExitReason throws never {
        ExitReason {
            kind: ExitReasonReproduced {},
        }
    }

    function all_definite() -> ExitReason throws never {
        ExitReason {
            kind: ExitReasonAllDefinite {},
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                ExitReasonExitOnViolation => 0.hash(state),
                ExitReasonTimeLimit => 1.hash(state),
                ExitReasonStalled => 2.hash(state),
                ExitReasonInterrupted => 3.hash(state),
                let t: ExitReasonTerminated => {
                    4.hash(state);
                    t.status.code.hash(state);
                },
                ExitReasonReproduced => 5.hash(state),
                ExitReasonAllDefinite => 6.hash(state),
            }
            null
        }
    }
}

// ============================================================================
// ANSI SGR rendering helpers (port of `to_owo_style` / `to_owo_color`)
// ============================================================================

function _sgr_color_codes(color: bombadil_schema.terminal.TerminalColor, is_bg: bool) -> string?
    throws never
{
    let base = if (is_bg) { "48" } else { "38" };
    match (color) {
        bombadil_schema.terminal.TerminalColorNone => null,
        let p: bombadil_schema.terminal.TerminalColorPalette => `${base};5;${p.index}`,
        let rgb: bombadil_schema.terminal.TerminalColorRgb =>
            `${base};2;${rgb.r};${rgb.g};${rgb.b}`,
    }
}

/// Builds ANSI SGR parameter codes for a `TerminalStyle`, matching `owo_colors::Style`.
function _style_sgr_codes(style: bombadil_schema.terminal.TerminalStyle) -> string[] throws never {
    let codes: string[] = [];
    if let fg: string = _sgr_color_codes(style.foreground_color, false) {
        codes.push(fg);
    }
    if let bg: string = _sgr_color_codes(style.background_color, true) {
        codes.push(bg);
    }
    let attrs = style.attributes;
    if (attrs.contains(bombadil_schema.terminal.TerminalAttributes.bold())) {
        codes.push("1");
    }
    if (attrs.contains(bombadil_schema.terminal.TerminalAttributes.italic())) {
        codes.push("3");
    }
    if (attrs.contains(bombadil_schema.terminal.TerminalAttributes.blink())) {
        codes.push("5");
    }
    if (attrs.contains(bombadil_schema.terminal.TerminalAttributes.strikethrough())) {
        codes.push("9");
    }
    if (attrs.contains(bombadil_schema.terminal.TerminalAttributes.dim())) {
        codes.push("2");
    }
    if (style.underline != bombadil_schema.terminal.TerminalUnderline.None) {
        codes.push("4");
    }
    codes
}

function _render_styled_text(text: string, style: bombadil_schema.terminal.TerminalStyle) -> string
    throws never
{
    let codes = _style_sgr_codes(style);
    if (!codes) {
        return text;
    }
    `\u{001b}[${codes.join(";")}m${text}\u{001b}[0m`
}

function _render_grid_ansi(grid: bombadil_schema.terminal.TerminalGrid) -> string throws never {
    let parts: string[] = ["\u{001b}[2J\u{001b}[H"];
    let row = 0;
    while (row < grid.size.rows) {
        let col = 0;
        while (col < grid.size.columns) {
            let cell = grid.get(row, col);
            let piece = match (cell) {
                let occ: bombadil_schema.terminal.TerminalCellOccupied => {
                    let glyph = if (occ.contents) { occ.contents } else { " " };
                    _render_styled_text(glyph, occ.style)
                },
                bombadil_schema.terminal.TerminalCellContinuation => "",
                let empty: bombadil_schema.terminal.TerminalCellEmpty =>
                    _render_styled_text(" ", empty.style),
            };
            parts.push(piece);
            col += 1;
        }
        parts.push("\n");
        row += 1;
    }
    parts.join("")
}

function _print_violations(
    violations: bombadil.runner.PropertyViolation[],
    test_start: bombadil_schema.Time,
) -> void throws never {
    for (let violation in violations) {
        log.info(`violation of property \`${violation.name}\``);
        let schema_violation = violation.to_schema();
        let markup = bombadil_schema.markup.render_violation(schema_violation);
        let text = bombadil.styled.markup_to_styled(markup, test_start);
        let header = bombadil.styled.red(bombadil.styled.bold(`${violation.name} was violated:`));
        baml.io.println(`\n${header}\n\n${text}\n`);
    }
}

// ============================================================================
// TerminalStrategy
// ============================================================================

/// Execution strategy for `bombadil.runner.run` over a `TerminalSession`.
class TerminalStrategy {
    rng: baml.random.Rng,
    mode: TerminalTestMode,
    test_start: bombadil_schema.Time?,
    violations_count: int,
    exit_on_violation: bool,
    deadline: baml.time.Instant?,
    states_seen: int,
    quiet: bool,

    /// Selects the next concrete action from `leaves` according to `self.mode`.
    function pick_action(
        self,
        leaves: bombadil.tree.Leaves<root.state.TerminalActionTemplate>,
    ) -> bombadil.model.Picked<root.state.TerminalAction> throws bombadil.driver.DriverError {
        if (!leaves.as_slice()) {
            throw bombadil.driver.DriverError.new("no actions available");
        }
        match (self.mode) {
            TerminalTestModeRandomWalk => {
                let chosen = leaves.pick(self.rng) catch (e) {
                    let te: bombadil.tree.TreeError =>
                        throw bombadil.driver.DriverError.new(te.message),
                };
                bombadil.model.Picked.generate<
                    root.state.TerminalAction,
                    root.state.TerminalActionTemplate,
                >(chosen, self.rng)
            },
            let repro: TerminalTestModeReproduce => {
                let original = repro.actions.shift()
                    ?? throw bombadil.driver.DriverError.new(
                        "no remaining actions in reproduce queue",
                    );
                let template = bombadil.model
                    .accepting_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(
                        leaves,
                        original,
                    ) ?? {
                    let available = leaves
                        .as_slice()
                        .map((pair) -> { pair.0.format() })
                        .join(", ");
                    throw bombadil.driver.DriverError.new(
                        `reproduce: action ${original.action.format()} not produced by the spec at this state:\n\n[${available}]`,
                    );
                };
                bombadil.model.Picked {
                    action: original.action,
                    template: template,
                }
            },
        }
    }

    function stop(
        self,
        reason: ExitReason,
    ) -> bombadil.runner.ControlFlow<ExitReason, bombadil.model.Picked<root.state.TerminalAction>>
        throws never
    {
        bombadil.runner.ControlFlowStop { value: reason }
    }

    function _stop_reason(self, state: root.state.TerminalState) -> ExitReason? throws never {
        if (self.violations_count > 0 && self.exit_on_violation) {
            return ExitReason.exit_on_violation();
        }
        if let repro: TerminalTestModeReproduce = self.mode {
            if (!repro.actions) {
                log.info("reproduction complete, stopping");
                return ExitReason.reproduced();
            }
        }
        if let status: bombadil_schema.terminal.ProcessExitStatus = state.exit_status {
            log.info("process terminated, stopping");
            return ExitReason.terminated(status);
        }
        if let dl: bombadil_schema.Time = self.deadline() {
            if (state.timestamp() >= dl) {
                log.info("time limit reached, stopping");
                return ExitReason.time_limit();
            }
        }
        null
    }

    implements bombadil.runner.RunStrategy<
        root.state.TerminalAction,
        root.state.TerminalActionTemplate,
        root.state.TerminalState,
    > {
        type StopValue = ExitReason;

        function on_new_state(
            self,
            state: root.state.TerminalState,
            leaves: bombadil.tree.Leaves<root.state.TerminalActionTemplate>,
            last_action: root.state.TerminalAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: bombadil.runner.PropertiesState,
        ) -> bombadil.runner.ControlFlow<
            ExitReason,
            bombadil.model.Picked<root.state.TerminalAction>,
        > throws bombadil.driver.DriverError {
            self.states_seen += 1;

            let test_start = self.test_start ?? {
                let t = bombadil_schema.Time.from_system_time(state.timestamp);
                self.test_start = t;
                t
            };

            let grid_rendered = if (!self.quiet) {
                state.render_ansi()
            } else {
                ""
            };

            self.violations_count += properties.violations.length();
            if (!self.quiet) {
                _print_violations(properties.violations, test_start);
            }

            let stop_reason = self._stop_reason(state);
            if (stop_reason != null) {
                return self.stop(stop_reason);
            }

            let picked = self.pick_action(leaves);
            if (!self.quiet) {
                let state_us = state.timestamp().as_micros();
                let start_us = test_start.as_micros();
                let delta_us = if (state_us >= start_us) {
                    state_us - start_us
                } else {
                    0n
                };
                let elapsed = baml.time.Duration.from_microseconds(delta_us);
                baml.io.print(
                    `${grid_rendered}${bombadil.render.formatted(elapsed)} ${bombadil.render.formatted(picked.action)}\n`,
                );
            }

            bombadil.runner.ControlFlowContinue { value: picked }
        }

        function deadline(self) -> bombadil_schema.Time? {
            if let dl: baml.time.Instant = self.deadline {
                bombadil_schema.Time.from_system_time(dl)
            } else {
                null
            }
        }

        function on_time_limit(self) -> ExitReason {
            ExitReason.time_limit()
        }

        function on_stalled(self) -> ExitReason {
            ExitReason.stalled()
        }

        function on_interrupted(self) -> ExitReason {
            ExitReason.interrupted()
        }
    }
}

// ============================================================================
// Unit Tests
// ============================================================================

function _make_unit_state(
    timestamp: baml.time.Instant,
    exit_status: bombadil_schema.terminal.ProcessExitStatus?,
) -> TerminalState throws never {
    let size = bombadil_schema.terminal.TerminalSize {
        columns: 4,
        rows: 1,
    };
    TerminalState.from_grids(
        timestamp,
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
        exit_status,
        null,
        null,
    )
}

function _unit_leaves() -> bombadil.tree.Leaves<TerminalActionTemplate> throws never {
    bombadil.tree.Tree.branch([
        (
            1,
            bombadil.tree.Tree.leaf(TerminalActionTemplate.scroll_up()),
        ),
        (
            1,
            bombadil.tree.Tree.leaf(TerminalActionTemplate.scroll_down()),
        ),
    ])
    .leaves()
}

testset "lib" {
    test "strategy_random_walk_and_stop_conditions" {
        let now = baml.time.Instant.now();
        let strategy = TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(42)),
            mode: TerminalTestModeRandomWalk {},
            test_start: null,
            violations_count: 0,
            exit_on_violation: true,
            deadline: now + baml.time.Duration.from_seconds(10n),
            states_seen: 0,
            quiet: true,
        };
        let props_ok = bombadil.runner.PropertiesState {
            violations: [],
            all_definite: false,
        };
        let flow1 = strategy.on_new_state(
            _make_unit_state(now, null),
            _unit_leaves(),
            null,
            [],
            props_ok,
        );
        let is_cont1 = match (flow1) {
            bombadil.runner.ControlFlowContinue<bombadil.model.Picked<root.state.TerminalAction>> =>
                true,
            _ => false,
        };
        assert.is_true(is_cont1);
        assert.equal(strategy.states_seen, 1);

        // Process terminated stops with ExitReasonTerminated.
        let status = bombadil_schema.terminal.ProcessExitStatus {
            signal: null,
            code: 7,
        };
        let flow_term = strategy.on_new_state(
            _make_unit_state(now, status),
            _unit_leaves(),
            null,
            [],
            props_ok,
        );
        assert.equal(flow_term, bombadil.runner.ControlFlowStop {
            value: ExitReason.terminated(status),
        });

        // Past deadline stops with ExitReasonTimeLimit.
        let flow_dl = strategy.on_new_state(
            _make_unit_state(now + baml.time.Duration.from_seconds(20n), null),
            _unit_leaves(),
            null,
            [],
            props_ok,
        );
        assert.equal(flow_dl, bombadil.runner.ControlFlowStop {
            value: ExitReason.time_limit(),
        });

        // Violation with exit_on_violation stops with ExitReasonExitOnViolation.
        let props_viol = bombadil.runner.PropertiesState {
            violations: [
                bombadil.runner.PropertyViolation {
                    name: "p",
                    violation: bombadil_schema.ViolationFalse {
                        time: bombadil_schema.Time.epoch(),
                        condition: "false",
                        snapshots: [],
                    },
                },
            ],
            all_definite: false,
        };
        let flow_viol = strategy.on_new_state(
            _make_unit_state(now, null),
            _unit_leaves(),
            null,
            [],
            props_viol,
        );
        assert.equal(flow_viol, bombadil.runner.ControlFlowStop {
            value: ExitReason.exit_on_violation(),
        });
        assert.equal(strategy.violations_count, 1)
    }

    test "strategy_reproduce_completes_and_rejects_missing_action" {
        let now = baml.time.Instant.now();
        let props_ok = bombadil.runner.PropertiesState {
            violations: [],
            all_definite: false,
        };
        let strategy = TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
            mode: TerminalTestModeReproduce {
                actions: [
                    bombadil.model.Recorded {
                        action: TerminalAction.scroll_up(),
                        template: null,
                    },
                ],
            },
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            states_seen: 0,
            quiet: true,
        };
        let flow1 = strategy.on_new_state(
            _make_unit_state(now, null),
            _unit_leaves(),
            null,
            [],
            props_ok,
        );
        let is_cont1 = match (flow1) {
            bombadil.runner.ControlFlowContinue<bombadil.model.Picked<root.state.TerminalAction>> =>
                true,
            _ => false,
        };
        assert.is_true(is_cont1);

        // Queue is now empty -> stops with ExitReasonReproduced.
        let flow2 = strategy.on_new_state(
            _make_unit_state(now, null),
            _unit_leaves(),
            null,
            [],
            props_ok,
        );
        assert.equal(flow2, bombadil.runner.ControlFlowStop {
            value: ExitReason.reproduced(),
        });

        // Unaccepted action raises DriverError.
        let bad_strategy = TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
            mode: TerminalTestModeReproduce {
                actions: [
                    bombadil.model.Recorded {
                        action: TerminalAction.click(0, 0),
                        template: null,
                    },
                ],
            },
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            states_seen: 0,
            quiet: true,
        };
        let err_msg = {
            bad_strategy.pick_action(_unit_leaves());
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(err_msg, "not produced by the spec at this state")
    }

    test "style_sgr_rendering" {
        let style = bombadil_schema.terminal.TerminalStyle {
            foreground_color: bombadil_schema.terminal.TerminalColorPalette { index: 1 },
            background_color: bombadil_schema.terminal.TerminalColorRgb {
                r: 10,
                g: 20,
                b: 30,
            },
            underline_color: bombadil_schema.terminal.TerminalColorNone {},
            underline: bombadil_schema.terminal.TerminalUnderline.Single,
            attributes: bombadil_schema.terminal.TerminalAttributes.bold()
                | bombadil_schema.terminal.TerminalAttributes.italic()
                | bombadil_schema.terminal.TerminalAttributes.dim(),
        };
        let rendered = _render_styled_text("X", style);
        assert.equal(
            rendered,
            "\u{001b}[38;5;1;48;2;10;20;30;1;3;2;4mX\u{001b}[0m",
        );
        assert.equal(
            _render_styled_text("plain", bombadil_schema.terminal.TerminalStyle.default()),
            "plain",
        )
    }

    test "strategy_callbacks_return_expected_exit_reasons" {
        let dl = baml.time.Instant.now();
        let strategy = TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(1)),
            mode: TerminalTestModeRandomWalk {},
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: dl,
            states_seen: 0,
            quiet: true,
        };
        assert.equal(
            strategy.deadline(),
            bombadil_schema.Time.from_system_time(dl),
        );
        assert.equal(strategy.on_time_limit(), ExitReason.time_limit());
        assert.equal(strategy.on_stalled(), ExitReason.stalled());
        assert.equal(strategy.on_interrupted(), ExitReason.interrupted())
    }

    test "strategy_pick_action_rejects_empty_leaves" {
        let strategy = TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(1)),
            mode: TerminalTestModeRandomWalk {},
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            states_seen: 0,
            quiet: true,
        };
        let empty_leaves = bombadil.tree.Tree.branch<TerminalActionTemplate>([]).leaves();
        let err_msg = {
            strategy.pick_action(empty_leaves);
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.equal(err_msg, "no actions available")
    }

    test "strategy_pick_action_rejects_empty_reproduce_queue" {
        let strategy = TerminalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(1)),
            mode: TerminalTestModeReproduce { actions: [] },
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            states_seen: 0,
            quiet: true,
        };
        let err_msg = {
            strategy.pick_action(_unit_leaves());
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.equal(err_msg, "no remaining actions in reproduce queue")
    }

    test "render_grid_ansi_handles_occupied_empty_and_continuation" {
        let style = bombadil_schema.terminal.TerminalStyle.default();
        let grid = bombadil_schema.terminal.TerminalGrid.from_cells(
            bombadil_schema.terminal.TerminalSize {
                columns: 4,
                rows: 1,
            },
            [
                bombadil_schema.terminal.TerminalCellOccupied {
                    contents: "A",
                    wide: false,
                    style: style,
                },
                bombadil_schema.terminal.TerminalCellOccupied {
                    contents: "",
                    wide: false,
                    style: style,
                },
                bombadil_schema.terminal.TerminalCellContinuation { style: style },
                bombadil_schema.terminal.TerminalCellEmpty { style: style },
            ],
        );
        assert.equal(_render_grid_ansi(grid), "\u{001b}[2J\u{001b}[HA  \n")
    }

    test "exit_reason_equality_and_all_constructors" {
        let reasons: ExitReason[] = [
            ExitReason.exit_on_violation(),
            ExitReason.time_limit(),
            ExitReason.stalled(),
            ExitReason.interrupted(),
            ExitReason.terminated(bombadil_schema.terminal.ProcessExitStatus {
                signal: null,
                code: 0,
            }),
            ExitReason.reproduced(),
            ExitReason.all_definite(),
        ];
        assert.equal(reasons.length(), 7);
        assert.equal(ExitReason.all_definite(), ExitReason.all_definite());
        assert.is_true(ExitReason.stalled() != ExitReason.interrupted())
    }
}
