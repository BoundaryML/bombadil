// Parallel swarm/random-walk fuzzing engine and live terminal dashboard.
// Port of `lib/bombadil/src/fuzzer.rs`.

const FUZZ_WORKER_ACTIONS_COUNT_MAX: int = 32;
const SWARM_HASH_BIT_WIDTH: int = 32;

class WorkerId {
    value: int,

    implements baml.ToString {
        function to_string(self) -> string {
            `${self.value}`
        }
    }
}

class WorkerMessageStart {
    worker_id: WorkerId,
    run_id: root.driver.RunId,
}

class WorkerMessageStep<A> {
    worker_id: WorkerId,
    run_id: root.driver.RunId,
    time_relative: baml.time.Duration,
    violations: root.runner.PropertyViolation[],
    /// `null` for the last state of a run, which has no next action.
    action_selected: A?,
}

class WorkerMessageFailed {
    run_id: root.driver.RunId,
    error: string,
}

class WorkerMessageSetupFailed {
    error: string,
}

type WorkerMessage<A> = WorkerMessageStart
    | WorkerMessageStep<A>
    | WorkerMessageFailed
    | WorkerMessageSetupFailed;

class _WorkerState<A> {
    worker_id: WorkerId,
    run_id: root.driver.RunId?,
    handle: baml.future.Future<string?, never>,
    actions: stdx.ring_buffer.RingBuffer<(baml.time.Duration, A)>,
    violations_count: int,

    function reset(self, run_id: root.driver.RunId) -> void throws never {
        self.run_id = run_id;
        self.actions.clear();
        self.violations_count = 0;
    }
}

class _FuzzState<A> {
    workers: _WorkerState<A>[],
    property_violation_run_ids: map<string, root.driver.RunId[]>,
}

/// Reason a fuzzing campaign stopped.
enum FuzzExitReason {
    TimeLimit,
    Interrupted,
    ExitOnViolation,
    WorkersPanicked,
    /// Every worker stopped because it could not set up a run.
    WorkersFailedSetup,
}

/// Reason an individual fuzz run stopped.
enum ExitReason {
    TimeLimit,
    Stalled,
    Interrupted,
    AllDefinite,
    /// The wrapped driver-specific strategy stopped the run (e.g. because
    /// the program under test exited).
    Stopped,
}

/// Swarm testing mode: probabilistically include a seeded subset of templates.
class FuzzModeSwarm {
    seed: int,
    action_probability: float,
}

/// Random-walk mode: include all templates.
class FuzzModeRandomWalk {}

type FuzzMode = FuzzModeSwarm | FuzzModeRandomWalk;

/// Configuration for a parallel fuzzing campaign.
class FuzzOptions<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    O extends root.driver.OutputWriter<A, T, St>,
    Inner extends root.runner.RunStrategy<A, T, St>,
> {
    rng: baml.random.Rng,
    driver: D,
    /// Bundled specification each run builds its verifier from.
    specification_bundle: string,
    /// Creates the driver-specific strategy that each run uses. It decides
    /// when a run stops and which actions are allowed.
    strategy: () -> Inner throws never,
    output_writer: O,
    /// Receives the action templates of every run.
    templates: root.model.TemplateRegistry?,
    /// Learned action weights that every run picks its actions by.
    weights: root.model.Weights<A, T>?,
    interrupted: root.driver.AtomicBool,
    time_limit_fuzz: baml.time.Duration,
    time_limit_run: baml.time.Duration,
    swarm: bool,
    parallelism: int,
    exit_on_violation: bool,
}

/// Aggregate outcome of a fuzzing campaign.
class FuzzResult {
    exit_reason: FuzzExitReason,
    runs_count: int,
    property_violation_run_ids: map<string, root.driver.RunId[]>,
    /// The runs that errored, grouped by their error message.
    run_errors: map<string, root.driver.RunId[]>,
    /// The errors of the workers that stopped because they could not set
    /// up a run.
    setup_errors: string[],
    worker_panics: string[],

    /// All unique run IDs that violated at least one property, sorted ascending.
    function violation_run_ids(self) -> root.driver.RunId[] throws never {
        let out: root.driver.RunId[] = [];
        for (let key in self.property_violation_run_ids.keys()) {
            for (let id in self.property_violation_run_ids[key]) {
                _insert_unique_run_id(out, id);
            }
        }
        out
    }
}

function _insert_unique_run_id(ids: root.driver.RunId[], id: root.driver.RunId) -> void
    throws never
{
    if (ids.some((existing) -> { existing == id })) {
        return;
    }
    ids.push(id);
    ids.sort_by((a, b) -> { a.cmp(b) });
}

function _record_run_id_in_map(
    table: map<string, root.driver.RunId[]>,
    key: string,
    run_id: root.driver.RunId,
) -> void throws never {
    if let existing: root.driver.RunId[] = table.get(key) {
        _insert_unique_run_id(existing, run_id);
    } else {
        table.set(key, [run_id]);
    }
}

