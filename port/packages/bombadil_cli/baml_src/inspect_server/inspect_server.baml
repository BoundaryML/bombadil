// HTTP/1.1 + SSE inspect server for browser traces.
// Port of `lib/bombadil-cli/src/inspect_server.rs`, implemented over
// `baml.net.TcpListener` with a 25ms CancelToken accept loop.

/// Response header naming the error that ended reading the trace early,
/// when `/api/trace` serves only the states before it.
const TRACE_ERROR_HEADER: string = "x-bombadil-trace-error";

/// Response header set to `1` when a binary trace has no end record (its
/// run was killed, or is still writing it).
const TRACE_UNFINISHED_HEADER: string = "x-bombadil-trace-unfinished";

/// Error messages logged and sent are cut to this many characters, as
/// they can quote strings of any size from the trace.
const ERROR_MESSAGE_CHARS_MAX: int = 200;

/// The largest response body for the trace that the page can read:
/// above V8's maximum string length, the page can't load it.
const PAGE_BODY_BYTES_MAX: int = 536870888; // (1 << 29) - 24

/// Maximum JSON container nesting depth accepted by `serde_json` (128 recursion
/// limit decremented before entering each `{`/`[` => max 127 nested containers).
const _SERDE_JSON_MAX_DEPTH: int = 127;

const _RAW_VALUE_TOKEN: string = "$serde_json::private::RawValue";
const _HEX_DIGITS: string = "0123456789abcdef";

class InspectError {
    message: string,

    function new(message: string) -> InspectError throws never {
        InspectError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// `message`, cut to `ERROR_MESSAGE_CHARS_MAX` characters and `…` if longer.
function truncated(message: string) -> string throws never {
    if (message.length() <= ERROR_MESSAGE_CHARS_MAX) {
        return message;
    }
    `${message.slice(0, ERROR_MESSAGE_CHARS_MAX)}…`
}

/// `message`, as shown in a header or a log: escaped like Rust's
/// `str::escape_default`, as it can hold text from the trace (control
/// characters, escape sequences), and a header value may only be visible ASCII.
function escaped(message: string) -> string throws never {
    let out: string[] = [];
    let i = 0;
    let n = message.length();
    while (i < n) {
        let ch = message.at(i) ?? "";
        let cp = message.code_point_at(i) ?? 0;
        out.push(_escape_default_char(ch, cp));
        i += 1;
    }
    out.join("")
}

function _escape_default_char(ch: string, cp: int) -> string throws never {
    match (cp) {
        0x09 => "\\t",
        0x0d => "\\r",
        0x0a => "\\n",
        0x5c => "\\\\",
        0x27 => "\\'",
        0x22 => "\\\"",
        _ => if (cp >= 0x20 && cp <= 0x7e) {
            ch
        } else {
            `\\u{${_int_to_hex_min(cp)}}`
        },
    }
}

function _int_to_hex_min(n: int) -> string throws never {
    if (n <= 0) {
        return "0";
    }
    let digits: string[] = [];
    let v = n;
    while (v > 0) {
        let d = v % 16;
        digits.push(_HEX_DIGITS.at(d) ?? "0");
        v = v / 16;
    }
    digits.reverse().join("")
}

/// A JSON array of served entries, no larger than `bytes_max`.
class Body {
    parts: string[],
    byte_len: int,
    states: int,
    bytes_max: int,

    function new(bytes_max: int) -> Body throws never {
        Body {
            parts: [],
            byte_len: 1, // opening '['
            states: 0,
            bytes_max: bytes_max,
        }
    }

    /// Adds `entry`, or returns the error string if the body is full.
    function push(self, entry: string) -> string? throws never {
        let separator = if (self.states > 0) { 1 } else { 0 };
        let entry_bytes = entry.to_utf8().length();
        // With the closing bracket.
        if (self.byte_len + separator + entry_bytes + 1 > self.bytes_max) {
            return `trace too large for the page; showing the first ${self.states} states`;
        }
        self.parts.push(entry);
        self.byte_len += separator + entry_bytes;
        self.states += 1;
        null
    }

    function finish(self) -> uint8array throws never {
        `[${self.parts.join(",")}]`.to_utf8()
    }
}

/// A state's screenshot in a binary trace.
class ScreenshotLocation {
    location: bombadil_trace.PayloadLocation,
    /// Its format, as recorded in the trace, and one bombadil writes.
    format: string,
    media_type: string,
}

/// The trace file a scan read, to tell whether the file at its path changed
/// since: any change (replaced, rewritten, or appended to) changes its
/// identity, length or modification time, and `appended_to` tells appending
/// apart.
class FileStamp {
    /// The file's device and inode (`"dev:ino"`, Unix only).
    identity: string?,
    length: int,
    modified_ms: int?,

    function of_path(path: string) -> FileStamp throws InspectError {
        let meta = baml.fs.metadata(path) catch (e) {
            let io: baml.errors.Io =>
                throw InspectError.new(`failed to read ${path}: ${io.message}`),
        };
        let length = baml.fs.size(path) catch (e) {
            let io: baml.errors.Io =>
                throw InspectError.new(`failed to read ${path}: ${io.message}`),
        };
        FileStamp {
            identity: _unix_file_identity(path),
            length: length,
            modified_ms: meta.modified_ms,
        }
    }

    /// Whether `now` is the file this stamp was taken of, maybe appended to
    /// since, so the offsets read from it still hold.
    function appended_to(self, now: FileStamp) -> bool throws never {
        if (now.length < self.length) {
            return false;
        }
        if (self.identity != null || now.identity != null) {
            return self.identity == now.identity;
        }
        match ((self.modified_ms, now.modified_ms)) {
            (let s: int, let n: int) => n >= s,
            (null, _) => true,
            (_, null) => false,
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool throws never {
            self.identity == other.identity
                && self.length == other.length
                && self.modified_ms == other.modified_ms
        }

        function hash(self, state: baml.hash.Hasher) -> null throws never {
            self.length.hash(state);
            if let id: string = self.identity {
                id.hash(state);
            }
            if let m: int = self.modified_ms {
                m.hash(state);
            }
            null
        }
    }
}

function _is_macos() -> bool throws never {
    baml.sys.platform() == "macos"
}

function _unix_file_identity(path: string) -> string? throws never {
    let args = if (_is_macos()) {
        ["-f", "%d:%i", path]
    } else {
        ["-c", "%d:%i", path]
    };
    let out = baml.sys.run("stat", args = args, capture_output = true) catch (_) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => return null,
    };
    if (!out.ok()) {
        return null;
    }
    let text = out.stdout.to_string().trim();
    if (text.is_empty()) {
        null
    } else {
        text
    }
}

/// What a scan of a binary trace found.
class Scan {
    generation: int,
    valid_from: int,
    stamp: FileStamp,
    /// Kept open so screenshots are read from it and its inode isn't reused.
    file: baml.fs.File?,
    /// Present on success.
    scanned: Scanned?,
    /// Present on failure (if the trace couldn't be read at all).
    error: string?,

    function is_ok(self) -> bool throws never {
        self.scanned != null
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            if let f: baml.fs.File = self.file {
                self.file = null;
                f.close() catch (_) {
                    baml.errors.Io => {},
                };
            }
        }
    }
}

class Scanned {
    /// The entries read, as served, as a JSON array.
    body: uint8array,
    /// Individual served entry JSON strings (for SSE streaming).
    entries: string[],
    states: int,
    /// Where each state's screenshot is in the file, if it can be served.
    screenshots: ScreenshotLocation?[],
    /// The error that ended reading before the end of the trace, if any.
    error: string?,
    /// Whether the trace has no end record.
    unfinished: bool,

