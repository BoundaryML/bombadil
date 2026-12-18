// Shared test domain, evaluation helpers, tree metrics, and property-test generators.

/// Zero-sized domain marker parameterizing tests by `State`.
class TestDomain<S extends root.formula.State> {
    implements root.formula.Domain {
        type Function = Variable;
        type Time = TestTime;
        type Duration = baml.time.Duration;
        type State = S;
    }
}

/// Three-boolean world state used in unit and property tests.
class TestState {
    x: bool,
    y: bool,
    z: bool,

    function default() -> Self throws never {
        TestState {
            x: false,
            y: false,
            z: false,
        }
    }
}

/// Propositional variables for `TestDomain`.
enum Variable {
    X,
    Y,
    Z,
}

/// Millisecond-resolution discrete timestamp implementing `Compare` and `Add<Duration>`.
class TestTime {
    millis: int,

    function zero() -> Self throws never {
        TestTime { millis: 0 }
    }

    function from_millis(millis: int) -> Self throws never {
        TestTime { millis: millis }
    }

    function from_secs(secs: int) -> Self throws never {
        TestTime {
            millis: secs * 1000,
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering throws never {
            self.millis.cmp(other.millis)
        }
    }

    implements baml.ops.Add<baml.time.Duration> {
        type Output = TestTime;

        function add(self, rhs: baml.time.Duration) -> TestTime throws never {
            let delta = rhs.to_milliseconds().to_int() catch (e) {
                baml.errors.InvalidArgument =>
                    baml.sys.panic(`TestTime duration overflow: ${e.message}`),
            };
            TestTime {
                millis: self.millis + delta,
            }
        }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `TestTime(${self.millis})`
        }
    }
}

/// Constant zero timestamp (`TestTime(0)`).
const ZERO_TIME: TestTime = TestTime { millis: 0 };

function eval_variable_thunk<S extends root.formula.State>(
    state: TestState,
    variable_to_state: (Variable) -> S throws never,
) -> root.eval.EvaluateThunk<Variable, baml.time.Duration, S, never> throws never {
    (variable: Variable, negated: bool) -> (root.formula.Formula<Variable, baml.time.Duration>, S) {
        let raw = match (variable) {
            Variable.X => state.x,
            Variable.Y => state.y,
            Variable.Z => state.z,
        };
        let value = if (negated) { !raw } else { raw };
        let formula: root.formula.Formula<Variable, baml.time.Duration> = root.formula.Pure {
            value: value,
            pretty: `${variable}=${value}`,
        };
        (formula, variable_to_state(variable))
    }
}

/// Evaluate `formula` at `TestTime(0)` against `state`, attaching per-variable snapshots.
function evaluate_with_state<S extends root.formula.State>(
    formula: root.formula.Formula<Variable, baml.time.Duration>,
    state: TestState,
    variable_to_state: (Variable) -> S throws never,
) -> root.eval.Value<Variable, TestTime, baml.time.Duration, S> throws never {
    let evaluator: root.eval.Evaluator<Variable, TestTime, baml.time.Duration, S, never> =
        root.eval.Evaluator.new(eval_variable_thunk<S>(state, variable_to_state));
    evaluator.evaluate(formula, ZERO_TIME)
}

/// Step `residual` at `time` against `state`, attaching per-variable snapshots.
function step_with_state<S extends root.formula.State>(
    residual: root.eval.Residual<Variable, TestTime, baml.time.Duration, S>,
    state: TestState,
    time: TestTime,
    variable_to_state: (Variable) -> S throws never,
) -> root.eval.Value<Variable, TestTime, baml.time.Duration, S> throws never {
    let evaluator: root.eval.Evaluator<Variable, TestTime, baml.time.Duration, S, never> =
        root.eval.Evaluator.new(eval_variable_thunk<S>(state, variable_to_state));
    evaluator.step(residual, time)
}

