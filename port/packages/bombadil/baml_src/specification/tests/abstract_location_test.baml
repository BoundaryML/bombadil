// Property tests for the browser module's `abstractLocation` extractor.
// Port of `lib/bombadil/src/specification/abstract_location_tests.rs`.

const _TRACKING_PARAMETERS: string[] = [
    "_gl",
    "gclid",
    "dclid",
    "gbraid",
    "wbraid",
    "fbclid",
    "msclkid",
    "twclid",
    "yclid",
    "igshid",
    "mc_cid",
    "mc_eid",
    "hsCtaTracking",
];

// Path/fragment word segment: starts with non-hex-id char, followed by up to 8 URL segment chars.
const _SEGMENT_WORDS: string = `[g-zG-Z._~%-][a-zA-Z0-9._~%-]{0,8}`;

// Optional query value word starting with a non-hex-id char.
const _VALUE_WORDS: string = `([g-zG-Z _&=+%#/?.-][ -~]{0,6})?`;

// Query parameter key avoiding tracking prefixes (`utm_`, `_ga`, `_hs`, etc.).
const _KEY_WORDS: string = `[a-cejklnopqrsvxzA-Z0-9 &=+%#][ -~]{0,6}`;

const _HEX_UPPER: string[] = [
    "0",
    "1",
    "2",
    "3",
    "4",
    "5",
    "6",
    "7",
    "8",
    "9",
    "A",
    "B",
    "C",
    "D",
    "E",
    "F",
];

class _PartWord {
    text: string,
}

class _PartId {
    text: string,
}

type _Part = _PartWord | _PartId;

function _part_text(part: _Part) -> string throws never {
    match (part) {
        let w: _PartWord => w.text,
        let id: _PartId => id.text,
    }
}

function _part_abstracted(part: _Part) -> string throws never {
    match (part) {
        let w: _PartWord => w.text,
        _PartId => "#id",
    }
}

class _AbstractLocationHarness {
    rt: boa_js.JsRuntime,
    fn_handle: int,

    function new() -> _AbstractLocationHarness
        throws root.specification.result.SpecificationError | boa_js.JsError
    {
        let bundle_code = root.specification.bundler.bundle_source(`
            import { always } from "@antithesishq/bombadil";
            import { extract } from "@antithesishq/bombadil/browser";
            const title = extract((state) => state.document.title);
            export const titled = always(() => title.current !== "");
        `);
        let rt = boa_js.JsRuntime.new();
        rt.eval(bundle_code);
        let fn_handle = rt.eval_handle(
            `(location) => __bombadilRequire("@antithesishq/bombadil").runtime.extractors.find((extractor) => extractor.name === "abstractLocation").run({ window: { location } })`,
        );
        _AbstractLocationHarness {
            rt: rt,
            fn_handle: fn_handle,
        }
    }

    function run(self, pathname: string, search: string, hash: string) -> baml.json.json
        throws never
    {
        let location: baml.json.json = { "pathname": pathname, "search": search, "hash": hash };
        let res = self.rt.call_handle(self.fn_handle, null, [location]) catch (e) {
            let je: boa_js.JsError => baml.sys.panic(je.to_string()),
        };
        match (res) {
            let v: boa_js.JsValue => v.value,
            boa_js.JsUndefined => baml.sys.panic("abstractLocation returned undefined"),
        }
    }
}

function _is_unreserved_byte(b: int) -> bool throws never {
    (b >= 0x41 && b <= 0x5A)
        || (b >= 0x61 && b <= 0x7A)
        || (b >= 0x30 && b <= 0x39)
        || b == 0x2D
        || b == 0x2E
        || b == 0x5F
        || b == 0x7E
}

function _percent_encode(tc: hegel_test.TestCase, decoded: string) -> string
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let space_as_plus = tc.draw_silent(hegel_test.booleans());
    let encode_all = tc.draw_silent(hegel_test.booleans());
    let utf8 = decoded.to_utf8();
    let out: string[] = [];
    let i = 0;
    let n = utf8.length();
    while (i < n) {
        let b = utf8[i] & 0xFF;
        if (b == 0x20 && space_as_plus) {
            out.push("+");
        } else if (_is_unreserved_byte(b) && !encode_all) {
            out.push(
                string.from_code_points([b]) catch (e) {
                    baml.errors.InvalidArgument => "",
                },
            );
        } else {
            out.push(`%${_HEX_UPPER[b >> 4]}${_HEX_UPPER[b & 0xF]}`);
        }
        i += 1;
    }
    out.join("")
}

