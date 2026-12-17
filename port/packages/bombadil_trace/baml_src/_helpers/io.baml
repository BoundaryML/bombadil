// Internal byte, I/O, and warning-log helpers shared across `bombadil_trace`.
// Lives in `_helpers/` so its symbols belong to the `root` namespace.

const BUFFERED_WRITER_CAPACITY: int = 8192;

/// Concatenates `parts` into a single `uint8array` using pairwise merging to
/// avoid quadratic copying when assembling many chunks.
function concat_bytes(parts: uint8array[]) -> uint8array throws never {
    let current = parts.filter((p) -> { p.length() > 0 });
    if (current.length() == 0) {
        return b"";
    }
    while (current.length() > 1) {
        let next: uint8array[] = [];
        let i = 0;
        while (i < current.length()) {
            if (i + 1 < current.length()) {
                next.push(current[i].concat(current[i + 1]));
            } else {
                next.push(current[i]);
            }
            i += 2;
        }
        current = next;
    }
    current[0]
}

/// Encodes an unsigned 16-bit integer as 2 little-endian bytes.
function encode_u16_le(v: int) -> uint8array throws never {
    let buf = uint8array.zeroes(2) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    buf[0] = v & 0xFF;
    buf[1] = (v >> 8) & 0xFF;
    buf
}

/// Encodes an unsigned 32-bit integer as 4 little-endian bytes.
function encode_u32_le(v: int) -> uint8array throws never {
    let buf = uint8array.zeroes(4) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    buf[0] = v & 0xFF;
    buf[1] = (v >> 8) & 0xFF;
    buf[2] = (v >> 16) & 0xFF;
    buf[3] = (v >> 24) & 0xFF;
    buf
}

/// Decodes a little-endian unsigned 16-bit integer from `bytes` at `offset`.
function decode_u16_le(bytes: uint8array, offset: int = 0) -> int throws never {
    bytes[offset] | (bytes[offset + 1] << 8)
}

/// Decodes a little-endian unsigned 32-bit integer from `bytes` at `offset`.
function decode_u32_le(bytes: uint8array, offset: int = 0) -> int throws never {
    bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24)
}

/// Creates a `uint8array` of `count` copies of `byte_val`.
function repeat_byte(byte_val: int, count: int) -> uint8array throws never {
    if (count <= 0) {
        return b"";
    }
    let masked = byte_val & 0xFF;
    if (masked == 0) {
        return uint8array.zeroes(count) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
    }
    // Build via doubling so large repeated buffers stay O(log N) native copies.
    let unit = uint8array.zeroes(1) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    unit[0] = masked;
    let parts: uint8array[] = [];
    let remaining = count;
    let chunk = unit;
    while (remaining > 0) {
        if ((remaining & 1) != 0) {
            parts.push(chunk);
        }
        remaining = remaining >> 1;
        if (remaining > 0) {
            chunk = chunk.concat(chunk);
        }
    }
    concat_bytes(parts)
}

/// Growable in-memory byte sink implementing `baml.io.Write`.
class ByteBuffer {
    chunks: uint8array[],
    total_len: int,

    /// Creates an empty byte buffer.
    function new() -> Self throws never {
        ByteBuffer {
            chunks: [],
            total_len: 0,
        }
    }

    /// Returns the number of buffered bytes.
    function len(self) -> int throws never {
        self.total_len
    }

    /// Returns true if no bytes are buffered.
    function is_empty(self) -> bool throws never {
        self.total_len == 0
    }

    /// Flattens and returns the buffered bytes (caching the flat slice).
    function to_bytes(self) -> uint8array throws never {
        if (self.total_len == 0) {
            return b"";
        }
        if (self.chunks.length() == 1) {
            return self.chunks[0];
        }
        let flat = concat_bytes(self.chunks);
        self.chunks = [flat];
        flat
    }

    /// Discards all buffered bytes.
    function clear(self) -> void throws never {
        self.chunks = [];
        self.total_len = 0;
    }

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int throws never {
            let n = data.length();
            if (n > 0) {
                self.chunks.push(data);
                self.total_len += n;
            }
            n
        }

        function flush(self) -> null throws never {
            null
        }
    }
}

/// In-memory cursor implementing `baml.io.Read` over a `uint8array`.
class BytesReader {
    data: uint8array,
    pos: int,

    /// Creates a reader positioned at byte 0 of `data`.
    function new(data: uint8array) -> Self throws never {
        BytesReader { data: data, pos: 0 }
    }

    /// Current byte offset within the underlying buffer.
    function position(self) -> int throws never {
        self.pos
    }

    /// Moves the cursor to `pos`.
    function set_position(self, pos: int) -> void throws never {
        self.pos = pos;
    }

    /// Total length of the underlying buffer in bytes.
    function length(self) -> int throws never {
        self.data.length()
    }

    /// Whether the cursor has reached the end of the buffer.
    function is_eof(self) -> bool throws never {
        self.pos >= self.data.length()
    }

