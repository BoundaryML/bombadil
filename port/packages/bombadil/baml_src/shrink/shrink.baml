// Parallel ddmin-style trace shrinking with flakiness calibration and confirmation.
// Port of `lib/bombadil/src/shrink/mod.rs`.

/// Acceptable risk of discarding a failing candidate that happened not to
/// reproduce in any of its tries.
const CANDIDATE_MISS_PROBABILITY_MAX: float = 0.1;

/// Tuning parameters for trace shrinking.
class ShrinkSettings {
    calibration_runs: int,
    confirmation_runs_max: int,
    confirmation_ratio_min: float,
    pool_size: int,
    /// Maximum candidate retries (actual count depends on calibrated reproduction rate).
    candidate_tries_max: int,

    function default() -> ShrinkSettings throws never {
        ShrinkSettings {
            calibration_runs: 3,
            confirmation_runs_max: 5,
            confirmation_ratio_min: 0.25,
            pool_size: 1,
            candidate_tries_max: 5,
        }
    }
}

/// Options for running `shrink`.
class ShrinkOptions<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    Inner extends root.runner.RunStrategy<A, T, St>,
    W extends root.driver.TraceWriter<A, T, St>,
> {
    driver: D,
    /// Bundled specification each run builds its verifier from.
    specification_bundle: string,
    strategy: () -> Inner throws never,
    trace_writer: (string) -> W throws root.driver.DriverError,
    trace: TraceActions<A>,
    property_name: string?,
    output_path: string,
    output_path_overwrite: bool,
    parallelism: int,
    interrupted: root.driver.AtomicBool,
    time_limit: baml.time.Duration?,
    settings: ShrinkSettings,
}

enum ShrinkExitReason {
    /// No smaller failing sequence found.
    Minimal,
    TimeLimit,
    Interrupted,
}

class Reproductions {
    hit_count: int,
    run_count: int,
}

class ShrinkResult {
    property_name: string,
    exit_reason: ShrinkExitReason,
    trace_length_original: int,
    trace_length_truncated: int,
    trace_length_shrunk: int,
    calibration: Reproductions,
    confirmation: Reproductions,
    run_count: int,
    elapsed: baml.time.Duration,
}

enum _RunOutcome {
    Reproduced,
    NotReproduced,
    Pruned,
    Interrupted,
}

class _JobKindCalibration {}

class _JobKindCandidate {}

class _JobKindConfirmation {
    entry: root.driver.RunId,
}

type _JobKind = _JobKindCalibration | _JobKindCandidate | _JobKindConfirmation;

class _Job {
    run_id: root.driver.RunId,
    kind: _JobKind,
    sequence: int[],
}

class _JobResult {
    job: _Job,
    outcome: _RunOutcome?,
    error: string?,
    executed: int[],
}

class _PromoteLock {}

const _PROMOTE_LOCK: _PromoteLock = _PromoteLock {};
const _STAGE_COUNTER: root.driver.AtomicInt = root.driver.AtomicInt { _value: 0 };

function _sequence_hash(sequence: int[]) -> string throws never {
    let hasher = stdx.hash.StableHasher.default();
    hasher.write_usize(sequence.length());
    for (let idx in sequence) {
        hasher.write_u32(idx);
    }
    stdx.hash.to_hex64(hasher.finish())
}

function _validate_output_path(output_path: string, overwrite: bool) -> void throws ShrinkError {
    let meta = baml.fs.metadata(output_path) catch (e) {
        baml.errors.Io => return,
    };
    if (meta.is_file && !overwrite) {
        throw ShrinkError.with_io_kind(
            `trace already exists at ${output_path}. Use --output-path-overwrite to overwrite, or choose a different --output-path.`,
            "already_exists",
        );
    }
    if (meta.is_dir) {
        throw ShrinkError.new(
            `output path must name a trace file, not a directory: ${output_path}`,
        );
    }
}

/// Shrinks a failing trace down to a minimal reproducing subsequence, publishing
/// each confirmed improvement atomically to `options.output_path`.
function shrink<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    Inner extends root.runner.RunStrategy<A, T, St>,
    W extends root.driver.TraceWriter<A, T, St>,
