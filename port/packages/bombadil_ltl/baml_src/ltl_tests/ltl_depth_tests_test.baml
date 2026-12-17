// Bounded residual & violation depth tests (ported from `src/ltl_depth_tests.rs`).

type DepthFormula = root.formula.Formula<root.test_domain.Variable, baml.time.Duration>;

type DepthValue = root.eval.Value<
    root.test_domain.Variable,
    root.test_domain.TestTime,
    baml.time.Duration,
    root.formula.UnitState,
>;

type DepthResidual = root.eval.Residual<
    root.test_domain.Variable,
    root.test_domain.TestTime,
    baml.time.Duration,
    root.formula.UnitState,
>;

function unit_for_var(_v: root.test_domain.Variable) -> root.formula.UnitState throws never {
    root.formula.UnitState.new()
}

function expect_residual(value: DepthValue, step: int) -> DepthResidual throws never {
    match (value) {
        let vr: root.eval.ValueResidual<
            root.test_domain.Variable,
            root.test_domain.TestTime,
            baml.time.Duration,
            root.formula.UnitState,
        > => vr.residual,
        _ => baml.sys.panic(`expected residual at step ${step}, got ${value}`),
    }
}

testset "ltl_depth_tests" {
    test "eventually_eventually_violation_doesnt_grow" {
        let st = root.test_domain.TestState {
            x: true,
            y: true,
            z: true,
        };
        let formula: DepthFormula = root.formula.Eventually<
            root.test_domain.Variable,
            baml.time.Duration,
        > {
            subformula: root.formula.Eventually<root.test_domain.Variable, baml.time.Duration> {
                subformula: root.formula.Implies<root.test_domain.Variable, baml.time.Duration> {
                    left: root.formula.Pure {
                        value: true,
                        pretty: "true",
                    },
                    right: root.formula.Pure {
                        value: false,
                        pretty: "false",
                    },
                },
                bound: baml.time.Duration.from_milliseconds(10),
            },
            bound: null,
        };

        let value = root.test_domain.evaluate_with_state(formula, st, unit_for_var);
        let i = 1;
        while (i <= 2000) {
            let residual = expect_residual(value, i);
            value = root.test_domain.step_with_state(
                residual,
                st,
                root.test_domain.TestTime.from_millis(i),
                unit_for_var,
            );
            if let vf: root.eval.ValueFalse<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                root.formula.UnitState,
            > = value {
                let depth = root.test_domain
                    .violation_depth<
                        root.test_domain.Variable,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        root.formula.UnitState,
                    >(vf.violation);
                assert.is_true(depth <= 3);
                if let cont: DepthResidual = vf.continuation {
                    value = root.eval.ValueResidual { residual: cont };
                }
            }
            i += 1;
        }
    }

    test "violation_doesnt_grow_larger_than_formula" {
        hegel_test.hegel(
            (tc) -> {
                let syn = tc.draw(root.test_domain.syntax());
                let st = tc.draw(root.test_domain.state());
                let formula = root.syntax.nnf<root.test_domain.Variable, baml.time.Duration>(syn);
                // Nested unbounded always is not supported by the evaluator.
                tc.assume(
                    !root.test_domain
                        .has_nested_unbounded_always<root.test_domain.Variable, baml.time.Duration>(
                            formula,
                        ),
                );
                let depth_formula = root.test_domain
                    .formula_depth<root.test_domain.Variable, baml.time.Duration>(formula);

                let value = root.test_domain.evaluate_with_state(formula, st, unit_for_var);
                let i = 1;
                while (i <= 2000) {
                    let residual = match (value) {
                        let vr: root.eval.ValueResidual<
                            root.test_domain.Variable,
                            root.test_domain.TestTime,
                            baml.time.Duration,
                            root.formula.UnitState,
                        > => vr.residual,
                        _ => break,
                    };
                    value = root.test_domain.step_with_state(
                        residual,
                        st,
                        root.test_domain.TestTime.from_millis(i),
                        unit_for_var,
                    );
                    if let vf: root.eval.ValueFalse<
                        root.test_domain.Variable,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        root.formula.UnitState,
                    > = value {
                        let depth_violation = root.test_domain
                            .violation_depth<
                                root.test_domain.Variable,
                                root.test_domain.TestTime,
                                baml.time.Duration,
                                root.formula.UnitState,
                            >(vf.violation);
                        assert.is_true(depth_violation <= depth_formula);
                        if let cont: DepthResidual = vf.continuation {
                            assert.is_true(
                                root.eval
                                    .residual_size<
                                        root.test_domain.Variable,
                                        root.test_domain.TestTime,
                                        baml.time.Duration,
                                        root.formula.UnitState,
                                    >(cont)
                                    .depth
                                    <= depth_formula,
                            );
                            value = root.eval.ValueResidual { residual: cont };
                        }
                    }
                    i += 1;
                }
            },
            cases = 1000,
        );
    }

    test "always_implies_eventually_violation_doesnt_grow" {
        let formula: DepthFormula = root.formula.Always<
            root.test_domain.Variable,
            baml.time.Duration,
        > {
            subformula: root.formula.Implies<root.test_domain.Variable, baml.time.Duration> {
                left: root.formula.Thunk<root.test_domain.Variable> {
                    func: root.test_domain.Variable.Y,
                    negated: false,
                },
                right: root.formula.Eventually<root.test_domain.Variable, baml.time.Duration> {
                    subformula: root.formula.Thunk<root.test_domain.Variable> {
                        func: root.test_domain.Variable.X,
                        negated: false,
                    },
                    bound: null,
                },
            },
            bound: null,
        };
        let value = root.test_domain.evaluate_with_state(
            formula,
            root.test_domain.TestState {
                x: true,
                y: false,
                z: true,
            },
            unit_for_var,
        );
        let i = 1;
        while (i <= 1000) {
            let residual = expect_residual(value, i);
            assert.is_true(
                root.eval
                    .residual_size<
                        root.test_domain.Variable,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        root.formula.UnitState,
                    >(residual)
                    .depth
                    < 20,
            );
            value = root.test_domain.step_with_state(
                residual,
                root.test_domain.TestState {
                    x: i < 10,
                    y: true,
                    z: true,
                },
                root.test_domain.TestTime.from_millis(i),
                unit_for_var,
            );
            if let vf: root.eval.ValueFalse<
                root.test_domain.Variable,
                root.test_domain.TestTime,
                baml.time.Duration,
                root.formula.UnitState,
            > = value {
                let depth = root.test_domain
                    .violation_depth<
                        root.test_domain.Variable,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        root.formula.UnitState,
                    >(vf.violation);
                assert.is_true(depth <= 3);
                if let cont: DepthResidual = vf.continuation {
                    value = root.eval.ValueResidual { residual: cont };
                }
            }
            i += 1;
        }
    }

    // Grows in width rather than depth, hence the assert on the node count.
    test "always_vacuous_implication_residual_stays_bounded" {
        let formula: DepthFormula = root.formula.Always<
            root.test_domain.Variable,
            baml.time.Duration,
        > {
            subformula: root.formula.Implies<root.test_domain.Variable, baml.time.Duration> {
                left: root.formula.Thunk<root.test_domain.Variable> {
                    func: root.test_domain.Variable.Y,
                    negated: false,
                },
                right: root.formula.Next<root.test_domain.Variable, baml.time.Duration> {
                    subformula: root.formula.Thunk<root.test_domain.Variable> {
                        func: root.test_domain.Variable.X,
                        negated: false,
                    },
                },
            },
            bound: null,
        };
        let value = root.test_domain.evaluate_with_state(
            formula,
            root.test_domain.TestState {
                x: true,
                y: true,
                z: true,
            },
            unit_for_var,
        );
        let i = 1;
        while (i <= 2000) {
            let residual = expect_residual(value, i);
            let size = root.eval
                .residual_size<
                    root.test_domain.Variable,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    root.formula.UnitState,
                >(residual);
            assert.is_true(size.nodes <= 8);
            value = root.test_domain.step_with_state(
                residual,
                root.test_domain.TestState {
                    x: true,
                    y: false,
                    z: true,
                },
                root.test_domain.TestTime.from_millis(i),
                unit_for_var,
            );
            i += 1;
        }
    }

    test "always_next_residual_stays_bounded" {
        let eval_state = root.test_domain.TestState {
            x: true,
            y: true,
            z: true,
        };
        let formula: DepthFormula = root.formula.Always<
            root.test_domain.Variable,
            baml.time.Duration,
        > {
            subformula: root.formula.Next<root.test_domain.Variable, baml.time.Duration> {
                subformula: root.formula.Pure {
                    value: true,
                    pretty: "true",
                },
            },
            bound: null,
        };
        let value = root.test_domain.evaluate_with_state(formula, eval_state, unit_for_var);
        let i = 1;
        while (i <= 2000) {
            let residual = expect_residual(value, i);
            let depth = root.eval
                .residual_size<
                    root.test_domain.Variable,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    root.formula.UnitState,
                >(residual)
                .depth;
            assert.is_true(depth <= 4);
            value = root.test_domain.step_with_state(
                residual,
                eval_state,
                root.test_domain.TestTime.from_millis(i),
                unit_for_var,
            );
            i += 1;
        }
    }
}
