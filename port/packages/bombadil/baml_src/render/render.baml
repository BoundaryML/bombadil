// Human-readable formatting interface for actions, templates, and primitives.
// Port of `lib/bombadil/src/render.rs`.

/// Formats values for human-readable display in the fuzzer UI and logs.
interface Format {
    function format(self) -> string throws never;
}

/// Inclusive range `[start, end]` supporting `Format`.
class RangeInclusive<T> {
    start: T,
    end: T,

    function new(start: T, end: T) -> RangeInclusive<T> throws never {
        RangeInclusive {
            start: start,
            end: end,
        }
    }
}

/// Wrapper implementing `baml.ToString` via `Format.format`.
class Formatted<T extends Format> {
    value: T,

    function new(value: T) -> Formatted<T> throws never {
        Formatted { value: value }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.value.format()
        }
    }
}

/// Convenience constructor for `Formatted<T>`.
function formatted<T extends Format>(value: T) -> Formatted<T> throws never {
    Formatted { value: value }
}

/// Formats a floating-point number with 1 decimal place, matching Rust `{:.01}`.
function format_f64_1dp(value: float) -> string throws never {
    if (value.is_nan()) {
        return "NaN";
    }
    if (value.is_infinite()) {
        return if (value < 0.0) { "-inf" } else { "inf" };
    }
    let negative = value < 0.0 || (value == 0.0 && value.signum() < 0.0);
    let abs_val = value.abs();
    let scaled = (abs_val * 10.0).round();
    let sign = if (negative) { "-" } else { "" };
    // Avoid int overflow for huge magnitudes; format integer part via scaled.
    if (scaled >= 9007199254740992.0) {
        return `${sign}${abs_val}`;
    }
    let tenths = scaled.iround() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    let whole = tenths / 10;
    let frac = tenths % 10;
    `${sign}${whole}.${frac}`
}

/// Formats a string using Rust `{:?}` debug escaping.
function format_debug_string(s: string) -> string throws never {
    let out: string[] = ["\""];
    let i = 0;
    let n = s.length();
    while (i < n) {
        let ch = s.at(i) ?? "";
        let cp = s.code_point_at(i) ?? 0;
        let escaped = match (cp) {
            0x22 => "\\\"",
            0x5c => "\\\\",
            0x09 => "\\t",
            0x0a => "\\n",
            0x0d => "\\r",
            0x00 => "\\0",
            _ if cp < 0x20 || cp == 0x7f || (cp >= 0x80 && cp <= 0x9f) => `\\u{${int_to_hex(cp)}}`,
            _ => ch,
        };
        out.push(escaped);
        i += 1;
    }
    out.push("\"");
    out.join("")
}

function int_to_hex(n: int) -> string throws never {
    if (n == 0) {
        return "0";
    }
    let hex_digits = "0123456789abcdef";
    let digits: string[] = [];
    let v = n;
    while (v > 0) {
        let nibble = v & 0xf;
        digits.push(hex_digits.at(nibble) ?? "0");
        v = v >> 4;
    }
    digits.reverse();
    digits.join("")
}

implement Format for int {
    function format(self) -> string {
        `${self}`
    }
}

implement Format for float {
    function format(self) -> string {
        format_f64_1dp(self)
    }
}

implement Format for string {
    function format(self) -> string {
        format_debug_string(self)
    }
}

implement Format for baml.time.Duration {
    function format(self) -> string {
        bombadil_schema.duration.format_duration(
            self,
            bombadil_schema.duration.FormatDurationOptions {
                include_millis: true,
            },
        )
    }
}

implement<T extends Format> Format for RangeInclusive<T> {
    function format(self) -> string {
        `${self.start.format()}..=${self.end.format()}`
    }
}

testset "render" {
    test "formats_primitives_ranges_and_durations" {
        assert.equal(`${formatted(42)}`, "42");
        assert.equal(`${formatted(0.0)}`, "0.0");
        assert.equal(`${formatted(1.25)}`, "1.3");
        assert.equal(`${formatted(-3.14)}`, "-3.1");
        assert.equal(
            `${formatted("hello\n\"world\"")}`,
            "\"hello\\n\\\"world\\\"\"",
        );
        assert.equal(`${formatted(RangeInclusive.new(1, 10))}`, "1..=10");
        assert.equal(
            `${formatted(baml.time.Duration.from_milliseconds(65_123n))}`,
            "01:05.123",
        )
    }
}
