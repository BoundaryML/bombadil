// Online LTL property verifier and JS action generator driver.
// Port of `lib/bombadil/src/specification/verifier.rs`.

type BombadilFormula = bombadil_ltl.formula.Formula<
    root.specification.js.RuntimeFunction,
    baml.time.Duration,
>;

type BombadilEvalValue = bombadil_ltl.eval.Value<
    root.specification.js.RuntimeFunction,
    bombadil_schema.Time,
    baml.time.Duration,
    root.specification.domain.UniqueSnapshots,
>;

type BombadilResidual = bombadil_ltl.eval.Residual<
    root.specification.js.RuntimeFunction,
    bombadil_schema.Time,
    baml.time.Duration,
    root.specification.domain.UniqueSnapshots,
>;

type BombadilStopDefault = bombadil_ltl.stop.StopDefault<
    root.specification.js.RuntimeFunction,
    bombadil_schema.Time,
    baml.time.Duration,
    root.specification.domain.UniqueSnapshots,
>;

type ActionConverter<A> = (baml.json.json) -> A throws root.driver.DriverError;

/// Specification entry module reference (e.g. a `.ts` / `.js` file path or package specifier).
class Specification {
    module_specifier: string,

    function new(module_specifier: string) -> Specification throws never {
        Specification {
            module_specifier: module_specifier,
        }
    }

    function bundle(self, base_dir: string = ".") -> string
        throws root.specification.result.SpecificationError
    {
        root.specification.bundler.bundle(base_dir, self.module_specifier)
    }

    function load_verifier<T>(
        self,
        convert: ActionConverter<T>,
        base_dir: string = ".",
    ) -> Verifier<T> throws root.specification.result.SpecificationError {
        let code = self.bundle(base_dir = base_dir);
        Verifier.new<T>(code, convert)
    }
}

class PropertyInitial {
    formula: BombadilFormula,
}

class PropertyEvaluated {
    value: BombadilEvalValue,
}

class PropertySettled {}

type PropertyState = PropertyInitial | PropertyEvaluated | PropertySettled;

/// Named LTL property tracked across trace steps.
class Property {
    name: string,
    state: PropertyState,
}

/// Registered JS action generator exported by a specification.
class ActionGenerator {
    name: string,
    id: int,

    function generate<A>(
        self,
        runtime: boa_js.JsRuntime,
        convert: ActionConverter<A>,
    ) -> root.tree.Tree<A> throws root.specification.result.SpecificationError {
        let actions_json = runtime.generate_actions(self.id) catch (e) {
            let je: boa_js.JsError =>
                throw root.specification.result.SpecificationError.from_js_error(je),
        };
        let value_tree = root.tree.from_json<baml.json.json>(actions_json) catch (e) {
            let de: baml.json.DecodeError => throw root.specification.result.SpecificationError.other(
                `action generator \`${self.name}\` returned an invalid action tree: ${de.message}`,
            ),
        };
        value_tree.try_map((action_value) -> {
            convert(action_value) catch (e) {
                let de: root.driver.DriverError => throw root.specification.result.SpecificationError.other(
                    `failed to convert generated action from \`${self.name}\`: ${de.to_string()}`,
                ),
            }
        })
    }
}

/// Full LTL evaluation result for a single `Verifier` step, preserving raw LTL `eval.Value`s.
class VerifierStepResult<A> {
    _evaluated: (string, BombadilEvalValue)[],
    actions: root.tree.Tree<A>,
    all_definite: bool,

    /// Returns `(name, value)` for every property evaluated on this step (excluding settled ones).
    function properties(self) -> (string, BombadilEvalValue)[] throws never {
        [...self._evaluated]
    }

    /// Converts this step result into the driver-level `root.driver.StepResult<A>`.
    function to_driver_step_result(self) -> root.driver.StepResult<A> throws never {
        let evals = self._evaluated.map((pair) -> {
            let violation: bombadil_schema.Violation? = match (pair.1) {
                let fl: bombadil_ltl.eval.ValueFalse<
                    root.specification.js.RuntimeFunction,
                    bombadil_schema.Time,
                    baml.time.Duration,
                    root.specification.domain.UniqueSnapshots,
                > => root.specification.convert.runtime_violation_to_schema(fl.violation),
                _ => null,
            };
            root.driver.PropertyEval {
                name: pair.0,
                violation: violation,
            }
        });
        root.driver.StepResult {
            properties: evals,
            actions: self.actions,
            all_definite: self.all_definite,
        }
    }
}

/// Evaluates specification LTL properties and action generators on each observed state step.
/// Implements `root.driver.StepVerifier<T>`.
class Verifier<T> {
    _runtime: boa_js.JsRuntime,
    _properties: Property[],
    _action_generators: ActionGenerator[],
    _extractors: root.specification.snapshots.Extractors,
    _convert: ActionConverter<T>,

