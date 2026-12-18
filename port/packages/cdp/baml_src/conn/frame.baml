/// Keep the received UTF-8 frame bytes alive until the caller decodes its result,
/// preserving exact raw JSON slices (including original escapes and unused fields).
class ResponsePayload {
    bytes: uint8array,
    start: int,
    end: int,

    /// Build a `ResponsePayload` from a received frame and optional byte range.
    /// Absent `"result"` defaults to `"null"`.
    function from_frame(bytes: uint8array, range: (int, int)?) -> Self {
        if let r: (int, int) = range {
            ResponsePayload {
                bytes: bytes,
                start: r.0,
                end: r.1,
            }
        } else {
            ResponsePayload.from_null()
        }
    }

    /// Build a `"null"` payload (used when a CDP response omits `"result"`).
    function from_null() -> Self {
        let null_bytes = "null".to_utf8();
        ResponsePayload {
            bytes: null_bytes,
            start: 0,
            end: null_bytes.length(),
        }
    }

    /// Extract the raw JSON text slice for this payload.
    function get(self) -> string {
        let slice = self.bytes.slice(self.start, self.end);
        string.from_utf8(slice) catch (e) {
            baml.errors.InvalidArgument =>
                baml.sys.panic(`invalid UTF-8 in ResponsePayload: ${e.message}`),
        }
    }
}

/// Decoded top-level envelope of an incoming CDP WebSocket text frame.
///
/// `result_range` and `params_range` hold raw UTF-8 byte spans into `bytes` so
/// uninterested events and post responses never allocate a JSON value tree.
class FrameEnvelope {
    bytes: uint8array,
    id: cdp_types.CallId?,
    method: string,
    session_id: string?,
    result_range: (int, int)?,
    error: cdp_types.Error?,
    params_range: (int, int)?,

    /// Return the raw JSON text for `"params"` if present.
    function params_text(self) -> string? {
        let r = self.params_range ?? return null;
        _slice_utf8(self.bytes, r.0, r.1)
    }

    /// Return the raw JSON text for `"result"` if present.
    function result_text(self) -> string? {
        let r = self.result_range ?? return null;
        _slice_utf8(self.bytes, r.0, r.1)
    }
}

/// Replace lone UTF-16 surrogate escapes (which JS strings may hold) with `\ufffd`.
function replace_lone_surrogates(text: string) -> string {
    stdx.json.replace_lone_surrogates(text) ?? text
}

function _slice_utf8(bytes: uint8array, start: int, end: int) -> string {
    string.from_utf8(bytes.slice(start, end)) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`invalid UTF-8 slice: ${e.message}`),
    }
}

function _is_ws(b: int) -> bool {
    b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
}

function _is_digit(b: int) -> bool {
    b >= 0x30 && b <= 0x39
}

function _is_hex(b: int) -> bool {
    _is_digit(b) || (b >= 0x61 && b <= 0x66) || (b >= 0x41 && b <= 0x46)
}

function _is_simple_escape(b: int) -> bool {
    b is 0x22 | 0x5C | 0x2F | 0x62 | 0x66 | 0x6E | 0x72 | 0x74
}

/// Lightweight RFC 8259 JSON syntax validator and byte-range scanner.
class _JsonScanner {
    bytes: uint8array,
    len: int,
    pos: int,

    function new(bytes: uint8array) -> Self {
        _JsonScanner {
            bytes: bytes,
            len: bytes.length(),
            pos: 0,
        }
    }

    function fail(self, detail: string) -> never throws root.error.CdpError {
        throw root.error.CdpError.parse(`${detail} at byte ${self.pos}`);
    }

    function skip_ws(self) -> void {
        while (self.pos < self.len && _is_ws(self.bytes[self.pos])) {
            self.pos += 1;
        }
    }

    function expect_byte(self, expected: int, label: string) -> void throws root.error.CdpError {
        if (self.pos >= self.len || self.bytes[self.pos] != expected) {
            self.fail(`expected ${label}`);
        }
        self.pos += 1;
    }

    function scan_string(self) -> (int, int) throws root.error.CdpError {
        let start = self.pos;
        self.expect_byte(0x22, "string");
        while (self.pos < self.len) {
            let b = self.bytes[self.pos];
            if (b == 0x22) {
                self.pos += 1;
                return (start, self.pos);
            }
            if (b < 0x20) {
                self.fail("unescaped control character in string");
            }
            if (b == 0x5C) {
                self.scan_escape();
            } else {
                self.pos += 1;
            }
        }
        self.fail("unterminated string");
    }

