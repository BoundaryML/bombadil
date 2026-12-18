// Messages of the external driver protocol, version `PROTOCOL_VERSION`.
// Port of `lib/bombadil-rpc/src/protocol.rs`.
//
// Each message is one line of JSON on the driver's stdin (from Bombadil) or
// stdout (from the driver), where a `state` may be followed by the bytes of
// its blobs. See `PROTOCOL.md`.

const PROTOCOL_VERSION: int = 0;

const STALL_TIMEOUT_DEFAULT_MS: int = 30_000;

/// How many blobs a `state` may carry. A trace record holds one payload.
const BLOBS_MAX: int = 1;

/// Media types of screenshot blobs accepted by this protocol version.
const BLOB_MEDIA_TYPES: string[] = ["image/png", "image/jpeg"];

const _U32_MAX: int = 4_294_967_295;
const _I64_MAX: bigint = 9_223_372_036_854_775_807n;
const _U64_MAX: bigint = 18_446_744_073_709_551_615n;

function _decode_error(message: string, path: string = "") -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: path,
    }
}

function _expect_object(j: baml.json.json, label: string) -> map<string, baml.json.json>
    throws baml.json.DecodeError
{
    match (j) {
        let obj: map<string, baml.json.json> => obj,
        _ => throw _decode_error(`expected a JSON object for ${label}`),
    }
}

function _expect_u32(j: baml.json.json, field: string) -> int throws baml.json.DecodeError {
    match (j) {
        let i: int => {
            if (i < 0 || i > _U32_MAX) {
                throw _decode_error(
                    `field \`${field}\` out of u32 range: ${i}`,
                    path = `.${field}`,
                );
            }
            i
        },
        let b: bigint => {
            if (b < 0n || b > _U32_MAX + 0n) {
                throw _decode_error(
                    `field \`${field}\` out of u32 range: ${b}`,
                    path = `.${field}`,
                );
            }
            b.to_int() catch (e) {
                baml.errors.InvalidArgument => throw _decode_error(
                    `field \`${field}\` out of u32 range: ${b}`,
                    path = `.${field}`,
                ),
            }
        },
        _ => throw _decode_error(
            `expected unsigned 32-bit integer for \`${field}\``,
            path = `.${field}`,
        ),
    }
}

function _expect_u64(j: baml.json.json, field: string) -> bigint throws baml.json.DecodeError {
    match (j) {
        let i: int => {
            if (i < 0) {
                throw _decode_error(
                    `field \`${field}\` must be non-negative: ${i}`,
                    path = `.${field}`,
                );
            }
            i + 0n
        },
        let b: bigint => {
            if (b < 0n || b > _U64_MAX) {
                throw _decode_error(
                    `field \`${field}\` out of u64 range: ${b}`,
                    path = `.${field}`,
                );
            }
            b
        },
        _ => throw _decode_error(
            `expected unsigned 64-bit integer for \`${field}\``,
            path = `.${field}`,
        ),
    }
}

function _expect_optional_u64(obj: map<string, baml.json.json>, field: string) -> bigint?
    throws baml.json.DecodeError
{
    if (!obj.has(field)) {
        return null;
    }
    let val = obj[field];
    if (val == null) {
        return null;
    }
    _expect_u64(val, field)
}

function _u64_to_json(v: bigint) -> baml.json.json throws never {
    if (v >= 0n && v <= _I64_MAX) {
        v.to_int() catch (e) {
            baml.errors.InvalidArgument => v,
        }
    } else {
        v
    }
}

/// Declares binary data sent after a `state`.
class Blob {
    /// What the data is, such as `screenshot`.
    name: string,
    media_type: string,
    /// The length of the data in bytes (u64).
    bytes: bigint,

