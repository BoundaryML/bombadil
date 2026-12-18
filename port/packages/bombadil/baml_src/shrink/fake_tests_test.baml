// Port of `lib/bombadil/src/shrink/fake_tests.rs`.

const _ALPHABET_SIZE: int = 8;
const _PROPERTY_NAME: string = "no_bug";

class _ShrinkFakeAction {
    code: int,

    implements root.render.Format {
        function format(self) -> string {
            `action ${self.code}`
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.code
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            match (j) {
                let n: int => _ShrinkFakeAction { code: n },
                _ => throw baml.json.DecodeError {
                    message: "expected integer action",
                    path: "",
                },
            }
        }
    }
}

class _FlakyDeterministic {}

class _FlakyProb {
    probability: float,
}

class _FlakyBroken {}

type _Flakiness = _FlakyDeterministic | _FlakyProb | _FlakyBroken;

function _drop_probability(flakiness: _Flakiness) -> float {
    match (flakiness) {
        _FlakyDeterministic => 0.0,
        let f: _FlakyProb => f.probability,
        _FlakyBroken => 1.0,
    }
}

/// Every action has two templates with different keys. Both accept it, so
/// only the recorded key tells them apart.
class _ShrinkFakeTemplate {
    action: _ShrinkFakeAction,
    twin: bool,

    function recorded_for(action: _ShrinkFakeAction) -> _ShrinkFakeTemplate {
        _ShrinkFakeTemplate {
            action: action,
            twin: action.code >= _ALPHABET_SIZE / 2,
        }
    }

    implements root.render.Format {
        function format(self) -> string {
            `template of action ${self.action.code}`
        }
    }

    implements root.driver.ActionTemplate<_ShrinkFakeAction> {
        function generate(self, rng: baml.random.Rng) -> _ShrinkFakeAction {
            self.action
        }

        function accepts(self, original: _ShrinkFakeAction) -> bool {
            self.action.code == original.code
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            hasher.write_u8(self.action.code);
            hasher.write_u8(if (self.twin) { 1 } else { 0 });
        }

        function contains(self, other: Self) -> bool {
            self.action.code == other.action.code && self.twin == other.twin
        }
    }
}

class _ShrinkFakeState {
    applied: map<int, bool>,
    step: int,

    function empty() -> _ShrinkFakeState {
        _ShrinkFakeState {
            applied: {},
            step: 0,
        }
    }

    function clone_state(self) -> _ShrinkFakeState {
        _ShrinkFakeState {
            applied: { ...self.applied },
            step: self.step,
        }
    }

    function timestamp_system(self) -> baml.time.Instant {
        baml.time.Instant.epoch() + baml.time.Duration.from_milliseconds(self.step + 0n)
    }

    function available(self, action: int) -> bool {
        if (action % 2 == 0) {
            return true;
        }
        for (let k in self.applied.keys()) {
            if (k % 2 == 0) {
                return true;
            }
        }
        false
    }

    function bug(self, triggers: int[]) -> bool {
        triggers.every((t) -> { self.applied.has(t) })
    }

    implements root.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.from_system_time(self.timestamp_system())
        }
    }
}

function _replay_fake(sequence: int[], triggers: int[]) -> int[]? {
    let state = _ShrinkFakeState.empty();
    let executed: int[] = [];
    for (let action in sequence) {
        if (state.bug(triggers)) {
            break;
        }
        if (state.available(action)) {
            state.applied.set(action, true);
            executed.push(action);
        }
    }
    if (state.bug(triggers)) {
        executed
    } else {
        null
    }
}