    function scan_escape(self) -> void throws root.error.CdpError {
        self.pos += 1;
        if (self.pos >= self.len) {
            self.fail("unterminated escape sequence");
        }
        let esc = self.bytes[self.pos];
        self.pos += 1;
        if (_is_simple_escape(esc)) {
            return;
        }
        if (esc != 0x75) {
            self.fail("invalid escape character");
        }
        if (self.pos + 4 > self.len) {
            self.fail("truncated unicode escape");
        }
        let i = 0;
        while (i < 4) {
            if (!_is_hex(self.bytes[self.pos + i])) {
                self.fail("invalid hex digit in unicode escape");
            }
            i += 1;
        }
        self.pos += 4;
    }

    function scan_number(self) -> void throws root.error.CdpError {
        if (self.pos < self.len && self.bytes[self.pos] == 0x2D) {
            self.pos += 1;
        }
        if (self.pos >= self.len || !_is_digit(self.bytes[self.pos])) {
            self.fail("expected digit in number");
        }
        if (self.bytes[self.pos] == 0x30) {
            self.pos += 1;
        } else {
            while (self.pos < self.len && _is_digit(self.bytes[self.pos])) {
                self.pos += 1;
            }
        }
        self.scan_fraction();
        self.scan_exponent();
    }

    function scan_fraction(self) -> void throws root.error.CdpError {
        if (self.pos >= self.len || self.bytes[self.pos] != 0x2E) {
            return;
        }
        self.pos += 1;
        if (self.pos >= self.len || !_is_digit(self.bytes[self.pos])) {
            self.fail("expected digit after decimal point");
        }
        while (self.pos < self.len && _is_digit(self.bytes[self.pos])) {
            self.pos += 1;
        }
    }

    function scan_exponent(self) -> void throws root.error.CdpError {
        if (self.pos >= self.len || !(self.bytes[self.pos] is 0x65 | 0x45)) {
            return;
        }
        self.pos += 1;
        if (self.pos < self.len && (self.bytes[self.pos] is 0x2B | 0x2D)) {
            self.pos += 1;
        }
        if (self.pos >= self.len || !_is_digit(self.bytes[self.pos])) {
            self.fail("expected digit in exponent");
        }
        while (self.pos < self.len && _is_digit(self.bytes[self.pos])) {
            self.pos += 1;
        }
    }

    function scan_literal(self, lit: string) -> void throws root.error.CdpError {
        let expected = lit.to_utf8();
        let n = expected.length();
        if (self.pos + n > self.len) {
            self.fail(`expected '${lit}'`);
        }
        let i = 0;
        while (i < n) {
            if (self.bytes[self.pos + i] != expected[i]) {
                self.fail(`expected '${lit}'`);
            }
            i += 1;
        }
        self.pos += n;
    }

    function scan_array(self) -> void throws root.error.CdpError {
        self.expect_byte(0x5B, "'['");
        self.skip_ws();
        if (self.pos < self.len && self.bytes[self.pos] == 0x5D) {
            self.pos += 1;
            return;
        }
        while (true) {
            self.scan_value();
            self.skip_ws();
            if (self.pos >= self.len) {
                self.fail("unterminated array");
            }
            let sep = self.bytes[self.pos];
            self.pos += 1;
            if (sep == 0x5D) {
                return;
            }
            if (sep != 0x2C) {
                self.fail("expected ',' or ']'");
            }
            self.skip_ws();
        }
    }

    function scan_object(self) -> void throws root.error.CdpError {
        self.expect_byte(0x7B, "'{'");
        self.skip_ws();
        if (self.pos < self.len && self.bytes[self.pos] == 0x7D) {
            self.pos += 1;
            return;
        }
        while (true) {
            self.scan_string();
            self.skip_ws();
            self.expect_byte(0x3A, "':'");
            self.skip_ws();
            self.scan_value();
            self.skip_ws();
            if (self.pos >= self.len) {
                self.fail("unterminated object");
            }
            let sep = self.bytes[self.pos];
            self.pos += 1;
            if (sep == 0x7D) {
                return;
            }
            if (sep != 0x2C) {
                self.fail("expected ',' or '}'");
            }
            self.skip_ws();
        }
    }

