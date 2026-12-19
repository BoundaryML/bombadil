// Concrete external actions and JSON action templates with generator leaves.
// Port of `lib/bombadil-rpc/src/action.rs`.

/// Key marking a generated leaf in templates from the specification.
const GENERATE_KEY: string = "$generate";

const _I64_MAX: bigint = 9_223_372_036_854_775_807n;
const _U64_MAX: bigint = 18_446_744_073_709_551_615n;

function _u64_to_json(v: bigint) -> baml.json.json throws never {
    if (v >= 0n && v <= _I64_MAX) {
        v.to_int() catch (e) {
            baml.errors.InvalidArgument => v,
        }
    } else {
        v
    }
}

function _json_as_u64(value: baml.json.json) -> bigint? throws never {
    match (value) {
        let i: int => if (i >= 0) { i + 0n } else { null },
        let b: bigint => if (b >= 0n && b <= _U64_MAX) { b } else { null },
        _ => null,
    }
}

function _json_as_f64(value: baml.json.json) -> float? throws never {
    match (value) {
        let f: float => f,
        let i: int => i * 1.0,
        let b: bigint => float.parse(b.to_string()) catch (e) {
            baml.errors.ParseError => null,
        },
        _ => null,
    }
}

function _json_eq(a: baml.json.json, b: baml.json.json) -> bool throws never {
    if (a == null && b == null) {
        return true;
    }
    match ((a, b)) {
        (let ba: bool, let bb: bool) => ba == bb,
        (let ia: int, let ib: int) => ia == ib,
        (let ia: int, let bb: bigint) => (ia + 0n) == bb,
        (let ba: bigint, let ib: int) => ba == (ib + 0n),
        (let ba: bigint, let bb: bigint) => ba == bb,
        (let fa: float, let fb: float) => fa == fb,
        (let sa: string, let sb: string) => sa == sb,
        (let aa: baml.json.json[], let ab: baml.json.json[]) => {
            if (aa.length() != ab.length()) {
                return false;
            }
            let i = 0;
            while (i < aa.length()) {
                if (!_json_eq(aa[i], ab[i])) {
                    return false;
                }
                i += 1;
            }
            true
        },
        (
            let oa: map<string, baml.json.json>,
            let ob: map<string, baml.json.json>,
        ) => {
            if (oa.length() != ob.length()) {
                return false;
            }
            for (let k in oa.keys()) {
                if (!ob.has(k) || !_json_eq(oa[k], ob[k])) {
                    return false;
                }
            }
            true
        },
        _ => false,
    }
}

/// Canonical JSON string with object keys sorted (matching `serde_json::Value`'s `BTreeMap`).
function _canonical_json_string(value: baml.json.json) -> string throws never {
    match (value) {
        let arr: baml.json.json[] => {
            let parts = arr.map((item) -> { _canonical_json_string(item) });
            `[${parts.join(",")}]`
        },
        let obj: map<string, baml.json.json> => {
            let keys: string[] = obj.keys().collect();
            keys.sort_by((a, b) -> { a.cmp(b) });
            let parts = keys.map((k) -> {
                let key_json = baml.json.stringify(k) catch (e) {
                    baml.json.SerializationError => `""`,
                };
                `${key_json}:${_canonical_json_string(obj[k])}`
            });
            `{${parts.join(",")}}`
        },
        _ => baml.json.stringify(value) catch (e) {
            baml.json.SerializationError => "null",
        },
    }
}

/// Writes a string to `StableHasher` identically to Rust's `str::hash`.
function _write_rust_str(hasher: stdx.hash.StableHasher, text: string) -> void throws never {
    hasher.write(text.to_utf8());
    hasher.write_u8(0xFF);
}

/// Writes a `bigint` interpreted as `u64` little-endian to `StableHasher`.
function _write_u64_bigint(hasher: stdx.hash.StableHasher, value: bigint) -> void throws never {
    let low_i64 = if (value <= _I64_MAX) {
        value.to_int() catch (e) {
            baml.errors.InvalidArgument => 0,
        }
    } else {
        (value - (1n << 64)).to_int() catch (e) {
            baml.errors.InvalidArgument => 0,
        }
    };
    hasher.write_u64(low_i64);
}