>(options: ShrinkOptions<A, T, St, S, D, Inner, W>) -> ShrinkResult throws ShrinkError {
    if (options.parallelism < 1) {
        throw ShrinkError.new(`parallelism must be >= 1, got ${options.parallelism}`);
    }
    let started = baml.time.Instant.now();
    let deadline: baml.time.Instant? = if let limit: baml.time.Duration = options.time_limit {
        started + limit
    } else {
        null
    };

    let (let property_name, let trace_length_truncated) =
        options.trace.select_property(options.property_name);
    let trace_length_original = options.trace.actions.length();
    let actions = options.trace.actions.slice(0, trace_length_truncated);

    _validate_output_path(options.output_path, options.output_path_overwrite);

    let attempts_path = baml.fs.make_temp_dir("bombadil-shrink-") catch (e) {
        baml.errors.Io => throw ShrinkError.new(e.message),
        baml.errors.InvalidArgument => throw ShrinkError.new(e.message),
    };
    defer {
        baml.fs.remove_dir_all(attempts_path) catch (e) {
            baml.errors.Io => null,
        };
    }

    let bound = root.driver.AtomicInt.new(trace_length_truncated + 1);
    let job_channel: baml.sync.Channel<_Job> = baml.sync.Channel.unbounded();
    let result_channel: baml.sync.Channel<_JobResult> = baml.sync.Channel.unbounded();
    let active_workers = root.driver.AtomicInt.new(options.parallelism);

    let workers: baml.future.Future<void, never>[] = [];
    let w_idx = 0;
    while (w_idx < options.parallelism) {
        workers.push(spawn {
            _shrink_worker<A, T, St, S, D, Inner, W>(
                options,
                actions,
                property_name,
                bound,
                attempts_path,
                job_channel,
                result_channel,
                active_workers,
            );
        });
        w_idx += 1;
    }

    let truncated: int[] = [];
    let ti = 0;
    while (ti < trace_length_truncated) {
        truncated.push(ti);
        ti += 1;
    }

    let coordinator = _Coordinator {
        settings: options.settings,
        output_path: options.output_path,
        attempts_path: attempts_path,
        bound: bound,
        truncated: truncated,
        run_id_next: 0,
        in_flight: 0,
        calibration: _CalibrationPending {
            dispatched: 0,
            run_count: 0,
            successes: [],
            errors: [],
        },
        candidate_tries_max: 1,
        confirmation_hit_count_min: 1,
        pool: [],
        overwrite: options.output_path_overwrite,
        pending: {},
        retries: [],
        retries_cursor: 0,
        tried: {},
        chunk_gen: null,
    };

    baml.io.println(
        `Shrinking for property \`${property_name}\`: ${trace_length_original} actions, ${trace_length_truncated} up to its earliest violation`,
    );
    baml.io.println(
        `Calibrating by replaying the trace ${coordinator.settings.calibration_runs} time(s)...`,
    );

    let loop_outcome: ShrinkExitReason | ShrinkError = _run_coordinator_loop(
        coordinator,
        options.parallelism,
        options.interrupted,
        deadline,
        job_channel,
        result_channel,
    ) catch (e) {
        let err: ShrinkError => err,
    };

    options.interrupted.store(true);
    job_channel.close();
    for (let worker in workers) {
        (await worker) catch (e) {
            let p: baml.panics.Panic => {
                log.error(`shrink worker panicked: ${p.to_string()}`);
            },
        };
    }

    let exit_reason = match (loop_outcome) {
        let err: ShrinkError => throw err,
        let reason: ShrinkExitReason => reason,
    };

    let best = coordinator.pool.at(0)
        ?? throw ShrinkError.new("shrinking stopped before calibration finished");
    let calibration = match (coordinator.calibration) {
        let done: _CalibrationDone => Reproductions {
            hit_count: done.hit_count,
            run_count: done.run_count,
        },
        _CalibrationPending => baml.sys.panic("best exists before calibration done"),
    };
    ShrinkResult {
        property_name: property_name,
        exit_reason: exit_reason,
        trace_length_original: trace_length_original,
        trace_length_truncated: trace_length_truncated,
        trace_length_shrunk: best.sequence.length(),
        calibration: calibration,
        confirmation: Reproductions {
            hit_count: best.hit_count,
            run_count: best.run_count,
        },
        run_count: coordinator.run_id_next,
        elapsed: started.elapsed(),
    }
}