/// Check whether `formula` contains nested temporal operators (used by depth property tests).
function has_nested_unbounded_always<F, Dur>(root_formula: root.formula.Formula<F, Dur>) -> bool
    throws never
{
    let stack: (root.formula.Formula<F, Dur>, bool)[] = [(root_formula, false)];
    while let (let formula, let in_temporal) = stack.pop() {
        let nested = visit_temporal_nesting(formula, in_temporal, stack);
        if (nested) {
            return true;
        }
    }
    false
}

function visit_temporal_nesting<F, Dur>(
    formula: root.formula.Formula<F, Dur>,
    in_temporal: bool,
    stack: (root.formula.Formula<F, Dur>, bool)[],
) -> bool throws never {
    match (formula) {
        root.formula.Pure | root.formula.Thunk<F> => false,
        let a: root.formula.And<F, Dur> => {
            stack.push((a.left, in_temporal));
            stack.push((a.right, in_temporal));
            false
        },
        let o: root.formula.Or<F, Dur> => {
            stack.push((o.left, in_temporal));
            stack.push((o.right, in_temporal));
            false
        },
        let i: root.formula.Implies<F, Dur> => {
            stack.push((i.left, in_temporal));
            stack.push((i.right, in_temporal));
            false
        },
        let n: root.formula.Next<F, Dur> => {
            if (in_temporal) {
                return true;
            }
            stack.push((n.subformula, true));
            false
        },
        let ev: root.formula.Eventually<F, Dur> => {
            if (in_temporal) {
                return true;
            }
            stack.push((ev.subformula, true));
            false
        },
        let al: root.formula.Always<F, Dur> => {
            if (in_temporal) {
                return true;
            }
            stack.push((al.subformula, true));
            false
        },
    }
}

/// Compute maximum AST depth of a `Formula` iteratively.
function formula_depth<F, Dur>(root_formula: root.formula.Formula<F, Dur>) -> int throws never {
    let stack: (root.formula.Formula<F, Dur>, int)[] = [(root_formula, 1)];
    let depth_max = 0;
    while let (let formula, let depth) = stack.pop() {
        if (depth > depth_max) {
            depth_max = depth;
        }
        push_formula_children(formula, depth + 1, stack);
    }
    depth_max
}

function push_formula_children<F, Dur>(
    formula: root.formula.Formula<F, Dur>,
    next_depth: int,
    stack: (root.formula.Formula<F, Dur>, int)[],
) -> void throws never {
    match (formula) {
        root.formula.Pure | root.formula.Thunk<F> => {},
        let a: root.formula.And<F, Dur> => {
            stack.push((a.left, next_depth));
            stack.push((a.right, next_depth));
        },
        let o: root.formula.Or<F, Dur> => {
            stack.push((o.left, next_depth));
            stack.push((o.right, next_depth));
        },
        let i: root.formula.Implies<F, Dur> => {
            stack.push((i.left, next_depth));
            stack.push((i.right, next_depth));
        },
        let n: root.formula.Next<F, Dur> => {
            stack.push((n.subformula, next_depth));
        },
        let ev: root.formula.Eventually<F, Dur> => {
            stack.push((ev.subformula, next_depth));
        },
        let al: root.formula.Always<F, Dur> => {
            stack.push((al.subformula, next_depth));
        },
    }
}

/// Compute maximum AST depth of a `Violation` iteratively.
function violation_depth<F, T, Dur, S>(
    root_violation: root.violation.Violation<F, T, Dur, S>,
) -> int throws never {
    let stack: (root.violation.Violation<F, T, Dur, S>, int)[] = [(root_violation, 1)];
    let depth_max = 0;
    while let (let violation, let depth) = stack.pop() {
        if (depth > depth_max) {
            depth_max = depth;
        }
        push_violation_children(violation, depth + 1, stack);
    }
    depth_max
}