function _seed_to_rng(seed: int) -> baml.random.Xoshiro256PlusPlus throws never {
    let bytes = uint8array.zeroes(32) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let state = seed;
    let word = 0;
    while (word < 4) {
        state = state + -7046029254386353131;
        let z1 = (state ^ ((state >> 30) & ((1 << 34) - 1))) * -4658895280553007687;
        let z2 = (z1 ^ ((z1 >> 27) & ((1 << 37) - 1))) * -7723592293110705685;
        let mixed = z2 ^ ((z2 >> 31) & ((1 << 33) - 1));
        let b = 0;
        while (b < 8) {
            bytes[word * 8 + b] = (mixed >> (b * 8)) & 0xff;
            b += 1;
        }
        word += 1;
    }
    baml.random.Xoshiro256PlusPlus.new(seed = bytes) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

class _WriterLock {}

/// Runs a parallel fuzzing campaign using `options.parallelism` worker tasks
/// communicating over `baml.sync.Channel`.
function fuzz<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    O extends root.driver.OutputWriter<A, T, St>,
    Inner extends root.runner.RunStrategy<A, T, St>,
>(options: FuzzOptions<A, T, St, S, D, O, Inner>) -> FuzzResult throws root.driver.DriverError {
    if (options.parallelism < 1) {
        throw root.driver.DriverError.new(`parallelism must be >= 1, got ${options.parallelism}`);
    }

    let fuzz_start = bombadil_schema.Time.from_system_time(baml.time.Instant.now());
    let fuzz_deadline = fuzz_start + options.time_limit_fuzz;

    let worker_channel: baml.sync.Channel<WorkerMessage<A>> = baml.sync.Channel.unbounded();
    let run_id_next = root.driver.AtomicInt.new(0);
    let active_workers = root.driver.AtomicInt.new(options.parallelism);
    let writer_lock = _WriterLock {};

    let workers: _WorkerState<A>[] = [];
    let i = 0;
    while (i < options.parallelism) {
        let worker_id = WorkerId { value: i };
        let seed = options.rng.random_int();
        log.debug(`spawning ${worker_id}`);
        let handle = spawn {
            _run_worker_guarded<A, T, St, S, D, O, Inner>(
                options,
                worker_channel,
                active_workers,
                run_id_next,
                writer_lock,
                worker_id,
                seed,
                fuzz_deadline,
            )
        };
        let actions = stdx.ring_buffer.RingBuffer.new<(baml.time.Duration, A)>(
            FUZZ_WORKER_ACTIONS_COUNT_MAX,
        ) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        workers.push(_WorkerState {
            worker_id: worker_id,
            run_id: null,
            handle: handle,
            actions: actions,
            violations_count: 0,
        });
        i += 1;
    }

    let fuzz_state = _FuzzState<A> {
        workers: workers,
        property_violation_run_ids: {},
    };

    let finished = root.driver.AtomicBool.new(false);
    let render_handle = _render_loop_spawn<A>(options.interrupted, finished, fuzz_state);

    let runs_count = 0;
    let observed = false;
    let exit_reason: FuzzExitReason? = null;
    let setup_errors: string[] = [];
    let run_errors: map<string, root.driver.RunId[]> = {};

    // Runs until every worker has stopped and closed the channel, so no
    // message is lost when the campaign is interrupted.
    for (let message in worker_channel) {
        match (message) {
            let start: WorkerMessageStart => {
                baml.sync.atomic(fuzz_state, () -> void {
                    fuzz_state
                        .workers[start.worker_id.value]
                        .reset(start.run_id);
                });
                runs_count += 1;
            },
            let step: WorkerMessageStep<A> => {
                observed = true;
                let triggered_exit = _apply_step_message<A>(
                    fuzz_state,
                    step,
                    options.exit_on_violation,
                    exit_reason == null,
                    options.interrupted,
                );
                if (triggered_exit) {
                    exit_reason = FuzzExitReason.ExitOnViolation;
                }
            },
            let failed: WorkerMessageFailed => {
                _record_run_id_in_map(run_errors, failed.error, failed.run_id);
            },
            let setup_failed: WorkerMessageSetupFailed => {
                setup_errors.push(setup_failed.error);
            },
        }
    }

    let was_interrupted = options.interrupted.swap(true);
    finished.store(true);
    (await render_handle) catch (e) {
        let p: baml.panics.Panic =>
            throw root.driver.DriverError.new(`render loop task panicked: ${p.to_string()}`),
    };

    let worker_panics: string[] = [];
    for (let worker in fuzz_state.workers) {
        let maybe_panic = (await worker.handle) catch (e) {
            let p: baml.panics.Panic => p.to_string(),
        };
        if let msg: string = maybe_panic {
            worker_panics.push(msg);
        }
    }

    let final_reason = exit_reason ?? if (was_interrupted) {
        FuzzExitReason.Interrupted
    } else if (worker_panics.length() == options.parallelism) {
        FuzzExitReason.WorkersPanicked
    } else if (setup_errors.length() == options.parallelism) {
        FuzzExitReason.WorkersFailedSetup
    } else {
        FuzzExitReason.TimeLimit
    };

    if (
        !observed
            && run_errors.keys().collect().length() == 0
            && setup_errors.length() == 0
            && worker_panics.length() == 0
    ) {
        throw root.driver.DriverError.new("fuzz campaign ended before evaluating any state");
    }

    FuzzResult {
        exit_reason: final_reason,
        runs_count: runs_count,
        property_violation_run_ids: fuzz_state.property_violation_run_ids,
        run_errors: run_errors,
        setup_errors: setup_errors,
        worker_panics: worker_panics,
    }
}

function _apply_step_message<A>(
    fuzz_state: _FuzzState<A>,
    step: WorkerMessageStep<A>,
    exit_on_violation: bool,
    no_exit_reason_yet: bool,
    interrupted: root.driver.AtomicBool,
) -> bool throws never {
    baml.sync.atomic(fuzz_state, () -> bool {
        let worker = fuzz_state.workers[step.worker_id.value];
        if let action: A = step.action_selected {
            worker.actions.push((step.time_relative, action));
        }
        worker.violations_count += step.violations.length();
        let triggered = exit_on_violation
            && step.violations.length() > 0
            && no_exit_reason_yet
            && !interrupted.swap(true);
        for (let violation in step.violations) {
            log.info(
                `${worker.worker_id}/${step.run_id}, violation of ${violation.name}`,
            );
            _record_run_id_in_map(
                fuzz_state.property_violation_run_ids,
                violation.name,
                step.run_id,
            );
        }
        triggered
    })
}

function _run_worker_guarded<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    O extends root.driver.OutputWriter<A, T, St>,
    Inner extends root.runner.RunStrategy<A, T, St>,
>(
    options: FuzzOptions<A, T, St, S, D, O, Inner>,
    worker_channel: baml.sync.Channel<WorkerMessage<A>>,
    active_workers: root.driver.AtomicInt,
    run_id_next: root.driver.AtomicInt,
    writer_lock: _WriterLock,
    worker_id: WorkerId,
    seed: int,
    fuzz_deadline: bombadil_schema.Time,
) -> string? throws never {
    defer {
        if (active_workers.fetch_add(-1) == 1) {
            worker_channel.close();
        }
    }
    {
        _run_worker_loop<A, T, St, S, D, O, Inner>(
            options,
            worker_channel,
            run_id_next,
            writer_lock,
            worker_id,
            seed,
            fuzz_deadline,
        );
        null
    } catch_all (e) {
        let p: baml.panics.UserPanic => {
            log.error(`worker ${worker_id} panicked: ${p.message}`);
            p.message
        },
        let p: baml.panics.Panic => {
            let msg = p.to_string();
            log.error(`worker ${worker_id} panicked: ${msg}`);
            msg
        },
        _ => {
            let msg = e.to_string();
            log.error(`worker ${worker_id} failed: ${msg}`);
            msg
        },
    }
}

function _run_worker_loop<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    O extends root.driver.OutputWriter<A, T, St>,
    Inner extends root.runner.RunStrategy<A, T, St>,
>(
    options: FuzzOptions<A, T, St, S, D, O, Inner>,
    worker_channel: baml.sync.Channel<WorkerMessage<A>>,
    run_id_next: root.driver.AtomicInt,
    writer_lock: _WriterLock,
    worker_id: WorkerId,
    seed: int,
    fuzz_deadline: bombadil_schema.Time,
) -> void throws never {
    let rng = _seed_to_rng(seed);
    let iteration = 0;
    while (!options.interrupted.load()) {
        let run_id = root.driver.RunId.new(run_id_next.fetch_add(1));
        log.info(
            `worker ${worker_id} entering iteration ${iteration} (run_id=${run_id})`,
        );
        let test_start = bombadil_schema.Time.from_system_time(baml.time.Instant.now());
        let run_deadline = baml.time.Instant.now() + options.time_limit_run;
        if (test_start >= fuzz_deadline) {
            break;
        }
        let run_seed = rng.random_int();
        let mode: FuzzMode = if (options.swarm) {
            FuzzModeSwarm {
                seed: run_seed,
                action_probability: 0.3 + float.random(rng = rng) * 0.5,
            }
        } else {
            FuzzModeRandomWalk {}
        };
        let setup_result: (root.specification.verifier.Verifier<T>, S, O.Writer)
            | root.driver.SessionDeadline
            | root.driver.DriverError = {
            let verifier = root.specification.verifier
                .new_verifier<T>(options.specification_bundle) catch (e) {
                    let se: root.specification.result.SpecificationError =>
                        throw se.to_driver_error(),
                };
            let session = options.driver.new_session_until(run_id, run_deadline);
            let writer = baml.sync.atomic(writer_lock, () -> O.Writer {
                options.output_writer.trace_writer(run_id)
            });
            (verifier, session, writer)
        } catch (e) {
            let dl: root.driver.SessionDeadline => dl,
            let err: root.driver.DriverError => err,
        };
        let (let verifier, let session, let trace_writer) = match (setup_result) {
            let ready: (root.specification.verifier.Verifier<T>, S, O.Writer) => ready,
            root.driver.SessionDeadline => break,
            let err: root.driver.DriverError => {
                if (!options.interrupted.load()) {
                    let msg = err.to_string();
                    log.error(`worker ${worker_id} failed to set up run ${run_id}: ${msg}`);
                    worker_channel.send(WorkerMessageSetupFailed { error: msg }) catch (ce) {
                        baml.sync.ChannelClosed => null,
                    };
                }
                break;
            },
        };

        worker_channel.send(WorkerMessageStart {
            worker_id: worker_id,
            run_id: run_id,
        }) catch (e) {
            baml.sync.ChannelClosed => {
                log.error("failed to send worker message: channel closed");
            },
        };

        let candidate_deadline = test_start + options.time_limit_run;
        let test_deadline = if (candidate_deadline < fuzz_deadline) {
            candidate_deadline
        } else {
            fuzz_deadline
        };
        let strategy = FuzzStrategy<A, T, St, Inner> {
            inner: (options.strategy)(),
            observed: false,
            worker_id: worker_id,
            run_id: run_id,
            rng: _seed_to_rng(run_seed),
            test_start: test_start,
            test_deadline: test_deadline,
            worker_tx: worker_channel,
            mode: mode,
            excluded: {},
        };

        let weights_run: root.model.WeightsRun<A, T>? = if let w: root.model.Weights<
            A,
            T,
        > = options.weights {
            root.model.WeightsRun.new<A, T>(w)
        } else {
            null
        };

        let run_result: ExitReason | root.driver.DriverError = {
            let value = root.runner.run<A, T, St, S, FuzzStrategy<A, T, St, Inner>, O.Writer>(
                session,
                strategy,
                verifier,
                trace_writer,
                options.templates,
                weights_run,
                options.interrupted,
            );
            log.info(
                `worker ${worker_id} finished runner.run (iteration=${iteration}, run_id=${run_id}, result=${value})`,
            );
            value
        } catch (e) {
            let err: root.driver.DriverError => {
                log.error(
                    `worker ${worker_id} run ended with an error (iteration=${iteration}, run_id=${run_id}): ${err.to_string()}`,
                );
                err
            },
        };

        // A run that the campaign's end or an interrupt cut short before
        // its first state is not a failure of that run.
        let cut_short = match (run_result) {
            ExitReason.TimeLimit => strategy.test_deadline == fuzz_deadline,
            ExitReason.Interrupted => true,
            _ => false,
        };
        let failure: string? = match (run_result) {
            ExitReason.Stalled => "driver stalled",
            let err: root.driver.DriverError => err.to_string(),
            _ => {
                if (!strategy.observed && !cut_short) {
                    "run ended before evaluating any state"
                } else {
                    null
                }
            },
        };
        if let err_msg: string = failure {
            worker_channel.send(WorkerMessageFailed {
                run_id: run_id,
                error: err_msg,
            }) catch (e) {
                baml.sync.ChannelClosed => {
                    log.error("failed to send worker message: channel closed");
                },
            };
        }

        iteration += 1;
    }
}

function _pad_center(text: string, width: int) -> string throws never {
    if (text.length() >= width) {
        return text;
    }
    let total = width - text.length();
    let left = total / 2;
    let right = total - left;
    `${" ".repeat(left)}${text}${" ".repeat(right)}`
}

function _pad_left(text: string, width: int) -> string throws never {
    if (text.length() >= width) {
        return text;
    }
    `${" ".repeat(width - text.length())}${text}`
}

function _format_fuzz_dashboard<A extends root.render.Format>(
    state: _FuzzState<A>,
    last: bool,
    interrupted: bool,
) -> string throws never {
    let sep = "  ";
    let lines: string[] = [];
    let header = `${_pad_center("Worker", 6)}${sep}${_pad_center("Run", 3)}${sep}${_pad_center("Violations", 10)}${sep}${_pad_center("SPS", 6)}${sep}${_pad_center("Time", 9)}${sep}Action`;
    lines.push(`\u{001b}[2J\u{001b}[H${root.styled.bold(header)}`);

    for (let worker in state.workers) {
        let run_label = if let rid: root.driver.RunId = worker.run_id {
            `${rid}`
        } else {
            "-"
        };
        let prefix = `${_pad_center(`${worker.worker_id.value}`, 6)}${sep}${_pad_center(run_label, 3)}${sep}${_pad_center(`${worker.violations_count}`, 10)}${sep}`;
        if let last_entry: (baml.time.Duration, A) = worker.actions.last() {
            let (let last_time, let last_action) = last_entry;
            let sps_col = _format_sps(worker.actions, last_time);
            let time_str = root.render.formatted(last_time).to_string();
            let act_str = root.render.formatted(last_action).to_string();
            lines.push(
                `${prefix}${sps_col}${sep}${_pad_left(time_str, 9)}${sep}${act_str}`,
            );
        } else {
            lines.push(prefix);
        }
    }

    lines.push("");
    let prop_keys: string[] = state.property_violation_run_ids.keys().collect();
    prop_keys.sort_by((a, b) -> { a.cmp(b) });
    if (prop_keys.length() > 0) {
        lines.push(
            `${root.styled.bold("Violated properties (and their run IDs):")}\n`,
        );
    }
    for (let prop_name in prop_keys) {
        let ids = state.property_violation_run_ids[prop_name];
        if (ids.length() > 0) {
            let id_list = ids.map((id) -> { `${id}` }).join(", ");
            lines.push(`${root.styled.red(prop_name)}: ${id_list}`);
        }
    }
    if (!last && interrupted) {
        lines.push("\nShutting down...");
    }
    `${lines.join("\n")}\n`
}

function _format_sps<A>(
    actions: stdx.ring_buffer.RingBuffer<(baml.time.Duration, A)>,
    last_time: baml.time.Duration,
) -> string throws never {
    if (actions.len() <= 1) {
        return _pad_left("", 6);
    }
    let first_entry = actions.first() ?? return _pad_left("", 6);
    let delta_ns = last_time.to_nanoseconds() - first_entry.0.to_nanoseconds();
    if (delta_ns <= 0n) {
        return _pad_left("", 6);
    }
    let secs = float.parse(delta_ns.to_string()) catch (e) {
        baml.errors.ParseError => 0.0,
    };
    let sps = actions.len() * 1.0 / (secs / 1_000_000_000.0);
    _pad_left(root.render.format_f64_1dp(sps), 6)
}

function _render_loop_spawn<A extends root.render.Format>(
    interrupted: root.driver.AtomicBool,
    finished: root.driver.AtomicBool,
    state: _FuzzState<A>,
) -> baml.future.Future<void, never> throws never {
    spawn {
        while (true) {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(100n));
            let last = finished.load();
            let is_int = interrupted.load();
            let snapshot = baml.sync.atomic(state, () -> string {
                _format_fuzz_dashboard<A>(state, last, is_int)
            });
            baml.io.print(snapshot);
            if (last) {
                return;
            }
        }
    }
}

