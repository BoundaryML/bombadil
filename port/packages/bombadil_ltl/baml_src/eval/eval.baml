// Online LTL evaluator, residuals, and partial-state propagation.

/// Evaluation succeeded with truth-contributing partial `state`.
class ValueTrue<S> {
    state: S,
}

/// Evaluation found a `violation`, with an optional `continuation` residual to keep
/// collecting additional violations (for example under `Always`).
class ValueFalse<F, T, Dur, S> {
    violation: root.violation.Violation<F, T, Dur, S>,
    continuation: Residual<F, T, Dur, S>?,
}

/// Evaluation is not yet settled and produced a `residual` to step on future states.
class ValueResidual<F, T, Dur, S> {
    residual: Residual<F, T, Dur, S>,
}

/// Result of evaluating a formula or stepping a residual.
type Value<F, T, Dur, S> = ValueTrue<S> | ValueFalse<F, T, Dur, S> | ValueResidual<F, T, Dur, S>;

/// Domain-indexed alias for `Value<D.Function, D.Time, D.Duration, D.State>`.
type DomainValue<D extends root.formula.Domain> = Value<D.Function, D.Time, D.Duration, D.State>;

/// Default end-of-trace interpretation leans true (e.g. `Next`, `Always`).
class AssumeTrue {}

/// Default end-of-trace interpretation leans false with `violation` (e.g. `Eventually`).
class AssumeFalse<F, T, Dur, S> {
    violation: root.violation.Violation<F, T, Dur, S>,
}

/// Default end-of-trace leaning attached to a derived residual.
type Leaning<F, T, Dur, S> = AssumeTrue | AssumeFalse<F, T, Dur, S>;

/// Domain-indexed alias for `Leaning<D.Function, D.Time, D.Duration, D.State>`.
type DomainLeaning<D extends root.formula.Domain> = Leaning<
    D.Function,
    D.Time,
    D.Duration,
    D.State,
>;

/// Deferred single-step obligation from `Next`.
class DerivedOnce<F, T, Dur> {
    start: T,
    subformula: root.formula.Formula<F, Dur>,
}

/// Deferred ongoing obligation from `Always`.
class DerivedAlways<F, T, Dur> {
    start: T,
    end: T?,
    subformula: root.formula.Formula<F, Dur>,
}

/// Deferred liveness obligation from `Eventually`.
class DerivedEventually<F, T, Dur> {
    start: T,
    end: T?,
    subformula: root.formula.Formula<F, Dur>,
}

/// Temporal obligations deferred to the next evaluation step.
type Derived<F, T, Dur> = DerivedOnce<F, T, Dur>
    | DerivedAlways<F, T, Dur>
    | DerivedEventually<F, T, Dur>;

/// Domain-indexed alias for `Derived<D.Function, D.Time, D.Duration>`.
type DomainDerived<D extends root.formula.Domain> = Derived<D.Function, D.Time, D.Duration>;

/// Settled true residual preserving truth-contributing state.
class ResidualTrue<S> {
    state: S,
}

/// Settled false residual preserving its violation.
class ResidualFalse<F, T, Dur, S> {
    violation: root.violation.Violation<F, T, Dur, S>,
}

/// Residual carrying a derived temporal obligation and its end-of-trace leaning.
class ResidualDerived<F, T, Dur, S> {
    derived: Derived<F, T, Dur>,
    leaning: Leaning<F, T, Dur, S>,
}

/// Conjunctive residual `left ∧ right`.
class ResidualAnd<F, T, Dur, S> {
    left: Residual<F, T, Dur, S>,
    right: Residual<F, T, Dur, S>,
}

/// Disjunctive residual `left ∨ right`.
class ResidualOr<F, T, Dur, S> {
    left: Residual<F, T, Dur, S>,
    right: Residual<F, T, Dur, S>,
}

/// Implication residual `left ⇒ right` retaining the original `left_formula`.
class ResidualImplies<F, T, Dur, S> {
    left_formula: root.formula.Formula<F, Dur>,
    left: Residual<F, T, Dur, S>,
    right: Residual<F, T, Dur, S>,
}