function _run_coordinator_loop(
    coordinator: _Coordinator,
    parallelism: int,
    interrupted: root.driver.AtomicBool,
    deadline: baml.time.Instant?,
    job_channel: baml.sync.Channel<_Job>,
    result_channel: baml.sync.Channel<_JobResult>,
) -> ShrinkExitReason throws ShrinkError {
    let idle = parallelism;
    let poll_timeout = baml.time.Duration.from_milliseconds(100n);
    while (true) {
        if (interrupted.load()) {
            return ShrinkExitReason.Interrupted;
        }
        if let dl: baml.time.Instant = deadline {
            if (dl.elapsed().to_nanoseconds() >= 0n) {
                return ShrinkExitReason.TimeLimit;
            }
        }
        while (idle > 0) {
            let job = coordinator.next_job() ?? break;
            job_channel.send(job) catch (e) {
                baml.sync.ChannelClosed => throw ShrinkError.new("all shrink workers stopped"),
            };
            idle -= 1;
            coordinator.in_flight += 1;
        }
        if (coordinator.in_flight == 0) {
            return ShrinkExitReason.Minimal;
        }
        let received: _JobResult? = result_channel.recv_timeout(poll_timeout) catch (e) {
            baml.errors.Timeout => null,
            baml.sync.ChannelClosed => throw ShrinkError.new("all shrink workers stopped"),
        };
        if let result: _JobResult = received {
            idle += 1;
            coordinator.in_flight -= 1;
            coordinator.handle(result);
        }
    }
}

function _shrink_worker<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A> & root.driver.FromGeneratedAction,
    St extends root.driver.RunState,
    S extends root.driver.InterfaceSession<Action = A, ActionTemplate = T, State = St>,
    D extends root.driver.InterfaceDriver<Session = S, ActionTemplate = T>,
    Inner extends root.runner.RunStrategy<A, T, St>,
    W extends root.driver.TraceWriter<A, T, St>,
>(
    options: ShrinkOptions<A, T, St, S, D, Inner, W>,
    actions: root.model.Recorded<A>[],
    property_name: string,
    bound: root.driver.AtomicInt,
    attempts_path: string,
    job_channel: baml.sync.Channel<_Job>,
    result_channel: baml.sync.Channel<_JobResult>,
    active_workers: root.driver.AtomicInt,
) -> void throws never {
    defer {
        if (active_workers.fetch_add(-1) == 1) {
            result_channel.close();
        }
    }
    for (let job in job_channel) {
        let strategy = _ShrinkStrategy<A, T, St, Inner> {
            inner: (options.strategy)(),
            property_name: property_name,
            actions: actions,
            candidate: job.sequence,
            position: 0,
            executed: [],
            bound: bound,
        };
        let outcome: _RunOutcome? = null;
        let error_msg: string? = null;
        {
            let attempt_path = baml.path.join([attempts_path, `${job.run_id}`]);
            let writer = (options.trace_writer)(attempt_path);
            let verifier = root.specification.verifier
                .new_verifier<T>(options.specification_bundle) catch (e) {
                    let se: root.specification.result.SpecificationError =>
                        throw se.to_driver_error(),
                };
            let session = options.driver.new_session(job.run_id);
            outcome = root.runner.run<A, T, St, S, _ShrinkStrategy<A, T, St, Inner>, W>(
                session,
                strategy,
                verifier,
                writer,
                null,
                null,
                options.interrupted,
            );
        } catch (e) {
            let err: root.driver.DriverError => {
                let msg = err.to_string();
                log.warn(`shrink run ${job.run_id} failed: ${msg}`);
                error_msg = msg;
            },
        };
        result_channel.send(_JobResult {
            job: job,
            outcome: outcome,
            error: error_msg,
            executed: strategy.executed,
        }) catch (e) {
            baml.sync.ChannelClosed => return,
        };
    }
}

class _ShrinkStrategy<
    A extends root.render.Format,
    T extends root.driver.ActionTemplate<A>,
    St extends root.driver.RunState,
    Inner extends root.runner.RunStrategy<A, T, St>,
