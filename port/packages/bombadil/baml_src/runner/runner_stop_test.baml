// Port of `lib/bombadil/tests/runner_stop_test.rs`.

class _StopTestAction {
    implements root.render.Format {
        function format(self) -> string {
            "Fake action"
        }
    }

    implements root.driver.ActionTemplate<_StopTestAction> {
        function generate(self, rng: baml.random.Rng) -> _StopTestAction {
            self
        }

        function accepts(self, original: _StopTestAction) -> bool {
            true
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            hasher.write_u8(0);
        }

        function contains(self, other: Self) -> bool {
            true
        }
    }
}

class _StopTestState {
    implements root.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.epoch()
        }
    }
}

class _DummyVerifier {
    implements root.driver.StepVerifier<_StopTestAction> {
        function step(
            self,
            snapshots: bombadil_schema.Snapshot[],
            time: bombadil_schema.Time,
        ) -> root.driver.StepResult<_StopTestAction> {
            root.driver.StepResult {
                properties: [],
                actions: root.tree.Tree.branch([]),
                all_definite: false,
            }
        }
    }
}

class _FakeSession {
    terminated: root.driver.AtomicBool,
    next_event_calls: root.driver.AtomicInt,
    terminate_fails: bool,

    implements root.driver.InterfaceSession {
        type Action = _StopTestAction;
        type ActionTemplate = _StopTestAction;
        type State = _StopTestState;

        function stall_timeout(self) -> baml.time.Duration {
            baml.time.Duration.from_seconds(86_400_000n)
        }

        function terminate(self) -> void throws root.driver.DriverError {
            self.terminated.store(true);
            if (self.terminate_fails) {
                throw root.driver.DriverError.new("terminate failed");
            }
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> root.driver.DriverEvent<_StopTestState>? {
            self.next_event_calls.fetch_add(1);
            root.driver.DriverEventStateChanged {
                state: _StopTestState {},
            }
        }

        function apply(self, action: _StopTestAction, state: _StopTestState) -> void {
            return;
        }

        function extract_snapshots(
            self,
            state: _StopTestState,
            last_action: _StopTestAction?,
        ) -> bombadil_schema.Snapshot[] {
            []
        }

        function state_timestamp(self, state: _StopTestState) -> baml.time.Instant {
            baml.time.Instant.epoch()
        }
    }
}

class _FakeDriver {
    initiated: root.driver.AtomicBool,
    terminated: root.driver.AtomicBool,
    next_event_calls: root.driver.AtomicInt,

    implements root.driver.InterfaceDriver {
        type Session = _FakeSession;
        type ActionTemplate = _StopTestAction;

        function new_session(self, run_id: root.driver.RunId) -> _FakeSession {
            self.initiated.store(true);
            _FakeSession {
                terminated: self.terminated,
                next_event_calls: self.next_event_calls,
                terminate_fails: false,
            }
        }
    }
}

class _Unit {}

class _FakeStrategy {
    on_interrupted_calls: root.driver.AtomicInt,
    run_fails: bool,

    implements RunStrategy<_StopTestAction, _StopTestAction, _StopTestState> {
        type StopValue = _Unit;

        function on_new_state(
            self,
            state: _StopTestState,
            leaves: root.tree.Leaves<_StopTestAction>,
            last_action: _StopTestAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: PropertiesState,
        ) -> ControlFlow<_Unit, root.model.Picked<_StopTestAction>> {
            baml.sys.panic("on_new_state must not run once interrupted")
        }

        function deadline(self) -> bombadil_schema.Time? {
            null
        }

        function on_time_limit(self) -> _Unit {
            _Unit {}
        }

        function on_stalled(self) -> _Unit {
            _Unit {}
        }

        function on_interrupted(self) -> _Unit throws root.driver.DriverError {
            self.on_interrupted_calls.fetch_add(1);
            if (self.run_fails) {
                throw root.driver.DriverError.new("run failed");
            }
            _Unit {}
        }
    }
}

/// A session whose driver produces no event after the first action.
class _StuckSession {
    started: bool,
    terminated: root.driver.AtomicBool,
    stall_millis: bigint,