    /// The location of the screenshot named `filename` (`<index>.<format>`).
    function locate(self, filename: string) -> ScreenshotLocation? throws never {
        let dot = filename.index_of(".") ?? return null;
        let index_str = filename.slice(0, dot);
        let format = filename.slice(dot + 1, filename.length());
        let index = _parse_canonical_uint(index_str) ?? return null;
        if (index < 0 || index >= self.screenshots.length()) {
            return null;
        }
        let loc = self.screenshots[index] ?? return null;
        if (loc.format == format && filename == `${index}.${format}`) {
            loc
        } else {
            null
        }
    }
}

function _parse_canonical_uint(s: string) -> int? throws never {
    if (s.is_empty()) {
        return null;
    }
    if (s.length() > 1 && s.starts_with("0")) {
        return null;
    }
    let i = 0;
    let n = s.length();
    let acc = 0;
    while (i < n) {
        let cp = s.code_point_at(i) ?? return null;
        if (cp < 0x30 || cp > 0x39) {
            return null;
        }
        acc = acc * 10 + (cp - 0x30);
        i += 1;
    }
    acc
}

class AppState {
    trace: string,
    /// Closed when the currently running scan finishes; `null` when idle.
    in_flight_done: baml.sync.Channel<bool>?,
    latest_scan: Scan?,
    /// How many times the trace was scanned.
    scans: int,
    /// Largest body served for the trace (`PAGE_BODY_BYTES_MAX`, or smaller in tests).
    body_bytes_max: int,

    function new(trace: string) -> AppState throws never {
        AppState {
            trace: trace,
            in_flight_done: null,
            latest_scan: null,
            scans: 0,
            body_bytes_max: PAGE_BODY_BYTES_MAX,
        }
    }

    function with_body_bytes_max(trace: string, body_bytes_max: int) -> AppState throws never {
        let s = AppState.new(trace);
        s.body_bytes_max = body_bytes_max;
        s
    }
}

/// The trace as served by `/api/trace`.
class Served {
    body: uint8array,
    error: string?,
    unfinished: bool,
}

/// An HTTP response produced by a handler (used by both the TCP server and tests).
class HttpResponse {
    status: int,
    reason: string,
    headers: map<string, string>,
    body: uint8array,

    function ok_bytes(content_type: string, body: uint8array) -> HttpResponse throws never {
        HttpResponse {
            status: 200,
            reason: "OK",
            headers: { "content-type": content_type },
            body: body,
        }
    }

    function status_only(status: int, reason: string) -> HttpResponse throws never {
        HttpResponse {
            status: status,
            reason: reason,
            headers: {},
            body: "".to_utf8(),
        }
    }
}

class ScreenshotData {
    media_type: string,
    data: uint8array,

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool throws never {
            self.media_type == other.media_type && self.data == other.data
        }

        function hash(self, state: baml.hash.Hasher) -> null throws never {
            self.media_type.hash(state);
            self.data.hash(state);
            null
        }
    }
}

