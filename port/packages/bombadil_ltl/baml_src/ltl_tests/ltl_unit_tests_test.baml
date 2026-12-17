// Comprehensive unit tests covering every public type, function, edge case, and error path
// across `formula`, `syntax`, `violation`, `eval`, `stop`, and `test_domain`.

/// Small string-set state used for unit testing state merging & attachment.
class TagState {
    tags: map<string, bool>,

    function of(tag: string) -> Self throws never {
        let m: map<string, bool> = {};
        m.set(tag, true);
        TagState { tags: m }
    }

    function has(self, tag: string) -> bool throws never {
        self.tags.has(tag)
    }

    function count(self) -> int throws never {
        self.tags.length()
    }

    implements root.formula.State {
        function merge(self, other: Self) -> Self throws never {
            TagState {
                tags: { ...self.tags, ...other.tags },
            }
        }

        function is_empty(self) -> bool throws never {
            self.tags.length() == 0
        }

        function default() -> Self throws never {
            TagState { tags: {} }
        }
    }
}

class StrDomain {
    implements root.formula.Domain {
        type Function = string;
        type Time = root.test_domain.TestTime;
        type Duration = baml.time.Duration;
        type State = TagState;
    }
}

class IntDomain {
    implements root.formula.Domain {
        type Function = int;
        type Time = root.test_domain.TestTime;
        type Duration = baml.time.Duration;
        type State = TagState;
    }
}

class EvalErr {
    code: int,
    detail: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `EvalErr(${self.code}): ${self.detail}`
        }
    }
}

type StrFormula = root.formula.Formula<string, baml.time.Duration>;

type StrSyntax = root.syntax.Syntax<string, baml.time.Duration>;

type StrViolation = root.violation.Violation<
    string,
    root.test_domain.TestTime,
    baml.time.Duration,
    TagState,
>;

type StrValue = root.eval.Value<string, root.test_domain.TestTime, baml.time.Duration, TagState>;

type StrResidual = root.eval.Residual<
    string,
    root.test_domain.TestTime,
    baml.time.Duration,
    TagState,
>;

type StrStop = root.stop.StopDefault<
    string,
    root.test_domain.TestTime,
    baml.time.Duration,
    TagState,
>;

function f_pure(value: bool, pretty: string = "") -> StrFormula throws never {
    root.formula.Pure {
        value: value,
        pretty: if (pretty) { pretty } else { `${value}` },
    }
}

function f_thunk(name: string, negated: bool = false) -> StrFormula throws never {
    root.formula.Thunk<string> {
        func: name,
        negated: negated,
    }
}

function f_and(l: StrFormula, r: StrFormula) -> StrFormula throws never {
    root.formula.And<string, baml.time.Duration> { left: l, right: r }
}

function f_or(l: StrFormula, r: StrFormula) -> StrFormula throws never {
    root.formula.Or<string, baml.time.Duration> { left: l, right: r }
}

function f_implies(l: StrFormula, r: StrFormula) -> StrFormula throws never {
    root.formula.Implies<string, baml.time.Duration> { left: l, right: r }
}

function f_next(sub: StrFormula) -> StrFormula throws never {
    root.formula.Next<string, baml.time.Duration> { subformula: sub }
}

function f_always(sub: StrFormula, bound: baml.time.Duration? = null) -> StrFormula throws never {
    root.formula.Always<string, baml.time.Duration> {
        subformula: sub,
        bound: bound,
    }
}

function f_eventually(sub: StrFormula, bound: baml.time.Duration? = null) -> StrFormula
    throws never
{
    root.formula.Eventually<string, baml.time.Duration> {
        subformula: sub,
        bound: bound,
    }
}

function make_map_evaluator(
    truths: map<string, bool>,
) -> root.eval.Evaluator<string, root.test_domain.TestTime, baml.time.Duration, TagState, never>
    throws never
{
    let thunk_fn: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, never> = (
        name: string,
        negated: bool,
    ) -> (StrFormula, TagState) {
        let raw = truths.get(name) ?? false;
        let value = if (negated) { !raw } else { raw };
        (
            f_pure(value, pretty = `${name}=${value}`),
            TagState.of(name),
        )
    };
    root.eval.Evaluator.new(thunk_fn)
}

function make_vfalse(cond: string, tag: string = "") -> StrViolation throws never {
    root.violation.False<root.test_domain.TestTime, TagState> {
        time: root.test_domain.ZERO_TIME,
        condition: cond,
        state: if (tag) {
            TagState.of(tag)
        } else {
            TagState { tags: {} }
        },
    }
}

function make_rtrue(tag: string) -> StrResidual throws never {
    root.eval.ResidualTrue<TagState> {
        state: TagState.of(tag),
    }
}

function make_rfalse(cond: string, tag: string = "") -> StrResidual throws never {
    root.eval.ResidualFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
        violation: make_vfalse(cond, tag = tag),
    }
}

function make_empty_always_residual() -> StrResidual throws never {
    root.eval.ResidualAndAlways<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
        subformula: f_pure(true),
        start: root.test_domain.ZERO_TIME,
        end: null,
        onset: root.test_domain.ZERO_TIME,
        pending: [],
    }
}

function ms(n: int) -> baml.time.Duration throws never {
    baml.time.Duration.from_milliseconds(n)
}

function tms(n: int) -> root.test_domain.TestTime throws never {
    root.test_domain.TestTime.from_millis(n)
}

// =============================================================================
// 1. formula unit tests
// =============================================================================

