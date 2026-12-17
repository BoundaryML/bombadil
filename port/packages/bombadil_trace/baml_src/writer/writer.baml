// Asynchronous trace writer backed by a spawned worker task and `baml.sync.Channel`.
// Port of `lib/bombadil-trace/src/writer.rs`.

// Bounds the number of in-flight states to cap memory while letting the
// writer task run behind the test loop.
const PENDING_STATES_MAX: int = 32;

// How many taken temporary names `create_temp` skips before giving up.
const TEMP_ATTEMPTS_MAX: int = 64;

class StateMsg<M> {
    metadata: M,
    payload: uint8array?,
}

class ErrorMsg {
    bytes: uint8array,
}

class FinishMsg {}

type WriterMessage<M> = StateMsg<M> | ErrorMsg | FinishMsg;

class CreateLock {}

class TempCounter {
    count: int,
}

const CREATE_LOCK: CreateLock = CreateLock {};
const TEMP_FILES_CREATED: TempCounter = TempCounter { count: 0 };

/// Writes the states of a trace on a dedicated spawned task, so that encoding
/// and disk I/O overlap with the test loop instead of stalling it. A bounded
/// `baml.sync.Channel` provides backpressure if the writer can't keep up.
///
/// Calling `close()` (or GC reclamation via `baml.Cleanup`) without `finish()`
/// writes every queued state without `END`, leaving the trace unfinished and
/// logging any failure not already returned to a caller.
class TraceFileWriter<M> {
    channel: baml.sync.Channel<WriterMessage<M>>?,
    worker: baml.future.Future<void, root.TraceError>?,
    failure: string?,

    /// Creates the trace file at `run_path`, without creating parents, written
    /// by `driver`. Replaces an existing trace only if `overwrite` is set.
    ///
    /// If this fails it leaves no new file behind, and an existing trace as it was.
    function create(run_path: string, driver: root.envelope.TraceDriver, overwrite: bool) -> Self
        throws root.TraceError
    {
        TraceFileWriter.create_with<M>(
            run_path,
            driver,
            overwrite,
            (file: baml.fs.File) -> baml.io.Write { file },
        )
    }

    /// `create`, writing through `wrap(file)`, so tests can inject write failures.
    function create_with(
        run_path: string,
        driver: root.envelope.TraceDriver,
        overwrite: bool,
        wrap: (baml.fs.File) -> baml.io.Write throws never,
    ) -> Self throws root.TraceError {
        root.envelope.driver_code(driver) catch (e) {
            let io: baml.errors.Io => throw root.TraceError.new(io.message),
        };
        let (let path, let file) = if (overwrite) {
            create_temp(run_path)
        } else {
            (run_path, create_new_trace(run_path))
        };

        let trace_file = root.BufferedWriter.new(wrap(file));
        let writer = write_initial_envelope_and_start<M>(trace_file, file, driver) catch (e) {
            let err: root.TraceError => {
                file.close() catch (ce) {
                    baml.errors.Io => null,
                };
                remove_file_best_effort(path);
                throw err;
            },
        };

        if (overwrite) {
            baml.fs.rename(path, run_path) catch (e) {
                let io: baml.errors.Io => {
                    writer.stop() catch (se) {
                        root.TraceError => null,
                    };
                    remove_file_best_effort(path);
                    throw root.TraceError.new(io.message)
                        .with_context(`failed to create ${run_path}`);
                },
            };
        }
        log.info(`storing run trace in ${run_path}`);
        writer
    }

    /// Queues a state with its optional driver-defined payload.
    ///
    /// An oversized payload is refused here and the writer stays usable.
    /// Metadata encoding and its size check happen on the writer task.
    function write_state(self, metadata: M, payload: uint8array?) -> void throws root.TraceError {
        if let p: uint8array = payload {
            root.record.check_payload_length(p.length()) catch (e) {
                let io: baml.errors.Io => {
                    throw root.TraceError.new(io.message).with_context("invalid state");
                },
            };
        }
        self.send(StateMsg {
            metadata: metadata,
            payload: payload,
        });
    }

    /// Writes how the run ended, as a `tag::ERROR` record. Call after the last
    /// state when the run didn't end with one.
    function write_error<E>(self, error: E) -> void throws root.TraceError {
        let json_text = baml.json.stringify(error) catch (e) {
            baml.json.SerializationError => {
                throw root.TraceError.new(e.message).with_context("failed to encode trace error");
            },
        };
        self.send(ErrorMsg {
            bytes: json_text.to_utf8(),
        });
    }

    function send(self, message: WriterMessage<M>) -> void throws root.TraceError {
        if let err: root.TraceError = self.earlier_failure() {
            throw err;
        }
        let ch = self.channel ?? throw root.TraceError.new("trace writer already finished");
        ch.send(message) catch (e) {
            baml.sync.ChannelClosed => throw self.worker_failure(),
        };
    }

    /// Writes every queued state and the `tag::END` record that marks the trace
    /// as finished, closes the file, and returns any error that stopped the
    /// writer. Later calls return the same error.
    function finish(self) -> void throws root.TraceError {
        if let ch: baml.sync.Channel<WriterMessage<M>> = self.channel {
            // If the worker already stopped, joining it in `stop()` reports why.
            ch.send(FinishMsg {}) catch (e) {
                baml.sync.ChannelClosed => null,
            };
        }
        self.stop();
    }

