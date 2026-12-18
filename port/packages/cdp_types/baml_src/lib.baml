/// Method identifier string, e.g. `"DOM.removeNode"`.
type MethodId = string;

/// Represents the successfully deserialized result of an incoming CDP response.
///
/// A response can either contain the typed result (`CommandResponse<T>`) or a
/// protocol `Error`.
type CommandResult<T> = CommandResponse<T> | Error;

/// An incoming message read from the websocket can either be a `Response` to a
/// previously submitted `Request`, identified by `id`, or an event `T` emitted
/// by the server (typically `CdpJsonEventMessage`).
type Message<T> = Response | T;

// ---------------------------------------------------------------------------
// Internal JSON decoding helpers
// ---------------------------------------------------------------------------

function _expect_object(j: baml.json.json, type_name: string) -> map<string, baml.json.json>
    throws baml.json.DecodeError
{
    match (j) {
        let obj: map<string, baml.json.json> => obj,
        _ => throw baml.json.DecodeError {
            message: `expected JSON object for ${type_name}`,
            path: "",
        },
    }
}

function _require_field(
    obj: map<string, baml.json.json>,
    key: string,
    type_name: string,
) -> baml.json.json throws baml.json.DecodeError {
    if (!obj.has(key)) {
        throw baml.json.DecodeError {
            message: `missing required field '${key}' for ${type_name}`,
            path: `.${key}`,
        };
    }
    obj.get(key)
}

function _optional_string_field(obj: map<string, baml.json.json>, key: string) -> string?
    throws baml.json.DecodeError
{
    let val = obj.get(key);
    if (val == null) {
        return null;
    }
    match (val) {
        let s: string => s,
        _ => throw baml.json.DecodeError {
            message: `expected string for field '${key}'`,
            path: `.${key}`,
        },
    }
}

function _expect_non_negative_int(j: baml.json.json, label: string, path: string = "") -> int
    throws baml.json.DecodeError
{
    let n = baml.json.to<int>(j) catch (e) {
        baml.json.DecodeError => throw baml.json.DecodeError {
            message: `expected non-negative integer for ${label}: ${e.message}`,
            path: path,
        },
    };
    if (n < 0) {
        throw baml.json.DecodeError {
            message: `expected non-negative integer for ${label}, got ${n}`,
            path: path,
        };
    }
    n
}

function _split_method_id(id: MethodId) -> (MethodId, MethodId) {
    let parts = id.split(".");
    let domain = parts.at(0) ?? baml.sys.panic(`method identifier '${id}' has no domain`);
    let method =
        parts.at(1) ?? baml.sys.panic(`method identifier '${id}' is missing '.' separator`);
    (domain, method)
}

// ---------------------------------------------------------------------------
// Interfaces
// ---------------------------------------------------------------------------

/// `Method`s are message types that contain the field `method = self.identifier()`
/// in their JSON body.
interface Method {
    /// The whole string identifier for this method, e.g. `"DOM.removeNode"`.
    function identifier(self) -> MethodId throws never;

    /// The name of the domain this method belongs to, e.g. `"DOM"`.
    function domain_name(self) -> MethodId throws never {
        self.split().0
    }

    /// The standalone identifier of the method inside the domain, e.g. `"removeNode"`.
    function method_name(self) -> MethodId throws never {
        self.split().1
    }

    /// Tuple of `(domain_name, method_name)`: `("DOM", "removeNode")`.
    function split(self) -> (MethodId, MethodId) throws never {
        _split_method_id(self.identifier())
    }
}

/// Identifies a CDP method on the type level.
interface MethodType {
    /// The identifier for this event's `method` field.
    function method_id() -> MethodId throws never;
}

/// Interface that all CDP command request types implement.
interface Command requires Method {
    /// The type of the response this request triggers on the Chromium server.
    type Response;
}

/// Interface marking CDP event messages that carry an optional session id.
interface EventMessage requires Method {
    /// The identifier of the session this event was meant for.
    function session_id(self) -> string? throws never;
}

// ---------------------------------------------------------------------------
// Core CDP Types
// ---------------------------------------------------------------------------

/// Identifier for a request sent to the Chromium server.
///
/// All requests (`MethodCall`) must contain a unique identifier.
class CallId {
    value: int,