/// Strategy used by each fuzzer worker to run swarm or random-walk exploration.
class FuzzStrategy<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A>,
    St extends root.driver.RunState,
    Inner extends root.runner.RunStrategy<A, T, St>,
> {
    inner: Inner,
    observed: bool,
    worker_id: WorkerId,
    run_id: root.driver.RunId,
    rng: baml.random.Rng,
    test_start: bombadil_schema.Time,
    test_deadline: bombadil_schema.Time,
    worker_tx: baml.sync.Channel<WorkerMessage<A>>,
    mode: FuzzMode,
    /// Templates swarm testing left out, for debug logging.
    excluded: map<string, T[]>,

    function send_step(
        self,
        state: St,
        action_selected: A?,
        violations: root.runner.PropertyViolation[],
    ) -> void throws never {
        let diff = state.timestamp().as_micros() - self.test_start.as_micros();
        let clamped = if (diff > 0n) { diff } else { 0n };
        let time_relative = baml.time.Duration.from_microseconds(clamped);
        self.worker_tx.send(WorkerMessageStep {
            worker_id: self.worker_id,
            run_id: self.run_id,
            time_relative: time_relative,
            action_selected: action_selected,
            violations: violations,
        }) catch (e) {
            baml.sync.ChannelClosed => {
                log.error("failed to send worker message: channel closed");
            },
        };
    }

    function pick_action(self, leaves: root.tree.Leaves<T>) -> root.model.Picked<A>
        throws root.driver.DriverError
    {
        if (!leaves.as_slice()) {
            throw root.driver.DriverError.new("no actions available");
        }
        let chosen = leaves.pick(self.rng) catch (e) {
            let err: root.tree.TreeError => throw root.driver.DriverError.new(err.message),
        };
        root.model.Picked.generate<A, T>(chosen, self.rng)
    }

    implements root.runner.RunStrategy<A, T, St> {
        type StopValue = ExitReason;

        function on_new_state(
            self,
            state: St,
            leaves: root.tree.Leaves<T>,
            last_action: A?,
            snapshots: bombadil_schema.Snapshot[],
            properties: root.runner.PropertiesState,
        ) -> root.runner.ControlFlow<ExitReason, root.model.Picked<A>>
            throws root.driver.DriverError
        {
            // The last state of a run can still violate properties, whichever
            // way the run stops.
            self.observed = true;
            let violations = [...properties.violations];

            if (properties.all_definite) {
                log.info("all properties are definite, stopping");
                self.send_step(state, null, violations);
                return root.runner.ControlFlowStop {
                    value: ExitReason.AllDefinite,
                };
            }

            if (
                bombadil_schema.Time.from_system_time(baml.time.Instant.now()) >= self.test_deadline
            ) {
                log.info("time limit reached, stopping");
                self.send_step(state, null, violations);
                return root.runner.ControlFlowStop {
                    value: ExitReason.TimeLimit,
                };
            }

            let inner_cf =
                self.inner.on_new_state(state, leaves, last_action, snapshots, properties);
            if (inner_cf is root.runner.ControlFlowStop<Inner.StopValue>) {
                log.info("wrapped strategy stopped, stopping");
                self.send_step(state, null, violations);
                return root.runner.ControlFlowStop {
                    value: ExitReason.Stopped,
                };
            }

            let picked = self.pick_action(leaves);
            self.send_step(state, picked.action, violations);
            root.runner.ControlFlowContinue { value: picked }
        }

        function deadline(self) -> bombadil_schema.Time? {
            self.test_deadline
        }

        function on_time_limit(self) -> ExitReason {
            ExitReason.TimeLimit
        }

        function on_stalled(self) -> ExitReason {
            ExitReason.Stalled
        }

        function on_interrupted(self) -> ExitReason {
            ExitReason.Interrupted
        }

        function constrain(self, state: St, tree: root.tree.Tree<T>) -> root.tree.Tree<T> {
            let constrained = self.inner.constrain(state, tree);
            match (self.mode) {
                FuzzModeRandomWalk => constrained,
                let sw: FuzzModeSwarm => swarm<A, T>(sw.seed, sw.action_probability, constrained),
            }
        }
    }
}