/// Computes the exact IEEE-754 64-bit unsigned bit pattern of `value`,
/// matching Rust's `f64::to_bits()`.
function _f64_to_bits(value: float) -> bigint throws never {
    if (value.is_nan()) {
        return 0x7ff8_0000_0000_0000n;
    }
    let sign_bit = if (value.signum() < 0.0) { 1n << 63 } else { 0n };
    let mag = value.abs();
    if (mag == 0.0) {
        return sign_bit;
    }
    if (mag.is_infinite()) {
        return sign_bit | (0x7ffn << 52);
    }
    // Extract unbiased base-2 exponent via binary search over powers of two.
    let exp = mag.log2().floor().itrunc() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    // Correct any rounding imprecision from `log2()`.
    let scaled = mag * (2.0).pow(-exp * 1.0);
    while (scaled >= 2.0) {
        exp += 1;
        scaled = scaled / 2.0;
    }
    while (scaled < 1.0 && exp > -1022) {
        exp -= 1;
        scaled = scaled * 2.0;
    }
    if (exp <= -1022 && scaled < 1.0) {
        // Subnormal: biased exponent = 0, mantissa = mag * 2^1074.
        let sub = (mag * (2.0).pow(1022.0) * (2.0).pow(52.0)).round().itrunc() catch (e) {
            baml.errors.InvalidArgument => 0,
        };
        return sign_bit | (sub + 0n);
    }
    let biased = exp + 1023 + 0n;
    let frac = ((scaled - 1.0) * 4_503_599_627_370_496.0).round().itrunc() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    let mantissa = frac + 0n;
    if (mantissa >= (1n << 52)) {
        return sign_bit | ((biased + 1n) << 52);
    }
    sign_bit | (biased << 52) | mantissa
}

function _hash_charset_entry_rust(
    entry: bombadil.specification.generators.CharSetEntry,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    match (entry.kind) {
        let r: bombadil.specification.generators.CharSetEntryRange => {
            hasher.write_isize(0);
            r.range.hash_stable(hasher);
        },
        let lit: bombadil.specification.generators.CharSetEntryLiteral => {
            hasher.write_isize(1);
            _write_rust_str(hasher, lit.value);
        },
    }
}

function _hash_string_generator_rust(
    gen: bombadil.specification.generators.StringGenerator,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    match (gen.kind) {
        let t: bombadil.specification.generators.StringGeneratorText => {
            hasher.write_isize(0);
            bombadil.specification.generators.hash_u16_range(t.length, hasher);
        },
        bombadil.specification.generators.StringGeneratorEmail => {
            hasher.write_isize(1);
        },
        let re: bombadil.specification.generators.StringGeneratorRegexp => {
            hasher.write_isize(2);
            _write_rust_str(hasher, re.regexp.pattern);
        },
        let cs: bombadil.specification.generators.StringGeneratorCharSet => {
            hasher.write_isize(3);
            hasher.write_usize(cs.entries.length());
            for (let entry in cs.entries) {
                _hash_charset_entry_rust(entry, hasher);
            }
        },
    }
}

function _sample_f64_inclusive(
    range: bombadil.render.RangeInclusive<float>,
    rng: baml.random.Rng,
) -> float throws never {
    if (range.start == range.end) {
        return range.start;
    }
    let u = float.random(rng = rng);
    let span = range.end - range.start;
    let val = if (span.is_finite()) {
        range.start + u * span
    } else {
        let half_start = range.start / 2.0;
        let half_span = range.end / 2.0 - half_start;
        (half_start + u * half_span) * 2.0
    };
    if (val < range.start) {
        range.start
    } else if (val > range.end) {
        range.end
    } else {
        val
    }
}

/// A concrete action, sent to the driver as is.
class ExternalAction {
    value: baml.json.json,

    function new(value: baml.json.json) -> ExternalAction throws never {
        ExternalAction { value: value }
    }

    implements bombadil.render.Format {
        function format(self) -> string {
            _canonical_json_string(self.value)
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            _json_eq(self.value, other.value)
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            _canonical_json_string(self.value).hash(state);
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.value
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self {
            ExternalAction { value: j }
        }
    }
}

class ExternalActionTemplateLiteral {
    value: baml.json.json,
}

class ExternalActionTemplateInteger {
    range: bombadil.render.RangeInclusive<bigint>,
}

class ExternalActionTemplateFloat {
    range: bombadil.render.RangeInclusive<float>,
}

class ExternalActionTemplateString {
    gen: bombadil.specification.generators.StringGenerator,
}

class ExternalActionTemplateArray {
    items: ExternalActionTemplate[],
}

class ExternalActionTemplateObject {
    fields: map<string, ExternalActionTemplate>,
}

type ExternalActionTemplateKind = ExternalActionTemplateLiteral
    | ExternalActionTemplateInteger
    | ExternalActionTemplateFloat
    | ExternalActionTemplateString
    | ExternalActionTemplateArray
    | ExternalActionTemplateObject;

function _decode_error(message: string) -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: "",
    }
}

