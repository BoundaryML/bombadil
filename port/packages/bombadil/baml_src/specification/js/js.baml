// JavaScript runtime bridge types, formula syntax conversion, JS range/generator
// decoding, and lone UTF-16 surrogate helpers.
// Port of `lib/bombadil/src/specification/js.rs`.

/// Handle to a JavaScript thunk function registered in `boa_js.JsRuntime`.
class RuntimeFunction {
    func_id: int,
    pretty: string,
    _runtime: boa_js.JsRuntime?,

    function new(func_id: int, pretty: string, runtime: boa_js.JsRuntime? = null) -> RuntimeFunction
        throws never
    {
        RuntimeFunction {
            func_id: func_id,
            pretty: pretty,
            _runtime: runtime,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.pretty
        }
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            if let rt: boa_js.JsRuntime = self._runtime {
                rt.release_handle(self.func_id);
            }
        }
    }
}

/// Converts an optional millisecond count from JS into `baml.time.Duration?`.
function optional_duration_from_millis(millis: int?) -> baml.time.Duration?
    throws root.specification.result.SpecificationError
{
    let ms = millis ?? return null;
    if (ms < 0) {
        throw root.specification.result.SpecificationError.other(`milliseconds is negative: ${ms}`);
    }
    baml.time.Duration.from_milliseconds(ms + 0n)
}

/// Converts a `boa_js.JsFormula` tree into an LTL `Syntax<RuntimeFunction, baml.time.Duration>`.
function syntax_from_js_formula(
    formula: boa_js.JsFormula,
    runtime: boa_js.JsRuntime? = null,
) -> bombadil_ltl.syntax.Syntax<RuntimeFunction, baml.time.Duration>
    throws root.specification.result.SpecificationError
{
    match (formula) {
        let p: boa_js.FormulaPure => bombadil_ltl.syntax.Pure {
            value: p.value,
            pretty: p.pretty,
        },
        let t: boa_js.FormulaThunk => bombadil_ltl.syntax.Thunk {
            func: RuntimeFunction.new(t.func_id, t.pretty, runtime = runtime),
        },
        let n: boa_js.FormulaNot => bombadil_ltl.syntax.Not {
            subformula: syntax_from_js_formula(n.subformula, runtime = runtime),
        },
        let a: boa_js.FormulaAnd => bombadil_ltl.syntax.And {
            left: syntax_from_js_formula(a.left, runtime = runtime),
            right: syntax_from_js_formula(a.right, runtime = runtime),
        },
        let o: boa_js.FormulaOr => bombadil_ltl.syntax.Or {
            left: syntax_from_js_formula(o.left, runtime = runtime),
            right: syntax_from_js_formula(o.right, runtime = runtime),
        },
        let i: boa_js.FormulaImplies => bombadil_ltl.syntax.Implies {
            left: syntax_from_js_formula(i.left, runtime = runtime),
            right: syntax_from_js_formula(i.right, runtime = runtime),
        },
        let nx: boa_js.FormulaNext => bombadil_ltl.syntax.Next {
            subformula: syntax_from_js_formula(nx.subformula, runtime = runtime),
        },
        let al: boa_js.FormulaAlways => bombadil_ltl.syntax.Always {
            subformula: syntax_from_js_formula(al.subformula, runtime = runtime),
            bound: optional_duration_from_millis(al.bound_millis),
        },
        let ev: boa_js.FormulaEventually => bombadil_ltl.syntax.Eventually {
            subformula: syntax_from_js_formula(ev.subformula, runtime = runtime),
            bound: optional_duration_from_millis(ev.bound_millis),
        },
    }
}

/// Replaces lone UTF-16 surrogate escapes (`\ud800`..`\udfff`) in JSON text
/// with `\ufffd`, returning `null` if none are present.
function replace_lone_surrogates(json_text: string) -> string? throws never {
    boa_js.replace_lone_surrogates(json_text)
}

/// Formats console log arguments separated by single spaces.
function format_console_args(args: string[]) -> string throws never {
    args.join(" ")
}