    implements root.driver.InterfaceSession {
        type Action = _StopTestAction;
        type ActionTemplate = _StopTestAction;
        type State = _StopTestState;

        function stall_timeout(self) -> baml.time.Duration {
            baml.time.Duration.from_milliseconds(self.stall_millis)
        }

        function terminate(self) -> void {
            self.terminated.store(true);
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> root.driver.DriverEvent<_StopTestState>? {
            if (!self.started) {
                self.started = true;
                return root.driver.DriverEventStateChanged {
                    state: _StopTestState {},
                };
            }
            baml.sys.sleep(timeout);
            root.driver.DriverEventTimeout {}
        }

        function apply(self, action: _StopTestAction, state: _StopTestState) -> void {
            return;
        }

        function extract_snapshots(
            self,
            state: _StopTestState,
            last_action: _StopTestAction?,
        ) -> bombadil_schema.Snapshot[] {
            []
        }

        function state_timestamp(self, state: _StopTestState) -> baml.time.Instant {
            baml.time.Instant.epoch()
        }
    }
}

enum _StuckStop {
    TimeLimit,
    Stalled,
    Interrupted,
}

class _StuckStrategy {
    deadline_val: bombadil_schema.Time?,

    implements RunStrategy<_StopTestAction, _StopTestAction, _StopTestState> {
        type StopValue = _StuckStop;

        function on_new_state(
            self,
            state: _StopTestState,
            leaves: root.tree.Leaves<_StopTestAction>,
            last_action: _StopTestAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: PropertiesState,
        ) -> ControlFlow<_StuckStop, root.model.Picked<_StopTestAction>> {
            let key = bombadil_schema.ActionKey.new(0n) catch (e) {
                baml.errors.InvalidArgument => baml.sys.panic(e.message),
            };
            ControlFlowContinue {
                value: root.model.Picked {
                    action: _StopTestAction {},
                    template: key,
                },
            }
        }

        function deadline(self) -> bombadil_schema.Time? {
            self.deadline_val
        }

        function on_time_limit(self) -> _StuckStop {
            _StuckStop.TimeLimit
        }

        function on_stalled(self) -> _StuckStop {
            _StuckStop.Stalled
        }

        function on_interrupted(self) -> _StuckStop {
            _StuckStop.Interrupted
        }
    }
}

class _WrittenError {
    error: root.model.StepError,
    action_pending: bool,
}

class _ErrorWriter {
    written: _WrittenError?,

    implements root.driver.TraceWriter<_StopTestAction, _StopTestAction, _StopTestState> {
        function write(
            self,
            state: _StopTestState,
            snapshots: bombadil_schema.Snapshot[],
            violations: PropertyViolation[],
            actions_available: root.tree.Leaves<_StopTestAction>,
            action_previous: root.model.Picked<_StopTestAction>?,
        ) -> void {
            return;
        }

        function write_error(
            self,
            error: root.model.StepError,
            action: root.model.Picked<_StopTestAction>?,
        ) -> void {
            self.written = _WrittenError {
                error: error,
                action_pending: action != null,
            };
        }

        function finish(self) -> void {
            return;
        }
    }
}

class _StuckRunOutcome {
    result: _StuckStop,
    terminated: bool,
    error_written: _WrittenError?,
}

function _run_stuck(
    stall_millis: bigint,
    deadline_dur: baml.time.Duration?,
    interrupted: root.driver.AtomicBool,
) -> _StuckRunOutcome throws root.driver.DriverError {
    let terminated = root.driver.AtomicBool.new(false);
    let session = _StuckSession {
        started: false,
        terminated: terminated,
        stall_millis: stall_millis,
    };
    let writer = _ErrorWriter { written: null };
    let deadline_time: bombadil_schema.Time? = if let d: baml.time.Duration = deadline_dur {
        bombadil_schema.Time.from_system_time(baml.time.Instant.now() + d)
    } else {
        null
    };
    let strategy = _StuckStrategy {
        deadline_val: deadline_time,
    };
    let res = run<
        _StopTestAction,
        _StopTestAction,
        _StopTestState,
        _StuckSession,
        _StuckStrategy,
        _ErrorWriter,
    >(
        session,
        strategy,
        _DummyVerifier {},
        writer,
        null,
        null,
        interrupted,
    );
    _StuckRunOutcome {
        result: res,
        terminated: terminated.load(),
        error_written: writer.written,
    }
}

class _FinishingWriter {
    failure: string?,
    finish_calls: int,