    function new(name: string, media_type: string, bytes: int | bigint) -> Blob throws never {
        let b: bigint = match (bytes) {
            let bi: bigint => bi,
            let i: int => i + 0n,
        };
        Blob {
            name: name,
            media_type: media_type,
            bytes: b,
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.name == other.name
                && self.media_type == other.media_type
                && self.bytes == other.bytes
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.name.hash(state);
            self.media_type.hash(state);
            self.bytes.hash(state);
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            {
                "name": self.name,
                "media_type": self.media_type,
                "bytes": _u64_to_json(self.bytes),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            // Require a JSON object, rejecting positional arrays.
            let obj = _expect_object(j, "Blob");
            if (!obj.has("name")) {
                throw _decode_error("missing field `name`");
            }
            if (!obj.has("media_type")) {
                throw _decode_error("missing field `media_type`");
            }
            if (!obj.has("bytes")) {
                throw _decode_error("missing field `bytes`");
            }
            let name = baml.json.to<string>(obj["name"]);
            let media_type = baml.json.to<string>(obj["media_type"]);
            let bytes = _expect_u64(obj["bytes"], "bytes");
            Blob {
                name: name,
                media_type: media_type,
                bytes: bytes,
            }
        }
    }
}

/// First message of every session from the driver.
class DriverMessageInitialized {
    protocol: int,
    name: string,
    /// How long Bombadil waits for a `state` before considering the driver
    /// stalled. Defaults to `STALL_TIMEOUT_DEFAULT_MS`.
    stall_timeout_ms: bigint?,
}

/// The app's state: once after `initialized`, and once after each `apply_action`.
class DriverMessageState {
    state: baml.json.json,
    /// Binary data that belongs to this state. The bytes of each blob follow
    /// the message's newline, as they are and in this order, before the next
    /// message. At most `BLOBS_MAX`, of `BLOB_MEDIA_TYPES`.
    blobs: Blob[],
    /// `false` if the driver gave up waiting for the app to settle and reports
    /// the state as it was.
    settled: bool,
    /// Why the driver didn't perform the action it was sent, if it didn't.
    /// Only valid after an `apply_action`.
    not_applied: string?,
    /// When the driver read the state, in microseconds since the Unix epoch.
    /// Defaults to when Bombadil receives it.
    timestamp_us: bigint?,
}

/// The driver can't continue the session.
class DriverMessageError {
    message: string,
}

type DriverMessageKind = DriverMessageInitialized | DriverMessageState | DriverMessageError;

/// Sent by the driver on its stdout.
class DriverMessage {
    kind: DriverMessageKind,

    function initialized(
        protocol: int,
        name: string,
        stall_timeout_ms: bigint? = null,
    ) -> DriverMessage throws never {
        DriverMessage {
            kind: DriverMessageInitialized {
                protocol: protocol,
                name: name,
                stall_timeout_ms: stall_timeout_ms,
            },
        }
    }

    function state(
        state: baml.json.json,
        blobs: Blob[] = [],
        settled: bool = true,
        not_applied: string? = null,
        timestamp_us: bigint? = null,
    ) -> DriverMessage throws never {
        DriverMessage {
            kind: DriverMessageState {
                state: state,
                blobs: blobs,
                settled: settled,
                not_applied: not_applied,
                timestamp_us: timestamp_us,
            },
        }
    }

