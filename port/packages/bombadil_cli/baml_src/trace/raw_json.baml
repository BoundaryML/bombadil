// Raw JSON scanning, member extraction, and terminal-safe escaping for traces.
// Shared between `root.trace` and `root.inspect_server` (port of `Members` and
// escaping helpers in `lib/bombadil-cli/src/trace.rs`).

const _U64_MAX: bigint = 18446744073709551615n;
const _RAW_VALUE_TOKEN: string = "$serde_json::private::RawValue";
const _HEX_DIGITS: string = "0123456789abcdef";

/// One ordered `(key, raw_json_value)` member of a JSON object, preserving
/// duplicate keys and exact raw JSON tokens (numbers, formatting, etc.).
class JsonMember {
    name: string,
    raw_value: string,
}

/// Parsed top-level state metadata for `bombadil trace` text display.
class ParsedMetadata {
    action_raw: string?,
    violations: string[],
}

/// The `state` of a browser trace entry, as far as `bombadil trace` shows it.
class BrowserState {
    url: string?,
    screenshot: string?,
}

/// `text` with control characters and backslashes escaped as in Rust
/// `char::escape_debug`, and invisible/bidi Unicode format characters escaped
/// as `\u{...}`.
function printable(text: string) -> string throws never {
    let out: string[] = [];
    let i = 0;
    let n = text.length();
    while (i < n) {
        let ch = text.at(i) ?? "";
        let cp = text.code_point_at(i) ?? 0;
        if (cp == 0x5c) {
            out.push("\\\\");
        } else if (is_control_char(cp)) {
            out.push(_escape_debug_control(cp));
        } else if (is_format_character(cp)) {
            out.push(`\\u{${_int_to_hex_min(cp)}}`);
        } else {
            out.push(ch);
        }
        i += 1;
    }
    out.join("")
}

/// `printable(text)` enclosed in double quotes with embedded `"` escaped.
function quoted(text: string) -> string throws never {
    let escaped = printable(text).replace_all("\"", "\\\"");
    `"${escaped}"`
}

/// Whether Unicode scalar `cp` is a C0/DEL/C1 control character (`char::is_control`).
function is_control_char(cp: int) -> bool throws never {
    cp <= 0x1f || (cp >= 0x7f && cp <= 0x9f)
}

/// Unicode format characters (Cf) plus U+2028/U+2029 (line/paragraph separators).
function is_format_character(cp: int) -> bool throws never {
    cp == 0x00ad
        || (cp >= 0x0600 && cp <= 0x0605)
        || cp == 0x061c
        || cp == 0x06dd
        || cp == 0x070f
        || (cp >= 0x0890 && cp <= 0x0891)
        || cp == 0x08e2
        || cp == 0x180e
        || (cp >= 0x200b && cp <= 0x200f)
        || (cp >= 0x2028 && cp <= 0x202e)
        || (cp >= 0x2060 && cp <= 0x2064)
        || (cp >= 0x2066 && cp <= 0x206f)
        || cp == 0xfeff
        || (cp >= 0xfff9 && cp <= 0xfffb)
        || cp == 0x110bd
        || cp == 0x110cd
        || (cp >= 0x13430 && cp <= 0x1343f)
        || (cp >= 0x1bca0 && cp <= 0x1bca3)
        || (cp >= 0x1d173 && cp <= 0x1d17a)
        || cp == 0xe0001
        || (cp >= 0xe0020 && cp <= 0xe007f)
}

/// Strips JSON whitespace (` `, `\t`, `\n`, `\r`) outside string literals.
function compact_json(json: string) -> string throws never {
    let out: string[] = [];
    let in_string = false;
    let after_backslash = false;
    let i = 0;
    let n = json.length();
    while (i < n) {
        let ch = json.at(i) ?? "";
        if (in_string) {
            if (after_backslash) {
                after_backslash = false;
            } else if (ch == "\\") {
                after_backslash = true;
            } else if (ch == "\"") {
                in_string = false;
            }
            out.push(ch);
        } else if (ch == "\"") {
            in_string = true;
            out.push(ch);
        } else if (!(ch is " " | "\t" | "\n" | "\r")) {
            out.push(ch);
        }
        i += 1;
    }
    out.join("")
}

