// Streaming `StateReader`, `open_trace`, and random-access payload readers.
// Port of `lib/bombadil-trace/src/reader.rs`.

/// One state read back from a trace.
class State<M> {
    /// Position of the state in the trace, from 0.
    index: int,
    metadata: M,
    /// The state's driver-defined bytes, if it has any and they weren't
    /// skipped (see `StateReader.without_payloads`).
    payload: uint8array?,
    payload_location: root.record.PayloadLocation?,
    /// Size of the payload in bytes, even if it was skipped.
    payload_length: int?,
}

class PendingState<M> {
    metadata: M,
    /// Index of the record holding the metadata.
    record: int,
}

/// Reads the states of a trace, in the order they were written, with their
/// metadata deserialized as `M`.
class StateReader<M> {
    driver: root.envelope.TraceDriver,
    records: root.record.RecordReader,
    states_read: int,
    pending: PendingState<M>?,
    ended: bool,
    finished_flag: bool,
    error_bytes: uint8array?,
    keep_payloads: bool,
    owned_file: baml.fs.File?,

    /// Reads the envelope from `reader`; states are read on iteration.
    function new(reader: baml.io.Read) -> Self throws root.TraceError {
        let driver = root.envelope.read_envelope(reader);
        StateReader {
            driver: driver,
            records: root.record.RecordReader.new(reader),
            states_read: 0,
            pending: null,
            ended: false,
            finished_flag: false,
            error_bytes: null,
            keep_payloads: true,
            owned_file: null,
        }
    }

    function from_file(file: baml.fs.File) -> Self throws root.TraceError {
        let driver = root.envelope.read_envelope(file);
        StateReader {
            driver: driver,
            records: root.record.RecordReader.new(file),
            states_read: 0,
            pending: null,
            ended: false,
            finished_flag: false,
            error_bytes: null,
            keep_payloads: true,
            owned_file: file,
        }
    }

    /// Whether the trace ended with its `tag::END` record, as a trace does
    /// when the writer finished it. Known once the states are read.
    function finished(self) -> bool throws never {
        self.finished_flag
    }

    /// How the run ended, if the trace has a `tag::ERROR` record. Known once
    /// the states are read.
    function error<E>(self) -> E? throws root.TraceError {
        let raw = self.error_bytes ?? return null;
        let text = string.from_utf8(raw) catch (e) {
            baml.errors.InvalidArgument => {
                throw root.TraceError.new(e.message).with_context("invalid error record in trace");
            },
        };
        baml.json.decode<E>(text) catch (e) {
            baml.json.ParseError => {
                throw root.TraceError.new(e.message).with_context("invalid error record in trace");
            },
            baml.json.DecodeError => {
                throw root.TraceError.new(e.message).with_context("invalid error record in trace");
            },
        }
    }

    /// Fails unless the trace was written by `driver`.
    function expect_driver(self, driver: root.envelope.TraceDriver) -> Self throws root.TraceError {
        if (self.driver != driver) {
            throw root.TraceError.new(
                `not a ${driver} trace (written by the ${self.driver} driver)`,
            );
        }
        self
    }

    /// Checks payloads but doesn't keep them, for readers that only need the
    /// metadata or the payloads' locations to read them later.
    function without_payloads(self) -> Self throws never {
        self.keep_payloads = false;
        self
    }

    /// Closes the underlying file handle if this reader opened it via `open_trace`.
    function close(self) -> void throws never {
        if let file: baml.fs.File = self.owned_file {
            self.owned_file = null;
            file.close() catch (e) {
                baml.errors.Io => null,
            };
        }
    }

