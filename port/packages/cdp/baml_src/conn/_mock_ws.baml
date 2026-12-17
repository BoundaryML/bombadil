// Test-only RFC 6455 WebSocket server built over `baml.net.TcpListener` and
// `baml.net.TcpStream`. Used because `baml.http.Server.bind` is currently
// unimplemented on the `--native` backend (`crates/std_http/src/native.rs`).

const _WS_GUID: string = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

function _rotl32(x: int, n: int) -> int {
    ((x << n) | ((x & 0xFFFFFFFF) >> (32 - n))) & 0xFFFFFFFF
}

function _unmask_in_place(buf: uint8array, mask: uint8array?) -> void {
    let m = mask ?? return;
    let i = 0;
    let n = buf.length();
    while (i < n) {
        buf[i] = buf[i] ^ m[i & 3];
        i += 1;
    }
}

class _WsFrameHeader {
    fin: bool,
    opcode: int,
    payload_len: int,
    mask: uint8array?,
}

function _sha1_round_fn(t: int, b: int, c: int, d: int) -> (int, int) {
    if (t < 20) {
        return ((b & c) | ((b ^ 0xFFFFFFFF) & d), 0x5A827999);
    }
    if (t < 40) {
        return (b ^ c ^ d, 0x6ED9EBA1);
    }
    if (t < 60) {
        return ((b & c) | (b & d) | (c & d), 0x8F1BBCDC);
    }
    (b ^ c ^ d, 0xCA62C1D6)
}

function _sha1_compress_block(state: int[], buf: uint8array, offset: int) -> void {
    let w: int[] = [];
    let j = 0;
    while (j < 16) {
        let p = offset + j * 4;
        w.push(
            (buf[p] << 24) | (buf[p + 1] << 16) | (buf[p + 2] << 8) | buf[p + 3],
        );
        j += 1;
    }
    while (j < 80) {
        w.push(_rotl32(w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16], 1));
        j += 1;
    }

    let a = state[0];
    let bv = state[1];
    let c = state[2];
    let d = state[3];
    let e = state[4];

    let t = 0;
    while (t < 80) {
        let fk = _sha1_round_fn(t, bv, c, d);
        let temp = (_rotl32(a, 5) + fk.0 + e + fk.1 + w[t]) & 0xFFFFFFFF;
        e = d;
        d = c;
        c = _rotl32(bv, 30);
        bv = a;
        a = temp;
        t += 1;
    }

    state[0] = (state[0] + a) & 0xFFFFFFFF;
    state[1] = (state[1] + bv) & 0xFFFFFFFF;
    state[2] = (state[2] + c) & 0xFFFFFFFF;
    state[3] = (state[3] + d) & 0xFFFFFFFF;
    state[4] = (state[4] + e) & 0xFFFFFFFF;
}

function _sha1(data: uint8array) -> uint8array {
    let orig_len = data.length();
    let bit_len = orig_len * 8;
    // Pad with 0x80, then zeroes until length ≡ 56 (mod 64), then 8-byte big-endian bit length.
    let rem = (orig_len + 1) % 64;
    let pad_zeros = if (rem <= 56) { 56 - rem } else { 120 - rem };
    let total = orig_len + 1 + pad_zeros + 8;
    let buf = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let i = 0;
    while (i < orig_len) {
        buf[i] = data[i];
        i += 1;
    }
    buf[orig_len] = 0x80;
    let b = 0;
    while (b < 8) {
        buf[total - 1 - b] = (bit_len >> (b * 8)) & 0xFF;
        b += 1;
    }

    let state = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    let offset = 0;
    while (offset < total) {
        _sha1_compress_block(state, buf, offset);
        offset += 64;
    }

    let out = uint8array.zeroes(20) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let wi = 0;
    while (wi < 5) {
        let word = state[wi];
        out[wi * 4] = (word >> 24) & 0xFF;
        out[wi * 4 + 1] = (word >> 16) & 0xFF;
        out[wi * 4 + 2] = (word >> 8) & 0xFF;
        out[wi * 4 + 3] = word & 0xFF;
        wi += 1;
    }
    out
}

