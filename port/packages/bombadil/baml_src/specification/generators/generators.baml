// String, charset, and regular-expression action parameter generators.
// Port of `lib/bombadil/src/specification/generators.rs` and `StringGenerator` `Format` from `render.rs`.

const _SURROGATE_FIRST: int = 0xD800;
const _SURROGATE_LAST: int = 0xDFFF;
const _SURROGATE_COUNT: int = 0x800;
const _CHAR_MAX: int = 0x10FFFF;

/// Weighted Unicode ranges sampled by `StringGenerator.text`.
const _TEXT_RANGES: (int, int, int)[] = [
    (0x0041, 0x005A, 30), // 'A'..='Z'
    (0x0061, 0x007A, 30), // 'a'..='z'
    (0x0030, 0x0039, 15), // '0'..='9'
    (0x0020, 0x002F, 10), // ' '..='/'
    (0x003A, 0x0040, 10), // ':'..='@'
    (0x005B, 0x0060, 10), // '['..='`'
    (0x007B, 0x007E, 10), // '{'..='~'
    (0x00A0, 0x00FF, 8),
    (0x0100, 0x017F, 5),
    (0x0300, 0x036F, 8),
    (0x200B, 0x200F, 8),
    (0x2000, 0x206F, 6),
    (0xFFF0, 0xFFFF, 5),
    (0x0600, 0x06FF, 5),
    (0x0590, 0x05FF, 5),
    (0xFF01, 0xFF60, 5),
    (0x3000, 0x303F, 4),
    (0x1F300, 0x1F9FF, 6),
    (0xE000, 0xF8FF, 3),
    (0x1F000, 0x1F02F, 2),
];

const _TEXT_TOTAL_WEIGHT: int = 185;

// Email pattern matching Rust `StringGenerator::PATTERN_EMAIL`:
// local part of ASCII email chars, `@`, domain labels, dot, and 2-6 letter TLD (e.g. "a@b.co").
const PATTERN_EMAIL: string = `[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,6}`;

/// Raised when constructing a `CharRange` from invalid code-point bounds.
class CharRangeError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Checks whether a code point is a valid Unicode scalar value (not a surrogate and `<= 0x10FFFF`).
function is_unicode_scalar(cp: int) -> bool throws never {
    cp >= 0 && cp <= _CHAR_MAX && (cp < _SURROGATE_FIRST || cp > _SURROGATE_LAST)
}

function _format_hex(value: int) -> string throws never {
    if (value == 0) {
        return "0";
    }
    let hex_chars = "0123456789abcdef";
    let digits: string[] = [];
    let v = value;
    while (v > 0) {
        let nib = v & 0xF;
        digits.push(hex_chars.at(nib) ?? "0");
        v = v >> 4;
    }
    digits.reverse().join("")
}

function _cp_to_string(cp: int) -> string throws never {
    string.from_code_points([cp]) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`invalid code point ${cp}: ${e.message}`),
    }
}

function _text_sample_cp(rng: baml.random.Rng) -> int throws never {
    let pick = int.random(0, _TEXT_TOTAL_WEIGHT, rng = rng) catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    let acc = 0;
    for (let entry in _TEXT_RANGES) {
        acc += entry.2;
        if (pick < acc) {
            return int.random(entry.0, entry.1 + 1, rng = rng) catch (e) {
                baml.errors.InvalidArgument => entry.0,
            };
        }
    }
    0x41
}