function _decode_u64_range_obj(j: baml.json.json) -> bombadil.render.RangeInclusive<bigint>
    throws baml.json.DecodeError
{
    let obj = match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw _decode_error("expected object for RangeInclusive<u64>"),
    };
    let start_raw = obj.get("start") ?? throw _decode_error("missing `start`");
    let end_raw = obj.get("end") ?? throw _decode_error("missing `end`");
    let start = _json_as_u64(start_raw) ?? throw _decode_error("invalid u64 `start`");
    let end = _json_as_u64(end_raw) ?? throw _decode_error("invalid u64 `end`");
    bombadil.render.RangeInclusive.new(start, end)
}

function _decode_f64_range_obj(j: baml.json.json) -> bombadil.render.RangeInclusive<float>
    throws baml.json.DecodeError
{
    let obj = match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw _decode_error("expected object for RangeInclusive<f64>"),
    };
    let start_raw = obj.get("start") ?? throw _decode_error("missing `start`");
    let end_raw = obj.get("end") ?? throw _decode_error("missing `end`");
    let start = _json_as_f64(start_raw) ?? throw _decode_error("invalid f64 `start`");
    let end = _json_as_f64(end_raw) ?? throw _decode_error("invalid f64 `end`");
    bombadil.render.RangeInclusive.new(start, end)
}

function _decode_js_generated(generated: baml.json.json) -> ExternalActionTemplate
    throws bombadil.driver.DriverError
{
    let obj = match (generated) {
        let m: map<string, baml.json.json> => m,
        _ => throw bombadil.driver.DriverError.new(
            "invalid `$generate` leaf: expected an object with `Integer`, `Float`, or `String`",
        ),
    };
    if (obj.length() != 1) {
        throw bombadil.driver.DriverError.new(
            "invalid `$generate` leaf: expected exactly one generator variant",
        );
    }
    if (obj.has("Integer")) {
        let js_range = baml.json.to<bombadil.specification.js.JsRange>(obj["Integer"]) catch (e) {
            baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
        };
        let range = js_range.to_u64_range() catch (e) {
            let ce: bombadil.specification.js.JsConversionError =>
                throw bombadil.driver.DriverError.new(ce.to_string()),
        };
        return ExternalActionTemplate.integer(range);
    }
    if (obj.has("Float")) {
        let js_range = baml.json.to<bombadil.specification.js.JsRange>(obj["Float"]) catch (e) {
            baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
        };
        let range = js_range.to_f64_range() catch (e) {
            let ce: bombadil.specification.js.JsConversionError =>
                throw bombadil.driver.DriverError.new(ce.to_string()),
        };
        return ExternalActionTemplate.float_range(range);
    }
    if (obj.has("String")) {
        let js_gen = baml.json
            .to<bombadil.specification.js.JsStringGenerator>(obj["String"]) catch (e) {
                baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
            };
        let gen = js_gen.to_string_generator() catch (e) {
            let ce: bombadil.specification.js.JsConversionError =>
                throw bombadil.driver.DriverError.new(ce.to_string()),
        };
        return ExternalActionTemplate.string_gen(gen);
    }
    throw bombadil.driver.DriverError.new(
        "invalid `$generate` leaf: unknown variant (expected `Integer`, `Float`, or `String`)",
    );
}

/// JSON in which some leaves are generators.
class ExternalActionTemplate {
    kind: ExternalActionTemplateKind,

    function literal(value: baml.json.json) -> ExternalActionTemplate throws never {
        ExternalActionTemplate {
            kind: ExternalActionTemplateLiteral { value: value },
        }
    }

    function integer(range: bombadil.render.RangeInclusive<bigint>) -> ExternalActionTemplate
        throws never
    {
        ExternalActionTemplate {
            kind: ExternalActionTemplateInteger { range: range },
        }
    }

    function float_range(range: bombadil.render.RangeInclusive<float>) -> ExternalActionTemplate
        throws never
    {
        ExternalActionTemplate {
            kind: ExternalActionTemplateFloat { range: range },
        }
    }

    function string_gen(
        gen: bombadil.specification.generators.StringGenerator,
    ) -> ExternalActionTemplate throws never {
        ExternalActionTemplate {
            kind: ExternalActionTemplateString { gen: gen },
        }
    }

