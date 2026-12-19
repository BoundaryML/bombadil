// External driver and session speaking the newline-delimited JSON + binary blob
// protocol over child process stdio.
// Port of `lib/bombadil-rpc/src/driver.rs`.

/// How long a driver may take to start and send `initialized`.
const HANDSHAKE_TIMEOUT: baml.time.Duration = baml.time.Duration.from_seconds(60n);

/// How long a driver may take to exit after `terminate` before it's killed.
const TERMINATE_TIMEOUT: baml.time.Duration = baml.time.Duration.from_seconds(5n);

/// Maximum JSON line length in bytes (16 MiB), excluding newline and binary payload.
const MAX_LINE: int = 16 * 1024 * 1024;

const _PNG_SIGNATURE: uint8array = b"\x89PNG\r\n\x1a\n";
const _JPEG_SIGNATURE: uint8array = b"\xff\xd8\xff";
const _POLL_STEP: baml.time.Duration = baml.time.Duration.from_milliseconds(25n);
const _SHUTDOWN_POLL_STEP: baml.time.Duration = baml.time.Duration.from_milliseconds(10n);
const _STOP_GROUP_POLL_STEP: baml.time.Duration = baml.time.Duration.from_milliseconds(20n);
const _FAST_WRITE_WAIT: baml.time.Duration = baml.time.Duration.from_milliseconds(5n);
const _IO_POLLER_KICKED: bombadil.driver.AtomicBool = bombadil.driver.AtomicBool { _value: false };

function _saturating_duration_since(
    later: baml.time.Instant,
    earlier: baml.time.Instant,
) -> baml.time.Duration throws never {
    let diff = later - earlier;
    if (diff.to_nanoseconds() < 0n) {
        baml.time.Duration.from_nanoseconds(0n)
    } else {
        diff
    }
}

function _min_duration(a: baml.time.Duration, b: baml.time.Duration) -> baml.time.Duration
    throws never
{
    if (a.to_nanoseconds() <= b.to_nanoseconds()) {
        a
    } else {
        b
    }
}

function _concat_chunks(chunks: uint8array[], total: int) -> uint8array throws never {
    if (total == 0 || chunks.length() == 0) {
        return b"";
    }
    if (chunks.length() == 1) {
        return chunks[0];
    }
    let out = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`invalid chunk total: ${e.message}`),
    };
    let offset = 0;
    for (let chunk in chunks) {
        let i = 0;
        let n = chunk.length();
        while (i < n) {
            out[offset + i] = chunk[i];
            i += 1;
        }
        offset += n;
    }
    out
}

function _starts_with_bytes(bytes: uint8array, prefix: uint8array) -> bool throws never {
    let plen = prefix.length();
    if (bytes.length() < plen) {
        return false;
    }
    let i = 0;
    while (i < plen) {
        if (bytes[i] != prefix[i]) {
            return false;
        }
        i += 1;
    }
    true
}

function _format_exit_status(exit: baml.sys.ProcessExit) -> string throws never {
    if let sig: int = exit.signal {
        `signal: ${sig}`
    } else {
        `exit status: ${exit.exit_code}`
    }
}

function _format_duration_debug(d: baml.time.Duration) -> string throws never {
    let ns = d.to_nanoseconds();
    if (ns % 1_000_000_000n == 0n) {
        `${ns / 1_000_000_000n}s`
    } else if (ns % 1_000_000n == 0n) {
        `${ns / 1_000_000n}ms`
    } else {
        `${ns / 1_000n}us`
    }
}

function _screenshot_length(blob: root.protocol.Blob) -> int throws bombadil.driver.DriverError {
    let name = blob.name;
    let media_type = blob.media_type;
    if (!root.protocol.BLOB_MEDIA_TYPES.includes(media_type)) {
        throw bombadil.driver.DriverError.new(
            `blob \`${name}\` is ${media_type}, but protocol version ${root.protocol.PROTOCOL_VERSION} only allows ${root.protocol.BLOB_MEDIA_TYPES.join(" or ")}`,
        );
    }
    // Checked before allocating, since the length is the driver's claim.
    let max_bytes = bombadil_trace.RECORD_PAYLOAD_BYTES_MAX + 0n;
    if (blob.bytes < 0n || blob.bytes > max_bytes) {
        throw bombadil.driver.DriverError.new(`blob \`${name}\` exceeds the trace payload limit`);
    }
    blob.bytes.to_int() catch (e) {
        baml.errors.InvalidArgument => throw bombadil.driver.DriverError.new(
            `blob \`${name}\` exceeds the trace payload limit`,
        ),
    }
}