> {
    inner: Inner,
    property_name: string,
    actions: root.model.Recorded<A>[],
    candidate: int[],
    position: int,
    executed: int[],
    bound: root.driver.AtomicInt,

    implements root.runner.RunStrategy<A, T, St> {
        type StopValue = _RunOutcome;

        function on_new_state(
            self,
            state: St,
            leaves: root.tree.Leaves<T>,
            last_action: A?,
            snapshots: bombadil_schema.Snapshot[],
            properties: root.runner.PropertiesState,
        ) -> root.runner.ControlFlow<_RunOutcome, root.model.Picked<A>>
            throws root.driver.DriverError
        {
            if (properties.violations.some((v) -> { v.name == self.property_name })) {
                return root.runner.ControlFlowStop {
                    value: _RunOutcome.Reproduced,
                };
            }

            let inner_cf =
                self.inner.on_new_state(state, leaves, last_action, snapshots, properties);
            if (inner_cf is root.runner.ControlFlowStop<Inner.StopValue>) {
                return root.runner.ControlFlowStop {
                    value: _RunOutcome.NotReproduced,
                };
            }

            while (self.position < self.candidate.length()) {
                let idx = self.candidate[self.position];
                self.position += 1;
                let recorded = self.actions[idx];
                if let template: bombadil_schema.ActionKey = root.model
                    .accepting_key<A, T>(leaves, recorded)
                {
                    if (self.executed.length() + 1 >= self.bound.load()) {
                        return root.runner.ControlFlowStop {
                            value: _RunOutcome.Pruned,
                        };
                    }
                    self.executed.push(idx);
                    return root.runner.ControlFlowContinue {
                        value: root.model.Picked {
                            action: recorded.action,
                            template: template,
                        },
                    };
                }
                log.debug(`skipping unavailable action: ${recorded.action.format()}`);
            }
            root.runner.ControlFlowStop {
                value: _RunOutcome.NotReproduced,
            }
        }

        function deadline(self) -> bombadil_schema.Time? {
            self.inner.deadline()
        }

        function constrain(self, state: St, tree: root.tree.Tree<T>) -> root.tree.Tree<T> {
            self.inner.constrain(state, tree)
        }

        function on_time_limit(self) -> _RunOutcome {
            _RunOutcome.NotReproduced
        }

        function on_stalled(self) -> _RunOutcome {
            log.warn("shrink run stalled");
            _RunOutcome.NotReproduced
        }

        function on_interrupted(self) -> _RunOutcome {
            _RunOutcome.Interrupted
        }
    }
}

class _CalibrationPending {
    dispatched: int,
    run_count: int,
    successes: (int[], string)[],
    errors: string[],
}

class _CalibrationDone {
    hit_count: int,
    run_count: int,
}

type _Calibration = _CalibrationPending | _CalibrationDone;

class _PoolEntry {
    sequence: int[],
    hit_count: int,
    run_count: int,
    /// Chunk deletion has been done with this as its base.
    exhausted: bool,
}

class _Pending {
    run_id: root.driver.RunId,
    sequence: int[],
    path: string,
    hit_count: int,
    run_count: int,
    in_flight: int,
}

class _Coordinator {
    settings: ShrinkSettings,
    output_path: string,
    attempts_path: string,
    bound: root.driver.AtomicInt,
    truncated: int[],
    run_id_next: int,
    in_flight: int,
    calibration: _Calibration,
    candidate_tries_max: int,
    confirmation_hit_count_min: int,
    pool: _PoolEntry[],
    overwrite: bool,
    pending: map<int, _Pending>,
    retries: int[][],
    retries_cursor: int,
    tried: map<string, int>,
    chunk_gen: ChunkDeletion?,

    function next_run_id(self) -> root.driver.RunId throws never {
        let id = root.driver.RunId.new(self.run_id_next);
        self.run_id_next += 1;
        id
    }

    function run_path(self, run_id: root.driver.RunId) -> string throws never {
        baml.path.join([self.attempts_path, `${run_id}`])
    }

