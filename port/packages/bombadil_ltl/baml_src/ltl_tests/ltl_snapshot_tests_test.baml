// Snapshot / partial-state propagation tests (ported from `src/ltl_snapshot_tests.rs`).

/// A named snapshot entry for testing.
class TestSnapshot {
    index: int,
    name: string,
}

/// State that tracks named snapshots, keyed by index.
class TestSnapshots {
    entries: map<int, TestSnapshot>,

    function from_snapshot(snap: TestSnapshot) -> Self throws never {
        let m: map<int, TestSnapshot> = {};
        m.set(snap.index, snap);
        TestSnapshots { entries: m }
    }

    function names(self) -> string[] throws never {
        let out: string[] = [];
        for (let entry in self.entries) {
            let (_, let snap) = entry;
            out.push(snap.name);
        }
        out
    }

    function sorted_indices(self) -> int[] throws never {
        let indices: int[] = [];
        for (let entry in self.entries) {
            let (_, let snap) = entry;
            indices.push(snap.index);
        }
        indices.sort_by_key((i) -> { i })
    }

    implements root.formula.State {
        function merge(self, other: Self) -> Self throws never {
            TestSnapshots {
                entries: { ...self.entries, ...other.entries },
            }
        }

        function is_empty(self) -> bool throws never {
            self.entries.length() == 0
        }

        function default() -> Self throws never {
            TestSnapshots { entries: {} }
        }
    }
}

type SnapshotFormula = root.formula.Formula<root.test_domain.Variable, baml.time.Duration>;

type SnapshotSyntax = root.syntax.Syntax<root.test_domain.Variable, baml.time.Duration>;

type SnapshotValue = root.eval.Value<
    root.test_domain.Variable,
    root.test_domain.TestTime,
    baml.time.Duration,
    TestSnapshots,
>;

type SnapshotViolation = root.violation.Violation<
    root.test_domain.Variable,
    root.test_domain.TestTime,
    baml.time.Duration,
    TestSnapshots,
>;

type SnapshotResidual = root.eval.Residual<
    root.test_domain.Variable,
    root.test_domain.TestTime,
    baml.time.Duration,
    TestSnapshots,
>;

class StateCell {
    current: root.test_domain.TestState,
}

function make_snapshot(index: int, name: string) -> TestSnapshot throws never {
    TestSnapshot {
        index: index,
        name: name,
    }
}

function variable_index(variable: root.test_domain.Variable) -> int throws never {
    match (variable) {
        root.test_domain.Variable.X => 0,
        root.test_domain.Variable.Y => 1,
        root.test_domain.Variable.Z => 2,
    }
}

function make_all_snapshots() -> TestSnapshots throws never {
    let m: map<int, TestSnapshot> = {};
    m.set(0, make_snapshot(0, "x_val"));
    m.set(1, make_snapshot(1, "y_val"));
    m.set(2, make_snapshot(2, "z_val"));
    TestSnapshots { entries: m }
}

function snap_thunk(variable: root.test_domain.Variable) -> SnapshotFormula throws never {
    root.formula.Thunk<root.test_domain.Variable> {
        func: variable,
        negated: false,
    }
}

function snap_and(left: SnapshotFormula, right: SnapshotFormula) -> SnapshotFormula throws never {
    root.formula.And<root.test_domain.Variable, baml.time.Duration> {
        left: left,
        right: right,
    }
}

function snap_or(left: SnapshotFormula, right: SnapshotFormula) -> SnapshotFormula throws never {
    root.formula.Or<root.test_domain.Variable, baml.time.Duration> {
        left: left,
        right: right,
    }
}

function snap_implies(left: SnapshotFormula, right: SnapshotFormula) -> SnapshotFormula
    throws never
{
    root.formula.Implies<root.test_domain.Variable, baml.time.Duration> {
        left: left,
        right: right,
    }
}

function snap_next(sub: SnapshotFormula) -> SnapshotFormula throws never {
    root.formula.Next<root.test_domain.Variable, baml.time.Duration> { subformula: sub }
}