/// Computes the deterministic 64-bit swarm hash of `(seed, template)`.
function swarm_hash<A, T extends root.driver.ActionTemplate<A>>(seed: int, template: T) -> bigint
    throws never
{
    let hasher = stdx.hash.StableHasher.default();
    hasher.write_u64(seed);
    template.category_hash(hasher);
    stdx.hash.as_u64(hasher.finish())
}

/// Whether swarm testing with `(seed, action_probability)` includes `template`.
function swarm_includes<A, T extends root.driver.ActionTemplate<A>>(
    seed: int,
    action_probability: float,
    template: T,
) -> bool throws never {
    let shift = 64 - SWARM_HASH_BIT_WIDTH + 0n;
    let top = (swarm_hash<A, T>(seed, template) >> shift).to_int() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    let n = top * 1.0 / (2.0).pow(SWARM_HASH_BIT_WIDTH * 1.0);
    n < action_probability
}

/// Swarm testing leaves templates out of `tree`, unless that leaves none.
function swarm<A, T extends root.driver.ActionTemplate<A>>(
    seed: int,
    action_probability: float,
    tree: root.tree.Tree<T>,
) -> root.tree.Tree<T> throws never {
    let includes = (template: T) -> bool {
        swarm_includes<A, T>(seed, action_probability, template)
    };
    if (tree.any(includes)) {
        tree.filter(includes)
    } else {
        tree
    }
}

