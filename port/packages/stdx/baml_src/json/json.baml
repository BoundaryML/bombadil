const BYTE_BACKSLASH = 0x5C; // '\'
const BYTE_LOWER_U = 0x75; // 'u'
const BYTE_LOWER_D = 0x64; // 'd'
const BYTE_UPPER_D = 0x44; // 'D'
const BYTE_LOWER_F = 0x66; // 'f'
const TRAILING_FIRST = 0xDC00;

/// JSON text with the escape of each lone UTF-16 surrogate replaced by
/// `\ufffd`, which is as long, or `null` if there is none.
///
/// Object keys can become equal, so a map decoder keeps only the last of
/// their members.
function replace_lone_surrogates(json: string) -> string? throws never {
    let bytes = json.to_utf8();
    let len = bytes.length();
    let first_slash = bytes.index_of(BYTE_BACKSLASH) ?? return null;

    let at = first_slash;
    let changed = false;

    while (at < len) {
        let next = find_escape(bytes, at, len) ?? break;
        at = next;
        let found = at;

        // After an odd number of backslashes this one is itself escaped.
        // Later escapes in a run follow a hex digit, so only the first can be.
        let backslashes = count_preceding_backslashes(bytes, at);
        if (backslashes % 2 == 0) {
            let outcome = process_escape_run(bytes, at, len);
            at = outcome.0;
            if (outcome.1) {
                changed = true;
            }
        }
        if (at == found) {
            at += 2;
        }
    }

    if (!changed) {
        return null;
    }
    // We only overwrote 4 ASCII hex digits after `\u` with ASCII `fffd`, so
    // the buffer is guaranteed to remain valid UTF-8.
    string.from_utf8(bytes) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`unreachable invalid UTF-8: ${e.message}`),
    }
}

function find_escape(bytes: uint8array, start: int, len: int) -> int? {
    let i = start;
    let limit = len - 1;
    while (i < limit) {
        if (bytes[i] == BYTE_BACKSLASH && bytes[i + 1] == BYTE_LOWER_U) {
            return i;
        }
        i += 1;
    }
    null
}

function count_preceding_backslashes(bytes: uint8array, pos: int) -> int {
    let count = 0;
    let i = pos - 1;
    while (i >= 0 && bytes[i] == BYTE_BACKSLASH) {
        count += 1;
        i -= 1;
    }
    count
}

function process_escape_run(bytes: uint8array, start: int, len: int) -> (int, bool) {
    let at = start;
    let changed = false;

    while (at + 6 <= len && bytes[at] == BYTE_BACKSLASH && bytes[at + 1] == BYTE_LOWER_U) {
        let first = bytes[at + 2];
        let a = bytes[at + 3];
        let b = bytes[at + 4];
        let c = bytes[at + 5];

        if (first != BYTE_LOWER_D && first != BYTE_UPPER_D) {
            // Not a surrogate, and nothing can start inside it unless a backslash appears.
            if (
                first == BYTE_BACKSLASH
                    || a == BYTE_BACKSLASH
                    || b == BYTE_BACKSLASH
                    || c == BYTE_BACKSLASH
            ) {
                break;
            }
            at += 6;
            continue;
        }

        let unit = surrogate(a, b, c) ?? break;
        let escape = at;
        at += 6;

        if (unit < TRAILING_FIRST && is_trailing_surrogate_escape(bytes, at, len)) {
            at += 6;
            continue;
        }

        // Replace the 4 hex digits in-place with `fffd` (`\ufffd` is the same length).
        bytes[escape + 2] = BYTE_LOWER_F;
        bytes[escape + 3] = BYTE_LOWER_F;
        bytes[escape + 4] = BYTE_LOWER_F;
        bytes[escape + 5] = BYTE_LOWER_D;
        changed = true;
    }

    (at, changed)
}

function is_trailing_surrogate_escape(bytes: uint8array, at: int, len: int) -> bool {
    if (at + 6 > len || bytes[at] != BYTE_BACKSLASH || bytes[at + 1] != BYTE_LOWER_U) {
        return false;
    }
    let first = bytes[at + 2];
    if (first != BYTE_LOWER_D && first != BYTE_UPPER_D) {
        return false;
    }
    let next = surrogate(bytes[at + 3], bytes[at + 4], bytes[at + 5]) ?? return false;
    next >= TRAILING_FIRST
}