/// Serves the trace's entries as a JSON array. If a bad record ends the trace
/// early, the entries before it are served, and the error is logged and named
/// in `TRACE_ERROR_HEADER`.
function trace_handler(state: AppState) -> HttpResponse throws never {
    let served = trace_body(state) catch (e) {
        let err: InspectError => {
            baml.io.eprintln(
                `Failed to read trace: ${escaped(truncated(err.to_string()))}`,
            );
            return HttpResponse.status_only(500, "Internal Server Error");
        },
    };
    let response = HttpResponse.ok_bytes("application/json", served.body);
    if let err: string = served.error {
        let header_val = escaped(err);
        if (_is_valid_header_value(header_val)) {
            response.headers.set(TRACE_ERROR_HEADER, header_val);
        }
    }
    if (served.unfinished) {
        response.headers.set(TRACE_UNFINISHED_HEADER, "1");
    }
    response
}

function _is_valid_header_value(s: string) -> bool throws never {
    let i = 0;
    let n = s.length();
    while (i < n) {
        let cp = s.code_point_at(i) ?? return false;
        if ((cp < 0x20 && cp != 0x09) || cp > 0x7e) {
            return false;
        }
        i += 1;
    }
    true
}

/// The trace's entries, as served, logging the error that ended reading them
/// early, if any.
function trace_body(state: AppState) -> Served throws InspectError {
    let current = scan(state, state.trace, true);
    let scanned =
        current.scanned ?? throw InspectError.new(current.error ?? "failed to read trace");
    let served = Served {
        body: scanned.body,
        error: scanned.error,
        unfinished: scanned.unfinished,
    };
    if let err: string = served.error {
        baml.io.eprintln(
            `Serving the ${scanned.states} states of ${state.trace} before an error: ${escaped(err)}`,
        );
    }
    served
}

/// Checks that the page can read `entry`, a served entry, as it reads it:
/// in the JSON array of the trace, which nests it one level deeper (and
/// nesting is limited to 127 containers inside `[entry]`).
function check_served(entry: string) -> void throws InspectError {
    let wrapped = `[${entry}]`;
    _check_json_depth(wrapped, _SERDE_JSON_MAX_DEPTH);
    let _parsed = baml.json.decode<bombadil_schema.browser.BrowserTraceEntry[]>(wrapped) catch (e) {
        baml.json.ParseError | baml.json.DecodeError => throw InspectError.new(e.to_string()),
    };
}

/// Checks container nesting depth (matching `serde_json`'s recursion limit 128)
/// and validates any `$serde_json::private::RawValue` token encountered.
function _check_json_depth(s: string, max_depth: int) -> void throws InspectError {
    let n = s.length();
    let depth = 0;
    let i = 0;
    while (i < n) {
        let c = s.at(i) ?? "";
        if (c == "\"") {
            i = _check_string_or_raw_token(s, i, n);
            continue;
        }
        if (c == "{" || c == "[") {
            depth += 1;
            if (depth > max_depth) {
                throw InspectError.new("recursion limit exceeded");
            }
        } else if (c == "}" || c == "]") {
            depth -= 1;
        }
        i += 1;
    }
}

/// Scans a JSON string starting at `i`; if it is the key
/// `"$serde_json::private::RawValue"`, validates that its value is a string
/// containing valid JSON whose own nesting is within `_SERDE_JSON_MAX_DEPTH`.
function _check_string_or_raw_token(s: string, start: int, n: int) -> int throws InspectError {
    let end_str = _scan_string_end(s, start, n) ?? throw InspectError.new("unterminated string");
    let after = _skip_ws(s, end_str, n);
    if (after < n && s.at(after) == ":") {
        let key = root.trace.parse_json_string(s.slice(start, end_str));
        if (key == _RAW_VALUE_TOKEN) {
            let val_start = _skip_ws(s, after + 1, n);
            if (val_start >= n || s.at(val_start) != "\"") {
                throw InspectError.new("invalid type: expected a string for RawValue");
            }
            let val_end = _scan_string_end(s, val_start, n)
                ?? throw InspectError.new("unterminated RawValue string");
            let inner = root.trace.parse_json_string(s.slice(val_start, val_end))
                ?? throw InspectError.new("invalid RawValue string");
            _check_json_depth(inner, _SERDE_JSON_MAX_DEPTH);
            let _val = baml.json.parse(inner) catch (e) {
                baml.json.ParseError => throw InspectError.new(e.to_string()),
            };
            return val_end;
        }
    }
    end_str
}

function _scan_string_end(s: string, start: int, n: int) -> int? throws never {
    let i = start + 1;
    let escaped_next = false;
    while (i < n) {
        let ch = s.at(i) ?? "";
        if (escaped_next) {
            escaped_next = false;
        } else if (ch == "\\") {
            escaped_next = true;
        } else if (ch == "\"") {
            return i + 1;
        }
        i += 1;
    }
    null
}

function _skip_ws(s: string, start: int, n: int) -> int throws never {
    let i = start;
    while (i < n && (s.at(i) ?? "") is " " | "\t" | "\n" | "\r") {
        i += 1;
    }
    i
}

class _DepthFrame {
    depth: int,
    value: baml.json.json,
}

function _push_expanded_object(
    stack: _DepthFrame[],
    obj: map<string, baml.json.json>,
    d: int,
    max_depth: int,
) -> void throws InspectError {
    if (obj.length() == 1 && obj.has(_RAW_VALUE_TOKEN)) {
        match (obj[_RAW_VALUE_TOKEN]) {
            let inner_str: string => {
                let parsed = baml.json.parse(inner_str) catch (e) {
                    baml.json.ParseError => throw InspectError.new(e.to_string()),
                };
                stack.push(_DepthFrame {
                    depth: d,
                    value: parsed,
                });
            },
            _ => throw InspectError.new("invalid type: expected string for RawValue"),
        }
        return;
    }
    let next_d = d + 1;
    if (next_d > max_depth) {
        throw InspectError.new("recursion limit exceeded");
    }
    for (let k in obj.keys()) {
        stack.push(_DepthFrame {
            depth: next_d,
            value: obj[k],
        });
    }
}

