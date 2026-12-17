// LTL algebraic equivalence property tests (ported from `src/ltl_equivalences.rs`).

class EqDomain {
    implements root.formula.Domain {
        type Function = EqThunk;
        type Time = root.test_domain.TestTime;
        type Duration = baml.time.Duration;
        type State = root.formula.UnitState;
    }
}

class TraceState {
    x: bool,
    y: bool,
}

enum EqVariable {
    X,
    Y,
}

class ThunkAtomic {
    variable: EqVariable,
}

class ThunkSubformula {
    subformula: root.syntax.Syntax<EqThunk, baml.time.Duration>,
}

type EqThunk = ThunkAtomic | ThunkSubformula;

enum ValueEqMode {
    Strict,
    UpToViolations,
}

class TraceCursor {
    index: int,
}

function gen_trace_state() -> hegel_test.Generator<TraceState> throws never {
    hegel_test
        .tuples2(hegel_test.booleans(), hegel_test.booleans())
        .map((t) -> {
            let (let x, let y) = t;
            TraceState { x: x, y: y }
        })
}

function gen_trace() -> hegel_test.Generator<TraceState[]> throws baml.errors.InvalidArgument {
    hegel_test.lists(gen_trace_state(), 1, 10)
}

function gen_bound() -> hegel_test.Generator<baml.time.Duration?>
    throws baml.errors.InvalidArgument
{
    hegel_test.optional(
        hegel_test.integers(0, 10).map((ms) -> {
            baml.time.Duration.from_milliseconds(ms)
        }),
    )
}

function gen_eq_syntax(
    max_depth: int = 4,
) -> hegel_test.Generator<root.syntax.Syntax<EqThunk, baml.time.Duration>> throws never {
    hegel_test.from_fn(
        (tc: hegel_test.TestCase) -> root.syntax.Syntax<EqThunk, baml.time.Duration> {
            draw_eq_syntax(tc, max_depth)
        },
    )
}

function draw_eq_leaf(tc: hegel_test.TestCase) -> root.syntax.Syntax<EqThunk, baml.time.Duration>
    throws never
{
    if (tc.draw_int_choice(0, 1) == 0) {
        let value = tc.draw_int_choice(0, 1) == 1;
        root.syntax.Pure {
            value: value,
            pretty: `${value}`,
        }
    } else {
        let variable = if (tc.draw_int_choice(0, 1) == 0) {
            EqVariable.X
        } else {
            EqVariable.Y
        };
        root.syntax.Thunk {
            func: ThunkAtomic { variable: variable },
        }
    }
}

function draw_eq_bound(tc: hegel_test.TestCase) -> baml.time.Duration? throws never {
    if (tc.draw_int_choice(0, 1) == 0) {
        null
    } else {
        baml.time.Duration.from_milliseconds(tc.draw_int_choice(0, 10))
    }
}

function draw_eq_syntax(
    tc: hegel_test.TestCase,
    depth: int,
) -> root.syntax.Syntax<EqThunk, baml.time.Duration> throws never {
    if (depth <= 0 || tc.draw_int_choice(0, 1) == 0) {
        return draw_eq_leaf(tc);
    }

    match (tc.draw_int_choice(0, 7)) {
        0 => root.syntax.Thunk {
            func: ThunkSubformula {
                subformula: draw_eq_syntax(tc, depth - 1),
            },
        },
        1 => root.syntax.Not {
            subformula: draw_eq_syntax(tc, depth - 1),
        },
        2 => root.syntax.And {
            left: draw_eq_syntax(tc, depth - 1),
            right: draw_eq_syntax(tc, depth - 1),
        },
        3 => root.syntax.Or {
            left: draw_eq_syntax(tc, depth - 1),
            right: draw_eq_syntax(tc, depth - 1),
        },
        4 => root.syntax.Implies {
            left: draw_eq_syntax(tc, depth - 1),
            right: draw_eq_syntax(tc, depth - 1),
        },
        5 => root.syntax.Next {
            subformula: draw_eq_syntax(tc, depth - 1),
        },
        6 => root.syntax.Always {
            subformula: draw_eq_syntax(tc, depth - 1),
            bound: draw_eq_bound(tc),
        },
        _ => root.syntax.Eventually {
            subformula: draw_eq_syntax(tc, depth - 1),
            bound: draw_eq_bound(tc),
        },
    }
}