// ============================================================================
// JsRange, JsCharSetEntry, JsStringGenerator
// ============================================================================

/// Error raised when converting JS range or string-generator values into typed internal forms.
class JsConversionError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

class JsRangeFixed {
    value: float,
}

class JsRangePair {
    start: float,
    end: float,
}

type JsRangeKind = JsRangeFixed | JsRangePair;

const _U8_MAX: int = 255;
const _U16_MAX: int = 65535;
const _U32_MAX: int = 4294967295;
const _U64_MAX_F: float = 18446744073709551615.0;

function _is_negative_or_neg_zero(x: float) -> bool throws never {
    x < 0.0 || (x == 0.0 && x.signum() < 0.0)
}

function _cast_unsigned_int(x: float, label: string, max_val: int) -> int throws JsConversionError {
    if (!x.is_finite()) {
        throw JsConversionError {
            message: `${label} has to be a finite number`,
        };
    }
    if (_is_negative_or_neg_zero(x)) {
        throw JsConversionError {
            message: `${label} must not be negative`,
        };
    }
    if (x.fract() != 0.0) {
        throw JsConversionError {
            message: `${label} must not have a fractional part`,
        };
    }
    if (x > max_val * 1.0) {
        throw JsConversionError {
            message: `${label} out of range: ${x}`,
        };
    }
    let iv = x.itrunc() catch (e) {
        baml.errors.InvalidArgument => throw JsConversionError {
            message: `${label} out of range: ${x}`,
        },
    };
    if (iv < 0 || iv > max_val) {
        throw JsConversionError {
            message: `${label} out of range: ${x}`,
        };
    }
    iv
}

function _cast_unsigned_u64(x: float, label: string) -> bigint throws JsConversionError {
    if (!x.is_finite()) {
        throw JsConversionError {
            message: `${label} has to be a finite number`,
        };
    }
    if (_is_negative_or_neg_zero(x)) {
        throw JsConversionError {
            message: `${label} must not be negative`,
        };
    }
    if (x.fract() != 0.0) {
        throw JsConversionError {
            message: `${label} must not have a fractional part`,
        };
    }
    if (x > _U64_MAX_F) {
        throw JsConversionError {
            message: `${label} out of range: ${x}`,
        };
    }
    // For values within signed 64-bit range use itrunc; above 2^63-1 split cleanly.
    if (x <= 9007199254740992.0) {
        let iv = x.itrunc() catch (e) {
            baml.errors.InvalidArgument => throw JsConversionError {
                message: `${label} out of range: ${x}`,
            },
        };
        return iv + 0n;
    }
    let scale = 4294967296.0;
    let hi_f = (x / scale).floor();
    let lo_f = x - hi_f * scale;
    let hi = hi_f.itrunc() catch (e) {
        baml.errors.InvalidArgument => throw JsConversionError {
            message: `${label} out of range: ${x}`,
        },
    };
    let lo = lo_f.itrunc() catch (e) {
        baml.errors.InvalidArgument => throw JsConversionError {
            message: `${label} out of range: ${x}`,
        },
    };
    ((hi + 0n) << 32) + (lo + 0n)
}

function _cast_non_negative_f64(x: float, label: string) -> float throws JsConversionError {
    if (!x.is_finite()) {
        throw JsConversionError {
            message: `${label} has to be a finite number`,
        };
    }
    if (_is_negative_or_neg_zero(x)) {
        throw JsConversionError {
            message: `${label} must not be negative`,
        };
    }
    x
}

function _json_to_float(j: baml.json.json) -> float throws baml.json.DecodeError {
    match (j) {
        let f: float => f,
        let i: int => i * 1.0,
        let bi: bigint => float.parse(bi.to_string()) catch (e) {
            baml.errors.ParseError => throw _decode_error(`cannot convert ${bi} to number`),
        },
        _ => throw _decode_error(`expected JSON number, got ${string.from(j)}`),
    }
}

function _decode_error(message: string) -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: "",
    }
}