function _ws_accept_key(client_key: string) -> string {
    _sha1(`${client_key}${_WS_GUID}`.to_utf8()).to_base64()
}

/// Buffered reader/writer implementing server-side RFC 6455 WebSocket framing.
class _MockWsSocket {
    stream: baml.net.TcpStream,
    headers: map<string, string>,
    buf: uint8array,
    pos: int,

    function handshake(stream: baml.net.TcpStream) -> Self throws baml.errors.Io {
        let raw = uint8array.zeroes(0) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let header_end = -1;
        while (header_end < 0) {
            let chunk = stream.read(4096)
                ?? throw baml.errors.Io {
                    message: "EOF during WebSocket handshake",
                };
            raw = raw.concat(chunk);
            header_end = _find_crlf_crlf(raw);
        }

        let header_text = string.from_utf8(raw.slice(0, header_end)) catch (e) {
            baml.errors.InvalidArgument => throw baml.errors.Io {
                message: `invalid UTF-8 in handshake headers: ${e.message}`,
            },
        };
        let headers = _parse_http_headers(header_text);
        let key = headers.get("sec-websocket-key")
            ?? throw baml.errors.Io {
                message: "missing Sec-WebSocket-Key header",
            };
        let accept = _ws_accept_key(key);
        let response = `HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`;
        stream.write(response);

        _MockWsSocket {
            stream: stream,
            headers: headers,
            buf: raw.slice(header_end + 4, raw.length()),
            pos: 0,
        }
    }

    function _read_exact(self, n: int) -> uint8array throws baml.errors.Io {
        let out = uint8array.zeroes(n) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let filled = 0;

        // First drain any already-buffered bytes.
        let avail = self.buf.length() - self.pos;
        if (avail > 0) {
            let take = if (avail < n) { avail } else { n };
            let i = 0;
            while (i < take) {
                out[i] = self.buf[self.pos + i];
                i += 1;
            }
            self.pos += take;
            filled = take;
        }

        while (filled < n) {
            let want = n - filled;
            let read_size = if (want > 65536) { 65536 } else { want };
            let chunk = self.stream.read(read_size)
                ?? throw baml.errors.Io {
                    message: "unexpected EOF reading WebSocket frame",
                };
            let clen = chunk.length();
            let take = if (clen < want) { clen } else { want };
            let i = 0;
            while (i < take) {
                out[filled + i] = chunk[i];
                i += 1;
            }
            filled += take;
            if (clen > take) {
                self.buf = chunk.slice(take, clen);
                self.pos = 0;
            }
        }
        out
    }

    function _drain_exact(self, n: int) -> void throws baml.errors.Io {
        let remaining = n;
        let avail = self.buf.length() - self.pos;
        if (avail > 0) {
            let take = if (avail < remaining) {
                avail
            } else {
                remaining
            };
            self.pos += take;
            remaining -= take;
        }
        while (remaining > 0) {
            let read_size = if (remaining > 65536) {
                65536
            } else {
                remaining
            };
            let chunk = self.stream.read(read_size)
                ?? throw baml.errors.Io {
                    message: "unexpected EOF draining WebSocket frame",
                };
            remaining -= chunk.length();
        }
    }

    function _read_header(self) -> _WsFrameHeader throws baml.errors.Io {
        let hdr = self._read_exact(2);
        let masked = (hdr[1] & 0x80) != 0;
        let payload_len = self._read_payload_len(hdr[1] & 0x7F);
        let mask = if (masked) { self._read_exact(4) } else { null };
        _WsFrameHeader {
            fin: (hdr[0] & 0x80) != 0,
            opcode: hdr[0] & 0x0F,
            payload_len: payload_len,
            mask: mask,
        }
    }

    function _echo_close(self) -> void {
        let body = uint8array.from_array([0x03, 0xE8]) catch (_) {
            baml.errors.InvalidArgument => baml.sys.panic("unreachable"),
        };
        self._send_frame(0x8, body) catch (_) {
            baml.errors.Io => {},
        };
    }