/// Disjunction of pending sub-residuals for an `Eventually` obligation.
class ResidualOrEventually<F, T, Dur, S> {
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    pending: Residual<F, T, Dur, S>[],
}

/// Conjunction of pending sub-residuals for an `Always` obligation.
/// `onset` records when the first pending residual was created.
class ResidualAndAlways<F, T, Dur, S> {
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    onset: T,
    pending: Residual<F, T, Dur, S>[],
}

/// Unsettled residual formula carried between trace steps.
type Residual<F, T, Dur, S> = ResidualTrue<S>
    | ResidualFalse<F, T, Dur, S>
    | ResidualDerived<F, T, Dur, S>
    | ResidualAnd<F, T, Dur, S>
    | ResidualOr<F, T, Dur, S>
    | ResidualImplies<F, T, Dur, S>
    | ResidualOrEventually<F, T, Dur, S>
    | ResidualAndAlways<F, T, Dur, S>;

/// Domain-indexed alias for `Residual<D.Function, D.Time, D.Duration, D.State>`.
type DomainResidual<D extends root.formula.Domain> = Residual<
    D.Function,
    D.Time,
    D.Duration,
    D.State,
>;

/// Structural size metrics for a residual tree.
class ResidualSize {
    nodes: int,
    depth: int,

    function default() -> Self throws never {
        ResidualSize { nodes: 0, depth: 0 }
    }
}

/// Compute the node count and maximum depth of a residual tree iteratively.
function residual_size<F, T, Dur, S>(root_residual: Residual<F, T, Dur, S>) -> ResidualSize
    throws never
{
    let size = ResidualSize.default();
    let queue: (Residual<F, T, Dur, S>, int)[] = [(root_residual, 1)];

    while let (let residual, let depth) = queue.pop() {
        size.nodes += 1;
        if (depth > size.depth) {
            size.depth = depth;
        }
        push_residual_children(residual, depth + 1, queue);
    }

    size
}

function push_residual_children<F, T, Dur, S>(
    residual: Residual<F, T, Dur, S>,
    next_depth: int,
    queue: (Residual<F, T, Dur, S>, int)[],
) -> void throws never {
    match (residual) {
        ResidualTrue<S> | ResidualFalse<F, T, Dur, S> | ResidualDerived<F, T, Dur, S> => {},
        let a: ResidualAnd<F, T, Dur, S> => {
            queue.push((a.left, next_depth));
            queue.push((a.right, next_depth));
        },
        let o: ResidualOr<F, T, Dur, S> => {
            queue.push((o.left, next_depth));
            queue.push((o.right, next_depth));
        },
        let i: ResidualImplies<F, T, Dur, S> => {
            queue.push((i.left, next_depth));
            queue.push((i.right, next_depth));
        },
        let ev: ResidualOrEventually<F, T, Dur, S> => {
            for (let child in ev.pending) {
                queue.push((child, next_depth));
            }
        },
        let al: ResidualAndAlways<F, T, Dur, S> => {
            for (let child in al.pending) {
                queue.push((child, next_depth));
            }
        },
    }
}

/// Host-language callback evaluating a thunk `(function, negated)` into `(formula, state)`.
type EvaluateThunk<F, Dur, S, E> = (F, bool) -> (root.formula.Formula<F, Dur>, S) throws E;

/// Domain-indexed alias for `EvaluateThunk<D.Function, D.Duration, D.State, E>`.
type DomainEvaluateThunk<D extends root.formula.Domain, E> = EvaluateThunk<
    D.Function,
    D.Duration,
    D.State,
    E,
>;

/// Online LTL evaluator supporting `evaluate` (initial step) and `step` (subsequent steps).
class Evaluator<
    F,
    T extends baml.ops.Compare & baml.ops.Add<Dur, Output = T>,
    Dur,
    S extends root.formula.State,
    E,
