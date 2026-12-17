// Structured LTL violation trees explaining why a formula failed.

/// An `Eventually` formula exceeded its time bound at `time`.
class TimedOut<T> {
    time: T,
}

/// An `Eventually` formula remained unsatisfied when the test ended.
class TestEnded {}

/// Reason an `Eventually` formula was violated.
type EventuallyViolation<T> = TimedOut<T> | TestEnded;

/// Leaf violation where a condition evaluated to `false` at `time`.
class False<T, S> {
    time: T,
    condition: string,
    state: S,
}

/// Violation of an `Eventually` temporal obligation.
class Eventually<F, T, Dur> {
    subformula: root.formula.Formula<F, Dur>,
    reason: EventuallyViolation<T>,
}

/// Violation of an `Always` temporal obligation starting at `start` (optionally until `end`).
class Always<F, T, Dur, S> {
    violation: Violation<F, T, Dur, S>,
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    time: T,
}

/// Both branches of an `And` formula were violated.
class And<F, T, Dur, S> {
    left: Violation<F, T, Dur, S>,
    right: Violation<F, T, Dur, S>,
}

/// Both branches of an `Or` formula were violated.
class Or<F, T, Dur, S> {
    left: Violation<F, T, Dur, S>,
    right: Violation<F, T, Dur, S>,
}

/// Implication violation: antecedent `left` held (with `state`), while consequent `right` failed.
class Implies<F, T, Dur, S> {
    left: root.formula.Formula<F, Dur>,
    right: Violation<F, T, Dur, S>,
    state: S,
}

/// Structured explanation of an LTL formula violation.
type Violation<F, T, Dur, S> = False<T, S>
    | Eventually<F, T, Dur>
    | Always<F, T, Dur, S>
    | And<F, T, Dur, S>
    | Or<F, T, Dur, S>
    | Implies<F, T, Dur, S>;

/// Domain-indexed alias for `Violation<D.Function, D.Time, D.Duration, D.State>`.
type DomainViolation<D extends root.formula.Domain> = Violation<
    D.Function,
    D.Time,
    D.Duration,
    D.State,
>;

/// Map all thunk functions embedded inside `violation` from `F` to `G`.
function map_function<F, G, T, Dur, S>(
    violation: Violation<F, T, Dur, S>,
    f: (F) -> G throws never,
) -> Violation<G, T, Dur, S> throws never {
    match (violation) {
        let fl: False<T, S> => False {
            time: fl.time,
            condition: fl.condition,
            state: fl.state,
        },
        let ev: Eventually<F, T, Dur> => Eventually {
            subformula: root.formula.map_function(ev.subformula, f),
            reason: ev.reason,
        },
        let al: Always<F, T, Dur, S> => Always {
            violation: map_function(al.violation, f),
            subformula: root.formula.map_function(al.subformula, f),
            start: al.start,
            end: al.end,
            time: al.time,
        },
        let a: And<F, T, Dur, S> => And {
            left: map_function(a.left, f),
            right: map_function(a.right, f),
        },
        let o: Or<F, T, Dur, S> => Or {
            left: map_function(o.left, f),
            right: map_function(o.right, f),
        },
        let i: Implies<F, T, Dur, S> => Implies {
            left: root.formula.map_function(i.left, f),
            right: map_function(i.right, f),
            state: i.state,
        },
    }
}

/// Map thunk functions in a violation between two domains sharing `Time`, `Duration`, and `State`.
function map_domain_function<
    D extends root.formula.Domain,
    U extends root.formula.Domain<Time = D.Time, Duration = D.Duration, State = D.State>,
>(
    violation: DomainViolation<D>,
    f: (D.Function) -> U.Function throws never,
) -> Violation<U.Function, U.Time, U.Duration, U.State> throws never {
    map_function(violation, f)
}