testset "formula_unit_tests" {
    test "unit_state_merge_empty_default_to_string" {
        let u1 = root.formula.UnitState.new();
        let u2 = root.formula.UnitState.default();
        assert.is_true(u1.is_empty());
        assert.is_true(u2.is_empty());
        let merged = u1.merge(u2);
        assert.is_true(merged.is_empty());
        assert.equal(`${merged}`, "()");
        assert.equal(u1, merged)
    }

    test "map_function_pure_and_thunk_preserves_negation" {
        let p: StrFormula = f_pure(false, pretty = "boom");
        let mapped_p =
            root.formula.map_function<string, int, baml.time.Duration>(p, (s) -> { s.length() });
        assert.equal(mapped_p, root.formula.Pure {
            value: false,
            pretty: "boom",
        });

        let th = f_thunk("hello", negated = true);
        let mapped_th =
            root.formula.map_function<string, int, baml.time.Duration>(th, (s) -> { s.length() });
        assert.equal(mapped_th, root.formula.Thunk<int> {
            func: 5,
            negated: true,
        })
    }

    test "map_function_boolean_connectives" {
        let formula = f_implies(
            f_and(f_thunk("a"), f_thunk("bb", negated = true)),
            f_or(f_thunk("ccc"), f_pure(true)),
        );
        let mapped = root.formula.map_function<string, int, baml.time.Duration>(formula, (s) -> {
            s.length()
        });
        let expected: root.formula.Formula<int, baml.time.Duration> = root.formula.Implies<
            int,
            baml.time.Duration,
        > {
            left: root.formula.And<int, baml.time.Duration> {
                left: root.formula.Thunk<int> {
                    func: 1,
                    negated: false,
                },
                right: root.formula.Thunk<int> {
                    func: 2,
                    negated: true,
                },
            },
            right: root.formula.Or<int, baml.time.Duration> {
                left: root.formula.Thunk<int> {
                    func: 3,
                    negated: false,
                },
                right: root.formula.Pure {
                    value: true,
                    pretty: "true",
                },
            },
        };
        assert.equal(mapped, expected)
    }

    test "map_function_temporal_operators" {
        let formula = f_always(
            f_eventually(f_next(f_thunk("xyz")), bound = ms(25)),
            bound = ms(100),
        );
        let mapped = root.formula.map_function<string, int, baml.time.Duration>(formula, (s) -> {
            s.length()
        });
        let expected: root.formula.Formula<int, baml.time.Duration> = root.formula.Always<
            int,
            baml.time.Duration,
        > {
            subformula: root.formula.Eventually<int, baml.time.Duration> {
                subformula: root.formula.Next<int, baml.time.Duration> {
                    subformula: root.formula.Thunk<int> {
                        func: 3,
                        negated: false,
                    },
                },
                bound: ms(25),
            },
            bound: ms(100),
        };
        assert.equal(mapped, expected)
    }

    test "map_domain_function_between_two_domains" {
        let formula: root.DomainFormula<StrDomain> = f_and(
            f_thunk("alpha"),
            f_always(f_thunk("beta", negated = true), bound = ms(5)),
        );
        let mapped: root.DomainFormula<IntDomain> =
            root.formula.map_domain_function<StrDomain, IntDomain>(formula, (s) -> { s.length() });
        let expected: root.DomainFormula<IntDomain> = root.formula.And<int, baml.time.Duration> {
            left: root.formula.Thunk<int> {
                func: 5,
                negated: false,
            },
            right: root.formula.Always<int, baml.time.Duration> {
                subformula: root.formula.Thunk<int> {
                    func: 4,
                    negated: true,
                },
                bound: ms(5),
            },
        };
        assert.equal(mapped, expected)
    }

    test "map_function_preserves_unbounded_none" {
        let f1 = f_always(f_thunk("k"));
        let f2 = f_eventually(f_thunk("kk"));
        let m1 =
            root.formula.map_function<string, int, baml.time.Duration>(f1, (s) -> { s.length() });
        let m2 =
            root.formula.map_function<string, int, baml.time.Duration>(f2, (s) -> { s.length() });
        assert.equal(m1, root.formula.Always<int, baml.time.Duration> {
            subformula: root.formula.Thunk<int> {
                func: 1,
                negated: false,
            },
            bound: null,
        });
        assert.equal(m2, root.formula.Eventually<int, baml.time.Duration> {
            subformula: root.formula.Thunk<int> {
                func: 2,
                negated: false,
            },
            bound: null,
        })
    }
}

// =============================================================================
// 2. syntax unit tests
// =============================================================================

testset "syntax_unit_tests" {
    test "nnf_pure_positive_and_negated" {
        let pos: StrSyntax = root.syntax.Pure {
            value: true,
            pretty: "ok",
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(pos),
            root.formula.Pure {
                value: true,
                pretty: "ok",
            },
        );
        let neg: StrSyntax = root.syntax.Not<string, baml.time.Duration> { subformula: pos };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg),
            root.formula.Pure {
                value: false,
                pretty: "ok",
            },
        )
    }

    test "nnf_thunk_positive_and_negated" {
        let th: StrSyntax = root.syntax.Thunk<string> { func: "p" };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(th),
            f_thunk("p"),
        );
        let neg: StrSyntax = root.syntax.Not<string, baml.time.Duration> { subformula: th };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg),
            f_thunk("p", negated = true),
        )
    }

    test "nnf_double_negation_cancels" {
        let syn: StrSyntax = root.syntax.Not<string, baml.time.Duration> {
            subformula: root.syntax.Not<string, baml.time.Duration> {
                subformula: root.syntax.Thunk<string> { func: "p" },
            },
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(syn),
            f_thunk("p"),
        )
    }

    test "nnf_triple_negation_preserves_polarity" {
        let syn: StrSyntax = root.syntax.Not<string, baml.time.Duration> {
            subformula: root.syntax.Not<string, baml.time.Duration> {
                subformula: root.syntax.Not<string, baml.time.Duration> {
                    subformula: root.syntax.Thunk<string> { func: "p" },
                },
            },
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(syn),
            f_thunk("p", negated = true),
        )
    }

    test "nnf_and_positive_and_de_morgan_negated" {
        let and_syn: StrSyntax = root.syntax.And<string, baml.time.Duration> {
            left: root.syntax.Thunk<string> { func: "a" },
            right: root.syntax.Thunk<string> { func: "b" },
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(and_syn),
            f_and(f_thunk("a"), f_thunk("b")),
        );
        let neg_and: StrSyntax = root.syntax.Not<string, baml.time.Duration> {
            subformula: and_syn,
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg_and),
            f_or(f_thunk("a", negated = true), f_thunk("b", negated = true)),
        )
    }

    test "nnf_or_positive_and_de_morgan_negated" {
        let or_syn: StrSyntax = root.syntax.Or<string, baml.time.Duration> {
            left: root.syntax.Thunk<string> { func: "a" },
            right: root.syntax.Thunk<string> { func: "b" },
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(or_syn),
            f_or(f_thunk("a"), f_thunk("b")),
        );
        let neg_or: StrSyntax = root.syntax.Not<string, baml.time.Duration> { subformula: or_syn };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg_or),
            f_and(f_thunk("a", negated = true), f_thunk("b", negated = true)),
        )
    }

    test "nnf_implies_preserved_positive_and_conjunction_negated" {
        let imp: StrSyntax = root.syntax.Implies<string, baml.time.Duration> {
            left: root.syntax.Thunk<string> { func: "a" },
            right: root.syntax.Thunk<string> { func: "b" },
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(imp),
            f_implies(f_thunk("a"), f_thunk("b")),
        );
        let neg_imp: StrSyntax = root.syntax.Not<string, baml.time.Duration> { subformula: imp };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg_imp),
            f_and(f_thunk("a"), f_thunk("b", negated = true)),
        )
    }

    test "nnf_next_pushes_negation_inside" {
        let syn: StrSyntax = root.syntax.Not<string, baml.time.Duration> {
            subformula: root.syntax.Next<string, baml.time.Duration> {
                subformula: root.syntax.Thunk<string> { func: "a" },
            },
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(syn),
            f_next(f_thunk("a", negated = true)),
        )
    }

    test "nnf_always_positive_and_negated_becomes_eventually_with_bound" {
        let al: StrSyntax = root.syntax.Always<string, baml.time.Duration> {
            subformula: root.syntax.Thunk<string> { func: "a" },
            bound: ms(10),
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(al),
            f_always(f_thunk("a"), bound = ms(10)),
        );
        let neg: StrSyntax = root.syntax.Not<string, baml.time.Duration> { subformula: al };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg),
            f_eventually(f_thunk("a", negated = true), bound = ms(10)),
        )
    }

    test "nnf_eventually_positive_and_negated_becomes_always_with_bound" {
        let ev: StrSyntax = root.syntax.Eventually<string, baml.time.Duration> {
            subformula: root.syntax.Thunk<string> { func: "a" },
            bound: ms(15),
        };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(ev),
            f_eventually(f_thunk("a"), bound = ms(15)),
        );
        let neg: StrSyntax = root.syntax.Not<string, baml.time.Duration> { subformula: ev };
        assert.equal(
            root.syntax.nnf<string, baml.time.Duration>(neg),
            f_always(f_thunk("a", negated = true), bound = ms(15)),
        )
    }

    test "nnf_nested_complex_formula" {
        // ¬G(a ⇒ F(b)) ⇔ F(a ∧ G(¬b))
        let syn: StrSyntax = root.syntax.Not<string, baml.time.Duration> {
            subformula: root.syntax.Always<string, baml.time.Duration> {
                subformula: root.syntax.Implies<string, baml.time.Duration> {
                    left: root.syntax.Thunk<string> { func: "a" },
                    right: root.syntax.Eventually<string, baml.time.Duration> {
                        subformula: root.syntax.Thunk<string> { func: "b" },
                        bound: ms(5),
                    },
                },
                bound: null,
            },
        };
        let expected = f_eventually(f_and(
            f_thunk("a"),
            f_always(f_thunk("b", negated = true), bound = ms(5)),
        ));
        assert.equal(root.syntax.nnf<string, baml.time.Duration>(syn), expected)
    }

    test "nnf_domain_matches_nnf" {
        let syn: root.DomainSyntax<StrDomain> = root.syntax.Not<string, baml.time.Duration> {
            subformula: root.syntax.Always<string, baml.time.Duration> {
                subformula: root.syntax.Thunk<string> { func: "x" },
                bound: ms(3),
            },
        };
        let a = root.syntax.nnf_domain<StrDomain>(syn);
        let b = root.syntax.nnf<string, baml.time.Duration>(syn);
        assert.equal(a, b)
    }
}