/// Compacts `line` and escapes control and format characters as JSON `\uXXXX`
/// escapes (UTF-16 surrogate pairs above U+FFFF).
function escape_json_line(line: string) -> string throws never {
    let compacted = compact_json(line);
    let out: string[] = [];
    let i = 0;
    let n = compacted.length();
    while (i < n) {
        let ch = compacted.at(i) ?? "";
        let cp = compacted.code_point_at(i) ?? 0;
        if (is_control_char(cp) || is_format_character(cp)) {
            out.push(_encode_json_u_escape(cp));
        } else {
            out.push(ch);
        }
        i += 1;
    }
    out.join("")
}

/// Parses a raw JSON object string into its ordered members (preserving
/// duplicate keys and exact raw values). Returns `null` if `raw` is not a
/// valid JSON object.
function parse_json_object_members(raw: string) -> JsonMember[]? throws never {
    let n = raw.length();
    let pos = _skip_ws(raw, 0, n);
    if (pos >= n || raw.at(pos) != "{") {
        return null;
    }
    pos = _skip_ws(raw, pos + 1, n);
    let members: JsonMember[] = [];
    if (pos < n && raw.at(pos) == "}") {
        let after = _skip_ws(raw, pos + 1, n);
        return if (after == n) { members } else { null };
    }
    while (pos < n) {
        let key_end = _skip_json_string(raw, pos, n) ?? return null;
        let key = parse_json_string(raw.slice(pos, key_end)) ?? return null;
        pos = _skip_ws(raw, key_end, n);
        if (pos >= n || raw.at(pos) != ":") {
            return null;
        }
        let val_start = _skip_ws(raw, pos + 1, n);
        let val_end = _skip_json_value(raw, val_start, n) ?? return null;
        members.push(JsonMember {
            name: key,
            raw_value: raw.slice(val_start, val_end),
        });
        pos = _skip_ws(raw, val_end, n);
        if (pos >= n) {
            return null;
        }
        let sep = raw.at(pos) ?? "";
        if (sep == "}") {
            let after = _skip_ws(raw, pos + 1, n);
            return if (after == n) { members } else { null };
        }
        if (sep != ",") {
            return null;
        }
        pos = _skip_ws(raw, pos + 1, n);
    }
    null
}

/// Parses a raw JSON array string into its raw element slices.
function parse_json_array_elements(raw: string) -> string[]? throws never {
    let n = raw.length();
    let pos = _skip_ws(raw, 0, n);
    if (pos >= n || raw.at(pos) != "[") {
        return null;
    }
    pos = _skip_ws(raw, pos + 1, n);
    let elements: string[] = [];
    if (pos < n && raw.at(pos) == "]") {
        let after = _skip_ws(raw, pos + 1, n);
        return if (after == n) { elements } else { null };
    }
    while (pos < n) {
        let val_end = _skip_json_value(raw, pos, n) ?? return null;
        elements.push(raw.slice(pos, val_end));
        pos = _skip_ws(raw, val_end, n);
        if (pos >= n) {
            return null;
        }
        let sep = raw.at(pos) ?? "";
        if (sep == "]") {
            let after = _skip_ws(raw, pos + 1, n);
            return if (after == n) { elements } else { null };
        }
        if (sep != ",") {
            return null;
        }
        pos = _skip_ws(raw, pos + 1, n);
    }
    null
}

/// Decodes a raw JSON string token (including quotes), returning `null` if invalid.
function parse_json_string(raw: string) -> string? throws never {
    let trimmed = raw.trim();
    if (!trimmed.starts_with("\"") || !trimmed.ends_with("\"")) {
        return null;
    }
    baml.json.decode<string>(trimmed) catch (_) {
        baml.json.ParseError | baml.json.DecodeError => null,
    }
}

/// Parses a raw JSON non-negative `u64` integer token (no sign, fraction, or exponent).
function parse_json_u64(raw: string) -> bigint? throws never {
    let s = raw.trim();
    if (!s) {
        return null;
    }
    if (s.length() > 1 && s.starts_with("0")) {
        return null;
    }
    let acc = 0n;
    let i = 0;
    let n = s.length();
    while (i < n) {
        let cp = s.code_point_at(i) ?? return null;
        if (cp < 0x30 || cp > 0x39) {
            return null;
        }
        acc = acc * 10n + (cp - 0x30 + 0n);
        if (acc > _U64_MAX) {
            return null;
        }
        i += 1;
    }
    acc
}