> {
    evaluate_thunk: EvaluateThunk<F, Dur, S, E>,

    function new(evaluate_thunk: EvaluateThunk<F, Dur, S, E>) -> Self throws never {
        Evaluator {
            evaluate_thunk: evaluate_thunk,
        }
    }

    /// Evaluate an NNF formula at `time`.
    function evaluate(self, formula: root.formula.Formula<F, Dur>, time: T) -> Value<F, T, Dur, S>
        throws E
    {
        match (formula) {
            let p: root.formula.Pure => evaluate_pure<F, T, Dur, S>(p, time),
            let th: root.formula.Thunk<F> => {
                let (let subformula, let state) = (self.evaluate_thunk)(th.func, th.negated);
                let value = self.evaluate(subformula, time);
                attach_state(value, state)
            },
            let a: root.formula.And<F, Dur> => {
                let left = self.evaluate(a.left, time);
                let right = self.evaluate(a.right, time);
                evaluate_and(left, right)
            },
            let o: root.formula.Or<F, Dur> => {
                let left = self.evaluate(o.left, time);
                let right = self.evaluate(o.right, time);
                evaluate_or(left, right)
            },
            let i: root.formula.Implies<F, Dur> => {
                let left = self.evaluate(i.left, time);
                let right = self.evaluate(i.right, time);
                evaluate_implies(i.left, left, right)
            },
            let nx: root.formula.Next<F, Dur> => ValueResidual {
                residual: ResidualDerived {
                    derived: DerivedOnce {
                        start: time,
                        subformula: nx.subformula,
                    },
                    leaning: AssumeTrue {},
                },
            },
            let al: root.formula.Always<F, Dur> => {
                let end: T? = if let dur: Dur = al.bound {
                    time + dur
                } else {
                    null
                };
                self.evaluate_always(al.subformula, time, end, time)
            },
            let ev: root.formula.Eventually<F, Dur> => {
                let end: T? = if let dur: Dur = ev.bound {
                    time + dur
                } else {
                    null
                };
                self.evaluate_eventually(ev.subformula, time, end, time)
            },
        }
    }

    /// Advance a residual by one trace step at `time`.
    function step(self, residual: Residual<F, T, Dur, S>, time: T) -> Value<F, T, Dur, S> throws E {
        match (residual) {
            let rt: ResidualTrue<S> => ValueTrue { state: rt.state },
            let rf: ResidualFalse<F, T, Dur, S> => ValueFalse {
                violation: rf.violation,
                continuation: null,
            },
            let a: ResidualAnd<F, T, Dur, S> => {
                let left = self.step(a.left, time);
                let right = self.step(a.right, time);
                evaluate_and(left, right)
            },
            let o: ResidualOr<F, T, Dur, S> => {
                let left = self.step(o.left, time);
                let right = self.step(o.right, time);
                evaluate_or(left, right)
            },
            let i: ResidualImplies<F, T, Dur, S> => {
                let left = self.step(i.left, time);
                let right = self.step(i.right, time);
                evaluate_implies(i.left_formula, left, right)
            },
            let d: ResidualDerived<F, T, Dur, S> => self.step_derived(d.derived, time),
            let ev: ResidualOrEventually<F, T, Dur, S> => {
                let stepped = ev.pending.map((r) -> { self.step(r, time) });
                evaluate_or_eventually(ev.subformula, ev.start, ev.end, time, stepped)
            },
            let al: ResidualAndAlways<F, T, Dur, S> => {
                let stepped = al.pending.map((r) -> { self.step(r, time) });
                evaluate_and_always(al.subformula, al.start, al.end, al.onset, time, stepped)
            },
        }
    }

    function step_derived(self, derived: Derived<F, T, Dur>, time: T) -> Value<F, T, Dur, S>
        throws E
    {
        match (derived) {
            let once: DerivedOnce<F, T, Dur> => self.evaluate(once.subformula, time),
            let al: DerivedAlways<F, T, Dur> => {
                self.evaluate_always(al.subformula, al.start, al.end, time)
            },
            let ev: DerivedEventually<F, T, Dur> => {
                self.evaluate_eventually(ev.subformula, ev.start, ev.end, time)
            },
        }
    }

    function evaluate_always(
        self,
        subformula: root.formula.Formula<F, Dur>,
        start: T,
        end: T?,
        time: T,
    ) -> Value<F, T, Dur, S> throws E {
        if (is_expired(end, time)) {
            return ValueTrue { state: S.default() };
        }

        let residual: Residual<F, T, Dur, S> = ResidualDerived {
            derived: DerivedAlways {
                subformula: subformula,
                start: start,
                end: end,
            },
            leaning: AssumeTrue {},
        };

        match (self.evaluate(subformula, time)) {
            ValueTrue<S> => ValueResidual { residual: residual },
            let fl: ValueFalse<F, T, Dur, S> => {
                let continuation: Residual<F, T, Dur, S> = if let inner: Residual<
                    F,
                    T,
                    Dur,
                    S,
                > = fl.continuation {
                    ResidualAndAlways {
                        subformula: subformula,
                        start: start,
                        end: end,
                        onset: time,
                        pending: [inner, residual],
                    }
                } else {
                    residual
                };
                ValueFalse {
                    violation: root.violation.Always {
                        violation: fl.violation,
                        subformula: subformula,
                        start: start,
                        end: end,
                        time: time,
                    },
                    continuation: continuation,
                }
            },
            let vr: ValueResidual<F, T, Dur, S> => ValueResidual {
                residual: ResidualAndAlways {
                    subformula: subformula,
                    start: start,
                    end: end,
                    onset: time,
                    pending: [vr.residual, residual],
                },
            },
        }
    }

    function evaluate_eventually(
        self,
        subformula: root.formula.Formula<F, Dur>,
        start: T,
        end: T?,
        time: T,
    ) -> Value<F, T, Dur, S> throws E {
        if (is_expired(end, time)) {
            return ValueFalse {
                violation: root.violation.Eventually {
                    subformula: subformula,
                    reason: root.violation.TimedOut { time: time },
                },
                continuation: null,
            };
        }

        let residual: Residual<F, T, Dur, S> = ResidualDerived {
            derived: DerivedEventually {
                subformula: subformula,
                start: start,
                end: end,
            },
            leaning: AssumeFalse {
                violation: root.violation.Eventually {
                    subformula: subformula,
                    reason: root.violation.TestEnded {},
                },
            },
        };

        match (self.evaluate(subformula, time)) {
            let vt: ValueTrue<S> => vt,
            ValueFalse<F, T, Dur, S> => ValueResidual { residual: residual },
            let vr: ValueResidual<F, T, Dur, S> => ValueResidual {
                residual: ResidualOrEventually {
                    subformula: subformula,
                    start: start,
                    end: end,
                    pending: [vr.residual, residual],
                },
            },
        }
    }
}