    function remove_run(self, run_id: root.driver.RunId) -> void throws never {
        let path = self.run_path(run_id);
        baml.fs.remove(path) catch (e) {
            baml.errors.Io => null,
        };
    }

    function next_job(self) -> _Job? throws never {
        if let pending_cal: _CalibrationPending = self.calibration {
            if (pending_cal.dispatched < self.settings.calibration_runs) {
                pending_cal.dispatched += 1;
                return _Job {
                    run_id: self.next_run_id(),
                    kind: _JobKindCalibration {},
                    sequence: [...self.truncated],
                };
            }
            return null;
        }

        if let conf: _Job = self._next_confirmation_job() {
            return conf;
        }
        if let retry: _Job = self._next_retry_job() {
            return retry;
        }
        self._next_generated_job()
    }

    function _next_confirmation_job(self) -> _Job? throws never {
        let max_runs = self.settings.confirmation_runs_max;
        let min_hits = self.confirmation_hit_count_min;
        let confirmable: (int, int)[] = [];
        for (let key in self.pending.keys()) {
            let p = self.pending[key];
            if (p.run_count + p.in_flight < max_runs && p.hit_count + p.in_flight < min_hits) {
                confirmable.push((p.sequence.length(), key));
            }
        }
        if (!confirmable) {
            return null;
        }
        confirmable.sort_by((a, b) -> {
            let c = a.0.cmp(b.0);
            if (c != baml.ops.Ordering.Equal) {
                c
            } else {
                a.1.cmp(b.1)
            }
        });
        let entry_id = confirmable[0].1;
        let entry = self.pending[entry_id];
        entry.in_flight += 1;
        _Job {
            run_id: self.next_run_id(),
            kind: _JobKindConfirmation {
                entry: entry.run_id,
            },
            sequence: [...entry.sequence],
        }
    }

    function _next_retry_job(self) -> _Job? throws never {
        let current_bound = self.bound.load();
        while (self.retries_cursor < self.retries.length()) {
            let seq = self.retries[self.retries_cursor];
            self.retries_cursor += 1;
            if (seq.length() < current_bound) {
                let h = _sequence_hash(seq);
                self.tried.set(h, (self.tried.get(h) ?? 0) + 1);
                return _Job {
                    run_id: self.next_run_id(),
                    kind: _JobKindCandidate {},
                    sequence: seq,
                };
            }
        }
        null
    }

    function _next_generated_job(self) -> _Job? throws never {
        while (true) {
            if (self.chunk_gen == null) {
                let entry = self.pool.find((e) -> { !e.exhausted }) ?? return null;
                entry.exhausted = true;
                log.info(
                    `deleting chunks from a sequence of ${entry.sequence.length()} actions`,
                );
                self.chunk_gen = ChunkDeletion.new(entry.sequence, entry.sequence.length() / 2);
            }
            let gen = self.chunk_gen ?? return null;
            if let candidate: int[] = gen.next() {
                let h = _sequence_hash(candidate);
                let tries = self.tried.get(h) ?? 0;
                if (tries > 0) {
                    continue;
                }
                self.tried.set(h, tries + 1);
                return _Job {
                    run_id: self.next_run_id(),
                    kind: _JobKindCandidate {},
                    sequence: candidate,
                };
            } else {
                self.chunk_gen = null;
            }
        }
    }

    function handle(self, result: _JobResult) -> void throws ShrinkError {
        let reproduced = result.outcome == _RunOutcome.Reproduced;
        match (result.job.kind) {
            _JobKindCalibration => self._handle_calibration(result, reproduced),
            _JobKindCandidate => self._handle_candidate(result, reproduced),
            let conf: _JobKindConfirmation =>
                self._handle_confirmation(conf.entry, result, reproduced),
        }
    }

    function _handle_calibration(self, result: _JobResult, reproduced: bool) -> void
        throws ShrinkError
    {
        let path = self.run_path(result.job.run_id);
        if (!reproduced) {
            self.remove_run(result.job.run_id);
        }
        let cal = match (self.calibration) {
            let pending: _CalibrationPending => pending,
            _CalibrationDone => baml.sys.panic("calibration result after calibration"),
        };
        cal.run_count += 1;
        if (reproduced) {
            cal.successes.push((result.executed, path));
        } else if let err_msg: string = result.error {
            cal.errors.push(err_msg);
        }
        if (cal.run_count == self.settings.calibration_runs) {
            self._finish_calibration(cal);
        }
    }