/// Iteratively checks the container depth of `val` (with any
/// `{"$serde_json::private::RawValue": "<json>"}` objects expanded as JSON),
/// starting at `initial_depth`, without overflowing the BAML call stack.
function _check_expanded_json_depth(
    root_val: baml.json.json,
    initial_depth: int,
    max_depth: int,
) -> void throws InspectError {
    let stack: _DepthFrame[] = [
        _DepthFrame {
            depth: initial_depth,
            value: root_val,
        },
    ];
    while (stack.length() > 0) {
        let frame = stack.pop() ?? break;
        let d = frame.depth;
        match (frame.value) {
            let obj: map<string, baml.json.json> => _push_expanded_object(stack, obj, d, max_depth),
            let arr: baml.json.json[] => {
                let next_d = d + 1;
                if (next_d > max_depth) {
                    throw InspectError.new("recursion limit exceeded");
                }
                for (let item in arr) {
                    stack.push(_DepthFrame {
                        depth: next_d,
                        value: item,
                    });
                }
            },
            _ => {},
        }
    }
}

/// Parses a trace state's metadata as a `BrowserTraceEntry`, enforcing
/// `serde_json`'s nesting limit and `RawValue` rules, and returns the parsed
/// entry together with its `baml.json.json` representation for expanded depth
/// checking.
function _parse_and_validate_entry(
    metadata: string,
) -> (bombadil_schema.browser.BrowserTraceEntry, baml.json.json) throws InspectError {
    _check_json_depth(metadata, _SERDE_JSON_MAX_DEPTH);
    let parsed = baml.json.decode<bombadil_schema.browser.BrowserTraceEntry>(metadata) catch (e) {
        baml.json.ParseError | baml.json.DecodeError => throw InspectError.new(e.to_string()),
    };
    let raw_json = baml.json.from(parsed) catch (e) {
        baml.json.SerializationError => throw InspectError.new(e.to_string()),
    };
    (parsed, raw_json)
}

class _ScanReuse {
    scan: Scan,
}

class _ScanWait {
    done: baml.sync.Channel<bool>,
}

class _ScanStart {
    generation: int,
    done: baml.sync.Channel<bool>,
}

type _ScanAction = _ScanReuse | _ScanWait | _ScanStart;

function _wait_for_done(done: baml.sync.Channel<bool>) -> void throws never {
    let _ = done.recv() catch (_) {
        baml.sync.ChannelClosed => false,
    };
}

function _choose_scan_action(state: AppState, stamp: FileStamp, for_trace: bool) -> _ScanAction
    throws never
{
    baml.sync.atomic(state, () -> _ScanAction {
        if let done: baml.sync.Channel<bool> = state.in_flight_done {
            return _ScanWait { done: done };
        }
        if let existing: Scan = state.latest_scan {
            let reusable = if (for_trace) {
                existing.is_ok() && existing.stamp == stamp
            } else {
                existing.stamp.appended_to(stamp)
            };
            if (reusable) {
                return _ScanReuse { scan: existing };
            }
        }
        state.scans += 1;
        let done: baml.sync.Channel<bool> = baml.sync.Channel.unbounded();
        state.in_flight_done = done;
        _ScanStart {
            generation: state.scans,
            done: done,
        }
    })
}

function _spawn_scan_worker(
    state: AppState,
    file: string,
    stamp: FileStamp,
    generation: int,
    done: baml.sync.Channel<bool>,
) -> void throws never {
    let body_bytes_max = state.body_bytes_max;
    let _ = spawn with baml.spawn.Root.new() {
        let next_scan = scan_trace(file, stamp, generation, body_bytes_max);
        baml.sync.atomic(state, () -> void {
            if let prev: Scan = state.latest_scan {
                if (prev.is_ok() && next_scan.is_ok() && prev.stamp.appended_to(next_scan.stamp)) {
                    next_scan.valid_from = prev.valid_from;
                }
            }
            state.latest_scan = next_scan;
            state.in_flight_done = null;
        });
        done.close();
    };
}

/// The scan of the binary trace `file`: the latest one if the file is unchanged
/// since, or else a new one. One scan runs at a time, and requests arriving
/// during it wait on its broadcast completion channel and reuse its result.
/// If a caller is cancelled while waiting, the scan continues in a `Root` task
/// and closes its completion channel when done.
function scan(state: AppState, file: string, for_trace: bool) -> Scan throws InspectError {
    while (true) {
        let pending = baml.sync.atomic(state, () -> baml.sync.Channel<bool>? {
            state.in_flight_done
        });
        if let done: baml.sync.Channel<bool> = pending {
            _wait_for_done(done);
            continue;
        }
        let stamp = FileStamp.of_path(file);
        match (_choose_scan_action(state, stamp, for_trace)) {
            let reuse: _ScanReuse => return reuse.scan,
            let wait: _ScanWait => _wait_for_done(wait.done),
            let start: _ScanStart => {
                _spawn_scan_worker(state, file, stamp, start.generation, start.done);
                _wait_for_done(start.done);
                let finished = baml.sync.atomic(state, () -> Scan? { state.latest_scan });
                if let s: Scan = finished {
                    return s;
                }
            },
        }
    }
}

