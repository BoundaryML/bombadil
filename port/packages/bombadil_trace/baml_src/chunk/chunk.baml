// Zstd chunk encoding/decoding and batched `ChunkWriter`.
// Port of `lib/bombadil-trace/src/chunk.rs`.

const TARGET_BYTES: int = 1048576; // 1024 * 1024
const STATES_MAX: int = 32;
const FLUSH_INTERVAL: baml.time.Duration = baml.time.Duration.from_milliseconds(100);
const ZERO_DURATION: baml.time.Duration = baml.time.Duration.from_nanoseconds(0);

/// Decodes a `tag::CHUNK` record payload: 4-byte little-endian uncompressed
/// length followed by a zstd frame.
function decode(payload: uint8array) -> uint8array throws root.TraceError {
    if (payload.length() < 4) {
        throw root.TraceError.new("compressed chunk has no decoded length");
    }
    let length = root.decode_u32_le(payload, offset = 0);
    if (length == 0 || length > root.RECORD_PAYLOAD_BYTES_MAX) {
        throw root.TraceError.new("compressed chunk decoded length out of range");
    }
    let compressed = payload.slice(4, payload.length());
    let decoded = zstd_codec.decompress_with_limit(compressed, length) catch (e) {
        let err: zstd_codec.ZstdError => {
            throw root.TraceError.new(err.message).with_context("invalid compressed chunk");
        },
    };
    if (decoded.length() != length) {
        throw root.TraceError.new("compressed chunk decoded length mismatch");
    }
    decoded
}

class RecvValue<T> {
    value: T,
}

class RecvEmpty {}

class RecvClosed {}

type TryRecvResult<T> = RecvValue<T> | RecvEmpty | RecvClosed;

/// Batches trace state records into zstd-compressed `tag::CHUNK` records,
/// flushing on state count, byte size, deadline, or channel idle.
class ChunkWriter<T> {
    writer: baml.io.Write,
    receiver: baml.sync.Channel<T>,
    compressor: zstd_codec.Compressor,
    buffer: root.ByteBuffer,
    states: int,
    started: baml.time.Instant?,

    /// Creates a new `ChunkWriter` compressing with `zstd_codec.DEFAULT_LEVEL`.
    function new(writer: baml.io.Write, receiver: baml.sync.Channel<T>) -> Self
        throws baml.errors.Io
    {
        let compressor = zstd_codec.Compressor.new(zstd_codec.DEFAULT_LEVEL) catch (e) {
            let err: zstd_codec.ZstdError => throw baml.errors.Io {
                message: err.message,
            },
        };
        ChunkWriter {
            writer: writer,
            receiver: receiver,
            compressor: compressor,
            buffer: root.ByteBuffer.new(),
            states: 0,
            started: null,
        }
    }

    function remaining(self, now: baml.time.Instant) -> baml.time.Duration? throws never {
        let started = self.started ?? return null;
        let elapsed = now - started;
        if (elapsed.to_nanoseconds() <= 0n) {
            return FLUSH_INTERVAL;
        }
        let rem = FLUSH_INTERVAL - elapsed;
        if (rem.to_nanoseconds() <= 0n) {
            ZERO_DURATION
        } else {
            rem
        }
    }

    function try_recv_nonblocking(self) -> TryRecvResult<T> throws never {
        let item = self.receiver.try_recv() catch (e) {
            baml.sync.ChannelEmpty => return RecvEmpty {},
            baml.sync.ChannelClosed => return RecvClosed {},
        };
        RecvValue { value: item }
    }

    function blocking_recv(self) -> T? throws never {
        self.receiver.recv() catch (e) {
            baml.sync.ChannelClosed => null,
        }
    }