    function _handle_candidate(self, result: _JobResult, reproduced: bool) -> void throws never {
        if (reproduced) {
            self._on_success(result.job.run_id, result.executed);
            return;
        }
        self.remove_run(result.job.run_id);
        let tries = self.tried.get(_sequence_hash(result.job.sequence)) ?? 0;
        let retry = match (result.outcome) {
            null | _RunOutcome.NotReproduced => true,
            _RunOutcome.Pruned | _RunOutcome.Interrupted => false,
            _RunOutcome.Reproduced => false,
        };
        if (
            retry
                && tries < self.candidate_tries_max
                && result.job.sequence.length() < self.bound.load()
        ) {
            self.retries.push(result.job.sequence);
        }
    }

    function _handle_confirmation(
        self,
        entry_id: root.driver.RunId,
        result: _JobResult,
        reproduced: bool,
    ) -> void throws ShrinkError {
        if (reproduced && result.executed.length() < result.job.sequence.length()) {
            self._on_success(result.job.run_id, result.executed);
        } else {
            self.remove_run(result.job.run_id);
        }
        let pending = self.pending.get(entry_id.value) ?? return;
        pending.in_flight -= 1;
        pending.run_count += 1;
        if (reproduced) {
            pending.hit_count += 1;
        }
        if (pending.hit_count >= self.confirmation_hit_count_min) {
            self._confirm(entry_id);
        } else if (
            pending.run_count - pending.hit_count
                > self.settings.confirmation_runs_max - self.confirmation_hit_count_min
        ) {
            self.pending.delete(entry_id.value);
            baml.io.println(
                `  ${pending.sequence.length()} actions: rejected, reproduced ${pending.hit_count}/${pending.run_count}`,
            );
            self.remove_run(entry_id);
        }
    }

    function _finish_calibration(self, cal: _CalibrationPending) -> void throws ShrinkError {
        let hit_count = cal.successes.length();
        let run_count = cal.run_count;
        self.calibration = _CalibrationDone {
            hit_count: hit_count,
            run_count: run_count,
        };
        if (hit_count == 0) {
            let msg =
                `the violation did not reproduce in any of the ${run_count} calibration run(s)`;
            let full_msg = if let first_err: string = cal.errors.at(0) {
                `${msg} (${cal.errors.length()} run(s) failed, first error: ${first_err})`
            } else {
                msg
            };
            throw ShrinkError.new(full_msg);
        }

        let rate = hit_count * 1.0 / (run_count * 1.0);
        let raw_tries = if (rate >= 1.0) {
            1
        } else {
            (CANDIDATE_MISS_PROBABILITY_MAX.ln() / (1.0 - rate).ln()).iceil() catch (e) {
                baml.errors.InvalidArgument => self.settings.candidate_tries_max,
            }
        };
        self.candidate_tries_max = _clamp_int(raw_tries, 1, self.settings.candidate_tries_max);

        let raw_confirm = (
            self.settings.confirmation_ratio_min
                * rate
                * (self.settings.confirmation_runs_max * 1.0)
        )
            .iceil() catch (e) {
                baml.errors.InvalidArgument => 1,
            };
        self.confirmation_hit_count_min =
            _clamp_int(raw_confirm, 1, self.settings.confirmation_runs_max);

        let successes = [...cal.successes];
        successes.sort_by_key((pair) -> { pair.0.length() });
        let (let best_exec, let best_path) = successes[0];
        let i = 1;
        while (i < successes.length()) {
            baml.fs.remove(successes[i].1) catch (e) {
                baml.errors.Io => null,
            };
            i += 1;
        }
        baml.io.println(
            `Reproduced in ${hit_count}/${run_count} calibration run(s), retrying candidates up to ${self.candidate_tries_max} time(s)`,
        );
        self._promote(best_path);
        self.bound.store(best_exec.length());
        baml.io.println(`  ${best_exec.length()} actions`);
        self.pool.push(_PoolEntry {
            sequence: best_exec,
            hit_count: hit_count,
            run_count: run_count,
            exhausted: false,
        });
    }