/// Reads the `timestamp` of a state's metadata on its own (returns `null` if
/// absent or invalid).
function read_timestamp(raw_json: string) -> bigint? throws never {
    let members = parse_json_object_members(raw_json) ?? return null;
    let found: bigint? = null;
    for (let m in members) {
        if (m.name == "timestamp") {
            let ts = parse_json_u64(m.raw_value) ?? return null;
            found = ts;
        }
    }
    found
}

/// Reads the state metadata for text display if it is a JSON object without
/// the `$serde_json::private::RawValue` token, with valid optional `timestamp`
/// (`u64`) and valid optional `violations` (array of objects with string `name`).
function read_metadata(raw_json: string) -> ParsedMetadata? throws never {
    let members = parse_json_object_members(raw_json) ?? return null;
    let action_raw: string? = null;
    let violations_raw: string? = null;
    for (let m in members) {
        if (m.name == _RAW_VALUE_TOKEN) {
            return null;
        }
        if (m.name == "timestamp") {
            let _ = parse_json_u64(m.raw_value) ?? return null;
        } else if (m.name == "action") {
            let trimmed = m.raw_value.trim();
            action_raw = if (trimmed == "null") {
                null
            } else {
                m.raw_value
            };
        } else if (m.name == "violations") {
            violations_raw = m.raw_value;
        }
    }
    let violations: string[] = [];
    if let vraw: string = violations_raw {
        let elems = parse_json_array_elements(vraw) ?? return null;
        for (let elem in elems) {
            let name = _read_violation_name(elem) ?? return null;
            violations.push(name);
        }
    }
    ParsedMetadata {
        action_raw: action_raw,
        violations: violations,
    }
}

/// Reads `state.url` and `state.screenshot` (when strings) from raw browser metadata.
function read_browser_state(raw_json: string) -> BrowserState throws never {
    let empty = BrowserState {
        url: null,
        screenshot: null,
    };
    let state_raw = _find_member_raw(raw_json, "state") ?? return empty;
    let state_members = parse_json_object_members(state_raw) ?? return empty;
    let url: string? = null;
    let screenshot: string? = null;
    for (let m in state_members) {
        if (m.name == "url") {
            url = parse_json_string(m.raw_value);
        } else if (m.name == "screenshot") {
            screenshot = parse_json_string(m.raw_value);
        }
    }
    BrowserState {
        url: url,
        screenshot: screenshot,
    }
}

/// Reads `state.scroll_offset` (non-negative int) from raw terminal metadata.
function read_scroll_offset(raw_json: string) -> int? throws never {
    let state_raw = _find_member_raw(raw_json, "state") ?? return null;
    let offset_raw = _find_member_raw(state_raw, "scroll_offset") ?? return null;
    let val = parse_json_u64(offset_raw) ?? return null;
    val.to_int() catch (_) {
        baml.errors.InvalidArgument => null,
    }
}

/// Formats a serde-tagged action (`{"Name": {...}}` or `"Name"`) cleanly,
/// matching `trace::describe_action`.
function describe_action(raw_action: string) -> string throws never {
    if let variant: string = parse_json_string(raw_action) {
        return _format_action_name(variant);
    }
    if let members: JsonMember[] = parse_json_object_members(raw_action) {
        if (members.length() == 1) {
            let only = members[0];
            let fields = compact_json(only.raw_value);
            return if (fields == "{}") {
                _format_action_name(only.name)
            } else {
                `${_format_action_name(only.name)} ${printable(fields)}`
            };
        }
    }
    printable(compact_json(raw_action))
}