function _check_signature(blob: root.protocol.Blob, bytes: uint8array) -> void
    throws bombadil.driver.DriverError
{
    let name = blob.name;
    if (blob.media_type == "image/png" && !_starts_with_bytes(bytes, _PNG_SIGNATURE)) {
        throw bombadil.driver.DriverError.new(`blob \`${name}\` is not a PNG image`);
    }
    if (blob.media_type == "image/jpeg" && !_starts_with_bytes(bytes, _JPEG_SIGNATURE)) {
        throw bombadil.driver.DriverError.new(`blob \`${name}\` is not a JPEG image`);
    }
}

/// A state observed from an external driver.
class ExternalState {
    timestamp: baml.time.Instant,
    value: baml.json.json,
    screenshot_png: uint8array?,
    /// `false` if the driver reported the state before the app settled.
    settled: bool,
    /// Why the driver didn't perform the action before this state.
    not_applied: string?,

    implements bombadil.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.from_system_time(self.timestamp)
        }
    }
}

/// A message from the driver, with the screenshot that followed it.
class Received {
    message: root.protocol.DriverMessage,
    screenshot_png: uint8array?,
}

/// Small buffered byte reader over any `baml.io.Read`, used for framing tests
/// with arbitrary buffer capacities.
class BufferedByteReader {
    _reader: baml.io.Read,
    _capacity: int,
    _buf: uint8array,
    _pos: int,

    function with_capacity(capacity: int, reader: baml.io.Read) -> BufferedByteReader throws never {
        BufferedByteReader {
            _reader: reader,
            _capacity: if (capacity > 0) { capacity } else { 1 },
            _buf: b"",
            _pos: 0,
        }
    }

    function fill_buf(self) -> uint8array throws bombadil.driver.DriverError {
        if (self._pos < self._buf.length()) {
            return self._buf.slice(self._pos, self._buf.length());
        }
        let chunk = self._reader.read(self._capacity) catch (e) {
            let io: baml.errors.Io => throw bombadil.driver.DriverError.new(io.message),
        };
        let bytes = chunk ?? b"";
        self._buf = bytes;
        self._pos = 0;
        bytes
    }

    function consume(self, count: int) -> void throws never {
        self._pos += count;
        if (self._pos >= self._buf.length()) {
            self._buf = b"";
            self._pos = 0;
        }
    }
}

/// At most one frame is in progress. A runner poll can end in the middle
/// of a UTF-8 code point or anywhere in the binary payload.
class Frame {
    _line_chunks: uint8array[],
    _line_len: int,
    _blob_message: root.protocol.DriverMessage?,
    _blob_length: int,
    _blob_chunks: uint8array[],
    _blob_len: int,

    function default() -> Frame throws never {
        Frame {
            _line_chunks: [],
            _line_len: 0,
            _blob_message: null,
            _blob_length: 0,
            _blob_chunks: [],
            _blob_len: 0,
        }
    }

    function has_partial(self) -> bool throws never {
        self._line_len > 0 || self._blob_message != null
    }

    /// Consumes a prefix of `bytes` into the in-progress frame.
    /// Returns `(received, consumed_count)`.
    function _consume_bytes(self, bytes: uint8array) -> (Received?, int)
        throws bombadil.driver.DriverError
    {
        if let blob_msg: root.protocol.DriverMessage = self._blob_message {
            let need = self._blob_length - self._blob_len;
            let n = if (bytes.length() < need) {
                bytes.length()
            } else {
                need
            };
            if (n > 0) {
                self._blob_chunks.push(bytes.slice(0, n));
                self._blob_len += n;
            }
            if (self._blob_len < self._blob_length) {
                return (null, n);
            }
            let data = _concat_chunks(self._blob_chunks, self._blob_len);
            self._blob_message = null;
            self._blob_length = 0;
            self._blob_chunks = [];
            self._blob_len = 0;
            if let st: root.protocol.DriverMessageState = blob_msg.kind {
                _check_signature(st.blobs[0], data);
            }
            return (
                Received {
                    message: blob_msg,
                    screenshot_png: data,
                },
                n,
            );
        }

        let end = bytes.index_of(10); // '\n'
        let n = end ?? bytes.length();
        if (self._line_len + n > MAX_LINE) {
            throw bombadil.driver.DriverError.new("driver JSON exceeds 16 MiB");
        }
        if (n > 0) {
            self._line_chunks.push(bytes.slice(0, n));
            self._line_len += n;
        }
        let consumed = n + if (end != null) { 1 } else { 0 };
        if (end == null) {
            return (null, consumed);
        }

        let raw_line = _concat_chunks(self._line_chunks, self._line_len);
        self._line_chunks = [];
        self._line_len = 0;

        let line = string.from_utf8(raw_line) catch (e) {
            baml.errors.InvalidArgument => throw bombadil.driver.DriverError.new(e.message),
        };
        let normalized = stdx.json.replace_lone_surrogates(line);
        let effective = normalized ?? line;
        let message = baml.json.decode<root.protocol.DriverMessage>(effective) catch (e) {
            baml.json.ParseError =>
                throw bombadil.driver.DriverError.new(`invalid message from driver: ${e.message}`),
            baml.json.DecodeError =>
                throw bombadil.driver.DriverError.new(`invalid message from driver: ${e.message}`),
        };

        if let st: root.protocol.DriverMessageState = message.kind {
            if (st.blobs.length() > root.protocol.BLOBS_MAX) {
                throw bombadil.driver.DriverError.new(
                    `driver sent ${st.blobs.length()} blobs with a state, but protocol version ${root.protocol.PROTOCOL_VERSION} allows at most ${root.protocol.BLOBS_MAX}`,
                );
            }
            if (st.blobs.length() == 1) {
                let blob = st.blobs[0];
                let length = _screenshot_length(blob);
                if (length == 0) {
                    _check_signature(blob, b"");
                }
                self._blob_message = message;
                self._blob_length = length;
                self._blob_chunks = [];
                self._blob_len = 0;
                return (null, consumed);
            }
        }

        (
            Received {
                message: message,
                screenshot_png: null,
            },
            consumed,
        )
    }