    function _on_success(self, run_id: root.driver.RunId, executed: int[]) -> void throws never {
        let already_in_pool = self.pool.some((e) -> { e.sequence == executed });
        let already_pending = false;
        for (let key in self.pending.keys()) {
            if (self.pending[key].sequence == executed) {
                already_pending = true;
                break;
            }
        }
        if (executed.length() >= self.bound.load() || already_in_pool || already_pending) {
            self.remove_run(run_id);
            return;
        }
        log.info(`${executed.length()} actions reproduced, confirming`);
        self.pending.set(run_id.value, _Pending {
            run_id: run_id,
            sequence: executed,
            path: self.run_path(run_id),
            hit_count: 0,
            run_count: 0,
            in_flight: 0,
        });
    }

    function _confirm(self, entry_id: root.driver.RunId) -> void throws ShrinkError {
        let pending = self.pending.get(entry_id.value) ?? baml.sys.panic("pending exists");
        self.pending.delete(entry_id.value);
        let length = pending.sequence.length();
        let entry = _PoolEntry {
            sequence: pending.sequence,
            hit_count: pending.hit_count,
            run_count: pending.run_count,
            exhausted: false,
        };
        if (length < self.bound.load()) {
            baml.io.println(
                `  ${length} actions (reproduced ${entry.hit_count}/${entry.run_count})`,
            );
            self._promote(pending.path);
            self.bound.store(length);
            self.pool.unshift(entry);
            let prev_chunk = if let gen: ChunkDeletion = self.chunk_gen {
                gen.chunk
            } else {
                length / 2
            };
            let next_chunk = if (prev_chunk < length / 2) {
                prev_chunk
            } else {
                length / 2
            };
            self.pool[0].exhausted = true;
            self.chunk_gen = ChunkDeletion.new(self.pool[0].sequence, next_chunk);

            let obsolete: int[] = [];
            for (let key in self.pending.keys()) {
                if (self.pending[key].sequence.length() >= length) {
                    obsolete.push(key);
                }
            }
            for (let key in obsolete) {
                let ob = self.pending[key];
                self.pending.delete(key);
                self.remove_run(ob.run_id);
            }
            let remaining_retries = self.retries
                .slice(self.retries_cursor, self.retries.length())
                .filter((seq) -> { seq.length() < length });
            self.retries = remaining_retries;
            self.retries_cursor = 0;
        } else {
            baml.fs.remove(pending.path) catch (e) {
                baml.errors.Io => null,
            };
            let pos = 0;
            while (pos < self.pool.length() && self.pool[pos].sequence.length() <= length) {
                pos += 1;
            }
            let head = self.pool.slice(0, pos);
            let tail = self.pool.slice(pos, self.pool.length());
            self.pool = [...head, entry, ...tail];
        }
        if (self.pool.length() > self.settings.pool_size) {
            self.pool = self.pool.slice(0, self.settings.pool_size);
        }
    }

    /// Publish a complete trace through a sibling file on the output filesystem.
    function _promote(self, path: string) -> void throws ShrinkError {
        let parent_opt = baml.path.parent(self.output_path);
        let parent = if (parent_opt != null && parent_opt.length() > 0) {
            parent_opt
        } else {
            "."
        };
        let content = _read_all_bytes(path);
        let seq = _STAGE_COUNTER.fetch_add(1);
        let pid = baml.sys.pid();
        let staged = baml.path.join([parent, `.bombadil-shrink-${pid}-${seq}.tmp`]);
        baml.fs.write_bytes(staged, content) catch (e) {
            let io: baml.errors.Io => throw _shrink_io_error(io.message),
        };
        baml.sync.atomic(_PROMOTE_LOCK, () -> void {
            if (!self.overwrite) {
                let exists = baml.fs.exists(self.output_path) catch (e) {
                    baml.errors.Io => false,
                };
                if (exists) {
                    baml.fs.remove(staged) catch (e) {
                        baml.errors.Io => null,
                    };
                    throw ShrinkError.with_io_kind(
                        `trace already exists at ${self.output_path}`,
                        "already_exists",
                    );
                }
            }
            baml.fs.rename(staged, self.output_path) catch (e) {
                let io: baml.errors.Io => {
                    baml.fs.remove(staged) catch (re) {
                        baml.errors.Io => null,
                    };
                    throw _shrink_io_error(io.message);
                },
            };
        });
        self.overwrite = true;
        baml.fs.remove(path) catch (e) {
            let io: baml.errors.Io => throw _shrink_io_error(io.message),
        };
    }
}