    implements root.driver.TraceWriter<_StopTestAction, _StopTestAction, _StopTestState> {
        function write(
            self,
            state: _StopTestState,
            snapshots: bombadil_schema.Snapshot[],
            violations: PropertyViolation[],
            actions_available: root.tree.Leaves<_StopTestAction>,
            action_previous: root.model.Picked<_StopTestAction>?,
        ) -> void {
            return;
        }

        function write_error(
            self,
            error: root.model.StepError,
            action: root.model.Picked<_StopTestAction>?,
        ) -> void {
            return;
        }

        function finish(self) -> void throws root.driver.DriverError {
            self.finish_calls += 1;
            if let failure: string = self.failure {
                throw root.driver.DriverError.new(failure);
            }
        }
    }
}

class _FailingRunOutcome {
    error: string?,
    finish_calls: int,
    terminate_called: bool,
}

function _run_failing(
    run_fails: bool,
    finish_failure: string?,
    terminate_fails: bool,
) -> _FailingRunOutcome {
    let terminated = root.driver.AtomicBool.new(false);
    let session = _FakeSession {
        terminated: terminated,
        next_event_calls: root.driver.AtomicInt.new(0),
        terminate_fails: terminate_fails,
    };
    let strategy = _FakeStrategy {
        on_interrupted_calls: root.driver.AtomicInt.new(0),
        run_fails: run_fails,
    };
    let writer = _FinishingWriter {
        failure: finish_failure,
        finish_calls: 0,
    };
    let err_msg: string? = {
        run<
            _StopTestAction,
            _StopTestAction,
            _StopTestState,
            _FakeSession,
            _FakeStrategy,
            _FinishingWriter,
        >(
            session,
            strategy,
            _DummyVerifier {},
            writer,
            null,
            null,
            root.driver.AtomicBool.new(true),
        );
        null
    } catch (e) {
        let err: root.driver.DriverError => err.to_string(),
    };
    _FailingRunOutcome {
        error: err_msg,
        finish_calls: writer.finish_calls,
        terminate_called: terminated.load(),
    }
}

class _ErrorCase {
    run_fails: bool,
    finish_failure: string?,
    terminate_fails: bool,
    expected_error: string?,
}

testset "runner_stop" {
    test "interrupt_before_run_terminates_driver_and_invokes_on_interrupted" {
        let interrupted = root.driver.AtomicBool.new(true);
        let initiated = root.driver.AtomicBool.new(false);
        let terminated = root.driver.AtomicBool.new(false);
        let next_event_calls = root.driver.AtomicInt.new(0);
        let on_interrupted_calls = root.driver.AtomicInt.new(0);

        let driver = _FakeDriver {
            initiated: initiated,
            terminated: terminated,
            next_event_calls: next_event_calls,
        };
        let strategy = _FakeStrategy {
            on_interrupted_calls: on_interrupted_calls,
            run_fails: false,
        };
        let writer =
            root.driver.NoopTraceWriter.new<_StopTestAction, _StopTestAction, _StopTestState>();
        let verifier = _DummyVerifier {};
        let session = driver.new_session(root.driver.RunId.default());

        run<
            _StopTestAction,
            _StopTestAction,
            _StopTestState,
            _FakeSession,
            _FakeStrategy,
            root.driver.NoopTraceWriter<_StopTestAction, _StopTestAction, _StopTestState>,
        >(session, strategy, verifier, writer, null, null, interrupted);

        assert.is_true(initiated.load());
        assert.is_true(terminated.load());
        assert.equal(on_interrupted_calls.load(), 1);
        assert.equal(next_event_calls.load(), 0)
    }

    test "stuck_driver_stops_at_deadline" {
        let start = baml.time.Instant.now();
        let outcome = _run_stuck(
            86_400_000_000n,
            baml.time.Duration.from_milliseconds(500n),
            root.driver.AtomicBool.new(false),
        );
        assert.equal(outcome.result, _StuckStop.TimeLimit);
        assert.equal(outcome.error_written, _WrittenError {
            error: root.model.StepErrorTimeLimit {},
            action_pending: true,
        });
        assert.is_true(outcome.terminated);
        assert.is_true(start.elapsed().to_seconds() < 5n)
    }

    test "stuck_driver_stops_after_stall_timeout" {
        let outcome = _run_stuck(500n, null, root.driver.AtomicBool.new(false));
        assert.equal(outcome.result, _StuckStop.Stalled);
        assert.equal(outcome.error_written, _WrittenError {
            error: root.model.StepErrorStalled {},
            action_pending: true,
        });
        assert.is_true(outcome.terminated)
    }

    test "stuck_driver_stops_on_interrupt" {
        let interrupted = root.driver.AtomicBool.new(false);
        let interrupter = spawn {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(500n));
            interrupted.store(true);
        };
        let start = baml.time.Instant.now();
        let outcome = _run_stuck(86_400_000_000n, null, interrupted);
        await interrupter;
        assert.equal(outcome.result, _StuckStop.Interrupted);
        assert.equal(outcome.error_written, _WrittenError {
            error: root.model.StepErrorInterrupted {},
            action_pending: true,
        });
        assert.is_true(outcome.terminated);
        assert.is_true(start.elapsed().to_seconds() < 5n)
    }