function _seed_rng(seed: int, run_id: int) -> baml.random.Xoshiro256PlusPlus {
    let hasher = stdx.hash.StableHasher.default();
    hasher.write_u64(seed);
    hasher.write_u64(run_id);
    let h = hasher.finish();
    let bytes = uint8array.zeroes(32) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let state = h;
    let w = 0;
    while (w < 4) {
        state = state + -7046029254386353131;
        let z1 = (state ^ ((state >> 30) & ((1 << 34) - 1))) * -4658895280553007687;
        let z2 = (z1 ^ ((z1 >> 27) & ((1 << 37) - 1))) * -7723592293110705685;
        let mixed = z2 ^ ((z2 >> 31) & ((1 << 33) - 1));
        let b = 0;
        while (b < 8) {
            bytes[w * 8 + b] = (mixed >> (b * 8)) & 0xff;
            b += 1;
        }
        w += 1;
    }
    baml.random.Xoshiro256PlusPlus.new(seed = bytes) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

/// Pure-BAML verifier mirroring `always(() => !bug.current)` and all 16 twin templates.
class _ShrinkFakeVerifier {
    function _all_templates() -> root.tree.Tree<_ShrinkFakeTemplate> {
        let branches: (root.tree.Weight, root.tree.Tree<_ShrinkFakeTemplate>)[] = [];
        let code = 0;
        while (code < _ALPHABET_SIZE) {
            branches.push(
                (
                    1,
                    root.tree.Tree.leaf(_ShrinkFakeTemplate {
                        action: _ShrinkFakeAction { code: code },
                        twin: false,
                    }),
                ),
            );
            branches.push(
                (
                    1,
                    root.tree.Tree.leaf(_ShrinkFakeTemplate {
                        action: _ShrinkFakeAction { code: code },
                        twin: true,
                    }),
                ),
            );
            code += 1;
        }
        root.tree.Tree.branch(branches)
    }

    implements root.driver.StepVerifier<_ShrinkFakeTemplate> {
        function step(
            self,
            snapshots: bombadil_schema.Snapshot[],
            time: bombadil_schema.Time,
        ) -> root.driver.StepResult<_ShrinkFakeTemplate> {
            let is_bug = match (snapshots.at(0)?.value) {
                let b: bool => b,
                _ => false,
            };
            let viol: bombadil_schema.Violation? = if (is_bug) {
                bombadil_schema.ViolationFalse {
                    time: time,
                    condition: "!bug.current",
                    snapshots: snapshots,
                }
            } else {
                null
            };
            root.driver.StepResult {
                properties: [
                    root.driver.PropertyEval {
                        name: _PROPERTY_NAME,
                        violation: viol,
                    },
                ],
                actions: _ShrinkFakeVerifier._all_templates(),
                all_definite: false,
            }
        }
    }
}

class _ShrinkFakeSession {
    triggers: int[],
    drop_probability: float,
    rng: baml.random.Xoshiro256PlusPlus,
    state: _ShrinkFakeState,
    pending: _ShrinkFakeState?,

    implements root.driver.InterfaceSession {
        type Action = _ShrinkFakeAction;
        type ActionTemplate = _ShrinkFakeTemplate;
        type State = _ShrinkFakeState;

        function stall_timeout(self) -> baml.time.Duration {
            baml.time.Duration.from_seconds(1n)
        }

        function terminate(self) -> void {
            return;
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> root.driver.DriverEvent<_ShrinkFakeState>? {
            if let s: _ShrinkFakeState = self.pending {
                self.pending = null;
                return root.driver.DriverEventStateChanged { state: s };
            }
            baml.sys.sleep(timeout);
            root.driver.DriverEventTimeout {}
        }

        function apply(self, action: _ShrinkFakeAction, state: _ShrinkFakeState) -> void {
            if (float.random(rng = self.rng) >= self.drop_probability) {
                self.state.applied.set(action.code, true);
            }
            self.state.step += 1;
            self.pending = self.state.clone_state();
        }

        function extract_snapshots(
            self,
            state: _ShrinkFakeState,
            last_action: _ShrinkFakeAction?,
        ) -> bombadil_schema.Snapshot[] {
            [
                bombadil_schema.Snapshot {
                    index: 0,
                    name: null,
                    value: state.bug(self.triggers),
                    time: state.timestamp(),
                    excluded: false,
                },
            ]
        }

        function state_timestamp(self, state: _ShrinkFakeState) -> baml.time.Instant {
            state.timestamp_system()
        }
    }
}

class _ShrinkFakeDriver {
    triggers: int[],
    flakiness: _Flakiness,
    seed: int,

    implements root.driver.InterfaceDriver {
        type Session = _ShrinkFakeSession;
        type ActionTemplate = _ShrinkFakeTemplate;

        function new_session(
            self,
            run_id: root.driver.RunId,
        ) -> (
            _ShrinkFakeSession,
            root.driver.StepVerifier<_ShrinkFakeTemplate>,
        ) {
            let state = _ShrinkFakeState.empty();
            (
                _ShrinkFakeSession {
                    triggers: self.triggers,
                    drop_probability: _drop_probability(self.flakiness),
                    rng: _seed_rng(self.seed, run_id.value),
                    state: state,
                    pending: state.clone_state(),
                },
                _ShrinkFakeVerifier {},
            )
        }
    }
}

class _ShrinkUnit {}

class _ShrinkFakeStrategy {
    steps_max: int,

    implements root.runner.RunStrategy<_ShrinkFakeAction, _ShrinkFakeTemplate, _ShrinkFakeState> {
        type StopValue = _ShrinkUnit;

        function on_new_state(
            self,
            state: _ShrinkFakeState,
            leaves: root.tree.Leaves<_ShrinkFakeTemplate>,
            last_action: _ShrinkFakeAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: root.runner.PropertiesState,
        ) -> root.runner.ControlFlow<_ShrinkUnit, root.model.Picked<_ShrinkFakeAction>> {
            if (state.step >= self.steps_max) {
                return root.runner.ControlFlowStop {
                    value: _ShrinkUnit {},
                };
            }
            if let first: (_ShrinkFakeTemplate, float) = leaves.as_slice().at(0) {
                root.runner.ControlFlowContinue {
                    value: root.model.Picked.generate<_ShrinkFakeAction, _ShrinkFakeTemplate>(
                        first.0,
                        baml.random.SystemRandom.get(),
                    ),
                }
            } else {
                root.runner.ControlFlowStop {
                    value: _ShrinkUnit {},
                }
            }
        }

        function deadline(self) -> bombadil_schema.Time? {
            null
        }

        function on_time_limit(self) -> _ShrinkUnit {
            _ShrinkUnit {}
        }

        function on_stalled(self) -> _ShrinkUnit {
            _ShrinkUnit {}
        }

        function on_interrupted(self) -> _ShrinkUnit {
            _ShrinkUnit {}
        }

        function constrain(
            self,
            state: _ShrinkFakeState,
            tree: root.tree.Tree<_ShrinkFakeTemplate>,
        ) -> root.tree.Tree<_ShrinkFakeTemplate> {
            tree.filter((tmpl) -> { state.available(tmpl.action.code) })
        }
    }
}

class _ShrinkFakeTraceWriter {
    inner: bombadil_trace.TraceFileWriter<baml.json.json>,

    function file(path: string) -> _ShrinkFakeTraceWriter throws root.driver.DriverError {
        let w = bombadil_trace.TraceFileWriter.create<baml.json.json>(
            path,
            bombadil_trace.TraceDriverTerminal {},
            false,
        ) catch (e) {
            let err: bombadil_trace.TraceError =>
                throw root.driver.DriverError.new(err.to_string()),
        };
        _ShrinkFakeTraceWriter { inner: w }
    }

    implements root.driver.TraceWriter<_ShrinkFakeAction, _ShrinkFakeTemplate, _ShrinkFakeState> {
        function write(
            self,
            state: _ShrinkFakeState,
            snapshots: bombadil_schema.Snapshot[],
            violations: root.runner.PropertyViolation[],
            actions_available: root.tree.Leaves<_ShrinkFakeTemplate>,
            action_previous: root.model.Picked<_ShrinkFakeAction>?,
        ) -> void throws root.driver.DriverError {
            let last_action: baml.json.json = if let p: root.model.Picked<
                _ShrinkFakeAction,
            > = action_previous {
                p.action.code
            } else {
                null
            };
            let action_taken: baml.json.json = if let p: root.model.Picked<
                _ShrinkFakeAction,
            > = action_previous {
                p.template.to_string()
            } else {
                null
            };
            let names: baml.json.json[] = violations.map((v) -> {
                let obj: baml.json.json = { "name": v.name };
                obj
            });
            let metadata: baml.json.json = {
                "action": last_action,
                "state": { "action_taken": action_taken },
                "violations": names,
            };
            self.inner.write_state(metadata, null) catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw root.driver.DriverError.new(err.to_string()),
            };
        }

        function write_error(
            self,
            error: root.model.StepError,
            action: root.model.Picked<_ShrinkFakeAction>?,
        ) -> void {
            return;
        }

        function finish(self) -> void throws root.driver.DriverError {
            self.inner.finish() catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw root.driver.DriverError.new(err.to_string()),
            };
        }
    }
}