    /// Create a new `CallId`.
    function new(id: int) -> Self {
        CallId { value: id }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `CallId(${self.value})`
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.value.cmp(other.value)
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.value
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            CallId {
                value: _expect_non_negative_int(j, "CallId"),
            }
        }
    }
}

/// A request sent by the client, identified by `id`.
class MethodCall {
    /// Identifier for this method call; must be unique for every session.
    id: CallId,
    /// The method identifier.
    method: MethodId,
    /// The CDP session id, if any.
    session_id: string?,
    /// The payload of the request.
    params: baml.json.json,

    /// Create a new `MethodCall`, optionally targeting a session.
    function new(
        id: CallId,
        method: MethodId,
        params: baml.json.json,
        session_id: string? = null,
    ) -> Self {
        MethodCall {
            id: id,
            method: method,
            session_id: session_id,
            params: params,
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let obj: map<string, baml.json.json> = {
                "id": self.id.value,
                "method": self.method,
                "params": self.params,
            };
            if let sid: string = self.session_id {
                obj.set("sessionId", sid);
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "MethodCall");
            let id = baml.json.to<CallId>(_require_field(obj, "id", "MethodCall"));
            let method = baml.json.to<string>(_require_field(obj, "method", "MethodCall"));
            let params = _require_field(obj, "params", "MethodCall");
            let session_id = _optional_string_field(obj, "sessionId");
            MethodCall {
                id: id,
                method: method,
                session_id: session_id,
                params: params,
            }
        }
    }
}

/// A generic, successful response to a request where `result` has been
/// deserialized into the command's response type.
class CommandResponse<T> {
    id: CallId,
    result: T,
    method: MethodId,
}

/// A received CDP event from the websocket where `params` is left as raw JSON
/// so downstream code can deserialize directly into a typed event struct lazily.
class CdpJsonEventMessage {
    /// Name of the method.
    method: MethodId,
    /// The session this event is meant for.
    session_id: string?,
    /// Untyped JSON payload of the event, parsed lazily by consumers.
    params: baml.json.json,

    /// Attempt to decode this event's `params` into `T` if `T.method_id()` matches
    /// `self.method`. Returns `null` without parsing `params` if the method does
    /// not match.
    function try_from_method<T extends MethodType>(self) -> T? throws baml.json.DecodeError {
        if (T.method_id() == self.method) {
            baml.json.to<T>(self.params)
        } else {
            null
        }
    }

    implements Method {
        function identifier(self) -> MethodId {
            self.method
        }
    }

    implements EventMessage {
        function session_id(self) -> string? {
            self.session_id
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let obj: map<string, baml.json.json> = { "method": self.method, "params": self.params };
            if let sid: string = self.session_id {
                obj.set("sessionId", sid);
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "CdpJsonEventMessage");
            let method = baml.json.to<string>(_require_field(obj, "method", "CdpJsonEventMessage"));
            let params = _require_field(obj, "params", "CdpJsonEventMessage");
            let session_id = _optional_string_field(obj, "sessionId");
            CdpJsonEventMessage {
                method: method,
                session_id: session_id,
                params: params,
            }
        }
    }
}

/// A wrapper for JSON-serialized requests (without a `CallId`).
class Request {
    /// The identifier for the type of this request.
    method: MethodId,
    /// The session this request targets.
    session_id: string?,
    /// The serialized `Command` payload.
    params: baml.json.json,

    /// Create a request without a session id.
    function new(method: MethodId, params: baml.json.json) -> Self {
        Request {
            method: method,
            session_id: null,
            params: params,
        }
    }

    /// Create a request targeting a specific CDP session.
    function with_session(method: MethodId, params: baml.json.json, session_id: string) -> Self {
        Request {
            method: method,
            session_id: session_id,
            params: params,
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let obj: map<string, baml.json.json> = { "method": self.method, "params": self.params };
            if let sid: string = self.session_id {
                obj.set("sessionId", sid);
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "Request");
            let method = baml.json.to<string>(_require_field(obj, "method", "Request"));
            let params = _require_field(obj, "params", "Request");
            let session_id = _optional_string_field(obj, "sessionId");
            Request {
                method: method,
                session_id: session_id,
                params: params,
            }
        }
    }
}

/// Represents the error type emitted by the Chromium server for failed requests.
class Error {
    /// Error code.
    code: int,
    /// Error message.
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `Error ${self.code}: ${self.message}`
        }
    }
}