    /// Finalizer ensuring an owned file handle is closed at most once.
    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.close();
        }
    }

    function build_state(self, metadata: M, payload_rec: root.record.RawRecord?) -> State<M>
        throws never
    {
        let index = self.states_read;
        self.states_read += 1;
        if let rec: root.record.RawRecord = payload_rec {
            State {
                index: index,
                metadata: metadata,
                payload: rec.payload,
                payload_location: rec.location,
                payload_length: rec.payload_length,
            }
        } else {
            State {
                index: index,
                metadata: metadata,
                payload: null,
                payload_location: null,
                payload_length: null,
            }
        }
    }

    function handle_eof(self) -> State<M>? throws never {
        if (self.pending != null) {
            self.pending = null;
            root.warn(
                `trace ends before the payload of state ${self.states_read} (the run was probably killed while writing it); reading up to that state`,
            );
        }
        root.warn(
            "trace was not finished (it has no end record): the run may have been killed",
        );
        null
    }

    function handle_end_record(self, rec: root.record.RawRecord) -> void throws root.TraceError {
        if let pending: PendingState<M> = self.pending {
            throw root.TraceError.new(
                `state ${self.states_read} in trace record ${pending.record} is missing its payload (trace record ${rec.index} is the end)`,
            );
        }
        if (rec.payload_length != 0) {
            throw root.TraceError.new(
                `invalid end of trace in trace record ${rec.index} (it has a payload)`,
            );
        }
        self.records.expect_end();
        self.finished_flag = true;
    }

    function decode_state_metadata(self, rec: root.record.RawRecord) -> M throws root.TraceError {
        let raw = rec.payload ?? b"";
        let text = string.from_utf8(raw) catch (e) {
            baml.errors.InvalidArgument => {
                throw root.TraceError.new(e.message)
                    .with_context(`invalid state in trace record ${rec.index}`);
            },
        };
        baml.json.decode<M>(text) catch (e) {
            baml.json.ParseError => {
                throw root.TraceError.new(e.message)
                    .with_context(`invalid state in trace record ${rec.index}`);
            },
            baml.json.DecodeError => {
                throw root.TraceError.new(e.message)
                    .with_context(`invalid state in trace record ${rec.index}`);
            },
        }
    }

    function read_state(self) -> State<M>? throws root.TraceError {
        while (true) {
            let rec = self.records.next_record(self.keep_payloads) ?? return self.handle_eof();
            if (rec.tag == root.tag.END) {
                self.handle_end_record(rec);
                return null;
            }
            if (rec.tag == root.tag.STATE || rec.tag == root.tag.STATE_WITH_PAYLOAD) {
                if let pending: PendingState<M> = self.pending {
                    throw root.TraceError.new(
                        `state ${self.states_read} in trace record ${pending.record} is missing its payload (trace record ${rec.index} is another state)`,
                    );
                }
                let metadata = self.decode_state_metadata(rec);
                if (rec.tag == root.tag.STATE) {
                    return self.build_state(metadata, null);
                }
                self.pending = PendingState {
                    metadata: metadata,
                    record: rec.index,
                };
                continue;
            }
            if (rec.tag == root.tag.STATE_PAYLOAD) {
                let pending = self.pending
                    ?? throw root.TraceError.new(
                        `state payload without a state expecting one in trace record ${rec.index}`,
                    );
                self.pending = null;
                return self.build_state(pending.metadata, rec);
            }
            if (rec.tag == root.tag.ERROR) {
                self.error_bytes = rec.payload;
                continue;
            }
            if ((rec.tag & root.tag.OPTIONAL) != 0) {
                continue;
            }
            throw root.TraceError.new(`unsupported tag ${rec.tag} in trace record ${rec.index}`);
        }
    }

    /// Reads and returns the next state, or `null` once the trace ends (or
    /// after an error has ended iteration).
    function next_state(self) -> State<M>? throws root.TraceError {
        if (self.ended) {
            return null;
        }
        let state = self.read_state() catch (e) {
            let err: root.TraceError => {
                self.ended = true;
                throw err;
            },
        };
        if (state == null) {
            self.ended = true;
        }
        state
    }

    /// Consumes all remaining states into an array.
    function collect_states(self) -> State<M>[] throws root.TraceError {
        let out: State<M>[] = [];
        while let state: State<M> = self.next_state() {
            out.push(state);
        }
        out
    }

    implements baml.iter.Iterable {
        type Item = State<M>;
        type Error = root.TraceError;

        function iter(self) -> baml.iter.Iterator<Error = root.TraceError, Item = State<M>>
            throws never
        {
            self
        }
    }

    implements baml.iter.Iterator {
        type Item = State<M>;
        type Error = root.TraceError;

        function next(self) -> State<M> | baml.iter.Done throws root.TraceError {
            self.next_state() ?? baml.iter.Done {}
        }
    }
}

/// Opens a trace file. Directories are not trace inputs.
function open_trace<M>(path: string) -> StateReader<M> throws root.TraceError {
    let file = baml.fs.open(path, "r") catch (e) {
        let io: baml.errors.Io => {
            throw root.TraceError.new(io.message).with_context(`failed to open trace file ${path}`);
        },
        baml.errors.InvalidArgument => {
            throw root.TraceError.new(e.message).with_context(`failed to open trace file ${path}`);
        },
    };
    StateReader.from_file<M>(file) catch (e) {
        let err: root.TraceError => {
            file.close() catch (ce) {
                baml.errors.Io => null,
            };
            throw err.with_context(`failed to read ${path}`);
        },
    }
}

