// Syntactic LTL formulas and negation-normal-form (NNF) conversion.

/// Pure boolean leaf in syntactic form.
class Pure {
    value: bool,
    pretty: string,
}

/// Deferred host-language computation in syntactic form.
class Thunk<F> {
    func: F,
}

/// Logical negation `¬subformula`.
class Not<F, Dur> {
    subformula: Syntax<F, Dur>,
}

/// Logical conjunction `left ∧ right`.
class And<F, Dur> {
    left: Syntax<F, Dur>,
    right: Syntax<F, Dur>,
}

/// Logical disjunction `left ∨ right`.
class Or<F, Dur> {
    left: Syntax<F, Dur>,
    right: Syntax<F, Dur>,
}

/// Logical implication `left ⇒ right`.
class Implies<F, Dur> {
    left: Syntax<F, Dur>,
    right: Syntax<F, Dur>,
}

/// Temporal next `X(subformula)`.
class Next<F, Dur> {
    subformula: Syntax<F, Dur>,
}

/// Temporal always `G(subformula)` with optional duration bound.
class Always<F, Dur> {
    subformula: Syntax<F, Dur>,
    bound: Dur?,
}

/// Temporal eventually `F(subformula)` with optional duration bound.
class Eventually<F, Dur> {
    subformula: Syntax<F, Dur>,
    bound: Dur?,
}

/// A formula in its syntactic form (may contain arbitrary `Not` nodes).
type Syntax<F, Dur> = Pure
    | Thunk<F>
    | Not<F, Dur>
    | And<F, Dur>
    | Or<F, Dur>
    | Implies<F, Dur>
    | Next<F, Dur>
    | Always<F, Dur>
    | Eventually<F, Dur>;

/// Domain-indexed alias for `Syntax<D.Function, D.Duration>`.
type DomainSyntax<D extends root.formula.Domain> = Syntax<D.Function, D.Duration>;

/// Convert a syntactic formula into negation normal form (NNF), preserving positive `Implies`.
function nnf<F, Dur>(syntax: Syntax<F, Dur>) -> root.formula.Formula<F, Dur> throws never {
    nnf_go(syntax, false)
}

/// Convert a domain-indexed syntactic formula into negation normal form (NNF).
function nnf_domain<D extends root.formula.Domain>(
    syntax: DomainSyntax<D>,
) -> root.formula.DomainFormula<D> throws never {
    nnf<D.Function, D.Duration>(syntax)
}

function nnf_go<F, Dur>(node: Syntax<F, Dur>, negated: bool) -> root.formula.Formula<F, Dur>
    throws never
{
    match (node) {
        let p: Pure => root.formula.Pure {
            value: if (negated) { !p.value } else { p.value },
            pretty: p.pretty,
        },
        let t: Thunk<F> => root.formula.Thunk {
            func: t.func,
            negated: negated,
        },
        let n: Not<F, Dur> => nnf_go(n.subformula, !negated),
        let a: And<F, Dur> => nnf_and(a.left, a.right, negated),
        let o: Or<F, Dur> => nnf_or(o.left, o.right, negated),
        let i: Implies<F, Dur> => nnf_implies(i.left, i.right, negated),
        let nx: Next<F, Dur> => root.formula.Next {
            subformula: nnf_go(nx.subformula, negated),
        },
        let al: Always<F, Dur> => nnf_always(al.subformula, al.bound, negated),
        let ev: Eventually<F, Dur> => nnf_eventually(ev.subformula, ev.bound, negated),
    }
}

function nnf_and<F, Dur>(
    left: Syntax<F, Dur>,
    right: Syntax<F, Dur>,
    negated: bool,
) -> root.formula.Formula<F, Dur> throws never {
    let l = nnf_go(left, negated);
    let r = nnf_go(right, negated);
    if (negated) {
        // ¬(l ∧ r) ⇔ (¬l ∨ ¬r)
        root.formula.Or { left: l, right: r }
    } else {
        root.formula.And { left: l, right: r }
    }
}

function nnf_or<F, Dur>(
    left: Syntax<F, Dur>,
    right: Syntax<F, Dur>,
    negated: bool,
) -> root.formula.Formula<F, Dur> throws never {
    let l = nnf_go(left, negated);
    let r = nnf_go(right, negated);
    if (negated) {
        // ¬(l ∨ r) ⇔ (¬l ∧ ¬r)
        root.formula.And { left: l, right: r }
    } else {
        root.formula.Or { left: l, right: r }
    }
}

function nnf_implies<F, Dur>(
    left: Syntax<F, Dur>,
    right: Syntax<F, Dur>,
    negated: bool,
) -> root.formula.Formula<F, Dur> throws never {
    if (negated) {
        // ¬(l ⇒ r) ⇔ ¬(¬l ∨ r) ⇔ l ∧ ¬r
        root.formula.And {
            left: nnf_go(left, false),
            right: nnf_go(right, true),
        }
    } else {
        root.formula.Implies {
            left: nnf_go(left, false),
            right: nnf_go(right, false),
        }
    }
}

function nnf_always<F, Dur>(
    sub: Syntax<F, Dur>,
    bound: Dur?,
    negated: bool,
) -> root.formula.Formula<F, Dur> throws never {
    let inner = nnf_go(sub, negated);
    if (negated) {
        root.formula.Eventually {
            subformula: inner,
            bound: bound,
        }
    } else {
        root.formula.Always {
            subformula: inner,
            bound: bound,
        }
    }
}

function nnf_eventually<F, Dur>(
    sub: Syntax<F, Dur>,
    bound: Dur?,
    negated: bool,
) -> root.formula.Formula<F, Dur> throws never {
    let inner = nnf_go(sub, negated);
    if (negated) {
        root.formula.Always {
            subformula: inner,
            bound: bound,
        }
    } else {
        root.formula.Eventually {
            subformula: inner,
            bound: bound,
        }
    }
}