function _read_all_bytes(path: string) -> uint8array throws ShrinkError {
    let file = baml.fs.open(path, "r") catch (e) {
        let io: baml.errors.Io => throw _shrink_io_error(io.message),
        let ia: baml.errors.InvalidArgument => throw ShrinkError.new(ia.message),
    };
    defer {
        file.close() catch (e) {
            baml.errors.Io => null,
        };
    }
    let buf = bombadil_trace.ByteBuffer.new();
    while (true) {
        let chunk = file.read(65536) catch (e) {
            let io: baml.errors.Io => throw _shrink_io_error(io.message),
        };
        let bytes = chunk ?? break;
        if (bytes.length() == 0) {
            break;
        }
        buf.write_some(bytes);
    }
    buf.to_bytes()
}

function _shrink_io_error(message: string) -> ShrinkError throws never {
    let lower = message.to_lower_case();
    if (lower.includes("no such file") || lower.includes("not found")) {
        return ShrinkError.with_io_kind(message, "not_found");
    }
    if (lower.includes("already exists")) {
        return ShrinkError.with_io_kind(message, "already_exists");
    }
    ShrinkError.new(message)
}

function _clamp_int(val: int, lo: int, hi: int) -> int throws never {
    if (val < lo) {
        lo
    } else if (val > hi) {
        hi
    } else {
        val
    }
}

/// Deletes chunks of decreasing size, like ddmin and afl-tmin. For each size
/// it first tries keeping a single chunk (cheap to run), then removing one.
class ChunkDeletion {
    base: int[],
    chunk: int,
    position: int,
    complements: bool,

    function new(base: int[], chunk: int) -> ChunkDeletion throws never {
        ChunkDeletion {
            base: [...base],
            chunk: if (chunk > 1) { chunk } else { 1 },
            position: 0,
            complements: false,
        }
    }

    function next(self) -> int[]? throws never {
        let length = self.base.length();
        while (true) {
            if (self.chunk == 0 || length == 0) {
                return null;
            }
            let chunks = (length + self.chunk - 1) / self.chunk;
            // With only two chunks, keeping one is the same as removing the other.
            if (self.position >= chunks || (!self.complements && chunks <= 2)) {
                self.position = 0;
                if (self.complements) {
                    self.complements = false;
                    self.chunk = if (self.chunk == 1) { 0 } else { self.chunk / 2 };
                } else {
                    self.complements = true;
                }
                continue;
            }
            let start = self.position * self.chunk;
            let end_raw = start + self.chunk;
            let end = if (end_raw < length) { end_raw } else { length };
            self.position += 1;
            let candidate = if (self.complements) {
                [
                    ...self.base.slice(0, start),
                    ...self.base.slice(end, length),
                ]
            } else {
                self.base.slice(start, end)
            };
            if (candidate.length() > 0) {
                return candidate;
            }
        }
    }
}

function _all_candidates(base: int[], chunk: int) -> int[][] {
    let gen = ChunkDeletion.new(base, chunk);
    let out: int[][] = [];
    while let cand: int[] = gen.next() {
        out.push(cand);
    }
    out
}

testset "shrink_chunk_deletion" {
    test "chunk_deletion_halves_then_quarters" {
        let candidates = _all_candidates([0, 1, 2, 3], 2);
        assert.equal(candidates, [
            // chunk 2: complements only
            [2, 3],
            [0, 1],
            // chunk 1: subsets
            [0],
            [1],
            [2],
            [3],
            // chunk 1: complements
            [1, 2, 3],
            [0, 2, 3],
            [0, 1, 3],
            [0, 1, 2],
        ])
    }

    test "chunk_deletion_single_element" {
        let empty: int[][] = [];
        assert.equal(_all_candidates([7], 0), empty)
    }
}
