// Unit tests for `hegel_test`.

class CustomTestError {
    code: int,

    implements baml.ToString {
        function to_string(self) -> string {
            `custom error ${self.code}`
        }
    }
}

class Point {
    x: int,
    y: int,
}

test "deterministic reproduction with same seed and divergence with different seeds" {
    let run1: int[] = [];
    let run2: int[] = [];
    let run3: int[] = [];

    hegel_with_seed(
        42,
        (tc) -> {
            run1.push(tc.draw(integers(-1000, 1000)));
        },
        cases = 30,
    );
    hegel_with_seed(
        42,
        (tc) -> {
            run2.push(tc.draw(integers(-1000, 1000)));
        },
        cases = 30,
    );
    hegel_with_seed(
        99,
        (tc) -> {
            run3.push(tc.draw(integers(-1000, 1000)));
        },
        cases = 30,
    );

    assert.equal(run1.length(), 30);
    assert.equal(run1, run2);
    assert.is_true(run1 != run3)
}

test "integers respects range bounds including full 64-bit extremes and single-point ranges" {
    let saw_min = false;
    let saw_max = false;
    let saw_zero = false;

    hegel_with_seed(
        101,
        (tc) -> {
            let a = tc.draw(integers(-5, 5));
            assert.is_true(a >= -5 && a <= 5);
            if (a == -5) {
                saw_min = true;
            }
            if (a == 5) {
                saw_max = true;
            }
            if (a == 0) {
                saw_zero = true;
            }

            let fixed = tc.draw(integers(7, 7));
            assert.equal(fixed, 7);

            let full = tc.draw(integers(int.min_value(), int.max_value()));
            assert.is_true(full >= int.min_value() && full <= int.max_value());

            let upper = tc.draw(integers(int.max_value() - 3, int.max_value()));
            assert.is_true(upper >= int.max_value() - 3 && upper <= int.max_value());
        },
        cases = 100,
    );

    assert.is_true(saw_min);
    assert.is_true(saw_max);
    assert.is_true(saw_zero)
}

test "integers validates min <= max" {
    let threw = false;
    {
        let _ = integers(10, 5);
    } catch (e) {
        baml.errors.InvalidArgument => {
            threw = true;
        },
    };
    assert.is_true(threw)
}

test "booleans produces both values and shrinks true to false" {
    let saw_true = false;
    let saw_false = false;

    hegel(
        (tc) -> {
            let b = tc.draw(booleans());
            if (b) {
                saw_true = true;
            } else {
                saw_false = true;
            }
        },
        cases = 50,
    );
    assert.is_true(saw_true);
    assert.is_true(saw_false);

    // Property that fails whenever b is true or false (always fails) should shrink to false.
    let failed_draws: string[] = [];
    hegel_with_seed(
        7,
        (tc) -> {
            let b = tc.draw(booleans());
            assert.is_true(!b && b);
        },
        cases = 20,
    ) catch (e) {
        PropertyFailed => {
            failed_draws = e.draws;
        },
    };
    assert.equal(failed_draws, ["false"])
}