/// JavaScript range value serialized as either a single number `x` or a 2-tuple `[start, end]`.
class JsRange {
    kind: JsRangeKind,

    function fixed(value: float) -> JsRange throws never {
        JsRange {
            kind: JsRangeFixed { value: value },
        }
    }

    function pair(start: float, end: float) -> JsRange throws never {
        JsRange {
            kind: JsRangePair {
                start: start,
                end: end,
            },
        }
    }

    function from_int_range(range: root.render.RangeInclusive<int>) -> JsRange throws never {
        JsRange.pair(range.start * 1.0, range.end * 1.0)
    }

    function _to_unsigned_range(self, max_val: int) -> root.render.RangeInclusive<int>
        throws JsConversionError
    {
        match (self.kind) {
            let f: JsRangeFixed => {
                let x = _cast_unsigned_int(f.value, "value", max_val);
                root.render.RangeInclusive.new(x, x)
            },
            let p: JsRangePair => {
                let start = _cast_unsigned_int(p.start, "start", max_val);
                let end = _cast_unsigned_int(p.end, "end", max_val);
                if (start > end) {
                    throw JsConversionError {
                        message: "start must be <= end",
                    };
                }
                root.render.RangeInclusive.new(start, end)
            },
        }
    }

    function to_u8_range(self) -> root.render.RangeInclusive<int> throws JsConversionError {
        self._to_unsigned_range(_U8_MAX)
    }

    function to_u16_range(self) -> root.render.RangeInclusive<int> throws JsConversionError {
        self._to_unsigned_range(_U16_MAX)
    }

    function to_u32_range(self) -> root.render.RangeInclusive<int> throws JsConversionError {
        self._to_unsigned_range(_U32_MAX)
    }

    function to_u64_range(self) -> root.render.RangeInclusive<bigint> throws JsConversionError {
        match (self.kind) {
            let f: JsRangeFixed => {
                let x = _cast_unsigned_u64(f.value, "value");
                root.render.RangeInclusive.new(x, x)
            },
            let p: JsRangePair => {
                let start = _cast_unsigned_u64(p.start, "start");
                let end = _cast_unsigned_u64(p.end, "end");
                if (start > end) {
                    throw JsConversionError {
                        message: "start must be <= end",
                    };
                }
                root.render.RangeInclusive.new(start, end)
            },
        }
    }

    function to_f64_range(self) -> root.render.RangeInclusive<float> throws JsConversionError {
        match (self.kind) {
            let f: JsRangeFixed => {
                let x = _cast_non_negative_f64(f.value, "value");
                root.render.RangeInclusive.new(x, x)
            },
            let p: JsRangePair => {
                let start = _cast_non_negative_f64(p.start, "low part of interval");
                let end = _cast_non_negative_f64(p.end, "high part of interval");
                if (start > end) {
                    throw JsConversionError {
                        message: "low part must be less than or equal to high part of interval",
                    };
                }
                root.render.RangeInclusive.new(start, end)
            },
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            match (self.kind) {
                let f: JsRangeFixed => f.value,
                let p: JsRangePair => [p.start, p.end],
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            match (j) {
                let arr: baml.json.json[] => {
                    if (arr.length() != 2) {
                        throw _decode_error("expected a 2-element array for JsRange");
                    }
                    JsRange.pair(_json_to_float(arr[0]), _json_to_float(arr[1]))
                },
                _ => JsRange.fixed(_json_to_float(j)),
            }
        }
    }
}

class JsCharSetEntryRange {
    range: JsRange,
}

class JsCharSetEntryLiteral {
    value: string,
}

type JsCharSetEntryKind = JsCharSetEntryRange | JsCharSetEntryLiteral;

/// JavaScript charset entry (`{ Range: JsRange }` or `{ Literal: string }`).
class JsCharSetEntry {
    kind: JsCharSetEntryKind,

    function range(r: JsRange) -> JsCharSetEntry throws never {
        JsCharSetEntry {
            kind: JsCharSetEntryRange { range: r },
        }
    }

