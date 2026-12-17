// Core LTL domain traits and negation-normal-form (NNF) formulas.

/// Partial state tracked during LTL evaluation to explain violations.
interface State {
    function merge(self, other: Self) -> Self throws never;
    function is_empty(self) -> bool throws never;
    function default() -> Self throws never;
}

/// Trivial unit state carrying no diagnostic snapshot data (equivalent to Rust `()`).
class UnitState {
    function new() -> Self throws never {
        UnitState {}
    }

    implements State {
        function merge(self, other: Self) -> Self throws never {
            UnitState {}
        }

        function is_empty(self) -> bool throws never {
            true
        }

        function default() -> Self throws never {
            UnitState {}
        }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            "()"
        }
    }
}

/// Domain parameterizing an LTL formula, evaluator, and violations.
interface Domain {
    type Function;
    type Time extends baml.ops.Compare;
    type Duration;
    type State extends root.formula.State;
}

/// Pure boolean leaf with a human-readable condition description.
class Pure {
    value: bool,
    pretty: string,
}

/// Deferred host-language computation returning a subformula and partial state.
class Thunk<F> {
    func: F,
    negated: bool,
}

/// Logical conjunction `left ∧ right`.
class And<F, Dur> {
    left: Formula<F, Dur>,
    right: Formula<F, Dur>,
}

/// Logical disjunction `left ∨ right`.
class Or<F, Dur> {
    left: Formula<F, Dur>,
    right: Formula<F, Dur>,
}

/// Logical implication `left ⇒ right` (preserved in NNF for diagnostic clarity).
class Implies<F, Dur> {
    left: Formula<F, Dur>,
    right: Formula<F, Dur>,
}

/// Temporal next operator `X(subformula)`.
class Next<F, Dur> {
    subformula: Formula<F, Dur>,
}

/// Temporal always operator `G(subformula)` with optional duration bound.
class Always<F, Dur> {
    subformula: Formula<F, Dur>,
    bound: Dur?,
}

/// Temporal eventually operator `F(subformula)` with optional duration bound.
class Eventually<F, Dur> {
    subformula: Formula<F, Dur>,
    bound: Dur?,
}

/// A formula in negation normal form (NNF), up to thunks.
/// `Implies` is preserved for better violation error messages.
type Formula<F, Dur> = Pure
    | Thunk<F>
    | And<F, Dur>
    | Or<F, Dur>
    | Implies<F, Dur>
    | Next<F, Dur>
    | Always<F, Dur>
    | Eventually<F, Dur>;

/// Domain-indexed alias for `Formula<D.Function, D.Duration>`.
type DomainFormula<D extends Domain> = Formula<D.Function, D.Duration>;

/// Map all thunk functions in `formula` from `F` to `G`.
function map_function<F, G, Dur>(
    formula: Formula<F, Dur>,
    f: (F) -> G throws never,
) -> Formula<G, Dur> throws never {
    match (formula) {
        let p: Pure => Pure {
            value: p.value,
            pretty: p.pretty,
        },
        let t: Thunk<F> => Thunk {
            func: f(t.func),
            negated: t.negated,
        },
        let a: And<F, Dur> => And {
            left: map_function(a.left, f),
            right: map_function(a.right, f),
        },
        let o: Or<F, Dur> => Or {
            left: map_function(o.left, f),
            right: map_function(o.right, f),
        },
        let i: Implies<F, Dur> => Implies {
            left: map_function(i.left, f),
            right: map_function(i.right, f),
        },
        let n: Next<F, Dur> => Next {
            subformula: map_function(n.subformula, f),
        },
        let al: Always<F, Dur> => Always {
            subformula: map_function(al.subformula, f),
            bound: al.bound,
        },
        let ev: Eventually<F, Dur> => Eventually {
            subformula: map_function(ev.subformula, f),
            bound: ev.bound,
        },
    }
}

/// Map thunk functions between two domains sharing the same `Time`, `Duration`, and `State`.
function map_domain_function<
    D extends Domain,
    U extends Domain<Time = D.Time, Duration = D.Duration, State = D.State>,
>(
    formula: DomainFormula<D>,
    f: (D.Function) -> U.Function throws never,
) -> Formula<U.Function, U.Duration> throws never {
    map_function(formula, f)
}