// --- Pure combinators and residual maintenance ---

function evaluate_pure<F, T, Dur, S extends root.formula.State>(
    pure: root.formula.Pure,
    time: T,
) -> Value<F, T, Dur, S> throws never {
    if (pure.value) {
        ValueTrue { state: S.default() }
    } else {
        ValueFalse {
            violation: root.violation.False {
                time: time,
                condition: pure.pretty,
                state: S.default(),
            },
            continuation: null,
        }
    }
}

function combine_and<F, T, Dur, S>(
    left: Residual<F, T, Dur, S>,
    right: Residual<F, T, Dur, S>,
) -> Residual<F, T, Dur, S> throws never {
    ResidualAnd {
        left: left,
        right: right,
    }
}

function combine_or<F, T, Dur, S>(
    left: Residual<F, T, Dur, S>,
    right: Residual<F, T, Dur, S>,
) -> Residual<F, T, Dur, S> throws never {
    ResidualOr {
        left: left,
        right: right,
    }
}

function evaluate_and<F, T, Dur, S extends root.formula.State>(
    left: Value<F, T, Dur, S>,
    right: Value<F, T, Dur, S>,
) -> Value<F, T, Dur, S> throws never {
    match ((left, right)) {
        (let l: ValueTrue<S>, let r: ValueTrue<S>) => ValueTrue {
            state: l.state.merge(r.state),
        },
        (let l: ValueTrue<S>, let r: ValueResidual<F, T, Dur, S>) => ValueResidual {
            residual: combine_and(ResidualTrue { state: l.state }, r.residual),
        },
        (let l: ValueResidual<F, T, Dur, S>, let r: ValueTrue<S>) => ValueResidual {
            residual: combine_and(l.residual, ResidualTrue { state: r.state }),
        },
        (ValueTrue<S>, let r: ValueFalse<F, T, Dur, S>) => r,
        (let l: ValueFalse<F, T, Dur, S>, ValueTrue<S>) => l,
        (
            let l: ValueFalse<F, T, Dur, S>,
            let r: ValueFalse<F, T, Dur, S>,
        ) => ValueFalse {
            violation: root.violation.And {
                left: l.violation,
                right: r.violation,
            },
            continuation: combine_options(l.continuation, r.continuation, combine_and),
        },
        (
            let r: ValueResidual<F, T, Dur, S>,
            let f: ValueFalse<F, T, Dur, S>,
        ) => { combine_residual_and_false(r.residual, f) },
        (
            let f: ValueFalse<F, T, Dur, S>,
            let r: ValueResidual<F, T, Dur, S>,
        ) => { combine_residual_and_false(r.residual, f) },
        (
            let l: ValueResidual<F, T, Dur, S>,
            let r: ValueResidual<F, T, Dur, S>,
        ) => ValueResidual {
            residual: combine_and(l.residual, r.residual),
        },
    }
}

