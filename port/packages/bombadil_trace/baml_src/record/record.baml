// Binary record framing, header/payload CRC-32 validation, and streaming `RecordReader`.
// Port of `lib/bombadil-trace/src/record.rs`.

/// How many bytes of a payload `RecordHeader.read_payload` reads at a time.
const PAYLOAD_READ_CHUNK: int = 65536; // 64 * 1024

/// Fails if a payload of `length` bytes can't be written to a trace.
function check_payload_length(length: int) -> void throws baml.errors.Io {
    if (length < 0 || length > root.RECORD_PAYLOAD_BYTES_MAX) {
        throw baml.errors.Io {
            message: `trace record too large (${length} bytes, at most ${root.RECORD_PAYLOAD_BYTES_MAX})`,
        };
    }
}

/// Writes one record whose payload is `parts`, concatenated, so a large
/// part can be passed through without first being copied into a buffer.
function write_record(writer: baml.io.Write, tag: int, parts: uint8array[]) -> void
    throws baml.errors.Io
{
    let payload_length = parts.reduce((acc, part) -> { acc + part.length() }, 0);
    check_payload_length(payload_length);
    let payload_crc = root.crc32.Hasher.new();
    for (let part in parts) {
        payload_crc.update(part);
    }
    let header = RecordHeader.new(tag, payload_length, payload_crc.finalize());
    writer.write(header.to_bytes());
    for (let part in parts) {
        if (part.length() > 0) {
            writer.write(part);
        }
    }
}

/// Reads up to `count` bytes from `reader`, looping until `count` bytes are
/// read or EOF is reached (retrying interrupted reads).
function read_full(reader: baml.io.Read, count: int) -> uint8array throws baml.errors.Io {
    if (count <= 0) {
        return b"";
    }
    let chunks: uint8array[] = [];
    let filled = 0;
    while (filled < count) {
        let wanted = count - filled;
        let maybe_chunk = reader.read(wanted) catch (e) {
            let io: baml.errors.Io => {
                if (root.is_interrupted_io(io)) {
                    b""
                } else {
                    throw io;
                }
            },
        };
        let chunk = maybe_chunk ?? break;
        if (chunk.length() > 0) {
            chunks.push(chunk);
            filled += chunk.length();
        }
    }
    root.concat_bytes(chunks)
}

/// Outcome of reading a record's payload via `RecordHeader.read_payload`.
class PayloadTruncated {}

class PayloadSkipped {}

class PayloadKept {
    bytes: uint8array,
}

type PayloadReadResult = PayloadTruncated | PayloadSkipped | PayloadKept;

/// A record's 16-byte header, as laid out in the file.
class RecordHeader {
    tag: int,
    /// Padding made explicit; written as 0 and rejected otherwise.
    reserved: int,
    length: int,
    header_crc: int,
    payload_crc: int,

    /// Constructs a new header with `reserved = 0` and computed `header_crc`.
    function new(tag: int, length: int, payload_crc: int) -> Self throws never {
        let header = RecordHeader {
            tag: tag & 0xFFFF,
            reserved: 0,
            length: length,
            header_crc: 0,
            payload_crc: payload_crc & 0xFFFFFFFF,
        };
        header.header_crc = header.compute_header_crc();
        header
    }

    function zeroed() -> Self throws never {
        RecordHeader {
            tag: 0,
            reserved: 0,
            length: 0,
            header_crc: 0,
            payload_crc: 0,
        }
    }

    /// Serializes the header into its 16-byte little-endian wire layout.
    function to_bytes(self) -> uint8array throws never {
        root.concat_bytes([
            root.encode_u16_le(self.tag),
            root.encode_u16_le(self.reserved),
            root.encode_u32_le(self.length),
            root.encode_u32_le(self.header_crc),
            root.encode_u32_le(self.payload_crc),
        ])
    }