// ============================================================================
// Tests (port of lib/bombadil/src/fuzzer.rs tests + integration tests)
// ============================================================================

class _SwarmKey {
    value: int,

    implements root.render.Format {
        function format(self) -> string {
            `key(${self.value})`
        }
    }

    implements root.driver.ActionTemplate<_SwarmKey> {
        function generate(self, rng: baml.random.Rng) -> _SwarmKey {
            self
        }

        function accepts(self, original: _SwarmKey) -> bool {
            self.value == original.value
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            hasher.write_u8(self.value);
        }

        function contains(self, other: Self) -> bool {
            self.value == other.value
        }
    }

    implements root.driver.FromGeneratedAction {
        function from_generated(value: baml.json.json) -> Self throws root.driver.DriverError {
            match (value) {
                let n: int => _SwarmKey { value: n },
                _ => throw root.driver.DriverError.new("expected integer _SwarmKey"),
            }
        }
    }
}

function _draw_swarm_leaves(
    tc: hegel_test.TestCase,
) -> (root.tree.Weight, root.tree.Tree<_SwarmKey>)[]
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let keys = tc.draw_silent(hegel_test.lists(hegel_test.integers(0, 255), 0, 4));
    keys.map((k) -> { (1, root.tree.Tree.leaf(_SwarmKey { value: k })) })
}