    /// Loads a bundled specification script into a fresh Boa JS runtime.
    function new(bundle_code: string, convert: ActionConverter<T>) -> Verifier<T>
        throws root.specification.result.SpecificationError
    {
        let runtime = boa_js.JsRuntime.new() catch (e) {
            let je: boa_js.JsError =>
                throw root.specification.result.SpecificationError.from_js_error(je),
        };
        let loaded = runtime.load_bombadil_spec(bundle_code) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(runtime);
                throw root.specification.result.SpecificationError.from_js_error(je);
            },
        };
        _flush_console_logs(runtime);

        if (!loaded.action_generators) {
            throw root.specification.result.SpecificationError.other(
                "specification exports no action generators",
            );
        }

        let props: Property[] = [];
        for (let named in loaded.properties) {
            let syntax =
                root.specification.js.syntax_from_js_formula(named.formula, runtime = runtime);
            let formula = bombadil_ltl.syntax
                .nnf<root.specification.js.RuntimeFunction, baml.time.Duration>(syntax);
            props.push(Property {
                name: named.name,
                state: PropertyInitial { formula: formula },
            });
        }

        let gens = loaded.action_generators.map((g) -> {
            ActionGenerator {
                name: g.name,
                id: g.id,
            }
        });

        Verifier {
            _runtime: runtime,
            _properties: props,
            _action_generators: gens,
            _extractors: root.specification.snapshots.Extractors.new(loaded.extractor_count),
            _convert: convert,
        }
    }

    /// Creates a `Verifier<T>` from an `oxc_bundler.BundledSpecification`.
    function from_bundle(
        bundle: oxc_bundler.BundledSpecification,
        convert: ActionConverter<T>,
    ) -> Verifier<T> throws root.specification.result.SpecificationError {
        Verifier.new<T>(bundle.code, convert)
    }

    /// Bundles a specification entry file on disk and creates a `Verifier<T>`.
    function from_file(path: string, convert: ActionConverter<T>) -> Verifier<T>
        throws root.specification.result.SpecificationError
    {
        let bundled = root.specification.bundler.bundle_entry_file(path);
        Verifier.from_bundle<T>(bundled, convert)
    }

    /// Bundles inline TypeScript/JavaScript specification source and creates a `Verifier<T>`.
    function from_code(ts_code: string, convert: ActionConverter<T>) -> Verifier<T>
        throws root.specification.result.SpecificationError
    {
        let code = root.specification.bundler.bundle_source(ts_code);
        Verifier.new<T>(code, convert)
    }

    /// Returns the names of all exported properties.
    function properties(self) -> string[] throws never {
        self._properties.map((p) -> { p.name })
    }

    /// Returns the number of registered extractors in the loaded specification.
    function extractor_count(self) -> int throws never {
        self._extractors.count
    }

    /// Advances all properties and generates the action tree using `self._convert`.
    function step_eval(
        self,
        snapshots: root.specification.domain.Snapshot[],
        time: bombadil_schema.Time,
    ) -> VerifierStepResult<T> throws root.specification.result.SpecificationError {
        self.step_with<T>(snapshots, time, self._convert)
    }

    /// Advances all properties and generates the action tree using an explicit action `convert` callback.
    function step_with<A>(
        self,
        snapshots: root.specification.domain.Snapshot[],
        time: bombadil_schema.Time,
        convert: ActionConverter<A>,
    ) -> VerifierStepResult<A> throws root.specification.result.SpecificationError {
        self._extractors.update_from_snapshots(self._runtime, snapshots);

        let rt = self._runtime;
        let evaluator = bombadil_ltl.eval.Evaluator.new<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
            root.specification.result.SpecificationError,
        >((func, negated) -> {
            _evaluate_js_thunk(rt, func, negated, snapshots)
        });

        let evaluated_pairs: (string, BombadilEvalValue)[] = [];
        for (let prop in self._properties) {
            let next_val = _step_property(prop, evaluator, time);
            if let val: BombadilEvalValue = next_val {
                evaluated_pairs.push((prop.name, val));
            }
        }

        let branches: (root.tree.Weight, root.tree.Tree<A>)[] = [];
        for (let gen in self._action_generators) {
            // All exported generators are weighted equally.
            branches.push((1, gen.generate<A>(self._runtime, convert)));
        }
        _flush_console_logs(self._runtime);

        let action_tree = root.tree.Tree.branch<A>(branches);
        let all_definite = self._properties.every((p) -> { _is_property_definite(p) });

        VerifierStepResult {
            _evaluated: evaluated_pairs,
            actions: action_tree,
            all_definite: all_definite,
        }
    }

    /// Resolves any unsettled property residuals at end-of-trace `time` via `bombadil_ltl.stop.stop_default`.
    function stop(self, time: bombadil_schema.Time) -> (string, BombadilStopDefault)[]
        throws never
    {
        let settled: (string, BombadilStopDefault)[] = [];
        for (let prop in self._properties) {
            let residual = _property_residual(prop);
            if let res: BombadilResidual = residual {
                if let def: BombadilStopDefault = bombadil_ltl.stop
                    .stop_default<
                        root.specification.js.RuntimeFunction,
                        bombadil_schema.Time,
                        baml.time.Duration,
                        root.specification.domain.UniqueSnapshots,
                    >(res, time)
                {
                    settled.push((prop.name, def));
                }
            }
        }
        settled
    }

    /// Resolves unsettled property residuals at end-of-trace `time` into `root.driver.PropertyEval[]`.
    function stop_eval(self, time: bombadil_schema.Time) -> root.driver.PropertyEval[]
        throws never
    {
        self.stop(time).map((pair) -> {
            let violation: bombadil_schema.Violation? = match (pair.1) {
                let sf: bombadil_ltl.stop.StopFalse<
                    root.specification.js.RuntimeFunction,
                    bombadil_schema.Time,
                    baml.time.Duration,
                    root.specification.domain.UniqueSnapshots,
                > => root.specification.convert.runtime_violation_to_schema(sf.violation),
                bombadil_ltl.stop.StopTrue<root.specification.domain.UniqueSnapshots> => null,
            };
            root.driver.PropertyEval {
                name: pair.0,
                violation: violation,
            }
        })
    }

    implements root.driver.StepVerifier<T> {
        function step(
            self,
            snapshots: bombadil_schema.Snapshot[],
            time: bombadil_schema.Time,
        ) -> root.driver.StepResult<T> throws root.driver.DriverError {
            let result = self.step_eval(snapshots, time) catch (e) {
                let se: root.specification.result.SpecificationError => throw se.to_driver_error(),
            };
            result.to_driver_step_result()
        }
    }
}