    /// Decodes a 16-byte buffer into a `RecordHeader`, or `null` if the length differs.
    function from_bytes(bytes: uint8array) -> RecordHeader? throws never {
        if (bytes.length() != root.RECORD_HEADER_LEN) {
            return null;
        }
        RecordHeader {
            tag: root.decode_u16_le(bytes, offset = 0),
            reserved: root.decode_u16_le(bytes, offset = 2),
            length: root.decode_u32_le(bytes, offset = 4),
            header_crc: root.decode_u32_le(bytes, offset = 8),
            payload_crc: root.decode_u32_le(bytes, offset = 12),
        }
    }

    /// Reads a header, unchecked, returning `(header, bytes_read)`.
    function read(reader: baml.io.Read) -> (RecordHeader, int) throws baml.errors.Io {
        let bytes = read_full(reader, root.RECORD_HEADER_LEN);
        let n = bytes.length();
        if let header: RecordHeader = RecordHeader.from_bytes(bytes) {
            (header, n)
        } else {
            (RecordHeader.zeroed(), n)
        }
    }

    /// The CRC-32 of the first 8 bytes (tag, reserved, length).
    function compute_header_crc(self) -> int throws never {
        let prefix = root.concat_bytes([
            root.encode_u16_le(self.tag),
            root.encode_u16_le(self.reserved),
            root.encode_u32_le(self.length),
        ]);
        root.crc32.hash(prefix)
    }

    /// Whether the header's checksum matches.
    function checksum_matches(self) -> bool throws never {
        self.compute_header_crc() == self.header_crc
    }

    /// Fails unless the checksum matches and the fields are valid.
    function check(self) -> void throws root.TraceError {
        if (!self.checksum_matches()) {
            throw root.TraceError.new("corrupt record header (checksum mismatch)");
        }
        // The checksum matches, so the field was set on purpose, for a
        // use this reader doesn't know: refuse rather than ignore it.
        if (self.reserved != 0) {
            throw root.TraceError.new("unsupported record header (reserved field set)");
        }
        if (self.length > root.RECORD_PAYLOAD_BYTES_MAX) {
            throw root.TraceError.new("corrupt record (length out of range)");
        }
    }

    /// Sets the reserved field, keeping the checksum matching (for tests).
    function set_reserved(self, reserved: int) -> void throws never {
        self.reserved = reserved & 0xFFFF;
        self.header_crc = self.compute_header_crc();
    }

    /// Reads the payload, checking it against `self.payload_crc`. Keeps the
    /// bytes only if `keep` is true. Returns `PayloadTruncated` if the input
    /// ends before `self.length` bytes are read.
    function read_payload(self, reader: baml.io.Read, keep: bool) -> PayloadReadResult
        throws root.TraceError
    {
        let hasher = root.crc32.Hasher.new();
        let kept: uint8array[] = [];
        let remaining = self.length;
        while (remaining > 0) {
            let wanted = if (remaining < PAYLOAD_READ_CHUNK) {
                remaining
            } else {
                PAYLOAD_READ_CHUNK
            };
            let chunk = read_full(reader, wanted) catch (e) {
                let io: baml.errors.Io => throw root.TraceError.new(io.message),
            };
            hasher.update(chunk);
            if (keep) {
                kept.push(chunk);
            }
            if (chunk.length() < wanted) {
                return PayloadTruncated {};
            }
            remaining -= chunk.length();
        }
        if (hasher.finalize() != self.payload_crc) {
            throw root.TraceError.new("corrupt record (checksum mismatch)");
        }
        if (keep) {
            PayloadKept {
                bytes: root.concat_bytes(kept),
            }
        } else {
            PayloadSkipped {}
        }
    }
}

/// Byte location of a state's payload within a trace file (or within a
/// compressed chunk at file offset `chunk`).
class PayloadLocation {
    offset: int,
    chunk: int?,
}

/// A record read back from a trace.
class RawRecord {
    /// Position of the record in the trace, from 0.
    index: int,
    location: PayloadLocation,
    payload_length: int,
    tag: int,
    /// The payload bytes, unless they were skipped.
    payload: uint8array?,
}

class ActiveChunk {
    chunk_offset: int,
    cursor: root.BytesReader,
}