/// Returns `raw_metadata` with any `snapshots` entries having `excluded: true`
/// removed, or `raw_metadata` unchanged if it does not parse as finite JSON.
function without_excluded_snapshots(raw_metadata: string) -> string throws never {
    let parsed = baml.json.parse(raw_metadata) catch (_) {
        baml.json.ParseError => return raw_metadata,
    };
    if (!_all_json_numbers_finite(parsed)) {
        return raw_metadata;
    }
    match (parsed) {
        let obj: map<string, baml.json.json> => {
            if (obj.has("snapshots")) {
                match (obj["snapshots"]) {
                    let snaps: baml.json.json[] => {
                        let kept = snaps.filter((s) -> { !_is_excluded_snapshot(s) });
                        obj.set("snapshots", kept);
                    },
                    _ => {},
                }
            }
            baml.json.stringify(obj) catch (_) {
                baml.json.SerializationError => raw_metadata,
            }
        },
        _ => baml.json.stringify(parsed) catch (_) {
            baml.json.SerializationError => raw_metadata,
        },
    }
}

/// Checks whether a raw JSON value contains `$serde_json::private::RawValue`
/// or exceeds `max_depth` nesting (including nested JSON inside RawValue strings).
function check_json_depth_and_raw_value(raw: string, max_depth: int) -> bool throws never {
    let n = raw.length();
    let pos = _skip_ws(raw, 0, n);
    let result = _scan_depth(raw, pos, n, max_depth);
    match (result) {
        let end: int => _skip_ws(raw, end, n) == n,
        null => false,
    }
}

// --- Internal helpers ---

function _is_excluded_snapshot(snap: baml.json.json) -> bool throws never {
    match (snap) {
        let obj: map<string, baml.json.json> => {
            if (!obj.has("excluded")) {
                return false;
            }
            match (obj["excluded"]) {
                let b: bool => b,
                _ => false,
            }
        },
        _ => false,
    }
}

function _all_json_numbers_finite(val: baml.json.json) -> bool throws never {
    let stack: baml.json.json[] = [val];
    while (stack.length() > 0) {
        let cur = stack.pop();
        match (cur) {
            let f: float => {
                if (!f.is_finite()) {
                    return false;
                }
            },
            let arr: baml.json.json[] => {
                for (let item in arr) {
                    stack.push(item);
                }
            },
            let obj: map<string, baml.json.json> => {
                for (let k in obj.keys()) {
                    stack.push(obj[k]);
                }
            },
            _ => {},
        }
    }
    true
}

function _read_violation_name(raw_elem: string) -> string? throws never {
    let members = parse_json_object_members(raw_elem) ?? return null;
    let found: string? = null;
    for (let m in members) {
        if (m.name == "name") {
            let s = parse_json_string(m.raw_value) ?? return null;
            found = s;
        }
    }
    found
}

function _find_member_raw(raw_obj: string, key: string) -> string? throws never {
    let members = parse_json_object_members(raw_obj) ?? return null;
    let found: string? = null;
    for (let m in members) {
        if (m.name == key) {
            found = m.raw_value;
        }
    }
    found
}

function _format_action_name(name: string) -> string throws never {
    if (_is_action_identifier(name)) {
        name
    } else {
        quoted(name)
    }
}

function _is_action_identifier(name: string) -> bool throws never {
    if (!name || name is "true" | "false" | "null") {
        return false;
    }
    let first = name.code_point_at(0) ?? return false;
    let first_ok =
        (first >= 0x41 && first <= 0x5a) || (first >= 0x61 && first <= 0x7a) || first == 0x5f;
    if (!first_ok) {
        return false;
    }
    let i = 1;
    let n = name.length();
    while (i < n) {
        let cp = name.code_point_at(i) ?? return false;
        let ok = (cp >= 0x41 && cp <= 0x5a)
            || (cp >= 0x61 && cp <= 0x7a)
            || (cp >= 0x30 && cp <= 0x39)
            || cp == 0x5f;
        if (!ok) {
            return false;
        }
        i += 1;
    }
    true
}

function _escape_debug_control(cp: int) -> string throws never {
    match (cp) {
        0x00 => "\\0",
        0x09 => "\\t",
        0x0a => "\\n",
        0x0d => "\\r",
        _ => `\\u{${_int_to_hex_min(cp)}}`,
    }
}