function _text_sample_string(rng: baml.random.Rng, length: int) -> string throws never {
    let cps: int[] = [];
    let i = 0;
    while (i < length) {
        cps.push(_text_sample_cp(rng));
        i += 1;
    }
    string.from_code_points(cps) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

function _text_accepts(value: string) -> bool throws never {
    let i = 0;
    let n = value.length();
    while (i < n) {
        let cp = value.code_point_at(i) ?? return false;
        let matched = false;
        for (let entry in _TEXT_RANGES) {
            if (entry.0 <= cp && cp <= entry.1) {
                matched = true;
                break;
            }
        }
        if (!matched) {
            return false;
        }
        i += 1;
    }
    true
}

/// The characters in an inclusive range of code points. The range may span
/// the surrogates (`0xD800..=0xDFFF`), which are skipped during sampling.
class CharRange {
    _first: int,
    _last: int,

    /// Validates and constructs a `CharRange` from inclusive code point bounds `[start, end]`.
    function try_from_range(start: int, end: int) -> CharRange throws CharRangeError {
        if (start < 0 || end < 0) {
            throw CharRangeError {
                message: `charset range ${start} to ${end} must be non-negative`,
            };
        }
        if (start > end) {
            throw CharRangeError {
                message: `charset range 0x${_format_hex(start)} to 0x${_format_hex(end)} is empty`,
            };
        }
        if (end > _CHAR_MAX) {
            throw CharRangeError {
                message: `charset range 0x${_format_hex(start)} to 0x${_format_hex(end)} ends above the last code point, 0x10ffff`,
            };
        }
        // An end among the surrogates moves inward to a character.
        let first = if (is_unicode_scalar(start)) {
            start
        } else {
            0xE000
        };
        let last = if (is_unicode_scalar(end)) {
            end
        } else {
            0xD7FF
        };
        if (first > last) {
            throw CharRangeError {
                message: `charset range 0x${_format_hex(start)} to 0x${_format_hex(end)} has only surrogates (0xd800 to 0xdfff), which are not characters`,
            };
        }
        CharRange {
            _first: first,
            _last: last,
        }
    }

    function first(self) -> int throws never {
        self._first
    }

    function last(self) -> int throws never {
        self._last
    }

    function to_code_point_range(self) -> root.render.RangeInclusive<int> throws never {
        root.render.RangeInclusive.new(self._first, self._last)
    }

    function contains(self, code_point: int) -> bool throws never {
        self._first <= code_point && code_point <= self._last
    }

    /// Samples a Unicode scalar value uniformly from this range (skipping surrogates).
    function sample_code_point(self, rng: baml.random.Rng) -> int throws never {
        // Both ends are characters, so the range has all surrogates or none.
        let skipped = if (self._first < _SURROGATE_FIRST && self._last >= _SURROGATE_FIRST) {
            _SURROGATE_COUNT
        } else {
            0
        };
        let value = int.random(self._first, self._last - skipped + 1, rng = rng) catch (e) {
            baml.errors.InvalidArgument => self._first,
        };
        if (skipped > 0 && value >= _SURROGATE_FIRST) {
            value + skipped
        } else {
            value
        }
    }

    /// Samples a single character string uniformly from this range.
    function sample(self, rng: baml.random.Rng) -> string throws never {
        _cp_to_string(self.sample_code_point(rng))
    }

    /// Hashes identically to `hash_u32_range(self.to_code_point_range(), hasher)`.
    function hash_stable(self, hasher: stdx.hash.StableHasher) -> void throws never {
        hash_u32_range(self.to_code_point_range(), hasher);
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self._first == other._first && self._last == other._last
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self._first.hash(state);
            self._last.hash(state);
            false.hash(state)
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "start": self._first, "end": self._last }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let (let start, let end) = _decode_int_range_obj(j);
            CharRange.try_from_range(start, end) catch (e) {
                let ce: CharRangeError => throw _decode_error(ce.message),
            }
        }
    }
}

/// Hashes a `RangeInclusive<int>` as `(u32, u32, exhausted=false)`, matching Rust's
/// `RangeInclusive<u32>::hash` into `StableHasher`.
function hash_u32_range(
    range: root.render.RangeInclusive<int>,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    hasher.write_u32(range.start);
    hasher.write_u32(range.end);
    hasher.write_u8(0);
}

/// Hashes a `RangeInclusive<int>` as `(u16, u16, exhausted=false)`.
function hash_u16_range(
    range: root.render.RangeInclusive<int>,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    hasher.write_u16(range.start);
    hasher.write_u16(range.end);
    hasher.write_u8(0);
}

/// Whether `outer` contains every value in `inner`.
function range_contains<T extends baml.ops.Compare>(
    outer: root.render.RangeInclusive<T>,
    inner: root.render.RangeInclusive<T>,
) -> bool throws never {
    outer.start <= inner.start && inner.end <= outer.end
}

class CharSetEntryRange {
    range: CharRange,
}

class CharSetEntryLiteral {
    value: string,
}

type CharSetEntryKind = CharSetEntryRange | CharSetEntryLiteral;

/// One entry in a `CharSet` string generator: either a `CharRange` or a literal string.
class CharSetEntry {
    kind: CharSetEntryKind,