function combine_residual_and_false<F, T, Dur, S>(
    residual: Residual<F, T, Dur, S>,
    failed: ValueFalse<F, T, Dur, S>,
) -> Value<F, T, Dur, S> throws never {
    let continuation: Residual<F, T, Dur, S> = if let cont: Residual<
        F,
        T,
        Dur,
        S,
    > = failed.continuation {
        combine_and(residual, cont)
    } else {
        residual
    };
    ValueFalse {
        violation: failed.violation,
        continuation: continuation,
    }
}

function evaluate_or<F, T, Dur, S extends root.formula.State>(
    left: Value<F, T, Dur, S>,
    right: Value<F, T, Dur, S>,
) -> Value<F, T, Dur, S> throws never {
    match ((left, right)) {
        (
            let l: ValueFalse<F, T, Dur, S>,
            let r: ValueFalse<F, T, Dur, S>,
        ) => ValueFalse {
            violation: root.violation.Or {
                left: l.violation,
                right: r.violation,
            },
            continuation: combine_options(l.continuation, r.continuation, combine_or),
        },
        (let l: ValueTrue<S>, let r: ValueTrue<S>) => ValueTrue {
            state: l.state.merge(r.state),
        },
        (let l: ValueTrue<S>, _) => l,
        (_, let r: ValueTrue<S>) => r,
        (let l: ValueResidual<F, T, Dur, S>, ValueFalse<F, T, Dur, S>) => l,
        (ValueFalse<F, T, Dur, S>, let r: ValueResidual<F, T, Dur, S>) => r,
        (
            let l: ValueResidual<F, T, Dur, S>,
            let r: ValueResidual<F, T, Dur, S>,
        ) => ValueResidual {
            residual: combine_or(l.residual, r.residual),
        },
    }
}

function evaluate_implies<F, T, Dur, S extends root.formula.State>(
    left_formula: root.formula.Formula<F, Dur>,
    left: Value<F, T, Dur, S>,
    right: Value<F, T, Dur, S>,
) -> Value<F, T, Dur, S> throws never {
    match ((left, right)) {
        (ValueFalse<F, T, Dur, S>, _) => ValueTrue { state: S.default() },
        (let l: ValueTrue<S>, let r: ValueFalse<F, T, Dur, S>) => {
            let cont: Residual<F, T, Dur, S>? = if let c: Residual<F, T, Dur, S> = r.continuation {
                ResidualImplies<F, T, Dur, S> {
                    left_formula: left_formula,
                    left: ResidualTrue { state: l.state },
                    right: c,
                }
            } else {
                null
            };
            ValueFalse {
                violation: root.violation.Implies {
                    left: left_formula,
                    right: r.violation,
                    state: l.state,
                },
                continuation: cont,
            }
        },
        (let l: ValueTrue<S>, let r: ValueTrue<S>) => ValueTrue {
            state: l.state.merge(r.state),
        },
        (let l: ValueTrue<S>, let r: ValueResidual<F, T, Dur, S>) => ValueResidual {
            residual: ResidualImplies {
                left_formula: left_formula,
                left: ResidualTrue { state: l.state },
                right: r.residual,
            },
        },
        (ValueResidual<F, T, Dur, S>, let r: ValueTrue<S>) => r,
        (
            let l: ValueResidual<F, T, Dur, S>,
            let r: ValueFalse<F, T, Dur, S>,
        ) => ValueResidual {
            residual: ResidualImplies {
                left_formula: left_formula,
                left: l.residual,
                right: ResidualFalse {
                    violation: r.violation,
                },
            },
        },
        (
            let l: ValueResidual<F, T, Dur, S>,
            let r: ValueResidual<F, T, Dur, S>,
        ) => ValueResidual {
            residual: ResidualImplies {
                left_formula: left_formula,
                left: l.residual,
                right: r.residual,
            },
        },
    }
}