/// Convenience constructor for a `Verifier<T>` where `T` implements `root.driver.FromGeneratedAction`.
function new_verifier<T extends root.driver.FromGeneratedAction>(bundle_code: string) -> Verifier<T>
    throws root.specification.result.SpecificationError
{
    Verifier.new<T>(bundle_code, (val) -> { T.from_generated(val) })
}

/// Convenience constructor loading a `Verifier<T>` from a `BundledSpecification`.
function verifier_from_bundle<T extends root.driver.FromGeneratedAction>(
    bundle: oxc_bundler.BundledSpecification,
) -> Verifier<T> throws root.specification.result.SpecificationError {
    Verifier.from_bundle<T>(bundle, (val) -> { T.from_generated(val) })
}

/// Convenience constructor bundling and loading a `Verifier<T>` from a file path.
function verifier_from_file<T extends root.driver.FromGeneratedAction>(path: string) -> Verifier<T>
    throws root.specification.result.SpecificationError
{
    Verifier.from_file<T>(path, (val) -> { T.from_generated(val) })
}

/// Convenience constructor bundling and loading a `Verifier<T>` from inline TypeScript source.
function verifier_from_code<T extends root.driver.FromGeneratedAction>(
    ts_code: string,
) -> Verifier<T> throws root.specification.result.SpecificationError {
    Verifier.from_code<T>(ts_code, (val) -> { T.from_generated(val) })
}

/// Convenience constructor for a raw JSON-action `Verifier<baml.json.json>`.
function new_json_verifier(bundle_code: string) -> Verifier<baml.json.json>
    throws root.specification.result.SpecificationError
{
    Verifier.new<baml.json.json>(bundle_code, root.driver.identity_generated_action)
}

/// Convenience constructor bundling inline TypeScript source into a `Verifier<baml.json.json>`.
function json_verifier_from_code(ts_code: string) -> Verifier<baml.json.json>
    throws root.specification.result.SpecificationError
{
    Verifier.from_code<baml.json.json>(ts_code, root.driver.identity_generated_action)
}

// --- Internal helpers ---

function _flush_console_logs(runtime: boa_js.JsRuntime) -> void throws never {
    for (let entry in runtime.drain_console_logs()) {
        match (entry.level) {
            boa_js.ConsoleLevel.Log => log.info(entry.message),
            boa_js.ConsoleLevel.Warn => log.warn(entry.message),
            boa_js.ConsoleLevel.Error => log.error(entry.message),
        }
    }
}

function _evaluate_js_thunk(
    runtime: boa_js.JsRuntime,
    func: root.specification.js.RuntimeFunction,
    negated: bool,
    snapshots: root.specification.domain.Snapshot[],
) -> (BombadilFormula, root.specification.domain.UniqueSnapshots)
    throws root.specification.result.SpecificationError
{
    let tracked = runtime.eval_thunk_tracked(func.func_id) catch (e) {
        let je: boa_js.JsError =>
            throw root.specification.result.SpecificationError.from_js_error(je),
    };
    let accessed = root.specification.snapshots
        .collect_accessed_snapshots(tracked.accessed_indices, snapshots);
    let raw_syntax =
        root.specification.js.syntax_from_js_formula(tracked.formula, runtime = runtime);
    let final_syntax: bombadil_ltl.syntax.Syntax<
        root.specification.js.RuntimeFunction,
        baml.time.Duration,
    > = if (negated) {
        bombadil_ltl.syntax.Not<root.specification.js.RuntimeFunction, baml.time.Duration> {
            subformula: raw_syntax,
        }
    } else {
        raw_syntax
    };
    (
        bombadil_ltl.syntax
            .nnf<root.specification.js.RuntimeFunction, baml.time.Duration>(final_syntax),
        accessed,
    )
}