/// The surrogate whose escape is `\ud` and these three ASCII hex digits.
function surrogate(a: int, b: int, c: int) -> int? {
    let ha = hex_digit(a);
    let hb = hex_digit(b);
    let hc = hex_digit(c);
    if (ha < 8 || hb < 0 || hc < 0) {
        return null;
    }
    0xD000 | (ha << 8) | (hb << 4) | hc
}

function hex_digit(byte: int) -> int {
    if (byte >= 0x30 && byte <= 0x39) {
        return byte - 0x30;
    }
    if (byte >= 0x61 && byte <= 0x66) {
        return byte - 0x61 + 10;
    }
    if (byte >= 0x41 && byte <= 0x46) {
        return byte - 0x41 + 10;
    }
    -1
}

// ============================================================================
// Tests
// ============================================================================

function format_u16_escape(unit: int, uppercase: bool) -> string {
    let hex_chars = if (uppercase) {
        [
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
        ]
    } else {
        [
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
            "a",
            "b",
            "c",
            "d",
            "e",
            "f",
        ]
    };
    let d3 = hex_chars[(unit >> 12) & 0xF];
    let d2 = hex_chars[(unit >> 8) & 0xF];
    let d1 = hex_chars[(unit >> 4) & 0xF];
    let d0 = hex_chars[unit & 0xF];
    `\\u${d3}${d2}${d1}${d0}`
}

function draw_utf16_chunks(rng: baml.random.Xoshiro256PlusPlus) -> int[] {
    let sample_bytes = "\"/ud8Dc0fF\n\t\u0000 ".to_utf8();
    let count = int.random(0, 12, rng = rng);
    let units: int[] = [];
    let i = 0;
    while (i < count) {
        let kind = int.random(0, 6, rng = rng);
        match (kind) {
            0 => {
                units.push(int.random(0xD800, 0xDC00, rng = rng));
            },
            1 => {
                units.push(int.random(0xDC00, 0xE000, rng = rng));
            },
            2 => {
                let slashes = int.random(1, 4, rng = rng);
                let j = 0;
                while (j < slashes) {
                    units.push(BYTE_BACKSLASH);
                    j += 1;
                }
            },
            3 => {
                let unit = int.random(0xD800, 0xE000, rng = rng);
                let esc = format_u16_escape(unit, int.random(0, 2, rng = rng) == 1);
                for (let cp in esc.to_code_points()) {
                    units.push(cp);
                }
            },
            4 => {
                let idx = int.random(0, sample_bytes.length(), rng = rng);
                units.push(sample_bytes[idx]);
            },
            _ => {
                units.push(int.random(0, 0x10000, rng = rng));
            },
        }
        i += 1;
    }
    units
}

function encode_code_point_for_json(
    cp: int,
    units: int[],
    rng: baml.random.Xoshiro256PlusPlus,
) -> string {
    if (int.random(0, 2, rng = rng) == 1) {
        let quoted = baml.json.stringify(string.from_code_points([cp]));
        return quoted.slice(1, quoted.length() - 1);
    }
    units
        .map((u) -> {
            format_u16_escape(u, int.random(0, 2, rng = rng) == 1)
        })
        .join("")
}

function decode_utf16_lossy_and_json(
    units: int[],
    rng: baml.random.Xoshiro256PlusPlus,
) -> (string, string, bool) {
    let lossy_cps: int[] = [];
    let json_parts: string[] = ["\""];
    let has_lone = false;
    let i = 0;
    let n = units.length();

    while (i < n) {
        let u = units[i];
        let is_high = u >= 0xD800 && u <= 0xDBFF;
        let is_low = u >= 0xDC00 && u <= 0xDFFF;

        if (is_high && i + 1 < n && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
            let lo = units[i + 1];
            let cp = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00);
            lossy_cps.push(cp);
            json_parts.push(encode_code_point_for_json(cp, [u, lo], rng));
            i += 2;
        } else if (is_high || is_low) {
            has_lone = true;
            lossy_cps.push(0xFFFD);
            json_parts.push(format_u16_escape(u, int.random(0, 2, rng = rng) == 1));
            i += 1;
        } else {
            lossy_cps.push(u);
            json_parts.push(encode_code_point_for_json(u, [u], rng));
            i += 1;
        }
    }

    json_parts.push("\"");
    (
        string.from_code_points(lossy_cps),
        json_parts.join(""),
        has_lone,
    )
}