    /// Writes every queued state without `END` (unless `finish()` sent it),
    /// closes the file, and surfaces any worker failure.
    function stop(self) -> void throws root.TraceError {
        if let ch: baml.sync.Channel<WriterMessage<M>> = self.channel {
            ch.close();
            self.channel = null;
        }
        if let worker: baml.future.Future<void, root.TraceError> = self.worker {
            self.worker = null;
            join_worker(worker) catch (e) {
                let err: root.TraceError => throw self.record_failure(err),
            };
        }
        if let err: root.TraceError = self.earlier_failure() {
            throw err;
        }
    }

    /// Stops the writer without writing `END`, flushing queued states and
    /// logging any failure not already returned to a caller (matching Rust `Drop`).
    function close(self) -> void throws never {
        let reported = self.failure != null;
        self.stop() catch (e) {
            let err: root.TraceError => {
                if (!reported) {
                    root.log_error(`trace is incomplete: ${err.message}`);
                }
            },
        };
    }

    /// Automatic finalizer ensuring queued states are flushed if dropped without `finish()`.
    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.close();
        }
    }

    function worker_failure(self) -> root.TraceError throws never {
        if let ch: baml.sync.Channel<WriterMessage<M>> = self.channel {
            ch.close();
            self.channel = null;
        }
        let worker = self.worker
            ?? return self.record_failure(
                root.TraceError.new("trace writer thread exited unexpectedly"),
            );
        self.worker = null;
        let err = {
            join_worker(worker);
            root.TraceError.new("trace writer thread exited unexpectedly")
        } catch (e) {
            let err: root.TraceError => err,
        };
        self.record_failure(err)
    }

    function record_failure(self, err: root.TraceError) -> root.TraceError throws never {
        self.failure = err.to_string();
        err
    }

    function earlier_failure(self) -> root.TraceError? throws never {
        let msg = self.failure ?? return null;
        root.TraceError.new(`${root.WRITER_FAILED_EARLIER}: ${msg}`)
    }
}

function write_initial_envelope_and_start<M>(
    trace_file: root.BufferedWriter,
    owned_file: baml.fs.File,
    driver: root.envelope.TraceDriver,
) -> TraceFileWriter<M> throws root.TraceError {
    {
        root.envelope.write_envelope(trace_file, driver);
        trace_file.flush();
    } catch (e) {
        let io: baml.errors.Io => throw trace_write_error(io),
    };
    let channel: baml.sync.Channel<WriterMessage<M>> = baml.sync.Channel.bounded(
        PENDING_STATES_MAX,
    ) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let worker = spawn {
        worker_loop(channel, trace_file, owned_file);
    };
    TraceFileWriter {
        channel: channel,
        worker: worker,
        failure: null,
    }
}

function handle_worker_message<M>(
    chunk_writer: root.chunk.ChunkWriter<WriterMessage<M>>,
    msg: WriterMessage<M>,
) -> bool throws root.TraceError {
    match (msg) {
        let state: StateMsg<M> => {
            let metadata = encode_state_metadata(state.metadata) catch (e) {
                let err: root.TraceError => {
                    // Keep the states written before this one.
                    chunk_writer.flush() catch (fe) {
                        let io: baml.errors.Io => throw trace_write_error(io),
                    };
                    throw err;
                },
            };
            chunk_writer.write_state(metadata, state.payload, baml.time.Instant.now()) catch (e) {
                let io: baml.errors.Io => throw trace_write_error(io),
            };
            false
        },
        let err_msg: ErrorMsg => {
            chunk_writer.write_error(err_msg.bytes) catch (e) {
                let io: baml.errors.Io => throw trace_write_error(io),
            };
            false
        },
        FinishMsg => {
            // Every state is written: mark the trace as finished.
            chunk_writer.finish() catch (e) {
                let io: baml.errors.Io => throw trace_write_error(io),
            };
            true
        },
    }
}

function worker_loop<M>(
    channel: baml.sync.Channel<WriterMessage<M>>,
    trace_file: root.BufferedWriter,
    owned_file: baml.fs.File,
) -> void throws root.TraceError {
    defer {
        channel.close();
        owned_file.close() catch (e) {
            baml.errors.Io => null,
        };
    }
    let chunk_writer = root.chunk.ChunkWriter.new(trace_file, channel) catch (e) {
        let io: baml.errors.Io => throw trace_write_error(io),
    };
    while (true) {
        let maybe_msg = chunk_writer.recv() catch (e) {
            let io: baml.errors.Io => throw trace_write_error(io),
        };
        let msg = maybe_msg ?? break;
        if (handle_worker_message(chunk_writer, msg)) {
            return;
        }
    }
    // Dropped without being finished: flush buffered states and leave unfinished.
    chunk_writer.flush() catch (e) {
        let io: baml.errors.Io => throw trace_write_error(io),
    };
}

function encode_state_metadata<M>(metadata: M) -> uint8array throws root.TraceError {
    let json_text = baml.json.stringify(metadata) catch (e) {
        baml.json.SerializationError => {
            throw root.TraceError.new(e.message).with_context("failed to encode trace state");
        },
    };
    let bytes = json_text.to_utf8();
    root.record.check_payload_length(bytes.length()) catch (e) {
        let io: baml.errors.Io => {
            throw root.TraceError.new(io.message).with_context("failed to encode trace state");
        },
    };
    bytes
}

