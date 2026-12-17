// Shared test-only RFC 6455 WebSocket + mock CDP server helper.
// Placed under `baml_src/_helpers/` so every namespace in `bombadil_browser`
// can use `root._TestWsServer` / `root._TestWsSocket` without duplication.
// Uses the macOS 25ms `CancelToken` retry loop for `TcpListener.accept()`.

const _WS_ACCEPT_GUID: string = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

function _ws_rotl32(x: int, n: int) -> int throws never {
    ((x << n) | ((x & 0xFFFFFFFF) >> (32 - n))) & 0xFFFFFFFF
}

function _ws_unmask(buf: uint8array, mask: uint8array?) -> void throws never {
    let m = mask ?? return;
    let i = 0;
    let n = buf.length();
    while (i < n) {
        buf[i] = buf[i] ^ m[i & 3];
        i += 1;
    }
}

function _ws_sha1_round(t: int, b: int, c: int, d: int) -> (int, int) throws never {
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

function _ws_sha1_block(state: int[], buf: uint8array, offset: int) -> void throws never {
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
        w.push(_ws_rotl32(w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16], 1));
        j += 1;
    }

    let a = state[0];
    let bv = state[1];
    let c = state[2];
    let d = state[3];
    let e = state[4];
    let t = 0;
    while (t < 80) {
        let fk = _ws_sha1_round(t, bv, c, d);
        let temp = (_ws_rotl32(a, 5) + fk.0 + e + fk.1 + w[t]) & 0xFFFFFFFF;
        e = d;
        d = c;
        c = _ws_rotl32(bv, 30);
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

function _ws_sha1(data: uint8array) -> uint8array throws never {
    let orig_len = data.length();
    let bit_len = orig_len * 8;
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
        _ws_sha1_block(state, buf, offset);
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

function _ws_find_header_end(bytes: uint8array) -> int throws never {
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

function _ws_parse_headers(raw: string) -> map<string, string> throws never {
    let headers: map<string, string> = {};
    let lines = raw.split("\r\n");
    let i = 1;
    while (i < lines.length()) {
        let line = lines[i];
        if let colon: int = line.index_of(":") {
            headers.set(
                line.slice(0, colon).trim().to_lower_case(),
                line.slice(colon + 1, line.length()).trim(),
            );
        }
        i += 1;
    }
    headers
}

function _ws_concat(chunks: uint8array[]) -> uint8array throws never {
    if (chunks.length() == 1) {
        return chunks[0];
    }
    let total = chunks.reduce((acc, c) -> { acc + c.length() }, 0);
    let out = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let pos = 0;
    for (let c in chunks) {
        let i = 0;
        while (i < c.length()) {
            out[pos + i] = c[i];
            i += 1;
        }
        pos += c.length();
    }
    out
}

class _TestWsHeader {
    fin: bool,
    opcode: int,
    payload_len: int,
    mask: uint8array?,
}

/// Server-side RFC 6455 WebSocket connection for mock CDP tests.
class _TestWsSocket {
    stream: baml.net.TcpStream,
    buf: uint8array,
    pos: int,

    function handshake(stream: baml.net.TcpStream) -> _TestWsSocket throws baml.errors.Io {
        let raw = uint8array.zeroes(0) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let end = -1;
        while (end < 0) {
            let chunk = stream.read(4096)
                ?? throw baml.errors.Io {
                    message: "EOF during WebSocket handshake",
                };
            raw = raw.concat(chunk);
            end = _ws_find_header_end(raw);
        }
        let header_text = string.from_utf8(raw.slice(0, end)) catch (e) {
            baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
        };
        let headers = _ws_parse_headers(header_text);
        let key = headers.get("sec-websocket-key")
            ?? throw baml.errors.Io {
                message: "missing Sec-WebSocket-Key",
            };
        let accept = _ws_sha1(`${key}${_WS_ACCEPT_GUID}`.to_utf8()).to_base64();
        stream.write(
            `HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`,
        );
        _TestWsSocket {
            stream: stream,
            buf: raw.slice(end + 4, raw.length()),
            pos: 0,
        }
    }

    function _read_exact(self, n: int) -> uint8array throws baml.errors.Io {
        let out = uint8array.zeroes(n) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let filled = 0;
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
            let chunk = self.stream.read(if (want > 65536) { 65536 } else { want })
                ?? throw baml.errors.Io {
                    message: "unexpected EOF reading WebSocket frame",
                };
            let take = if (chunk.length() < want) {
                chunk.length()
            } else {
                want
            };
            let i = 0;
            while (i < take) {
                out[filled + i] = chunk[i];
                i += 1;
            }
            filled += take;
            if (chunk.length() > take) {
                self.buf = chunk.slice(take, chunk.length());
                self.pos = 0;
            }
        }
        out
    }

    function _read_header(self) -> _TestWsHeader throws baml.errors.Io {
        let hdr = self._read_exact(2);
        let len7 = hdr[1] & 0x7F;
        let payload_len = if (len7 < 126) {
            len7
        } else if (len7 == 126) {
            let ext = self._read_exact(2);
            (ext[0] << 8) | ext[1]
        } else {
            let ext = self._read_exact(8);
            let acc = 0;
            let i = 0;
            while (i < 8) {
                acc = (acc << 8) | ext[i];
                i += 1;
            }
            acc
        };
        let mask = if ((hdr[1] & 0x80) != 0) {
            self._read_exact(4)
        } else {
            null
        };
        _TestWsHeader {
            fin: (hdr[0] & 0x80) != 0,
            opcode: hdr[0] & 0x0F,
            payload_len: payload_len,
            mask: mask,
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

    /// Reads the next text frame, or returns `null` when closed.
    function next_text(self) -> string? throws baml.errors.Io {
        let fragments: uint8array[] = [];
        while (true) {
            let hdr = self._read_header();
            let payload = self._read_exact(hdr.payload_len);
            _ws_unmask(payload, hdr.mask);
            if (hdr.opcode == 0x8) {
                let close_body = uint8array.from_array([0x03, 0xE8]) catch (_) {
                    baml.errors.InvalidArgument => baml.sys.panic("unreachable"),
                };
                self._send_frame(0x8, close_body) catch (_) {
                    baml.errors.Io => {},
                };
                return null;
            }
            if (hdr.opcode == 0x9) {
                self._send_frame(0xA, payload);
                continue;
            }
            if (hdr.opcode == 0xA) {
                continue;
            }
            fragments.push(payload);
            if (hdr.fin) {
                return string.from_utf8(_ws_concat(fragments)) catch (e) {
                    baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
                };
            }
        }
    }

    function send_text(self, text: string) -> void throws baml.errors.Io {
        self._send_frame(0x1, text.to_utf8());
    }

    function send_json(self, value: baml.json.json) -> void throws baml.errors.Io {
        let text = baml.json.stringify(value) catch (e) {
            baml.json.SerializationError => baml.sys.panic(e.message),
        };
        self.send_text(text);
    }

    function close(self) -> void throws never {
        self.stream.close() catch (_) {
            baml.errors.Io => {},
        };
    }
}

function _ws_accept_with_retry(
    listener: baml.net.TcpListener,
    cancel: baml.spawn.CancelToken,
) -> baml.net.TcpStream? throws never {
    while (!cancel.is_cancelled()) {
        let attempt_cancel = baml.spawn.CancelToken.new();
        let combined = baml.spawn.CancelToken.any([cancel, attempt_cancel]);
        let accept_task = spawn with combined {
            listener.accept() catch (_) {
                baml.errors.Io => null,
            }
        };
        let timer = spawn with attempt_cancel {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(25n));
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

/// Reusable mock CDP WebSocket server for tests across `bombadil_browser`.
class _TestWsServer {
    url: string,
    listener: baml.net.TcpListener,
    cancel: baml.spawn.CancelToken,
    done: baml.sync.Channel<bool>,
    task: baml.future.Future<void, never>,

    function start(script: (_TestWsSocket) -> void throws never) -> _TestWsServer
        throws baml.errors.Io
    {
        let listener = baml.net.TcpListener.bind("127.0.0.1:0");
        let url = `ws://${listener.local_addr()}`;
        let cancel = baml.spawn.CancelToken.new();
        let done = baml.sync.Channel.bounded<bool>(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };

        let task = spawn with cancel {
            defer {
                done.try_send(true) catch (_) {
                    baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
                };
                done.close();
            }
            let stream = _ws_accept_with_retry(listener, cancel) ?? return;
            defer {
                stream.close() catch (_) {
                    baml.errors.Io => {},
                };
            }
            let socket = _TestWsSocket.handshake(stream) catch (_) {
                baml.errors.Io => return,
            };
            script(socket);
        };

        _TestWsServer {
            url: url,
            listener: listener,
            cancel: cancel,
            done: done,
            task: task,
        }
    }

    function stop(self) -> void throws never {
        self.listener.close() catch (_) {
            baml.errors.Io => {},
        };
        self.done.recv_timeout(baml.time.Duration.from_seconds(2n)) catch (_) {
            baml.errors.Timeout | baml.sync.ChannelClosed => false,
        };
        self.cancel.cancel();
        await self.task catch (_) {
            baml.panics.Cancelled => {},
        };
    }
}