    function _handle_control_frame(self, hdr: _WsFrameHeader) -> baml.ws.CloseEvent?
        throws baml.errors.Io
    {
        if (hdr.opcode == 0x8) {
            let payload = self._read_exact(hdr.payload_len);
            _unmask_in_place(payload, hdr.mask);
            let code = if (hdr.payload_len >= 2) {
                (payload[0] << 8) | payload[1]
            } else {
                1005
            };
            self._echo_close();
            return baml.ws.CloseEvent {
                code: code,
                reason: "",
            };
        }
        if (hdr.opcode == 0x9) {
            let payload = self._read_exact(hdr.payload_len);
            _unmask_in_place(payload, hdr.mask);
            self._send_frame(0xA, payload);
            return null;
        }
        self._drain_exact(hdr.payload_len);
        null
    }

    /// Read a complete WebSocket text frame off the wire, returning its full
    /// text when `payload_len <= max_keep` or its unmasked prefix of `max_keep`
    /// bytes while draining the remainder of the frame off the TCP socket.
    function next_prefix(self, max_keep: int) -> (string, int) | baml.ws.CloseEvent
        throws baml.errors.Io
    {
        while (true) {
            let hdr = self._read_header();
            if (hdr.opcode is 0x8 | 0x9 | 0xA) {
                if let close_ev: baml.ws.CloseEvent = self._handle_control_frame(hdr) {
                    return close_ev;
                }
                continue;
            }
            let keep = if (hdr.payload_len < max_keep) {
                hdr.payload_len
            } else {
                max_keep
            };
            let head = self._read_exact(keep);
            _unmask_in_place(head, hdr.mask);
            if (hdr.payload_len > keep) {
                self._drain_exact(hdr.payload_len - keep);
            }
            let text = string.from_utf8(head) catch (e) {
                baml.errors.InvalidArgument => throw baml.errors.Io {
                    message: `invalid UTF-8 in frame prefix: ${e.message}`,
                },
            };
            return (text, hdr.payload_len);
        }
    }

    function _read_payload_len(self, len7: int) -> int throws baml.errors.Io {
        if (len7 < 126) {
            return len7;
        }
        if (len7 == 126) {
            let ext = self._read_exact(2);
            return (ext[0] << 8) | ext[1];
        }
        let ext = self._read_exact(8);
        let len = 0;
        let i = 0;
        while (i < 8) {
            len = (len << 8) | ext[i];
            i += 1;
        }
        len
    }

    function next(self) -> string | uint8array | baml.ws.CloseEvent throws baml.errors.Io {
        let fragments: uint8array[] = [];
        let message_opcode = -1;

        while (true) {
            let hdr = self._read_header();
            if (hdr.opcode is 0x8 | 0x9 | 0xA) {
                if let close_ev: baml.ws.CloseEvent = self._handle_control_frame(hdr) {
                    return close_ev;
                }
                continue;
            }
            let payload = self._read_exact(hdr.payload_len);
            _unmask_in_place(payload, hdr.mask);
            if (message_opcode < 0) {
                message_opcode = hdr.opcode;
            }
            fragments.push(payload);
            if (hdr.fin) {
                let combined = _concat_chunks(fragments);
                if (message_opcode == 0x1) {
                    return string.from_utf8(combined) catch (e) {
                        baml.errors.InvalidArgument => throw baml.errors.Io {
                            message: `invalid UTF-8 in text frame: ${e.message}`,
                        },
                    };
                }
                return combined;
            }
        }
    }

    function _send_frame(self, opcode: int, payload: uint8array) -> void throws baml.errors.Io {
        let n = payload.length();
        let header: int[] = [0x80 | (opcode & 0x0F)];
        if (n < 126) {
            header.push(n);
        } else if (n < 65536) {
            header.push(126);
            header.push((n >> 8) & 0xFF);
            header.push(n & 0xFF);
        } else {
            header.push(127);
            let i = 7;
            while (i >= 0) {
                header.push((n >> (i * 8)) & 0xFF);
                i -= 1;
            }
        }
        let header_bytes = uint8array.from_array(header) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        self.stream.write(header_bytes);
        if (n > 0) {
            self.stream.write(payload);
        }
    }