testset "json" {
    test "replaces_lone_surrogates_in_every_position" {
        let cases: (string, string)[] = [
            (`"\\ud83d"`, `"\\ufffd"`),
            (`"\\ud83dx"`, `"\\ufffdx"`),
            (`"x\\ude00"`, `"x\\ufffd"`),
            (`"\\ud83d\\n"`, `"\\ufffd\\n"`),
            (`"\\ud83d\\\\ude00"`, `"\\ufffd\\\\ude00"`),
            (`"\\ud83d\\u0041"`, `"\\ufffd\\u0041"`),
            (`"\\ud83d\\ud83d\\ude00"`, `"\\ufffd\\ud83d\\ude00"`),
            (`"\\ude00\\ud83d"`, `"\\ufffd\\ufffd"`),
            (`"\\ud83d\\ude00"`, `"\\ud83d\\ude00"`),
            (`"\\ud800\\udc00"`, `"\\ud800\\udc00"`),
            (`"\\udbff\\udfff"`, `"\\udbff\\udfff"`),
            (`"\\udc00\\udc00"`, `"\\ufffd\\ufffd"`),
            (`"\\udbff\\ue000"`, `"\\ufffd\\ue000"`),
            (`"\\ud7ff\\udc00"`, `"\\ud7ff\\ufffd"`),
            (`"\\ud800\\udbff"`, `"\\ufffd\\ufffd"`),
            (`"\\\\u\\ud800"`, `"\\\\u\\ufffd"`),
            (`"\\uD83D\\uDE00\\uDE00"`, `"\\uD83D\\uDE00\\ufffd"`),
            (`"\\\\ud83d"`, `"\\\\ud83d"`),
            (`"\\\\\\ud83d"`, `"\\\\\\ufffd"`),
            (`"\\ud83d\\ude0"`, `"\\ufffd\\ude0"`),
            (`"\\ud83d\\`, `"\\ufffd\\`),
        ];

        for (let pair in cases) {
            let input = pair.0;
            let expected = pair.1;
            let replaced = replace_lone_surrogates(input);
            if (input == expected) {
                assert.equal(replaced, null);
            } else {
                assert.equal(replaced, expected);
            }
        }
        assert.equal(cases.length(), 21)
    }

    test "decodes_as_lossy_utf16" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            42,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            26,
            27,
            28,
            29,
            30,
            31,
        ]));

        let case_idx = 0;
        while (case_idx < 250) {
            let units = draw_utf16_chunks(rng);
            let built = decode_utf16_lossy_and_json(units, rng);
            let lossy = built.0;
            let json_text = built.1;
            let lone = built.2;

            let replaced = replace_lone_surrogates(json_text);
            assert.equal(replaced != null, lone);

            let raw_failed = false;
            let _raw = baml.json.decode<string>(json_text) catch (e) {
                baml.json.ParseError | baml.json.DecodeError => {
                    raw_failed = true;
                    ""
                },
            };
            assert.equal(raw_failed, lone);

            let effective = replaced ?? json_text;
            assert.equal(effective.byte_length(), json_text.byte_length());
            assert.equal(baml.json.decode<string>(effective), lossy);

            case_idx += 1;
        }
        assert.equal(case_idx, 250)
    }

    test "returns_null_when_no_backslash_or_non_surrogate_escapes" {
        assert.equal(replace_lone_surrogates(`{"hello": "world"}`), null);
        assert.equal(replace_lone_surrogates(`"\\u0041\\u00e9\\u4e2d"`), null);
        assert.equal(replace_lone_surrogates(`"\\u00\\ud83d"`), `"\\u00\\ufffd"`)
    }
}