/// Reads the records following an envelope, checking each one's length and
/// checksum. Stops at the first bad record, and ends with a warning on an
/// incomplete last record.
class RecordReader {
    reader: baml.io.Read,
    records_read: int,
    offset: int,
    failed: bool,
    chunk: ActiveChunk?,

    /// `reader` must be positioned right after the envelope.
    function new(reader: baml.io.Read) -> Self throws never {
        RecordReader {
            reader: reader,
            records_read: 0,
            offset: root.ENVELOPE_LEN,
            failed: false,
            chunk: null,
        }
    }

    /// Returns the next record, keeping its payload unless `keep_payload` is
    /// false and it isn't a state's metadata, chunk, or error record.
    function next_record(self, keep_payload: bool) -> RawRecord? throws root.TraceError {
        if (self.failed) {
            return null;
        }
        let index = self.records_read;
        self.read_record(keep_payload) catch (e) {
            let err: root.TraceError => {
                self.failed = true;
                throw err.with_context(`failed to read trace record ${index}`);
            },
        }
    }

    function select_source(self) -> (int, int?, baml.io.Read) throws never {
        if let active: ActiveChunk = self.chunk {
            if (active.cursor.is_eof()) {
                self.chunk = null;
            } else {
                return (active.cursor.position(), active.chunk_offset, active.cursor);
            }
        }
        (self.offset, null, self.reader)
    }

    function read_header_for_source(
        self,
        active_reader: baml.io.Read,
        chunk_offset: int?,
    ) -> RecordHeader? throws root.TraceError {
        let (let header, let read) = RecordHeader.read(active_reader) catch (e) {
            let io: baml.errors.Io => throw root.TraceError.new(io.message),
        };
        if (read < root.RECORD_HEADER_LEN) {
            if (chunk_offset != null) {
                throw root.TraceError.new("compressed chunk ends inside a record header");
            }
            return if (read == 0) {
                null
            } else {
                self.truncated_header()
            };
        }
        header.check();
        if (chunk_offset != null && is_forbidden_in_chunk(header.tag)) {
            throw root.TraceError.new("invalid record inside compressed chunk");
        }
        header
    }

    function read_record(self, keep_payload: bool) -> RawRecord? throws root.TraceError {
        while (true) {
            let (let offset, let chunk_offset, let active_reader) = self.select_source();
            let header = self.read_header_for_source(active_reader, chunk_offset) ?? return null;
            let keep = keep_payload || should_always_keep_payload(header.tag);
            let payload: uint8array? = match (header.read_payload(active_reader, keep)) {
                PayloadTruncated => {
                    if (chunk_offset != null) {
                        throw root.TraceError.new("compressed chunk ends inside a record");
                    }
                    return self.truncated();
                },
                PayloadSkipped => null,
                let kept: PayloadKept => kept.bytes,
            };
            if (chunk_offset == null) {
                self.offset += root.RECORD_HEADER_LEN + header.length;
            }
            if (header.tag == root.tag.CHUNK) {
                let decoded = root.chunk.decode(payload ?? b"");
                self.chunk = ActiveChunk {
                    chunk_offset: offset,
                    cursor: root.BytesReader.new(decoded),
                };
                continue;
            }
            let record = RawRecord {
                index: self.records_read,
                location: PayloadLocation {
                    offset: offset + root.RECORD_HEADER_LEN,
                    chunk: chunk_offset,
                },
                payload_length: header.length,
                tag: header.tag,
                payload: payload,
            };
            self.records_read += 1;
            return record;
        }
    }

    function truncated_header(self) -> RecordHeader? throws never {
        self.truncated();
        null
    }

    /// Fails unless the input ends here, after the last record read.
    function expect_end(self) -> void throws root.TraceError {
        let extra = read_full(self.reader, 1) catch (e) {
            let io: baml.errors.Io => throw root.TraceError.new(io.message),
        };
        if (extra.length() != 0) {
            self.failed = true;
            let last_index = if (self.records_read > 0) {
                self.records_read - 1
            } else {
                0
            };
            throw root.TraceError.new(
                `trace continues after its end record (trace record ${last_index})`,
            );
        }
    }

