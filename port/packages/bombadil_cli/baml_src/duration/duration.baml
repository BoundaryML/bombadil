// Human-readable duration parsing and formatting for CLI flags.
// Port of `lib/bombadil-cli/src/duration.rs`.

const U64_MAX: bigint = 18446744073709551615n;

/// Error raised when parsing a CLI duration string fails.
class DurationParseError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// Parses a positive duration string with a single unit suffix:
/// `s` (seconds), `m` (minutes), `h` (hours), or `d` (days).
function parse_duration(raw: string) -> baml.time.Duration throws DurationParseError {
    let s = raw.trim();
    let split_idx = _first_non_ascii_digit(s)
        ?? throw DurationParseError {
            message: `missing unit suffix in ${bombadil.render.format_debug_string(s)} (expected s, m, h, or d)`,
        };

    let digits = s.slice(0, split_idx);
    let suffix = s.slice(split_idx, s.length());

    if (!digits) {
        throw DurationParseError {
            message: `missing number before unit in ${bombadil.render.format_debug_string(s)} (expected e.g. 30s, 5m, 2h, 1d)`,
        };
    }

    let value = _parse_u64(digits)
        ?? throw DurationParseError {
            message: `invalid number in ${bombadil.render.format_debug_string(s)}`,
        };

    let multiplier: bigint = match (suffix) {
        "s" => 1n,
        "m" => 60n,
        "h" => 3600n,
        "d" => 86400n,
        _ => throw DurationParseError {
            message: `unknown unit ${bombadil.render.format_debug_string(suffix)} (expected s, m, h, or d)`,
        },
    };

    let seconds = value * multiplier;
    if (seconds > U64_MAX) {
        throw DurationParseError {
            message: "duration value too large",
        };
    }
    if (seconds == 0n) {
        throw DurationParseError {
            message: "duration must be greater than zero",
        };
    }
    baml.time.Duration.from_seconds(seconds)
}

/// Formats a duration using the largest exact unit among `d`, `h`, `m`, and `s`.
function format_duration(d: baml.time.Duration) -> string throws never {
    let secs = d.to_seconds();
    if (secs == 0n) {
        return "0s";
    }
    if (secs % 86400n == 0n) {
        `${secs / 86400n}d`
    } else if (secs % 3600n == 0n) {
        `${secs / 3600n}h`
    } else if (secs % 60n == 0n) {
        `${secs / 60n}m`
    } else {
        `${secs}s`
    }
}

/// Clap value parser validating positive CLI duration strings.
function duration_value_parser() -> clap.ValueParserFn throws never {
    (raw: string) -> string {
        let _ = parse_duration(raw) catch (e) {
            let err: DurationParseError => throw clap.ValueParseError {
                message: err.message,
            },
        };
        raw
    }
}

function _first_non_ascii_digit(s: string) -> int? throws never {
    let i = 0;
    let n = s.length();
    while (i < n) {
        let cp = s.code_point_at(i) ?? 0;
        if (cp < 0x30 || cp > 0x39) {
            return i;
        }
        i += 1;
    }
    null
}

function _parse_u64(digits: string) -> bigint? throws never {
    let acc = 0n;
    let i = 0;
    let n = digits.length();
    while (i < n) {
        let cp = digits.code_point_at(i) ?? return null;
        if (cp < 0x30 || cp > 0x39) {
            return null;
        }
        acc = acc * 10n + (cp - 0x30 + 0n);
        if (acc > U64_MAX) {
            return null;
        }
        i += 1;
    }
    acc
}

// ============================================================================
// Tests (port of lib/bombadil-cli/src/duration.rs)
// ============================================================================

testset "duration" {
    test "roundtrip" {
        hegel_test.hegel(
            (tc) -> {
                let secs = tc.draw(hegel_test.integers(1, 1_000_000_000));
                let d = baml.time.Duration.from_seconds(secs + 0n);
                let formatted = format_duration(d);
                let parsed = parse_duration(formatted) catch (e) {
                    let err: DurationParseError => baml.sys.panic(err.message),
                };
                assert.equal(parsed, d);
            },
            cases = 80,
        );
        assert.is_true(true)
    }

    test "rejects_compound_duration" {
        let failed = {
            parse_duration("1h30m");
            false
        } catch (e) {
            DurationParseError => true,
        };
        assert.is_true(failed)
    }

    test "rejects_zero" {
        let err = {
            parse_duration("0s");
            ""
        } catch (e) {
            let de: DurationParseError => de.message,
        };
        assert.equal(err, "duration must be greater than zero")
    }

    test "rejects_invalid_input" {
        let failed = {
            parse_duration("abc");
            false
        } catch (e) {
            DurationParseError => true,
        };
        assert.is_true(failed)
    }

    test "handles_all_units_and_overflow" {
        assert.equal(parse_duration("30s"), baml.time.Duration.from_seconds(30n));
        assert.equal(parse_duration("5m"), baml.time.Duration.from_seconds(300n));
        assert.equal(parse_duration("2h"), baml.time.Duration.from_seconds(7200n));
        assert.equal(
            parse_duration("1d"),
            baml.time.Duration.from_seconds(86400n),
        );
        assert.equal(format_duration(baml.time.Duration.from_seconds(0n)), "0s");
        assert.equal(
            format_duration(baml.time.Duration.from_seconds(86400n)),
            "1d",
        );
        assert.equal(
            format_duration(baml.time.Duration.from_seconds(7200n)),
            "2h",
        );
        assert.equal(format_duration(baml.time.Duration.from_seconds(180n)), "3m");
        assert.equal(format_duration(baml.time.Duration.from_seconds(45n)), "45s");

        let overflow = {
            parse_duration("18446744073709551615d");
            ""
        } catch (e) {
            let de: DurationParseError => de.message,
        };
        assert.equal(overflow, "duration value too large");

        let missing_unit = {
            parse_duration("42");
            ""
        } catch (e) {
            let de: DurationParseError => de.message,
        };
        assert.contains(missing_unit, "missing unit suffix")
    }
}