/// A response to a `MethodCall` from the Chromium instance.
class Response {
    /// Numeric identifier for the exact request.
    id: CallId,
    /// The response payload (`null` if absent).
    result: baml.json.json,
    /// The reason why the `MethodCall` failed.
    error: Error?,

    /// Convert this raw response into a typed `CommandResult<T>`.
    function into_command_result<T>(self, method: MethodId) -> CommandResult<T>
        throws baml.json.DecodeError
    {
        if let err: Error = self.error {
            return err;
        }
        CommandResponse<T> {
            id: self.id,
            result: baml.json.to<T>(self.result),
            method: method,
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let obj: map<string, baml.json.json> = { "id": self.id.value };
            if (self.result != null) {
                obj.set("result", self.result);
            }
            if let err: Error = self.error {
                obj.set("error", { "code": err.code, "message": err.message });
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "Response");
            let id = baml.json.to<CallId>(_require_field(obj, "id", "Response"));
            let result = obj.get("result");
            let raw_error = obj.get("error");
            let error: Error? = if (raw_error == null) {
                null
            } else {
                baml.json.to<Error>(raw_error)
            };
            Response {
                id: id,
                result: result,
                error: error,
            }
        }
    }
}

/// Response error carrying the request `id`, error `code`, and `message`.
class ResponseError {
    id: CallId,
    /// Error code.
    code: int,
    /// Error message.
    message: string,

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "ResponseError");
            let id = baml.json.to<CallId>(_require_field(obj, "id", "ResponseError"));
            let code = _expect_non_negative_int(
                _require_field(obj, "code", "ResponseError"),
                "ResponseError.code",
                path = ".code",
            );
            let message = baml.json.to<string>(_require_field(obj, "message", "ResponseError"));
            ResponseError {
                id: id,
                code: code,
                message: message,
            }
        }
    }
}

/// Represents a binary type as defined in the CDP protocol (base64 string on the wire).
class Binary {
    value: string,

    /// Wrap a string as `Binary`.
    function new(value: string) -> Self {
        Binary { value: value }
    }

    /// View the underlying string.
    function as_str(self) -> string {
        self.value
    }

    /// View the underlying UTF-8 bytes (matching Rust `AsRef<[u8]> for Binary`).
    function as_bytes(self) -> uint8array {
        self.value.to_utf8()
    }

    /// Extract the underlying string.
    function into_string(self) -> string {
        self.value
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.value
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.value
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            Binary {
                value: baml.json.to<string>(j),
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Generic JSON decode helpers
// ---------------------------------------------------------------------------

/// Decode a JSON string into a `Message<T>` (`Response | T`).
///
/// Mirrors Rust's `#[serde(untagged)] enum Message<T>`: tries `Response` first,
/// then falls back to event type `T`.
function decode_message<T>(raw: string) -> Message<T>
    throws baml.json.ParseError | baml.json.DecodeError
{
    let j = baml.json.parse(raw);
    decode_message_json<T>(j)
}

/// Decode a parsed `baml.json.json` value into a `Message<T>` (`Response | T`).
function decode_message_json<T>(j: baml.json.json) -> Message<T> throws baml.json.DecodeError {
    baml.json.to<Response>(j) catch (e) {
        baml.json.DecodeError => baml.json.to<T>(j),
    }
}

/// Decode a JSON string into a `CommandResponse<T>`.
function decode_command_response<T>(raw: string) -> CommandResponse<T>
    throws baml.json.ParseError | baml.json.DecodeError
{
    let j = baml.json.parse(raw);
    decode_command_response_json<T>(j)
}

/// Decode a parsed `baml.json.json` value into a `CommandResponse<T>`.
function decode_command_response_json<T>(j: baml.json.json) -> CommandResponse<T>
    throws baml.json.DecodeError
{
    let obj = _expect_object(j, "CommandResponse");
    let id = baml.json.to<CallId>(_require_field(obj, "id", "CommandResponse"));
    let method = baml.json.to<string>(_require_field(obj, "method", "CommandResponse"));
    let result = baml.json.to<T>(_require_field(obj, "result", "CommandResponse"));
    CommandResponse<T> {
        id: id,
        result: result,
        method: method,
    }
}
