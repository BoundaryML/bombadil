// Safe HTML/SVG escaping and numeric/debug formatting helpers shared across inspector views.

const _HEX_CHARS = "0123456789abcdef";

/// Escapes HTML special characters (`&`, `<`, `>`, `"`, `'`) for safe use in
/// both element text content and double-quoted attribute values.
function escape_html(text: string) -> string throws never {
    text
        .replace_all("&", "&amp;")
        .replace_all("<", "&lt;")
        .replace_all(">", "&gt;")
        .replace_all("\"", "&quot;")
        .replace_all("'", "&#39;")
}

/// Returns true iff every character is printable or a newline/tab.
/// Matches Rust `s.chars().all(|c| !c.is_control() || c == '\n' || c == '\t')`.
function is_printable(text: string) -> bool throws never {
    text.chars().every((c) -> {
        !c.is_control() || c == "\n" || c == "\t"
    })
}

function _hex_u32(code_point: int) -> string {
    if (code_point <= 0) {
        return "0";
    }
    let digits: string[] = [];
    let n = code_point;
    while (n > 0) {
        let nibble = n % 16;
        let ch = _HEX_CHARS.at(nibble) ?? "0";
        digits.push(ch);
        n = n / 16;
    }
    let reversed: string[] = [];
    let i = digits.length() - 1;
    while (i >= 0) {
        reversed.push(digits[i]);
        i -= 1;
    }
    reversed.join("")
}

function _escape_debug_char(ch: string) -> string {
    match (ch) {
        "\\" => "\\\\",
        "\"" => "\\\"",
        "\n" => "\\n",
        "\r" => "\\r",
        "\t" => "\\t",
        _ => {
            if (ch.is_control()) {
                let cp = ch.code_point_at(0) ?? 0;
                if (cp == 0) {
                    "\\0"
                } else {
                    `\\u{${_hex_u32(cp)}}`
                }
            } else {
                ch
            }
        },
    }
}

/// Formats a string like Rust's `{s:?}` debug representation.
function format_debug_string(text: string) -> string throws never {
    let escaped = text
        .chars()
        .map((ch) -> { _escape_debug_char(ch) })
        .join("");
    `"${escaped}"`
}

/// Formats a float with 1 decimal place (like Rust `{:.1}`).
function format_fixed_1(value: float) -> string throws never {
    if (!value.is_finite()) {
        return value.to_string();
    }
    let negative = value < 0.0;
    let abs_val = if (negative) { 0.0 - value } else { value };
    let tenths = (abs_val * 10.0).iround() catch (e) {
        baml.errors.InvalidArgument => return value.to_string(),
    };
    let whole = tenths / 10;
    let frac = tenths % 10;
    let sign = if (negative) { "-" } else { "" };
    `${sign}${whole}.${frac}`
}

/// Formats a float rounded to 0 decimal places (like Rust `{:.0}`).
function format_fixed_0(value: float) -> string throws never {
    if (!value.is_finite()) {
        return value.to_string();
    }
    let rounded = value.iround() catch (e) {
        baml.errors.InvalidArgument => return value.to_string(),
    };
    `${rounded}`
}

/// Formats a float for SVG/CSS attributes, omitting trailing `.0` on exact
/// whole numbers to match Rust's `f64::to_string()`.
function format_svg_number(value: float) -> string throws never {
    if (!value.is_finite()) {
        return value.to_string();
    }
    if (value == 0.0) {
        return "0";
    }
    if (value == value.trunc()) {
        let as_int = value.itrunc() catch (e) {
            baml.errors.InvalidArgument => return value.to_string(),
        };
        return `${as_int}`;
    }
    value.to_string()
}

/// Converts a `bigint` to an IEEE-754 `float`.
function bigint_to_float(value: bigint) -> float throws never {
    float.parse(value.to_string()) catch (e) {
        baml.errors.ParseError => 0.0,
    }
}

/// Clamps `value` into `[min_val, max_val]`.
function clamp_float(value: float, min_val: float, max_val: float) -> float throws never {
    if (value < min_val) {
        min_val
    } else if (value > max_val) {
        max_val
    } else {
        value
    }
}

/// Returns the smaller of `a` and `b`.
function min_float(a: float, b: float) -> float throws never {
    if (a < b) {
        a
    } else {
        b
    }
}

/// Returns the larger of `a` and `b`.
function max_float(a: float, b: float) -> float throws never {
    if (a > b) {
        a
    } else {
        b
    }
}

function _pad_left_zeros(text: string, width: int) -> string {
    let missing = width - text.length();
    if (missing <= 0) {
        text
    } else {
        `${"0".repeat(missing)}${text}`
    }
}

function _trim_trailing_zeros(digits: string) -> string {
    let end = digits.length();
    while (end > 0 && digits.at(end - 1) == "0") {
        end -= 1;
    }
    digits.slice(0, end)
}

function _format_scaled_unit(
    total_ns: bigint,
    unit_ns: bigint,
    frac_width: int,
    suffix: string,
) -> string {
    let whole = total_ns / unit_ns;
    let rem = total_ns % unit_ns;
    if (rem == 0n) {
        return `${whole}${suffix}`;
    }
    let frac = _trim_trailing_zeros(_pad_left_zeros(rem.to_string(), frac_width));
    `${whole}.${frac}${suffix}`
}

/// Formats a `baml.time.Duration` to match Rust's `Debug` implementation
/// (`format!("{:?}", duration)`), e.g. `0ns`, `500ns`, `1.25µs`, `12.5ms`, `1.5s`.
function format_rust_duration_debug(duration: baml.time.Duration) -> string throws never {
    let ns = duration.to_nanoseconds();
    let sign = if (ns < 0n) { "-" } else { "" };
    let abs_ns = ns.abs();
    let body = if (abs_ns == 0n) {
        "0ns"
    } else if (abs_ns >= 1_000_000_000n) {
        _format_scaled_unit(abs_ns, 1_000_000_000n, 9, "s")
    } else if (abs_ns >= 1_000_000n) {
        _format_scaled_unit(abs_ns, 1_000_000n, 6, "ms")
    } else if (abs_ns >= 1_000n) {
        _format_scaled_unit(abs_ns, 1_000n, 3, "µs")
    } else {
        `${abs_ns}ns`
    };
    `${sign}${body}`
}
