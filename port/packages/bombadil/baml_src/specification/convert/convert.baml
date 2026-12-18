// Conversion between Bombadil LTL formulas/violations and `bombadil_schema` wire types.
// Port of `lib/bombadil/src/specification/convert.rs`.

/// Human-readable source label for a JS thunk function.
class PrettyFunction {
    name: string,

    function new(name: string) -> PrettyFunction throws never {
        PrettyFunction { name: name }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.name
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.name
        }
    }
}

/// Trait-style contract mirroring Rust `ToSchema<Output>`.
interface ToSchema<Output> {
    function to_schema(self) -> Output throws never;
}

/// Trait-style contract mirroring Rust `ToInternal<Output>`.
interface ToInternal<Output> {
    function to_internal(self) -> Output throws never;
}

type RuntimeFormula = bombadil_ltl.formula.Formula<
    root.specification.js.RuntimeFunction,
    baml.time.Duration,
>;

type PrettyFormula = bombadil_ltl.formula.Formula<PrettyFunction, baml.time.Duration>;

type RuntimeViolation = bombadil_ltl.violation.Violation<
    root.specification.js.RuntimeFunction,
    bombadil_schema.Time,
    baml.time.Duration,
    root.specification.domain.UniqueSnapshots,
>;

type PrettyViolation = bombadil_ltl.violation.Violation<
    PrettyFunction,
    bombadil_schema.Time,
    baml.time.Duration,
    root.specification.domain.UniqueSnapshots,
>;

/// Replaces each `RuntimeFunction` in `formula` with its `PrettyFunction` label.
function formula_with_pretty_functions(formula: RuntimeFormula) -> PrettyFormula throws never {
    bombadil_ltl.formula
        .map_function<root.specification.js.RuntimeFunction, PrettyFunction, baml.time.Duration>(
            formula,
            (f) -> { PrettyFunction { name: f.pretty } },
        )
}

/// Replaces each `RuntimeFunction` in `violation` with its `PrettyFunction` label.
function violation_with_pretty_functions(violation: RuntimeViolation) -> PrettyViolation
    throws never
{
    bombadil_ltl.violation
        .map_function<
            root.specification.js.RuntimeFunction,
            PrettyFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        >(violation, (f) -> { PrettyFunction { name: f.pretty } })
}

/// Converts a `PrettyFormula` into a `bombadil_schema.Formula`.
function formula_to_schema(formula: PrettyFormula) -> bombadil_schema.Formula throws never {
    match (formula) {
        let p: bombadil_ltl.formula.Pure => bombadil_schema.FormulaPure {
            value: p.value,
            pretty: p.pretty,
        },
        let t: bombadil_ltl.formula.Thunk<PrettyFunction> => bombadil_schema.FormulaThunk {
            function_name: t.func.name,
            negated: t.negated,
        },
        let a: bombadil_ltl.formula.And<PrettyFunction, baml.time.Duration> => bombadil_schema.FormulaAnd {
            left: formula_to_schema(a.left),
            right: formula_to_schema(a.right),
        },
        let o: bombadil_ltl.formula.Or<PrettyFunction, baml.time.Duration> => bombadil_schema.FormulaOr {
            left: formula_to_schema(o.left),
            right: formula_to_schema(o.right),
        },
        let i: bombadil_ltl.formula.Implies<PrettyFunction, baml.time.Duration> => bombadil_schema.FormulaImplies {
            left: formula_to_schema(i.left),
            right: formula_to_schema(i.right),
        },
        let n: bombadil_ltl.formula.Next<PrettyFunction, baml.time.Duration> => bombadil_schema.FormulaNext {
            formula: formula_to_schema(n.subformula),
        },
        let al: bombadil_ltl.formula.Always<PrettyFunction, baml.time.Duration> => bombadil_schema.FormulaAlways {
            formula: formula_to_schema(al.subformula),
            bound: al.bound,
        },
        let ev: bombadil_ltl.formula.Eventually<PrettyFunction, baml.time.Duration> => bombadil_schema.FormulaEventually {
            formula: formula_to_schema(ev.subformula),
            bound: ev.bound,
        },
    }
}