    function literal(s: string) -> JsCharSetEntry throws never {
        JsCharSetEntry {
            kind: JsCharSetEntryLiteral { value: s },
        }
    }

    function to_charset_entry(self) -> root.specification.generators.CharSetEntry
        throws JsConversionError
    {
        match (self.kind) {
            let r: JsCharSetEntryRange => {
                let u32_range = r.range.to_u32_range();
                let char_range = root.specification.generators.CharRange.try_from_range(
                    u32_range.start,
                    u32_range.end,
                ) catch (e) {
                    let ce: root.specification.generators.CharRangeError => throw JsConversionError {
                        message: ce.message,
                    },
                };
                root.specification.generators.CharSetEntry.range(char_range)
            },
            let lit: JsCharSetEntryLiteral =>
                root.specification.generators.CharSetEntry.literal(lit.value),
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let r: JsCharSetEntryRange => ({ "Range": baml.json.from(r.range) }),
                let lit: JsCharSetEntryLiteral => ({ "Literal": lit.value }),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = match (j) {
                let m: map<string, baml.json.json> => m,
                _ => throw _decode_error("expected object for JsCharSetEntry"),
            };
            if (obj.has("Range")) {
                return JsCharSetEntry.range(baml.json.to<JsRange>(obj["Range"]));
            }
            if (obj.has("Literal")) {
                return JsCharSetEntry.literal(baml.json.to<string>(obj["Literal"]));
            }
            throw _decode_error("expected `Range` or `Literal` in JsCharSetEntry");
        }
    }
}

class JsStringGeneratorText {
    length: JsRange,
}

class JsStringGeneratorEmail {}

class JsStringGeneratorRegexp {
    pattern: string,
}

class JsStringGeneratorCharSet {
    entries: JsCharSetEntry[],
}

type JsStringGeneratorKind = JsStringGeneratorText
    | JsStringGeneratorEmail
    | JsStringGeneratorRegexp
    | JsStringGeneratorCharSet;

/// JavaScript string generator representation returned by specification action generators
/// (`"Email"`, `{ Text: JsRange }`, `{ Regexp: string }`, `{ CharSet: JsCharSetEntry[] }`).
class JsStringGenerator {
    kind: JsStringGeneratorKind,

    function text(length: JsRange) -> JsStringGenerator throws never {
        JsStringGenerator {
            kind: JsStringGeneratorText { length: length },
        }
    }

    function email() -> JsStringGenerator throws never {
        JsStringGenerator {
            kind: JsStringGeneratorEmail {},
        }
    }

    function regexp(pattern: string) -> JsStringGenerator throws never {
        JsStringGenerator {
            kind: JsStringGeneratorRegexp { pattern: pattern },
        }
    }

    function charset(entries: JsCharSetEntry[]) -> JsStringGenerator throws never {
        JsStringGenerator {
            kind: JsStringGeneratorCharSet {
                entries: [...entries],
            },
        }
    }