function push_violation_children<F, T, Dur, S>(
    violation: root.violation.Violation<F, T, Dur, S>,
    next_depth: int,
    stack: (root.violation.Violation<F, T, Dur, S>, int)[],
) -> void throws never {
    match (violation) {
        root.violation.False<T, S> | root.violation.Eventually<F, T, Dur> => {},
        let al: root.violation.Always<F, T, Dur, S> => {
            stack.push((al.violation, next_depth));
        },
        let a: root.violation.And<F, T, Dur, S> => {
            stack.push((a.left, next_depth));
            stack.push((a.right, next_depth));
        },
        let o: root.violation.Or<F, T, Dur, S> => {
            stack.push((o.left, next_depth));
            stack.push((o.right, next_depth));
        },
        let i: root.violation.Implies<F, T, Dur, S> => {
            stack.push((i.right, next_depth));
        },
    }
}

// --- Property-test generators ---

/// Generator picking `Variable.X` or `Variable.Y`.
function variable() -> hegel_test.Generator<Variable> throws baml.errors.InvalidArgument {
    hegel_test.sampled_from([Variable.X, Variable.Y])
}

/// Generator producing arbitrary `TestState { x, y, z }`.
function state() -> hegel_test.Generator<TestState> throws never {
    hegel_test
        .tuples3(
            hegel_test.booleans(),
            hegel_test.booleans(),
            hegel_test.booleans(),
        )
        .map((t) -> {
            let (let x, let y, let z) = t;
            TestState { x: x, y: y, z: z }
        })
}

/// Generator producing bounded-depth `Syntax<Variable, baml.time.Duration>` trees.
function syntax(
    max_depth: int = 4,
) -> hegel_test.Generator<root.syntax.Syntax<Variable, baml.time.Duration>> throws never {
    hegel_test.from_fn(
        (tc: hegel_test.TestCase) -> root.syntax.Syntax<Variable, baml.time.Duration> {
            draw_syntax(tc, max_depth)
        },
    )
}

function draw_syntax_leaf(
    tc: hegel_test.TestCase,
) -> root.syntax.Syntax<Variable, baml.time.Duration> throws never {
    if (tc.draw_int_choice(0, 1) == 0) {
        let value = tc.draw_int_choice(0, 1) == 1;
        root.syntax.Pure {
            value: value,
            pretty: `${value}`,
        }
    } else {
        let v = if (tc.draw_int_choice(0, 1) == 0) {
            Variable.X
        } else {
            Variable.Y
        };
        root.syntax.Thunk { func: v }
    }
}

function draw_optional_bound(tc: hegel_test.TestCase) -> baml.time.Duration? throws never {
    if (tc.draw_int_choice(0, 1) == 0) {
        null
    } else {
        baml.time.Duration.from_milliseconds(tc.draw_int_choice(1, 10))
    }
}

function draw_syntax(
    tc: hegel_test.TestCase,
    depth: int,
) -> root.syntax.Syntax<Variable, baml.time.Duration> throws never {
    if (depth <= 0 || tc.draw_int_choice(0, 1) == 0) {
        return draw_syntax_leaf(tc);
    }

    match (tc.draw_int_choice(0, 5)) {
        0 => root.syntax.Not {
            subformula: draw_syntax(tc, depth - 1),
        },
        1 => root.syntax.And {
            left: draw_syntax(tc, depth - 1),
            right: draw_syntax(tc, depth - 1),
        },
        2 => root.syntax.Or {
            left: draw_syntax(tc, depth - 1),
            right: draw_syntax(tc, depth - 1),
        },
        3 => root.syntax.Implies {
            left: draw_syntax(tc, depth - 1),
            right: draw_syntax(tc, depth - 1),
        },
        4 => root.syntax.Eventually {
            subformula: draw_syntax(tc, depth - 1),
            bound: draw_optional_bound(tc),
        },
        _ => root.syntax.Always {
            subformula: draw_syntax(tc, depth - 1),
            bound: draw_optional_bound(tc),
        },
    }
}