function _recorded_fake(action: _ShrinkFakeAction) -> root.model.Recorded<_ShrinkFakeAction> {
    root.model.Recorded {
        action: action,
        template: root.model.action_key<_ShrinkFakeAction, _ShrinkFakeTemplate>(
            _ShrinkFakeTemplate.recorded_for(action),
        ),
    }
}

function _shrink_with_writer(
    output: string,
    overwrite: bool,
    trace_writer: (string) -> _ShrinkFakeTraceWriter throws root.driver.DriverError,
) -> ShrinkResult throws ShrinkError {
    let triggers = [1];
    let executed = _replay_fake([0, 2, 1], triggers) ?? baml.sys.panic("bug is triggered");
    let viols: map<string, int> = {};
    viols.set(_PROPERTY_NAME, executed.length());
    let trace = TraceActions {
        actions: executed.map((code) -> {
            _recorded_fake(_ShrinkFakeAction { code: code })
        }),
        violations_earliest: viols,
    };
    let steps_max = executed.length() + 1;
    let defaults = ShrinkSettings.default();
    shrink<
        _ShrinkFakeAction,
        _ShrinkFakeTemplate,
        _ShrinkFakeState,
        _ShrinkFakeSession,
        _ShrinkFakeDriver,
        _ShrinkFakeStrategy,
        _ShrinkFakeTraceWriter,
    >(ShrinkOptions {
        driver: _ShrinkFakeDriver {
            triggers: triggers,
            flakiness: _FlakyDeterministic {},
            seed: 0,
        },
        strategy: () -> _ShrinkFakeStrategy {
            _ShrinkFakeStrategy {
                steps_max: steps_max,
            }
        },
        trace_writer: trace_writer,
        trace: trace,
        property_name: null,
        output_path: output,
        output_path_overwrite: overwrite,
        parallelism: 1,
        interrupted: root.driver.AtomicBool.new(false),
        time_limit: baml.time.Duration.from_seconds(60n),
        settings: ShrinkSettings {
            ...defaults,
            calibration_runs: 2,
        },
    })
}