    /// Receives the next message from `self.receiver`, flushing buffered states
    /// whenever the channel is idle or the batch deadline expires.
    function recv(self) -> T? throws baml.errors.Io {
        match (self.try_recv_nonblocking()) {
            let v: RecvValue<T> => return v.value,
            RecvClosed => return null,
            RecvEmpty => {},
        }
        let rem = self.remaining(baml.time.Instant.now());
        if (rem == null) {
            self.flush();
            return self.blocking_recv();
        }
        self.receiver.recv_timeout(rem) catch (e) {
            baml.sync.ChannelClosed => null,
            baml.errors.Timeout => {
                self.flush();
                self.blocking_recv()
            },
        }
    }

    /// Buffers a state (with optional payload), flushing when limits or deadline
    /// are reached, or writing uncompressed directly if the state alone exceeds
    /// `RECORD_PAYLOAD_BYTES_MAX`.
    function write_state(
        self,
        metadata: uint8array,
        payload: uint8array?,
        now: baml.time.Instant,
    ) -> void throws baml.errors.Io {
        let payload_len = if let p: uint8array = payload {
            root.RECORD_HEADER_LEN + p.length()
        } else {
            0
        };
        let length = root.RECORD_HEADER_LEN + metadata.length() + payload_len;
        if (self.buffer.len() + length > root.RECORD_PAYLOAD_BYTES_MAX) {
            self.flush();
        }
        let state_tag = if (payload != null) {
            root.tag.STATE_WITH_PAYLOAD
        } else {
            root.tag.STATE
        };
        if (length > root.RECORD_PAYLOAD_BYTES_MAX) {
            root.record.write_record(self.writer, state_tag, [metadata]);
            if let p: uint8array = payload {
                root.record.write_record(self.writer, root.tag.STATE_PAYLOAD, [p]);
            }
            self.writer.flush();
            return;
        }
        if (self.started == null) {
            self.started = now;
        }
        root.record.write_record(self.buffer, state_tag, [metadata]);
        if let p: uint8array = payload {
            root.record.write_record(self.buffer, root.tag.STATE_PAYLOAD, [p]);
        }
        self.states += 1;
        let rem = self.remaining(now);
        if (
            self.states >= STATES_MAX
                || self.buffer.len() >= TARGET_BYTES
                || (rem != null && rem.to_nanoseconds() <= 0n)
        ) {
            self.flush();
        }
    }

    /// Compresses and writes buffered records as a `tag::CHUNK` (or raw if
    /// compressed + 4 exceeds `RECORD_PAYLOAD_BYTES_MAX`), then flushes `writer`.
    function flush(self) -> void throws baml.errors.Io {
        if (self.buffer.is_empty()) {
            self.writer.flush();
            return;
        }
        let raw = self.buffer.to_bytes();
        let compressed = self.compressor.compress(raw) catch (e) {
            let err: zstd_codec.ZstdError => throw baml.errors.Io {
                message: err.message,
            },
        };
        if (compressed.length() + 4 <= root.RECORD_PAYLOAD_BYTES_MAX) {
            let len_bytes = root.encode_u32_le(raw.length());
            root.record.write_record(self.writer, root.tag.CHUNK, [len_bytes, compressed]);
        } else {
            self.writer.write(raw);
        }
        self.buffer.clear();
        self.states = 0;
        self.started = null;
        self.writer.flush();
    }

    /// Flushes buffered states and writes a `tag::ERROR` record.
    function write_error(self, error: uint8array) -> void throws baml.errors.Io {
        self.flush();
        root.record.write_record(self.writer, root.tag.ERROR, [error]);
    }

    /// Flushes buffered states, writes the `tag::END` record, and flushes `writer`.
    function finish(self) -> void throws baml.errors.Io {
        self.flush();
        root.record.write_record(self.writer, root.tag.END, []);
        self.writer.flush();
    }
}

// --- Tests ---