function _step_property(
    prop: Property,
    evaluator: bombadil_ltl.eval.Evaluator<
        root.specification.js.RuntimeFunction,
        bombadil_schema.Time,
        baml.time.Duration,
        root.specification.domain.UniqueSnapshots,
        root.specification.result.SpecificationError,
    >,
    time: bombadil_schema.Time,
) -> BombadilEvalValue? throws root.specification.result.SpecificationError {
    let raw_value: BombadilEvalValue = match (prop.state) {
        let init: PropertyInitial => evaluator.evaluate(init.formula, time),
        let ev: PropertyEvaluated => match (ev.value) {
            let vr: bombadil_ltl.eval.ValueResidual<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => evaluator.step(vr.residual, time),
            let vf: bombadil_ltl.eval.ValueFalse<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => {
                let cont = vf.continuation ?? {
                    prop.state = PropertySettled {};
                    return null;
                };
                evaluator.step(cont, time)
            },
            bombadil_ltl.eval.ValueTrue<root.specification.domain.UniqueSnapshots> => {
                prop.state = PropertySettled {};
                return null;
            },
        },
        PropertySettled => {
            return null;
        },
    };
    let normalized: BombadilEvalValue = match (raw_value) {
        bombadil_ltl.eval.ValueTrue<root.specification.domain.UniqueSnapshots> => bombadil_ltl.eval.ValueTrue {
            state: root.specification.domain.UniqueSnapshots.default(),
        },
        _ => raw_value,
    };
    prop.state = PropertyEvaluated { value: normalized };
    normalized
}

function _is_property_definite(prop: Property) -> bool throws never {
    match (prop.state) {
        PropertySettled => true,
        let ev: PropertyEvaluated => match (ev.value) {
            bombadil_ltl.eval.ValueTrue<root.specification.domain.UniqueSnapshots> => true,
            let vf: bombadil_ltl.eval.ValueFalse<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => vf.continuation == null,
            bombadil_ltl.eval.ValueResidual<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => false,
        },
        PropertyInitial => false,
    }
}

function _property_residual(prop: Property) -> BombadilResidual? throws never {
    match (prop.state) {
        let ev: PropertyEvaluated => match (ev.value) {
            let vr: bombadil_ltl.eval.ValueResidual<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => vr.residual,
            let vf: bombadil_ltl.eval.ValueFalse<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => vf.continuation,
            bombadil_ltl.eval.ValueTrue<root.specification.domain.UniqueSnapshots> => null,
        },
        PropertyInitial | PropertySettled => null,
    }
}

// ============================================================================
// Tests (all unit tests from lib/bombadil/src/specification/verifier.rs)
// ============================================================================