/// Reads the binary trace `file`: each state's entry, and where its screenshot
/// is. Payloads are checked but not kept; screenshots are read when requested.
function scan_trace(
    file: string,
    path_stamp: FileStamp,
    generation: int,
    body_bytes_max: int,
) -> Scan throws never {
    let opened = baml.fs.open(file, "r") catch (e) {
        baml.errors.Io | baml.errors.InvalidArgument => {
            return Scan {
                generation: generation,
                valid_from: generation,
                stamp: path_stamp,
                file: null,
                scanned: null,
                error: truncated(`failed to open ${file}: ${e.to_string()}`),
            };
        },
    };
    let stamp = FileStamp.of_path(file) catch (_) {
        InspectError => path_stamp,
    };
    let scanned_opt: Scanned? = null;
    let error_opt: string? = null;
    {
        scanned_opt = scan_states(file, opened, generation, body_bytes_max);
    } catch (e) {
        let err: InspectError => {
            error_opt = truncated(err.to_string());
        },
    };
    Scan {
        generation: generation,
        valid_from: generation,
        stamp: stamp,
        file: opened,
        scanned: scanned_opt,
        error: error_opt,
    }
}

/// The JSON object `object` with the value of its first member named `key`
/// replaced by `transform(raw_value)`. The rest is preserved verbatim.
function with_member(
    object: string,
    key: string,
    transform: (string) -> string throws InspectError,
) -> string throws InspectError {
    let members = root.trace.parse_json_object_members(object)
        ?? throw InspectError.new("expected a JSON object");
    let parts: string[] = [];
    let replaced = false;
    for (let member in members) {
        let encoded_name = baml.json.stringify(member.name) catch (e) {
            baml.json.SerializationError => throw InspectError.new(e.to_string()),
        };
        let val = if (!replaced && member.name == key) {
            replaced = true;
            transform(member.raw_value)
        } else {
            member.raw_value
        };
        parts.push(`${encoded_name}:${val}`);
    }
    `{${parts.join(",")}}`
}

/// A state's metadata as served: as recorded, with its `state.screenshot`
/// replaced by `url`.
function served_entry(metadata: string, url: string) -> string throws InspectError {
    with_member(metadata, "state", (state_raw) -> {
        with_member(state_raw, "screenshot", (_) -> {
            baml.json.stringify(url) catch (e) {
                baml.json.SerializationError => throw InspectError.new(e.to_string()),
            }
        })
    })
}

class _RawScanReader {
    records: bombadil_trace.record.RecordReader,
    states_read: int,
    pending_meta: string?,
    pending_record: int,
    ended: bool,
    finished_flag: bool,

    function new(file: baml.fs.File, path: string) -> _RawScanReader throws InspectError {
        let driver = bombadil_trace.envelope.read_envelope(file) catch (e) {
            let te: bombadil_trace.TraceError =>
                throw InspectError.new(`failed to read ${path}: ${te.to_string()}`),
        };
        if (driver != bombadil_trace.TraceDriverBrowser {}) {
            throw InspectError.new(
                `failed to read ${path}: not a browser trace (written by the ${driver} driver)`,
            );
        }
        _RawScanReader {
            records: bombadil_trace.record.RecordReader.new(file),
            states_read: 0,
            pending_meta: null,
            pending_record: 0,
            ended: false,
            finished_flag: false,
        }
    }

    function next_state(self) -> _ScannedRawState? throws InspectError {
        while (!self.ended) {
            let keep_payload = self.pending_meta == null;
            let rec = self.records.next_record(keep_payload) catch (e) {
                let te: bombadil_trace.TraceError => {
                    self.ended = true;
                    throw InspectError.new(te.to_string());
                },
            };
            let record = match (rec) {
                null => return self._handle_eof(),
                let r: bombadil_trace.record.RawRecord => r,
            };
            if let state: _ScannedRawState = self._handle_record(record) {
                return state;
            }
        }
        null
    }

    function _handle_eof(self) -> _ScannedRawState? throws InspectError {
        self.ended = true;
        if (self.pending_meta != null) {
            throw InspectError.new(
                `trace ended after record ${self.pending_record} without its payload`,
            );
        }
        null
    }

    function _handle_record(self, record: bombadil_trace.record.RawRecord) -> _ScannedRawState?
        throws InspectError
    {
        if let pending: string = self.pending_meta {
            self.pending_meta = null;
            if (record.tag != bombadil_trace.tag.STATE_PAYLOAD) {
                self.ended = true;
                throw InspectError.new(
                    `expected state payload after record ${self.pending_record}, got tag ${record.tag}`,
                );
            }
            let index = self.states_read;
            self.states_read += 1;
            return _ScannedRawState {
                index: index,
                metadata_raw: pending,
                payload_location: record.location,
            };
        }
        if (record.tag == bombadil_trace.tag.STATE) {
            let meta = _decode_utf8_record(record);
            let index = self.states_read;
            self.states_read += 1;
            return _ScannedRawState {
                index: index,
                metadata_raw: meta,
                payload_location: null,
            };
        }
        if (record.tag == bombadil_trace.tag.STATE_WITH_PAYLOAD) {
            self.pending_meta = _decode_utf8_record(record);
            self.pending_record = record.index;
            return null;
        }
        if (record.tag == bombadil_trace.tag.END) {
            self.ended = true;
            self.finished_flag = true;
            return null;
        }
        if (record.tag == bombadil_trace.tag.ERROR) {
            self.ended = true;
            return null;
        }
        null
    }
}

