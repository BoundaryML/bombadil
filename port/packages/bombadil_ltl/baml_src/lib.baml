// Pure-BAML Linear Temporal Logic (LTL) engine for Antithesis Bombadil.
//
// Sub-namespaces:
// - `root.formula`     — Domain & State interfaces, NNF Formula AST, function mapping
// - `root.syntax`      — Syntactic LTL AST and NNF conversion
// - `root.violation`   — Structured violation trees and function mapping
// - `root.eval`        — Online LTL Evaluator, Residuals, Values, Leaning, ResidualSize
// - `root.stop`        — End-of-trace default settlement (`stop_default`)
// - `root.test_domain` — Shared test domain, helpers, and property-test generators

/// Re-export of the core domain-indexed type aliases at package root for convenience.
type DomainFormula<D extends root.formula.Domain> = root.formula.DomainFormula<D>;

type DomainSyntax<D extends root.formula.Domain> = root.syntax.DomainSyntax<D>;

type DomainViolation<D extends root.formula.Domain> = root.violation.DomainViolation<D>;

type DomainValue<D extends root.formula.Domain> = root.eval.DomainValue<D>;

type DomainResidual<D extends root.formula.Domain> = root.eval.DomainResidual<D>;

type DomainStopDefault<D extends root.formula.Domain> = root.stop.DomainStopDefault<D>;

type EvaluateThunk<F, Dur, S, E> = root.eval.EvaluateThunk<F, Dur, S, E>;