function join_worker(worker: baml.future.Future<void, root.TraceError>) -> void
    throws root.TraceError
{
    (await worker) catch (e) {
        let p: baml.panics.UserPanic => {
            throw root.TraceError.new(`trace writer thread panicked: ${p.message}`);
        },
        let p: baml.panics.Panic => {
            throw root.TraceError.new(`trace writer thread panicked: ${p.to_string()}`);
        },
    }
}

function trace_write_error(err: baml.errors.Io) -> root.TraceError throws never {
    let context = if (root.is_storage_full_io(err)) {
        "try using `--output-path` to write traces outside of the temporary directory"
    } else {
        "failed to write to trace file"
    };
    root.TraceError.new(err.message).with_context(context)
}

function remove_file_best_effort(path: string) -> void throws never {
    baml.fs.remove(path) catch (e) {
        let io: baml.errors.Io => {
            root.warn(`failed to remove ${path}: ${io.message}`);
        },
    };
}

/// Creates `trace_path`, failing if any file or directory already exists there.
function create_new_trace(trace_path: string) -> baml.fs.File throws root.TraceError {
    baml.sync.atomic(CREATE_LOCK, () -> baml.fs.File {
        let already_exists = baml.fs.exists(trace_path) catch (e) {
            let io: baml.errors.Io => {
                throw root.TraceError.new(io.message)
                    .with_context(`failed to create ${trace_path}`);
            },
        };
        if (already_exists) {
            throw root.TraceError.new(
                `trace already exists at ${trace_path}. Use --output-path-overwrite to overwrite, or choose a different --output-path.`,
            );
        }
        baml.fs.open(trace_path, "w") catch (e) {
            let io: baml.errors.Io => {
                throw root.TraceError.new(io.message)
                    .with_context(`failed to create ${trace_path}`);
            },
            baml.errors.InvalidArgument => {
                throw root.TraceError.new(e.message).with_context(`failed to create ${trace_path}`);
            },
        }
    })
}

/// A short, collision-safe temporary sibling path, independent of the target's name.
function temp_path(run_path: string, n: int) -> string throws never {
    let pid = baml.sys.pid();
    let parent_opt = baml.path.parent(run_path);
    let parent = if (parent_opt != null && parent_opt.length() > 0) {
        parent_opt
    } else {
        "."
    };
    baml.path.join([parent, `.bombadil-${pid}-${n}.tmp`])
}

function next_temp_number() -> int throws never {
    baml.sync.atomic(TEMP_FILES_CREATED, () -> int {
        let n = TEMP_FILES_CREATED.count;
        TEMP_FILES_CREATED.count += 1;
        n
    })
}

/// Creates a new temporary sibling of `run_path` and returns `(temp_path, file)`.
/// Taken names are skipped rather than reused.
function create_temp(run_path: string) -> (string, baml.fs.File) throws root.TraceError {
    let attempt = 0;
    while (attempt < TEMP_ATTEMPTS_MAX) {
        let n = next_temp_number();
        let path = temp_path(run_path, n);
        let maybe_file = baml.sync.atomic(CREATE_LOCK, () -> baml.fs.File? {
            let already_exists = baml.fs.exists(path) catch (e) {
                let io: baml.errors.Io => {
                    throw root.TraceError.new(io.message).with_context(`failed to create ${path}`);
                },
            };
            if (already_exists) {
                return null;
            }
            baml.fs.open(path, "w") catch (e) {
                let io: baml.errors.Io => {
                    throw root.TraceError.new(io.message).with_context(`failed to create ${path}`);
                },
                baml.errors.InvalidArgument => {
                    throw root.TraceError.new(e.message).with_context(`failed to create ${path}`);
                },
            }
        });
        if let file: baml.fs.File = maybe_file {
            return (path, file);
        }
        attempt += 1;
    }
    throw root.TraceError.new(
        `failed to create a temporary trace file beside ${run_path}: the last ${TEMP_ATTEMPTS_MAX} names tried were taken`,
    );
}

// --- Tests ---

class WriterTestMetadata {
    n: int,
}

class Unencodable {
    fail: bool,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            if (self.fail) {
                throw baml.json.SerializationError {
                    message: "key must be a string",
                    path: "$",
                    reason: "map_key",
                };
            }
            {}
        }
    }
}

class FailsToEncode {
    message: string,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            throw baml.json.SerializationError {
                message: self.message,
                path: "$",
                reason: "unserializable",
            };
        }
    }
}

class PanicsToEncode {
    n: int?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws never {
            if let num: int = self.n {
                baml.sys.panic(`injected panic while encoding ${num}`);
            }
            baml.sys.panic("injected panic while encoding")
        }
    }
}

/// Fails to write, or only to flush.
class FailingWriter {
    fail_write: bool,

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int throws baml.errors.Io {
            if (self.fail_write) {
                throw baml.errors.Io {
                    message: "injected write failure",
                };
            }
            data.length()
        }

        function flush(self) -> null throws baml.errors.Io {
            throw baml.errors.Io {
                message: "injected flush failure",
            };
        }
    }
}

class DiskFullGate {
    entered: baml.sync.Channel<bool>,
    release: baml.sync.Channel<bool>,
}