/// Converts an LTL `EventuallyViolation<Time>` into `bombadil_schema.EventuallyViolation`.
function eventually_violation_to_schema(
    ev: bombadil_ltl.violation.EventuallyViolation<bombadil_schema.Time>,
) -> bombadil_schema.EventuallyViolation throws never {
    match (ev) {
        let t: bombadil_ltl.violation.TimedOut<bombadil_schema.Time> =>
            bombadil_schema.EventuallyTimedOut { time: t.time },
        bombadil_ltl.violation.TestEnded => bombadil_schema.EventuallyTestEnded {},
    }
}

/// Converts a domain `Snapshot` into `bombadil_schema.Snapshot`.
function snapshot_to_schema(
    snapshot: root.specification.domain.Snapshot,
) -> bombadil_schema.Snapshot throws never {
    bombadil_schema.Snapshot {
        index: snapshot.index,
        name: snapshot.name,
        value: snapshot.value,
        time: snapshot.time,
        excluded: snapshot.excluded,
    }
}

/// Converts a `PrettyViolation` into a `bombadil_schema.Violation`.
function violation_to_schema(violation: PrettyViolation) -> bombadil_schema.Violation throws never {
    match (violation) {
        let f: bombadil_ltl.violation.False<
            bombadil_schema.Time,
            root.specification.domain.UniqueSnapshots,
        > => bombadil_schema.ViolationFalse {
            time: f.time,
            condition: f.condition,
            snapshots: f.state.values().map((s) -> { snapshot_to_schema(s) }),
        },
        let ev: bombadil_ltl.violation.Eventually<
            PrettyFunction,
            bombadil_schema.Time,
            baml.time.Duration,
        > => bombadil_schema.ViolationEventually {
            subformula: formula_to_schema(ev.subformula),
            reason: eventually_violation_to_schema(ev.reason),
        },
        let al: bombadil_ltl.violation.Always<
            PrettyFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > => bombadil_schema.ViolationAlways {
            violation: violation_to_schema(al.violation),
            subformula: formula_to_schema(al.subformula),
            start: al.start,
            end: al.end,
            time: al.time,
        },
        let a: bombadil_ltl.violation.And<
            PrettyFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > => bombadil_schema.ViolationAnd {
            left: violation_to_schema(a.left),
            right: violation_to_schema(a.right),
        },
        let o: bombadil_ltl.violation.Or<
            PrettyFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > => bombadil_schema.ViolationOr {
            left: violation_to_schema(o.left),
            right: violation_to_schema(o.right),
        },
        let i: bombadil_ltl.violation.Implies<
            PrettyFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > => bombadil_schema.ViolationImplies {
            left: formula_to_schema(i.left),
            right: violation_to_schema(i.right),
            antecedent_snapshots: i.state.values().map((s) -> { snapshot_to_schema(s) }),
        },
    }
}

/// Convenience shortcut: converts a `RuntimeFormula` directly to `bombadil_schema.Formula`.
function runtime_formula_to_schema(formula: RuntimeFormula) -> bombadil_schema.Formula
    throws never
{
    formula_to_schema(formula_with_pretty_functions(formula))
}

/// Convenience shortcut: converts a `RuntimeViolation` directly to `bombadil_schema.Violation`.
function runtime_violation_to_schema(violation: RuntimeViolation) -> bombadil_schema.Violation
    throws never
{
    violation_to_schema(violation_with_pretty_functions(violation))
}