function _test_time_ms(millis: int) -> bombadil_schema.Time throws never {
    bombadil_schema.Time.from_micros(millis * 1000) catch (e) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

function _test_snap(
    index: int,
    value: baml.json.json,
    time: bombadil_schema.Time,
) -> bombadil_schema.Snapshot throws never {
    bombadil_schema.Snapshot {
        index: index,
        name: null,
        value: value,
        time: time,
        excluded: false,
    }
}

function _test_verifier(ts_code: string) -> Verifier<baml.json.json>
    throws root.specification.result.SpecificationError
{
    json_verifier_from_code(ts_code)
}

function _is_true(v: BombadilEvalValue) -> bool throws never {
    v is bombadil_ltl.eval.ValueTrue<root.specification.domain.UniqueSnapshots>
}

function _is_residual(v: BombadilEvalValue) -> bool throws never {
    v is bombadil_ltl.eval.ValueResidual<
        root.specification.js.RuntimeFunction,
        bombadil_schema.Time,
        baml.time.Duration,
        root.specification.domain.UniqueSnapshots,
    >
}

function _is_false(v: BombadilEvalValue) -> bool throws never {
    v is bombadil_ltl.eval.ValueFalse<
        root.specification.js.RuntimeFunction,
        bombadil_schema.Time,
        baml.time.Duration,
        root.specification.domain.UniqueSnapshots,
    >
}

function _assert_residual_stop_true(v: BombadilEvalValue, time: bombadil_schema.Time) -> void
    throws never
{
    match (v) {
        let vr: bombadil_ltl.eval.ValueResidual<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > => {
            let def = bombadil_ltl.stop
                .stop_default<
                    root.specification.js.RuntimeFunction,
                    bombadil_schema.Time,
                    baml.time.Duration,
                    root.specification.domain.UniqueSnapshots,
                >(vr.residual, time);
            assert.is_true(
                def is bombadil_ltl.stop.StopTrue<root.specification.domain.UniqueSnapshots>,
            );
        },
        _ => baml.sys.panic("expected ValueResidual"),
    }
}

function _assert_residual_stop_false(v: BombadilEvalValue, time: bombadil_schema.Time) -> void
    throws never
{
    match (v) {
        let vr: bombadil_ltl.eval.ValueResidual<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > => {
            let def = bombadil_ltl.stop
                .stop_default<
                    root.specification.js.RuntimeFunction,
                    bombadil_schema.Time,
                    baml.time.Duration,
                    root.specification.domain.UniqueSnapshots,
                >(vr.residual, time);
            assert.is_true(
                def is bombadil_ltl.stop.StopFalse<
                    root.specification.js.RuntimeFunction,
                    bombadil_schema.Time,
                    baml.time.Duration,
                    root.specification.domain.UniqueSnapshots,
                >,
            );
        },
        _ => baml.sys.panic("expected ValueResidual"),
    }
}

testset "verifier" {
    test "test_property_names" {
        let v = _test_verifier(`
            import { always, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);

            // Invariant

            const notification_count = extract(
              (state) => state.document.body.querySelectorAll(".notification").length,
            );

            export const max_notifications_shown = always(
              () => notification_count.current <= 5,
            );
        `);
        assert.equal(v.properties(), ["max_notifications_shown"])
    }

    test "test_default_properties_reexported" {
        let v = _test_verifier(`
            import { actions } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            export * from "@antithesishq/bombadil/browser/defaults/properties";
        `);
        let props = v.properties();
        props.sort_by((a, b) -> { a.cmp(b) });
        assert.equal(props, [
            "noConsoleErrors",
            "noHttpErrorCodes",
            "noUncaughtExceptions",
            "noUnhandledPromiseRejections",
        ])
    }

    test "test_property_evaluation_not" {
        let v = _test_verifier(`
            import { now, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = now(() => foo.current).not();
        `);
        let time = _test_time_ms(0);
        let res = v.step_eval([_test_snap(0, false, time)], time);
        let props = res.properties();
        assert.equal(props.length(), 1);
        assert.equal(props[0].0, "my_prop");
        assert.is_true(_is_true(props[0].1))
    }

    test "test_property_evaluation_and" {
        let v = _test_verifier(`
            import { now, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            const bar = extract((state) => state.bar);
            export const my_prop = now(() => foo.current).and(() => bar.current);
        `);
        let time = _test_time_ms(0);
        let res = v.step_eval([_test_snap(0, true, time), _test_snap(1, true, time)], time);
        let props = res.properties();
        assert.equal(props.length(), 1);
        assert.equal(props[0].0, "my_prop");
        assert.is_true(_is_true(props[0].1))
    }

    test "test_property_evaluation_or" {
        let v = _test_verifier(`
            import { now, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            const bar = extract((state) => state.bar);
            export const my_prop = now(() => foo.current).or(() => bar.current);
        `);
        let time = _test_time_ms(0);
        let res = v.step_eval(
            [_test_snap(0, false, time), _test_snap(1, true, time)],
            time,
        );
        let props = res.properties();
        assert.equal(props.length(), 1);
        assert.equal(props[0].0, "my_prop");
        assert.is_true(_is_true(props[0].1))
    }

    test "test_property_evaluation_implies" {
        let v = _test_verifier(`
            import { now, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            const bar = extract((state) => state.bar);
            export const my_prop = now(() => foo.current).implies(() => bar.current);
        `);
        let time = _test_time_ms(0);
        let res = v.step_eval(
            [_test_snap(0, false, time), _test_snap(1, false, time)],
            time,
        );
        let props = res.properties();
        assert.equal(props.length(), 1);
        assert.equal(props[0].0, "my_prop");
        assert.is_true(_is_true(props[0].1))
    }

    test "test_property_evaluation_next" {
        let v = _test_verifier(`
            import { next, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = next(() => foo.current === 1);
        `);
        let i = 0;
        while (i <= 1) {
            let time = _test_time_ms(i);
            let res = v.step_eval([_test_snap(0, i, time)], time);
            let props = res.properties();
            assert.equal(props[0].0, "my_prop");
            if (i == 1) {
                assert.is_true(_is_true(props[0].1));
            } else {
                _assert_residual_stop_true(props[0].1, time);
            }
            i += 1;
        }
        assert.is_true(true)
    }

    test "test_property_evaluation_always" {
        let v = _test_verifier(`
            import { always, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = always(() => foo.current < 100);
        `);
        let i = 0;
        while (i <= 100) {
            let time = _test_time_ms(0);
            let res = v.step_eval([_test_snap(0, i, time)], time);
            let props = res.properties();
            assert.equal(props[0].0, "my_prop");
            if (i == 100) {
                match (props[0].1) {
                    let vf: bombadil_ltl.eval.ValueFalse<
                        root.specification.js.RuntimeFunction,
                        bombadil_schema.Time,
                        baml.time.Duration,
                        root.specification.domain.UniqueSnapshots,
                    > => {
                        assert.is_true(
                            vf.violation is bombadil_ltl.violation.Always<
                                root.specification.js.RuntimeFunction,
                                bombadil_schema.Time,
                                baml.time.Duration,
                                root.specification.domain.UniqueSnapshots,
                            >,
                        );
                    },
                    _ => baml.sys.panic("expected ValueFalse(Always)"),
                }
            } else {
                _assert_residual_stop_true(props[0].1, time);
            }
            i += 1;
        }

        // After the violation at i=100, the property resets to Residual on a passing value.
        let time = _test_time_ms(0);
        let reset_res = v.step_eval([_test_snap(0, 0, time)], time);
        assert.equal(reset_res.properties()[0].0, "my_prop");
        assert.is_true(_is_residual(reset_res.properties()[0].1))
    }

    test "test_property_evaluation_always_bounded" {
        let v = _test_verifier(`
            import { always, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = always(() => foo.current < 4).within(3, "milliseconds");
        `);
        let i = 0;
        while (i < 10) {
            let time = _test_time_ms(i);
            let res = v.step_eval([_test_snap(0, i, time)], time);
            let props = res.properties();
            if (props.length() > 0) {
                assert.equal(props[0].0, "my_prop");
                if (i < 4) {
                    _assert_residual_stop_true(props[0].1, time);
                } else {
                    assert.is_true(_is_true(props[0].1));
                }
            } else {
                assert.is_true(i > 4);
            }
            i += 1;
        }
        assert.is_true(true)
    }

    test "test_property_evaluation_eventually" {
        let v = _test_verifier(`
            import { eventually, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = eventually(() => foo.current === 9);
        `);
        let i = 0;
        while (i < 10) {
            let time = _test_time_ms(i);
            let res = v.step_eval([_test_snap(0, i, time)], time);
            let props = res.properties();
            assert.equal(props[0].0, "my_prop");
            if (i == 9) {
                assert.is_true(_is_true(props[0].1));
            } else {
                _assert_residual_stop_false(props[0].1, time);
            }
            i += 1;
        }
        assert.is_true(true)
    }

    test "test_format_console_args" {
        let rt = boa_js.JsRuntime.new();
        rt.eval(`
            console.log();
            console.log("hello");
            console.log("count:", 42, true);
            console.log(undefined);
            console.log(null);
        `);
        let messages = rt.drain_console_logs().map((entry) -> { entry.message });
        assert.equal(messages, [
            "",
            "hello",
            "count: 42 true",
            "undefined",
            "null",
        ])
    }

    test "test_property_evaluation_eventually_bounded" {
        let v = _test_verifier(`
            import { eventually, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = eventually(() => foo.current === 9).within(3, "milliseconds");
        `);
        let i = 0;
        while (i < 10) {
            let time = _test_time_ms(i);
            let res = v.step_eval([_test_snap(0, i, time)], time);
            let props = res.properties();
            if (props.length() > 0) {
                assert.equal(props[0].0, "my_prop");
                if (i < 4) {
                    _assert_residual_stop_false(props[0].1, time);
                } else {
                    assert.is_true(_is_false(props[0].1));
                }
            } else {
                assert.is_true(i > 4);
            }
            i += 1;
        }
        assert.is_true(true)
    }

    test "test_always_resets_after_violation" {
        let v = _test_verifier(`
            import { always, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = always(() => foo.current < 5);
        `);
        let t0 = _test_time_ms(0);
        let i = 0;
        while (i < 5) {
            let res = v.step_eval([_test_snap(0, i, t0)], t0);
            assert.is_true(_is_residual(res.properties()[0].1));
            i += 1;
        }

        let fail1 = v.step_eval([_test_snap(0, 5, t0)], t0);
        assert.is_true(_is_false(fail1.properties()[0].1));

        let reset = v.step_eval([_test_snap(0, 0, t0)], t0);
        assert.is_true(_is_residual(reset.properties()[0].1));

        let fail2 = v.step_eval([_test_snap(0, 5, t0)], t0);
        assert.is_true(_is_false(fail2.properties()[0].1))
    }

    test "test_now_false_is_terminal" {
        let v = _test_verifier(`
            import { now, extract, actions } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = now(() => foo.current);
        `);
        let t0 = _test_time_ms(0);
        let r1 = v.step_eval([_test_snap(0, false, t0)], t0);
        assert.equal(r1.properties()[0].0, "my_prop");
        match (r1.properties()[0].1) {
            let vf: bombadil_ltl.eval.ValueFalse<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
                root.specification.domain.UniqueSnapshots,
            > => {
                assert.equal(vf.continuation, null);
            },
            _ => baml.sys.panic("expected terminal ValueFalse"),
        }

        let r2 = v.step_eval([_test_snap(0, true, t0)], t0);
        assert.equal(r2.properties().length(), 0);
        assert.is_true(r2.all_definite)
    }

    test "test_always_bounded_continues_after_violation" {
        let v = _test_verifier(`
            import { always, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const foo = extract((state) => state.foo);
            export const my_prop = always(() => foo.current < 10).within(5, "milliseconds");
        `);
        let r0 = v.step_eval([_test_snap(0, 0, _test_time_ms(0))], _test_time_ms(0));
        assert.is_true(_is_residual(r0.properties()[0].1));

        let r3 = v.step_eval([_test_snap(0, 10, _test_time_ms(3))], _test_time_ms(3));
        assert.is_true(_is_false(r3.properties()[0].1));
        assert.is_true(!r3.all_definite);

        let r4 = v.step_eval([_test_snap(0, 0, _test_time_ms(4))], _test_time_ms(4));
        assert.is_true(_is_residual(r4.properties()[0].1));

        let r6 = v.step_eval([_test_snap(0, 0, _test_time_ms(6))], _test_time_ms(6));
        assert.is_true(_is_true(r6.properties()[0].1));
        assert.is_true(r6.all_definite)
    }

    test "test_action_generator_transformations" {
        let v = _test_verifier(`
            import { actions, weighted } from "@antithesishq/bombadil";

            const numbers = weighted([
              [3, actions(() => [1, 2, 3])],
              [1, actions(() => [4])],
            ]);

            export const transformed = numbers
              .filter((n) => n !== 2)
              .map((n) => n * 10)
              .flatMap((n) => (n === 40 ? [n, n + 1] : [n]));
        `);
        let res = v.step_eval([], _test_time_ms(0));
        let leaf = (n: int) -> root.tree.Tree<baml.json.json> { root.tree.Tree.leaf(n) };
        let singleton = (n: int) -> root.tree.Tree<baml.json.json> {
            root.tree.Tree.branch([(1, leaf(n))])
        };
        let expected = root.tree.Tree.branch([
            (
                1,
                root.tree.Tree.branch([
                    (
                        3,
                        root.tree.Tree.branch([(1, singleton(10)), (1, singleton(30))]),
                    ),
                    (
                        1,
                        root.tree.Tree.branch([
                            (1, root.tree.Tree.branch([(1, leaf(40)), (1, leaf(41))])),
                        ]),
                    ),
                ]),
            ),
        ]);
        assert.equal(res.actions.prune(), expected)
    }

    test "test_action_generator_fractional_weight" {
        let v = _test_verifier(`
            import { actions } from "@antithesishq/bombadil";

            const nested = { branches: [[0.5, { value: 2 }]] };
            const tree = { branches: [[1, { value: 1 }], [2, nested]] };

            export const fractional = actions(() => tree);
        `);
        let err_msg: string? = {
            v.step_eval([], _test_time_ms(0));
            null
        } catch (e) {
            let se: root.specification.result.SpecificationError => se.to_string(),
        };
        assert.equal(
            err_msg,
            "action generator `fractional` returned an invalid action tree: invalid weight 0.5, expected an integer between 0 and 65535 inclusive",
        )
    }

    test "test_action_generator_when" {
        let v = _test_verifier(`
            import { actions } from "@antithesishq/bombadil";

            export const enabled = actions(() => [1]).when(true);

            export const disabled = actions(() => {
              throw new Error("should not run when disabled");
            }).when(() => false);
        `);
        let res = v.step_eval([], _test_time_ms(0));
        let expected = root.tree.Tree.branch([
            (
                1,
                root.tree.Tree.branch([(1, root.tree.Tree.leaf<baml.json.json>(1))]),
            ),
        ]);
        assert.equal(res.actions.prune(), expected)
    }

    test "test_action_generator_when_cell" {
        let v = _test_verifier(`
            import { actions, extract } from "@antithesishq/bombadil";
            const enabled = extract((state) => state.enabled);
            export const gated = actions(() => [1]).when(enabled);
        `);
        let run_step = (enabled: bool, millis: int) -> root.tree.Tree<baml.json.json>? {
            let time = _test_time_ms(millis);
            v
                .step_eval([_test_snap(0, enabled, time)], time)
                .actions.prune()
        };
        assert.is_true(run_step(true, 0) != null);
        assert.equal(run_step(false, 1), null);
        assert.is_true(run_step(true, 2) != null)
    }

    test "test_charset_range_is_checked_when_loaded" {
        let load = (from_expr: string, to_expr: string) -> string? {
            let src = `
                import { actions } from "@antithesishq/bombadil";
                import { CharSet } from "@antithesishq/bombadil/actions";
                const set = CharSet.fromRange(${from_expr}, ${to_expr});
                export const types = actions(() => [{ TypeText: { CharSet: set } }]);
            `;
            let v: Verifier<baml.json.json>? = _test_verifier(src) catch (e) {
                let se: root.specification.result.SpecificationError => {
                    let first_line = se.to_string().split("\n").at(0) ?? se.to_string();
                    let msg = first_line.split(" (unknown at").at(0) ?? first_line;
                    return msg;
                },
            };
            let verifier = v ?? return null;
            let res = verifier.step_eval([], _test_time_ms(0));
            let first_val = res.actions.values()[0];
            let obj = match (first_val) {
                let m: map<string, baml.json.json> => m,
                _ => baml.sys.panic("expected object"),
            };
            let js_gen = baml.json.to<root.specification.js.JsStringGenerator>(obj["TypeText"]);
            {
                js_gen.to_string_generator();
                null
            } catch (e) {
                let ce: root.specification.js.JsConversionError => ce.to_string(),
            }
        };

        let results: string?[] = [
            load("0xd7ff", "0xe000"),
            load("0xd800", "0xdfff"),
            load("0", "0x110000"),
            load("5", "4"),
            load("0", "-1"),
            load("0.5", "4"),
            load("-0", "-0"),
            load("Symbol()", "4"),
        ];
        let expected: string?[] = [
            null,
            "RangeError: charset range 0xd800 to 0xdfff has only surrogates (0xd800 to 0xdfff), which are not characters",
            "RangeError: charset range 0x0 to 0x110000 ends above the last code point, 0x10ffff",
            "RangeError: charset range 0x5 to 0x4 is empty",
            "RangeError: charset range 0 to -1 must be of non-negative integers",
            "RangeError: charset range 0.5 to 4 must be of non-negative integers",
            null,
            "RangeError: charset range Symbol() to 4 must be of non-negative integers",
        ];
        assert.equal(results, expected)
    }

    test "test_is_action" {
        let v = _test_verifier(`
            import { actions } from "@antithesishq/bombadil";
            import { isAction } from "@antithesishq/bombadil/actions";

            export const clicks = actions(() => [
              "Back",
              { Click: { x: 1 } },
              { TypeText: "a" },
            ]).filter((action) => isAction(action, "Click"));
        `);
        let res = v.step_eval([], _test_time_ms(0));
        let click_val: baml.json.json = { "Click": { "x": 1 } };
        let expected = root.tree.Tree.branch([
            (
                1,
                root.tree.Tree.branch([(1, root.tree.Tree.leaf(click_val))]),
            ),
        ]);
        assert.equal(res.actions.prune(), expected)
    }

    test "test_charset_is" {
        let v = _test_verifier(`
            import { actions } from "@antithesishq/bombadil";
            import { CharSet } from "@antithesishq/bombadil/actions";

            export const texts = actions(() => [
              {
                CharSet: CharSet.union(
                  CharSet.fromLiterals("\\r", "\\t"),
                  CharSet.fromRange(0x20, 0x7e),
                ),
              },
              { Regexp: "a" },
              "Email",
            ])
              .filter((text) => CharSet.is(text))
              .map((text) => ({
                CharSet: text.CharSet.filter((entry) =>
                  CharSet.Entry.is(entry, "Literal"),
                ),
              }));
        `);
        let res = v.step_eval([], _test_time_ms(0));
        let leaf_val: baml.json.json = { "CharSet": [{ "Literal": "\r" }, { "Literal": "\t" }] };
        let expected = root.tree.Tree.branch([
            (
                1,
                root.tree.Tree.branch([(1, root.tree.Tree.leaf(leaf_val))]),
            ),
        ]);
        assert.equal(res.actions.prune(), expected)
    }

    test "test_step_verifier_interface_and_stop" {
        let v = _test_verifier(`
            import { eventually, always, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => ["go"]);
            const flag = extract((state) => state.flag);
            export const must_happen = eventually(() => flag.current === true);
            export const stays_ok = always(() => flag.current !== "bad");
        `);
        let sv: root.driver.StepVerifier<baml.json.json> = v;
        let t0 = _test_time_ms(0);
        let r0 = sv.step([_test_snap(0, false, t0)], t0);
        assert.equal(r0.all_definite, false);
        assert.equal(r0.actions.values(), ["go"]);
        assert.is_true(r0.properties.every((p) -> { p.violation == null }));

        // At stop, `must_happen` settles to a TestEnded violation while `stays_ok` settles true.
        let stop_evals = v.stop_eval(_test_time_ms(10));
        let by_name: map<string, bombadil_schema.Violation?> = {};
        for (let ev in stop_evals) {
            by_name.set(ev.name, ev.violation);
        }
        assert.is_true(by_name.get("must_happen") != null);
        assert.equal(by_name.get("stays_ok"), null)
    }

    test "test_no_action_generators_is_rejected" {
        let err_msg: string? = {
            _test_verifier(`
                import { always } from "@antithesishq/bombadil";
                export const ok = always(() => true);
            `);
            null
        } catch (e) {
            let se: root.specification.result.SpecificationError => se.to_string(),
        };
        assert.equal(err_msg, "specification exports no action generators")
    }

    test "test_from_file_from_bundle_unknown_export_and_conversion_error" {
        let temp_dir = baml.fs.make_temp_dir("bombadil-vtest-");
        defer {
            baml.fs.remove_dir_all(temp_dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let spec_path = `${temp_dir}/spec.ts`;
        baml.fs.write(spec_path, `
            import { actions, always } from "@antithesishq/bombadil";
            export const acts = actions(() => ["ok"]);
            export const p = always(() => true);
        `);

        let v_file = Verifier.from_file<string>(spec_path, (val) -> {
            match (val) {
                let s: string => s,
                _ => throw root.driver.DriverError.new("expected string"),
            }
        });
        assert.equal(v_file.properties(), ["p"]);
        let r_file = v_file.step_eval([], _test_time_ms(0));
        assert.equal(r_file.actions.values(), ["ok"]);

        let bundled = root.specification.bundler.bundle_entry_file(spec_path);
        let v_bundle =
            Verifier.from_bundle<baml.json.json>(bundled, root.driver.identity_generated_action);
        assert.equal(v_bundle.properties(), ["p"]);

        let conv_err: string? = {
            v_bundle.step_with<int>([], _test_time_ms(0), (val) -> {
                throw root.driver.DriverError.new("bad action");
            });
            null
        } catch (e) {
            let se: root.specification.result.SpecificationError => se.to_string(),
        };
        assert.equal(
            conv_err,
            "failed to convert generated action from `acts`: bad action",
        );

        let unknown_err: string? = {
            _test_verifier(`
                import { actions } from "@antithesishq/bombadil";
                export const acts = actions(() => []);
                export const extra = 123;
            `);
            null
        } catch (e) {
            let se: root.specification.result.SpecificationError => se.to_string(),
        };
        assert.is_true((unknown_err ?? "").includes("unknown type"))
    }

    test "test_verifier_reclaims_nested_thunk_handles_on_gc" {
        let v = _test_verifier(`
            import { always, next, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const x = extract((state) => state.x);
            export const nested = always(() => next(() => x.current >= 0));
        `);
        let i = 0;
        while (i < 30) {
            let time = _test_time_ms(i);
            let _res = v.step_eval([_test_snap(0, i, time)], time);
            i += 1;
        }
        baml.sys.collect_garbage();
        // Only the outer `always` thunk + at most the single pending `next` thunk remain live.
        assert.is_true(v._runtime.handle_count() <= 3)
    }
}