    function to_string_generator(self) -> root.specification.generators.StringGenerator
        throws JsConversionError
    {
        match (self.kind) {
            let t: JsStringGeneratorText =>
                root.specification.generators.StringGenerator.text(t.length.to_u16_range()),
            JsStringGeneratorEmail => root.specification.generators.StringGenerator.email(),
            let re: JsStringGeneratorRegexp =>
                root.specification.generators.StringGenerator.regexp(re.pattern),
            let cs: JsStringGeneratorCharSet => {
                let converted = cs.entries.map((entry) -> { entry.to_charset_entry() });
                root.specification.generators.StringGenerator.charset(converted)
            },
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let t: JsStringGeneratorText => ({ "Text": baml.json.from(t.length) }),
                JsStringGeneratorEmail => "Email",
                let re: JsStringGeneratorRegexp => ({ "Regexp": re.pattern }),
                let cs: JsStringGeneratorCharSet => ({ "CharSet": baml.json.from(cs.entries) }),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            match (j) {
                let s: string if s == "Email" => return JsStringGenerator.email(),
                _ => {},
            }
            let obj = match (j) {
                let m: map<string, baml.json.json> => m,
                _ => throw _decode_error("expected object or `Email` for JsStringGenerator"),
            };
            if (obj.has("Text")) {
                return JsStringGenerator.text(baml.json.to<JsRange>(obj["Text"]));
            }
            if (obj.has("Regexp")) {
                return JsStringGenerator.regexp(baml.json.to<string>(obj["Regexp"]));
            }
            if (obj.has("CharSet")) {
                return JsStringGenerator.charset(baml.json.to<JsCharSetEntry[]>(obj["CharSet"]));
            }
            throw _decode_error("expected `Text`, `Email`, `Regexp`, or `CharSet`");
        }
    }
}

// ============================================================================
// Tests (matching lib/bombadil/src/specification/js.rs)
// ============================================================================

function _utf16_to_lossy_string(units: int[]) -> string throws never {
    let cps: int[] = [];
    let i = 0;
    let n = units.length();
    while (i < n) {
        let u = units[i];
        if (u >= 0xD800 && u <= 0xDBFF) {
            if (i + 1 < n) {
                let next = units[i + 1];
                if (next >= 0xDC00 && next <= 0xDFFF) {
                    let combined = 0x10000 + ((u - 0xD800) << 10) + (next - 0xDC00);
                    cps.push(combined);
                    i += 2;
                    continue;
                }
            }
            cps.push(0xFFFD);
            i += 1;
        } else if (u >= 0xDC00 && u <= 0xDFFF) {
            cps.push(0xFFFD);
            i += 1;
        } else {
            cps.push(u);
            i += 1;
        }
    }
    string.from_code_points(cps) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

function _test_js_expr(tc: hegel_test.TestCase, depth: int) -> string
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let kinds = if (depth == 0) { 3 } else { 9 };
    match (tc.draw(hegel_test.integers(0, kinds))) {
        0 => tc.draw(hegel_test.sampled_from([
            "null",
            "undefined",
            "true",
            "NaN",
            "-0",
            "2 ** 40",
            "1.5",
            "() => 1",
            "new Date(0)",
            "new String('ab')",
            "new Uint8Array([1, 2])",
            "new Map([[1, 2]])",
            "({ toJSON() { return 1 } })",
            "(() => { const a = { b: [] }; a.b.push(a); return a })()",
        ])),
        1 => `${tc.draw(hegel_test.integers(-100000, 100000))}`,
        2 => `(${tc.draw(hegel_test.floats(-1e6, 1e6))})`,
        3 => baml.json.stringify(tc.draw(hegel_test.text())) catch (e) {
            baml.json.SerializationError => `""`,
        },
        4 => {
            let count = tc.draw(hegel_test.integers(0, 4));
            let parts: string[] = [];
            let i = 0;
            while (i < count) {
                if (tc.draw(hegel_test.booleans())) {
                    parts.push(_test_js_expr(tc, depth - 1));
                } else {
                    parts.push("");
                }
                i += 1;
            }
            `[${parts.join(",")},]`
        },
        5 | 6 => {
            let count = tc.draw(hegel_test.integers(0, 4));
            let members: string[] = [];
            let i = 0;
            while (i < count) {
                match (tc.draw(hegel_test.integers(0, 2))) {
                    0 => {
                        let k = tc.draw(hegel_test.sampled_from([
                            "10",
                            "9",
                            "1",
                            "3000000000",
                            "70000",
                            "'01'",
                            "'length'",
                            "'b'",
                            "'a'",
                        ]));
                        members.push(`[${k}]: ${_test_js_expr(tc, depth - 1)}`);
                    },
                    1 => {
                        let k = baml.json.stringify(tc.draw(hegel_test.text())) catch (e) {
                            baml.json.SerializationError => `""`,
                        };
                        members.push(`[${k}]: ${_test_js_expr(tc, depth - 1)}`);
                    },
                    _ => {
                        members.push("get g() { return 1 }");
                    },
                }
                i += 1;
            }
            `({${members.join(",")}})`
        },
        7 => `((shared) => [shared, shared])(${_test_js_expr(tc, depth - 1)})`,
        8 =>
            `((object) => { delete object.a; delete object[9]; object.a = 1; object[9] = 2; return object })(Object(${_test_js_expr(
                tc,
                depth - 1,
            )}))`,
        _ => `new Proxy(Object(${_test_js_expr(tc, depth - 1)}), {})`,
    }
}

testset "js" {
    test "to_json_lossy_handles_arbitrary_js_expressions" {
        let rt = boa_js.JsRuntime.new();
        hegel_test.hegel(
            (tc) -> {
                let source = _test_js_expr(tc, 2);
                let res: boa_js.JsEvalResult? = rt.eval_value(source) catch (e) {
                    boa_js.JsError => null,
                };
                if let val: boa_js.JsValue = res {
                    // Any converted JSON value must round-trip cleanly through BAML JSON.
                    let encoded = baml.json.stringify(val.value);
                    assert.is_true(encoded.length() > 0);
                }
            },
            cases = 80,
        );
        assert.is_true(true)
    }

    test "to_json_lossy_replaces_lone_surrogates" {
        let rt = boa_js.JsRuntime.new();
        let unit_gen = hegel_test.one_of([
            hegel_test.integers(0, 65535),
            hegel_test.integers(0xD800, 0xDFFF),
        ]);
        hegel_test.hegel(
            (tc) -> {
                let units = tc.draw(hegel_test.lists(unit_gen, 0, 12));
                let lossy = _utf16_to_lossy_string(units);
                let codes_list = units.map((u) -> { `${u}` }).join(",");
                let script = `(() => { const s = String.fromCharCode(${codes_list}); const o = Object.create(null); o[s] = s; return [s, o]; })()`;
                let actual = rt.eval_json(script) catch (e) {
                    let je: boa_js.JsError => baml.sys.panic(je.to_string()),
                };
                let expected_obj: map<string, baml.json.json> = {};
                expected_obj.set(lossy, lossy);
                let expected: baml.json.json = [lossy, expected_obj];
                assert.equal(actual, expected);
            },
            cases = 80,
        );
        assert.is_true(true)
    }

    test "json_parse_accepts_lone_surrogates" {
        let rt = boa_js.JsRuntime.new();
        let script = `
            (() => {
              const half = String.fromCharCode(0xd83d);
              const attempt = (run) => {
                try { return run(); } catch (error) { return error.name; }
              };
              let revived = 0;
              let thrown = 0;
              const coerced = {
                toString() { revived += 10; return JSON.stringify(half); },
              };
              return JSON.stringify([
                JSON.parse(JSON.stringify(half)),
                JSON.parse(JSON.stringify({ [half]: [half + "x"] })),
                JSON.parse('"' + half + '"'),
                JSON.parse(JSON.stringify([half]), (_key, value) => {
                  revived += 1;
                  return value;
                }),
                revived,
                JSON.parse('{"a": [1, "b"]}'),
                attempt(() => JSON.parse('{"a": ')),
                attempt(() => JSON.parse("[1]", () => {
                  thrown += 1;
                  throw new RangeError();
                })),
                thrown,
                JSON.parse(new String(JSON.stringify(half))),
                JSON.parse(coerced),
                revived,
                JSON.parse.name,
                JSON.parse.length,
              ]).replaceAll(String.fromCharCode(0xfffd), "<U+FFFD>");
            })()
        `;
        let result = rt.eval_string(script);
        assert.equal(
            result,
            `["<U+FFFD>",{"<U+FFFD>":["<U+FFFD>x"]},"<U+FFFD>",["<U+FFFD>"],2,{"a":[1,"b"]},"SyntaxError","RangeError",1,"<U+FFFD>","<U+FFFD>",12,"parse",2]`,
        )
    }

    test "js_range_and_string_generator_conversions" {
        assert.equal(
            JsRange.fixed(5.0).to_u16_range(),
            root.render.RangeInclusive.new(5, 5),
        );
        assert.equal(
            JsRange.pair(1.0, 10.0).to_u32_range(),
            root.render.RangeInclusive.new(1, 10),
        );
        assert.equal(
            JsRange.pair(0.5, 2.5).to_f64_range(),
            root.render.RangeInclusive.new(0.5, 2.5),
        );

        let err_neg = {
            JsRange.fixed(-0.0).to_u16_range();
            ""
        } catch (e) {
            let ce: JsConversionError => ce.message,
        };
        assert.equal(err_neg, "value must not be negative");

        let err_frac = {
            JsRange.fixed(1.5).to_u16_range();
            ""
        } catch (e) {
            let ce: JsConversionError => ce.message,
        };
        assert.equal(err_frac, "value must not have a fractional part");

        let err_order = {
            JsRange.pair(5.0, 2.0).to_u16_range();
            ""
        } catch (e) {
            let ce: JsConversionError => ce.message,
        };
        assert.equal(err_order, "start must be <= end");

        let err_f64_order = {
            JsRange.pair(5.0, 2.0).to_f64_range();
            ""
        } catch (e) {
            let ce: JsConversionError => ce.message,
        };
        assert.equal(
            err_f64_order,
            "low part must be less than or equal to high part of interval",
        );

        let js_gen = baml.json.to<JsStringGenerator>({
            "CharSet": [{ "Range": [65, 90] }, { "Literal": "\r" }],
        });
        let converted = js_gen.to_string_generator();
        assert.is_true(converted.accepts("A"));
        assert.is_true(converted.accepts("\r"));
        assert.is_true(!converted.accepts("a"))
    }

    test "runtime_function_identity_equality_and_cleanup_releases_handles" {
        let rt = boa_js.JsRuntime.new();
        rt.eval("globalThis.sharedClosure = () => 123;");

        // Converting the same JS closure twice yields equal RuntimeFunctions with the same func_id.
        let id1 = rt.eval_handle("sharedClosure");
        let id2 = rt.eval_handle("sharedClosure");
        assert.equal(id1, id2);
        assert.equal(rt.handle_count(), 1);

        let fn1: RuntimeFunction? = RuntimeFunction.new(id1, "shared", runtime = rt);
        let fn2: RuntimeFunction? = RuntimeFunction.new(id2, "shared", runtime = rt);
        assert.equal(fn1, fn2);

        let id_other = rt.eval_handle("() => 123");
        let fn_other: RuntimeFunction? = RuntimeFunction.new(id_other, "shared", runtime = rt);
        assert.is_true(fn1 != fn_other);
        assert.equal(rt.handle_count(), 2);

        // Reclaiming fn1 decrements refcount from 2 -> 1 (handle still live for fn2).
        fn1 = null;
        baml.sys.collect_garbage();
        assert.equal(rt.handle_count(), 2);
        assert.not_null(fn2);
        assert.not_null(fn_other);
        assert.equal(rt.call_handle(id2, null, []), boa_js.JsValue { value: 123 });

        // Reclaiming fn2 drops sharedClosure refcount to 0 while fn_other stays live.
        fn2 = null;
        baml.sys.collect_garbage();
        assert.equal(rt.handle_count(), 1);
        assert.not_null(fn_other);

        // Reclaiming fn_other drops remaining handle to 0.
        fn_other = null;
        baml.sys.collect_garbage();
        assert.equal(rt.handle_count(), 0);

        // Unreferenced RuntimeFunctions allocated in a loop are finalized automatically on GC.
        let kept: RuntimeFunction[] = [];
        let i = 0;
        while (i < 5) {
            let h = rt.eval_handle("() => true");
            kept.push(RuntimeFunction.new(h, "ephemeral", runtime = rt));
            i += 1;
        }
        assert.equal(rt.handle_count(), 5);
        assert.equal(kept.length(), 5);
        kept = [];
        baml.sys.collect_garbage();
        assert.equal(rt.handle_count(), 0)
    }
}