/// Reads the payload at `location` of the trace file at `path`.
function read_payload_at(path: string, location: root.record.PayloadLocation) -> uint8array
    throws root.TraceError
{
    let context = `failed to read the state payload at offset ${location.offset} of ${path}`;
    let file = baml.fs.open(path, "r") catch (e) {
        let io: baml.errors.Io => throw root.TraceError.new(io.message).with_context(context),
        baml.errors.InvalidArgument => throw root.TraceError.new(e.message).with_context(context),
    };
    defer {
        file.close() catch (e) {
            baml.errors.Io => null,
        };
    }
    read_payload(file, location) catch (e) {
        let err: root.TraceError => throw err.with_context(context),
    }
}

/// Reads the payload at `location` from an already-open trace `file` without
/// permanently moving its cursor, so the payload comes from that open file even
/// if its path has been replaced since.
function read_payload_from(file: baml.fs.File, location: root.record.PayloadLocation) -> uint8array
    throws root.TraceError
{
    let context = `failed to read the state payload at offset ${location.offset}`;
    read_payload(file, location) catch (e) {
        let err: root.TraceError => throw err.with_context(context),
    }
}

/// Reads `file` starting at `position`, advancing `position` as bytes are read.
/// Caller must hold `baml.sync.atomic(file, ...)` and restore the cursor afterward.
class PositionalReader {
    file: baml.fs.File,
    position: int,

    implements baml.io.Read {
        function read(self, limit: int) -> uint8array? throws baml.errors.Io {
            if (limit <= 0) {
                return b"";
            }
            self.file.seek_from("start", self.position) catch (e) {
                baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
            };
            let chunk = self.file.read(limit) ?? return null;
            self.position += chunk.length();
            chunk
        }
    }
}

function read_payload(file: baml.fs.File, location: root.record.PayloadLocation) -> uint8array
    throws root.TraceError
{
    baml.sync.atomic(file, () -> uint8array {
        let saved_cursor = file.seek_from("current", 0) catch (e) {
            let io: baml.errors.Io => throw root.TraceError.new(io.message),
            baml.errors.InvalidArgument => throw root.TraceError.new(e.message),
        };
        defer {
            file.seek_from("start", saved_cursor) catch (e) {
                baml.errors.Io => null,
                baml.errors.InvalidArgument => null,
            };
        }
        let file_length = file.seek_from("end", 0) catch (e) {
            let io: baml.errors.Io => throw root.TraceError.new(io.message),
            baml.errors.InvalidArgument => throw root.TraceError.new(e.message),
        };
        root.envelope.read_envelope(PositionalReader {
            file: file,
            position: 0,
        });
        if let chunk_offset: int = location.chunk {
            return read_chunked_payload(file, file_length, chunk_offset, location.offset);
        }
        read_uncompressed_payload(file, file_length, location.offset)
    })
}

function read_chunked_payload(
    file: baml.fs.File,
    file_length: int,
    chunk_offset: int,
    offset: int,
) -> uint8array throws root.TraceError {
    if (chunk_offset < root.ENVELOPE_LEN || chunk_offset > file_length) {
        throw root.TraceError.new("not a chunk offset");
    }
    let pos_reader = PositionalReader {
        file: file,
        position: chunk_offset,
    };
    let (let header, let read) = root.record.RecordHeader.read(pos_reader) catch (e) {
        let io: baml.errors.Io => throw root.TraceError.new(io.message),
    };
    if (read != root.RECORD_HEADER_LEN) {
        throw root.TraceError.new("truncated chunk header");
    }
    header.check();
    if (header.tag != root.tag.CHUNK) {
        throw root.TraceError.new("no compressed chunk there");
    }
    let payload = match (header.read_payload(pos_reader, true)) {
        let kept: root.record.PayloadKept => kept.bytes,
        _ => throw root.TraceError.new("truncated compressed chunk"),
    };
    let decoded = root.chunk.decode(payload);
    let header_offset = offset - root.RECORD_HEADER_LEN;
    if (offset < root.RECORD_HEADER_LEN || header_offset >= decoded.length()) {
        throw root.TraceError.new("not a chunk payload offset");
    }
    let cursor = root.BytesReader.new(decoded);
    cursor.set_position(header_offset);
    read_payload_record(cursor, offset)
}