testset "convert" {
    test "converts_formulas_and_violations_to_schema" {
        let t0 = bombadil_schema.Time.from_micros(0);
        let t5 = bombadil_schema.Time.from_micros(5000);
        let fn_a = root.specification.js.RuntimeFunction.new(1, "x > 0");
        let fn_b = root.specification.js.RuntimeFunction.new(2, "y === 1");
        let runtime_formula: RuntimeFormula = bombadil_ltl.formula.Always {
            subformula: bombadil_ltl.formula.Implies {
                left: bombadil_ltl.formula.Thunk {
                    func: fn_a,
                    negated: false,
                },
                right: bombadil_ltl.formula.Eventually {
                    subformula: bombadil_ltl.formula.Thunk {
                        func: fn_b,
                        negated: true,
                    },
                    bound: baml.time.Duration.from_milliseconds(5n),
                },
            },
            bound: null,
        };

        let schema_formula = runtime_formula_to_schema(runtime_formula);
        assert.equal(schema_formula, bombadil_schema.FormulaAlways {
            formula: bombadil_schema.FormulaImplies {
                left: bombadil_schema.FormulaThunk {
                    function_name: "x > 0",
                    negated: false,
                },
                right: bombadil_schema.FormulaEventually {
                    formula: bombadil_schema.FormulaThunk {
                        function_name: "y === 1",
                        negated: true,
                    },
                    bound: baml.time.Duration.from_milliseconds(5n),
                },
            },
            bound: null,
        });

        let snap = bombadil_schema.Snapshot {
            index: 0,
            name: "x",
            value: 10,
            time: t0,
            excluded: false,
        };
        let state = root.specification.domain.UniqueSnapshots.from_snapshots([snap]);
        let runtime_viol: RuntimeViolation = bombadil_ltl.violation.Implies<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > {
            left: bombadil_ltl.formula.Thunk {
                func: fn_a,
                negated: false,
            },
            right: bombadil_ltl.violation.Eventually<
                root.specification.js.RuntimeFunction,
                bombadil_schema.Time,
                baml.time.Duration,
            > {
                subformula: bombadil_ltl.formula.Thunk {
                    func: fn_b,
                    negated: false,
                },
                reason: bombadil_ltl.violation.TimedOut { time: t5 },
            },
            state: state,
        };
        let schema_viol = runtime_violation_to_schema(runtime_viol);
        assert.equal(schema_viol, bombadil_schema.ViolationImplies {
            left: bombadil_schema.FormulaThunk {
                function_name: "x > 0",
                negated: false,
            },
            right: bombadil_schema.ViolationEventually {
                subformula: bombadil_schema.FormulaThunk {
                    function_name: "y === 1",
                    negated: false,
                },
                reason: bombadil_schema.EventuallyTimedOut { time: t5 },
            },
            antecedent_snapshots: [snap],
        })
    }

    test "converts_all_formula_and_violation_variants" {
        let t0 = bombadil_schema.Time.from_micros(0);
        let t1 = bombadil_schema.Time.from_micros(1000);
        let empty = root.specification.domain.UniqueSnapshots.default();
        let pure_t: RuntimeFormula = bombadil_ltl.formula.Pure {
            value: true,
            pretty: "true",
        };
        let pure_f: RuntimeFormula = bombadil_ltl.formula.Pure {
            value: false,
            pretty: "false",
        };
        let combined: RuntimeFormula = bombadil_ltl.formula.And<
            root.specification.js.RuntimeFunction,
            baml.time.Duration,
        > {
            left: bombadil_ltl.formula.Or<
                root.specification.js.RuntimeFunction,
                baml.time.Duration,
            > {
                left: pure_t,
                right: pure_f,
            },
            right: bombadil_ltl.formula.Next<
                root.specification.js.RuntimeFunction,
                baml.time.Duration,
            > { subformula: pure_t },
        };
        let schema_combined = runtime_formula_to_schema(combined);
        assert.equal(schema_combined, bombadil_schema.FormulaAnd {
            left: bombadil_schema.FormulaOr {
                left: bombadil_schema.FormulaPure {
                    value: true,
                    pretty: "true",
                },
                right: bombadil_schema.FormulaPure {
                    value: false,
                    pretty: "false",
                },
            },
            right: bombadil_schema.FormulaNext {
                formula: bombadil_schema.FormulaPure {
                    value: true,
                    pretty: "true",
                },
            },
        });

        let vf: RuntimeViolation = bombadil_ltl.violation.False {
            time: t0,
            condition: "c",
            state: empty,
        };
        let vev: RuntimeViolation = bombadil_ltl.violation.Eventually<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
        > {
            subformula: pure_f,
            reason: bombadil_ltl.violation.TestEnded {},
        };
        let vand: RuntimeViolation = bombadil_ltl.violation.And<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > {
            left: vf,
            right: vev,
        };
        let vor: RuntimeViolation = bombadil_ltl.violation.Or<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > {
            left: vand,
            right: vf,
        };
        let valways: RuntimeViolation = bombadil_ltl.violation.Always<
            root.specification.js.RuntimeFunction,
            bombadil_schema.Time,
            baml.time.Duration,
            root.specification.domain.UniqueSnapshots,
        > {
            violation: vor,
            subformula: pure_f,
            start: t0,
            end: t1,
            time: t1,
        };
        let schema_always = runtime_violation_to_schema(valways);
        assert.is_true(schema_always is bombadil_schema.ViolationAlways);
        assert.equal(
            eventually_violation_to_schema(bombadil_ltl.violation.TestEnded {}),
            bombadil_schema.EventuallyTestEnded {},
        )
    }
}