    function array(items: ExternalActionTemplate[]) -> ExternalActionTemplate throws never {
        ExternalActionTemplate {
            kind: ExternalActionTemplateArray { items: items },
        }
    }

    function object(fields: map<string, ExternalActionTemplate>) -> ExternalActionTemplate
        throws never
    {
        ExternalActionTemplate {
            kind: ExternalActionTemplateObject { fields: fields },
        }
    }

    function _generate_value(self, rng: baml.random.Rng) -> baml.json.json throws never {
        match (self.kind) {
            let lit: ExternalActionTemplateLiteral => lit.value,
            let int_tmpl: ExternalActionTemplateInteger => {
                let drawn = bigint
                    .random(int_tmpl.range.start, int_tmpl.range.end + 1n, rng = rng) catch (e) {
                        baml.errors.InvalidArgument => int_tmpl.range.start,
                    };
                _u64_to_json(drawn)
            },
            let flt: ExternalActionTemplateFloat => _sample_f64_inclusive(flt.range, rng),
            let str_tmpl: ExternalActionTemplateString => str_tmpl.gen.generate(rng),
            let arr: ExternalActionTemplateArray =>
                arr.items.map((item) -> { item._generate_value(rng) }),
            let obj: ExternalActionTemplateObject => {
                let keys: string[] = obj.fields.keys().collect();
                keys.sort_by((a, b) -> { a.cmp(b) });
                let out: map<string, baml.json.json> = {};
                for (let k in keys) {
                    out.set(k, obj.fields[k]._generate_value(rng));
                }
                out
            },
        }
    }

    function _accepts_value(self, value: baml.json.json) -> bool throws never {
        match (self.kind) {
            let lit: ExternalActionTemplateLiteral => _json_eq(lit.value, value),
            let int_tmpl: ExternalActionTemplateInteger => {
                let x = _json_as_u64(value) ?? return false;
                int_tmpl.range.start <= x && x <= int_tmpl.range.end
            },
            let flt: ExternalActionTemplateFloat => {
                let x = _json_as_f64(value) ?? return false;
                flt.range.start <= x && x <= flt.range.end
            },
            let str_tmpl: ExternalActionTemplateString => match (value) {
                let s: string => str_tmpl.gen.accepts(s),
                _ => false,
            },
            let arr: ExternalActionTemplateArray => match (value) {
                let values: baml.json.json[] => {
                    if (arr.items.length() != values.length()) {
                        return false;
                    }
                    let i = 0;
                    while (i < arr.items.length()) {
                        if (!arr.items[i]._accepts_value(values[i])) {
                            return false;
                        }
                        i += 1;
                    }
                    true
                },
                _ => false,
            },
            let obj: ExternalActionTemplateObject => match (value) {
                let values: map<string, baml.json.json> => {
                    if (obj.fields.length() != values.length()) {
                        return false;
                    }
                    for (let k in obj.fields.keys()) {
                        if (!values.has(k) || !obj.fields[k]._accepts_value(values[k])) {
                            return false;
                        }
                    }
                    true
                },
                _ => false,
            },
        }
    }

    implements bombadil.driver.FromGeneratedAction {
        function from_generated(value: baml.json.json) -> Self throws bombadil.driver.DriverError {
            match (value) {
                let obj: map<string, baml.json.json> => {
                    if (obj.has(GENERATE_KEY)) {
                        if (obj.length() != 1) {
                            throw bombadil.driver.DriverError.new(
                                `a \`${GENERATE_KEY}\` leaf must have no other keys`,
                            );
                        }
                        return _decode_js_generated(obj[GENERATE_KEY]);
                    }
                    let keys: string[] = obj.keys().collect();
                    keys.sort_by((a, b) -> { a.cmp(b) });
                    let fields: map<string, ExternalActionTemplate> = {};
                    for (let k in keys) {
                        fields.set(k, ExternalActionTemplate.from_generated(obj[k]));
                    }
                    ExternalActionTemplate.object(fields)
                },
                let items: baml.json.json[] => {
                    let converted =
                        items.map((item) -> { ExternalActionTemplate.from_generated(item) });
                    ExternalActionTemplate.array(converted)
                },
                _ => ExternalActionTemplate.literal(value),
            }
        }
    }