class _CapturedBytes {
    bytes: uint8array?,
}

class _AttemptDirs {
    dirs: string[],
}

testset "shrink_fake_tests" {
    test "shrinks_to_failing_sequence" {
        hegel_test.hegel(
            (tc) -> {
                let raw_triggers = tc.draw(
                    hegel_test.lists(hegel_test.integers(0, _ALPHABET_SIZE - 1), 1, 3),
                );
                let triggers: int[] = [];
                for (let t in raw_triggers) {
                    if (!triggers.includes(t)) {
                        triggers.push(t);
                    }
                }
                triggers.sort_by((a, b) -> { a.cmp(b) });
                let noise = tc.draw(
                    hegel_test.lists(hegel_test.integers(0, _ALPHABET_SIZE - 1), 0, 20),
                );
                let tail = tc.draw(
                    hegel_test.lists(hegel_test.integers(0, _ALPHABET_SIZE - 1), 0, 4),
                );
                let flaky_kind = tc.draw(hegel_test.integers(0, 2));
                let flakiness: _Flakiness = match (flaky_kind) {
                    0 => _FlakyDeterministic {},
                    1 => _FlakyProb {
                        probability: tc.draw(hegel_test.floats(0.05, 0.5)),
                    },
                    _ => _FlakyBroken {},
                };
                let parallelism = tc.draw(hegel_test.integers(1, 3));
                let seed = tc.draw(hegel_test.integers(0, 100000));

                let original = [...noise, 0, ...triggers];
                let executed =
                    _replay_fake(original, triggers) ?? baml.sys.panic("bug is triggered");
                let viols: map<string, int> = {};
                viols.set(_PROPERTY_NAME, executed.length());
                let trace = TraceActions {
                    actions: [...executed, ...tail].map((code) -> {
                        _recorded_fake(_ShrinkFakeAction { code: code })
                    }),
                    violations_earliest: viols,
                };
                let steps_max = executed.length() + 1;
                let out_dir = baml.fs.make_temp_dir("bombadil-shrink-prop-") catch (e) {
                    baml.errors.Io => baml.sys.panic(e.message),
                };
                defer {
                    baml.fs.remove_dir_all(out_dir) catch (e) {
                        baml.errors.Io => null,
                    };
                }
                let out_file = baml.path.join([out_dir, "result.custom"]);
                let defaults = ShrinkSettings.default();
                let outcome: ShrinkResult | ShrinkError = shrink<
                    _ShrinkFakeAction,
                    _ShrinkFakeTemplate,
                    _ShrinkFakeState,
                    _ShrinkFakeSession,
                    _ShrinkFakeDriver,
                    _ShrinkFakeStrategy,
                    _ShrinkFakeTraceWriter,
                >(ShrinkOptions {
                    driver: _ShrinkFakeDriver {
                        triggers: triggers,
                        flakiness: flakiness,
                        seed: seed,
                    },
                    strategy: () -> _ShrinkFakeStrategy {
                        _ShrinkFakeStrategy {
                            steps_max: steps_max,
                        }
                    },
                    trace_writer: (p: string) -> _ShrinkFakeTraceWriter {
                        _ShrinkFakeTraceWriter.file(p)
                    },
                    trace: trace,
                    property_name: null,
                    output_path: out_file,
                    output_path_overwrite: false,
                    parallelism: parallelism,
                    interrupted: root.driver.AtomicBool.new(false),
                    time_limit: baml.time.Duration.from_seconds(60n),
                    settings: ShrinkSettings {
                        ...defaults,
                        calibration_runs: 10,
                    },
                }) catch (e) {
                    let err: ShrinkError => err,
                };

                let result: ShrinkResult = match (outcome) {
                    let err: ShrinkError => {
                        assert.is_true(!(flakiness is _FlakyDeterministic));
                        assert.contains(err.to_string(), "did not reproduce");
                        let exists = baml.fs.exists(out_file) catch (e) {
                            baml.errors.Io => false,
                        };
                        assert.is_true(!exists);
                        return;
                    },
                    let ok: ShrinkResult => {
                        assert.is_true(!(flakiness is _FlakyBroken));
                        ok
                    },
                };

                assert.equal(result.exit_reason, ShrinkExitReason.Minimal);
                assert.equal(result.property_name, _PROPERTY_NAME);
                assert.equal(result.trace_length_truncated, executed.length());
                assert.is_true(result.trace_length_shrunk <= result.trace_length_truncated);
                assert.is_true(result.confirmation.hit_count >= 1);

                let shrunk = load_trace_actions<_ShrinkFakeAction>(out_file) catch (e) {
                    ShrinkError => baml.sys.panic(e.message),
                };
                let shrunk_codes = shrunk.actions.map((rec) -> { rec.action.code });
                assert.equal(shrunk_codes.length(), result.trace_length_shrunk);
                for (let replayed in shrunk.actions) {
                    assert.equal(replayed, _recorded_fake(replayed.action));
                }
                assert.equal(
                    shrunk.violations_earliest.get(_PROPERTY_NAME),
                    shrunk_codes.length(),
                );
                assert.not_null(_replay_fake(shrunk_codes, triggers));

                if (flakiness is _FlakyDeterministic) {
                    assert.equal(_replay_fake(shrunk_codes, triggers), shrunk_codes);
                    let idx = 0;
                    while (idx < shrunk_codes.length()) {
                        let smaller = [
                            ...shrunk_codes.slice(0, idx),
                            ...shrunk_codes.slice(idx + 1, shrunk_codes.length()),
                        ];
                        assert.equal(_replay_fake(smaller, triggers), null);
                        idx += 1;
                    }
                }
            },
            cases = 20,
        );
        assert.is_true(true)
    }

    test "shrinks_to_arbitrary_files_without_touching_siblings" {
        let dir = baml.fs.make_temp_dir("bombadil-shrink-arb-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, "arbitrary.custom"]);
        let sibling = baml.path.join([dir, "trace.jsonl"]);
        baml.fs.write_bytes(sibling, b"kept");

        for (let overwrite in [false, true]) {
            _shrink_with_writer(path, overwrite, (p) -> { _ShrinkFakeTraceWriter.file(p) });
            let reader = bombadil_trace.open_trace<baml.json.json>(path);
            let states = reader.collect_states();
            assert.is_true(states.length() > 0);
            assert.is_true(reader.finished());
            reader.close();
            assert.equal(_read_all_bytes(sibling), b"kept");
        }
        let before = _read_all_bytes(path);
        let refused = {
            _shrink_with_writer(path, false, (p) -> { _ShrinkFakeTraceWriter.file(p) });
            false
        } catch (e) {
            ShrinkError => true,
        };
        assert.is_true(refused);
        assert.equal(_read_all_bytes(path), before);
        assert.equal(baml.fs.read_dir(dir).length(), 2);

        let missing = baml.path.join([dir, "missing"]);
        let missing_failed = {
            _shrink_with_writer(baml.path.join([missing, "run"]), false, (p) -> {
                _ShrinkFakeTraceWriter.file(p)
            });
            false
        } catch (e) {
            ShrinkError => true,
        };
        assert.is_true(missing_failed);
        assert.is_true(!baml.fs.exists(missing))
    }

    test "file_publication_does_not_clobber_a_concurrent_creator" {
        let dir = baml.fs.make_temp_dir("bombadil-shrink-race-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, "race.custom"]);
        let err = {
            _shrink_with_writer(path, false, (attempt) -> {
                baml.fs.write_bytes(path, b"concurrent creator") catch (e) {
                    let io: baml.errors.Io => throw root.driver.DriverError.new(io.message),
                };
                _ShrinkFakeTraceWriter.file(attempt)
            });
            ShrinkError.new("expected failure")
        } catch (e) {
            let err: ShrinkError => err,
        };
        assert.equal(err.io_kind, "already_exists");
        assert.equal(_read_all_bytes(path), b"concurrent creator");
        assert.equal(baml.fs.read_dir(dir).length(), 1)
    }

    test "attempts_are_independent_and_cleaned_after_success_and_failure" {
        for (let fail in [false, true]) {
            let dir = baml.fs.make_temp_dir("bombadil-shrink-clean-");
            defer {
                baml.fs.remove_dir_all(dir) catch (e) {
                    baml.errors.Io => null,
                };
            }
            let path = baml.path.join([dir, "result"]);
            let attempts = _AttemptDirs { dirs: [] };
            let failed = {
                _shrink_with_writer(path, false, (attempt) -> {
                    if let parent: string = baml.path.parent(attempt) {
                        baml.sync.atomic(attempts, () -> void {
                            if (!attempts.dirs.includes(parent)) {
                                attempts.dirs.push(parent);
                            }
                        });
                    }
                    if (fail) {
                        throw root.driver.DriverError.new("injected attempt failure");
                    }
                    _ShrinkFakeTraceWriter.file(attempt)
                });
                false
            } catch (e) {
                ShrinkError => true,
            };
            assert.equal(failed, fail);
            assert.is_true(attempts.dirs.length() > 0);
            for (let attempt_dir in attempts.dirs) {
                assert.is_true(!attempt_dir.starts_with(dir));
                assert.is_true(!baml.fs.exists(attempt_dir));
            }
        }
        assert.is_true(true)
    }

    test "refuses_directory_outputs_without_touching_contents" {
        let dir = baml.fs.make_temp_dir("bombadil-shrink-dir-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let sibling = baml.path.join([dir, "unrelated"]);
        baml.fs.write_bytes(sibling, b"kept");
        for (let overwrite in [false, true]) {
            let err_msg = {
                _shrink_with_writer(dir, overwrite, (p) -> { _ShrinkFakeTraceWriter.file(p) });
                ""
            } catch (e) {
                let err: ShrinkError => err.to_string(),
            };
            assert.contains(err_msg, "not a directory");
            assert.equal(_read_all_bytes(sibling), b"kept");
            assert.equal(baml.fs.read_dir(dir).length(), 1);
        }
        assert.is_true(true)
    }

    test "failed_replacement_preserves_the_published_trace" {
        let dir = baml.fs.make_temp_dir("bombadil-shrink-preserve-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, "result.custom"]);
        let captured = _CapturedBytes { bytes: null };
        let err = {
            _shrink_with_writer(path, false, (attempt) -> {
                let writer = _ShrinkFakeTraceWriter.file(attempt);
                let exists = baml.fs.exists(path) catch (e) {
                    baml.errors.Io => false,
                };
                if (exists) {
                    let prev = _read_all_bytes(path) catch (e) {
                        ShrinkError => throw root.driver.DriverError.new(e.message),
                    };
                    baml.sync.atomic(captured, () -> void {
                        captured.bytes = prev;
                    });
                    baml.fs.remove(attempt) catch (e) {
                        let io: baml.errors.Io => throw root.driver.DriverError.new(io.message),
                    };
                }
                writer
            });
            ShrinkError.new("expected failure")
        } catch (e) {
            let err: ShrinkError => err,
        };
        assert.equal(err.io_kind, "not_found");
        assert.equal(_read_all_bytes(path), captured.bytes);
        assert.equal(baml.fs.read_dir(dir).length(), 1);
        let reader = bombadil_trace.open_trace<baml.json.json>(path);
        assert.is_true(reader.collect_states().length() > 0);
        assert.is_true(reader.finished());
        reader.close()
    }
}