function make_chunk_payload(n: int) -> uint8array throws never {
    if (n != 33) {
        let le = root.encode_u32_le(n);
        let parts: uint8array[] = [];
        let i = 0;
        while (i < 257) {
            parts.push(le);
            i += 1;
        }
        return root.concat_bytes(parts);
    }
    let total = 2 * TARGET_BYTES + 17;
    let out = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let bits = 0x9E3779B1;
    let i = 0;
    while (i < total) {
        bits = (bits ^ ((bits << 13) & 0xFFFFFFFF)) & 0xFFFFFFFF;
        bits = (bits ^ (bits >> 17)) & 0xFFFFFFFF;
        bits = (bits ^ ((bits << 5) & 0xFFFFFFFF)) & 0xFFFFFFFF;
        out[i] = bits & 0xFF;
        i += 1;
    }
    out
}

function encode_chunk_case(bytes: uint8array, declared_length: int) -> uint8array
    throws zstd_codec.ZstdError
{
    let compressed = zstd_codec.compress(bytes, zstd_codec.DEFAULT_LEVEL);
    root.encode_u32_le(declared_length).concat(compressed)
}

function make_int_range(count: int) -> int[] throws never {
    let out: int[] = [];
    let i = 0;
    while (i < count) {
        out.push(i);
        i += 1;
    }
    out
}