function is_own_always_derived<F, T, Dur, S>(
    residual: Residual<F, T, Dur, S>,
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
) -> bool throws never {
    if let d: ResidualDerived<F, T, Dur, S> = residual {
        if let al: DerivedAlways<F, T, Dur> = d.derived {
            return al.subformula == subformula && al.start == start && al.end == end;
        }
    }
    false
}

function is_own_eventually_derived<F, T, Dur, S>(
    residual: Residual<F, T, Dur, S>,
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
) -> bool throws never {
    if let d: ResidualDerived<F, T, Dur, S> = residual {
        if let ev: DerivedEventually<F, T, Dur> = d.derived {
            return ev.subformula == subformula && ev.start == start && ev.end == end;
        }
    }
    false
}

function unwrap_always_onset<F, T, Dur, S>(
    violation: root.violation.Violation<F, T, Dur, S>,
    fallback_time: T,
) -> (root.violation.Violation<F, T, Dur, S>, T) throws never {
    let current = violation;
    let violation_time = fallback_time;
    while let inner: root.violation.Always<F, T, Dur, S> = current {
        violation_time = inner.time;
        current = inner.violation;
    }
    (current, violation_time)
}

function is_expired<T extends baml.ops.Compare>(end: T?, time: T) -> bool throws never {
    if let deadline: T = end {
        deadline < time
    } else {
        false
    }
}

function append_pending_checking_derived<F, T, Dur, S>(
    items: Residual<F, T, Dur, S>[],
    out: Residual<F, T, Dur, S>[],
    check: (Residual<F, T, Dur, S>) -> bool throws never,
) -> bool throws never {
    let found_own = false;
    for (let child in items) {
        if (check(child)) {
            found_own = true;
        }
        out.push(child);
    }
    found_own
}

function splice_always_residual<F, T, Dur, S>(
    residual: Residual<F, T, Dur, S>,
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    out: Residual<F, T, Dur, S>[],
) -> bool throws never {
    // Flatten nested AndAlways for the exact same Always formula to prevent depth growth.
    if let inner: ResidualAndAlways<F, T, Dur, S> = residual {
        if (inner.subformula == subformula && inner.start == start && inner.end == end) {
            return append_pending_checking_derived<F, T, Dur, S>(inner.pending, out, (child) -> {
                is_own_always_derived<F, T, Dur, S>(child, subformula, start, end)
            });
        }
    }
    out.push(residual);
    is_own_always_derived<F, T, Dur, S>(residual, subformula, start, end)
}