function snap_always(sub: SnapshotFormula, bound: baml.time.Duration? = null) -> SnapshotFormula
    throws never
{
    root.formula.Always<root.test_domain.Variable, baml.time.Duration> {
        subformula: sub,
        bound: bound,
    }
}

function variable_snapshot(variable: root.test_domain.Variable) -> TestSnapshots throws never {
    let idx = variable_index(variable);
    let all = make_all_snapshots();
    TestSnapshots.from_snapshot(all.entries[idx])
}

function violation_state_names(violation: SnapshotViolation) -> string[] throws never {
    match (violation) {
        let fl: root.violation.False<root.test_domain.TestTime, TestSnapshots> => fl.state.names(),
        let imp: root.violation.Implies<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > => imp.state.names().concat(violation_state_names(imp.right)),
        _ => [],
    }
}

function state_names(value: SnapshotValue) -> string[] throws never {
    match (value) {
        let vt: root.eval.ValueTrue<TestSnapshots> => vt.state.names(),
        let vf: root.eval.ValueFalse<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > => violation_state_names(vf.violation),
        root.eval.ValueResidual<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > => [],
    }
}

// --- Independent oracle for truth-contributing snapshots ---

function gen_nontemporal_syntax(max_depth: int = 4) -> hegel_test.Generator<SnapshotSyntax>
    throws never
{
    hegel_test.from_fn((tc: hegel_test.TestCase) -> SnapshotSyntax {
        draw_nontemporal_syntax(tc, max_depth)
    })
}

function draw_nontemporal_leaf(tc: hegel_test.TestCase) -> SnapshotSyntax throws never {
    if (tc.draw_int_choice(0, 1) == 0) {
        let value = tc.draw_int_choice(0, 1) == 1;
        root.syntax.Pure {
            value: value,
            pretty: `${value}`,
        }
    } else {
        let v: root.test_domain.Variable = if (tc.draw_int_choice(0, 1) == 0) {
            root.test_domain.Variable.X
        } else {
            root.test_domain.Variable.Y
        };
        root.syntax.Thunk<root.test_domain.Variable> { func: v }
    }
}

function draw_nontemporal_syntax(tc: hegel_test.TestCase, depth: int) -> SnapshotSyntax
    throws never
{
    if (depth <= 0 || tc.draw_int_choice(0, 1) == 0) {
        return draw_nontemporal_leaf(tc);
    }
    match (tc.draw_int_choice(0, 3)) {
        0 => root.syntax.Not<root.test_domain.Variable, baml.time.Duration> {
            subformula: draw_nontemporal_syntax(tc, depth - 1),
        },
        1 => root.syntax.And<root.test_domain.Variable, baml.time.Duration> {
            left: draw_nontemporal_syntax(tc, depth - 1),
            right: draw_nontemporal_syntax(tc, depth - 1),
        },
        2 => root.syntax.Or<root.test_domain.Variable, baml.time.Duration> {
            left: draw_nontemporal_syntax(tc, depth - 1),
            right: draw_nontemporal_syntax(tc, depth - 1),
        },
        _ => root.syntax.Implies<root.test_domain.Variable, baml.time.Duration> {
            left: draw_nontemporal_syntax(tc, depth - 1),
            right: draw_nontemporal_syntax(tc, depth - 1),
        },
    }
}

function sorted_keys(m: map<int, bool>) -> int[] throws never {
    let keys: int[] = [];
    for (let entry in m) {
        let (let k, _) = entry;
        keys.push(k);
    }
    keys.sort_by_key((k) -> { k })
}

function truth_contributing_thunk(
    variable: root.test_domain.Variable,
    negated: bool,
    state_x: bool,
    state_y: bool,
) -> map<int, bool>? throws never {
    let raw = match (variable) {
        root.test_domain.Variable.X => state_x,
        root.test_domain.Variable.Y => state_y,
        root.test_domain.Variable.Z => baml.sys.panic("unexpected Variable.Z"),
    };
    let value = if (negated) { !raw } else { raw };
    if (!value) {
        return null;
    }
    let s: map<int, bool> = {};
    s.set(variable_index(variable), true);
    s
}