    /// Reads one chunk from `reader` and advances the current frame.
    /// Throws if `reader` is at EOF.
    function read(self, reader: BufferedByteReader) -> Received?
        throws bombadil.driver.DriverError
    {
        let bytes = reader.fill_buf();
        if (bytes.length() == 0) {
            throw bombadil.driver.DriverError.new("driver closed its stdout within a frame");
        }
        let (let received, let consumed) = self._consume_bytes(bytes);
        reader.consume(consumed);
        received
    }
}

class _StdoutChunk {
    bytes: uint8array,
}

class _StdoutEof {}

class _StdoutErr {
    message: string,
}

type _StdoutEvent = _StdoutChunk | _StdoutEof | _StdoutErr;

function _spawn_stdout_reader(
    stdout: baml.sys.ReadPipe,
    ch: baml.sync.Channel<_StdoutEvent>,
) -> baml.future.Future<void, never> throws never {
    spawn {
        while (true) {
            let chunk: uint8array? = stdout.read(65536) catch (e) {
                let io: baml.errors.Io => {
                    ch.send(_StdoutErr {
                        message: io.message,
                    }) catch (ce) {
                        baml.sync.ChannelClosed => null,
                    };
                    ch.close();
                    return;
                },
            };
            if let bytes: uint8array = chunk {
                if (bytes.length() > 0) {
                    ch.send(_StdoutChunk { bytes: bytes }) catch (ce) {
                        baml.sync.ChannelClosed => return,
                    };
                }
            } else {
                ch.send(_StdoutEof {}) catch (ce) {
                    baml.sync.ChannelClosed => null,
                };
                ch.close();
                return;
            }
        }
    }
}

function _write_all_pipe(pipe: baml.sys.WritePipe, data: uint8array) -> void throws baml.errors.Io {
    let offset = 0;
    let total = data.length();
    while (offset < total) {
        let slice = if (offset == 0) {
            data
        } else {
            data.slice(offset, total)
        };
        let n = pipe.write_some(slice);
        if (n <= 0) {
            throw baml.errors.Io {
                message: "driver stopped reading",
            };
        }
        offset += n;
    }
    pipe.flush();
}

/// Runs an external driver program, one process per session.
class ExternalDriver {
    interrupted: bombadil.driver.AtomicBool,
    /// A test or campaign limit can expire before the driver initializes.
    deadline: baml.time.Instant?,
    specification_bundle: string,
    program: string,
    arguments: string[],