    function range(r: CharRange) -> CharSetEntry throws never {
        CharSetEntry {
            kind: CharSetEntryRange { range: r },
        }
    }

    function literal(s: string) -> CharSetEntry throws never {
        CharSetEntry {
            kind: CharSetEntryLiteral { value: s },
        }
    }

    function accepts(self, value: string) -> bool throws never {
        match (self.kind) {
            let r: CharSetEntryRange => {
                if (value.length() != 1) {
                    return false;
                }
                let cp = value.code_point_at(0) ?? return false;
                r.range.contains(cp)
            },
            let lit: CharSetEntryLiteral => value == lit.value,
        }
    }

    function contains(self, other: CharSetEntry) -> bool throws never {
        match ((self.kind, other.kind)) {
            (let outer: CharSetEntryRange, let inner: CharSetEntryRange) => {
                outer.range.first() <= inner.range.first()
                    && inner.range.last() <= outer.range.last()
            },
            (_, let lit: CharSetEntryLiteral) => self.accepts(lit.value),
            (let lit: CharSetEntryLiteral, let inner: CharSetEntryRange) => {
                inner.range.first() == inner.range.last()
                    && lit.value.length() == 1
                    && lit.value.code_point_at(0) == inner.range.first()
            },
        }
    }

    function hash_stable(self, hasher: stdx.hash.StableHasher) -> void throws never {
        match (self.kind) {
            let r: CharSetEntryRange => {
                hasher.write_u8(0);
                r.range.hash_stable(hasher);
            },
            let lit: CharSetEntryLiteral => {
                hasher.write_u8(1);
                lit.value.hash(hasher);
            },
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let r: CharSetEntryRange => {
                    0.hash(state);
                    r.range.hash(state);
                },
                let lit: CharSetEntryLiteral => {
                    1.hash(state);
                    lit.value.hash(state);
                },
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let r: CharSetEntryRange => ({ "Range": baml.json.from(r.range) }),
                let lit: CharSetEntryLiteral => ({ "Literal": lit.value }),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "CharSetEntry");
            if (obj.has("Range")) {
                return CharSetEntry.range(baml.json.to<CharRange>(obj["Range"]));
            }
            if (obj.has("Literal")) {
                return CharSetEntry.literal(baml.json.to<string>(obj["Literal"]));
            }
            throw _decode_error("expected CharSetEntry with `Range` or `Literal`");
        }
    }
}

/// Wrapper around a regular expression pattern string.
class Regexp {
    pattern: string,

    function new(pattern: string) -> Regexp throws never {
        Regexp { pattern: pattern }
    }

    function hash_stable(self, hasher: stdx.hash.StableHasher) -> void throws never {
        self.pattern.hash(hasher);
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.pattern
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            Regexp {
                pattern: baml.json.to<string>(j),
            }
        }
    }
}

class StringGeneratorText {
    length: root.render.RangeInclusive<int>,
}

class StringGeneratorEmail {}

class StringGeneratorRegexp {
    regexp: Regexp,
}

class StringGeneratorCharSet {
    entries: CharSetEntry[],
}

type StringGeneratorKind = StringGeneratorText
    | StringGeneratorEmail
    | StringGeneratorRegexp
    | StringGeneratorCharSet;

/// Generates and validates strings for action templates (`Text`, `Email`, `Regexp`, `CharSet`).
class StringGenerator {
    kind: StringGeneratorKind,

    function text(length: root.render.RangeInclusive<int>) -> StringGenerator throws never {
        StringGenerator {
            kind: StringGeneratorText { length: length },
        }
    }

    function email() -> StringGenerator throws never {
        StringGenerator {
            kind: StringGeneratorEmail {},
        }
    }

    function regexp(pattern: string) -> StringGenerator throws never {
        StringGenerator {
            kind: StringGeneratorRegexp {
                regexp: Regexp { pattern: pattern },
            },
        }
    }

    function charset(entries: CharSetEntry[]) -> StringGenerator throws never {
        StringGenerator {
            kind: StringGeneratorCharSet {
                entries: [...entries],
            },
        }
    }