function truth_contributing_or(l: map<int, bool>?, r: map<int, bool>?) -> map<int, bool>?
    throws never
{
    if (l != null && r != null) {
        return { ...l, ...r };
    }
    l ?? r
}

function truth_contributing_implies(l: map<int, bool>?, r: map<int, bool>?) -> map<int, bool>?
    throws never
{
    if (l == null) {
        return {};
    }
    if (r != null) {
        return { ...l, ...r };
    }
    null
}

function truth_contributing(
    formula: SnapshotFormula,
    state_x: bool,
    state_y: bool,
) -> map<int, bool>? throws never {
    match (formula) {
        let p: root.formula.Pure => if (p.value) { ({}) } else { null },
        let th: root.formula.Thunk<root.test_domain.Variable> => {
            truth_contributing_thunk(th.func, th.negated, state_x, state_y)
        },
        let a: root.formula.And<root.test_domain.Variable, baml.time.Duration> => {
            let l = truth_contributing(a.left, state_x, state_y) ?? return null;
            let r = truth_contributing(a.right, state_x, state_y) ?? return null;
            ({ ...l, ...r })
        },
        let o: root.formula.Or<root.test_domain.Variable, baml.time.Duration> => {
            truth_contributing_or(
                truth_contributing(o.left, state_x, state_y),
                truth_contributing(o.right, state_x, state_y),
            )
        },
        let i: root.formula.Implies<root.test_domain.Variable, baml.time.Duration> => {
            truth_contributing_implies(
                truth_contributing(i.left, state_x, state_y),
                truth_contributing(i.right, state_x, state_y),
            )
        },
        _ => baml.sys.panic("non-temporal formulas only"),
    }
}

function actual_snapshot_indices(value: SnapshotValue) -> int[] throws never {
    match (value) {
        let vt: root.eval.ValueTrue<TestSnapshots> => vt.state.sorted_indices(),
        _ => [],
    }
}