testset "chunk" {
    test "flushes_at_the_state_limit" {
        let buf = root.ByteBuffer.new();
        root.envelope.write_envelope(buf, root.envelope.TraceDriverTerminal {});
        let ch: baml.sync.Channel<int> = baml.sync.Channel.unbounded();
        let writer = ChunkWriter.new(buf, ch);
        let now = baml.time.Instant.now();
        let index = 0;
        while (index < 2 * STATES_MAX + 1) {
            writer.write_state(`${index}`.to_utf8(), null, now);
            let reader = root.reader.StateReader.new<int>(root.BytesReader.new(buf.to_bytes()));
            let read = reader.collect_states();
            assert.is_true(!reader.finished());
            let visible = (index + 1) / STATES_MAX * STATES_MAX;
            assert.equal(read.map((s) -> { s.metadata }), make_int_range(visible));
            index += 1;
        }
        assert.is_true(true)
    }

    test "flushes_at_the_byte_limit" {
        hegel_test.hegel<baml.errors.InvalidArgument | baml.errors.Io | root.TraceError>(
            (tc) -> {
                let overhead = 2 * root.RECORD_HEADER_LEN + 1;
                let first_length = tc.draw(hegel_test.integers(0, TARGET_BYTES - 2 * overhead - 1));
                let byte_val = tc.draw(hegel_test.integers(0, 255));
                let first = root.repeat_byte(byte_val, first_length);
                let now = baml.time.Instant.now();
                for (let total in [TARGET_BYTES - 1, TARGET_BYTES, TARGET_BYTES + 1]) {
                    let second =
                        root.repeat_byte(byte_val ^ 0xFF, total - 2 * overhead - first_length);
                    let buf = root.ByteBuffer.new();
                    root.envelope.write_envelope(buf, root.envelope.TraceDriverTerminal {});
                    let ch: baml.sync.Channel<int> = baml.sync.Channel.unbounded();
                    let writer = ChunkWriter.new(buf, ch);
                    writer.write_state(b"0", first, now);
                    assert.equal(buf.len(), root.ENVELOPE_LEN);
                    writer.write_state(b"1", second, now);
                    let read = root.reader.StateReader.new<int>(
                        root.BytesReader.new(buf.to_bytes()),
                    )
                    .collect_states();
                    let expected_len = if (total < TARGET_BYTES) { 0 } else { 2 };
                    assert.equal(read.length(), expected_len);
                    if (read.length() == 2) {
                        assert.equal(read[0].metadata, 0);
                        assert.equal(read[0].payload, first);
                        assert.equal(read[1].metadata, 1);
                        assert.equal(read[1].payload, second);
                    }
                    writer.write_state(b"2", null, now);
                    let read2 = root.reader.StateReader.new<int>(
                        root.BytesReader.new(buf.to_bytes()),
                    )
                    .collect_states();
                    let visible = if (total < TARGET_BYTES) { 3 } else { 2 };
                    assert.equal(read2.map((s) -> { s.metadata }), make_int_range(visible));
                }
            },
            cases = 10,
        );
        assert.is_true(true)
    }

    test "flushes_at_the_deadline_without_postponing_it" {
        let buf = root.ByteBuffer.new();
        root.envelope.write_envelope(buf, root.envelope.TraceDriverTerminal {});
        let ch: baml.sync.Channel<int> = baml.sync.Channel.unbounded();
        let writer = ChunkWriter.new(buf, ch);
        let now = baml.time.Instant.now();
        let one_ns = baml.time.Duration.from_nanoseconds(1);
        let batch = 0;
        while (batch < 2) {
            let start = now + FLUSH_INTERVAL * batch;
            let offsets = [ZERO_DURATION, FLUSH_INTERVAL - one_ns, FLUSH_INTERVAL];
            let offset = 0;
            while (offset < offsets.length()) {
                let index = batch * 3 + offset;
                writer.write_state(`${index}`.to_utf8(), null, start + offsets[offset]);
                let read = root.reader.StateReader.new<int>(root.BytesReader.new(buf.to_bytes()))
                    .collect_states();
                let visible = batch * 3 + if (offset == 2) { 3 } else { 0 };
                assert.equal(read.map((s) -> { s.metadata }), make_int_range(visible));
                offset += 1;
            }
            batch += 1;
        }
        assert.is_true(true)
    }

    test "chunks_support_independent_payload_reads" {
        let directory = baml.fs.make_temp_dir("bombadil-chunk-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = root.writer.TraceFileWriter.create<int>(
            path,
            root.envelope.TraceDriverBrowser {},
            false,
        );
        let n = 0;
        while (n < 70) {
            writer.write_state(n, make_chunk_payload(n));
            n += 1;
        }
        writer.finish();

        let reader = root.reader.open_trace<int>(path).without_payloads();
        let read = reader.collect_states();
        reader.close();
        assert.equal(read.length(), 70);
        let first = read[0].payload_location ?? baml.sys.panic("expected first location");
        let last = read[69].payload_location ?? baml.sys.panic("expected last location");
        let first_chunk = first.chunk ?? baml.sys.panic("expected chunk offset");
        let last_chunk = last.chunk ?? baml.sys.panic("expected last chunk offset");
        assert.is_true(last_chunk > first_chunk);

        let file = baml.fs.open(path, "r");
        defer {
            file.close() catch (e) {
                baml.errors.Io => null,
            };
        }
        assert.equal(root.record.read_full(file, 7).length(), 7);
        let idx = read.length() - 1;
        while (idx >= 0) {
            let state = read[idx];
            let loc = state.payload_location ?? baml.sys.panic("expected payload_location");
            assert.equal(
                root.reader.read_payload_from(file, loc),
                make_chunk_payload(state.metadata),
            );
            idx -= 1;
        }
        assert.equal(file.seek_from("current", 0), 7);

        let bytes = root.read_file_bytes(path);
        let flip_idx = first_chunk + root.RECORD_HEADER_LEN + 5;
        bytes[flip_idx] = bytes[flip_idx] ^ 1;
        baml.fs.write_bytes(path, bytes);

        let corrupt_reader = root.reader.open_trace<int>(path);
        defer {
            corrupt_reader.close();
        }
        let first_failed = {
            corrupt_reader.next_state();
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(first_failed);
        assert.equal(
            root.reader.read_payload_at(path, last),
            make_chunk_payload(69),
        )
    }

    test "rejects_invalid_chunks_even_with_valid_outer_checksums" {
        let state_buf = root.ByteBuffer.new();
        root.record.write_record(state_buf, root.tag.STATE, [b"{}"]);
        let state = state_buf.to_bytes();

        let nested_buf = root.ByteBuffer.new();
        root.record.write_record(nested_buf, root.tag.CHUNK, [b"anything"]);
        let nested = nested_buf.to_bytes();

        let end_buf = root.ByteBuffer.new();
        root.record.write_record(end_buf, root.tag.END, []);
        let end_bytes = end_buf.to_bytes();

        let corrupt = state.slice(0, state.length());
        corrupt[corrupt.length() - 1] = corrupt[corrupt.length() - 1] ^ 1;

        let bad_zstd = root.encode_u32_le(1).concat(b"not zstd");
        let cases: uint8array[] = [
            b"",
            bad_zstd,
            encode_chunk_case(state, 0),
            encode_chunk_case(state, root.U32_MAX),
            encode_chunk_case(state, state.length() + 1),
            encode_chunk_case(state, state.length() - 1),
            encode_chunk_case(state.slice(0, 3), 3),
            encode_chunk_case(state.slice(0, state.length() - 1), state.length() - 1),
            encode_chunk_case(nested, nested.length()),
            encode_chunk_case(end_bytes, end_bytes.length()),
            encode_chunk_case(corrupt, corrupt.length()),
        ];
        for (let payload in cases) {
            let file_buf = root.ByteBuffer.new();
            root.envelope.write_envelope(file_buf, root.envelope.TraceDriverTerminal {});
            root.record.write_record(file_buf, root.tag.CHUNK, [payload]);
            root.record.write_record(file_buf, root.tag.END, []);
            let reader = root.reader.StateReader.new<baml.json.json>(
                root.BytesReader.new(file_buf.to_bytes()),
            );
            let failed = {
                reader.collect_states();
                false
            } catch (e) {
                root.TraceError => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }

    test "decode_validates_length_and_frame_integrity" {
        let sample = b"hello compressed world";
        let valid = encode_chunk_case(sample, sample.length());
        assert.equal(decode(valid), sample);

        let too_short = {
            decode(b"123");
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(too_short, "no decoded length");

        let zero_len = {
            decode(encode_chunk_case(sample, 0));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(zero_len, "decoded length out of range");

        let bad_frame = {
            decode(root.encode_u32_le(10).concat(b"garbage"));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(bad_frame, "invalid compressed chunk");

        let mismatch = {
            decode(encode_chunk_case(sample, sample.length() + 5));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(mismatch, "decoded length mismatch")
    }

    test "recv_flushes_on_idle_and_returns_null_on_close" {
        let buf = root.ByteBuffer.new();
        root.envelope.write_envelope(buf, root.envelope.TraceDriverTerminal {});
        let ch: baml.sync.Channel<int> = baml.sync.Channel.bounded(4);
        let writer = ChunkWriter.new(buf, ch);

        ch.send(10);
        ch.send(20);
        assert.equal(writer.recv(), 10);
        assert.equal(writer.recv(), 20);

        writer.write_state(b"7", null, baml.time.Instant.now());
        ch.close();
        assert.equal(writer.recv(), null);
        writer.flush();
        let read =
            root.reader.StateReader.new<int>(root.BytesReader.new(buf.to_bytes())).collect_states();
        assert.equal(read.map((s) -> { s.metadata }), [7])
    }

    test "write_error_flushes_buffered_states_before_error_record" {
        let buf = root.ByteBuffer.new();
        root.envelope.write_envelope(buf, root.envelope.TraceDriverTerminal {});
        let ch: baml.sync.Channel<int> = baml.sync.Channel.unbounded();
        let writer = ChunkWriter.new(buf, ch);
        let now = baml.time.Instant.now();

        writer.write_state(b"1", null, now);
        writer.write_error(`"boom"`.to_utf8());
        writer.finish();

        let reader = root.reader.StateReader.new<int>(root.BytesReader.new(buf.to_bytes()));
        let states = reader.collect_states();
        assert.equal(states.map((s) -> { s.metadata }), [1]);
        assert.is_true(reader.finished());
        assert.equal(reader.error<string>(), "boom")
    }
}