    /// Whether this generator generates every string that `other` does. It may
    /// return false when it does (e.g. a range covered by two entries together),
    /// but never true when it doesn't.
    function contains(self, other: StringGenerator) -> bool throws never {
        match ((self.kind, other.kind)) {
            (
                let outer: StringGeneratorText,
                let inner: StringGeneratorText,
            ) => { range_contains(outer.length, inner.length) },
            (
                let outer: StringGeneratorCharSet,
                let inner: StringGeneratorCharSet,
            ) => {
                inner.entries.every((ie) -> { outer.entries.some((oe) -> { oe.contains(ie) }) })
            },
            _ => self == other,
        }
    }

    /// Generates a random string from this generator using `rng`.
    function generate(self, rng: baml.random.Rng) -> string throws never {
        match (self.kind) {
            let t: StringGeneratorText => {
                let len = int.random(t.length.start, t.length.end + 1, rng = rng) catch (e) {
                    baml.errors.InvalidArgument => t.length.start,
                };
                _text_sample_string(rng, len)
            },
            StringGeneratorEmail => {
                let gen = RegexGen.compile(PATTERN_EMAIL, max_repeat = 100) catch (e) {
                    RegexGenError => baml.sys.panic("email regex is invalid"),
                };
                gen.sample(rng)
            },
            let re: StringGeneratorRegexp => {
                let gen = RegexGen.compile(re.regexp.pattern, max_repeat = 100) catch (e) {
                    let err: RegexGenError =>
                        baml.sys.panic(`regexp is invalid: ${re.regexp.pattern} (${err.message})`),
                };
                gen.sample(rng)
            },
            let cs: StringGeneratorCharSet => {
                if (!cs.entries) {
                    baml.sys.panic("charset is empty");
                }
                let idx = int.random(0, cs.entries.length(), rng = rng) catch (e) {
                    baml.errors.InvalidArgument => 0,
                };
                match (cs.entries[idx].kind) {
                    let r: CharSetEntryRange => r.range.sample(rng),
                    let lit: CharSetEntryLiteral => lit.value,
                }
            },
        }
    }

    /// Whether `value` could be produced by this generator.
    function accepts(self, value: string) -> bool throws never {
        match (self.kind) {
            let t: StringGeneratorText => {
                let len = value.length();
                len <= 65535 && t.length.start <= len && len <= t.length.end && _text_accepts(value)
            },
            StringGeneratorEmail => {
                let re = baml.regex.new(PATTERN_EMAIL) catch (e) {
                    baml.regex.Error => baml.sys.panic("email regex is invalid"),
                };
                re.has_match(value)
            },
            let re_gen: StringGeneratorRegexp => {
                let re = baml.regex.new(re_gen.regexp.pattern) catch (e) {
                    baml.regex.Error =>
                        baml.sys.panic(`regex is invalid: ${re_gen.regexp.pattern}`),
                };
                re.has_match(value)
            },
            let cs: StringGeneratorCharSet => cs.entries.some((entry) -> { entry.accepts(value) }),
        }
    }

    function hash_stable(self, hasher: stdx.hash.StableHasher) -> void throws never {
        match (self.kind) {
            let t: StringGeneratorText => {
                hasher.write_u8(0);
                hash_u16_range(t.length, hasher);
            },
            StringGeneratorEmail => {
                hasher.write_u8(1);
            },
            let re: StringGeneratorRegexp => {
                hasher.write_u8(2);
                re.regexp.hash_stable(hasher);
            },
            let cs: StringGeneratorCharSet => {
                hasher.write_u8(3);
                hasher.write_usize(cs.entries.length());
                for (let entry in cs.entries) {
                    entry.hash_stable(hasher);
                }
            },
        }
    }