    function send(self, data: string | uint8array) -> void throws baml.errors.Io {
        match (data) {
            let text: string => {
                self._send_frame(0x1, text.to_utf8());
            },
            let bytes: uint8array => {
                self._send_frame(0x2, bytes);
            },
        }
    }

    function close(self) -> void {
        self.stream.close() catch (_) {
            baml.errors.Io => {},
        };
    }
}

function _concat_chunks(chunks: uint8array[]) -> uint8array {
    if (chunks.length() == 1) {
        return chunks[0];
    }
    let total = 0;
    for (let c in chunks) {
        total += c.length();
    }
    let out = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let pos = 0;
    for (let c in chunks) {
        let len = c.length();
        let i = 0;
        while (i < len) {
            out[pos + i] = c[i];
            i += 1;
        }
        pos += len;
    }
    out
}

function _find_crlf_crlf(bytes: uint8array) -> int {
    let limit = bytes.length() - 3;
    let i = 0;
    while (i < limit) {
        if (
            bytes[i] == 0x0D && bytes[i + 1] == 0x0A && bytes[i + 2] == 0x0D && bytes[i + 3] == 0x0A
        ) {
            return i;
        }
        i += 1;
    }
    -1
}

function _parse_http_headers(raw: string) -> map<string, string> {
    let headers: map<string, string> = {};
    let lines = raw.split("\r\n");
    let i = 1;
    while (i < lines.length()) {
        let line = lines[i];
        let colon = line.index_of(":");
        if let idx: int = colon {
            let name = line.slice(0, idx).trim().to_lower_case();
            let val = line.slice(idx + 1, line.length()).trim();
            headers.set(name, val);
        }
        i += 1;
    }
    headers
}

function _accept_with_retry(
    listener: baml.net.TcpListener,
    cancel: baml.spawn.CancelToken,
) -> baml.net.TcpStream? {
    while (!cancel.is_cancelled()) {
        let attempt_cancel = baml.spawn.CancelToken.new();
        let combined = baml.spawn.CancelToken.any([cancel, attempt_cancel]);
        let accept_task = spawn with combined {
            listener.accept() catch (_) {
                baml.errors.Io => null,
            }
        };
        let timer = spawn with attempt_cancel {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(25));
            attempt_cancel.cancel();
        };
        let stream = await accept_task catch (_) {
            baml.panics.Cancelled => null,
        };
        attempt_cancel.cancel();
        await timer catch (_) {
            baml.panics.Cancelled => {},
        };
        if let s: baml.net.TcpStream = stream {
            return s;
        }
    }
    null
}

class _MockWsServer {
    url: string,
    listener: baml.net.TcpListener,
    cancel: baml.spawn.CancelToken,
    script_done: baml.sync.Channel<bool>,
    server_task: baml.future.Future<void, never>,

    function start(script: (ws: _MockWsSocket) -> void throws never) -> Self throws baml.errors.Io {
        let listener = baml.net.TcpListener.bind("127.0.0.1:0");
        let addr = listener.local_addr();
        let url = `ws://${addr}`;
        let cancel = baml.spawn.CancelToken.new();
        let script_done = _bounded_channel<bool>(1);

        let server_task = spawn with cancel {
            defer {
                script_done.try_send(true) catch (_) {
                    baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
                };
                script_done.close();
            }
            let stream = _accept_with_retry(listener, cancel) ?? return;
            defer {
                stream.close() catch (_) {
                    baml.errors.Io => {},
                };
            }
            let socket = _MockWsSocket.handshake(stream) catch (_) {
                baml.errors.Io => {
                    return;
                },
            };
            script(socket);
        };

        _MockWsServer {
            url: url,
            listener: listener,
            cancel: cancel,
            script_done: script_done,
            server_task: server_task,
        }
    }

    function stop(self) -> void {
        self.listener.close() catch (_) {
            baml.errors.Io => {},
        };
        self.script_done.recv_timeout(baml.time.Duration.from_seconds(2)) catch (_) {
            baml.errors.Timeout | baml.sync.ChannelClosed => false,
        };
        self.cancel.cancel();
        await self.server_task catch (_) {
            baml.panics.Cancelled => {},
        };
    }
}