const GATE_TIMEOUT: baml.time.Duration = baml.time.Duration.from_seconds(10);

/// Accepts the envelope, then refuses every write as if the disk were full.
class DiskFullWriter {
    accepted: int,
    refused: int,
    flushes: int,
    gate: DiskFullGate?,

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int throws baml.errors.Io {
            if (self.accepted + data.length() <= root.ENVELOPE_LEN) {
                self.accepted += data.length();
                return data.length();
            }
            self.refused += 1;
            throw baml.errors.Io {
                message: `disk full (refused write ${self.refused})`,
            };
        }

        function flush(self) -> null throws never {
            self.flushes += 1;
            if (self.flushes == 2) {
                if let gate: DiskFullGate = self.gate {
                    self.gate = null;
                    gate.entered.send(true) catch (e) {
                        baml.sync.ChannelClosed => baml.sys.panic("gate entered closed"),
                    };
                    gate.release.recv_timeout(GATE_TIMEOUT) catch (e) {
                        baml.errors.Timeout =>
                            baml.sys.panic("the test never released the writer thread"),
                        baml.sync.ChannelClosed =>
                            baml.sys.panic("the test closed the release gate"),
                    };
                }
            }
            null
        }
    }
}

class WriterTaskResult {
    ok: bool,
    error: string,
}

function spawn_concurrent_writer_task(
    run_path: string,
    driver: root.envelope.TraceDriver,
    overwrite: bool,
    states_count: int,
    ready: baml.sync.Channel<bool>,
    go: baml.sync.Channel<bool>,
) -> baml.future.Future<WriterTaskResult, never> throws never {
    spawn {
        ready.send(true) catch (e) {
            baml.sync.ChannelClosed => null,
        };
        go.recv() catch (e) {
            baml.sync.ChannelClosed => false,
        };
        {
            let writer = TraceFileWriter.create<WriterTestMetadata>(run_path, driver, overwrite);
            let base = root.envelope.driver_to_code(driver) * 100;
            let n = 0;
            while (n < states_count) {
                writer.write_state(WriterTestMetadata { n: base + n }, null);
                n += 1;
            }
            writer.finish();
            WriterTaskResult {
                ok: true,
                error: "",
            }
        } catch (e) {
            let err: root.TraceError => WriterTaskResult {
                ok: false,
                error: err.to_string(),
            },
        }
    }
}

function run_concurrent_writers(overwrite: bool) -> void
    throws root.TraceError | baml.errors.Io | baml.errors.InvalidArgument
{
    let states_count = 10;
    let directory = baml.fs.make_temp_dir("bombadil-conc-");
    defer {
        baml.fs.remove_dir_all(directory) catch (e) {
            baml.errors.Io => null,
        };
    }
    let ready: baml.sync.Channel<bool> = baml.sync.Channel.bounded(2);
    let go: baml.sync.Channel<bool> = baml.sync.Channel.bounded(2);
    let drivers: root.envelope.TraceDriver[] = [
        root.envelope.TraceDriverTerminal {},
        root.envelope.TraceDriverBrowser {},
    ];
    let run_path = baml.path.join([directory, root.TRACE_FILE_NAME]);

    let tasks: baml.future.Future<WriterTaskResult, never>[] = drivers.map((driver) -> {
        spawn_concurrent_writer_task(run_path, driver, overwrite, states_count, ready, go)
    });

    // Release both tasks together like a 2-party barrier.
    ready.recv() catch (e) {
        baml.sync.ChannelClosed => false,
    };
    ready.recv() catch (e) {
        baml.sync.ChannelClosed => false,
    };
    go.send(true) catch (e) {
        baml.sync.ChannelClosed => null,
    };
    go.send(true) catch (e) {
        baml.sync.ChannelClosed => null,
    };

    let results: WriterTaskResult[] = await baml.future.all(tasks);

    let reader = root.reader.open_trace<WriterTestMetadata>(run_path);
    defer {
        reader.close();
    }
    let driver = reader.driver;
    let states = reader.collect_states();
    assert.is_true(reader.finished());
    let first = root.envelope.driver_to_code(driver) * 100;
    let expected: int[] = [];
    let i = 0;
    while (i < states_count) {
        expected.push(first + i);
        i += 1;
    }
    assert.equal(states.map((s) -> { s.metadata.n }), expected);
    assert.equal(root.list_dir_names(directory), [root.TRACE_FILE_NAME]);

    let published = if (driver == drivers[0]) { 0 } else { 1 };
    assert.is_true(results[published].ok);
    let other = results[1 - published];
    if (overwrite) {
        assert.is_true(other.ok);
    } else {
        assert.is_true(!other.ok);
        assert.contains(other.error, "already exists");
    }
}

