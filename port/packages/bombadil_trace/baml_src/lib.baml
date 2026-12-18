// Bombadil's binary trace format (`trace.bin`).
// Port of `lib/bombadil-trace/src/lib.rs`.
//
// Sub-namespaces:
// - `root.tag`             — wire record tags (`STATE`, `STATE_PAYLOAD`, `END`, `CHUNK`, `ERROR`, `OPTIONAL`)
// - `root.crc32`           — IEEE 802.3 CRC-32 matching `crc32fast`
// - `root.envelope`        — 16-byte trace envelope, `TraceDriver`, `write_envelope`, `trace_driver`
// - `root.record`          — 16-byte record header, `PayloadLocation`, `write_record`, `RecordReader`
// - `root.chunk`           — zstd chunk decoding and batched `ChunkWriter`
// - `root.reader`          — `State`, `StateReader`, `open_trace`, `read_payload_at`, `read_payload_from`
// - `root.writer`          — asynchronous `TraceFileWriter` backed by `baml.sync.Channel`
// - `root.roundtrip_tests` — property-based roundtrip and truncation tests via `hegel_test`

/// Error raised by trace reading, validation, and writing operations.
class TraceError {
    message: string,

    function new(message: string) -> Self throws never {
        TraceError { message: message }
    }

    function with_context(self, context: string) -> Self throws never {
        TraceError {
            message: `${context}: ${self.message}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Conventional trace filename, useful for fixtures. Readers accept any name.
const TRACE_FILE_NAME: string = "trace.bin";

/// How a writer's error starts when it repeats an earlier write failure, as
/// every call after one does.
const WRITER_FAILED_EARLIER: string = "trace writer failed earlier";

/// 8-byte file magic: `BMBDTRC\0`.
const MAGIC: uint8array = b"BMBDTRC".concat(
    uint8array.zeroes(1) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    },
);

const FORMAT_VERSION: int = 1;
const ENVELOPE_LEN: int = 16;
const RECORD_HEADER_LEN: int = 16;

/// Largest payload accepted (256 MiB), checked before writing and before
/// reading so a corrupted length is reported rather than trusted.
const RECORD_PAYLOAD_BYTES_MAX: int = 268435456; // 256 * 1024 * 1024

const U32_MAX: int = 4294967295; // 0xFFFFFFFF

// --- Root re-exports matching Rust `pub use` ---

type TraceDriver = root.envelope.TraceDriver;

type TraceDriverTerminal = root.envelope.TraceDriverTerminal;

type TraceDriverBrowser = root.envelope.TraceDriverBrowser;

type TraceDriverExternal = root.envelope.TraceDriverExternal;

type TraceDriverUnknown = root.envelope.TraceDriverUnknown;

type PayloadLocation = root.record.PayloadLocation;

type State<M> = root.reader.State<M>;

type StateReader<M> = root.reader.StateReader<M>;

type TraceFileWriter<M> = root.writer.TraceFileWriter<M>;

/// Re-export of `root.envelope.write_envelope`.
function write_envelope(writer: baml.io.Write, driver: TraceDriver) -> void throws baml.errors.Io {
    root.envelope.write_envelope(writer, driver);
}

/// Re-export of `root.envelope.trace_driver`.
function trace_driver(path: string) -> TraceDriver? throws TraceError {
    root.envelope.trace_driver(path)
}

/// Re-export of `root.record.write_record`.
function write_record(writer: baml.io.Write, tag: int, parts: uint8array[]) -> void
    throws baml.errors.Io
{
    root.record.write_record(writer, tag, parts);
}

/// Re-export of `root.reader.open_trace`.
function open_trace<M>(path: string) -> StateReader<M> throws TraceError {
    root.reader.open_trace<M>(path)
}

/// Re-export of `root.reader.read_payload_at`.
function read_payload_at(path: string, location: PayloadLocation) -> uint8array throws TraceError {
    root.reader.read_payload_at(path, location)
}

/// Re-export of `root.reader.read_payload_from`.
function read_payload_from(file: baml.fs.File, location: PayloadLocation) -> uint8array
    throws TraceError
{
    root.reader.read_payload_from(file, location)
}

/// A numbered sibling for a fuzz run: `run.bin` becomes `run-0.bin`.
function numbered_trace_path(base: string, run: int) -> string throws never {
    let trimmed = strip_trailing_slashes(base);
    let slash_idx = last_index_of_char(trimmed, "/");
    let filename = if let idx: int = slash_idx {
        trimmed.slice(idx + 1, trimmed.length())
    } else {
        trimmed
    };
    let dot_idx = last_index_of_char(filename, ".");
    let numbered_name = if (dot_idx != null && dot_idx > 0) {
        let stem = filename.slice(0, dot_idx);
        let ext = filename.slice(dot_idx + 1, filename.length());
        `${stem}-${run}.${ext}`
    } else {
        `${filename}-${run}`
    };
    if let idx: int = slash_idx {
        let parent = if (idx == 0) {
            "/"
        } else {
            trimmed.slice(0, idx)
        };
        baml.path.join([parent, numbered_name])
    } else {
        numbered_name
    }
}

function strip_trailing_slashes(path: string) -> string throws never {
    let end = path.length();
    while (end > 1 && path.at(end - 1) == "/") {
        end -= 1;
    }
    path.slice(0, end)
}

function last_index_of_char(s: string, ch: string) -> int? throws never {
    let i = s.length() - 1;
    while (i >= 0) {
        if (s.at(i) == ch) {
            return i;
        }
        i -= 1;
    }
    null
}

testset "lib" {
    // The exact bytes of a small trace, so a layout change can't slip in
    // without a format version bump. The CRCs match Rust's golden bytes
    // (computed with `gzip`).
    test "golden_bytes" {
        let buf = ByteBuffer.new();
        write_envelope(buf, TraceDriverTerminal {});
        write_record(buf, root.tag.STATE_WITH_PAYLOAD, [b"{}"]);
        write_record(buf, root.tag.STATE_PAYLOAD, [b"ab"]);
        write_record(buf, root.tag.END, []);

        let expected = uint8array.from_array([
            // Envelope: magic ("BMBDTRC\0"), version 1, driver 1, CRC.
            66,
            77,
            66,
            68,
            84,
            82,
            67,
            0,
            1,
            0,
            1,
            0,
            0x3A,
            0x15,
            0x2D,
            0xEE,
            // State with payload record: tag 3, reserved, length 2,
            // header CRC, payload CRC, "{}".
            3,
            0,
            0,
            0,
            2,
            0,
            0,
            0,
            0x01,
            0x10,
            0xA4,
            0x41,
            0x43,
            0xBF,
            0xA6,
            0xA3,
            123,
            125,
            // State payload record: tag 2, reserved, length 2,
            // header CRC, payload CRC, "ab".
            2,
            0,
            0,
            0,
            2,
            0,
            0,
            0,
            0x9F,
            0x10,
            0x0E,
            0x8D,
            0x6D,
            0x48,
            0x83,
            0x9E,
            97,
            98,
            // End record: tag 5, reserved, length 0,
            // header CRC, payload CRC (of no bytes).
            5,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0x0D,
            0xD1,
            0xC2,
            0x2D,
            0,
            0,
            0,
            0,
        ]);
        assert.equal(buf.to_bytes(), expected)
    }

    test "numbered_trace_path edge cases" {
        assert.equal(numbered_trace_path("run.bin", 0), "run-0.bin");
        assert.equal(numbered_trace_path("run", 3), "run-3");
        assert.equal(
            numbered_trace_path("/tmp/dir/run.custom", 2),
            "/tmp/dir/run-2.custom",
        );
        assert.equal(numbered_trace_path("/tmp/a.b.c", 5), "/tmp/a.b-5.c");
        assert.equal(numbered_trace_path("/tmp/.hidden", 1), "/tmp/.hidden-1");
        assert.equal(
            numbered_trace_path("/tmp/.hidden.bin", 1),
            "/tmp/.hidden-1.bin",
        )
    }

    test "little-endian integer roundtrip boundaries" {
        for (let v16 in [0, 1, 0x00FF, 0x0100, 0x1234, 0xFFFF]) {
            let enc = encode_u16_le(v16);
            assert.equal(enc.length(), 2);
            assert.equal(decode_u16_le(enc), v16);
        }
        for (let v32 in [0, 1, 0xFF, 0x12345678, 0x80000000, U32_MAX]) {
            let enc = encode_u32_le(v32);
            assert.equal(enc.length(), 4);
            assert.equal(decode_u32_le(enc), v32);
        }
        assert.is_true(true)
    }

    test "ByteBuffer multi-chunk caching and clear" {
        let buf = ByteBuffer.new();
        assert.is_true(buf.is_empty());
        assert.equal(buf.to_bytes(), b"");
        buf.write_some(b"ab");
        buf.write_some(b"");
        buf.write_some(b"cde");
        buf.write_some(b"f");
        assert.equal(buf.len(), 6);
        assert.equal(buf.to_bytes(), b"abcdef");
        // Second call uses cached flat buffer.
        assert.equal(buf.to_bytes(), b"abcdef");
        buf.clear();
        assert.is_true(buf.is_empty());
        assert.equal(buf.len(), 0);
        assert.equal(buf.to_bytes(), b"")
    }

    test "BytesReader cursor positioning and EOF semantics" {
        let r = BytesReader.new(b"hello");
        assert.equal(r.length(), 5);
        assert.equal(r.position(), 0);
        assert.is_true(!r.is_eof());
        assert.equal(r.read(0), b"");
        assert.equal(r.read(2), b"he");
        assert.equal(r.position(), 2);
        assert.equal(r.read(10), b"llo");
        assert.is_true(r.is_eof());
        assert.equal(r.read(1), null);
        r.set_position(1);
        assert.equal(r.read(3), b"ell")
    }

    test "BufferedWriter buffers small writes and passes large writes through" {
        let sink = ByteBuffer.new();
        let bw = BufferedWriter.new(sink, capacity = 8);
        bw.write_some(b"abc");
        assert.equal(sink.len(), 0);
        bw.write_some(b"def");
        assert.equal(sink.len(), 0);
        // Exceeds capacity 8 -> flushes previous 6, then writes 4 into buffer.
        bw.write_some(b"ghij");
        assert.equal(sink.to_bytes(), b"abcdef");
        // Large write (>= capacity) flushes buffered 4 then writes 10 directly.
        bw.write_some(b"0123456789");
        assert.equal(sink.to_bytes(), b"abcdefghij0123456789");
        bw.flush();
        assert.equal(sink.to_bytes(), b"abcdefghij0123456789")
    }
}