function evaluate_and_always<F, T extends baml.ops.Compare, Dur, S extends root.formula.State>(
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    onset: T,
    time: T,
    pending: Value<F, T, Dur, S>[],
) -> Value<F, T, Dur, S> throws never {
    if (is_expired(end, time)) {
        return ValueTrue { state: S.default() };
    }

    let pending_updated: Residual<F, T, Dur, S>[] = [];
    let has_own_derived = false;
    let first_violation: (root.violation.Violation<F, T, Dur, S>, T)? = null;

    for (let value in pending) {
        match (value) {
            ValueTrue<S> => {},
            let vr: ValueResidual<F, T, Dur, S> => {
                let found = splice_always_residual<F, T, Dur, S>(
                    vr.residual,
                    subformula,
                    start,
                    end,
                    pending_updated,
                );
                has_own_derived = has_own_derived || found;
            },
            let fl: ValueFalse<F, T, Dur, S> => {
                if let cont: Residual<F, T, Dur, S> = fl.continuation {
                    pending_updated.push(cont);
                }
                first_violation =
                    first_violation ?? unwrap_always_onset<F, T, Dur, S>(fl.violation, time);
            },
        }
    }

    if (!has_own_derived) {
        pending_updated.push(ResidualDerived {
            derived: DerivedAlways {
                subformula: subformula,
                start: start,
                end: end,
            },
            leaning: AssumeTrue {},
        });
    }

    if let (let violation, let violation_time) = first_violation {
        return ValueFalse {
            violation: root.violation.Always {
                violation: violation,
                subformula: subformula,
                start: start,
                end: end,
                time: violation_time,
            },
            continuation: ResidualAndAlways {
                subformula: subformula,
                start: start,
                end: end,
                onset: onset,
                pending: pending_updated,
            },
        };
    }

    if (!pending_updated) {
        return ValueTrue { state: S.default() };
    }

    ValueResidual {
        residual: ResidualAndAlways {
            subformula: subformula,
            start: start,
            end: end,
            onset: onset,
            pending: pending_updated,
        },
    }
}

function splice_eventually_residual<F, T, Dur, S>(
    residual: Residual<F, T, Dur, S>,
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    out: Residual<F, T, Dur, S>[],
) -> bool throws never {
    // Flatten nested OrEventually for the exact same Eventually formula to prevent depth growth.
    if let inner: ResidualOrEventually<F, T, Dur, S> = residual {
        if (inner.subformula == subformula && inner.start == start && inner.end == end) {
            return append_pending_checking_derived<F, T, Dur, S>(inner.pending, out, (child) -> {
                is_own_eventually_derived<F, T, Dur, S>(child, subformula, start, end)
            });
        }
    }
    out.push(residual);
    is_own_eventually_derived<F, T, Dur, S>(residual, subformula, start, end)
}

function evaluate_or_eventually<F, T extends baml.ops.Compare, Dur, S extends root.formula.State>(
    subformula: root.formula.Formula<F, Dur>,
    start: T,
    end: T?,
    time: T,
    pending: Value<F, T, Dur, S>[],
) -> Value<F, T, Dur, S> throws never {
    if (is_expired(end, time)) {
        return ValueFalse {
            violation: root.violation.Eventually {
                subformula: subformula,
                reason: root.violation.TimedOut { time: time },
            },
            continuation: null,
        };
    }

    let pending_updated: Residual<F, T, Dur, S>[] = [];
    let witness_found: S? = null;
    let has_own_derived = false;

    for (let value in pending) {
        match (value) {
            let vt: ValueTrue<S> => {
                witness_found = if let prev: S = witness_found {
                    prev.merge(vt.state)
                } else {
                    vt.state
                };
            },
            let vr: ValueResidual<F, T, Dur, S> => {
                let found = splice_eventually_residual<F, T, Dur, S>(
                    vr.residual,
                    subformula,
                    start,
                    end,
                    pending_updated,
                );
                has_own_derived = has_own_derived || found;
            },
            // Not a witness; its continuation cannot become a witness at a later state.
            ValueFalse<F, T, Dur, S> => {},
        }
    }

    if let witness: S = witness_found {
        return ValueTrue { state: witness };
    }

    if (!has_own_derived) {
        pending_updated.push(ResidualDerived {
            derived: DerivedEventually {
                subformula: subformula,
                start: start,
                end: end,
            },
            leaning: AssumeFalse {
                violation: root.violation.Eventually {
                    subformula: subformula,
                    reason: root.violation.TestEnded {},
                },
            },
        });
    }

    if (!pending_updated) {
        return ValueFalse {
            violation: root.violation.Eventually {
                subformula: subformula,
                reason: root.violation.TestEnded {},
            },
            continuation: null,
        };
    }

    ValueResidual {
        residual: ResidualOrEventually {
            subformula: subformula,
            start: start,
            end: end,
            pending: pending_updated,
        },
    }
}

