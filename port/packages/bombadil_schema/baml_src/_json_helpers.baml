// Internal JSON wire-format helpers shared across bombadil_schema namespaces.
// Ensures exact serde_json wire compatibility with Rust bombadil-schema.

const _U8_MAX: int = 255;
const _U16_MAX: int = 65_535;
const _U32_MAX: int = 4_294_967_295;
const _I64_MAX: bigint = 9_223_372_036_854_775_807n;
const _U64_MAX: bigint = 18_446_744_073_709_551_615n;
const _NANOS_PER_SEC: bigint = 1_000_000_000n;
const _HEX_DIGITS: string[] = [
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
];

function _int_to_bigint(n: int | bigint) -> bigint {
    match (n) {
        let b: bigint => b,
        let i: int => i + 0n,
    }
}

function _u64_to_json(n: bigint) -> baml.json.json {
    if (n <= _I64_MAX) {
        n.to_int() catch (e) {
            baml.errors.InvalidArgument => n,
        }
    } else {
        n
    }
}

function _decode_error(message: string, path: string = "") -> baml.json.DecodeError {
    baml.json.DecodeError {
        message: message,
        path: path,
    }
}

function _json_expect_object(j: baml.json.json) -> map<string, baml.json.json>
    throws baml.json.DecodeError
{
    match (j) {
        let obj: map<string, baml.json.json> => obj,
        _ => throw _decode_error("expected JSON object"),
    }
}

function _json_expect_array(j: baml.json.json) -> baml.json.json[] throws baml.json.DecodeError {
    match (j) {
        let arr: baml.json.json[] => arr,
        _ => throw _decode_error("expected JSON array"),
    }
}

function _json_expect_pair(j: baml.json.json) -> (baml.json.json, baml.json.json)
    throws baml.json.DecodeError
{
    let arr = _json_expect_array(j);
    if (arr.length() != 2) {
        throw _decode_error(`expected 2-element array, got ${arr.length()}`);
    }
    (arr[0], arr[1])
}

function _json_expect_tag(j: baml.json.json, tag: string) -> baml.json.json
    throws baml.json.DecodeError
{
    let obj = _json_expect_object(j);
    if (obj.length() != 1 || !obj.has(tag)) {
        throw _decode_error(`expected tagged variant "${tag}"`);
    }
    obj[tag]
}

function _json_expect_unit_tag(j: baml.json.json, tag: string) -> void
    throws baml.json.DecodeError
{
    match (j) {
        let s: string if s == tag => return,
        _ => throw _decode_error(`expected unit variant "${tag}"`),
    }
}

function _json_expect_empty_object_tag(j: baml.json.json, tag: string) -> void
    throws baml.json.DecodeError
{
    let inner = _json_expect_tag(j, tag);
    let obj = _json_expect_object(inner);
    if (obj.length() != 0) {
        throw _decode_error(`expected empty object for variant "${tag}"`);
    }
}

function _json_require_field(obj: map<string, baml.json.json>, key: string) -> baml.json.json
    throws baml.json.DecodeError
{
    if (!obj.has(key)) {
        throw _decode_error(`missing required field "${key}"`, path = `.${key}`);
    }
    obj[key]
}

function _json_expect_u64(j: baml.json.json) -> bigint throws baml.json.DecodeError {
    let val = match (j) {
        let i: int => i + 0n,
        let b: bigint => b,
        _ => throw _decode_error("expected unsigned 64-bit integer"),
    };
    if (val < 0n || val > _U64_MAX) {
        throw _decode_error(`value ${val} out of u64 range`);
    }
    val
}

function _json_expect_uint_range(j: baml.json.json, max_val: int, type_name: string) -> int
    throws baml.json.DecodeError
{
    let val = match (j) {
        let i: int => i,
        _ => throw _decode_error(`expected ${type_name}`),
    };
    if (val < 0 || val > max_val) {
        throw _decode_error(`value ${val} out of ${type_name} range`);
    }
    val
}

function _duration_to_json(d: baml.time.Duration) -> baml.json.json
    throws baml.json.SerializationError
{
    let total_nanos = d.to_nanoseconds();
    if (total_nanos < 0n) {
        throw baml.json.SerializationError {
            message: "serde Duration cannot be negative",
            path: "",
            reason: "unserializable",
        };
    }
    let secs = total_nanos / _NANOS_PER_SEC;
    if (secs > _U64_MAX) {
        throw baml.json.SerializationError {
            message: "serde Duration seconds exceed u64::MAX",
            path: "",
            reason: "unserializable",
        };
    }
    let nanos = (total_nanos % _NANOS_PER_SEC).to_int() catch (e) {
        baml.errors.InvalidArgument => throw baml.json.SerializationError {
            message: "invalid Duration nanos",
            path: "",
            reason: "unserializable",
        },
    };
    { "secs": _u64_to_json(secs), "nanos": nanos }
}

function _duration_from_json(j: baml.json.json) -> baml.time.Duration throws baml.json.DecodeError {
    let obj = _json_expect_object(j);
    let secs = _json_expect_u64(_json_require_field(obj, "secs"));
    let nanos = _json_expect_uint_range(_json_require_field(obj, "nanos"), _U32_MAX, "u32");
    baml.time.Duration.from_nanoseconds(secs * _NANOS_PER_SEC + nanos)
}

function _optional_duration_to_json(d: baml.time.Duration?) -> baml.json.json
    throws baml.json.SerializationError
{
    match (d) {
        null => null,
        let dur: baml.time.Duration => _duration_to_json(dur),
    }
}

function _optional_duration_from_json(j: baml.json.json) -> baml.time.Duration?
    throws baml.json.DecodeError
{
    match (j) {
        null => null,
        _ => _duration_from_json(j),
    }
}

function _zero_pad(n: bigint, width: int) -> string {
    let s = n.to_string();
    let pad = width - s.length();
    if (pad > 0) {
        `${"0".repeat(pad)}${s}`
    } else {
        s
    }
}