testset "writer" {
    test "written_states_reach_the_file_without_finishing" {
        let directory = baml.fs.make_temp_dir("bombadil-flush-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        defer {
            writer.close();
        }
        // The envelope is there before any state.
        let check_env = root.reader.open_trace<WriterTestMetadata>(path);
        check_env.close();

        writer.write_state(WriterTestMetadata { n: 0 }, null);
        // The writer flushes once it is idle; wait for that.
        let started = baml.time.Instant.now();
        let limit = baml.time.Duration.from_seconds(10);
        let count = 0;
        while (count == 0) {
            let reader = root.reader.open_trace<WriterTestMetadata>(path);
            count = reader.collect_states().length();
            reader.close();
            if (count == 0) {
                assert.is_true(started.elapsed().to_nanoseconds() < limit.to_nanoseconds());
                baml.sys.sleep(baml.time.Duration.from_milliseconds(10));
            }
        }
        assert.equal(count, 1)
    }

    test "reports_failures_to_write" {
        let directory = baml.fs.make_temp_dir("bombadil-fail-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer =
            TraceFileWriter.create<Unencodable>(path, root.envelope.TraceDriverTerminal {}, false);
        writer.write_state(Unencodable { fail: false }, null);
        writer.write_state(Unencodable { fail: true }, null);

        let err = {
            writer.finish();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "failed to encode trace state");

        let second_finish_failed = {
            writer.finish();
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(second_finish_failed);

        // The state before the failure is kept, but the trace isn't finished.
        let reader = root.reader.open_trace<baml.json.json>(path);
        defer {
            reader.close();
        }
        assert.equal(reader.collect_states().length(), 1);
        assert.is_true(!reader.finished())
    }

    test "drop_logs_only_failures_not_returned_already" {
        root.begin_warning_capture();
        defer {
            root.end_warning_capture();
        }
        let directory = baml.fs.make_temp_dir("bombadil-drop-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let w1 = TraceFileWriter.create<FailsToEncode>(
            baml.path.join([directory, "reported"]),
            root.envelope.TraceDriverTerminal {},
            false,
        );
        w1.write_state(
            FailsToEncode {
                message: "drop-test-reported",
            },
            null,
        );
        let w1_failed = {
            w1.finish();
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(w1_failed);
        w1.close();
        assert.is_true(!root.warned("drop-test-reported"));

        let w2 = TraceFileWriter.create<FailsToEncode>(
            baml.path.join([directory, "unreported"]),
            root.envelope.TraceDriverTerminal {},
            false,
        );
        w2.write_state(
            FailsToEncode {
                message: "drop-test-unreported",
            },
            null,
        );
        w2.close();
        assert.is_true(root.warned("drop-test-unreported"))
    }

    test "drop_writes_queued_states_without_end" {
        let directory = baml.fs.make_temp_dir("bombadil-queued-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        let count = 4 * PENDING_STATES_MAX;
        let n = 0;
        while (n < count) {
            let payload: uint8array? = if (n % 3 == 0) {
                root.repeat_byte(n & 0xFF, 1000 + n)
            } else {
                null
            };
            writer.write_state(WriterTestMetadata { n: n }, payload);
            n += 1;
        }
        // Without `finish`, as on a panic or early return.
        writer.close();

        let reader = root.reader.open_trace<WriterTestMetadata>(path);
        defer {
            reader.close();
        }
        let states = reader.collect_states();
        assert.is_true(!reader.finished());
        assert.equal(states.length(), count);
        let i = 0;
        while (i < count) {
            assert.equal(states[i].metadata, WriterTestMetadata { n: i });
            let expected_payload: uint8array? = if (i % 3 == 0) {
                root.repeat_byte(i & 0xFF, 1000 + i)
            } else {
                null
            };
            assert.equal(states[i].payload, expected_payload);
            i += 1;
        }
        assert.is_true(true)
    }

    test "reports_the_message_of_a_writer_thread_panic" {
        let cases: (int?, string)[] = [
            (null, "injected panic while encoding"),
            (1, "injected panic while encoding 1"),
        ];
        for (let pair in cases) {
            let directory = baml.fs.make_temp_dir("bombadil-panic-");
            defer {
                baml.fs.remove_dir_all(directory) catch (e) {
                    baml.errors.Io => null,
                };
            }
            let writer = TraceFileWriter.create<PanicsToEncode>(
                baml.path.join([directory, root.TRACE_FILE_NAME]),
                root.envelope.TraceDriverTerminal {},
                false,
            );
            writer.write_state(PanicsToEncode { n: pair.0 }, null);
            let err = {
                writer.finish();
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.contains(err, pair.1);
        }
        assert.is_true(true)
    }

    test "concurrent_writers_keep_their_own_traces" {
        for (let overwrite in [false, true]) {
            let iter = 0;
            while (iter < 20) {
                run_concurrent_writers(overwrite);
                iter += 1;
            }
        }
        assert.is_true(true)
    }

    test "keeps_failing_after_a_failed_write" {
        let directory = baml.fs.make_temp_dir("bombadil-keepfail-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let writer = TraceFileWriter.create<Unencodable>(
            baml.path.join([directory, root.TRACE_FILE_NAME]),
            root.envelope.TraceDriverTerminal {},
            false,
        );
        writer.write_state(Unencodable { fail: true }, null);

        let started = baml.time.Instant.now();
        let limit = baml.time.Duration.from_seconds(10);
        let first_err = "";
        while (first_err == "") {
            first_err = {
                writer.write_state(Unencodable { fail: true }, null);
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            if (first_err == "") {
                assert.is_true(started.elapsed().to_nanoseconds() < limit.to_nanoseconds());
                baml.sys.sleep(baml.time.Duration.from_milliseconds(1));
            }
        }

        let err2 = {
            writer.write_state(Unencodable { fail: true }, null);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        let err3 = {
            writer.finish();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        let err4 = {
            writer.finish();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        for (let msg in [first_err, err2, err3, err4]) {
            assert.contains(msg, "failed to encode trace state");
        }
        assert.is_true(true)
    }

    test "create_leaves_no_file_for_an_invalid_driver" {
        let directory = baml.fs.make_temp_dir("bombadil-baddriver-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let run_path = baml.path.join([directory, "run"]);
        let bad_drivers: root.envelope.TraceDriver[] = [
            root.envelope.TraceDriverUnknown { code: 0 },
            root.envelope.TraceDriverUnknown { code: 2 },
        ];
        for (let driver in bad_drivers) {
            let err = {
                TraceFileWriter.create<WriterTestMetadata>(run_path, driver, false);
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.contains(err, "invalid trace driver code");
            assert.is_true(!baml.fs.exists(run_path));
        }
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            run_path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        writer.finish();
        assert.is_true(baml.fs.exists(run_path))
    }

    test "refuses_oversized_payloads_up_front" {
        let directory = baml.fs.make_temp_dir("bombadil-oversize-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        let payload = uint8array.zeroes(root.RECORD_PAYLOAD_BYTES_MAX + 1);
        let err = {
            writer.write_state(WriterTestMetadata { n: 0 }, payload);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "too large");
        writer.finish();
        let reader = root.reader.open_trace<WriterTestMetadata>(path);
        defer {
            reader.close();
        }
        assert.equal(reader.collect_states().length(), 0)
    }

    test "refuses_to_overwrite_unless_asked" {
        let directory = baml.fs.make_temp_dir("bombadil-overwrite-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let trace_path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let w1 = TraceFileWriter.create<WriterTestMetadata>(
            trace_path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        w1.write_state(WriterTestMetadata { n: 1 }, null);
        w1.finish();
        let original = root.read_file_bytes(trace_path);

        let err = {
            TraceFileWriter.create<WriterTestMetadata>(
                trace_path,
                root.envelope.TraceDriverBrowser {},
                false,
            );
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "already exists");
        assert.equal(root.read_file_bytes(trace_path), original);

        let w2 = TraceFileWriter.create<WriterTestMetadata>(
            trace_path,
            root.envelope.TraceDriverBrowser {},
            true,
        );
        w2.write_state(WriterTestMetadata { n: 2 }, null);
        w2.finish();
        assert.equal(root.list_dir_names(directory), [root.TRACE_FILE_NAME]);

        let reader = root.reader.open_trace<WriterTestMetadata>(trace_path);
        defer {
            reader.close();
        }
        assert.equal(reader.driver, root.envelope.TraceDriverBrowser {});
        assert.equal(reader.collect_states().map((s) -> { s.metadata.n }), [2]);
        assert.is_true(reader.finished())
    }

    test "reports_failures_when_the_disk_is_full" {
        root.begin_warning_capture();
        defer {
            root.end_warning_capture();
        }
        let directory = baml.fs.make_temp_dir("bombadil-diskfull-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }

        // Case 1: no states -> flush after END fails.
        let w0 = TraceFileWriter.create_with<WriterTestMetadata>(
            baml.path.join([directory, "small-0"]),
            root.envelope.TraceDriverTerminal {},
            false,
            (_f: baml.fs.File) -> baml.io.Write {
                DiskFullWriter {
                    accepted: 0,
                    refused: 0,
                    flushes: 0,
                    gate: null,
                }
            },
        );
        let err0 = {
            w0.finish();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err0, "--output-path");

        // Case 2: hold worker in its first flush while queueing 3 small states.
        let gate2 = DiskFullGate {
            entered: baml.sync.Channel.bounded(1),
            release: baml.sync.Channel.bounded(1),
        };
        let w2 = TraceFileWriter.create_with<WriterTestMetadata>(
            baml.path.join([directory, "small-3"]),
            root.envelope.TraceDriverTerminal {},
            false,
            (_f: baml.fs.File) -> baml.io.Write {
                DiskFullWriter {
                    accepted: 0,
                    refused: 0,
                    flushes: 0,
                    gate: gate2,
                }
            },
        );
        gate2.entered.recv_timeout(GATE_TIMEOUT);
        for (let n in [0, 1, 2]) {
            w2.write_state(WriterTestMetadata { n: n }, null);
        }
        gate2.release.send(true);
        let err2 = {
            w2.finish();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err2, "--output-path");

        // Case 3: large state fails on write 1.
        let w3 = TraceFileWriter.create_with<WriterTestMetadata>(
            baml.path.join([directory, "large"]),
            root.envelope.TraceDriverTerminal {},
            false,
            (_f: baml.fs.File) -> baml.io.Write {
                DiskFullWriter {
                    accepted: 0,
                    refused: 0,
                    flushes: 0,
                    gate: null,
                }
            },
        );
        w3.write_state(WriterTestMetadata { n: 0 }, uint8array.zeroes(9 * 1024));
        let err3 = {
            w3.finish();
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err3, "--output-path");
        assert.contains(err3, "refused write 1)");

        // Case 4: dropped writer flushes queued state and logs the disk-full failure.
        let gate4 = DiskFullGate {
            entered: baml.sync.Channel.bounded(1),
            release: baml.sync.Channel.bounded(1),
        };
        let w4 = TraceFileWriter.create_with<WriterTestMetadata>(
            baml.path.join([directory, "dropped"]),
            root.envelope.TraceDriverTerminal {},
            false,
            (_f: baml.fs.File) -> baml.io.Write {
                DiskFullWriter {
                    accepted: 0,
                    refused: 0,
                    flushes: 0,
                    gate: gate4,
                }
            },
        );
        gate4.entered.recv_timeout(GATE_TIMEOUT);
        w4.write_state(WriterTestMetadata { n: 0 }, null);
        if let ch: baml.sync.Channel<WriterMessage<WriterTestMetadata>> = w4.channel {
            ch.close();
            w4.channel = null;
        }
        gate4.release.send(true);
        w4.close();
        assert.is_true(root.warned("disk full (refused write 1)"))
    }

    test "arbitrary_files_and_numbered_siblings_round_trip" {
        let directory = baml.fs.make_temp_dir("bombadil-num-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let base = baml.path.join([directory, "run.custom"]);
        for (let n in [0, 1, 2]) {
            let path = root.numbered_trace_path(base, n);
            assert.equal(path, baml.path.join([directory, `run-${n}.custom`]));
            let writer = TraceFileWriter.create<WriterTestMetadata>(
                path,
                root.envelope.TraceDriverBrowser {},
                false,
            );
            writer.write_state(WriterTestMetadata { n: n }, null);
            writer.finish();

            let reader = root.reader.open_trace<WriterTestMetadata>(path);
            let first = reader.next_state() ?? baml.sys.panic("expected state");
            reader.close();
            assert.equal(first.metadata.n, n);

            let dup_err = {
                TraceFileWriter.create<WriterTestMetadata>(
                    path,
                    root.envelope.TraceDriverBrowser {},
                    false,
                );
                false
            } catch (e) {
                root.TraceError => true,
            };
            assert.is_true(dup_err);

            let before = root.read_file_bytes(path);
            let fail_overwrite = {
                TraceFileWriter.create_with<WriterTestMetadata>(
                    path,
                    root.envelope.TraceDriverBrowser {},
                    true,
                    (_f: baml.fs.File) -> baml.io.Write { FailingWriter { fail_write: true } },
                );
                false
            } catch (e) {
                root.TraceError => true,
            };
            assert.is_true(fail_overwrite);
            assert.equal(root.read_file_bytes(path), before);
        }
        assert.equal(root.list_dir_names(directory), [
            "run-0.custom",
            "run-1.custom",
            "run-2.custom",
        ]);
        let dir_err = {
            TraceFileWriter.create<WriterTestMetadata>(
                directory,
                root.envelope.TraceDriverBrowser {},
                false,
            );
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(dir_err);

        let missing = baml.path.join([directory, "missing"]);
        let missing_err = {
            TraceFileWriter.create<WriterTestMetadata>(
                baml.path.join([missing, "run.bin"]),
                root.envelope.TraceDriverBrowser {},
                true,
            );
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(missing_err);
        assert.is_true(!baml.fs.exists(missing));

        // Bare filenames must stage beside that filename, not inside it.
        assert.equal(baml.path.parent(temp_path("run.custom", 7)), ".");
        assert.equal(root.numbered_trace_path("run", 3), "run-3")
    }

    test "overwrites_a_trace_with_a_name_max_length_filename" {
        let directory = baml.fs.make_temp_dir("bombadil-namemax-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let xs: string[] = [];
        let i = 0;
        while (i < 255) {
            xs.push("x");
            i += 1;
        }
        let name = xs.join("");
        let path = baml.path.join([directory, name]);
        let cases: (int, bool)[] = [(1, false), (2, true)];
        for (let pair in cases) {
            let writer = TraceFileWriter.create<WriterTestMetadata>(
                path,
                root.envelope.TraceDriverTerminal {},
                pair.1,
            );
            writer.write_state(WriterTestMetadata { n: pair.0 }, null);
            writer.finish();
            let reader = root.reader.open_trace<WriterTestMetadata>(path);
            let states = reader.collect_states();
            assert.equal(states.length(), 1);
            assert.equal(states[0].metadata.n, pair.0);
            assert.is_true(reader.finished());
            reader.close();
            assert.equal(root.list_dir_names(directory), [name]);
        }
        assert.is_true(true)
    }

    test "create_leaves_nothing_behind_if_it_fails" {
        let directory = baml.fs.make_temp_dir("bombadil-cleanup-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let trace_path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        for (let fail_write in [true, false]) {
            let err = {
                TraceFileWriter.create_with<WriterTestMetadata>(
                    trace_path,
                    root.envelope.TraceDriverTerminal {},
                    false,
                    (_f: baml.fs.File) -> baml.io.Write {
                        FailingWriter {
                            fail_write: fail_write,
                        }
                    },
                );
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.contains(err, "injected");
            assert.equal(root.list_dir_names(directory), []);
        }

        // An existing trace survives a failed overwrite.
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            trace_path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        writer.write_state(WriterTestMetadata { n: 7 }, null);
        writer.finish();
        let original = root.read_file_bytes(trace_path);
        for (let fail_write in [true, false]) {
            let failed = {
                TraceFileWriter.create_with<WriterTestMetadata>(
                    trace_path,
                    root.envelope.TraceDriverTerminal {},
                    true,
                    (_f: baml.fs.File) -> baml.io.Write {
                        FailingWriter {
                            fail_write: fail_write,
                        }
                    },
                );
                false
            } catch (e) {
                root.TraceError => true,
            };
            assert.is_true(failed);
            assert.equal(root.list_dir_names(directory), [root.TRACE_FILE_NAME]);
            assert.equal(root.read_file_bytes(trace_path), original);
        }

        // A failed rename over an existing directory leaves it as it was.
        let dir2 = baml.fs.make_temp_dir("bombadil-renamefail-");
        defer {
            baml.fs.remove_dir_all(dir2) catch (e) {
                baml.errors.Io => null,
            };
        }
        let trace_dir = baml.path.join([dir2, root.TRACE_FILE_NAME]);
        baml.fs.mkdir(trace_dir, baml.fs.MkdirOptions { recursive: false });
        let kept = baml.path.join([trace_dir, "kept"]);
        baml.fs.write_bytes(kept, b"kept");
        let rename_failed = {
            TraceFileWriter.create<WriterTestMetadata>(
                trace_dir,
                root.envelope.TraceDriverTerminal {},
                true,
            );
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(rename_failed);
        assert.equal(root.list_dir_names(dir2), [root.TRACE_FILE_NAME]);
        assert.equal(root.read_file_bytes(kept), b"kept")
    }

    test "create_skips_taken_temporary_names" {
        let directory = baml.fs.make_temp_dir("bombadil-tempskip-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let trace_path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let next = baml.sync.atomic(TEMP_FILES_CREATED, () -> int { TEMP_FILES_CREATED.count });
        let taken = [
            temp_path(trace_path, next),
            temp_path(trace_path, next + 1),
            temp_path(trace_path, next + 2),
        ];
        for (let path in taken) {
            baml.fs.write_bytes(path, b"taken");
        }
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            trace_path,
            root.envelope.TraceDriverTerminal {},
            true,
        );
        writer.write_state(WriterTestMetadata { n: 0 }, null);
        writer.finish();
        for (let path in taken) {
            assert.equal(root.read_file_bytes(path), b"taken");
            baml.fs.remove(path);
        }
        assert.equal(root.list_dir_names(directory), [root.TRACE_FILE_NAME]);
        let reader = root.reader.open_trace<WriterTestMetadata>(trace_path);
        defer {
            reader.close();
        }
        assert.equal(reader.collect_states().length(), 1);
        assert.is_true(reader.finished())
    }

    test "write_error_rejects_unserializable_and_roundtrips_valid_error" {
        let directory = baml.fs.make_temp_dir("bombadil-werr-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        writer.write_state(WriterTestMetadata { n: 42 }, b"snap");
        let encode_err = {
            writer.write_error(FailsToEncode { message: "bad err" });
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(encode_err, "failed to encode trace error");
        // Writer remains usable after a synchronous write_error encoding failure.
        writer.write_error("stalled after action");
        writer.finish();

        let reader = root.reader.open_trace<WriterTestMetadata>(path);
        defer {
            reader.close();
        }
        let states = reader.collect_states();
        assert.equal(states.length(), 1);
        assert.equal(states[0].metadata, WriterTestMetadata { n: 42 });
        assert.equal(states[0].payload, b"snap");
        assert.is_true(reader.finished());
        assert.equal(reader.error<string>(), "stalled after action")
    }

    test "rejects_write_state_and_write_error_after_finish" {
        let directory = baml.fs.make_temp_dir("bombadil-afterfin-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = TraceFileWriter.create<WriterTestMetadata>(
            path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        writer.finish();

        let state_err = {
            writer.write_state(WriterTestMetadata { n: 1 }, null);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(state_err, "already finished");

        let err_err = {
            writer.write_error("late error");
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_err, "already finished")
    }

    test "roundtrips_bombadil_schema_trace_entries" {
        let directory = baml.fs.make_temp_dir("bombadil-schema-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
        let writer = TraceFileWriter.create<bombadil_schema.TraceEntry<string, string>>(
            path,
            root.envelope.TraceDriverTerminal {},
            false,
        );
        let entry0 = bombadil_schema.TraceEntry<string, string> {
            timestamp: bombadil_schema.Time.from_micros(1000),
            action: "press_enter",
            state: "booted",
            violations: [],
            snapshots: [
                bombadil_schema.Snapshot {
                    index: 0,
                    name: "title",
                    value: "hello",
                    time: bombadil_schema.Time.from_micros(1000),
                    excluded: false,
                },
            ],
        };
        let entry1 = bombadil_schema.TraceEntry<string, string> {
            timestamp: bombadil_schema.Time.from_micros(2500),
            action: null,
            state: "ready",
            violations: [],
            snapshots: [],
        };
        writer.write_state(entry0, b"frame-0");
        writer.write_state(entry1, null);
        writer.finish();

        let reader = root.reader.open_trace<bombadil_schema.TraceEntry<string, string>>(path);
        defer {
            reader.close();
        }
        let read = reader.collect_states();
        assert.is_true(reader.finished());
        assert.equal(read.length(), 2);
        assert.equal(read[0].metadata, entry0);
        assert.equal(read[0].payload, b"frame-0");
        assert.equal(read[1].metadata, entry1);
        assert.equal(read[1].payload, null)
    }
}