    implements baml.io.Read {
        function read(self, limit: int) -> uint8array? throws never {
            if (limit <= 0) {
                return b"";
            }
            let total = self.data.length();
            if (self.pos >= total) {
                return null;
            }
            let end = self.pos + limit;
            if (end > total) {
                end = total;
            }
            let slice = self.data.slice(self.pos, end);
            self.pos = end;
            slice
        }
    }
}

/// Buffered wrapper around any `baml.io.Write` (mirrors Rust's `BufWriter`).
class BufferedWriter {
    inner: baml.io.Write,
    buf: ByteBuffer,
    capacity: int,

    function new(inner: baml.io.Write, capacity: int = BUFFERED_WRITER_CAPACITY) -> Self
        throws never
    {
        BufferedWriter {
            inner: inner,
            buf: ByteBuffer.new(),
            capacity: capacity,
        }
    }

    function flush_buf(self) -> void throws baml.errors.Io {
        if (!self.buf.is_empty()) {
            let bytes = self.buf.to_bytes();
            self.buf.clear();
            self.inner.write(bytes);
        }
    }

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int throws baml.errors.Io {
            let n = data.length();
            if (n == 0) {
                return 0;
            }
            if (self.buf.len() + n > self.capacity) {
                self.flush_buf();
            }
            if (n >= self.capacity) {
                self.inner.write(data);
                return n;
            }
            self.buf.write_some(data)
        }

        function flush(self) -> null throws baml.errors.Io {
            self.flush_buf();
            self.inner.flush();
            null
        }
    }
}

// --- I/O error classification helpers ---

function is_not_found_io(err: baml.errors.Io) -> bool throws never {
    let lower = err.message.to_lower_case();
    lower.includes("no such file or directory")
        || lower.includes("os error 2)")
        || lower.includes("cannot find the file")
}

function is_interrupted_io(err: baml.errors.Io) -> bool throws never {
    let lower = err.message.to_lower_case();
    lower.includes("interrupted") || lower.includes("os error 4)")
}

function is_storage_full_io(err: baml.errors.Io) -> bool throws never {
    let lower = err.message.to_lower_case();
    lower.includes("no space left on device")
        || lower.includes("disk quota exceeded")
        || lower.includes("disk full")
        || lower.includes("storagefull")
        || lower.includes("quotaexceeded")
        || lower.includes("os error 28)")
        || lower.includes("os error 122)")
        || lower.includes("os error 69)")
}

/// Reads the entire contents of `path` as raw bytes.
function read_file_bytes(path: string) -> uint8array throws baml.errors.Io {
    let file = baml.fs.open(path, "r") catch (e) {
        baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
    };
    defer {
        file.close() catch (e) {
            baml.errors.Io => null,
        };
    }
    file.bytes()
}

/// Returns the sorted filenames inside `directory`.
function list_dir_names(directory: string) -> string[] throws baml.errors.Io {
    let names = baml.fs.read_dir(directory).map((e) -> { e.name });
    names.sort_by_key((n) -> { n })
}

// --- Warning & error log capture (opt-in for tests, matching Rust's `test_log`) ---

class WarningSink {
    recording: bool,
    active_captures: int,
    messages: string[],
}

const WARNING_SINK: WarningSink = WarningSink {
    recording: false,
    active_captures: 0,
    messages: [],
};

/// Opts into recording warnings/errors into `WARNING_SINK` for tests.
/// Uses a reference count so concurrent tests never prematurely disable each
/// other; pair with `defer { end_warning_capture(); }`.
function begin_warning_capture() -> void throws never {
    baml.sync.atomic(WARNING_SINK, () -> void {
        WARNING_SINK.active_captures += 1;
        WARNING_SINK.recording = true;
    });
}

/// Releases one capture scope started by `begin_warning_capture()`, clearing
/// buffered messages and disabling recording once the last scope exits.
function end_warning_capture() -> void throws never {
    baml.sync.atomic(WARNING_SINK, () -> void {
        if (WARNING_SINK.active_captures > 0) {
            WARNING_SINK.active_captures -= 1;
        }
        if (WARNING_SINK.active_captures == 0) {
            WARNING_SINK.recording = false;
            WARNING_SINK.messages = [];
        }
    });
}

function record_warning(message: string) -> void throws never {
    baml.sync.atomic(WARNING_SINK, () -> void {
        if (WARNING_SINK.recording) {
            WARNING_SINK.messages.push(message);
        }
    });
}

function warn(message: string) -> void throws never {
    log.warn(message);
    record_warning(message);
}

function log_error(message: string) -> void throws never {
    log.error(message);
    record_warning(message);
}

/// Returns true if a warning or error containing `substring` has been logged
/// while warning capture is enabled.
function warned(substring: string) -> bool throws never {
    baml.sync.atomic(WARNING_SINK, () -> bool {
        WARNING_SINK.messages.some((m) -> { m.includes(substring) })
    })
}