function read_uncompressed_payload(file: baml.fs.File, file_length: int, offset: int) -> uint8array
    throws root.TraceError
{
    let header_offset = offset - root.RECORD_HEADER_LEN;
    if (offset < root.RECORD_HEADER_LEN || header_offset < root.ENVELOPE_LEN) {
        throw root.TraceError.new("not a payload offset");
    }
    if (offset > file_length) {
        throw root.TraceError.new(`past the end of the trace (${file_length} bytes)`);
    }
    let pos_reader = PositionalReader {
        file: file,
        position: header_offset,
    };
    read_payload_record(pos_reader, offset)
}

function read_payload_record(reader: baml.io.Read, offset: int) -> uint8array
    throws root.TraceError
{
    let (let header, let read) = root.record.RecordHeader.read(reader) catch (e) {
        let io: baml.errors.Io => throw root.TraceError.new(io.message),
    };
    if (read < root.RECORD_HEADER_LEN) {
        throw root.TraceError.new("no state payload there");
    }
    // The offset was given by the caller, so a mismatch more likely
    // means it isn't a payload offset than that the file is damaged.
    if (!header.checksum_matches()) {
        throw root.TraceError.new(
            `no state payload at offset ${offset} (no record header before it)`,
        );
    }
    header.check();
    if (header.tag != root.tag.STATE_PAYLOAD) {
        throw root.TraceError.new(`no state payload there (record tag ${header.tag})`);
    }
    match (header.read_payload(reader, true)) {
        let kept: root.record.PayloadKept => kept.bytes,
        _ => throw root.TraceError.new("truncated state payload"),
    }
}

// --- Tests ---

class TestMetadata {
    n: int,
}

class RawRecordSpec {
    tag: int,
    payload: uint8array,
}

function build_trace(specs: RawRecordSpec[]) -> uint8array throws baml.errors.Io {
    let buf = root.ByteBuffer.new();
    root.envelope.write_envelope(buf, root.envelope.TraceDriverTerminal {});
    for (let spec in specs) {
        root.record.write_record(buf, spec.tag, [spec.payload]);
    }
    buf.to_bytes()
}

function read_test_states(file: uint8array) -> State<TestMetadata>[] throws root.TraceError {
    StateReader.new<TestMetadata>(root.BytesReader.new(file)).collect_states()
}

// Records start at 16, 39, 59, 82 and 105, and the file ends at 124.
function three_states() -> uint8array throws baml.errors.Io {
    build_trace([
        RawRecordSpec {
            tag: root.tag.STATE_WITH_PAYLOAD,
            payload: `{"n":0}`.to_utf8(),
        },
        RawRecordSpec {
            tag: root.tag.STATE_PAYLOAD,
            payload: b"zero",
        },
        RawRecordSpec {
            tag: root.tag.STATE,
            payload: `{"n":1}`.to_utf8(),
        },
        RawRecordSpec {
            tag: root.tag.STATE_WITH_PAYLOAD,
            payload: `{"n":2}`.to_utf8(),
        },
        RawRecordSpec {
            tag: root.tag.STATE_PAYLOAD,
            payload: b"two",
        },
    ])
}

function read_uncompressed_at(path: string, offset: int) -> uint8array throws root.TraceError {
    read_payload_at(path, root.record.PayloadLocation {
        offset: offset,
        chunk: null,
    })
}

function read_uncompressed_from(file: baml.fs.File, offset: int) -> uint8array
    throws root.TraceError
{
    read_payload_from(file, root.record.PayloadLocation {
        offset: offset,
        chunk: null,
    })
}

/// Fails once with `error_message` after `fail_after` bytes, then reads on.
class FailingReader {
    inner: root.BytesReader,
    fail_after: int,
    error_message: string?,
    calls: int,

    implements baml.io.Read {
        function read(self, limit: int) -> uint8array? throws baml.errors.Io {
            self.calls += 1;
            assert.is_true(self.calls < 10000);
            let err_msg = self.error_message;
            if (err_msg == null) {
                return self.inner.read(limit);
            }
            if (self.fail_after == 0) {
                self.error_message = null;
                throw baml.errors.Io { message: err_msg };
            }
            let cap = if (self.fail_after < limit) {
                self.fail_after
            } else {
                limit
            };
            let chunk = self.inner.read(cap) ?? return null;
            self.fail_after -= chunk.length();
            chunk
        }
    }
}