function _draw_swarm_tree(tc: hegel_test.TestCase) -> root.tree.Tree<_SwarmKey>
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let branches = _draw_swarm_leaves(tc);
    if (tc.draw_silent(hegel_test.booleans())) {
        branches.push((1, root.tree.Tree.branch(_draw_swarm_leaves(tc))));
    }
    root.tree.Tree.branch(branches)
}

class _FuzzTestState {
    step: int,
    started_at: baml.time.Instant,

    implements root.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.from_system_time(
                self.started_at + baml.time.Duration.from_milliseconds(self.step + 0n),
            )
        }
    }
}

class _FuzzTestSession {
    state: _FuzzTestState,

    implements root.driver.InterfaceSession {
        type Action = _SwarmKey;
        type ActionTemplate = _SwarmKey;
        type State = _FuzzTestState;

        function stall_timeout(self) -> baml.time.Duration {
            baml.time.Duration.from_seconds(5n)
        }

        function terminate(self) -> void {
            return;
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> root.driver.DriverEvent<_FuzzTestState>? {
            root.driver.DriverEventStateChanged {
                state: _FuzzTestState {
                    step: self.state.step,
                    started_at: self.state.started_at,
                },
            }
        }

        function apply(self, action: _SwarmKey, state: _FuzzTestState) -> void {
            self.state.step += 1;
        }

        function extract_snapshots(
            self,
            state: _FuzzTestState,
            last_action: _SwarmKey?,
        ) -> bombadil_schema.Snapshot[] {
            [
                bombadil_schema.Snapshot {
                    index: 0,
                    name: "step",
                    value: state.step,
                    time: state.timestamp(),
                    excluded: false,
                },
            ]
        }

        function state_timestamp(self, state: _FuzzTestState) -> baml.time.Instant {
            self.state.started_at + baml.time.Duration.from_milliseconds(state.step + 0n)
        }
    }
}

class _FuzzTestDriver {
    fail_setup: string?,
    deadline_setup: bool,