    implements bombadil.driver.ActionTemplate<ExternalAction> {
        function generate(self, rng: baml.random.Rng) -> ExternalAction {
            ExternalAction.new(self._generate_value(rng))
        }

        function accepts(self, original: ExternalAction) -> bool {
            self._accepts_value(original.value)
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            match (self.kind) {
                let lit: ExternalActionTemplateLiteral => {
                    _write_rust_str(hasher, "Literal");
                    _write_rust_str(hasher, _canonical_json_string(lit.value));
                },
                let int_tmpl: ExternalActionTemplateInteger => {
                    _write_rust_str(hasher, "Integer");
                    _write_u64_bigint(hasher, int_tmpl.range.start);
                    _write_u64_bigint(hasher, int_tmpl.range.end);
                    hasher.write_u8(0);
                },
                let flt: ExternalActionTemplateFloat => {
                    _write_rust_str(hasher, "Float");
                    _write_u64_bigint(hasher, _f64_to_bits(flt.range.start));
                    _write_u64_bigint(hasher, _f64_to_bits(flt.range.end));
                },
                let str_tmpl: ExternalActionTemplateString => {
                    _write_rust_str(hasher, "String");
                    _hash_string_generator_rust(str_tmpl.gen, hasher);
                },
                let arr: ExternalActionTemplateArray => {
                    _write_rust_str(hasher, "Array");
                    hasher.write_usize(arr.items.length());
                    for (let item in arr.items) {
                        item.category_hash(hasher);
                    }
                },
                let obj: ExternalActionTemplateObject => {
                    _write_rust_str(hasher, "Object");
                    hasher.write_usize(obj.fields.length());
                    let keys: string[] = obj.fields.keys().collect();
                    keys.sort_by((a, b) -> { a.cmp(b) });
                    for (let k in keys) {
                        _write_rust_str(hasher, k);
                        obj.fields[k].category_hash(hasher);
                    }
                },
            }
        }

        function contains(self, other: Self) -> bool {
            match ((self.kind, other.kind)) {
                (
                    let a: ExternalActionTemplateLiteral,
                    let b: ExternalActionTemplateLiteral,
                ) => _json_eq(a.value, b.value),
                (
                    let int_tmpl: ExternalActionTemplateInteger,
                    let lit: ExternalActionTemplateLiteral,
                ) => {
                    let x = _json_as_u64(lit.value) ?? return false;
                    int_tmpl.range.start <= x && x <= int_tmpl.range.end
                },
                (
                    let a: ExternalActionTemplateInteger,
                    let b: ExternalActionTemplateInteger,
                ) => bombadil.specification.generators.range_contains(a.range, b.range),
                (
                    let a: ExternalActionTemplateFloat,
                    let b: ExternalActionTemplateFloat,
                ) => bombadil.specification.generators.range_contains(a.range, b.range),
                (
                    let a: ExternalActionTemplateString,
                    let b: ExternalActionTemplateString,
                ) => a.gen.contains(b.gen),
                (
                    let a: ExternalActionTemplateArray,
                    let b: ExternalActionTemplateArray,
                ) => {
                    if (a.items.length() != b.items.length()) {
                        return false;
                    }
                    let i = 0;
                    while (i < a.items.length()) {
                        if (!a.items[i].contains(b.items[i])) {
                            return false;
                        }
                        i += 1;
                    }
                    true
                },
                (
                    let a: ExternalActionTemplateObject,
                    let b: ExternalActionTemplateObject,
                ) => {
                    if (a.fields.length() != b.fields.length()) {
                        return false;
                    }
                    for (let k in a.fields.keys()) {
                        if (!b.fields.has(k) || !a.fields[k].contains(b.fields[k])) {
                            return false;
                        }
                    }
                    true
                },
                _ => false,
            }
        }
    }