class _ScannedRawState {
    index: int,
    metadata_raw: string,
    payload_location: bombadil_trace.PayloadLocation?,
}

function _decode_utf8_record(record: bombadil_trace.record.RawRecord) -> string
    throws InspectError
{
    string.from_utf8(record.payload ?? b"") catch (e) {
        let ia: baml.errors.InvalidArgument =>
            throw InspectError.new(`trace record ${record.index}: invalid UTF-8: ${ia.message}`),
    }
}

function scan_states(
    file: string,
    opened: baml.fs.File,
    generation: int,
    body_bytes_max: int,
) -> Scanned throws InspectError {
    let reader = _RawScanReader.new(opened, file);
    let body = Body.new(body_bytes_max);
    let entries: string[] = [];
    let screenshots: ScreenshotLocation?[] = [];
    let error: string? = null;
    let missing = 0;

    while (true) {
        let raw_opt = reader.next_state() catch (e) {
            let err: InspectError => {
                error = truncated(err.to_string());
                break;
            },
        };
        let trace_state = raw_opt ?? break;
        let outcome = _process_scanned_state(trace_state, generation);
        if let err_msg: string = outcome.error {
            error = truncated(err_msg);
            break;
        }
        let entry = outcome.entry ?? break;
        if let full: string = body.push(entry) {
            error = full;
            break;
        }
        if (outcome.screenshot == null) {
            missing += 1;
        }
        entries.push(entry);
        screenshots.push(outcome.screenshot);
    }

    if (missing > 0) {
        baml.io.eprintln(
            `${missing} states of ${file} have no screenshot that can be shown (none was recorded, or its format isn't png or jpeg)`,
        );
    }
    let unfinished = error == null && !reader.finished_flag;
    Scanned {
        body: body.finish(),
        entries: entries,
        states: screenshots.length(),
        screenshots: screenshots,
        error: error,
        unfinished: unfinished,
    }
}

class _ProcessedState {
    entry: string?,
    screenshot: ScreenshotLocation?,
    error: string?,
}

function _process_scanned_state(trace_state: _ScannedRawState, generation: int) -> _ProcessedState
    throws never
{
    let index = trace_state.index;
    let metadata = trace_state.metadata_raw;
    let parsed_pair = _parse_and_validate_entry(metadata) catch (e) {
        let err: InspectError => return _ProcessedState {
            entry: null,
            screenshot: null,
            error: `invalid state ${index}: ${err.to_string()}`,
        },
    };
    let (let parsed, let parsed_json) = parsed_pair;
    let format = parsed.state.screenshot;
    let location: ScreenshotLocation? =
        if let ploc: bombadil_trace.PayloadLocation = trace_state.payload_location {
            if let media_type: string = root.browser_trace.screenshot_media_type(format) {
                ScreenshotLocation {
                    location: ploc,
                    format: format,
                    media_type: media_type,
                }
            } else {
                null
            }
        } else {
            null
        };
    let url = match (location) {
        let loc: ScreenshotLocation => `/api/screenshots/${generation}/${index}.${loc.format}`,
        null => `/api/screenshots/${generation}/${index}`,
    };
    let entry = served_entry(metadata, url) catch (e) {
        let err: InspectError => return _ProcessedState {
            entry: null,
            screenshot: null,
            error: `invalid state ${index}: ${err.to_string()}`,
        },
    };
    let check_err: string? = {
        _check_expanded_json_depth(parsed_json, 1, _SERDE_JSON_MAX_DEPTH);
        check_served(entry);
        null
    } catch (e) {
        let err: InspectError => err.to_string(),
    };
    if let err_msg: string = check_err {
        return _ProcessedState {
            entry: null,
            screenshot: null,
            error: `invalid state ${index}: ${err_msg}`,
        };
    }
    _ProcessedState {
        entry: entry,
        screenshot: location,
        error: null,
    }
}

/// The media type and bytes of the screenshot named `filename` by the scan
/// numbered `generation` of a binary trace, or `null` if not found.
function binary_screenshot(
    state: AppState,
    file: string,
    generation: string,
    filename: string,
) -> ScreenshotData? throws InspectError {
    let current = scan(state, file, false);
    let scanned =
        current.scanned ?? throw InspectError.new(current.error ?? "failed to read trace");
    let gen_num = _parse_canonical_uint(generation) ?? return null;
    if (gen_num < current.valid_from || gen_num > current.generation) {
        return null;
    }
    let screenshot = scanned.locate(filename) ?? return null;
    let opened = current.file ?? throw InspectError.new("the trace isn't open");
    let data = baml.sync.atomic(current, () -> uint8array throws InspectError {
        bombadil_trace.read_payload_from(opened, screenshot.location) catch (e) {
            let te: bombadil_trace.TraceError =>
                throw InspectError.new(`failed to read ${file}: ${te.to_string()}`),
        }
    });
    ScreenshotData {
        media_type: screenshot.media_type,
        data: data,
    }
}

function binary_screenshot_handler(
    state: AppState,
    generation: string,
    filename: string,
) -> HttpResponse throws never {
    let result = binary_screenshot(state, state.trace, generation, filename) catch (e) {
        let err: InspectError => {
            baml.io.eprintln(
                `Failed to read screenshot: ${escaped(truncated(err.to_string()))}`,
            );
            return HttpResponse.status_only(404, "Not Found");
        },
    };
    match (result) {
        let data: ScreenshotData => HttpResponse.ok_bytes(data.media_type, data.data),
        null => HttpResponse.status_only(404, "Not Found"),
    }
}