test "floats respects bounds, finiteness, validation, and shrinking" {
    hegel_with_seed(
        202,
        (tc) -> {
            let x = tc.draw(floats(-10.5, 25.25));
            assert.is_true(x.is_finite());
            assert.is_true(x >= -10.5 && x <= 25.25);

            let fixed = tc.draw(floats(3.5, 3.5));
            assert.equal(fixed, 3.5);

            let wide = tc.draw(floats(float.min_finite(), float.max_finite()));
            assert.is_true(wide.is_finite());
        },
        cases = 80,
    );

    let rejected_nan = false;
    {
        let _ = floats(float.nan(), 1.0);
    } catch (e) {
        baml.errors.InvalidArgument => {
            rejected_nan = true;
        },
    };
    assert.is_true(rejected_nan);

    let rejected_inf = false;
    {
        let _ = floats(0.0, float.inf());
    } catch (e) {
        baml.errors.InvalidArgument => {
            rejected_inf = true;
        },
    };
    assert.is_true(rejected_inf);

    // Shrinking a failing float >= 10.0 should converge closely to 10.0.
    let shrunk_value: float = 999.0;
    hegel_with_seed(
        13,
        (tc) -> {
            let x = tc.draw(floats(0.0, 1000.0));
            if (x >= 10.0) {
                shrunk_value = x;
                assert.is_true(false);
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.is_true(shrunk_value >= 10.0 && shrunk_value <= 10.5)
}

test "strings respects length bounds and custom charset and shrinks" {
    hegel_with_seed(
        303,
        (tc) -> {
            let ascii = tc.draw(strings(2, 12));
            assert.is_true(ascii.length() >= 2 && ascii.length() <= 12);
            assert.is_true(ascii.is_ascii());

            let custom = tc.draw(strings(1, 8, charset = "abc"));
            assert.is_true(custom.length() >= 1 && custom.length() <= 8);
            let i = 0;
            while (i < custom.length()) {
                let ch = custom.at(i) ?? "";
                assert.is_true(ch == "a" || ch == "b" || ch == "c");
                i += 1;
            }
        },
        cases = 60,
    );

    // Shrink a string containing 'z' down to single character "z".
    let failure: PropertyFailed? = null;
    hegel_with_seed(
        55,
        (tc) -> {
            let s = tc.draw(strings(0, 20, charset = "az"));
            assert.is_true(!s.includes("z"));
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {
            failure = e;
        },
    };
    let f = failure ?? baml.sys.panic("expected PropertyFailed");
    assert.equal(f.draws, ["z"])
}

test "text generates valid Unicode strings with defaults and custom options" {
    let saw_non_ascii = false;
    hegel_with_seed(
        404,
        (tc) -> {
            let s = tc.draw(text());
            assert.is_true(s.length() >= 0 && s.length() <= 32);
            if (!s.is_ascii()) {
                saw_non_ascii = true;
            }
            // UTF-8 roundtrip must hold for every generated text string.
            let decoded = string.from_utf8(s.to_utf8());
            assert.equal(decoded, s);

            let bounded = tc.draw(text(min_len = 2, max_len = 5, charset = "xy"));
            assert.is_true(bounded.length() >= 2 && bounded.length() <= 5);
        },
        cases = 80,
    );
    assert.is_true(saw_non_ascii)
}

test "bytes respects length bounds and shrinks to minimal byte array" {
    hegel_with_seed(
        505,
        (tc) -> {
            let buf = tc.draw(bytes(0, 16));
            assert.is_true(buf.length() >= 0 && buf.length() <= 16);
            for (let b in buf.to_array()) {
                assert.is_true(b >= 0 && b <= 255);
            }
        },
        cases = 60,
    );

    // Failing whenever any byte >= 100 should shrink to a single byte [100].
    let shrunk_bytes: int[] = [];
    hegel_with_seed(
        77,
        (tc) -> {
            let buf = tc.draw(bytes(0, 20));
            let xs = buf.to_array();
            let has_big = xs.some((b) -> { b >= 100 });
            if (has_big) {
                shrunk_bytes = xs;
                assert.is_true(false);
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.equal(shrunk_bytes, [100])
}

test "lists respects length bounds and shrinks failing list to minimal counterexample" {
    hegel_with_seed(
        606,
        (tc) -> {
            let xs = tc.draw(lists(integers(1, 10), 2, 6));
            assert.is_true(xs.length() >= 2 && xs.length() <= 6);
            for (let x in xs) {
                assert.is_true(x >= 1 && x <= 10);
            }
        },
        cases = 60,
    );

    // Failing whenever any element >= 40 should shrink all the way down to [40].
    let minimal: int[] = [];
    let failure: PropertyFailed? = null;
    hegel_with_seed(
        1234,
        (tc) -> {
            let xs = tc.draw(lists(integers(0, 200), 0, 25));
            let bad = xs.some((x) -> { x >= 40 });
            if (bad) {
                minimal = xs;
                assert.is_true(false);
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {
            failure = e;
        },
    };
    let f = failure ?? baml.sys.panic("expected PropertyFailed");
    assert.is_true(f.shrink_steps > 0);
    assert.equal(minimal, [40])
}

test "integer shrinking converges to exact boundary for positive and negative thresholds" {
    let pos_min = 0;
    hegel_with_seed(
        19,
        (tc) -> {
            let x = tc.draw(integers(0, 100000));
            if (x >= 42) {
                pos_min = x;
                assert.is_true(false);
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.equal(pos_min, 42);

    let neg_min = 0;
    hegel_with_seed(
        29,
        (tc) -> {
            let x = tc.draw(integers(-100000, 0));
            if (x <= -37) {
                neg_min = x;
                assert.is_true(false);
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.equal(neg_min, -37)
}

test "sampled_from draws only from items, covers all items, and validates non-empty" {
    let palette = ["red", "green", "blue"];
    let seen: map<string, bool> = {};

    hegel_with_seed(
        707,
        (tc) -> {
            let color = tc.draw(sampled_from(palette));
            assert.is_true(palette.includes(color));
            seen.set(color, true);
        },
        cases = 60,
    );
    assert.equal(seen.length(), 3);

    let threw = false;
    {
        let empty: int[] = [];
        let _ = sampled_from(empty);
    } catch (e) {
        baml.errors.InvalidArgument => {
            threw = true;
        },
    };
    assert.is_true(threw)
}

test "one_of draws from all branches and shrinks toward earlier branch" {
    let saw_neg = false;
    let saw_pos = false;

    hegel_with_seed(
        808,
        (tc) -> {
            let v = tc.draw(one_of([integers(-10, -1), integers(1, 10)]));
            assert.is_true((v >= -10 && v <= -1) || (v >= 1 && v <= 10));
            if (v < 0) {
                saw_neg = true;
            } else {
                saw_pos = true;
            }
        },
        cases = 80,
    );
    assert.is_true(saw_neg);
    assert.is_true(saw_pos);

    // Always-failing property should shrink to branch 0, smallest magnitude (-1).
    let shrunk_v = 0;
    hegel_with_seed(
        809,
        (tc) -> {
            let v = tc.draw(one_of([integers(-10, -1), integers(1, 10)]));
            shrunk_v = v;
            assert.is_true(false);
        },
        cases = 20,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.equal(shrunk_v, -1)
}

test "optional produces null and non-null values and shrinks appropriately" {
    let saw_null = false;
    let saw_some = false;

    hegel_with_seed(
        909,
        (tc) -> {
            let opt = tc.draw(optional(integers(1, 50)));
            if let v: int = opt {
                assert.is_true(v >= 1 && v <= 50);
                saw_some = true;
            } else {
                saw_null = true;
            }
        },
        cases = 60,
    );
    assert.is_true(saw_null);
    assert.is_true(saw_some);

    // Property failing only for non-null values >= 20 should shrink to 20.
    let shrunk: int? = null;
    hegel_with_seed(
        910,
        (tc) -> {
            let opt = tc.draw(optional(integers(0, 100)));
            if let v: int = opt {
                if (v >= 20) {
                    shrunk = v;
                    assert.is_true(false);
                }
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.equal(shrunk, 20)
}

test "assume and reject filter cases and throw Unsatisfiable when impossible" {
    let accepted = 0;
    hegel_with_seed(
        1001,
        (tc) -> {
            let n = tc.draw(integers(0, 100));
            tc.assume(n % 2 == 0);
            assume(n >= 0);
            assert.equal(n % 2, 0);
            accepted += 1;
        },
        cases = 40,
    );
    assert.equal(accepted, 40);

    let unsat: Unsatisfiable? = null;
    hegel_with_seed(
        1002,
        (tc) -> {
            let _ = tc.draw(integers(0, 10));
            tc.reject();
        },
        cases = 5,
    ) catch (e) {
        Unsatisfiable => {
            unsat = e;
        },
    };
    let u = unsat ?? baml.sys.panic("expected Unsatisfiable");
    assert.equal(u.accepted, 0);
    assert.is_true(u.rejected > 50);
    assert.contains(u.to_string(), "Unsatisfiable property")
}

test "just, permutations, tuples2, and tuples3 work cleanly" {
    let saw_reordered = false;
    hegel_with_seed(
        1101,
        (tc) -> {
            assert.equal(tc.draw(just("const")), "const");

            let perm = tc.draw(permutations([1, 2, 3, 4]));
            assert.equal(perm.length(), 4);
            if (perm != [1, 2, 3, 4]) {
                saw_reordered = true;
            }
            let sorted = [...perm].sort_by_key((x) -> { x });
            assert.equal(sorted, [1, 2, 3, 4]);

            let (let a, let b) = tc.draw(tuples2(integers(0, 5), booleans()));
            assert.is_true(a >= 0 && a <= 5);
            assert.is_true(b || !b);

            let (let x, let y, let z) = tc.draw(
                tuples3(integers(1, 3), strings(1, 2, charset = "a"), just(9)),
            );
            assert.is_true(x >= 1 && x <= 3);
            assert.is_true(y == "a" || y == "aa");
            assert.equal(z, 9);
        },
        cases = 50,
    );
    assert.is_true(saw_reordered)
}

test "Generator map, flat_map, filter, from_fn, and lazy compose cleanly" {
    let even_gen = integers(0, 50).map((n) -> { n * 2 });
    let pair_gen = integers(1, 10).flat_map((lo) -> { integers(lo, 20).map((hi) -> { (lo, hi) }) });
    let odd_gen = integers(0, 50).filter((n) -> { n % 2 == 1 });
    let point_gen = from_fn((tc) -> {
        Point {
            x: tc.draw_silent(integers(-10, 10)),
            y: tc.draw_silent(integers(-10, 10)),
        }
    });
    let lazy_int = lazy(() -> { integers(5, 8) });

    hegel_with_seed(
        1201,
        (tc) -> {
            let even = tc.draw(even_gen);
            assert.equal(even % 2, 0);

            let (let lo, let hi) = tc.draw(pair_gen);
            assert.is_true(lo <= hi);

            let odd = tc.draw(odd_gen);
            assert.equal(odd % 2, 1);

            let pt = tc.draw(point_gen);
            assert.is_true(pt.x >= -10 && pt.x <= 10);
            assert.is_true(pt.y >= -10 && pt.y <= 10);

            let lv = tc.draw(lazy_int);
            assert.is_true(lv >= 5 && lv <= 8);
        },
        cases = 50,
    )
}

test "PropertyFailed reports draws, notes, skips draw_silent, and catches thrown custom errors" {
    let failure: PropertyFailed? = null;
    hegel_with_seed(
        1301,
        (tc) -> {
            let visible = tc.draw(integers(0, 100));
            let hidden = tc.draw_silent(integers(0, 100));
            tc.note(`checked ${visible} with hidden`);
            tc.event("checked");
            tc.event_value("bucket", if (visible >= 15) { "high" } else { "low" });
            if (visible >= 15 && hidden >= 0) {
                throw CustomTestError { code: visible };
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {
            failure = e;
        },
    };

    let f = failure ?? baml.sys.panic("expected PropertyFailed");
    assert.equal(f.seed, 1301);
    assert.equal(f.draws, ["15"]);
    assert.equal(f.notes, ["checked 15 with hidden"]);
    assert.contains(f.message, "custom error 15");
    let rendered = f.to_string();
    assert.contains(rendered, "seed=1301");
    assert.contains(rendered, "Draws:");
    assert.contains(rendered, "Notes:")
}

test "runner validates cases and max_shrink_steps arguments" {
    let bad_cases = false;
    hegel(
        (tc) -> {
            let _ = tc.draw(booleans());
        },
        cases = 0,
    ) catch (e) {
        baml.errors.InvalidArgument => {
            bad_cases = true;
        },
    };
    assert.is_true(bad_cases);

    let bad_shrink = false;
    hegel(
        (tc) -> {
            let _ = tc.draw(booleans());
        },
        max_shrink_steps = -1,
    ) catch (e) {
        baml.errors.InvalidArgument => {
            bad_shrink = true;
        },
    };
    assert.is_true(bad_shrink)
}

test "nested list shrinking reduces both outer and inner lists" {
    let minimal: int[][] = [];
    hegel_with_seed(
        1401,
        (tc) -> {
            let matrix = tc.draw(lists(lists(integers(0, 50), 0, 6), 0, 6));
            let has_big = matrix.some((row) -> { row.some((v) -> { v >= 25 }) });
            if (has_big) {
                minimal = matrix;
                assert.is_true(false);
            }
        },
        cases = 100,
    ) catch (e) {
        PropertyFailed => {},
    };
    assert.equal(minimal, [[25]])
}

test "generator constructors validate empty inputs and invalid length bounds" {
    let errors = 0;

    {
        let _ = strings(0, 5, charset = "");
    } catch (e) {
        baml.errors.InvalidArgument => {
            errors += 1;
        },
    };
    {
        let _ = strings(-1, 5);
    } catch (e) {
        baml.errors.InvalidArgument => {
            errors += 1;
        },
    };
    {
        let _ = strings(6, 3);
    } catch (e) {
        baml.errors.InvalidArgument => {
            errors += 1;
        },
    };
    {
        let _ = bytes(-1, 4);
    } catch (e) {
        baml.errors.InvalidArgument => {
            errors += 1;
        },
    };
    {
        let _ = lists(booleans(), 5, 2);
    } catch (e) {
        baml.errors.InvalidArgument => {
            errors += 1;
        },
    };
    {
        let empty_gens: Generator<int>[] = [];
        let _ = one_of(empty_gens);
    } catch (e) {
        baml.errors.InvalidArgument => {
            errors += 1;
        },
    };

    assert.equal(errors, 6)
}