    implements bombadil.render.Format {
        function format(self) -> string {
            match (self.kind) {
                let lit: ExternalActionTemplateLiteral => _canonical_json_string(lit.value),
                let int_tmpl: ExternalActionTemplateInteger =>
                    `<integer ${int_tmpl.range.start}..=${int_tmpl.range.end}>`,
                let flt: ExternalActionTemplateFloat =>
                    `<float ${bombadil.render.formatted(flt.range)}>`,
                let str_tmpl: ExternalActionTemplateString => str_tmpl.gen.format(),
                let arr: ExternalActionTemplateArray => {
                    let parts = arr.items.map((item) -> { item.format() });
                    `[${parts.join(",")}]`
                },
                let obj: ExternalActionTemplateObject => {
                    let keys: string[] = obj.fields.keys().collect();
                    keys.sort_by((a, b) -> { a.cmp(b) });
                    let parts = keys.map((k) -> {
                        let key_json = baml.json.stringify(k) catch (e) {
                            baml.json.SerializationError => `""`,
                        };
                        `${key_json}:${obj.fields[k].format()}`
                    });
                    `{${parts.join(",")}}`
                },
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            match ((self.kind, other.kind)) {
                (
                    let a: ExternalActionTemplateLiteral,
                    let b: ExternalActionTemplateLiteral,
                ) => _json_eq(a.value, b.value),
                (
                    let a: ExternalActionTemplateInteger,
                    let b: ExternalActionTemplateInteger,
                ) => a.range.start == b.range.start && a.range.end == b.range.end,
                (
                    let a: ExternalActionTemplateFloat,
                    let b: ExternalActionTemplateFloat,
                ) => a.range.start == b.range.start && a.range.end == b.range.end,
                (
                    let a: ExternalActionTemplateString,
                    let b: ExternalActionTemplateString,
                ) => a.gen == b.gen,
                (
                    let a: ExternalActionTemplateArray,
                    let b: ExternalActionTemplateArray,
                ) => {
                    if (a.items.length() != b.items.length()) {
                        return false;
                    }
                    let i = 0;
                    while (i < a.items.length()) {
                        if (a.items[i] != b.items[i]) {
                            return false;
                        }
                        i += 1;
                    }
                    true
                },
                (
                    let a: ExternalActionTemplateObject,
                    let b: ExternalActionTemplateObject,
                ) => {
                    if (a.fields.length() != b.fields.length()) {
                        return false;
                    }
                    for (let k in a.fields.keys()) {
                        if (!b.fields.has(k) || a.fields[k] != b.fields[k]) {
                            return false;
                        }
                    }
                    true
                },
                _ => false,
            }
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            let hasher = stdx.hash.StableHasher.default();
            self.category_hash(hasher);
            hasher.finish().hash(state);
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let lit: ExternalActionTemplateLiteral => ({ "Literal": lit.value }),
                let int_tmpl: ExternalActionTemplateInteger => ({
                    "Integer": {
                        "start": _u64_to_json(int_tmpl.range.start),
                        "end": _u64_to_json(int_tmpl.range.end),
                    },
                }),
                let flt: ExternalActionTemplateFloat =>
                    ({ "Float": { "start": flt.range.start, "end": flt.range.end } }),
                let str_tmpl: ExternalActionTemplateString =>
                    ({ "String": baml.json.from(str_tmpl.gen) }),
                let arr: ExternalActionTemplateArray => ({ "Array": baml.json.from(arr.items) }),
                let obj: ExternalActionTemplateObject => {
                    let keys: string[] = obj.fields.keys().collect();
                    keys.sort_by((a, b) -> { a.cmp(b) });
                    let out: map<string, baml.json.json> = {};
                    for (let k in keys) {
                        out.set(k, baml.json.from(obj.fields[k]));
                    }
                    { "Object": out }
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = match (j) {
                let m: map<string, baml.json.json> => m,
                _ => throw _decode_error("expected object for ExternalActionTemplate"),
            };
            if (obj.has("Literal")) {
                return ExternalActionTemplate.literal(obj["Literal"]);
            }
            if (obj.has("Integer")) {
                return ExternalActionTemplate.integer(_decode_u64_range_obj(obj["Integer"]));
            }
            if (obj.has("Float")) {
                return ExternalActionTemplate.float_range(_decode_f64_range_obj(obj["Float"]));
            }
            if (obj.has("String")) {
                let gen =
                    baml.json.to<bombadil.specification.generators.StringGenerator>(obj["String"]);
                return ExternalActionTemplate.string_gen(gen);
            }
            if (obj.has("Array")) {
                let items = baml.json.to<ExternalActionTemplate[]>(obj["Array"]);
                return ExternalActionTemplate.array(items);
            }
            if (obj.has("Object")) {
                let raw_fields = match (obj["Object"]) {
                    let m: map<string, baml.json.json> => m,
                    _ => throw _decode_error("expected object for ExternalActionTemplate.Object"),
                };
                let fields: map<string, ExternalActionTemplate> = {};
                for (let k in raw_fields.keys()) {
                    fields.set(k, baml.json.to<ExternalActionTemplate>(raw_fields[k]));
                }
                return ExternalActionTemplate.object(fields);
            }
            throw _decode_error("expected ExternalActionTemplate variant");
        }
    }
}
