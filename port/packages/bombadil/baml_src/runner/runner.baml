// Core test execution loop and LTL property evaluation reporting.
// Port of `lib/bombadil/src/runner.rs`.

/// Generic control flow returned by `RunStrategy.on_new_state`.
type ControlFlow<T, A> = ControlFlowContinue<A> | ControlFlowStop<T>;

class ControlFlowContinue<A> {
    value: A,
}

class ControlFlowStop<T> {
    value: T,
}

/// A named property violation produced during a run step.
class PropertyViolation {
    name: string,
    violation: bombadil_schema.Violation,

    function to_schema(self) -> bombadil_schema.PropertyViolation throws never {
        bombadil_schema.PropertyViolation {
            name: self.name,
            violation: self.violation,
        }
    }
}

/// Summary of property evaluation outcomes for the current state.
class PropertiesState {
    violations: PropertyViolation[],
    all_definite: bool,
}

/// Strategy controlling action selection and stop conditions during a run.
interface RunStrategy<A, T, St> {
    type StopValue;

    /// `leaves` are the actions available in `state`, with the probabilities
    /// to pick them by. These are the learned ones in a state that the run's
    /// weights cover, and the spec's otherwise.
    function on_new_state(
        self,
        state: St,
        leaves: root.tree.Leaves<T>,
        last_action: A?,
        snapshots: bombadil_schema.Snapshot[],
        properties: PropertiesState,
    ) -> ControlFlow<Self.StopValue, root.model.Picked<A>> throws root.driver.DriverError;

    function deadline(self) -> bombadil_schema.Time? throws never;

    /// Called when the deadline passes while waiting for the driver.
    function on_time_limit(self) -> Self.StopValue throws root.driver.DriverError;

    /// Called when the driver produces no event within its stall timeout.
    function on_stalled(self) -> Self.StopValue throws root.driver.DriverError;

    function on_interrupted(self) -> Self.StopValue throws root.driver.DriverError;

    /// Restrict the actions available in a state. The runner applies this
    /// to the action tree before passing it to `on_new_state`.
    function constrain(self, state: St, tree: root.tree.Tree<T>) -> root.tree.Tree<T> throws never {
        tree
    }
}

const POLL_INTERVAL: baml.time.Duration = baml.time.Duration.from_milliseconds(200n);

/// Internal test-observable error log sink mirroring `log::error!` in `runner.rs`.
class _ErrorSink {
    messages: string[],
}

const _RUNNER_ERROR_LOG: _ErrorSink = _ErrorSink { messages: [] };
const _RECORD_RUNNER_ERRORS: root.driver.AtomicBool = root.driver.AtomicBool { _value: false };

function _set_record_runner_errors(enabled: bool) -> void throws never {
    _RECORD_RUNNER_ERRORS.store(enabled);
    if (!enabled) {
        baml.sync.atomic(_RUNNER_ERROR_LOG, () -> void {
            _RUNNER_ERROR_LOG.messages = [];
        });
    }
}

function _log_runner_error(message: string) -> void throws never {
    log.error(message);
    if (_RECORD_RUNNER_ERRORS.load()) {
        baml.sync.atomic(_RUNNER_ERROR_LOG, () -> void {
            _RUNNER_ERROR_LOG.messages.push(message);
        });
    }
}

function _logged_runner_errors() -> string[] throws never {
    baml.sync.atomic(_RUNNER_ERROR_LOG, () -> string[] {
        [..._RUNNER_ERROR_LOG.messages]
    })
}

/// Where `run_test` got to, for the trace's error record.
class _LastStep<A> {
    action: root.model.Picked<A>?,
    /// Whether no state has been written after `action` yet.
    action_pending: bool,
    /// Why the run ended, if it didn't fail and not with a state.
    error: root.model.StepError?,
}

class _RunOutcomeOk<V> {
    value: V,
}

class _RunOutcomeErr {
    error: root.driver.DriverError,
}

type _RunOutcome<V> = _RunOutcomeOk<V> | _RunOutcomeErr;

/// Executes a test run until `strategy` stops, `interrupted` is set, or an
/// error occurs. Always writes any trailing error record, finishes the trace
/// writer, and terminates the session, returning the first error and logging
/// any subsequent ones.
function run<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A>,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    Strat extends RunStrategy<A, T, St>,
    W extends root.driver.TraceWriter<A, T, St>,