testset "ltl_snapshot_tests" {
    test "and_merges_snapshots_when_both_true" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let formula = snap_and(
            snap_thunk(root.test_domain.Variable.X),
            snap_thunk(root.test_domain.Variable.Y),
        );
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        assert.is_true(value is root.eval.ValueTrue<TestSnapshots>);
        let names = state_names(value);
        assert.is_true(names.includes("x_val"));
        assert.is_true(names.includes("y_val"))
    }

    test "and_preserves_left_snapshots_with_residual" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let formula = snap_and(
            snap_thunk(root.test_domain.Variable.X),
            snap_next(snap_thunk(root.test_domain.Variable.Y)),
        );
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        if let vr: root.eval.ValueResidual<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = value {
            let stepped = root.test_domain.step_with_state(
                vr.residual,
                st,
                root.test_domain.TestTime.from_millis(1),
                variable_snapshot,
            );
            assert.is_true(stepped is root.eval.ValueTrue<TestSnapshots>);
            let names = state_names(stepped);
            assert.is_true(names.includes("x_val"));
            assert.is_true(names.includes("y_val"));
        } else {
            baml.sys.panic(`expected ValueResidual, got ${value}`);
        }
    }

    test "and_preserves_right_snapshots_with_residual" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let formula = snap_and(
            snap_next(snap_thunk(root.test_domain.Variable.X)),
            snap_thunk(root.test_domain.Variable.Y),
        );
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        if let vr: root.eval.ValueResidual<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = value {
            let stepped = root.test_domain.step_with_state(
                vr.residual,
                st,
                root.test_domain.TestTime.from_millis(1),
                variable_snapshot,
            );
            assert.is_true(stepped is root.eval.ValueTrue<TestSnapshots>);
            let names = state_names(stepped);
            assert.is_true(names.includes("x_val"));
            assert.is_true(names.includes("y_val"));
        } else {
            baml.sys.panic(`expected ValueResidual, got ${value}`);
        }
    }

    test "implies_after_and_has_all_antecedent_snapshots" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let antecedent = snap_and(
            snap_thunk(root.test_domain.Variable.X),
            snap_thunk(root.test_domain.Variable.Y),
        );
        let formula = snap_implies(antecedent, snap_thunk(root.test_domain.Variable.Z));
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        if let vf: root.eval.ValueFalse<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = value {
            let names = violation_state_names(vf.violation);
            assert.is_true(names.includes("x_val"));
            assert.is_true(names.includes("y_val"));
        } else {
            baml.sys.panic(`expected ValueFalse, got ${value}`);
        }
    }

    test "always_implies_and_has_all_antecedent_snapshots" {
        let antecedent = snap_and(
            snap_thunk(root.test_domain.Variable.X),
            snap_thunk(root.test_domain.Variable.Y),
        );
        let inner = snap_implies(antecedent, snap_thunk(root.test_domain.Variable.Z));
        let formula = snap_always(inner);

        let state1 = root.test_domain.TestState {
            x: true,
            y: true,
            z: true,
        };
        let value = root.test_domain.evaluate_with_state(formula, state1, variable_snapshot);
        if let vr: root.eval.ValueResidual<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = value {
            let state2 = root.test_domain.TestState {
                x: true,
                y: true,
                z: false,
            };
            let stepped = root.test_domain.step_with_state(
                vr.residual,
                state2,
                root.test_domain.TestTime.from_millis(1),
                variable_snapshot,
            );
            if let vf: root.eval.ValueFalse<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
            > = stepped {
                if let al: root.violation.Always<
                    root.test_domain.Variable,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TestSnapshots,
                > = vf.violation {
                    let names = violation_state_names(al.violation);
                    assert.is_true(names.includes("x_val"));
                    assert.is_true(names.includes("y_val"));
                } else {
                    baml.sys.panic(`expected Always violation, got ${vf.violation}`);
                }
            } else {
                baml.sys.panic(`expected ValueFalse, got ${stepped}`);
            }
        } else {
            baml.sys.panic(`expected ValueResidual, got ${value}`);
        }
    }

    test "or_merges_snapshots_when_both_true" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let formula = snap_or(
            snap_thunk(root.test_domain.Variable.X),
            snap_thunk(root.test_domain.Variable.Y),
        );
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        assert.is_true(value is root.eval.ValueTrue<TestSnapshots>);
        let names = state_names(value);
        assert.is_true(names.includes("x_val"));
        assert.is_true(names.includes("y_val"))
    }

    test "or_true_short_circuits_with_snapshots" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let formula = snap_or(
            snap_thunk(root.test_domain.Variable.X),
            snap_next(snap_thunk(root.test_domain.Variable.Y)),
        );
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        assert.is_true(value is root.eval.ValueTrue<TestSnapshots>);
        let names = state_names(value);
        assert.is_true(names.includes("x_val"))
    }

    test "implies_after_or_has_all_antecedent_snapshots" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let antecedent = snap_or(
            snap_thunk(root.test_domain.Variable.X),
            snap_thunk(root.test_domain.Variable.Y),
        );
        let formula = snap_implies(antecedent, snap_thunk(root.test_domain.Variable.Z));
        let value = root.test_domain.evaluate_with_state(formula, st, variable_snapshot);
        if let vf: root.eval.ValueFalse<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = value {
            let names = violation_state_names(vf.violation);
            assert.is_true(names.includes("x_val"));
            assert.is_true(names.includes("y_val"));
        } else {
            baml.sys.panic(`expected ValueFalse, got ${value}`);
        }
    }

    test "stop_implies_preserves_antecedent_snapshots" {
        let entries: map<int, TestSnapshot> = {};
        entries.set(0, make_snapshot(0, "a"));
        entries.set(1, make_snapshot(1, "b"));
        let st = TestSnapshots { entries: entries };
        let left_formula: SnapshotFormula = root.formula.Pure {
            value: true,
            pretty: "true",
        };
        let residual: SnapshotResidual = root.eval.ResidualImplies<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > {
            left_formula: left_formula,
            left: root.eval.ResidualTrue { state: st },
            right: root.eval.ResidualFalse<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
            > {
                violation: root.violation.False {
                    time: root.test_domain.ZERO_TIME,
                    condition: "z",
                    state: TestSnapshots { entries: {} },
                },
            },
        };
        let result = root.stop
            .stop_default<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
            >(residual, root.test_domain.ZERO_TIME);
        if let sf: root.stop.StopFalse<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = result {
            if let imp: root.violation.Implies<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
            > = sf.violation {
                let names = imp.state.names();
                assert.is_true(names.includes("a"));
                assert.is_true(names.includes("b"));
            } else {
                baml.sys.panic(`expected Violation.Implies, got ${sf.violation}`);
            }
        } else {
            baml.sys.panic(`expected StopFalse, got ${string.from(result)}`);
        }
    }

    test "true_snapshots_equal_truth_contributing" {
        hegel_test.hegel((tc) -> {
            let syn = tc.draw(gen_nontemporal_syntax());
            let state_x = tc.draw(hegel_test.booleans());
            let state_y = tc.draw(hegel_test.booleans());
            let formula = root.syntax.nnf<root.test_domain.Variable, baml.time.Duration>(syn);
            let expected = truth_contributing(formula, state_x, state_y);

            let eval_thunk: root.eval.EvaluateThunk<
                root.test_domain.Variable,
                baml.time.Duration,
                TestSnapshots,
                never,
            > = (
                variable: root.test_domain.Variable,
                negated: bool,
            ) -> (SnapshotFormula, TestSnapshots) {
                let raw = match (variable) {
                    root.test_domain.Variable.X => state_x,
                    root.test_domain.Variable.Y => state_y,
                    root.test_domain.Variable.Z => baml.sys.panic("unexpected Variable.Z"),
                };
                let value = if (negated) { !raw } else { raw };
                let idx = variable_index(variable);
                let name = match (variable) {
                    root.test_domain.Variable.X => "x_val",
                    root.test_domain.Variable.Y => "y_val",
                    root.test_domain.Variable.Z => "z_val",
                };
                let pure: SnapshotFormula = root.formula.Pure {
                    value: value,
                    pretty: `${variable}=${value}`,
                };
                (pure, TestSnapshots.from_snapshot(make_snapshot(idx, name)))
            };

            let evaluator: root.eval.Evaluator<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
                never,
            > = root.eval.Evaluator.new(eval_thunk);
            let value = evaluator.evaluate(formula, root.test_domain.ZERO_TIME);

            match ((expected, value)) {
                (
                    let exp: map<int, bool>,
                    let _v: root.eval.ValueTrue<TestSnapshots>,
                ) => {
                    assert.equal(actual_snapshot_indices(value), sorted_keys(exp));
                },
                (
                    let _e: null,
                    let _v: root.eval.ValueFalse<
                        root.test_domain.Variable,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        TestSnapshots,
                    >,
                ) => {},
                _ => baml.sys.panic(
                    `oracle mismatch: expected=${string.from(expected)}, actual=${value}, x=${state_x}, y=${state_y}`,
                ),
            }
        });
    }

    test "thunk_returning_implies_preserves_outer_snapshots" {
        let st = root.test_domain.TestState {
            x: true,
            y: false,
            z: false,
        };
        let eval_thunk: root.eval.EvaluateThunk<
            root.test_domain.Variable,
            baml.time.Duration,
            TestSnapshots,
            never,
        > = (
            variable: root.test_domain.Variable,
            negated: bool,
        ) -> (SnapshotFormula, TestSnapshots) {
            let raw = match (variable) {
                root.test_domain.Variable.X => st.x,
                root.test_domain.Variable.Y => st.y,
                root.test_domain.Variable.Z => st.z,
            };
            let value = if (negated) { !raw } else { raw };
            let f: SnapshotFormula = match (variable) {
                root.test_domain.Variable.X => root.formula.Implies<
                    root.test_domain.Variable,
                    baml.time.Duration,
                > {
                    left: root.formula.Pure {
                        value: true,
                        pretty: "true",
                    },
                    right: snap_thunk(root.test_domain.Variable.Y),
                },
                _ => root.formula.Pure {
                    value: value,
                    pretty: `${variable}=${value}`,
                },
            };
            (f, variable_snapshot(variable))
        };

        let evaluator: root.eval.Evaluator<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
            never,
        > = root.eval.Evaluator.new(eval_thunk);
        let value = evaluator.evaluate(
            snap_thunk(root.test_domain.Variable.X),
            root.test_domain.ZERO_TIME,
        );

        if let vf: root.eval.ValueFalse<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = value {
            let names = violation_state_names(vf.violation);
            assert.is_true(names.includes("x_val"));
            assert.is_true(names.includes("y_val"));
        } else {
            baml.sys.panic(`expected ValueFalse, got ${value}`);
        }
    }

    test "always_with_outer_thunk_preserves_snapshots" {
        let state_t0 = root.test_domain.TestState {
            x: true,
            y: true,
            z: true,
        };
        let state_t1 = root.test_domain.TestState {
            x: true,
            y: true,
            z: false,
        };
        let cell = StateCell { current: state_t0 };
        let time_t0 = root.test_domain.ZERO_TIME;
        let time_t1 = root.test_domain.TestTime.from_secs(1);

        let eval_thunk: root.eval.EvaluateThunk<
            root.test_domain.Variable,
            baml.time.Duration,
            TestSnapshots,
            never,
        > = (
            variable: root.test_domain.Variable,
            negated: bool,
        ) -> (SnapshotFormula, TestSnapshots) {
            let st = cell.current;
            let raw = match (variable) {
                root.test_domain.Variable.X => st.x,
                root.test_domain.Variable.Y => st.y,
                root.test_domain.Variable.Z => st.z,
            };
            let value = if (negated) { !raw } else { raw };
            match (variable) {
                root.test_domain.Variable.X => {
                    let f: SnapshotFormula = root.formula.Implies<
                        root.test_domain.Variable,
                        baml.time.Duration,
                    > {
                        left: snap_thunk(root.test_domain.Variable.Y),
                        right: snap_thunk(root.test_domain.Variable.Z),
                    };
                    (f, variable_snapshot(variable))
                },
                _ => {
                    let idx = variable_index(variable);
                    let name = match (variable) {
                        root.test_domain.Variable.Y => "y_val",
                        root.test_domain.Variable.Z => "z_val",
                        root.test_domain.Variable.X => baml.sys.panic("unreachable"),
                    };
                    let f: SnapshotFormula = root.formula.Pure {
                        value: value,
                        pretty: `${variable}=${value}`,
                    };
                    (f, TestSnapshots.from_snapshot(make_snapshot(idx, name)))
                },
            }
        };

        let evaluator: root.eval.Evaluator<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
            never,
        > = root.eval.Evaluator.new(eval_thunk);

        let value = evaluator.evaluate(
            root.formula.Always {
                subformula: snap_thunk(root.test_domain.Variable.X),
                bound: null,
            },
            time_t0,
        );
        let residual = match (value) {
            let vr: root.eval.ValueResidual<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
            > => vr.residual,
            _ => baml.sys.panic(`expected ValueResidual, got ${value}`),
        };

        cell.current = state_t1;
        let stepped = evaluator.step(residual, time_t1);

        if let vf: root.eval.ValueFalse<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            TestSnapshots,
        > = stepped {
            if let al: root.violation.Always<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                TestSnapshots,
            > = vf.violation {
                if let imp: root.violation.Implies<
                    root.test_domain.Variable,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TestSnapshots,
                > = al.violation {
                    let names = imp.state.names();
                    assert.is_true(names.includes("x_val"));
                    assert.is_true(names.includes("y_val"));
                    if let fl: root.violation.False<
                        root.test_domain.TestTime,
                        TestSnapshots,
                    > = imp.right {
                        assert.is_true(fl.state.names().includes("z_val"));
                    } else {
                        baml.sys.panic(`expected False consequent violation, got ${imp.right}`);
                    }
                } else {
                    baml.sys.panic(`expected Implies violation, got ${al.violation}`);
                }
            } else {
                baml.sys.panic(`expected Always violation, got ${vf.violation}`);
            }
        } else {
            baml.sys.panic(`expected ValueFalse, got ${stepped}`);
        }
    }
}