// =============================================================================
// 3. violation unit tests
// =============================================================================

testset "violation_unit_tests" {
    test "violation_map_function_false" {
        let v: StrViolation = make_vfalse("bad", tag = "t1");
        let mapped = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                v,
                (s) -> { s.length() },
            );
        assert.equal(
            mapped,
            root.violation.False<root.test_domain.TestTime, TagState> {
                time: root.test_domain.ZERO_TIME,
                condition: "bad",
                state: TagState.of("t1"),
            },
        )
    }

    test "violation_map_function_eventually_timed_out_and_test_ended" {
        let v1: StrViolation = root.violation.Eventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
        > {
            subformula: f_thunk("abc"),
            reason: root.violation.TimedOut { time: tms(42) },
        };
        let m1 = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                v1,
                (s) -> { s.length() },
            );
        assert.equal(
            m1,
            root.violation.Eventually<int, root.test_domain.TestTime, baml.time.Duration> {
                subformula: root.formula.Thunk<int> {
                    func: 3,
                    negated: false,
                },
                reason: root.violation.TimedOut { time: tms(42) },
            },
        );

        let v2: StrViolation = root.violation.Eventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
        > {
            subformula: f_thunk("xy", negated = true),
            reason: root.violation.TestEnded {},
        };
        let m2 = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                v2,
                (s) -> { s.length() },
            );
        assert.equal(
            m2,
            root.violation.Eventually<int, root.test_domain.TestTime, baml.time.Duration> {
                subformula: root.formula.Thunk<int> {
                    func: 2,
                    negated: true,
                },
                reason: root.violation.TestEnded {},
            },
        )
    }

    test "violation_map_function_always_bounded_and_unbounded" {
        let v: StrViolation = root.violation.Always<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            violation: make_vfalse("c"),
            subformula: f_thunk("hello"),
            start: tms(1),
            end: tms(10),
            time: tms(4),
        };
        let mapped = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                v,
                (s) -> { s.length() },
            );
        assert.equal(
            mapped,
            root.violation.Always<int, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: root.violation.False<root.test_domain.TestTime, TagState> {
                    time: root.test_domain.ZERO_TIME,
                    condition: "c",
                    state: TagState { tags: {} },
                },
                subformula: root.formula.Thunk<int> {
                    func: 5,
                    negated: false,
                },
                start: tms(1),
                end: tms(10),
                time: tms(4),
            },
        )
    }

    test "violation_map_function_and_and_or" {
        let v_and: StrViolation = root.violation.And<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_vfalse("l"),
            right: make_vfalse("r"),
        };
        let v_or: StrViolation = root.violation.Or<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: v_and,
            right: make_vfalse("o"),
        };
        let mapped = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                v_or,
                (s) -> { s.length() },
            );
        assert.is_true(
            mapped is root.violation.Or<
                int,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        )
    }

    test "violation_map_function_implies_preserves_state" {
        let v: StrViolation = root.violation.Implies<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: f_thunk("ant"),
            right: make_vfalse("cons", tag = "r"),
            state: TagState.of("l"),
        };
        let mapped = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                v,
                (s) -> { s.length() },
            );
        assert.equal(
            mapped,
            root.violation.Implies<int, root.test_domain.TestTime, baml.time.Duration, TagState> {
                left: root.formula.Thunk<int> {
                    func: 3,
                    negated: false,
                },
                right: root.violation.False<root.test_domain.TestTime, TagState> {
                    time: root.test_domain.ZERO_TIME,
                    condition: "cons",
                    state: TagState.of("r"),
                },
                state: TagState.of("l"),
            },
        )
    }

    test "violation_map_domain_function_between_two_domains" {
        let v: root.DomainViolation<StrDomain> = root.violation.Implies<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: f_thunk("abcd"),
            right: root.violation.Eventually<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
            > {
                subformula: f_thunk("ef"),
                reason: root.violation.TestEnded {},
            },
            state: TagState.of("s"),
        };
        let mapped: root.DomainViolation<IntDomain> =
            root.violation.map_domain_function<StrDomain, IntDomain>(v, (s) -> { s.length() });
        assert.equal(
            mapped,
            root.violation.Implies<int, root.test_domain.TestTime, baml.time.Duration, TagState> {
                left: root.formula.Thunk<int> {
                    func: 4,
                    negated: false,
                },
                right: root.violation.Eventually<
                    int,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                > {
                    subformula: root.formula.Thunk<int> {
                        func: 2,
                        negated: false,
                    },
                    reason: root.violation.TestEnded {},
                },
                state: TagState.of("s"),
            },
        )
    }

    test "violation_map_function_deep_nested_tree" {
        let inner: StrViolation = root.violation.Eventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
        > {
            subformula: f_thunk("leaf"),
            reason: root.violation.TimedOut { time: tms(9) },
        };
        let outer: StrViolation = root.violation.Always<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            violation: root.violation.And<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > {
                left: inner,
                right: make_vfalse("x"),
            },
            subformula: f_thunk("root_fn"),
            start: tms(0),
            end: null,
            time: tms(9),
        };
        let mapped = root.violation
            .map_function<string, int, root.test_domain.TestTime, baml.time.Duration, TagState>(
                outer,
                (s) -> { s.length() },
            );
        if let al: root.violation.Always<
            int,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = mapped {
            assert.equal(al.subformula, root.formula.Thunk<int> {
                func: 7,
                negated: false,
            });
        } else {
            baml.sys.panic("expected Always");
        }
    }
}