>(
    session: S,
    strategy: Strat,
    verifier: root.driver.StepVerifier<T>,
    writer: W,
    templates: root.model.TemplateRegistry?,
    weights: root.model.WeightsRun<A, T>?,
    interrupted: root.driver.AtomicBool,
) -> Strat.StopValue throws root.driver.DriverError {
    log.info("starting test");
    log.debug("driver initiated");

    let last = _LastStep<A> {
        action: null,
        action_pending: false,
        error: null,
    };
    let outcome: _RunOutcome<Strat.StopValue> = {
        let value = _run_test<A, T, St, S, Strat, W>(
            session,
            verifier,
            writer,
            templates,
            weights,
            interrupted,
            strategy,
            last,
        );
        _RunOutcomeOk { value: value }
    } catch (e) {
        let err: root.driver.DriverError => _RunOutcomeErr { error: err },
    };

    let terminated_err: root.driver.DriverError? = {
        session.terminate();
        null
    } catch (e) {
        let err: root.driver.DriverError => err,
    };

    let step_error: root.model.StepError? = match (outcome) {
        _RunOutcomeOk<Strat.StopValue> => {
            if let existing: root.model.StepError = last.error {
                existing
            } else if let te: root.driver.DriverError = terminated_err {
                root.model.StepErrorFailed {
                    message: `failed to terminate the session: ${te.to_string()}`,
                }
            } else {
                null
            }
        },
        let err: _RunOutcomeErr => root.model.StepErrorFailed {
            message: err.error.to_string(),
        },
    };
    let pending_action: root.model.Picked<A>? = if (last.action_pending) {
        last.action
    } else {
        null
    };

    let write_err: root.driver.DriverError? = if let se: root.model.StepError = step_error {
        {
            writer.write_error(se, pending_action);
            null
        } catch (e) {
            let err: root.driver.DriverError => err,
        }
    } else {
        null
    };
    let finish_call_err: root.driver.DriverError? = {
        writer.finish();
        null
    } catch (e) {
        let err: root.driver.DriverError => err,
    };
    let finished_err: root.driver.DriverError? = write_err ?? finish_call_err;

    log.debug("test finished");

    let run_ok = outcome is _RunOutcomeOk<Strat.StopValue>;
    let extra_errors: root.driver.DriverError[] = [];
    if let fe: root.driver.DriverError = finished_err {
        let repeated = !run_ok
            && fe
                .to_string()
                .starts_with(bombadil_trace.WRITER_FAILED_EARLIER);
        if (!repeated) {
            extra_errors.push(fe.with_context("failed to finish the trace"));
        }
    }
    if let te: root.driver.DriverError = terminated_err {
        extra_errors.push(te.with_context("failed to terminate the session"));
    }

    match (outcome) {
        let ok: _RunOutcomeOk<Strat.StopValue> => {
            let first = extra_errors.at(0) ?? return ok.value;
            let i = 1;
            while (i < extra_errors.length()) {
                _log_runner_error(extra_errors[i].to_string());
                i += 1;
            }
            throw first;
        },
        let err: _RunOutcomeErr => {
            for (let extra in extra_errors) {
                _log_runner_error(extra.to_string());
            }
            throw err.error;
        },
    }
}

function _report_properties(evals: root.driver.PropertyEval[]) -> PropertyViolation[] throws never {
    let violations: PropertyViolation[] = [];
    for (let prop in evals) {
        let condition = prop.violation == null;
        let details_json = if let viol: bombadil_schema.Violation = prop.violation {
            violations.push(PropertyViolation {
                name: prop.name,
                violation: viol,
            });
            baml.json.stringify({ "violation": viol }) catch (e) {
                baml.json.SerializationError => "{}",
            }
        } else {
            "{}"
        };

        // Catalog properties, or report their violations, to Antithesis.
        antithesis_fuzzer.assert_raw(antithesis_fuzzer.RawAssertion {
            condition: condition,
            message: prop.name,
            details_json: details_json,
            class_name: "",
            function_name: "",
            file: "",
            begin_line: 0,
            begin_column: 0,
            hit: true,
            must_hit: true,
            assert_type: antithesis_fuzzer.AssertType.Always,
            display_type: "Bombadil property",
            id: prop.name,
        }) catch (e) {
            antithesis_fuzzer.AntithesisError => null,
        };
    }
    violations
}

function _handle_state_changed<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A>,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    Strat extends RunStrategy<A, T, St>,
    W extends root.driver.TraceWriter<A, T, St>,