    implements root.render.Format {
        function format(self) -> string {
            match (self.kind) {
                let t: StringGeneratorText => `<text ${root.render.formatted(t.length)}>`,
                StringGeneratorEmail => "<email>",
                let re: StringGeneratorRegexp =>
                    `<regexp ${root.render.formatted(re.regexp.pattern)}>`,
                let cs: StringGeneratorCharSet => {
                    let parts = cs.entries.map((entry) -> {
                        match (entry.kind) {
                            let r: CharSetEntryRange =>
                                `\\u{${r.range.first()}}..=\\u{${r.range.last()}}`,
                            let lit: CharSetEntryLiteral => `${root.render.formatted(lit.value)}`,
                        }
                    });
                    `<charset ${parts.join("")}>`
                },
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let t: StringGeneratorText => {
                    0.hash(state);
                    t.length.start.hash(state);
                    t.length.end.hash(state);
                },
                StringGeneratorEmail => {
                    1.hash(state);
                },
                let re: StringGeneratorRegexp => {
                    2.hash(state);
                    re.regexp.pattern.hash(state);
                },
                let cs: StringGeneratorCharSet => {
                    3.hash(state);
                    cs.entries.length().hash(state);
                    for (let entry in cs.entries) {
                        entry.hash(state);
                    }
                },
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let t: StringGeneratorText => ({
                    "Text": { "length": { "start": t.length.start, "end": t.length.end } },
                }),
                StringGeneratorEmail => "Email",
                let re: StringGeneratorRegexp => ({ "Regexp": { "regexp": re.regexp.pattern } }),
                let cs: StringGeneratorCharSet =>
                    ({ "CharSet": { "entries": baml.json.from(cs.entries) } }),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            match (j) {
                let s: string if s == "Email" => return StringGenerator.email(),
                _ => {},
            }
            let obj = _expect_object(j, "StringGenerator");
            if (obj.has("Text")) {
                let inner = _expect_object(obj["Text"], "StringGenerator.Text");
                let len_val = inner.get("length") ?? throw _decode_error("missing `length`");
                let (let start, let end) = _decode_int_range_obj(len_val);
                if (start < 0 || end < 0 || start > 65535 || end > 65535) {
                    throw _decode_error("Text length out of u16 range");
                }
                return StringGenerator.text(root.render.RangeInclusive.new(start, end));
            }
            if (obj.has("Regexp")) {
                let inner = _expect_object(obj["Regexp"], "StringGenerator.Regexp");
                let pat = inner.get("regexp") ?? throw _decode_error("missing `regexp`");
                return StringGenerator.regexp(baml.json.to<string>(pat));
            }
            if (obj.has("CharSet")) {
                let inner = _expect_object(obj["CharSet"], "StringGenerator.CharSet");
                let entries_val = inner.get("entries") ?? throw _decode_error("missing `entries`");
                let entries = baml.json.to<CharSetEntry[]>(entries_val);
                return StringGenerator.charset(entries);
            }
            throw _decode_error("expected StringGenerator variant");
        }
    }
}

// --- JSON decode helpers ---

function _decode_error(message: string) -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: "",
    }
}

function _expect_object(j: baml.json.json, label: string) -> map<string, baml.json.json>
    throws baml.json.DecodeError
{
    match (j) {
        let obj: map<string, baml.json.json> => obj,
        _ => throw _decode_error(`expected JSON object for ${label}`),
    }
}

function _decode_int_range_obj(j: baml.json.json) -> (int, int) throws baml.json.DecodeError {
    let obj = _expect_object(j, "RangeInclusive");
    let start_val = obj.get("start") ?? throw _decode_error("missing `start`");
    let end_val = obj.get("end") ?? throw _decode_error("missing `end`");
    (baml.json.to<int>(start_val), baml.json.to<int>(end_val))
}

// ============================================================================
// Tests (all unit & hegel property tests from lib/bombadil/src/specification/generators.rs)
// ============================================================================

function _test_seed_bytes(seed: int) -> uint8array throws never {
    let raw: int[] = [];
    let i = 0;
    while (i < 32) {
        raw.push(((seed >> (i % 8 * 8)) + i * 31) & 0xFF);
        i += 1;
    }
    uint8array.from_array(raw) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    }
}

function _test_range_within(
    tc: hegel_test.TestCase,
    outer: root.render.RangeInclusive<int>,
) -> root.render.RangeInclusive<int> throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let start = tc.draw_silent(hegel_test.integers(outer.start, outer.end));
    let end = tc.draw_silent(hegel_test.integers(start, outer.end));
    root.render.RangeInclusive.new(start, end)
}

function _test_code_points() -> hegel_test.Generator<int> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> int {
        let edge = tc.draw(
            hegel_test.sampled_from([0, 0xD800, 0xE000, 0x110000, 0x120000]),
        );
        match (tc.draw(hegel_test.integers(0, 2))) {
            0 => tc.draw(hegel_test.integers(0, 0x120000)),
            1 => edge + tc.draw(hegel_test.integers(0, 4)),
            _ => {
                let delta = tc.draw(hegel_test.integers(0, 4));
                if (edge > delta) {
                    edge - delta
                } else {
                    0
                }
            },
        }
    })
}