    function _start(
        self,
        run_id: bombadil.driver.RunId,
        deadline: baml.time.Instant?,
    ) -> ExternalSession throws bombadil.driver.DriverError | bombadil.driver.SessionDeadline {
        if (self.interrupted.load()) {
            throw bombadil.driver.DriverError.new("driver initialization interrupted");
        }
        let extractor =
            bombadil.specification.extract.SnapshotExtractor.initialize(self.specification_bundle);
        let env: map<string, string?> = { "BOMBADIL_RUN_ID": run_id.to_string() };
        baml.sync.atomic(_IO_POLLER_KICKED, () -> void {
            if (!_IO_POLLER_KICKED._value) {
                _IO_POLLER_KICKED._value = true;
                // Work around a BAML native scheduler startup race where an idle worker
                // may already be parked in `timer_parker.park_timeout` for a long timer
                // before `std_process` registers `GLOBAL_IO_POLLER_OPS`. Arming a short
                // timer *before* the first `subprocess` unparks `timer_parker` while the
                // poller is still unregistered, and the trailing 5ms timer guarantees
                // `park_timeout` expires promptly after registration so a worker enters
                // `poll_blocking` (kqueue/epoll) for the rest of the process lifetime.
                let _kick = spawn {
                    baml.sys.sleep(baml.time.Duration.from_milliseconds(5n));
                };
                baml.sys.sleep(baml.time.Duration.from_milliseconds(1n));
            }
        });
        // `detached = true` puts the driver in its own session / process group
        // on Unix, so stopping the session also stops whatever the driver started.
        let use_detached = baml.sys.platform() != "windows";
        let child = baml.sys.subprocess(
            self.program,
            args = self.arguments,
            env = env,
            inherit_env = true,
            stdin = "pipe",
            stdout = "pipe",
            stderr = "inherit",
            detached = use_detached,
        ) catch (e) {
            let io: baml.errors.Io => throw bombadil.driver.DriverError.new(
                `failed to start \`${self.program}\`: ${io.message}`,
            ),
            baml.errors.InvalidArgument => throw bombadil.driver.DriverError.new(
                `failed to start \`${self.program}\`: ${e.message}`,
            ),
        };
        let stdin =
            child.stdin ?? throw bombadil.driver.DriverError.new("driver stdin was not piped");
        let stdout =
            child.stdout ?? throw bombadil.driver.DriverError.new("driver stdout was not piped");

        let stdout_ch: baml.sync.Channel<_StdoutEvent> = baml.sync.Channel.unbounded();
        let _reader_task = _spawn_stdout_reader(stdout, stdout_ch);

        let session = ExternalSession {
            _child: child,
            _stdin: stdin,
            _stdout: stdout,
            _stdout_ch: stdout_ch,
            _stdout_eof: false,
            _pending_stdout: b"",
            _interrupted: self.interrupted,
            _stopped: false,
            _frame: Frame.default(),
            _pending_request: null,
            _write_done_ch: null,
            _expecting_state: true,
            _extractor: extractor,
            _stall_timeout: baml.time.Duration.from_milliseconds(
                root.protocol.STALL_TIMEOUT_DEFAULT_MS + 0n,
            ),
            _last_timestamp: null,
        };

        let timeout = if let end: baml.time.Instant = deadline {
            _min_duration(
                _saturating_duration_since(end, baml.time.Instant.now()),
                HANDSHAKE_TIMEOUT,
            )
        } else {
            HANDSHAKE_TIMEOUT
        };

        session._handshake(timeout) catch (e) {
            let err: bombadil.driver.DriverError => {
                session._stop_process_group() catch (se) {
                    bombadil.driver.DriverError => null,
                };
                throw err;
            },
            let dl: bombadil.driver.SessionDeadline => {
                session._stop_process_group() catch (se) {
                    bombadil.driver.DriverError => null,
                };
                throw dl;
            },
        };
        session
    }

    implements bombadil.driver.InterfaceDriver {
        type Session = ExternalSession;
        type ActionTemplate = root.action.ExternalActionTemplate;

        function new_session(self, run_id: bombadil.driver.RunId) -> ExternalSession
            throws bombadil.driver.DriverError
        {
            self._start(run_id, self.deadline) catch (e) {
                let dl: bombadil.driver.SessionDeadline =>
                    throw bombadil.driver.DriverError.new(dl.to_string()),
            }
        }

        function new_session_until(
            self,
            run_id: bombadil.driver.RunId,
            deadline: baml.time.Instant,
        ) -> ExternalSession throws bombadil.driver.DriverError | bombadil.driver.SessionDeadline {
            if let end: baml.time.Instant = self.deadline {
                if ((end - deadline).to_nanoseconds() <= 0n) {
                    return self._start(run_id, self.deadline);
                }
            }
            self._start(run_id, deadline) catch (e) {
                let dl: bombadil.driver.SessionDeadline =>
                    throw bombadil.driver.DriverError.new(`run ${run_id}: ${dl}`),
            }
        }
    }
}

/// Active session communicating with a running external driver child process.
class ExternalSession {
    _child: baml.sys.Subprocess,
    _stdin: baml.sys.WritePipe?,
    _stdout: baml.sys.ReadPipe?,
    _stdout_ch: baml.sync.Channel<_StdoutEvent>,
    _stdout_eof: bool,
    _pending_stdout: uint8array,
    _interrupted: bombadil.driver.AtomicBool,
    _stopped: bool,
    _frame: Frame,
    _pending_request: uint8array?,
    _write_done_ch: baml.sync.Channel<string?>?,
    _expecting_state: bool,
    _extractor: bombadil.specification.extract.SnapshotExtractor,
    _stall_timeout: baml.time.Duration,
    _last_timestamp: baml.time.Instant?,