// ---------------------------------------------------------------------------
// Embedded client-side WASM web assets (powered by `bombadil_inspect`)
// ---------------------------------------------------------------------------

function _serve_embedded_asset(path: string) -> HttpResponse throws never {
    match (path) {
        "/" | "/index.html" => HttpResponse.ok_bytes(
            "text/html; charset=utf-8",
            bombadil_inspect.INDEX_HTML.to_utf8(),
        ),
        "/style.css" => HttpResponse.ok_bytes(
            "text/css; charset=utf-8",
            bombadil_inspect.STYLE_CSS.to_utf8(),
        ),
        "/inspect.js" => HttpResponse.ok_bytes(
            "application/javascript; charset=utf-8",
            bombadil_inspect.CLIENT_JS.to_utf8(),
        ),
        "/inspect_wasm.mjs" => HttpResponse.ok_bytes(
            "application/javascript; charset=utf-8",
            INSPECT_WASM_MJS.to_utf8(),
        ),
        _ => HttpResponse.status_only(404, "Not Found"),
    }
}

// ---------------------------------------------------------------------------
// HTTP/1.1 + SSE server over `baml.net.TcpListener`
// ---------------------------------------------------------------------------

/// Runs the inspect server until `stop` is cancelled (or forever if `stop` is null).
function serve(trace_path: string, port: int, open_browser: bool) -> void throws InspectError {
    serve_with_cancel(trace_path, port, open_browser, null, null);
}

/// Starts the inspect server, optionally reporting the bound address through
/// `bound_addr` and stopping when `stop` is cancelled.
function serve_with_cancel(
    trace_path: string,
    port: int,
    open_browser: bool,
    stop: baml.spawn.CancelToken?,
    bound_addr: baml.sync.Channel<string>?,
) -> void throws InspectError {
    // Fail before serving rather than when the page asks for the trace.
    let trace = root.output_path.resolve_browser_trace_file(trace_path) catch (e) {
        let oe: root.output_path.OutputPathError => throw InspectError.new(oe.to_string()),
    };
    let state = AppState.new(trace);
    let address = `0.0.0.0:${port}`;
    let listener = baml.net.TcpListener.bind(address) catch (e) {
        let io: baml.errors.Io =>
            throw InspectError.new(`failed to bind ${address}: ${io.message}`),
    };
    defer {
        listener.close() catch (_) {
            baml.errors.Io => {},
        };
    }
    let local = listener.local_addr() catch (_) {
        baml.errors.Io => address,
    };
    if let ch: baml.sync.Channel<string> = bound_addr {
        ch.send(local) catch (_) {
            baml.sync.ChannelClosed => {},
        };
    }
    let url = `http://${local}`;
    baml.io.println(`Bombadil Inspect available at ${url}`);
    if (open_browser) {
        _open_in_browser(url);
    }
    _accept_loop(listener, local, state, stop);
}

function _open_in_browser(url: string) -> void throws never {
    let opener = if (_is_macos()) { "open" } else { "xdg-open" };
    let _ = baml.sys.run(opener, args = [url], capture_output = true) catch (e) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => {
            baml.io.eprintln(`Failed to open browser: ${e.to_string()}`);
            return;
        },
    };
}

function _spawn_stop_watcher(token: baml.spawn.CancelToken, local_addr: string) -> void
    throws never
{
    spawn {
        while (!token.is_cancelled()) {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(25));
        }
        let wakeup = local_addr.replace("0.0.0.0:", "127.0.0.1:");
        let poke = baml.net.TcpStream.connect(
            wakeup,
            timeout = baml.time.Duration.from_milliseconds(100),
        ) catch (_) {
            baml.errors.Io | baml.errors.Timeout => null,
        };
        if let s: baml.net.TcpStream = poke {
            s.close() catch (_) {
                baml.errors.Io => {},
            };
        }
    };
}

function _is_stopped(stop: baml.spawn.CancelToken?) -> bool throws never {
    if let token: baml.spawn.CancelToken = stop {
        token.is_cancelled()
    } else {
        false
    }
}

/// Accept loop that stops cleanly when `stop` is cancelled. A 25ms watcher
/// connects to loopback once `stop` is cancelled so `listener.accept()` wakes
/// up promptly on macOS without racing `listener.close()` or churning cancelled
/// `accept()` futures.
function _accept_loop(
    listener: baml.net.TcpListener,
    local_addr: string,
    state: AppState,
    stop: baml.spawn.CancelToken?,
) -> void throws never {
    if let token: baml.spawn.CancelToken = stop {
        _spawn_stop_watcher(token, local_addr);
    }
    while (!_is_stopped(stop)) {
        let conn = listener.accept() catch (_) {
            baml.errors.Io => return,
        };
        if (_is_stopped(stop)) {
            conn.close() catch (_) {
                baml.errors.Io => {},
            };
            return;
        }
        spawn {
            _handle_connection(conn, state, stop);
        };
    }
}

class _HttpRequest {
    method: string,
    path: string,
}