    implements root.driver.InterfaceDriver {
        type Session = _FuzzTestSession;
        type ActionTemplate = _SwarmKey;

        function new_session(self, run_id: root.driver.RunId) -> _FuzzTestSession
            throws root.driver.DriverError
        {
            if let err: string = self.fail_setup {
                throw root.driver.DriverError.new(err);
            }
            _FuzzTestSession {
                state: _FuzzTestState {
                    step: 0,
                    started_at: baml.time.Instant.now(),
                },
            }
        }

        function new_session_until(
            self,
            run_id: root.driver.RunId,
            deadline: baml.time.Instant,
        ) -> _FuzzTestSession throws root.driver.DriverError | root.driver.SessionDeadline {
            if (self.deadline_setup) {
                throw root.driver.SessionDeadline {};
            }
            self.new_session(run_id)
        }
    }
}

class _FuzzUnit {}

class _FuzzInnerStrategy {
    max_steps: int,

    implements root.runner.RunStrategy<_SwarmKey, _SwarmKey, _FuzzTestState> {
        type StopValue = _FuzzUnit;

        function on_new_state(
            self,
            state: _FuzzTestState,
            leaves: root.tree.Leaves<_SwarmKey>,
            last_action: _SwarmKey?,
            snapshots: bombadil_schema.Snapshot[],
            properties: root.runner.PropertiesState,
        ) -> root.runner.ControlFlow<_FuzzUnit, root.model.Picked<_SwarmKey>> {
            if (state.step >= self.max_steps) {
                return root.runner.ControlFlowStop {
                    value: _FuzzUnit {},
                };
            }
            let first = leaves.as_slice()[0].0;
            root.runner.ControlFlowContinue {
                value: root.model.Picked.generate<_SwarmKey, _SwarmKey>(
                    first,
                    baml.random.SystemRandom.get(),
                ),
            }
        }

        function deadline(self) -> bombadil_schema.Time? {
            null
        }

        function on_time_limit(self) -> _FuzzUnit {
            _FuzzUnit {}
        }

        function on_stalled(self) -> _FuzzUnit {
            _FuzzUnit {}
        }

        function on_interrupted(self) -> _FuzzUnit {
            _FuzzUnit {}
        }
    }
}

testset "fuzzer" {
    test "swarm_keeps_the_included_templates_or_all_when_none_is" {
        hegel_test.hegel(
            (tc) -> {
                let tree = _draw_swarm_tree(tc);
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let action_probability = tc.draw(hegel_test.floats(0.0, 1.0));
                let swarmed = swarm<_SwarmKey, _SwarmKey>(seed, action_probability, tree);
                let included = tree.values().filter((k) -> {
                    swarm_includes<_SwarmKey, _SwarmKey>(seed, action_probability, k)
                });
                if (!included) {
                    assert.equal(swarmed, tree);
                } else {
                    assert.equal(swarmed.values(), included);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "fuzz_exits_on_violation_and_collects_run_ids" {
        let bundle = root.specification.bundler.bundle_source(`
            import { always, actions, extract } from "@antithesishq/bombadil";
            const step = extract((s) => s.step);
            export const always_ok = always(() => step.current !== 2);
            export const keys = actions(() => [1, 2]);
        `);
        let result = fuzz<
            _SwarmKey,
            _SwarmKey,
            _FuzzTestState,
            _FuzzTestSession,
            _FuzzTestDriver,
            root.driver.NoopOutputWriter<_SwarmKey, _SwarmKey, _FuzzTestState>,
            _FuzzInnerStrategy,
        >(FuzzOptions {
            rng: _seed_to_rng(7),
            driver: _FuzzTestDriver {
                fail_setup: null,
                deadline_setup: false,
            },
            specification_bundle: bundle,
            strategy: () -> _FuzzInnerStrategy { _FuzzInnerStrategy { max_steps: 5 } },
            output_writer: root.driver.NoopOutputWriter.new<_SwarmKey, _SwarmKey, _FuzzTestState>(),
            templates: null,
            weights: null,
            interrupted: root.driver.AtomicBool.new(false),
            time_limit_fuzz: baml.time.Duration.from_seconds(5n),
            time_limit_run: baml.time.Duration.from_seconds(2n),
            swarm: true,
            parallelism: 2,
            exit_on_violation: true,
        });
        assert.equal(result.exit_reason, FuzzExitReason.ExitOnViolation);
        assert.is_true(result.runs_count >= 1);
        assert.is_true(result.violation_run_ids().length() >= 1);
        assert.equal(result.setup_errors.length(), 0);
        assert.equal(result.worker_panics.length(), 0)
    }

    test "fuzz_reports_workers_failed_setup" {
        let bundle = root.specification.bundler.bundle_source(`
            import { always, actions } from "@antithesishq/bombadil";
            export const ok = always(() => true);
            export const keys = actions(() => [1]);
        `);
        let result = fuzz<
            _SwarmKey,
            _SwarmKey,
            _FuzzTestState,
            _FuzzTestSession,
            _FuzzTestDriver,
            root.driver.NoopOutputWriter<_SwarmKey, _SwarmKey, _FuzzTestState>,
            _FuzzInnerStrategy,
        >(FuzzOptions {
            rng: _seed_to_rng(1),
            driver: _FuzzTestDriver {
                fail_setup: "handshake refused",
                deadline_setup: false,
            },
            specification_bundle: bundle,
            strategy: () -> _FuzzInnerStrategy { _FuzzInnerStrategy { max_steps: 1 } },
            output_writer: root.driver.NoopOutputWriter.new<_SwarmKey, _SwarmKey, _FuzzTestState>(),
            templates: null,
            weights: null,
            interrupted: root.driver.AtomicBool.new(false),
            time_limit_fuzz: baml.time.Duration.from_seconds(5n),
            time_limit_run: baml.time.Duration.from_seconds(2n),
            swarm: false,
            parallelism: 2,
            exit_on_violation: false,
        });
        assert.equal(result.exit_reason, FuzzExitReason.WorkersFailedSetup);
        assert.equal(result.runs_count, 0);
        assert.equal(result.setup_errors, [
            "handshake refused",
            "handshake refused",
        ]);
        assert.equal(result.worker_panics.length(), 0)
    }

    test "fuzz_session_deadline_stops_without_setup_error_and_bails_when_unobserved" {
        let bundle = root.specification.bundler.bundle_source(`
            import { always, actions } from "@antithesishq/bombadil";
            export const ok = always(() => true);
            export const keys = actions(() => [1]);
        `);
        let err_msg = {
            fuzz<
                _SwarmKey,
                _SwarmKey,
                _FuzzTestState,
                _FuzzTestSession,
                _FuzzTestDriver,
                root.driver.NoopOutputWriter<_SwarmKey, _SwarmKey, _FuzzTestState>,
                _FuzzInnerStrategy,
            >(FuzzOptions {
                rng: _seed_to_rng(2),
                driver: _FuzzTestDriver {
                    fail_setup: null,
                    deadline_setup: true,
                },
                specification_bundle: bundle,
                strategy: () -> _FuzzInnerStrategy { _FuzzInnerStrategy { max_steps: 1 } },
                output_writer: root.driver.NoopOutputWriter.new<
                    _SwarmKey,
                    _SwarmKey,
                    _FuzzTestState,
                >(),
                templates: null,
                weights: null,
                interrupted: root.driver.AtomicBool.new(false),
                time_limit_fuzz: baml.time.Duration.from_seconds(5n),
                time_limit_run: baml.time.Duration.from_seconds(2n),
                swarm: false,
                parallelism: 1,
                exit_on_violation: false,
            });
            ""
        } catch (e) {
            let err: root.driver.DriverError => err.to_string(),
        };
        assert.equal(err_msg, "fuzz campaign ended before evaluating any state")
    }
}