    function _handshake(self, timeout: baml.time.Duration) -> void
        throws bombadil.driver.DriverError | bombadil.driver.SessionDeadline
    {
        let received = self._receive(timeout) ?? {
            if (self._interrupted.load()) {
                throw bombadil.driver.DriverError.new("driver initialization interrupted");
            }
            if (timeout.to_nanoseconds() < HANDSHAKE_TIMEOUT.to_nanoseconds()) {
                throw bombadil.driver.SessionDeadline {};
            }
            throw bombadil.driver.DriverError.new(
                `driver sent no \`initialized\` within ${_format_duration_debug(timeout)}`,
            );
        };
        match (received.message.kind) {
            let init: root.protocol.DriverMessageInitialized => {
                if (init.protocol != root.protocol.PROTOCOL_VERSION) {
                    throw bombadil.driver.DriverError.new(
                        `driver \`${init.name}\` speaks protocol version ${init.protocol}, but Bombadil speaks version ${root.protocol.PROTOCOL_VERSION}`,
                    );
                }
                if let millis: bigint = init.stall_timeout_ms {
                    self._stall_timeout = baml.time.Duration.from_milliseconds(millis);
                }
                log.info(`connected to external driver \`${init.name}\``);
            },
            let err: root.protocol.DriverMessageError => {
                throw bombadil.driver.DriverError.new(`driver error: ${err.message}`);
            },
            root.protocol.DriverMessageState => {
                throw bombadil.driver.DriverError.new(
                    "expected `initialized` from driver, got state",
                );
            },
        }
    }

    /// Feeds already-buffered stdout bytes into `self._frame`, returning a
    /// completed message if one finishes.
    function _step_pending_stdout(self) -> (bool, Received?) throws bombadil.driver.DriverError {
        if (self._pending_stdout.length() == 0) {
            return (false, null);
        }
        let (let received, let consumed) = self._frame._consume_bytes(self._pending_stdout);
        self._pending_stdout = self._pending_stdout.slice(consumed, self._pending_stdout.length());
        (true, received)
    }

    function _reject_unsolicited(self, received: Received?) -> never
        throws bombadil.driver.DriverError
    {
        if let rec: Received = received {
            if let err: root.protocol.DriverMessageError = rec.message.kind {
                throw bombadil.driver.DriverError.new(`driver error: ${err.message}`);
            }
        }
        throw bombadil.driver.DriverError.new("unsolicited driver message before apply_action");
    }

    /// Pulls any immediately queued stdout event without blocking.
    function _try_pull_stdout(self) -> bool throws bombadil.driver.DriverError {
        let ev: _StdoutEvent? = self._stdout_ch.try_recv() catch (e) {
            baml.sync.ChannelEmpty => null,
            baml.sync.ChannelClosed => {
                self._stdout_eof = true;
                null
            },
        };
        let event = ev ?? return false;
        match (event) {
            let chunk: _StdoutChunk => {
                self._pending_stdout = self._pending_stdout.concat(chunk.bytes);
                true
            },
            _StdoutEof => {
                self._stdout_eof = true;
                throw bombadil.driver.DriverError.new("driver closed its stdout within a frame");
            },
            let err: _StdoutErr => {
                throw bombadil.driver.DriverError.new(err.message);
            },
        }
    }

    /// Drives any pending `apply_action` write within the current timeout budget,
    /// checking for unsolicited driver output before writing and while blocked.
    function _flush_pending_request(
        self,
        start: baml.time.Instant,
        timeout: baml.time.Duration,
    ) -> bool throws bombadil.driver.DriverError {
        // Check for unsolicited bytes already waiting before we start writing.
        if (self._pending_request != null && self._write_done_ch == null) {
            let _pulled = self._try_pull_stdout();
            let (let had_bytes, let rec) = self._step_pending_stdout();
            if (had_bytes) {
                self._reject_unsolicited(rec);
            }
            let req = self._pending_request ?? return true;
            let stdin =
                self._stdin ?? throw bombadil.driver.DriverError.new("session is terminated");
            let done_ch: baml.sync.Channel<string?> = baml.sync.Channel.bounded(1) catch (e) {
                baml.errors.InvalidArgument => baml.sys.panic(e.message),
            };
            self._write_done_ch = done_ch;
            spawn {
                let err_msg: string? = {
                    _write_all_pipe(stdin, req);
                    null
                } catch (e) {
                    let io: baml.errors.Io => io.message,
                };
                done_ch.send(err_msg) catch (ce) {
                    baml.sync.ChannelClosed => null,
                };
            };
        }

        while (self._write_done_ch != null) {
            if (self._interrupted.load()) {
                return false;
            }
            let remaining = timeout - start.elapsed();
            if (remaining.to_nanoseconds() <= 0n) {
                return false;
            }
            let done_ch = self._write_done_ch ?? break;
            let wait = _min_duration(remaining, _FAST_WRITE_WAIT);
            let done_res: (bool, string?) = { (true, done_ch.recv_timeout(wait)) } catch (e) {
                baml.errors.Timeout => (false, null),
                baml.sync.ChannelClosed => (true, "driver write channel closed"),
            };
            if (done_res.0) {
                self._write_done_ch = null;
                self._pending_request = null;
                if let err_msg: string = done_res.1 {
                    if (err_msg == "driver stopped reading") {
                        throw bombadil.driver.DriverError.new(err_msg);
                    }
                    throw bombadil.driver.DriverError.new(`failed to write to driver: ${err_msg}`);
                }
                return true;
            }
            // Write is blocked (pipe full): check whether the driver sent
            // unsolicited output or an error instead of reading the action.
            let _pulled = self._try_pull_stdout();
            let (let had_bytes, let rec) = self._step_pending_stdout();
            if (had_bytes) {
                self._reject_unsolicited(rec);
            }
        }
        true
    }