class StateOutcomeOk {
    state: State<TestMetadata>,
}

class StateOutcomeErr {
    error: root.TraceError,
}

type StateOutcome = StateOutcomeOk | StateOutcomeErr;

function collect_outcomes(reader: StateReader<TestMetadata>) -> StateOutcome[] throws never {
    let results: StateOutcome[] = [];
    while (true) {
        let outcome: StateOutcome? = {
            if let s: State<TestMetadata> = reader.next_state() {
                StateOutcomeOk { state: s }
            } else {
                null
            }
        } catch (e) {
            let err: root.TraceError => StateOutcomeErr { error: err },
        };
        let item = outcome ?? break;
        results.push(item);
    }
    results
}

testset "reader" {
    test "reads_payloads_at_their_offsets" {
        let directory = baml.fs.make_temp_dir("bombadil-reader-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, three_states());

        let reader = open_trace<TestMetadata>(path).without_payloads();
        let states = reader.collect_states();
        reader.close();
        assert.equal(states[2].payload, null);
        assert.equal(states[2].payload_length, 3);
        let loc = states[2].payload_location ?? baml.sys.panic("expected payload_location");
        let offset = loc.offset;
        assert.equal(read_uncompressed_at(path, offset), b"two");

        // Not a payload record: state metadata, mid-payload, envelope, or past end.
        let int_max = 9223372036854775807;
        for (
            let wrong in [
                root.ENVELOPE_LEN + root.RECORD_HEADER_LEN,
                offset + 1,
                0,
                offset + 4,
                int_max,
            ]
        ) {
            let err = {
                read_uncompressed_at(path, wrong);
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.contains(err, `offset ${wrong}`);
        }
        let err_max = {
            read_uncompressed_at(path, int_max);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_max, "past the end");

        // In the middle of a record: a wrong offset, not a damaged file.
        let err_mid = {
            read_uncompressed_at(path, offset + 1);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_mid, `no state payload at offset ${offset + 1}`);
        assert.is_true(!err_mid.includes("corrupt"));

        let dir_payload_err = {
            read_uncompressed_at(directory, offset);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(dir_payload_err);
        let dir_open_err = {
            open_trace<TestMetadata>(directory);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(dir_open_err);

        // A header with a matching checksum is still checked.
        let file = three_states();
        let hdr_start = offset - root.RECORD_HEADER_LEN;
        let rec = root.record.RecordHeader.from_bytes(file.slice(hdr_start, offset))
            ?? baml.sys.panic("expected header");
        rec.set_reserved(1);
        let patched = root.concat_bytes([
            file.slice(0, hdr_start),
            rec.to_bytes(),
            file.slice(offset, file.length()),
        ]);
        baml.fs.write_bytes(path, patched);
        let err_res = {
            read_uncompressed_at(path, offset);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_res, "unsupported record header (reserved field set)");

        // An empty payload at the very end: its offset is the file length.
        let empty_file = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE_WITH_PAYLOAD,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.STATE_PAYLOAD,
                payload: b"",
            },
        ]);
        baml.fs.write_bytes(path, empty_file);
        assert.equal(read_uncompressed_at(path, empty_file.length()), b"")
    }

    test "reads_payloads_from_an_open_file" {
        let directory = baml.fs.make_temp_dir("bombadil-open-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, three_states());
        let init_reader = open_trace<TestMetadata>(path);
        let all = init_reader.collect_states();
        init_reader.close();
        let offset = (all[2].payload_location ?? baml.sys.panic("expected loc")).offset;

        let file = baml.fs.open(path, "r");
        defer {
            file.close() catch (e) {
                baml.errors.Io => null,
            };
        }
        // Move cursor as a reader of it would.
        assert.equal(root.record.read_full(file, 5).length(), 5);

        // Replace the file at `path` with another trace with a payload at the same offset.
        baml.fs.remove(path);
        let other = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE_WITH_PAYLOAD,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.STATE_PAYLOAD,
                payload: b"zero",
            },
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":1}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.STATE_WITH_PAYLOAD,
                payload: `{"n":2}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.STATE_PAYLOAD,
                payload: b"TWO",
            },
        ]);
        baml.fs.write_bytes(path, other);
        assert.equal(read_uncompressed_at(path, offset), b"TWO");
        assert.equal(read_uncompressed_from(file, offset), b"two");

        // Same checks as by path.
        let err = {
            read_uncompressed_from(file, offset + 1);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, `offset ${offset + 1}`);
        // The cursor is where it was.
        assert.equal(file.seek_from("current", 0), 5)
    }

    test "retries_interrupted_reads_and_stops_at_other_errors" {
        let file = three_states();
        for (let fail_after in [0, 40]) {
            let reader = StateReader.new<TestMetadata>(FailingReader {
                inner: root.BytesReader.new(file),
                fail_after: fail_after,
                error_message: "interrupted: test error",
                calls: 0,
            });
            let outcomes = collect_outcomes(reader);
            assert.equal(outcomes.length(), 3);
            assert.is_true(outcomes.every((o) -> { o is StateOutcomeOk }));
        }

        // A hard error mid-stream (in the second state's record) ends states with it.
        let reader2 = StateReader.new<TestMetadata>(FailingReader {
            inner: root.BytesReader.new(file),
            fail_after: 60,
            error_message: "test error",
            calls: 0,
        });
        let outcomes2 = collect_outcomes(reader2);
        assert.equal(outcomes2.length(), 2);
        assert.is_true(outcomes2[0] is StateOutcomeOk);
        let second_err = match (outcomes2[1]) {
            let e: StateOutcomeErr => e.error.to_string(),
            StateOutcomeOk => "",
        };
        assert.contains(second_err, "test error")
    }

    test "reports_whether_the_trace_was_finished" {
        root.begin_warning_capture();
        defer {
            root.end_warning_capture();
        }
        let buf = root.ByteBuffer.new();
        buf.write(three_states());

        // Cut at a state boundary: every state, but not finished.
        let reader1 = StateReader.new<TestMetadata>(root.BytesReader.new(buf.to_bytes()));
        let states1 = reader1.collect_states();
        assert.equal(reader1.next_state(), null);
        assert.equal(states1.length(), 3);
        assert.is_true(!reader1.finished());
        assert.is_true(root.warned("trace was not finished"));

        root.record.write_record(buf, root.tag.END, []);
        let reader2 = StateReader.new<TestMetadata>(root.BytesReader.new(buf.to_bytes()));
        let states2 = reader2.collect_states();
        assert.equal(reader2.next_state(), null);
        assert.equal(states2.length(), 3);
        assert.is_true(reader2.finished())
    }

    test "rejects_records_after_the_end" {
        let file = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":1}`.to_utf8(),
            },
        ]);
        let outcomes = collect_outcomes(StateReader.new<TestMetadata>(root.BytesReader.new(file)));
        assert.equal(outcomes.length(), 2);
        let first_n = match (outcomes[0]) {
            let ok: StateOutcomeOk => ok.state.metadata.n,
            StateOutcomeErr => -1,
        };
        assert.equal(first_n, 0);
        let err_msg = match (outcomes[1]) {
            let e: StateOutcomeErr => e.error.to_string(),
            StateOutcomeOk => "",
        };
        assert.contains(err_msg, "continues after its end");

        // Even a stray byte, or an optional record.
        let stray = build_trace([
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ])
        .concat(uint8array.zeroes(1));
        let stray_failed = {
            read_test_states(stray);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(stray_failed);

        let optional = build_trace([
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
            RawRecordSpec {
                tag: root.tag.OPTIONAL | 7,
                payload: b"",
            },
        ]);
        let opt_failed = {
            read_test_states(optional);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(opt_failed)
    }

    test "rejects_a_misplaced_or_nonempty_end" {
        let file1 = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE_WITH_PAYLOAD,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ]);
        let err1 = {
            read_test_states(file1);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err1, "missing its payload");

        let file2 = build_trace([
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"x",
            },
        ]);
        let err2 = {
            read_test_states(file2);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err2, "has a payload")
    }

    test "read_payload_at_rejects_other_files" {
        let directory = baml.fs.make_temp_dir("bombadil-other-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, "trace.jsonl"]);
        let line = `{"timestamp":0}\n`;
        baml.fs.write(
            path,
            `${line}${line}${line}${line}${line}${line}${line}${line}`,
        );
        let offset = root.ENVELOPE_LEN + root.RECORD_HEADER_LEN;
        let err = {
            read_uncompressed_at(path, offset);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "not a bombadil trace")
    }

    test "drops_a_last_state_whose_payload_is_lost" {
        root.begin_warning_capture();
        defer {
            root.end_warning_capture();
        }
        let file = three_states();
        // Cut after state 2's metadata, at a record boundary, and inside
        // its payload record's header and payload.
        for (let length in [105, 108, 123]) {
            let states = read_test_states(file.slice(0, length));
            assert.equal(states.length(), 2);
            assert.equal(states[1].metadata, TestMetadata { n: 1 });
        }
        assert.is_true(root.warned("trace ends before the payload of state 2"))
    }

    test "rejects_a_state_whose_payload_is_lost_mid_trace" {
        let file = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.STATE_WITH_PAYLOAD,
                payload: `{"n":1}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":2}`.to_utf8(),
            },
        ]);
        let outcomes = collect_outcomes(StateReader.new<TestMetadata>(root.BytesReader.new(file)));
        assert.equal(outcomes.length(), 2);
        let first_n = match (outcomes[0]) {
            let ok: StateOutcomeOk => ok.state.metadata.n,
            StateOutcomeErr => -1,
        };
        assert.equal(first_n, 0);
        let err_msg = match (outcomes[1]) {
            let e: StateOutcomeErr => e.error.to_string(),
            StateOutcomeOk => "",
        };
        assert.contains(err_msg, "state 1 in trace record 1 is missing its payload")
    }

    test "keeps_every_complete_state_before_a_bad_record" {
        let corrupt = three_states();
        let last = corrupt.length() - 1;
        corrupt[last] = corrupt[last] ^ 1;
        let outcomes =
            collect_outcomes(StateReader.new<TestMetadata>(root.BytesReader.new(corrupt)));
        assert.equal(outcomes.length(), 3);
        let second_n = match (outcomes[1]) {
            let ok: StateOutcomeOk => ok.state.metadata.n,
            StateOutcomeErr => -1,
        };
        assert.equal(second_n, 1);
        let err_msg = match (outcomes[2]) {
            let e: StateOutcomeErr => e.error.to_string(),
            StateOutcomeOk => "",
        };
        assert.contains(err_msg, "checksum")
    }

    test "skips_unknown_optional_records" {
        let file = build_trace([
            RawRecordSpec {
                tag: root.tag.OPTIONAL | 7,
                payload: b"ignored",
            },
            RawRecordSpec {
                tag: root.tag.STATE_WITH_PAYLOAD,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.OPTIONAL | 7,
                payload: b"ignored",
            },
            RawRecordSpec {
                tag: root.tag.STATE_PAYLOAD,
                payload: b"zero",
            },
        ]);
        let states = read_test_states(file);
        assert.equal(states.length(), 1);
        assert.not_null(states[0].payload)
    }

    test "rejects_unknown_required_and_misplaced_records" {
        let err1 = {
            read_test_states(build_trace([
                RawRecordSpec {
                    tag: 7,
                    payload: b"unknown",
                },
            ]));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err1, "unsupported tag 7");

        // Iteration stops at the error, without reading states after it.
        let file = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: 7,
                payload: b"unknown",
            },
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":1}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ]);
        let reader = StateReader.new<TestMetadata>(root.BytesReader.new(file));
        let first = reader.next_state() ?? baml.sys.panic("expected state 0");
        assert.equal(first.metadata, TestMetadata { n: 0 });
        let second_failed = {
            reader.next_state();
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(second_failed);
        assert.equal(reader.next_state(), null);
        assert.equal(reader.next_state(), null);

        let misplaced_cases = [
            [
                RawRecordSpec {
                    tag: root.tag.STATE_PAYLOAD,
                    payload: b"x",
                },
            ],
            [
                RawRecordSpec {
                    tag: root.tag.STATE,
                    payload: `{"n":0}`.to_utf8(),
                },
                RawRecordSpec {
                    tag: root.tag.STATE_PAYLOAD,
                    payload: b"x",
                },
            ],
        ];
        for (let specs in misplaced_cases) {
            let err = {
                read_test_states(build_trace(specs));
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.contains(err, "state payload without a state");
        }

        let bad_json_err = {
            read_test_states(build_trace([
                RawRecordSpec {
                    tag: root.tag.STATE,
                    payload: b"not json",
                },
            ]));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(bad_json_err, "invalid state")
    }

    test "checks_the_driver" {
        let file = build_trace([]);
        let err = {
            StateReader.new<TestMetadata>(root.BytesReader.new(file))
                .expect_driver(root.envelope.TraceDriverBrowser {});
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.equal(err, "not a browser trace (written by the terminal driver)");

        let ok = StateReader.new<TestMetadata>(root.BytesReader.new(file))
            .expect_driver(root.envelope.TraceDriverTerminal {});
        assert.equal(ok.driver, root.envelope.TraceDriverTerminal {})
    }

    test "iterator_protocol_and_for_in_loop_work_on_state_reader" {
        let buf = root.ByteBuffer.new();
        buf.write(three_states());
        root.record.write_record(buf, root.tag.END, []);
        let file = buf.to_bytes();

        let reader = StateReader.new<TestMetadata>(root.BytesReader.new(file));
        let seen: int[] = [];
        for (let s in reader) {
            seen.push(s.metadata.n);
        }
        assert.equal(seen, [0, 1, 2]);
        assert.is_true(reader.finished());

        let reader2 = StateReader.new<TestMetadata>(root.BytesReader.new(file));
        assert.equal(reader2.count(), 3)
    }

    test "error_record_decodes_json_and_rejects_malformed" {
        let valid_file = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":1}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.ERROR,
                payload: `{"n":99}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ]);
        let reader = StateReader.new<TestMetadata>(root.BytesReader.new(valid_file));
        assert.equal(reader.collect_states().length(), 1);
        assert.is_true(reader.finished());
        assert.equal(reader.error<TestMetadata>(), TestMetadata { n: 99 });

        let no_err_file = build_trace([
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ]);
        let reader_none = StateReader.new<TestMetadata>(root.BytesReader.new(no_err_file));
        assert.equal(reader_none.collect_states().length(), 0);
        assert.equal(reader_none.error<TestMetadata>(), null);

        let bad_err_file = build_trace([
            RawRecordSpec {
                tag: root.tag.ERROR,
                payload: b"not-json",
            },
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ]);
        let reader_bad = StateReader.new<TestMetadata>(root.BytesReader.new(bad_err_file));
        reader_bad.collect_states();
        let err = {
            reader_bad.error<TestMetadata>();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "invalid error record in trace")
    }

    test "read_payload_at_rejects_invalid_chunk_locations" {
        let directory = baml.fs.make_temp_dir("bombadil-badchunk-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let inner = root.ByteBuffer.new();
        root.record.write_record(inner, root.tag.STATE_WITH_PAYLOAD, [`{"n":0}`.to_utf8()]);
        root.record.write_record(inner, root.tag.STATE_PAYLOAD, [b"ok"]);
        let raw_inner = inner.to_bytes();
        let chunk_payload = root.encode_u32_le(raw_inner.length()).concat(
            zstd_codec.compress(raw_inner, zstd_codec.DEFAULT_LEVEL),
        );
        let trace_bytes = build_trace([
            RawRecordSpec {
                tag: root.tag.STATE,
                payload: `{"n":0}`.to_utf8(),
            },
            RawRecordSpec {
                tag: root.tag.CHUNK,
                payload: chunk_payload,
            },
            RawRecordSpec {
                tag: root.tag.END,
                payload: b"",
            },
        ]);
        baml.fs.write_bytes(path, trace_bytes);

        let chunk_start = root.ENVELOPE_LEN + root.RECORD_HEADER_LEN + 7;

        let err_env = {
            read_payload_at(path, root.record.PayloadLocation {
                offset: 16,
                chunk: 4,
            });
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_env, "not a chunk offset");

        let err_past = {
            read_payload_at(path, root.record.PayloadLocation {
                offset: 16,
                chunk: trace_bytes.length() + 10,
            });
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_past, "not a chunk offset");

        let err_non_chunk = {
            read_payload_at(path, root.record.PayloadLocation {
                offset: 16,
                chunk: root.ENVELOPE_LEN,
            });
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_non_chunk, "no compressed chunk there");

        let err_inner = {
            read_payload_at(path, root.record.PayloadLocation {
                offset: 4,
                chunk: chunk_start,
            });
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_inner, "not a chunk payload offset");

        let valid_inner_offset = root.RECORD_HEADER_LEN + 7 + root.RECORD_HEADER_LEN;
        assert.equal(
            read_payload_at(path, root.record.PayloadLocation {
                offset: valid_inner_offset,
                chunk: chunk_start,
            }),
            b"ok",
        )
    }
}