    function error(message: string) -> DriverMessage throws never {
        DriverMessage {
            kind: DriverMessageError { message: message },
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let init: DriverMessageInitialized => {
                    0.hash(state);
                    init.protocol.hash(state);
                    init.name.hash(state);
                },
                let st: DriverMessageState => {
                    1.hash(state);
                    st.settled.hash(state);
                    st.blobs.length().hash(state);
                },
                let err: DriverMessageError => {
                    2.hash(state);
                    err.message.hash(state);
                },
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let init: DriverMessageInitialized => {
                    let obj: map<string, baml.json.json> = {
                        "type": "initialized",
                        "protocol": init.protocol,
                        "name": init.name,
                    };
                    if let ms: bigint = init.stall_timeout_ms {
                        obj.set("stall_timeout_ms", _u64_to_json(ms));
                    }
                    obj
                },
                let st: DriverMessageState => {
                    let obj: map<string, baml.json.json> = { "type": "state", "state": st.state };
                    if (st.blobs.length() > 0) {
                        obj.set("blobs", baml.json.from(st.blobs));
                    }
                    if (!st.settled) {
                        obj.set("settled", false);
                    }
                    if let reason: string = st.not_applied {
                        obj.set("not_applied", reason);
                    }
                    if let ts: bigint = st.timestamp_us {
                        obj.set("timestamp_us", _u64_to_json(ts));
                    }
                    obj
                },
                let err: DriverMessageError => ({ "type": "error", "message": err.message }),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "DriverMessage");
            if (!obj.has("type")) {
                throw _decode_error("missing field `type`");
            }
            let kind = baml.json.to<string>(obj["type"]);
            match (kind) {
                "initialized" => {
                    if (!obj.has("protocol")) {
                        throw _decode_error("missing field `protocol`");
                    }
                    if (!obj.has("name")) {
                        throw _decode_error("missing field `name`");
                    }
                    let protocol = _expect_u32(obj["protocol"], "protocol");
                    let name = baml.json.to<string>(obj["name"]);
                    let stall_timeout_ms = _expect_optional_u64(obj, "stall_timeout_ms");
                    DriverMessage.initialized(protocol, name, stall_timeout_ms = stall_timeout_ms)
                },
                "state" => {
                    // A present `state: null` is a value, not a missing field.
                    if (!obj.has("state")) {
                        throw _decode_error("missing field `state`");
                    }
                    let state_val = obj["state"];
                    let blobs: Blob[] = if (obj.has("blobs")) {
                        let raw_blobs = match (obj["blobs"]) {
                            let arr: baml.json.json[] => arr,
                            _ => throw _decode_error("expected array for `blobs`", path = ".blobs"),
                        };
                        raw_blobs.map((b) -> { baml.json.to<Blob>(b) })
                    } else {
                        []
                    };
                    let settled: bool = if (obj.has("settled")) {
                        baml.json.to<bool>(obj["settled"])
                    } else {
                        true
                    };
                    let not_applied: string? = if (obj.has("not_applied")) {
                        baml.json.to<string?>(obj["not_applied"])
                    } else {
                        null
                    };
                    let timestamp_us = _expect_optional_u64(obj, "timestamp_us");
                    DriverMessage.state(
                        state_val,
                        blobs = blobs,
                        settled = settled,
                        not_applied = not_applied,
                        timestamp_us = timestamp_us,
                    )
                },
                "error" => {
                    if (!obj.has("message")) {
                        throw _decode_error("missing field `message`");
                    }
                    let message = baml.json.to<string>(obj["message"]);
                    DriverMessage.error(message)
                },
                _ => throw _decode_error(`unknown message type \`${kind}\``, path = ".type"),
            }
        }
    }
}

/// Perform a concrete action, then report the resulting `state`.
class BombadilMessageApplyAction {
    action: baml.json.json,
}

/// End the session and exit.
class BombadilMessageTerminate {}

type BombadilMessageKind = BombadilMessageApplyAction | BombadilMessageTerminate;

/// Sent by Bombadil on the driver's stdin.
class BombadilMessage {
    kind: BombadilMessageKind,

    function apply_action(action: baml.json.json) -> BombadilMessage throws never {
        BombadilMessage {
            kind: BombadilMessageApplyAction { action: action },
        }
    }

    function terminate() -> BombadilMessage throws never {
        BombadilMessage {
            kind: BombadilMessageTerminate {},
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                BombadilMessageApplyAction => 0.hash(state),
                BombadilMessageTerminate => 1.hash(state),
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            match (self.kind) {
                let apply: BombadilMessageApplyAction =>
                    ({ "type": "apply_action", "action": apply.action }),
                BombadilMessageTerminate => ({ "type": "terminate" }),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "BombadilMessage");
            if (!obj.has("type")) {
                throw _decode_error("missing field `type`");
            }
            let kind = baml.json.to<string>(obj["type"]);
            match (kind) {
                "apply_action" => {
                    if (!obj.has("action")) {
                        throw _decode_error("missing field `action`");
                    }
                    BombadilMessage.apply_action(obj["action"])
                },
                "terminate" => BombadilMessage.terminate(),
                _ => throw _decode_error(`unknown message type \`${kind}\``, path = ".type"),
            }
        }
    }
}
