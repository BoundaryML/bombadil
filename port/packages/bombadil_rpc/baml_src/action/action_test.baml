// Unit and property tests for `action.baml`.
// Port of `lib/bombadil-rpc/src/action.rs` `mod tests`.

function _wrap_template(leaf: ExternalActionTemplate) -> ExternalActionTemplate throws never {
    ExternalActionTemplate.object({
        "op": ExternalActionTemplate.array([ExternalActionTemplate.literal(null), leaf]),
    })
}

function _wrap_json(value: baml.json.json, wrappers: bool[]) -> baml.json.json throws never {
    let cur = value;
    for (let is_array in wrappers) {
        if (is_array) {
            cur = [null, cur];
        } else {
            cur = { "nested": cur };
        }
    }
    cur
}

function _unwrap_json(value: baml.json.json, wrappers: bool[]) -> baml.json.json throws never {
    let cur = value;
    let i = wrappers.length() - 1;
    while (i >= 0) {
        if (wrappers[i]) {
            cur = match (cur) {
                let arr: baml.json.json[] => arr[1],
                _ => baml.sys.panic("expected array"),
            };
        } else {
            cur = match (cur) {
                let obj: map<string, baml.json.json> => obj["nested"],
                _ => baml.sys.panic("expected object"),
            };
        }
        i -= 1;
    }
    cur
}

testset "action" {
    test "nested_containment_respects_both_endpoints" {
        hegel_test.hegel(
            (tc) -> {
                let a = tc.draw(hegel_test.integers(0, 1_000_000)) + 0n;
                let b = tc.draw(hegel_test.integers(0, 1_000_000)) + 0n;
                let lo = if (a < b) { a } else { b };
                let hi = if (a > b) { a } else { b };
                let range = bombadil.render.RangeInclusive.new(lo, hi);
                let outer = _wrap_template(ExternalActionTemplate.integer(range));
                let seed = tc.draw(hegel_test.integers(0, 1_000_000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                let extra = tc.draw(hegel_test.integers(0, 1_000_000)) + 0n;
                let below = if (lo > 0n) {
                    lo - 1n
                } else {
                    18_446_744_073_709_551_615n
                };
                let above = hi + 1n;
                let probes: bigint[] = [a, b, extra, below, above];
                for (let x in probes) {
                    let in_range = lo <= x && x <= hi;
                    let inner_lit = _wrap_template(ExternalActionTemplate.literal(_u64_to_json(x)));
                    let inner_int = _wrap_template(
                        ExternalActionTemplate.integer(bombadil.render.RangeInclusive.new(x, x)),
                    );
                    for (let inner in [inner_lit, inner_int]) {
                        assert.equal(outer.contains(inner), in_range);
                        assert.equal(outer.accepts(inner.generate(rng)), in_range);
                    }
                }
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "nested_templates_generate_and_accept_only_matching_values" {
        hegel_test.hegel(
            (tc) -> {
                let min = tc.draw(hegel_test.integers(1, 1000));
                let max = min + tc.draw(hegel_test.integers(0, 1000));
                let length = tc.draw(hegel_test.integers(0, 8));
                let literal = tc.draw(hegel_test.text(min_len = 0, max_len = 16));
                let wrappers = tc.draw(hegel_test.lists(hegel_test.booleans(), 0, 6));
                let leaf_spec: baml.json.json = {
                    "id": literal,
                    "x": { "$generate": { "Integer": [min, max] } },
                    "text": { "$generate": { "String": { "Text": [length, length] } } },
                    "tags": [
                        1,
                        { "$generate": { "Float": [min * 1.0 / 4.0, max * 1.0 / 4.0] } },
                    ],
                };
                let template =
                    ExternalActionTemplate.from_generated(_wrap_json(leaf_spec, wrappers));
                let seed = tc.draw(hegel_test.integers(0, 1_000_000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                let generated = template.generate(rng);
                let leaf = match (_unwrap_json(generated.value, wrappers)) {
                    let obj: map<string, baml.json.json> => obj,
                    _ => baml.sys.panic("expected object leaf"),
                };
                assert.equal(leaf["id"], literal);
                let x_val = _json_as_u64(leaf["x"]) ?? baml.sys.panic("expected u64 x");
                assert.is_true((min + 0n) <= x_val && x_val <= (max + 0n));
                let text_val = match (leaf["text"]) {
                    let s: string => s,
                    _ => baml.sys.panic("expected string text"),
                };
                assert.equal(text_val.length(), length);
                let tags = match (leaf["tags"]) {
                    let arr: baml.json.json[] => arr,
                    _ => baml.sys.panic("expected array tags"),
                };
                assert.equal(tags[0], 1);
                let flt_val = _json_as_f64(tags[1]) ?? baml.sys.panic("expected float tag");
                assert.is_true(min * 1.0 / 4.0 <= flt_val && flt_val <= max * 1.0 / 4.0);

                let repeated_a = "a".repeat(length);
                for (let x in [min - 1, min, max, max + 1]) {
                    let value: map<string, baml.json.json> = {
                        "id": literal,
                        "x": x,
                        "text": repeated_a,
                        "tags": [1, min * 1.0 / 4.0],
                    };
                    assert.equal(
                        template.accepts(ExternalAction.new(_wrap_json(value, wrappers))),
                        min <= x && x <= max,
                    );
                    let extra: map<string, baml.json.json> = {
                        "id": literal,
                        "x": x,
                        "text": repeated_a,
                        "tags": [1, min * 1.0 / 4.0],
                        "extra": 0,
                    };
                    let wrongs: baml.json.json[] = [null, { "x": x }, extra];
                    for (let wrong in wrongs) {
                        assert.is_true(
                            !template.accepts(ExternalAction.new(_wrap_json(wrong, wrappers))),
                        );
                    }
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "rejects_generate_leaf_with_other_keys" {
        let failed = {
            ExternalActionTemplate.from_generated({
                "$generate": { "Integer": [1, 2] },
                "other": 2,
            });
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        assert.is_true(failed)
    }

    test "format_json_roundtrip_and_category_hash" {
        let tmpl = ExternalActionTemplate.from_generated({
            "b": { "$generate": { "Integer": [1, 10] } },
            "a": [
                "Reset",
                { "$generate": { "Float": [0.5, 1.5] } },
                { "$generate": { "String": "Email" } },
            ],
        });
        assert.equal(
            tmpl.format(),
            `{"a":["Reset",<float 0.5..=1.5>,<email>],"b":<integer 1..=10>}`,
        );

        let encoded = baml.json.stringify(tmpl);
        let decoded = baml.json.decode<ExternalActionTemplate>(encoded);
        assert.equal(decoded, tmpl);

        let k1 = bombadil.model.action_key<ExternalAction, ExternalActionTemplate>(tmpl);
        let k2 = bombadil.model.action_key<ExternalAction, ExternalActionTemplate>(decoded);
        assert.equal(k1, k2);

        // Distinct float ranges have distinct category hashes.
        let f1 = ExternalActionTemplate.float_range(bombadil.render.RangeInclusive.new(0.0, 1.0));
        let f2 = ExternalActionTemplate.float_range(bombadil.render.RangeInclusive.new(0.0, 2.0));
        let kf1 = bombadil.model.action_key<ExternalAction, ExternalActionTemplate>(f1);
        let kf2 = bombadil.model.action_key<ExternalAction, ExternalActionTemplate>(f2);
        assert.is_true(kf1 != kf2)
    }
}