// =============================================================================
// 4. eval unit tests
// =============================================================================

testset "eval_unit_tests" {
    test "evaluate_pure_true_and_false" {
        let ev = make_map_evaluator({});
        let vt = ev.evaluate(f_pure(true, pretty = "yes"), tms(5));
        assert.equal(vt, root.eval.ValueTrue {
            state: TagState { tags: {} },
        });

        let vf = ev.evaluate(f_pure(false, pretty = "nope"), tms(5));
        assert.equal(
            vf,
            root.eval.ValueFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: root.violation.False<root.test_domain.TestTime, TagState> {
                    time: tms(5),
                    condition: "nope",
                    state: TagState { tags: {} },
                },
                continuation: null,
            },
        )
    }

    test "evaluate_thunk_positive_and_negated" {
        let ev = make_map_evaluator({ "a": true, "b": false });
        let v1 = ev.evaluate(f_thunk("a"), tms(0));
        assert.equal(v1, root.eval.ValueTrue {
            state: TagState.of("a"),
        });

        let v2 = ev.evaluate(f_thunk("a", negated = true), tms(0));
        assert.is_true(
            v2 is root.eval.ValueFalse<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        );

        let v3 = ev.evaluate(f_thunk("b", negated = true), tms(0));
        assert.equal(v3, root.eval.ValueTrue {
            state: TagState.of("b"),
        })
    }

    test "evaluate_thunk_propagates_typed_error" {
        let failing: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, EvalErr> = (
            name: string,
            _neg: bool,
        ) -> (StrFormula, TagState) {
            throw EvalErr {
                code: 42,
                detail: name,
            };
        };
        let ev: root.eval.Evaluator<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
            EvalErr,
        > = root.eval.Evaluator.new(failing);

        let caught: EvalErr? = {
            let _ = ev.evaluate(f_thunk("bad_thunk"), tms(0));
            null
        } catch (e) {
            let err: EvalErr => err,
        };
        assert.equal(caught, EvalErr {
            code: 42,
            detail: "bad_thunk",
        })
    }

    test "step_propagates_typed_error" {
        let failing: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, EvalErr> = (
            name: string,
            _neg: bool,
        ) -> (StrFormula, TagState) {
            throw EvalErr {
                code: 99,
                detail: name,
            };
        };
        let ev: root.eval.Evaluator<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
            EvalErr,
        > = root.eval.Evaluator.new(failing);

        let v = ev.evaluate(f_next(f_thunk("deferred_err")), tms(0)) catch (e) {
            EvalErr => baml.sys.panic("Next must not call thunk on initial evaluate"),
        };
        let res = match (v) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };

        let caught: EvalErr? = {
            let _ = ev.step(res, tms(1));
            null
        } catch (e) {
            let err: EvalErr => err,
        };
        assert.equal(caught, EvalErr {
            code: 99,
            detail: "deferred_err",
        })
    }

    test "evaluate_and_all_truth_combinations" {
        let ev = make_map_evaluator({ "t": true, "f": false });
        // True & True -> merged state
        let tt = ev.evaluate(f_and(f_thunk("t"), f_thunk("t")), tms(0));
        assert.equal(tt, root.eval.ValueTrue {
            state: TagState.of("t"),
        });

        // True & False -> False
        let tf = ev.evaluate(f_and(f_thunk("t"), f_thunk("f")), tms(0));
        assert.is_true(
            tf is root.eval.ValueFalse<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        );

        // False & True -> False
        let ft = ev.evaluate(f_and(f_thunk("f"), f_thunk("t")), tms(0));
        assert.is_true(
            ft is root.eval.ValueFalse<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        );

        // False & False -> Violation.And
        let ff = ev.evaluate(f_and(f_thunk("f"), f_thunk("f")), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = ff {
            assert.is_true(
                vf.violation is root.violation.And<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_and_residual_combinations" {
        let ev = make_map_evaluator({ "t": true, "f": false });
        // Residual & False(no cont) -> ValueFalse with Residual continuation
        let rf = ev.evaluate(f_and(f_next(f_thunk("t")), f_thunk("f")), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = rf {
            assert.not_null(vf.continuation);
        } else {
            baml.sys.panic("expected ValueFalse");
        }

        // False(with cont from Always) & Residual -> combined ResidualAnd continuation
        let fc_r = ev.evaluate(f_and(f_always(f_thunk("f")), f_next(f_thunk("t"))), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = fc_r {
            assert.is_true(
                vf.continuation is root.eval.ResidualAnd<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }

        // False(cont) & False(cont) -> Violation.And with ResidualAnd continuation
        let fcfc = ev.evaluate(
            f_and(f_always(f_thunk("f")), f_always(f_thunk("f"))),
            tms(0),
        );
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = fcfc {
            assert.is_true(
                vf.violation is root.violation.And<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
            assert.is_true(
                vf.continuation is root.eval.ResidualAnd<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }

        // Residual & Residual -> ResidualAnd
        let rr = ev.evaluate(f_and(f_next(f_thunk("t")), f_next(f_thunk("t"))), tms(0));
        if let vr: root.eval.ValueResidual<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = rr {
            assert.is_true(
                vr.residual is root.eval.ResidualAnd<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueResidual");
        }
    }

    test "evaluate_or_all_truth_combinations" {
        let ev = make_map_evaluator({ "a": true, "b": true, "f": false });
        // True | True -> merged
        let tt = ev.evaluate(f_or(f_thunk("a"), f_thunk("b")), tms(0));
        if let vt: root.eval.ValueTrue<TagState> = tt {
            assert.is_true(vt.state.has("a"));
            assert.is_true(vt.state.has("b"));
        } else {
            baml.sys.panic("expected ValueTrue");
        }

        // True | False -> True(a)
        let tf = ev.evaluate(f_or(f_thunk("a"), f_thunk("f")), tms(0));
        assert.equal(tf, root.eval.ValueTrue {
            state: TagState.of("a"),
        });

        // False | True -> True(b)
        let ft = ev.evaluate(f_or(f_thunk("f"), f_thunk("b")), tms(0));
        assert.equal(ft, root.eval.ValueTrue {
            state: TagState.of("b"),
        });

        // False | False -> Violation.Or
        let ff = ev.evaluate(f_or(f_thunk("f"), f_thunk("f")), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = ff {
            assert.is_true(
                vf.violation is root.violation.Or<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_or_residual_combinations" {
        let ev = make_map_evaluator({ "t": true, "f": false });
        // Residual | True -> True
        let rt = ev.evaluate(f_or(f_next(f_thunk("f")), f_thunk("t")), tms(0));
        assert.equal(rt, root.eval.ValueTrue {
            state: TagState.of("t"),
        });

        // Residual | False -> Residual
        let rf = ev.evaluate(f_or(f_next(f_thunk("t")), f_thunk("f")), tms(0));
        assert.is_true(
            rf is root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        );

        // False | Residual -> Residual
        let fr = ev.evaluate(f_or(f_thunk("f"), f_next(f_thunk("t"))), tms(0));
        assert.is_true(
            fr is root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        );

        // Residual | Residual -> ResidualOr
        let rr = ev.evaluate(f_or(f_next(f_thunk("t")), f_next(f_thunk("f"))), tms(0));
        if let vr: root.eval.ValueResidual<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = rr {
            assert.is_true(
                vr.residual is root.eval.ResidualOr<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueResidual");
        }

        // False(cont) | False(cont) -> ResidualOr continuation
        let fcfc = ev.evaluate(f_or(f_always(f_thunk("f")), f_always(f_thunk("f"))), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = fcfc {
            assert.is_true(
                vf.continuation is root.eval.ResidualOr<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_implies_vacuous_and_direct_combinations" {
        let ev = make_map_evaluator({ "a": true, "b": true, "f": false });
        // False => False is vacuously True with empty state
        let vac = ev.evaluate(f_implies(f_thunk("f"), f_thunk("f")), tms(0));
        assert.equal(vac, root.eval.ValueTrue {
            state: TagState { tags: {} },
        });

        // True => True merges states
        let tt = ev.evaluate(f_implies(f_thunk("a"), f_thunk("b")), tms(0));
        if let vt: root.eval.ValueTrue<TagState> = tt {
            assert.is_true(vt.state.has("a"));
            assert.is_true(vt.state.has("b"));
        } else {
            baml.sys.panic("expected ValueTrue");
        }

        // True => Always(False) produces Violation.Implies AND ResidualImplies continuation
        let tf_cont = ev.evaluate(f_implies(f_thunk("a"), f_always(f_thunk("f"))), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = tf_cont {
            assert.is_true(
                vf.violation is root.violation.Implies<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
            assert.is_true(
                vf.continuation is root.eval.ResidualImplies<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_implies_residual_combinations" {
        let ev = make_map_evaluator({ "t": true, "f": false });
        // Residual => True is True(t)
        let rt = ev.evaluate(f_implies(f_next(f_thunk("t")), f_thunk("t")), tms(0));
        assert.equal(rt, root.eval.ValueTrue {
            state: TagState.of("t"),
        });

        // Residual => False produces ResidualImplies with ResidualFalse right
        let rf = ev.evaluate(f_implies(f_next(f_thunk("t")), f_thunk("f")), tms(0));
        if let vr: root.eval.ValueResidual<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = rf {
            if let imp: root.eval.ResidualImplies<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = vr.residual {
                assert.is_true(
                    imp.right is root.eval.ResidualFalse<
                        string,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        TagState,
                    >,
                );
                // Stepping with t=true confirms failure!
                let stepped = ev.step(vr.residual, tms(1));
                assert.is_true(
                    stepped is root.eval.ValueFalse<
                        string,
                        root.test_domain.TestTime,
                        baml.time.Duration,
                        TagState,
                    >,
                );
            } else {
                baml.sys.panic("expected ResidualImplies");
            }
        } else {
            baml.sys.panic("expected ValueResidual");
        }

        // True => Residual produces ResidualImplies with ResidualTrue left
        let tr = ev.evaluate(f_implies(f_thunk("t"), f_next(f_thunk("f"))), tms(0));
        if let vr: root.eval.ValueResidual<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = tr {
            let stepped = ev.step(vr.residual, tms(1));
            assert.is_true(
                stepped is root.eval.ValueFalse<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueResidual");
        }

        // Residual => Residual produces ResidualImplies
        let rr = ev.evaluate(
            f_implies(f_next(f_thunk("t")), f_next(f_thunk("t"))),
            tms(0),
        );
        if let vr: root.eval.ValueResidual<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = rr {
            let stepped = ev.step(vr.residual, tms(1));
            assert.equal(stepped, root.eval.ValueTrue {
                state: TagState.of("t"),
            });
        } else {
            baml.sys.panic("expected ValueResidual");
        }
    }

    test "evaluate_next_defers_and_steps_to_true_or_false" {
        let ev_true = make_map_evaluator({ "a": true });
        let ev_false = make_map_evaluator({ "a": false });
        let v0 = ev_false.evaluate(f_next(f_thunk("a")), tms(0));
        let r0 = match (v0) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };
        assert.equal(ev_true.step(r0, tms(1)), root.eval.ValueTrue {
            state: TagState.of("a"),
        });
        assert.is_true(
            ev_false.step(r0, tms(1)) is root.eval.ValueFalse<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            >,
        )
    }

    test "evaluate_next_chained_three_steps" {
        let ev = make_map_evaluator({ "a": true });
        let f = f_next(f_next(f_next(f_thunk("a"))));
        let v0 = ev.evaluate(f, tms(0));
        let r0 = match (v0) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected r0"),
        };
        let r1 = match (ev.step(r0, tms(1))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected r1"),
        };
        let r2 = match (ev.step(r1, tms(2))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected r2"),
        };
        assert.equal(ev.step(r2, tms(3)), root.eval.ValueTrue {
            state: TagState.of("a"),
        })
    }

    test "evaluate_always_unbounded_holds_then_fails_with_continuation" {
        let ev_ok = make_map_evaluator({ "a": true });
        let ev_bad = make_map_evaluator({ "a": false });
        let f = f_always(f_thunk("a"));

        let v0 = ev_ok.evaluate(f, tms(0));
        let r0 = match (v0) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };

        let v1 = ev_bad.step(r0, tms(5));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = v1 {
            if let al: root.violation.Always<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = vf.violation {
                assert.equal(al.start, tms(0));
                assert.equal(al.time, tms(5));
                assert.equal(al.end, null);
            } else {
                baml.sys.panic("expected Violation.Always");
            }
            // Continuation can keep stepping and stay Residual when a recovers.
            let cont = vf.continuation ?? baml.sys.panic("expected continuation");
            assert.is_true(
                ev_ok.step(cont, tms(6)) is root.eval.ValueResidual<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                >,
            );
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_always_unbounded_immediate_failure_continues_checking" {
        let ev_bad = make_map_evaluator({ "a": false });
        let v0 = ev_bad.evaluate(f_always(f_thunk("a")), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = v0 {
            let cont = vf.continuation ?? baml.sys.panic("expected continuation");
            let v1 = ev_bad.step(cont, tms(2));
            if let vf2: root.eval.ValueFalse<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = v1 {
                if let al: root.violation.Always<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                > = vf2.violation {
                    assert.equal(al.time, tms(2));
                } else {
                    baml.sys.panic("expected Violation.Always");
                }
            } else {
                baml.sys.panic("expected second ValueFalse");
            }
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_always_bounded_expires_after_deadline" {
        let ev_ok = make_map_evaluator({ "a": true });
        let ev_bad = make_map_evaluator({ "a": false });
        let f = f_always(f_thunk("a"), bound = ms(10));

        let r0 = match (ev_ok.evaluate(f, tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };
        // At exact deadline t=10, still checked -> residual when true.
        let r1 = match (ev_ok.step(r0, tms(10))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual at inclusive deadline"),
        };
        // At t=11 (> end=10), expires cleanly as ValueTrue even if "a" is now false!
        assert.equal(ev_bad.step(r1, tms(11)), root.eval.ValueTrue {
            state: TagState { tags: {} },
        })
    }

    test "evaluate_always_bounded_fails_at_exact_deadline" {
        let ev_ok = make_map_evaluator({ "a": true });
        let ev_bad = make_map_evaluator({ "a": false });
        let f = f_always(f_thunk("a"), bound = ms(10));

        let r0 = match (ev_ok.evaluate(f, tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };
        let v_at_10 = ev_bad.step(r0, tms(10));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = v_at_10 {
            if let al: root.violation.Always<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = vf.violation {
                assert.equal(al.start, tms(0));
                assert.equal(al.end, tms(10));
                assert.equal(al.time, tms(10));
            } else {
                baml.sys.panic("expected Violation.Always");
            }
        } else {
            baml.sys.panic("expected failure at inclusive deadline");
        }
    }

    test "evaluate_always_onset_unwraps_nested_always_violations" {
        // G(G(a)) failing at t=2 should report onset time 2 without double-wrapping Always
        let ev_ok = make_map_evaluator({ "a": true });
        let ev_bad = make_map_evaluator({ "a": false });
        let f = f_always(f_always(f_thunk("a"), bound = ms(5)), bound = ms(10));
        let r0 = match (ev_ok.evaluate(f, tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected r0"),
        };
        let v1 = ev_bad.step(r0, tms(2));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = v1 {
            if let al: root.violation.Always<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = vf.violation {
                assert.equal(al.time, tms(2));
                assert.is_true(
                    al.violation is root.violation.False<root.test_domain.TestTime, TagState>,
                );
            } else {
                baml.sys.panic("expected Violation.Always");
            }
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "evaluate_eventually_unbounded_immediate_and_delayed_witness" {
        let ev_ok = make_map_evaluator({ "a": true });
        let ev_bad = make_map_evaluator({ "a": false });
        let f = f_eventually(f_thunk("a"));

        // Immediate witness
        assert.equal(ev_ok.evaluate(f, tms(0)), root.eval.ValueTrue {
            state: TagState.of("a"),
        });

        // Delayed witness
        let r0 = match (ev_bad.evaluate(f, tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };
        assert.equal(ev_ok.step(r0, tms(3)), root.eval.ValueTrue {
            state: TagState.of("a"),
        })
    }

    test "evaluate_eventually_bounded_succeeds_at_exact_deadline" {
        let ev_ok = make_map_evaluator({ "a": true });
        let ev_bad = make_map_evaluator({ "a": false });
        let f = f_eventually(f_thunk("a"), bound = ms(10));

        let r0 = match (ev_bad.evaluate(f, tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };
        assert.equal(ev_ok.step(r0, tms(10)), root.eval.ValueTrue {
            state: TagState.of("a"),
        })
    }

    test "evaluate_eventually_bounded_times_out_after_deadline" {
        let ev_bad = make_map_evaluator({ "a": false });
        let ev_ok = make_map_evaluator({ "a": true });
        let f = f_eventually(f_thunk("a"), bound = ms(10));

        let r0 = match (ev_bad.evaluate(f, tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected residual"),
        };
        // Even if "a" becomes true at t=11, it's past end=10 -> TimedOut(11)
        let v_late = ev_ok.step(r0, tms(11));
        assert.equal(
            v_late,
            root.eval.ValueFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: root.violation.Eventually<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                > {
                    subformula: f_thunk("a"),
                    reason: root.violation.TimedOut { time: tms(11) },
                },
                continuation: null,
            },
        )
    }

    test "evaluate_or_eventually_merges_multiple_simultaneous_witness_states" {
        let ev = make_map_evaluator({ "a": true, "b": true });
        let res: StrResidual = root.eval.ResidualOrEventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_thunk("a"),
            start: tms(0),
            end: tms(10),
            pending: [make_rtrue("w1"), make_rtrue("w2")],
        };
        let v = ev.step(res, tms(1));
        if let vt: root.eval.ValueTrue<TagState> = v {
            assert.is_true(vt.state.has("w1"));
            assert.is_true(vt.state.has("w2"));
        } else {
            baml.sys.panic("expected ValueTrue with merged witness states");
        }
    }

    test "attach_state_empty_is_noop" {
        let thunk_fn: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, never> = (
            _name: string,
            _neg: bool,
        ) -> (StrFormula, TagState) {
            (f_pure(true), TagState { tags: {} })
        };
        let ev: root.eval.Evaluator<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
            never,
        > = root.eval.Evaluator.new(thunk_fn);
        let v = ev.evaluate(f_thunk("noop"), tms(0));
        assert.equal(v, root.eval.ValueTrue {
            state: TagState { tags: {} },
        })
    }

    test "attach_state_on_value_false_does_not_mutate_continuation" {
        let thunk_fn: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, never> = (
            name: string,
            _neg: bool,
        ) -> (StrFormula, TagState) {
            if (name == "outer") {
                (
                    f_always(f_pure(false, pretty = "inner_false")),
                    TagState.of("outer_tag"),
                )
            } else {
                (f_pure(true), TagState { tags: {} })
            }
        };
        let ev: root.eval.Evaluator<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
            never,
        > = root.eval.Evaluator.new(thunk_fn);
        let v = ev.evaluate(f_thunk("outer"), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = v {
            // Violation received outer_tag
            if let al: root.violation.Always<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = vf.violation {
                if let fl: root.violation.False<
                    root.test_domain.TestTime,
                    TagState,
                > = al.violation {
                    assert.is_true(fl.state.has("outer_tag"));
                } else {
                    baml.sys.panic("expected False inside Always");
                }
            } else {
                baml.sys.panic("expected Always");
            }
            assert.not_null(vf.continuation);
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "attach_state_propagates_into_and_or_always_violations" {
        let thunk_fn: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, never> = (
            name: string,
            _neg: bool,
        ) -> (StrFormula, TagState) {
            if (name == "outer") {
                (
                    f_and(
                        f_or(f_pure(false, pretty = "l"), f_pure(false, pretty = "m")),
                        f_pure(false, pretty = "r"),
                    ),
                    TagState.of("outer"),
                )
            } else {
                (f_pure(false), TagState { tags: {} })
            }
        };
        let ev: root.eval.Evaluator<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
            never,
        > = root.eval.Evaluator.new(thunk_fn);
        let v = ev.evaluate(f_thunk("outer"), tms(0));
        if let vf: root.eval.ValueFalse<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > = v {
            if let va: root.violation.And<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > = vf.violation {
                if let vr: root.violation.False<root.test_domain.TestTime, TagState> = va.right {
                    assert.is_true(vr.state.has("outer"));
                } else {
                    baml.sys.panic("expected False right");
                }
                if let vo: root.violation.Or<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                > = va.left {
                    if let vl: root.violation.False<root.test_domain.TestTime, TagState> = vo.left {
                        assert.is_true(vl.state.has("outer"));
                    } else {
                        baml.sys.panic("expected False left");
                    }
                } else {
                    baml.sys.panic("expected Or left");
                }
            } else {
                baml.sys.panic("expected And violation");
            }
        } else {
            baml.sys.panic("expected ValueFalse");
        }
    }

    test "attach_state_propagates_into_residuals" {
        // Outer thunk returns `true && Next(true)`; stepping later should still carry outer tag!
        let thunk_fn: root.eval.EvaluateThunk<string, baml.time.Duration, TagState, never> = (
            name: string,
            _neg: bool,
        ) -> (StrFormula, TagState) {
            if (name == "outer") {
                (
                    f_and(f_pure(true), f_next(f_pure(true))),
                    TagState.of("outer_res"),
                )
            } else {
                (f_pure(true), TagState { tags: {} })
            }
        };
        let ev: root.eval.Evaluator<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
            never,
        > = root.eval.Evaluator.new(thunk_fn);
        let r0 = match (ev.evaluate(f_thunk("outer"), tms(0))) {
            let vr: root.eval.ValueResidual<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > => vr.residual,
            _ => baml.sys.panic("expected ValueResidual"),
        };
        let stepped = ev.step(r0, tms(1));
        if let vt: root.eval.ValueTrue<TagState> = stepped {
            assert.is_true(vt.state.has("outer_res"));
        } else {
            baml.sys.panic("expected ValueTrue carrying outer_res");
        }
    }

    test "residual_size_leaf_binary_and_multi_pending" {
        let leaf = make_rtrue("x");
        assert.equal(
            root.eval
                .residual_size<string, root.test_domain.TestTime, baml.time.Duration, TagState>(
                    leaf,
                ),
            root.eval.ResidualSize { nodes: 1, depth: 1 },
        );

        let bin: StrResidual = root.eval.ResidualAnd<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rtrue("a"),
            right: root.eval.ResidualOr<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > {
                left: make_rfalse("b"),
                right: make_rtrue("c"),
            },
        };
        assert.equal(
            root.eval
                .residual_size<string, root.test_domain.TestTime, baml.time.Duration, TagState>(
                    bin,
                ),
            root.eval.ResidualSize { nodes: 5, depth: 3 },
        );

        let multi: StrResidual = root.eval.ResidualOrEventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_pure(true),
            start: tms(0),
            end: null,
            pending: [bin, leaf],
        };
        assert.equal(
            root.eval
                .residual_size<string, root.test_domain.TestTime, baml.time.Duration, TagState>(
                    multi,
                ),
            root.eval.ResidualSize { nodes: 7, depth: 4 },
        )
    }
}

// =============================================================================
// 5. stop unit tests
// =============================================================================

testset "stop_unit_tests" {
    test "stop_default_residual_true_and_false" {
        let rt = root.stop
            .stop_default<string, root.test_domain.TestTime, baml.time.Duration, TagState>(
                make_rtrue("ok"),
                tms(0),
            );
        assert.equal(rt, root.stop.StopTrue {
            state: TagState.of("ok"),
        });

        let rf = root.stop
            .stop_default<string, root.test_domain.TestTime, baml.time.Duration, TagState>(
                make_rfalse("bad", tag = "e"),
                tms(0),
            );
        assert.equal(
            rf,
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: make_vfalse("bad", tag = "e"),
            },
        )
    }

    test "stop_default_derived_assume_true_and_assume_false" {
        let d_true: StrResidual = root.eval.ResidualDerived<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            derived: root.eval.DerivedAlways<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
            > {
                start: tms(0),
                end: null,
                subformula: f_pure(true),
            },
            leaning: root.eval.AssumeTrue {},
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(d_true, tms(5)),
            root.stop.StopTrue {
                state: TagState { tags: {} },
            },
        );

        let v_ev: StrViolation = root.violation.Eventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
        > {
            subformula: f_pure(false),
            reason: root.violation.TestEnded {},
        };
        let d_false: StrResidual = root.eval.ResidualDerived<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            derived: root.eval.DerivedEventually<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
            > {
                start: tms(0),
                end: null,
                subformula: f_pure(false),
            },
            leaning: root.eval.AssumeFalse<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > { violation: v_ev },
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(d_false, tms(5)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: v_ev,
            },
        )
    }

    test "stop_default_and_all_outcomes" {
        // True & True merges states
        let tt: StrResidual = root.eval.ResidualAnd<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rtrue("a"),
            right: make_rtrue("b"),
        };
        if let st: root.stop.StopTrue<TagState> = root.stop
            .stop_default_domain<StrDomain>(tt, tms(0))
        {
            assert.is_true(st.state.has("a"));
            assert.is_true(st.state.has("b"));
        } else {
            baml.sys.panic("expected StopTrue");
        }

        // True & False -> False
        let tf: StrResidual = root.eval.ResidualAnd<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rtrue("a"),
            right: make_rfalse("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(tf, tms(0)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: make_vfalse("b"),
            },
        );

        // False & True -> False
        let ft: StrResidual = root.eval.ResidualAnd<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rfalse("a"),
            right: make_rtrue("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(ft, tms(0)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: make_vfalse("a"),
            },
        );

        // False & False -> Violation.And
        let ff: StrResidual = root.eval.ResidualAnd<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rfalse("a"),
            right: make_rfalse("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(ff, tms(0)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: root.violation.And<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                > {
                    left: make_vfalse("a"),
                    right: make_vfalse("b"),
                },
            },
        )
    }

    test "stop_default_or_all_outcomes" {
        let tt: StrResidual = root.eval.ResidualOr<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rtrue("a"),
            right: make_rtrue("b"),
        };
        if let st: root.stop.StopTrue<TagState> = root.stop
            .stop_default_domain<StrDomain>(tt, tms(0))
        {
            assert.is_true(st.state.has("a"));
            assert.is_true(st.state.has("b"));
        } else {
            baml.sys.panic("expected StopTrue");
        }

        let tf: StrResidual = root.eval.ResidualOr<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rtrue("a"),
            right: make_rfalse("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(tf, tms(0)),
            root.stop.StopTrue {
                state: TagState.of("a"),
            },
        );

        let ft: StrResidual = root.eval.ResidualOr<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rfalse("a"),
            right: make_rtrue("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(ft, tms(0)),
            root.stop.StopTrue {
                state: TagState.of("b"),
            },
        );

        let ff: StrResidual = root.eval.ResidualOr<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rfalse("a"),
            right: make_rfalse("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(ff, tms(0)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: root.violation.Or<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                > {
                    left: make_vfalse("a"),
                    right: make_vfalse("b"),
                },
            },
        )
    }

    test "stop_default_implies_all_outcomes" {
        let vac: StrResidual = root.eval.ResidualImplies<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left_formula: f_pure(false),
            left: make_rfalse("a"),
            right: make_rfalse("b"),
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(vac, tms(0)),
            root.stop.StopTrue {
                state: TagState { tags: {} },
            },
        );

        let tt: StrResidual = root.eval.ResidualImplies<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left_formula: f_pure(true),
            left: make_rtrue("a"),
            right: make_rtrue("b"),
        };
        if let st: root.stop.StopTrue<TagState> = root.stop
            .stop_default_domain<StrDomain>(tt, tms(0))
        {
            assert.is_true(st.state.has("a"));
            assert.is_true(st.state.has("b"));
        } else {
            baml.sys.panic("expected StopTrue");
        }
    }

    test "stop_default_and_always_all_true_merges_states" {
        let res: StrResidual = root.eval.ResidualAndAlways<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_pure(true),
            start: tms(0),
            end: tms(10),
            onset: tms(0),
            pending: [make_rtrue("s1"), make_rtrue("s2")],
        };
        if let st: root.stop.StopTrue<TagState> = root.stop
            .stop_default_domain<StrDomain>(res, tms(5))
        {
            assert.is_true(st.state.has("s1"));
            assert.is_true(st.state.has("s2"));
        } else {
            baml.sys.panic("expected StopTrue");
        }
    }

    test "stop_default_and_always_first_false_wraps_always_violation" {
        let res: StrResidual = root.eval.ResidualAndAlways<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_thunk("p"),
            start: tms(1),
            end: tms(10),
            onset: tms(1),
            pending: [
                make_rtrue("s1"),
                make_rfalse("first_bad"),
                make_rfalse("second_bad"),
            ],
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(res, tms(7)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: root.violation.Always<
                    string,
                    root.test_domain.TestTime,
                    baml.time.Duration,
                    TagState,
                > {
                    violation: make_vfalse("first_bad"),
                    subformula: f_thunk("p"),
                    start: tms(1),
                    end: tms(10),
                    time: tms(7),
                },
            },
        )
    }

    test "stop_default_and_always_empty_pending_returns_null" {
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(make_empty_always_residual(), tms(0)),
            null,
        )
    }

    test "stop_default_or_eventually_first_true_wins" {
        let res: StrResidual = root.eval.ResidualOrEventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_pure(true),
            start: tms(0),
            end: null,
            pending: [
                make_rfalse("nope"),
                make_rtrue("winner"),
                make_rtrue("later"),
            ],
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(res, tms(0)),
            root.stop.StopTrue {
                state: TagState.of("winner"),
            },
        )
    }

    test "stop_default_or_eventually_all_false_returns_last_violation" {
        let res: StrResidual = root.eval.ResidualOrEventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_pure(false),
            start: tms(0),
            end: null,
            pending: [make_rfalse("first"), make_rfalse("last")],
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(res, tms(0)),
            root.stop.StopFalse<string, root.test_domain.TestTime, baml.time.Duration, TagState> {
                violation: make_vfalse("last"),
            },
        )
    }

    test "stop_default_or_eventually_empty_pending_returns_null" {
        let res: StrResidual = root.eval.ResidualOrEventually<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            subformula: f_pure(false),
            start: tms(0),
            end: null,
            pending: [],
        };
        assert.equal(root.stop.stop_default_domain<StrDomain>(res, tms(0)), null)
    }

    test "stop_default_null_propagates_through_and_or_implies" {
        let empty = make_empty_always_residual();
        let and_res: StrResidual = root.eval.ResidualAnd<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: empty,
            right: make_rtrue("x"),
        };
        let or_res: StrResidual = root.eval.ResidualOr<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left: make_rtrue("x"),
            right: empty,
        };
        let imp_res: StrResidual = root.eval.ResidualImplies<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            left_formula: f_pure(true),
            left: make_rtrue("x"),
            right: empty,
        };
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(and_res, tms(0)),
            null,
        );
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(or_res, tms(0)),
            null,
        );
        assert.equal(
            root.stop.stop_default_domain<StrDomain>(imp_res, tms(0)),
            null,
        )
    }
}

// =============================================================================
// 6. test_domain unit tests
// =============================================================================

testset "test_domain_unit_tests" {
    test "test_time_constructors_compare_add_to_string" {
        let z = root.test_domain.TestTime.zero();
        let m = root.test_domain.TestTime.from_millis(500);
        let s = root.test_domain.TestTime.from_secs(2);
        assert.equal(z, root.test_domain.ZERO_TIME);
        assert.is_true(z < m);
        assert.is_true(m < s);
        assert.equal(m + baml.time.Duration.from_milliseconds(1500), s);
        assert.equal(`${s}`, "TestTime(2000)")
    }

    test "test_state_default_all_false" {
        let st = root.test_domain.TestState.default();
        assert.equal(st, root.test_domain.TestState {
            x: false,
            y: false,
            z: false,
        })
    }

    test "formula_depth_and_violation_depth_exact_values" {
        assert.equal(
            root.test_domain.formula_depth<string, baml.time.Duration>(f_pure(true)),
            1,
        );
        let deep = f_always(f_implies(f_thunk("a"), f_next(f_pure(false))));
        assert.equal(
            root.test_domain.formula_depth<string, baml.time.Duration>(deep),
            4,
        );

        let v: StrViolation = root.violation.Always<
            string,
            root.test_domain.TestTime,
            baml.time.Duration,
            TagState,
        > {
            violation: root.violation.Implies<
                string,
                root.test_domain.TestTime,
                baml.time.Duration,
                TagState,
            > {
                left: f_pure(true),
                right: make_vfalse("leaf"),
                state: TagState { tags: {} },
            },
            subformula: f_pure(false),
            start: tms(0),
            end: null,
            time: tms(1),
        };
        assert.equal(
            root.test_domain
                .violation_depth<string, root.test_domain.TestTime, baml.time.Duration, TagState>(
                    v,
                ),
            3,
        )
    }

    test "has_nested_unbounded_always_detects_nested_temporal_ops" {
        let flat = f_and(f_always(f_thunk("a")), f_eventually(f_thunk("b")));
        assert.is_true(
            !root.test_domain.has_nested_unbounded_always<string, baml.time.Duration>(flat),
        );

        let nested = f_always(f_implies(f_thunk("a"), f_next(f_thunk("b"))));
        assert.is_true(
            root.test_domain.has_nested_unbounded_always<string, baml.time.Duration>(nested),
        )
    }
}