function _test_char_ranges() -> hegel_test.Generator<CharRange> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> CharRange {
        let valid_cp = _test_code_points().filter((cp) -> { is_unicode_scalar(cp) });
        let start = tc.draw(valid_cp);
        let end = tc.draw(valid_cp);
        let lo = if (start < end) { start } else { end };
        let hi = if (start > end) { start } else { end };
        CharRange.try_from_range(lo, hi) catch (e) {
            CharRangeError => baml.sys.panic(e.message),
        }
    })
}

function _test_charset_entries() -> hegel_test.Generator<CharSetEntry>
    throws baml.errors.InvalidArgument
{
    hegel_test.one_of([
        _test_char_ranges().map((r) -> { CharSetEntry.range(r) }),
        hegel_test.text().map((s) -> { CharSetEntry.literal(s) }),
    ])
}

function _test_string_generators() -> hegel_test.Generator<StringGenerator> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> StringGenerator {
        let kind = tc.draw(hegel_test.integers(0, 2));
        match (kind) {
            0 => StringGenerator.email(),
            1 => StringGenerator.text(
                _test_range_within(tc, root.render.RangeInclusive.new(0, 64)),
            ),
            _ => {
                let entries = tc.draw(hegel_test.lists(_test_charset_entries(), 1, 6));
                StringGenerator.charset(entries)
            },
        }
    })
}

function _test_narrowed(tc: hegel_test.TestCase, gen: StringGenerator) -> StringGenerator
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    match (gen.kind) {
        let t: StringGeneratorText => StringGenerator.text(_test_range_within(tc, t.length)),
        let cs: StringGeneratorCharSet => {
            let count = tc.draw_silent(hegel_test.integers(1, 4));
            let picked: CharSetEntry[] = [];
            let i = 0;
            while (i < count) {
                let entry = tc.draw_silent(hegel_test.sampled_from(cs.entries));
                match (entry.kind) {
                    let r: CharSetEntryRange => {
                        let within = _test_range_within(tc, r.range.to_code_point_range());
                        let narrowed_range = CharRange.try_from_range(
                            within.start,
                            within.end,
                        ) catch (e) {
                            CharRangeError => r.range,
                        };
                        picked.push(CharSetEntry.range(narrowed_range));
                    },
                    CharSetEntryLiteral => {
                        picked.push(entry);
                    },
                }
                i += 1;
            }
            StringGenerator.charset(picked)
        },
        _ => gen,
    }
}