// --- Partial-state attachment (functional rebuild avoids reference aliasing) ---

function attach_state<F, T, Dur, S extends root.formula.State>(
    value: Value<F, T, Dur, S>,
    resolved: S,
) -> Value<F, T, Dur, S> throws never {
    if (resolved.is_empty()) {
        return value;
    }
    match (value) {
        let vt: ValueTrue<S> => ValueTrue {
            state: if (vt.state.is_empty()) {
                resolved
            } else {
                vt.state.merge(resolved)
            },
        },
        let vf: ValueFalse<F, T, Dur, S> => ValueFalse {
            violation: attach_to_violation(vf.violation, resolved),
            continuation: vf.continuation,
        },
        let vr: ValueResidual<F, T, Dur, S> => ValueResidual {
            residual: attach_to_residual(vr.residual, resolved),
        },
    }
}

function attach_to_violation<F, T, Dur, S extends root.formula.State>(
    violation: root.violation.Violation<F, T, Dur, S>,
    resolved: S,
) -> root.violation.Violation<F, T, Dur, S> throws never {
    match (violation) {
        let fl: root.violation.False<T, S> => root.violation.False {
            time: fl.time,
            condition: fl.condition,
            state: fl.state.merge(resolved),
        },
        let imp: root.violation.Implies<F, T, Dur, S> => root.violation.Implies {
            left: imp.left,
            right: attach_to_violation(imp.right, resolved),
            state: imp.state.merge(resolved),
        },
        let a: root.violation.And<F, T, Dur, S> => root.violation.And {
            left: attach_to_violation(a.left, resolved),
            right: attach_to_violation(a.right, resolved),
        },
        let o: root.violation.Or<F, T, Dur, S> => root.violation.Or {
            left: attach_to_violation(o.left, resolved),
            right: attach_to_violation(o.right, resolved),
        },
        let al: root.violation.Always<F, T, Dur, S> => root.violation.Always {
            violation: attach_to_violation(al.violation, resolved),
            subformula: al.subformula,
            start: al.start,
            end: al.end,
            time: al.time,
        },
        let ev: root.violation.Eventually<F, T, Dur> => ev,
    }
}

function attach_to_residual<F, T, Dur, S extends root.formula.State>(
    residual: Residual<F, T, Dur, S>,
    resolved: S,
) -> Residual<F, T, Dur, S> throws never {
    match (residual) {
        let rt: ResidualTrue<S> => ResidualTrue {
            state: rt.state.merge(resolved),
        },
        let rf: ResidualFalse<F, T, Dur, S> => ResidualFalse {
            violation: attach_to_violation(rf.violation, resolved),
        },
        let a: ResidualAnd<F, T, Dur, S> => ResidualAnd {
            left: attach_to_residual(a.left, resolved),
            right: attach_to_residual(a.right, resolved),
        },
        let o: ResidualOr<F, T, Dur, S> => ResidualOr {
            left: attach_to_residual(o.left, resolved),
            right: attach_to_residual(o.right, resolved),
        },
        let al: ResidualAndAlways<F, T, Dur, S> => ResidualAndAlways {
            subformula: al.subformula,
            start: al.start,
            end: al.end,
            onset: al.onset,
            pending: al.pending.map((child) -> { attach_to_residual(child, resolved) }),
        },
        let ev: ResidualOrEventually<F, T, Dur, S> => ResidualOrEventually {
            subformula: ev.subformula,
            start: ev.start,
            end: ev.end,
            pending: ev.pending.map((child) -> { attach_to_residual(child, resolved) }),
        },
        let i: ResidualImplies<F, T, Dur, S> => ResidualImplies {
            left_formula: i.left_formula,
            left: attach_to_residual(i.left, resolved),
            right: attach_to_residual(i.right, resolved),
        },
        let d: ResidualDerived<F, T, Dur, S> => d,
    }
}

function combine_options<T>(left: T?, right: T?, combine: (T, T) -> T throws never) -> T?
    throws never
{
    if let l: T = left {
        if let r: T = right {
            return combine(l, r);
        }
        return l;
    }
    right
}