function _handle_connection(
    conn: baml.net.TcpStream,
    state: AppState,
    stop: baml.spawn.CancelToken?,
) -> void throws never {
    defer {
        conn.close() catch (_) {
            baml.errors.Io => {},
        };
    }
    let req = _read_http_request(conn) ?? return;
    if (!req.method || !req.path) {
        _write_http_response(conn, HttpResponse.status_only(400, "Bad Request"));
        return;
    }
    if (!(req.method is "GET" | "HEAD")) {
        _write_http_response(conn, HttpResponse.status_only(405, "Method Not Allowed"));
        return;
    }
    if (req.path == "/api/trace/stream") {
        _serve_sse_stream(conn, state, stop);
        return;
    }
    let response = route_request(state, req.method, req.path);
    if (req.method == "HEAD") {
        response.headers.set("content-length", `${response.body.length()}`);
        response.body = "".to_utf8();
    }
    _write_http_response(conn, response);
}

/// Routes an HTTP request to an `HttpResponse`.
function route_request(state: AppState, method: string, path: string) -> HttpResponse throws never {
    if (!(method is "GET" | "HEAD")) {
        return HttpResponse.status_only(405, "Method Not Allowed");
    }
    if (path == "/api/trace") {
        return trace_handler(state);
    }
    if (path.starts_with("/api/screenshots/")) {
        let rest = path.slice(17, path.length());
        if let slash: int = rest.index_of("/") {
            let generation = rest.slice(0, slash);
            let filename = rest.slice(slash + 1, rest.length());
            if (!filename.includes("/")) {
                return binary_screenshot_handler(state, generation, filename);
            }
        }
        return HttpResponse.status_only(404, "Not Found");
    }
    _serve_embedded_asset(path)
}

function _find_header_end(buf: uint8array) -> (int, int)? throws never {
    let n = buf.length();
    let i = 0;
    while (i + 1 < n) {
        if (i + 3 < n && buf[i] == 13 && buf[i + 1] == 10 && buf[i + 2] == 13 && buf[i + 3] == 10) {
            return (i, i + 4);
        }
        if (buf[i] == 10 && buf[i + 1] == 10) {
            return (i, i + 2);
        }
        i += 1;
    }
    null
}

function _read_http_headers(conn: baml.net.TcpStream) -> (uint8array, (int, int)?)? throws never {
    let raw = "".to_utf8();
    let header_bounds: (int, int)? = null;
    while (raw.length() < 16384) {
        let buf = conn.read(4096) catch (_) {
            baml.errors.Io => return null,
        };
        let bytes = buf ?? break;
        if (bytes.length() == 0) {
            break;
        }
        raw = raw.concat(bytes);
        header_bounds = _find_header_end(raw);
        if (header_bounds != null) {
            break;
        }
    }
    if (raw.length() == 0) {
        return null;
    }
    (raw, header_bounds)
}

function _read_http_request(conn: baml.net.TcpStream) -> _HttpRequest? throws never {
    let (let raw, let header_bounds) = _read_http_headers(conn) ?? return null;
    let (let header_end, _) = header_bounds ?? (raw.length(), raw.length());
    let lines = raw.slice(0, header_end).to_string().split("\n");
    let parts = (lines.at(0) ?? "").trim().split(" ");
    if (parts.length() < 2) {
        return _HttpRequest {
            method: "",
            path: "",
        };
    }
    let raw_target = parts[1];
    let path = match (raw_target.index_of("?")) {
        let idx: int => raw_target.slice(0, idx),
        null => raw_target,
    };
    _HttpRequest {
        method: parts[0],
        path: path,
    }
}

function _write_http_response(conn: baml.net.TcpStream, response: HttpResponse) -> void
    throws never
{
    let lines: string[] = [`HTTP/1.1 ${response.status} ${response.reason}`];
    for (let k in response.headers.keys()) {
        lines.push(`${k}: ${response.headers[k]}`);
    }
    if (!response.headers.has("content-length")) {
        lines.push(`content-length: ${response.body.length()}`);
    }
    lines.push("connection: close");
    let head = `${lines.join("\r\n")}\r\n\r\n`.to_utf8();
    _write_all(conn, head);
    if (response.body.length() > 0) {
        _write_all(conn, response.body);
    }
}

function _write_all(conn: baml.net.TcpStream, data: uint8array) -> bool throws never {
    let offset = 0;
    let total = data.length();
    while (offset < total) {
        let slice = if (offset == 0) {
            data
        } else {
            data.slice(offset, total)
        };
        let written = conn.write_some(slice) catch (_) {
            baml.errors.Io => return false,
        };
        if (written <= 0) {
            return false;
        }
        offset += written;
    }
    true
}

/// Streams newly appended trace states over Server-Sent Events (`text/event-stream`)
/// until the trace finishes, hits an error, or the client disconnects.
function _serve_sse_stream(
    conn: baml.net.TcpStream,
    state: AppState,
    stop: baml.spawn.CancelToken?,
) -> void throws never {
    let head = "HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\ncache-control: no-cache\r\nconnection: close\r\n\r\n";
    if (!_write_all(conn, head.to_utf8())) {
        return;
    }
    let sent = 0;
    while (true) {
        if let token: baml.spawn.CancelToken = stop {
            if (token.is_cancelled()) {
                return;
            }
        }
        let current = scan(state, state.trace, true) catch (_) {
            InspectError => return,
        };
        let scanned = current.scanned ?? return;
        while (sent < scanned.entries.length()) {
            let chunk = `data: ${scanned.entries[sent]}\n\n`.to_utf8();
            if (!_write_all(conn, chunk)) {
                return;
            }
            sent += 1;
        }
        if (!scanned.unfinished || scanned.error != null) {
            return;
        }
        baml.sys.sleep(baml.time.Duration.from_milliseconds(100));
    }
}