    function truncated(self) -> RawRecord? throws never {
        root.warn(
            `trace ends with an incomplete record ${self.records_read} (the run was probably killed while writing it); reading up to it`,
        );
        self.failed = true;
        null
    }
}

function is_forbidden_in_chunk(record_tag: int) -> bool throws never {
    record_tag == root.tag.CHUNK || record_tag == root.tag.END
}

function should_always_keep_payload(record_tag: int) -> bool throws never {
    record_tag == root.tag.STATE
        || record_tag == root.tag.STATE_WITH_PAYLOAD
        || record_tag == root.tag.CHUNK
        || record_tag == root.tag.ERROR
}

function read_all_records(file: uint8array) -> RawRecord[] throws root.TraceError {
    let reader = RecordReader.new(root.BytesReader.new(file));
    let out: RawRecord[] = [];
    while let rec: RawRecord = reader.next_record(true) {
        out.push(rec);
    }
    out
}

function two_records() -> uint8array throws baml.errors.Io {
    let buf = root.ByteBuffer.new();
    write_record(buf, root.tag.STATE, [b"{", b"}"]);
    write_record(buf, root.tag.STATE_PAYLOAD, [b"payload"]);
    buf.to_bytes()
}

testset "record" {
    test "skips_payloads_but_still_checks_them" {
        let file = two_records();
        let reader = RecordReader.new(root.BytesReader.new(file));
        let state = reader.next_record(false) ?? baml.sys.panic("expected state record");
        assert.equal(state.payload, b"{}");
        let payload = reader.next_record(false) ?? baml.sys.panic("expected payload record");
        assert.equal(payload.payload, null);
        assert.equal(payload.payload_length, 7);

        let corrupt = two_records();
        let last = corrupt.length() - 1;
        corrupt[last] = corrupt[last] ^ 0x01;
        let reader2 = RecordReader.new(root.BytesReader.new(corrupt));
        assert.not_null(reader2.next_record(false));
        let failed = {
            reader2.next_record(false);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(failed)
    }

    test "ends_at_an_incomplete_last_record" {
        let file = two_records();
        // Cut inside the second record's header and inside its payload
        // (the first record is 18 bytes).
        for (let length in [18 + 4, file.length() - 1]) {
            let recs = read_all_records(file.slice(0, length));
            assert.equal(recs.length(), 1);
        }
        // Cut in the last byte of an empty record's header, whose payload
        // CRC is 0, so the bytes read would still pass for a header.
        let end_buf = root.ByteBuffer.new();
        write_record(end_buf, root.tag.END, []);
        let end_bytes = end_buf.to_bytes();
        assert.equal(
            read_all_records(end_bytes.slice(0, root.RECORD_HEADER_LEN - 1)).length(),
            0,
        )
    }

    test "rejects_corrupted_record" {
        let file = two_records();
        let last = file.length() - 1;
        file[last] = file[last] ^ 0x01;
        let err = {
            read_all_records(file);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "record 1");
        assert.contains(err, "checksum")
    }

    test "rejects_corrupted_lengths" {
        // A length pointing past the end of the file isn't taken for a
        // cut: the header's checksum catches it, in any record.
        for (let record_start in [0, 18]) {
            let file = two_records();
            // length field is at byte offset 4..8 inside RecordHeader.
            let length_hi = record_start + 4 + 3;
            file[length_hi] = file[length_hi] ^ 0x10;
            let err = {
                read_all_records(file);
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.contains(err, "record header");
        }

        // Out of range, with a matching header checksum.
        let header = RecordHeader.new(0, root.U32_MAX, 0);
        let err_oor = {
            read_all_records(header.to_bytes());
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_oor, "length out of range");

        // The limit is part of the format: 256 MiB exactly.
        assert.equal(root.RECORD_PAYLOAD_BYTES_MAX, 256 << 20);
        let max = root.RECORD_PAYLOAD_BYTES_MAX;
        let ok_header = RecordHeader.new(0, max, 0);
        ok_header.check();
        assert.equal(ok_header.length, 256 << 20);

        let bad_header = {
            RecordHeader.new(0, max + 1, 0).check();
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(bad_header);

        check_payload_length(root.RECORD_PAYLOAD_BYTES_MAX);
        let bad_len = {
            check_payload_length(root.RECORD_PAYLOAD_BYTES_MAX + 1);
            false
        } catch (e) {
            baml.errors.Io => true,
        };
        assert.is_true(bad_len)
    }

    test "rejects_a_nonzero_reserved_field" {
        // reserved field is at offset 2 in RecordHeader.
        let file = two_records();
        file[2] = file[2] ^ 0x01;
        let err_crc = {
            read_all_records(file);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_crc, "record header (checksum");

        // Set, with a matching checksum: still rejected.
        let file2 = two_records();
        let second_bytes = file2.slice(18, 18 + root.RECORD_HEADER_LEN);
        let header = RecordHeader.from_bytes(second_bytes) ?? baml.sys.panic("expected header");
        header.set_reserved(1);
        let patched = root.concat_bytes([
            file2.slice(0, 18),
            header.to_bytes(),
            file2.slice(18 + root.RECORD_HEADER_LEN, file2.length()),
        ]);
        let err_res = {
            read_all_records(patched);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.equal(
            err_res,
            "failed to read trace record 1: unsupported record header (reserved field set)",
        )
    }

    test "stops_after_error" {
        let file = two_records();
        file[root.RECORD_HEADER_LEN] = file[root.RECORD_HEADER_LEN] ^ 0x01;
        let reader = RecordReader.new(root.BytesReader.new(file));
        let failed = {
            reader.next_record(true);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(failed);
        assert.equal(reader.next_record(true), null)
    }

    test "write_record_concatenates_multiple_parts_identically" {
        let single = root.ByteBuffer.new();
        write_record(single, root.tag.STATE_PAYLOAD, [b"hello world!"]);

        let multi = root.ByteBuffer.new();
        write_record(multi, root.tag.STATE_PAYLOAD, [
            b"",
            b"hello",
            b" ",
            b"world",
            b"!",
            b"",
        ]);
        assert.equal(multi.to_bytes(), single.to_bytes())
    }

    test "check_payload_length_rejects_negative_and_oversized" {
        let neg_failed = {
            check_payload_length(-1);
            false
        } catch (e) {
            baml.errors.Io => true,
        };
        assert.is_true(neg_failed);
        check_payload_length(0);
        check_payload_length(root.RECORD_PAYLOAD_BYTES_MAX);
        assert.is_true(true)
    }

    test "record_reader_unpacks_chunk_with_accurate_payload_locations" {
        let inner = root.ByteBuffer.new();
        write_record(inner, root.tag.STATE_WITH_PAYLOAD, [b"{}"]);
        write_record(inner, root.tag.STATE_PAYLOAD, [b"abc"]);
        let raw_inner = inner.to_bytes();
        let compressed = zstd_codec.compress(raw_inner, zstd_codec.DEFAULT_LEVEL);
        let chunk_body = root.encode_u32_le(raw_inner.length()).concat(compressed);

        let outer = root.ByteBuffer.new();
        write_record(outer, root.tag.CHUNK, [chunk_body]);
        let recs = read_all_records(outer.to_bytes());
        assert.equal(recs.length(), 2);
        assert.equal(recs[0].tag, root.tag.STATE_WITH_PAYLOAD);
        assert.equal(recs[0].location.chunk, root.ENVELOPE_LEN);
        assert.equal(recs[0].location.offset, root.RECORD_HEADER_LEN);
        assert.equal(recs[1].tag, root.tag.STATE_PAYLOAD);
        assert.equal(recs[1].payload, b"abc");
        assert.equal(recs[1].location.chunk, root.ENVELOPE_LEN);
        assert.equal(
            recs[1].location.offset,
            root.RECORD_HEADER_LEN + 2 + root.RECORD_HEADER_LEN,
        )
    }
}