function _draw_tracking_pair(
    tc: hegel_test.TestCase,
    prefix_gen: hegel_test.Generator<string>,
    val_gen: hegel_test.Generator<string>,
) -> string throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let key = if (tc.draw_silent(hegel_test.booleans())) {
        tc.draw_silent(hegel_test.sampled_from(_TRACKING_PARAMETERS))
    } else {
        tc.draw_silent(prefix_gen)
    };
    let val = tc.draw_silent(val_gen);
    `${_percent_encode(tc, key)}=${val}`
}

function _build_search(
    tc: hegel_test.TestCase,
    pairs: string[],
    prefix_gen: hegel_test.Generator<string>,
    val_gen: hegel_test.Generator<string>,
) -> string throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let items: string[] = [];
    let index = 0;
    while (index <= pairs.length()) {
        while (tc.draw_silent(hegel_test.booleans())) {
            if (tc.draw_silent(hegel_test.booleans())) {
                items.push(_draw_tracking_pair(tc, prefix_gen, val_gen));
            } else {
                items.push("");
            }
        }
        if let pair: string = pairs.at(index) {
            items.push(pair);
        }
        index += 1;
    }
    if (!items) {
        ""
    } else {
        `?${items.join("&")}`
    }
}

function _draw_part(
    tc: hegel_test.TestCase,
    id_gen: hegel_test.Generator<string>,
    word_gen: hegel_test.Generator<string>,
) -> _Part throws hegel_test.Rejected | baml.errors.InvalidArgument {
    if (tc.draw_silent(hegel_test.booleans())) {
        _PartId {
            text: tc.draw_silent(id_gen),
        }
    } else {
        _PartWord {
            text: tc.draw_silent(word_gen),
        }
    }
}