    // Never queue states. Finish each request under the same polling budget
    // as its response, checking for unsolicited output before each write.
    function _receive(self, timeout: baml.time.Duration) -> Received?
        throws bombadil.driver.DriverError
    {
        let start = baml.time.Instant.now();
        while (!self._interrupted.load()) {
            let remaining = timeout - start.elapsed();
            if (remaining.to_nanoseconds() <= 0n) {
                break;
            }
            if (self._stdin == null) {
                throw bombadil.driver.DriverError.new("session is terminated");
            }
            if (self._pending_request != null || self._write_done_ch != null) {
                if (!self._flush_pending_request(start, timeout)) {
                    break;
                }
                continue;
            }

            if (self._pending_stdout.length() == 0) {
                if (self._stdout_eof) {
                    throw bombadil.driver.DriverError.new(
                        "driver closed its stdout within a frame",
                    );
                }
                let wait = _min_duration(remaining, _POLL_STEP);
                let ev: _StdoutEvent? = self._stdout_ch.recv_timeout(wait) catch (e) {
                    baml.errors.Timeout => null,
                    baml.sync.ChannelClosed => {
                        self._stdout_eof = true;
                        throw bombadil.driver.DriverError.new(
                            "driver closed its stdout within a frame",
                        );
                    },
                };
                if (start.elapsed().to_nanoseconds() >= timeout.to_nanoseconds()) {
                    if let chunk: _StdoutChunk = ev {
                        self._pending_stdout = self._pending_stdout.concat(chunk.bytes);
                    }
                    break;
                }
                let event = ev ?? continue;
                match (event) {
                    let chunk: _StdoutChunk => {
                        self._pending_stdout = self._pending_stdout.concat(chunk.bytes);
                    },
                    _StdoutEof => {
                        self._stdout_eof = true;
                        throw bombadil.driver.DriverError.new(
                            "driver closed its stdout within a frame",
                        );
                    },
                    let err: _StdoutErr => {
                        throw bombadil.driver.DriverError.new(err.message);
                    },
                }
            }

            let (let had_bytes, let received) = self._step_pending_stdout();
            if (had_bytes) {
                if (!self._expecting_state) {
                    self._reject_unsolicited(received);
                }
                if let rec: Received = received {
                    return rec;
                }
            }
        }
        null
    }

    function _try_wait(self) -> baml.sys.ProcessExit? throws bombadil.driver.DriverError {
        self._child.wait(timeout = baml.time.Duration.from_nanoseconds(0n)) catch (e) {
            baml.errors.Timeout => null,
            let io: baml.errors.Io => throw bombadil.driver.DriverError.new(io.message),
            baml.errors.InvalidArgument => null,
        }
    }

    function _drain_shutdown_stdout(self, deadline: baml.time.Instant) -> void
        throws bombadil.driver.DriverError
    {
        while (true) {
            if (self._pending_stdout.length() == 0) {
                let ev: _StdoutEvent? = self._stdout_ch.try_recv() catch (e) {
                    baml.sync.ChannelEmpty => null,
                    baml.sync.ChannelClosed => {
                        self._stdout_eof = true;
                        null
                    },
                };
                let event = ev ?? return;
                match (event) {
                    let chunk: _StdoutChunk => {
                        self._pending_stdout = self._pending_stdout.concat(chunk.bytes);
                    },
                    _StdoutEof => {
                        self._stdout_eof = true;
                        return;
                    },
                    let err: _StdoutErr => {
                        throw bombadil.driver.DriverError.new(err.message);
                    },
                }
            }
            let (let had_bytes, let rec) = self._step_pending_stdout();
            if (had_bytes) {
                if let received: Received = rec {
                    match (received.message.kind) {
                        let err: root.protocol.DriverMessageError => {
                            throw bombadil.driver.DriverError.new(`driver error: ${err.message}`);
                        },
                        _ => {
                            throw bombadil.driver.DriverError.new(
                                "unsolicited message during driver shutdown",
                            );
                        },
                    }
                }
                if ((baml.time.Instant.now() - deadline).to_nanoseconds() >= 0n) {
                    throw bombadil.driver.DriverError.new("driver shutdown timed out");
                }
            }
        }
    }