    function scan_value(self) -> (int, int) throws root.error.CdpError {
        self.skip_ws();
        if (self.pos >= self.len) {
            self.fail("unexpected end of JSON");
        }
        let start = self.pos;
        let b = self.bytes[self.pos];
        if (b == 0x7B) {
            self.scan_object();
        } else if (b == 0x5B) {
            self.scan_array();
        } else if (b == 0x22) {
            self.scan_string();
        } else if (b == 0x74) {
            self.scan_literal("true");
        } else if (b == 0x66) {
            self.scan_literal("false");
        } else if (b == 0x6E) {
            self.scan_literal("null");
        } else if (b == 0x2D || _is_digit(b)) {
            self.scan_number();
        } else {
            self.fail("unexpected token");
        }
        (start, self.pos)
    }
}

function _decode_envelope_field<T>(raw: string, field: string) -> T throws root.error.CdpError {
    baml.json.decode<T>(raw) catch (e) {
        baml.json.ParseError => throw root.error.CdpError.parse(`invalid '${field}': ${e.message}`),
        baml.json.DecodeError =>
            throw root.error.CdpError.parse(`invalid '${field}': ${e.message}`),
    }
}

function _apply_envelope_field(envelope: FrameEnvelope, key: string, val_range: (int, int)) -> void
    throws root.error.CdpError
{
    if (key == "result") {
        envelope.result_range = val_range;
        return;
    }
    if (key == "params") {
        envelope.params_range = val_range;
        return;
    }
    let val_text = _slice_utf8(envelope.bytes, val_range.0, val_range.1);
    if (val_text == "null") {
        return;
    }
    match (key) {
        "id" => {
            envelope.id = _decode_envelope_field<cdp_types.CallId>(val_text, "id");
        },
        "method" => {
            envelope.method = _decode_envelope_field<string>(val_text, "method");
        },
        "sessionId" => {
            envelope.session_id = _decode_envelope_field<string>(val_text, "sessionId");
        },
        "error" => {
            envelope.error = _decode_envelope_field<cdp_types.Error>(val_text, "error");
        },
        _ => {},
    }
}

/// Validate a JSON WebSocket text frame and extract its CDP envelope without
/// eagerly decoding `"result"` or `"params"`.
function parse_frame_envelope(text: string) -> FrameEnvelope throws root.error.CdpError {
    let bytes = text.to_utf8();
    let envelope = FrameEnvelope {
        bytes: bytes,
        id: null,
        method: "",
        session_id: null,
        result_range: null,
        error: null,
        params_range: null,
    };
    _parse_envelope_object(envelope) catch (e) {
        root.error.CdpError => throw root.error.CdpError.parse(
            `failed to parse ws text frame '${text}': ${e.message}`,
        ),
    };
    envelope
}

function _parse_envelope_object(envelope: FrameEnvelope) -> void throws root.error.CdpError {
    let scanner = _JsonScanner.new(envelope.bytes);
    scanner.skip_ws();
    scanner.expect_byte(0x7B, "'{'");
    scanner.skip_ws();

    if (scanner.pos < scanner.len && scanner.bytes[scanner.pos] == 0x7D) {
        scanner.pos += 1;
        scanner.skip_ws();
        if (scanner.pos != scanner.len) {
            scanner.fail("trailing characters after JSON object");
        }
        return;
    }

    while (true) {
        let key_range = scanner.scan_string();
        let key = _decode_envelope_field<string>(
            _slice_utf8(envelope.bytes, key_range.0, key_range.1),
            "key",
        );
        scanner.skip_ws();
        scanner.expect_byte(0x3A, "':'");
        let val_range = scanner.scan_value();
        _apply_envelope_field(envelope, key, val_range);
        scanner.skip_ws();
        if (scanner.pos >= scanner.len) {
            scanner.fail("unterminated object");
        }
        let sep = scanner.bytes[scanner.pos];
        scanner.pos += 1;
        if (sep == 0x7D) {
            break;
        }
        if (sep != 0x2C) {
            scanner.fail("expected ',' or '}'");
        }
        scanner.skip_ws();
    }

    scanner.skip_ws();
    if (scanner.pos != scanner.len) {
        scanner.fail("trailing characters after JSON object");
    }
}