function assert_stop_defaults_eq(
    default_left: root.stop.DomainStopDefault<EqDomain>?,
    default_right: root.stop.DomainStopDefault<EqDomain>?,
    mode: ValueEqMode,
) -> void throws never {
    match (mode) {
        ValueEqMode.Strict => assert.equal(default_left, default_right),
        ValueEqMode.UpToViolations => match ((default_left, default_right)) {
            (let _l: null, let _r: null) => {},
            (
                let _l: root.stop.StopTrue<root.formula.UnitState>,
                let _r: root.stop.StopTrue<root.formula.UnitState>,
            ) => {},
            (
                let _l: root.stop.StopFalse<
                    EqThunk,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    root.formula.UnitState,
                >,
                let _r: root.stop.StopFalse<
                    EqThunk,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    root.formula.UnitState,
                >,
            ) => {},
            _ => baml.sys.panic(
                `stop defaults differ: ${string.from(default_left)} != ${string.from(default_right)}`,
            ),
        },
    }
}

function assert_values_eq(
    value_left: root.eval.DomainValue<EqDomain>,
    value_right: root.eval.DomainValue<EqDomain>,
    time: root.test_domain.TestTime,
    mode: ValueEqMode,
) -> void throws never {
    match ((value_left, value_right)) {
        (
            let _l: root.eval.ValueTrue<root.formula.UnitState>,
            let _r: root.eval.ValueTrue<root.formula.UnitState>,
        ) => {},
        (
            let l: root.eval.ValueFalse<
                EqThunk,
                root.test_domain.TestTime,
                baml.time.Duration,
                root.formula.UnitState,
            >,
            let r: root.eval.ValueFalse<
                EqThunk,
                root.test_domain.TestTime,
                baml.time.Duration,
                root.formula.UnitState,
            >,
        ) => {
            if (mode == ValueEqMode.Strict) {
                assert.equal(l.violation, r.violation);
            }
        },
        (
            let l: root.eval.ValueResidual<
                EqThunk,
                root.test_domain.TestTime,
                baml.time.Duration,
                root.formula.UnitState,
            >,
            let r: root.eval.ValueResidual<
                EqThunk,
                root.test_domain.TestTime,
                baml.time.Duration,
                root.formula.UnitState,
            >,
        ) => {
            let default_left = root.stop.stop_default_domain<EqDomain>(l.residual, time);
            let default_right = root.stop.stop_default_domain<EqDomain>(r.residual, time);
            assert_stop_defaults_eq(default_left, default_right, mode);
        },
        _ => baml.sys.panic(`values differ: ${value_left} != ${value_right}`),
    }
}

function next_residual(
    value: root.eval.DomainValue<EqDomain>,
) -> root.eval.DomainResidual<EqDomain>? throws never {
    match (value) {
        let vr: root.eval.ValueResidual<
            EqThunk,
            root.test_domain.TestTime,
            baml.time.Duration,
            root.formula.UnitState,
        > => vr.residual,
        let vf: root.eval.ValueFalse<
            EqThunk,
            root.test_domain.TestTime,
            baml.time.Duration,
            root.formula.UnitState,
        > => vf.continuation,
        root.eval.ValueTrue<root.formula.UnitState> => null,
    }
}

function eval_eq_thunk(
    thunk: EqThunk,
    negated: bool,
    trace: TraceState[],
    cursor: TraceCursor,
) -> (root.formula.DomainFormula<EqDomain>, root.formula.UnitState) throws never {
    match (thunk) {
        let atom: ThunkAtomic => {
            let st = trace[cursor.index];
            let raw = match (atom.variable) {
                EqVariable.X => st.x,
                EqVariable.Y => st.y,
            };
            let value = if (negated) { !raw } else { raw };
            let pure: root.formula.DomainFormula<EqDomain> = root.formula.Pure {
                value: value,
                pretty: `${value}`,
            };
            (pure, root.formula.UnitState.new())
        },
        let sub: ThunkSubformula => {
            let syn: root.syntax.DomainSyntax<EqDomain> = if (negated) {
                root.syntax.Not {
                    subformula: sub.subformula,
                }
            } else {
                sub.subformula
            };
            (
                root.syntax.nnf_domain<EqDomain>(syn),
                root.formula.UnitState.new(),
            )
        },
    }
}

function check_equivalence(
    formula_left: root.formula.DomainFormula<EqDomain>,
    formula_right: root.formula.DomainFormula<EqDomain>,
    trace: TraceState[],
    mode: ValueEqMode,
) -> void throws never {
    let cursor = TraceCursor { index: 0 };
    let evaluator: root.eval.Evaluator<
        EqThunk,
        root.test_domain.TestTime,
        baml.time.Duration,
        root.formula.UnitState,
        never,
    > = root.eval.Evaluator.new(
        (
            thunk: EqThunk,
            negated: bool,
        ) -> (root.formula.DomainFormula<EqDomain>, root.formula.UnitState) {
            eval_eq_thunk(thunk, negated, trace, cursor)
        },
    );

    let time = root.test_domain.ZERO_TIME;
    let value_left = evaluator.evaluate(formula_left, time);
    let value_right = evaluator.evaluate(formula_right, time);

    let step_idx = 1;
    while (step_idx < trace.length()) {
        cursor.index += 1;
        time = time + baml.time.Duration.from_milliseconds(1);

        let next_left = next_residual(value_left);
        let next_right = next_residual(value_right);
        if (next_left != null && next_right != null) {
            value_left = evaluator.step(next_left, time);
            value_right = evaluator.step(next_right, time);
        } else {
            break;
        }
        step_idx += 1;
    }

    assert_values_eq(value_left, value_right, time, mode);
}