    function _shutdown(self) -> void throws bombadil.driver.DriverError {
        // A partially written line cannot be followed by a terminate message.
        if (
            self._pending_request != null || self._write_done_ch != null || self._interrupted.load()
        ) {
            return;
        }
        let stdin = self._stdin ?? throw bombadil.driver.DriverError.new("session is terminated");
        self._stdin = null;

        let line_str = baml.json.stringify(root.protocol.BombadilMessage.terminate()) catch (e) {
            baml.json.SerializationError => throw bombadil.driver.DriverError.new(e.message),
        };
        let line = `${line_str}\n`.to_utf8();

        if (!self._expecting_state) {
            if let status: baml.sys.ProcessExit = self._try_wait() {
                stdin.close() catch (e) {
                    baml.errors.Io => null,
                };
                throw bombadil.driver.DriverError.new(
                    `driver exited before terminate with ${_format_exit_status(status)}`,
                );
            }
        }

        let sent_err: string? = {
            _write_all_pipe(stdin, line);
            null
        } catch (e) {
            let io: baml.errors.Io => io.message,
        };
        stdin.close() catch (e) {
            baml.errors.Io => null,
        };

        // A stalled or interrupted run must not wait for another response.
        if (self._expecting_state) {
            return;
        }

        let deadline = baml.time.Instant.now() + TERMINATE_TIMEOUT;
        while (true) {
            let status = self._try_wait();
            self._drain_shutdown_stdout(deadline);

            if let exit: baml.sys.ProcessExit = status {
                // Give the background stdout reader a brief moment to observe EOF
                // and deliver any final bytes written just before exit.
                if (!self._stdout_eof) {
                    let eof_ev: _StdoutEvent? = self._stdout_ch.recv_timeout(
                        baml.time.Duration.from_milliseconds(25n),
                    ) catch (e) {
                        baml.errors.Timeout => null,
                        baml.sync.ChannelClosed => {
                            self._stdout_eof = true;
                            null
                        },
                    };
                    if let chunk: _StdoutChunk = eof_ev {
                        self._pending_stdout = self._pending_stdout.concat(chunk.bytes);
                    } else if (eof_ev is _StdoutEof) {
                        self._stdout_eof = true;
                    }
                    self._drain_shutdown_stdout(deadline);
                }
                if (!exit.ok()) {
                    throw bombadil.driver.DriverError.new(
                        `driver exited with ${_format_exit_status(exit)}`,
                    );
                }
                if (self._frame.has_partial()) {
                    throw bombadil.driver.DriverError.new(
                        "incomplete driver message during shutdown",
                    );
                }
                if let err_msg: string = sent_err {
                    throw bombadil.driver.DriverError.new(`failed to send terminate: ${err_msg}`);
                }
                return;
            }
            if (self._interrupted.load()) {
                return;
            }
            if ((baml.time.Instant.now() - deadline).to_nanoseconds() >= 0n) {
                throw bombadil.driver.DriverError.new("driver shutdown timed out");
            }
            baml.sys.sleep(_SHUTDOWN_POLL_STEP);
        }
    }

