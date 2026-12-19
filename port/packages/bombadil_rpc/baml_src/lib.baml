// External drivers: Bombadil drives an app through a separate driver
// program (for example a SwiftUI, Jetpack Compose or Flutter test harness)
// that speaks the line-delimited JSON protocol in `root.protocol` over its
// stdin and stdout.
// Port of `lib/bombadil-rpc/src/lib.rs`.
//
// Sub-namespaces:
// - `root.protocol` — wire protocol messages (`DriverMessage`, `BombadilMessage`, `Blob`)
// - `root.action`   — `ExternalAction`, `ExternalActionTemplate`
// - `root.driver`   — `ExternalDriver`, `ExternalSession`, `ExternalState`, `Frame`
// - `root.trace`    — `ExternalTraceWriter`, `ExternalOutputWriter`, `check_output`, `load_trace_actions`

// --- Convenience root re-exports ---

type ExternalAction = root.action.ExternalAction;

type ExternalActionTemplate = root.action.ExternalActionTemplate;

type ExternalDriver = root.driver.ExternalDriver;

type ExternalSession = root.driver.ExternalSession;

type ExternalState = root.driver.ExternalState;

type ExternalOutputWriter = root.trace.ExternalOutputWriter;

type ExternalTraceWriter = root.trace.ExternalTraceWriter;

type ExternalTraceEntry = root.trace.ExternalTraceEntry;

type Blob = root.protocol.Blob;

type DriverMessage = root.protocol.DriverMessage;

type BombadilMessage = root.protocol.BombadilMessage;

// ============================================================================
// ExternalTestMode & ExitReason
// ============================================================================

/// Random walk exploration mode.
class ExternalTestModeRandomWalk {}

/// Deterministic replay of a recorded action sequence.
class ExternalTestModeReproduce {
    actions: bombadil.model.Recorded<root.action.ExternalAction>[],
}

/// Strategy execution mode for `ExternalStrategy`.
type ExternalTestMode = ExternalTestModeRandomWalk | ExternalTestModeReproduce;

/// Reason an external driver test run stopped.
enum ExitReason {
    ExitOnViolation,
    TimeLimit,
    Stalled,
    Interrupted,
    Reproduced,
    AllDefinite,
}

// ============================================================================
// ExternalStrategy
// ============================================================================

function _print_violations(
    violations: bombadil.runner.PropertyViolation[],
    test_start: bombadil_schema.Time,
) -> void throws never {
    for (let violation in violations) {
        log.info(`violation of property \`${violation.name}\``);
        let markup = bombadil_schema.markup.render_violation(violation.to_schema());
        let header = bombadil.styled.red(bombadil.styled.bold(`${violation.name} was violated:`));
        let body = bombadil.styled.markup_to_styled(markup, test_start);
        baml.io.println(`\n${header}\n\n${body}\n`);
    }
}

/// Execution strategy for `bombadil.runner.run` over an `ExternalSession`.
class ExternalStrategy {
    rng: baml.random.Rng,
    mode: ExternalTestMode,
    test_start: bombadil_schema.Time?,
    violations_count: int,
    exit_on_violation: bool,
    deadline: baml.time.Instant?,
    quiet: bool,

    /// Selects the next concrete action from `leaves` according to `self.mode`.
    function pick_action(
        self,
        leaves: bombadil.tree.Leaves<root.action.ExternalActionTemplate>,
    ) -> bombadil.model.Picked<root.action.ExternalAction> throws bombadil.driver.DriverError {
        if (!leaves.as_slice()) {
            throw bombadil.driver.DriverError.new("no actions available");
        }
        match (self.mode) {
            ExternalTestModeRandomWalk => {
                let chosen = leaves.pick(self.rng) catch (e) {
                    let te: bombadil.tree.TreeError =>
                        throw bombadil.driver.DriverError.new(te.message),
                };
                bombadil.model.Picked.generate<
                    root.action.ExternalAction,
                    root.action.ExternalActionTemplate,
                >(chosen, self.rng)
            },
            let repro: ExternalTestModeReproduce => {
                let original = repro.actions.shift()
                    ?? throw bombadil.driver.DriverError.new(
                        "no remaining actions in reproduce queue",
                    );
                let template = bombadil.model
                    .accepting_key<root.action.ExternalAction, root.action.ExternalActionTemplate>(
                        leaves,
                        original,
                    )
                    ?? throw bombadil.driver.DriverError.new(
                        `reproduce: action ${original.action.format()} not produced by the spec`,
                    );
                bombadil.model.Picked {
                    action: original.action,
                    template: template,
                }
            },
        }
    }

    implements bombadil.runner.RunStrategy<
        root.action.ExternalAction,
        root.action.ExternalActionTemplate,
        root.driver.ExternalState,
    > {
        type StopValue = ExitReason;

        function on_new_state(
            self,
            state: root.driver.ExternalState,
            leaves: bombadil.tree.Leaves<root.action.ExternalActionTemplate>,
            last_action: root.action.ExternalAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: bombadil.runner.PropertiesState,
        ) -> bombadil.runner.ControlFlow<
            ExitReason,
            bombadil.model.Picked<root.action.ExternalAction>,
        > throws bombadil.driver.DriverError {
            let test_start = self.test_start ?? {
                let t = state.timestamp();
                self.test_start = t;
                t
            };

            self.violations_count += properties.violations.length();
            if (!self.quiet) {
                _print_violations(properties.violations, test_start);
            }

            if (self.violations_count > 0 && self.exit_on_violation) {
                return bombadil.runner.ControlFlowStop {
                    value: ExitReason.ExitOnViolation,
                };
            }
            if (properties.all_definite) {
                log.info("all properties are definite, stopping");
                return bombadil.runner.ControlFlowStop {
                    value: ExitReason.AllDefinite,
                };
            }
            if let repro: ExternalTestModeReproduce = self.mode {
                if (!repro.actions) {
                    return bombadil.runner.ControlFlowStop {
                        value: ExitReason.Reproduced,
                    };
                }
            }
            if let dl: baml.time.Instant = self.deadline {
                if ((baml.time.Instant.now() - dl).to_nanoseconds() >= 0n) {
                    return bombadil.runner.ControlFlowStop {
                        value: ExitReason.TimeLimit,
                    };
                }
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
                baml.io.println(
                    `${bombadil.render.formatted(elapsed)} ${bombadil.render.formatted(picked.action)}`,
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

        function on_time_limit(self) -> ExitReason throws bombadil.driver.DriverError {
            if (self.test_start == null) {
                throw bombadil.driver.DriverError.new(
                    "time limit reached before evaluating any state",
                );
            }
            ExitReason.TimeLimit
        }

        function on_stalled(self) -> ExitReason {
            ExitReason.Stalled
        }

        function on_interrupted(self) -> ExitReason throws bombadil.driver.DriverError {
            if (self.test_start == null) {
                throw bombadil.driver.DriverError.new("interrupted before evaluating any state");
            }
            ExitReason.Interrupted
        }
    }
}