function _int_to_hex_min(v: int) -> string throws never {
    if (v == 0) {
        return "0";
    }
    let digits: string[] = [];
    let cur = v;
    while (cur > 0) {
        digits.push(_HEX_DIGITS.at(cur & 0xf) ?? "0");
        cur = cur >> 4;
    }
    digits.reverse().join("")
}

function _hex4(unit: int) -> string throws never {
    let d3 = _HEX_DIGITS.at((unit >> 12) & 0xf) ?? "0";
    let d2 = _HEX_DIGITS.at((unit >> 8) & 0xf) ?? "0";
    let d1 = _HEX_DIGITS.at((unit >> 4) & 0xf) ?? "0";
    let d0 = _HEX_DIGITS.at(unit & 0xf) ?? "0";
    `${d3}${d2}${d1}${d0}`
}

function _encode_json_u_escape(cp: int) -> string throws never {
    if (cp <= 0xffff) {
        return `\\u${_hex4(cp)}`;
    }
    let adjusted = cp - 0x10000;
    let high = 0xd800 + (adjusted >> 10);
    let low = 0xdc00 + (adjusted & 0x3ff);
    `\\u${_hex4(high)}\\u${_hex4(low)}`
}

function _skip_ws(s: string, start: int, n: int) -> int throws never {
    let i = start;
    while (i < n) {
        let ch = s.at(i) ?? "";
        if (!(ch is " " | "\t" | "\n" | "\r")) {
            return i;
        }
        i += 1;
    }
    i
}

function _skip_json_string(s: string, start: int, n: int) -> int? throws never {
    if (start >= n || s.at(start) != "\"") {
        return null;
    }
    let i = start + 1;
    while (i < n) {
        let ch = s.at(i) ?? "";
        if (ch == "\\") {
            i += 2;
            continue;
        }
        if (ch == "\"") {
            return i + 1;
        }
        i += 1;
    }
    null
}

function _skip_json_primitive(s: string, start: int, n: int) -> int? throws never {
    if (start >= n) {
        return null;
    }
    let ch = s.at(start) ?? "";
    if (ch == "\"") {
        return _skip_json_string(s, start, n);
    }
    let i = start;
    while (i < n) {
        let c = s.at(i) ?? "";
        if (c is " " | "\t" | "\n" | "\r" | "," | "}" | "]") {
            break;
        }
        i += 1;
    }
    if (i == start) {
        return null;
    }
    i
}

function _skip_json_value(s: string, start: int, n: int) -> int? throws never {
    let pos = _skip_ws(s, start, n);
    if (pos >= n) {
        return null;
    }
    let ch = s.at(pos) ?? "";
    if (ch != "{" && ch != "[") {
        return _skip_json_primitive(s, pos, n);
    }
    let depth = 0;
    let i = pos;
    while (i < n) {
        let c = s.at(i) ?? "";
        if (c == "\"") {
            i = _skip_json_string(s, i, n) ?? return null;
            continue;
        }
        if (c == "{" || c == "[") {
            depth += 1;
        } else if (c == "}" || c == "]") {
            depth -= 1;
            if (depth == 0) {
                return i + 1;
            }
        }
        i += 1;
    }
    null
}

function _scan_depth(s: string, start: int, n: int, max_depth: int) -> int? throws never {
    let pos = _skip_ws(s, start, n);
    if (pos >= n) {
        return null;
    }
    let ch = s.at(pos) ?? "";
    if (ch != "{" && ch != "[") {
        return _skip_json_primitive(s, pos, n);
    }
    let depth = 0;
    let i = pos;
    while (i < n) {
        let c = s.at(i) ?? "";
        if (c == "\"") {
            let end_str = _skip_json_string(s, i, n) ?? return null;
            let after_key = _skip_ws(s, end_str, n);
            if (after_key < n && s.at(after_key) == ":") {
                let decoded_key = parse_json_string(s.slice(i, end_str));
                if (decoded_key == _RAW_VALUE_TOKEN) {
                    return null;
                }
            }
            i = end_str;
            continue;
        }
        if (c == "{" || c == "[") {
            depth += 1;
            if (depth > max_depth) {
                return null;
            }
        } else if (c == "}" || c == "]") {
            depth -= 1;
            if (depth == 0) {
                return i + 1;
            }
        }
        i += 1;
    }
    null
}
