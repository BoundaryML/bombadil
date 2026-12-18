// End-of-trace default settlement for unsettled LTL residuals.

/// Settled true at end of trace, carrying truth-contributing partial state.
class StopTrue<S> {
    state: S,
}

/// Settled false at end of trace, carrying the violation.
class StopFalse<F, T, Dur, S> {
    violation: root.violation.Violation<F, T, Dur, S>,
}

/// Default interpretation of a residual when a trace stops.
type StopDefault<F, T, Dur, S> = StopTrue<S> | StopFalse<F, T, Dur, S>;

/// Domain-indexed alias for `StopDefault<D.Function, D.Time, D.Duration, D.State>`.
type DomainStopDefault<D extends root.formula.Domain> = StopDefault<
    D.Function,
    D.Time,
    D.Duration,
    D.State,
>;

/// Resolve an unsettled `residual` to its default truth value at end-of-trace `time`.
function stop_default<F, T, Dur, S extends root.formula.State>(
    residual: root.eval.Residual<F, T, Dur, S>,
    time: T,
) -> StopDefault<F, T, Dur, S>? throws never {
    match (residual) {
        let rt: root.eval.ResidualTrue<S> => StopTrue { state: rt.state },
        let rf: root.eval.ResidualFalse<F, T, Dur, S> => StopFalse<F, T, Dur, S> {
            violation: rf.violation,
        },
        let rd: root.eval.ResidualDerived<F, T, Dur, S> => match (rd.leaning) {
            let af: root.eval.AssumeFalse<F, T, Dur, S> => StopFalse<F, T, Dur, S> {
                violation: af.violation,
            },
            root.eval.AssumeTrue => StopTrue { state: S.default() },
        },
        let a: root.eval.ResidualAnd<F, T, Dur, S> => {
            let s1 = stop_default<F, T, Dur, S>(a.left, time) ?? return null;
            let s2 = stop_default<F, T, Dur, S>(a.right, time) ?? return null;
            stop_and_default<F, T, Dur, S>(s1, s2)
        },
        let o: root.eval.ResidualOr<F, T, Dur, S> => {
            let s1 = stop_default<F, T, Dur, S>(o.left, time) ?? return null;
            let s2 = stop_default<F, T, Dur, S>(o.right, time) ?? return null;
            stop_or_default<F, T, Dur, S>(s1, s2)
        },
        let i: root.eval.ResidualImplies<F, T, Dur, S> => {
            let s1 = stop_default<F, T, Dur, S>(i.left, time) ?? return null;
            let s2 = stop_default<F, T, Dur, S>(i.right, time) ?? return null;
            stop_implies_default<F, T, Dur, S>(i.left_formula, s1, s2)
        },
        let al: root.eval.ResidualAndAlways<F, T, Dur, S> => {
            let children =
                al.pending.filter_map((child) -> { stop_default<F, T, Dur, S>(child, time) });
            stop_and_always_default<F, T, Dur, S>(al.subformula, al.start, al.end, time, children)
        },
        let ev: root.eval.ResidualOrEventually<F, T, Dur, S> => {
            let children =
                ev.pending.filter_map((child) -> { stop_default<F, T, Dur, S>(child, time) });
            stop_or_eventually_default<F, T, Dur, S>(children)
        },
    }
}

/// Domain-indexed wrapper around `stop_default`.
function stop_default_domain<D extends root.formula.Domain>(
    residual: root.eval.DomainResidual<D>,
    time: D.Time,
) -> DomainStopDefault<D>? throws never {
    stop_default<D.Function, D.Time, D.Duration, D.State>(residual, time)
}

function stop_and_default<F, T, Dur, S extends root.formula.State>(
    left: StopDefault<F, T, Dur, S>,
    right: StopDefault<F, T, Dur, S>,
) -> StopDefault<F, T, Dur, S> throws never {
    match ((left, right)) {
        (let l: StopTrue<S>, let r: StopTrue<S>) => StopTrue {
            state: l.state.merge(r.state),
        },
        (StopTrue<S>, let r: StopFalse<F, T, Dur, S>) => r,
        (let l: StopFalse<F, T, Dur, S>, StopTrue<S>) => l,
        (
            let l: StopFalse<F, T, Dur, S>,
            let r: StopFalse<F, T, Dur, S>,
        ) => StopFalse {
            violation: root.violation.And {
                left: l.violation,
                right: r.violation,
            },
        },
    }
}

function stop_or_default<F, T, Dur, S extends root.formula.State>(
    left: StopDefault<F, T, Dur, S>,
    right: StopDefault<F, T, Dur, S>,
) -> StopDefault<F, T, Dur, S> throws never {
    match ((left, right)) {
        (let l: StopTrue<S>, let r: StopTrue<S>) => StopTrue {
            state: l.state.merge(r.state),
        },
        (let l: StopTrue<S>, _) => l,
        (_, let r: StopTrue<S>) => r,
        (
            let l: StopFalse<F, T, Dur, S>,
            let r: StopFalse<F, T, Dur, S>,
        ) => StopFalse {
            violation: root.violation.Or {
                left: l.violation,
                right: r.violation,
            },
        },
    }
}

function stop_implies_default<F, T, Dur, S extends root.formula.State>(
    left_formula: root.formula.Formula<F, Dur>,
    left: StopDefault<F, T, Dur, S>,
    right: StopDefault<F, T, Dur, S>,
) -> StopDefault<F, T, Dur, S> throws never {
    match ((left, right)) {
        (StopFalse<F, T, Dur, S>, _) => StopTrue { state: S.default() },
        (let l: StopTrue<S>, let r: StopFalse<F, T, Dur, S>) => StopFalse {
            violation: root.violation.Implies {
                left: left_formula,
                right: r.violation,
                state: l.state,
            },
        },
        (let l: StopTrue<S>, let r: StopTrue<S>) => StopTrue {
            state: l.state.merge(r.state),
        },
    }
}

function stop_and_always_default<F, T, Dur, S extends root.formula.State>(
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    time: T,
    children: StopDefault<F, T, Dur, S>[],
) -> StopDefault<F, T, Dur, S>? throws never {
    if (!children) {
        return null;
    }

    let merged_state = S.default();
    for (let child in children) {
        match (child) {
            let st: StopTrue<S> => {
                merged_state = merged_state.merge(st.state);
            },
            let sf: StopFalse<F, T, Dur, S> => {
                return StopFalse<F, T, Dur, S> {
                    violation: root.violation.Always {
                        violation: sf.violation,
                        subformula: subformula,
                        start: start,
                        end: end,
                        time: time,
                    },
                };
            },
        }
    }

    StopTrue {
        state: merged_state,
    }
}

function stop_or_eventually_default<F, T, Dur, S>(
    children: StopDefault<F, T, Dur, S>[],
) -> StopDefault<F, T, Dur, S>? throws never {
    let last_violation: root.violation.Violation<F, T, Dur, S>? = null;
    for (let child in children) {
        match (child) {
            let st: StopTrue<S> => {
                return st;
            },
            let sf: StopFalse<F, T, Dur, S> => {
                last_violation = sf.violation;
            },
        }
    }
    if let violation: root.violation.Violation<F, T, Dur, S> = last_violation {
        StopFalse<F, T, Dur, S> {
            violation: violation,
        }
    } else {
        null
    }
}