>(
    driver: S,
    verifier: root.driver.StepVerifier<T>,
    writer: W,
    templates: root.model.TemplateRegistry?,
    weights: root.model.WeightsRun<A, T>?,
    strategy: Strat,
    last: _LastStep<A>,
    state: St,
) -> ControlFlow<Strat.StopValue, root.model.Picked<A>> throws root.driver.DriverError {
    if (root.antithesis.is_in_guest()) {
        // Notify Antithesis fuzzer of a new state boundary.
        antithesis_fuzzer.mark_state_boundary();
    }

    let last_action: A? = if let picked: root.model.Picked<A> = last.action {
        picked.action
    } else {
        null
    };
    let snapshots = driver.extract_snapshots(state, last_action);
    for (let snap in snapshots) {
        let label = snap.name ?? "<unnamed>";
        log.debug(`snapshot ${label}: ${string.from(snap.value)}`);
    }

    let state_time = bombadil_schema.Time.from_system_time(driver.state_timestamp(state));
    let step_result = verifier.step(snapshots, state_time);
    let violations = _report_properties(step_result.properties);
    let properties = PropertiesState {
        violations: violations,
        all_definite: step_result.all_definite,
    };

    let actions = strategy.constrain(state, step_result.actions);
    let leaves = actions.leaves();

    if let reg: root.model.TemplateRegistry = templates {
        reg.record<A, T>(leaves) catch (e) {
            let err: root.model.ModelError => throw root.driver.DriverError.new(err.to_string()),
        };
    }
    writer.write(state, snapshots, properties.violations, leaves, last.action);
    last.action_pending = false;

    // Reweighted after the trace is written: the trace records the spec's
    // probabilities, not the learned ones.
    let reweighted = if let w: root.model.WeightsRun<A, T> = weights {
        w.reweight(state, snapshots, leaves)
    } else {
        null
    };
    let effective_leaves = reweighted ?? leaves;
    strategy.on_new_state(state, effective_leaves, last_action, snapshots, properties)
}

function _run_test<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A>,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    Strat extends RunStrategy<A, T, St>,
    W extends root.driver.TraceWriter<A, T, St>,
>(
    driver: S,
    verifier: root.driver.StepVerifier<T>,
    writer: W,
    templates: root.model.TemplateRegistry?,
    weights: root.model.WeightsRun<A, T>?,
    interrupted: root.driver.AtomicBool,
    strategy: Strat,
    last: _LastStep<A>,
) -> Strat.StopValue throws root.driver.DriverError {
    let waiting_since = baml.time.Instant.now();
    // Driver clocks describe property timing, not how long the host can wait.
    let started = baml.time.Instant.now();
    let budget: baml.time.Duration? = if let deadline: bombadil_schema.Time = strategy.deadline() {
        let now = bombadil_schema.Time.from_system_time(baml.time.Instant.now());
        let diff_us = deadline.as_micros() - now.as_micros();
        let clamped_us = if (diff_us > 0n) { diff_us } else { 0n };
        baml.time.Duration.from_microseconds(clamped_us)
    } else {
        null
    };

    let expired = () -> bool {
        if let limit: baml.time.Duration = budget {
            started.elapsed().to_nanoseconds() >= limit.to_nanoseconds()
        } else {
            false
        }
    };

    while (!interrupted.load()) {
        let stall_timeout = driver.stall_timeout();
        let stall_ns = stall_timeout.to_nanoseconds() - waiting_since.elapsed().to_nanoseconds();
        if (stall_ns <= 0n) {
            log.error(
                `driver stalled: no event for ${stall_timeout.to_milliseconds()}ms, stopping`,
            );
            last.error = root.model.StepErrorStalled {};
            return strategy.on_stalled();
        }
        let poll_ns = POLL_INTERVAL.to_nanoseconds();
        let wait_dur = if (poll_ns < stall_ns) {
            POLL_INTERVAL
        } else {
            baml.time.Duration.from_nanoseconds(stall_ns)
        };
        // A state that is already waiting is evaluated even after the
        // deadline, so a slow startup still checks the first state.
        let event =
            driver.next_event(wait_dur) ?? throw root.driver.DriverError.new("driver closed");
        match (event) {
            let sc: root.driver.DriverEventStateChanged<St> => {
                let control = _handle_state_changed<A, T, St, S, Strat, W>(
                    driver,
                    verifier,
                    writer,
                    templates,
                    weights,
                    strategy,
                    last,
                    sc.state,
                );
                match (control) {
                    let stop: ControlFlowStop<Strat.StopValue> => return stop.value,
                    let cont: ControlFlowContinue<root.model.Picked<A>> => {
                        if (expired()) {
                            last.error = root.model.StepErrorTimeLimit {};
                            return strategy.on_time_limit();
                        }
                        let picked = cont.value;
                        log.info(`picked action: ${picked.action.format()}`);
                        last.action = picked;
                        last.action_pending = true;
                        driver.apply(picked.action, sc.state);
                        waiting_since = baml.time.Instant.now();
                    },
                }
            },
            root.driver.DriverEventTimeout => {
                if (expired()) {
                    log.warn("time limit reached while waiting for driver, stopping");
                    last.error = root.model.StepErrorTimeLimit {};
                    return strategy.on_time_limit();
                }
            },
            let de: root.driver.DriverEventError => {
                throw root.driver.DriverError.new(`driver error: ${de.error}`);
            },
        }
    }
    log.debug("interrupted, stopping runner");
    last.error = root.model.StepErrorInterrupted {};
    strategy.on_interrupted()
}