testset "generators" {
    test "string_generator_accepts_generated" {
        hegel_test.hegel(
            (tc) -> {
                let gen = tc.draw(_test_string_generators());
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(seed));
                let value = gen.generate(rng);
                assert.is_true(gen.accepts(value));
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "string_generator_contains_its_narrowings" {
        hegel_test.hegel(
            (tc) -> {
                let gen = tc.draw(_test_string_generators());
                let narrowed = _test_narrowed(tc, gen);
                assert.is_true(gen.contains(narrowed));
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "string_generator_accepts_what_a_contained_one_generates" {
        hegel_test.hegel(
            (tc) -> {
                let containing = tc.draw(_test_string_generators());
                let contained = if (tc.draw(hegel_test.booleans())) {
                    _test_narrowed(tc, containing)
                } else {
                    tc.draw(_test_string_generators())
                };
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(seed));
                if (containing.contains(contained)) {
                    let value = contained.generate(rng);
                    assert.is_true(containing.accepts(value));
                }
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "char_range_has_the_characters_of_its_code_points" {
        hegel_test.hegel(
            (tc) -> {
                let start = tc.draw(_test_code_points());
                let end = tc.draw(_test_code_points());
                let characters = start <= end
                    && end <= _CHAR_MAX
                    && (start < _SURROGATE_FIRST || end > _SURROGATE_LAST);
                let maybe_range: CharRange? = CharRange.try_from_range(start, end) catch (e) {
                    CharRangeError => null,
                };
                assert.equal(maybe_range != null, characters);
                let range = maybe_range ?? return;
                assert.is_true(start <= range.first());
                assert.is_true(range.last() <= end);
                let cp = start;
                while (cp < range.first()) {
                    assert.is_true(!is_unicode_scalar(cp));
                    cp += 1;
                }
                let cp2 = range.last() + 1;
                while (cp2 <= end) {
                    assert.is_true(!is_unicode_scalar(cp2));
                    cp2 += 1;
                }

                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(seed));
                let sampled_cp = range.sample_code_point(rng);
                assert.is_true(range.contains(sampled_cp));
                assert.is_true(CharSetEntry.range(range).accepts(_cp_to_string(sampled_cp)));
            },
            cases = 200,
        );
        assert.is_true(true)
    }

    test "char_range_serialises_and_hashes_as_its_code_points" {
        hegel_test.hegel(
            (tc) -> {
                let range = tc.draw(_test_char_ranges());
                let code_points = range.to_code_point_range();

                let json = baml.json.from(range);
                let expected_json: baml.json.json =
                    { "start": code_points.start, "end": code_points.end };
                assert.equal(json, expected_json);
                assert.equal(baml.json.to<CharRange>(json), range);

                let h1 = stdx.hash.StableHasher.default();
                range.hash_stable(h1);
                let h2 = stdx.hash.StableHasher.default();
                hash_u32_range(code_points, h2);
                assert.equal(h1.finish(), h2.finish());
            },
            cases = 200,
        );
        assert.is_true(true)
    }

    test "char_range_samples_every_character_across_surrogates" {
        hegel_test.hegel(
            (tc) -> {
                let start = _SURROGATE_FIRST - tc.draw(hegel_test.integers(1, 8));
                let end = _SURROGATE_LAST + tc.draw(hegel_test.integers(1, 8));
                let range = CharRange.try_from_range(start, end) catch (e) {
                    CharRangeError => baml.sys.panic(e.message),
                };
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(seed));
                // At most 16 characters, so 2000 samples do not miss one by chance.
                let sampled: map<string, bool> = {};
                let i = 0;
                while (i < 2000) {
                    sampled.set(`${range.sample_code_point(rng)}`, true);
                    i += 1;
                }
                let expected: map<string, bool> = {};
                let cp = start;
                while (cp <= end) {
                    if (is_unicode_scalar(cp)) {
                        expected.set(`${cp}`, true);
                    }
                    cp += 1;
                }
                assert.equal(sampled, expected);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "char_range_errors" {
        let error_of = (start: int, end: int) -> string {
            let msg = {
                CharRange.try_from_range(start, end);
                ""
            } catch (e) {
                let ce: CharRangeError => ce.to_string(),
            };
            msg
        };
        let actual = [
            error_of(0xD800, 0xDFFF),
            error_of(0xDC00, 0xDC00),
            error_of(0, 0x110000),
        ]
        .join("\n");
        let expected = `
            charset range 0xd800 to 0xdfff has only surrogates (0xd800 to 0xdfff), which are not characters
            charset range 0xdc00 to 0xdc00 has only surrogates (0xd800 to 0xdfff), which are not characters
            charset range 0x0 to 0x110000 ends above the last code point, 0x10ffff
        `;
        assert.equal(actual, expected)
    }

    test "string_generator_regexp_format_and_json_roundtrip" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = _test_seed_bytes(42));
        let re_gen = StringGenerator.regexp(`[a-z]{2,4}-[0-9]{3}`);
        let i = 0;
        while (i < 20) {
            let s = re_gen.generate(rng);
            assert.is_true(re_gen.accepts(s));
            i += 1;
        }

        let text_gen = StringGenerator.text(root.render.RangeInclusive.new(1, 5));
        let email_gen = StringGenerator.email();
        let range = CharRange.try_from_range(0x41, 0x5A) catch (e) {
            CharRangeError => baml.sys.panic(e.message),
        };
        let cs_gen =
            StringGenerator.charset([CharSetEntry.range(range), CharSetEntry.literal("ab")]);

        assert.equal(`${root.render.formatted(text_gen)}`, "<text 1..=5>");
        assert.equal(`${root.render.formatted(email_gen)}`, "<email>");
        assert.equal(
            `${root.render.formatted(re_gen)}`,
            "<regexp \"[a-z]{2,4}-[0-9]{3}\">",
        );
        assert.equal(
            `${root.render.formatted(cs_gen)}`,
            "<charset \\u{65}..=\\u{90}\"ab\">",
        );

        for (let g in [text_gen, email_gen, re_gen, cs_gen]) {
            let encoded = baml.json.from(g);
            let decoded = baml.json.to<StringGenerator>(encoded);
            assert.equal(decoded, g);
        }
        assert.is_true(true)
    }
}