testset "abstract_location" {
    test "abstract_location_masks_ids_and_drops_tracking_parameters" {
        let harness = _AbstractLocationHarness.new();
        // Numeric ID (1-20 digits) or UUID.
        let id_gen = hegel_test.one_of([
            root.specification.generators.from_regex(`[0-9]{1,20}`),
            root.specification.generators.from_regex(
                `[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}`,
            ),
        ]);
        let seg_word_gen = root.specification.generators.from_regex(_SEGMENT_WORDS);
        let val_word_gen = root.specification.generators.from_regex(_VALUE_WORDS);
        let key_word_gen = root.specification.generators.from_regex(_KEY_WORDS);
        // Tracking parameter prefixes like `utm_source`, `_ga_1`, `_hsenc`.
        let tracking_prefix_gen =
            root.specification.generators.from_regex(`(utm_|_ga|_hs)[a-zA-Z0-9_]{0,8}`);
        // Alphanumeric/URL-safe tracking parameter value.
        let tracking_val_gen = root.specification.generators.from_regex(`[a-zA-Z0-9%+=._-]{0,8}`);

        hegel_test.hegel(
            (tc) -> {
                let seg_count = tc.draw_silent(hegel_test.integers(0, 4));
                let segments: _Part[] = [];
                let si = 0;
                while (si < seg_count) {
                    segments.push(_draw_part(tc, id_gen, seg_word_gen));
                    si += 1;
                }

                let frag_count = tc.draw_silent(hegel_test.integers(0, 3));
                let fragment: _Part[] = [];
                let fi = 0;
                while (fi < frag_count) {
                    fragment.push(_draw_part(tc, id_gen, seg_word_gen));
                    fi += 1;
                }

                let param_count = tc.draw_silent(hegel_test.integers(0, 4));
                let parameters: (string, _Part?)[] = [];
                let pi = 0;
                while (pi < param_count) {
                    let key = tc.draw_silent(key_word_gen);
                    let val: _Part? = if (tc.draw_silent(hegel_test.booleans())) {
                        _draw_part(tc, id_gen, val_word_gen)
                    } else {
                        null
                    };
                    parameters.push((key, val));
                    pi += 1;
                }

                let path_parts: string[] = [];
                for (let seg in segments) {
                    path_parts.push("/");
                    if (tc.draw_silent(hegel_test.booleans())) {
                        path_parts.push("/");
                    }
                    path_parts.push(_part_text(seg));
                }
                if (!segments || tc.draw_silent(hegel_test.booleans())) {
                    path_parts.push("/");
                }
                let pathname = path_parts.join("");

                let hash_parts: string[] = [];
                let hi = 0;
                for (let seg in fragment) {
                    if (hi == 0) {
                        hash_parts.push("#/");
                    } else {
                        hash_parts.push("/");
                    }
                    hash_parts.push(_part_text(seg));
                    hi += 1;
                }
                let hash = hash_parts.join("");

                let pairs = parameters.map((entry) -> {
                    let (let k, let v) = entry;
                    if let part: _Part = v {
                        `${_percent_encode(tc, k)}=${_percent_encode(tc, _part_text(part))}`
                    } else {
                        _percent_encode(tc, k)
                    }
                });
                let search = _build_search(tc, pairs, tracking_prefix_gen, tracking_val_gen);
                tc.note(`location: ${pathname}${search}${hash}`);

                let query_pairs: (string, string)[] = parameters.map((entry) -> {
                    let (let k, let v) = entry;
                    let abs_v = if let part: _Part = v {
                        _part_abstracted(part)
                    } else {
                        ""
                    };
                    (k, abs_v)
                });
                query_pairs.sort_by((a, b) -> {
                    let c = a.0.cmp(b.0);
                    if (c != baml.ops.Ordering.Equal) {
                        c
                    } else {
                        a.1.cmp(b.1)
                    }
                });
                let query_json: baml.json.json[] = query_pairs.map((p) -> {
                    let pair_arr: baml.json.json[] = [p.0, p.1];
                    let as_j: baml.json.json = pair_arr;
                    as_j
                });

                let abs_segs = segments.map((p) -> { _part_abstracted(p) }).join("/");
                let abs_hash = if (!fragment) {
                    ""
                } else {
                    `#/${fragment.map((p) -> { _part_abstracted(p) }).join("/")}`
                };
                let expected: baml.json.json = {
                    "pathname": `/${abs_segs}`,
                    "hash": abs_hash,
                    "query": query_json,
                };

                assert.equal(harness.run(pathname, search, hash), expected);
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "abstract_location_ignores_tracking_parameters_in_any_query" {
        let harness = _AbstractLocationHarness.new();
        // Arbitrary query token including malformed escapes, repeated `=`, empty keys.
        let pair_gen = root.specification.generators.from_regex(`[a-zA-Z0-9%+=_. -]{0,8}`);
        // Optional pathname starting with `/` followed by up to 10 printable ASCII chars.
        let path_gen =
            hegel_test.optional(root.specification.generators.from_regex(`/[ -~]{0,10}`));
        // Tracking parameter prefixes like `utm_source`, `_ga_1`, `_hsenc`.
        let tracking_prefix_gen =
            root.specification.generators.from_regex(`(utm_|_ga|_hs)[a-zA-Z0-9_]{0,8}`);
        // Alphanumeric/URL-safe tracking parameter value.
        let tracking_val_gen = root.specification.generators.from_regex(`[a-zA-Z0-9%+=._-]{0,8}`);

        hegel_test.hegel(
            (tc) -> {
                let pairs = tc.draw(hegel_test.lists(pair_gen, 0, 5));
                let pathname = tc.draw(path_gen) ?? "/";
                let plain = if (!pairs) { "" } else { `?${pairs.join("&")}` };
                let tracked = _build_search(tc, pairs, tracking_prefix_gen, tracking_val_gen);
                tc.note(`tracked: ${tracked}`);

                assert.equal(
                    harness.run(pathname, tracked, ""),
                    harness.run(pathname, plain, ""),
                );
            },
            cases = 50,
        );
        assert.is_true(true)
    }
}