    test "run_reports_the_first_error_and_still_finishes_and_terminates" {
        // Production default: error recording is disabled so nothing is buffered.
        _log_runner_error("unrecorded production error");
        assert.equal(_logged_runner_errors().length(), 0);

        _set_record_runner_errors(true);
        defer {
            _set_record_runner_errors(false);
        }
        let before_count = _logged_runner_errors().length();
        let finish = "finish failed";
        let repeated = `${bombadil_trace.WRITER_FAILED_EARLIER}: write failed`;
        let finish_repeated_error = `failed to finish the trace: ${repeated}`;
        let cases: _ErrorCase[] = [
            _ErrorCase {
                run_fails: false,
                finish_failure: null,
                terminate_fails: false,
                expected_error: null,
            },
            _ErrorCase {
                run_fails: true,
                finish_failure: finish,
                terminate_fails: true,
                expected_error: "run failed",
            },
            _ErrorCase {
                run_fails: true,
                finish_failure: null,
                terminate_fails: true,
                expected_error: "run failed",
            },
            _ErrorCase {
                run_fails: true,
                finish_failure: repeated,
                terminate_fails: false,
                expected_error: "run failed",
            },
            _ErrorCase {
                run_fails: false,
                finish_failure: finish,
                terminate_fails: true,
                expected_error: "failed to finish the trace: finish failed",
            },
            _ErrorCase {
                run_fails: false,
                finish_failure: null,
                terminate_fails: true,
                expected_error: "failed to terminate the session: terminate failed",
            },
            _ErrorCase {
                run_fails: false,
                finish_failure: finish,
                terminate_fails: false,
                expected_error: "failed to finish the trace: finish failed",
            },
            _ErrorCase {
                run_fails: false,
                finish_failure: repeated,
                terminate_fails: false,
                expected_error: finish_repeated_error,
            },
        ];
        for (let c in cases) {
            let outcome = _run_failing(c.run_fails, c.finish_failure, c.terminate_fails);
            assert.equal(outcome.error, c.expected_error);
            assert.equal(outcome.finish_calls, 1);
            assert.is_true(outcome.terminate_called);
        }

        let all_logged = _logged_runner_errors();
        let logged = all_logged.slice(before_count, all_logged.length());
        let finish_count = logged
            .filter((m) -> { m == "failed to finish the trace: finish failed" })
            .length();
        let term_count = logged
            .filter((m) -> {
                m == "failed to terminate the session: terminate failed"
            })
            .length();
        assert.equal(finish_count, 1);
        assert.equal(term_count, 3);
        assert.is_true(!logged.some((m) -> { m.includes("write failed") }))
    }

    test "terminate_failure_on_clean_stop_is_recorded_in_trace" {
        let terminated = root.driver.AtomicBool.new(false);
        let session = _FakeSession {
            terminated: terminated,
            next_event_calls: root.driver.AtomicInt.new(0),
            terminate_fails: true,
        };
        let writer = _ErrorWriter { written: null };
        let strategy = _StopImmediatelyStrategy {};
        let err_msg = {
            run<
                _StopTestAction,
                _StopTestAction,
                _StopTestState,
                _FakeSession,
                _StopImmediatelyStrategy,
                _ErrorWriter,
            >(
                session,
                strategy,
                _DummyVerifier {},
                writer,
                null,
                null,
                root.driver.AtomicBool.new(false),
            );
            ""
        } catch (e) {
            let err: root.driver.DriverError => err.to_string(),
        };
        assert.is_true(terminated.load());
        assert.equal(err_msg, "failed to terminate the session: terminate failed");
        assert.equal(writer.written, _WrittenError {
            error: root.model.StepErrorFailed {
                message: "failed to terminate the session: terminate failed",
            },
            action_pending: false,
        })
    }
}

class _StopImmediatelyStrategy {
    implements RunStrategy<_StopTestAction, _StopTestAction, _StopTestState> {
        type StopValue = _Unit;

        function on_new_state(
            self,
            state: _StopTestState,
            leaves: root.tree.Leaves<_StopTestAction>,
            last_action: _StopTestAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: PropertiesState,
        ) -> ControlFlow<_Unit, root.model.Picked<_StopTestAction>> {
            ControlFlowStop { value: _Unit {} }
        }

        function deadline(self) -> bombadil_schema.Time? {
            null
        }

        function on_time_limit(self) -> _Unit {
            _Unit {}
        }

        function on_stalled(self) -> _Unit {
            _Unit {}
        }

        function on_interrupted(self) -> _Unit {
            _Unit {}
        }
    }
}