// Properties organically sourced from: https://en.wikipedia.org/wiki/Linear_temporal_logic

testset "ltl_equivalences" {
    // Distributivity

    // X(φ ∨ ψ) ⇔ (X φ) ∨ (X ψ)
    test "next_disjunction_distributivity" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let psi = tc.draw(gen_eq_syntax());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Next {
                subformula: root.syntax.Or {
                    left: phi,
                    right: psi,
                },
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.Or {
                left: root.syntax.Next { subformula: phi },
                right: root.syntax.Next { subformula: psi },
            });
            check_equivalence(
                formula_left,
                formula_right,
                trace,
                ValueEqMode.UpToViolations,
            );
        });
    }

    // X(φ ∧ ψ) ⇔ (X φ) ∧ (X ψ)
    test "next_conjunction_distributivity" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let psi = tc.draw(gen_eq_syntax());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Next {
                subformula: root.syntax.And {
                    left: phi,
                    right: psi,
                },
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.And {
                left: root.syntax.Next { subformula: phi },
                right: root.syntax.Next { subformula: psi },
            });
            check_equivalence(
                formula_left,
                formula_right,
                trace,
                ValueEqMode.UpToViolations,
            );
        });
    }

    // F(φ ∨ ψ) ⇔ (F φ) ∨ (F ψ)
    test "eventually_disjunction_distributivity" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let psi = tc.draw(gen_eq_syntax());
            let bound = tc.draw(gen_bound());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Eventually {
                subformula: root.syntax.Or {
                    left: phi,
                    right: psi,
                },
                bound: bound,
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.Or {
                left: root.syntax.Eventually {
                    subformula: phi,
                    bound: bound,
                },
                right: root.syntax.Eventually {
                    subformula: psi,
                    bound: bound,
                },
            });
            check_equivalence(
                formula_left,
                formula_right,
                trace,
                ValueEqMode.UpToViolations,
            );
        });
    }

    // G(φ ∧ ψ) ⇔ (G φ) ∧ (G ψ)
    test "always_conjunction_distributivity" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let psi = tc.draw(gen_eq_syntax());
            let bound = tc.draw(gen_bound());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Always {
                subformula: root.syntax.And {
                    left: phi,
                    right: psi,
                },
                bound: bound,
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.And {
                left: root.syntax.Always {
                    subformula: phi,
                    bound: bound,
                },
                right: root.syntax.Always {
                    subformula: psi,
                    bound: bound,
                },
            });
            check_equivalence(
                formula_left,
                formula_right,
                trace,
                ValueEqMode.UpToViolations,
            );
        });
    }

    // Negation propagation

    // X(¬φ) ⇔ ¬X(φ)
    test "next_self_duality" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Next {
                subformula: root.syntax.Not { subformula: phi },
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.Not {
                subformula: root.syntax.Next { subformula: phi },
            });
            check_equivalence(formula_left, formula_right, trace, ValueEqMode.Strict);
        });
    }

    // G(¬φ) ⇔ ¬F(φ)
    test "always_eventually_duality" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Always {
                subformula: root.syntax.Not { subformula: phi },
                bound: null,
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.Not {
                subformula: root.syntax.Eventually {
                    subformula: phi,
                    bound: null,
                },
            });
            check_equivalence(formula_left, formula_right, trace, ValueEqMode.Strict);
        });
    }

    // F(φ) ⇔ F(F(φ))
    test "eventually_idempotency" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Eventually {
                subformula: phi,
                bound: null,
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.Eventually {
                subformula: root.syntax.Eventually {
                    subformula: phi,
                    bound: null,
                },
                bound: null,
            });
            check_equivalence(
                formula_left,
                formula_right,
                trace,
                ValueEqMode.UpToViolations,
            );
        });
    }

    // G(φ) ⇔ G(G(φ))
    test "always_idempotency" {
        hegel_test.hegel((tc) -> {
            let phi = tc.draw(gen_eq_syntax());
            let trace = tc.draw(gen_trace());

            let formula_left = root.syntax.nnf_domain<EqDomain>(root.syntax.Always {
                subformula: phi,
                bound: null,
            });
            let formula_right = root.syntax.nnf_domain<EqDomain>(root.syntax.Always {
                subformula: root.syntax.Always {
                    subformula: phi,
                    bound: null,
                },
                bound: null,
            });
            check_equivalence(
                formula_left,
                formula_right,
                trace,
                ValueEqMode.UpToViolations,
            );
        });
    }
}