    /// Stops what is left of the driver's process group: SIGTERM first,
    /// then SIGKILL after `TERMINATE_TIMEOUT`. Returns once the group is
    /// gone, so that what its processes held (devices, locks, ports) is
    /// free for the next session.
    function _stop_process_group(self) -> void throws bombadil.driver.DriverError {
        if (self._stopped) {
            return;
        }
        self._stopped = true;
        if let stdin: baml.sys.WritePipe = self._stdin {
            self._stdin = null;
            stdin.close() catch (e) {
                baml.errors.Io => null,
            };
        }
        self._stdout_ch.close();
        if let stdout: baml.sys.ReadPipe = self._stdout {
            self._stdout = null;
            stdout.close() catch (e) {
                baml.errors.Io => null,
            };
        }

        let pid = self._child.pid();
        if (baml.sys.platform() == "windows") {
            self._child.kill() catch (e) {
                baml.errors.Io => null,
            };
            let _exit = self._child.wait(timeout = TERMINATE_TIMEOUT) catch (e) {
                baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => null,
            };
            return;
        }

        let group_arg = `-${pid}`;
        for (let sig in ["-TERM", "-KILL"]) {
            let _sig_res = baml.sys
                .run("kill", args = [sig, "--", group_arg], stderr = "ignore") catch (e) {
                    baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => null,
                };
            if (sig == "-KILL") {
                self._child.kill() catch (e) {
                    baml.errors.Io => null,
                };
            }
            let deadline = baml.time.Instant.now() + TERMINATE_TIMEOUT;
            while (true) {
                // Reap the driver itself; as a zombie it still counts as a
                // member of the group.
                let reaped = self._try_wait() != null;
                if (reaped) {
                    let probe = baml.sys
                        .run("kill", args = ["-0", "--", group_arg], stderr = "ignore") catch (e) {
                            baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument =>
                                null,
                        };
                    if (probe == null || !probe.ok()) {
                        return;
                    }
                }
                if ((baml.time.Instant.now() - deadline).to_nanoseconds() >= 0n) {
                    break;
                }
                baml.sys.sleep(_STOP_GROUP_POLL_STEP);
            }
        }
        throw bombadil.driver.DriverError.new(`driver process group ${pid} did not exit`);
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self._stop_process_group() catch (e) {
                let err: bombadil.driver.DriverError => {
                    log.warn(err.to_string());
                },
            };
        }
    }

    implements bombadil.driver.InterfaceSession {
        type Action = root.action.ExternalAction;
        type ActionTemplate = root.action.ExternalActionTemplate;
        type State = ExternalState;

        function stall_timeout(self) -> baml.time.Duration {
            self._stall_timeout
        }

        function terminate(self) -> void throws bombadil.driver.DriverError {
            if (self._stopped) {
                return;
            }
            let shutdown_err: bombadil.driver.DriverError? = {
                self._shutdown();
                null
            } catch (e) {
                let err: bombadil.driver.DriverError => err,
            };
            let stop_err: bombadil.driver.DriverError? = {
                self._stop_process_group();
                null
            } catch (e) {
                let err: bombadil.driver.DriverError => err,
            };
            if let err: bombadil.driver.DriverError = shutdown_err {
                throw err;
            }
            if let err: bombadil.driver.DriverError = stop_err {
                throw err;
            }
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> bombadil.driver.DriverEvent<ExternalState>? {
            let received: Received? = self._receive(timeout) catch (e) {
                let err: bombadil.driver.DriverError =>
                    return bombadil.driver.DriverEventError { error: err },
            };
            let rec = received ?? return bombadil.driver.DriverEventTimeout {};
            self._expecting_state = false;
            match (rec.message.kind) {
                let st: root.protocol.DriverMessageState => {
                    let timestamp = if let micros: bigint = st.timestamp_us {
                        baml.time.Instant.from_timestamp_microseconds(micros)
                    } else {
                        baml.time.Instant.now()
                    };
                    if let last: baml.time.Instant = self._last_timestamp {
                        if ((timestamp - last).to_nanoseconds() < 0n) {
                            return bombadil.driver.DriverEventError {
                                error: bombadil.driver.DriverError.new(
                                    "driver sent a state timestamped before the previous one",
                                ),
                            };
                        }
                    }
                    if (st.not_applied != null && self._last_timestamp == null) {
                        return bombadil.driver.DriverEventError {
                            error: bombadil.driver.DriverError.new(
                                "driver sent `not_applied` with its first state",
                            ),
                        };
                    }
                    self._last_timestamp = timestamp;
                    if (!st.settled) {
                        log.info("driver reported a state before the app settled");
                    }
                    if let reason: string = st.not_applied {
                        log.info(`driver did not apply the action: ${reason}`);
                    }
                    bombadil.driver.DriverEventStateChanged {
                        state: ExternalState {
                            timestamp: timestamp,
                            value: st.state,
                            screenshot_png: rec.screenshot_png,
                            settled: st.settled,
                            not_applied: st.not_applied,
                        },
                    }
                },
                let err: root.protocol.DriverMessageError => bombadil.driver.DriverEventError {
                    error: bombadil.driver.DriverError.new(err.message),
                },
                let init: root.protocol.DriverMessageInitialized => bombadil.driver.DriverEventError {
                    error: bombadil.driver.DriverError.new(
                        `unexpected message from driver: initialized (${init.name})`,
                    ),
                },
            }
        }

        function apply(self, action: root.action.ExternalAction, state: ExternalState) -> void
            throws bombadil.driver.DriverError
        {
            if (self._expecting_state || self._stopped) {
                throw bombadil.driver.DriverError.new("driver not ready for an action");
            }
            let line_str = baml.json.stringify(
                root.protocol.BombadilMessage.apply_action(action.value),
            ) catch (e) {
                baml.json.SerializationError => throw bombadil.driver.DriverError.new(e.message),
            };
            let line_bytes = line_str.to_utf8();
            if (line_bytes.length() > MAX_LINE) {
                throw bombadil.driver.DriverError.new("action JSON exceeds 16 MiB");
            }
            self._pending_request = line_bytes.concat(b"\n");
            self._expecting_state = true;
        }

        function extract_snapshots(
            self,
            state: ExternalState,
            last_action: root.action.ExternalAction?,
        ) -> bombadil_schema.Snapshot[] throws bombadil.driver.DriverError {
            self._extractor.run_json(state.timestamp(), state.value)
        }

        function state_timestamp(self, state: ExternalState) -> baml.time.Instant {
            state.timestamp
        }
    }
}
