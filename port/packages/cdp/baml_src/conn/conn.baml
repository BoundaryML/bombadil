/// Bounded outgoing worker queue size (matches Rust `mpmc::bounded(16)`).
const WORKER_QUEUE_CAPACITY: int = 16;

/// Default command response timeout in seconds (matches Rust `Duration::from_secs(5)`).
const DEFAULT_REQUEST_TIMEOUT_SECONDS: int = 5;

/// Successful raw response payload delivered over a pending reply channel.
class ReplyOk {
    payload: ResponsePayload,
}

/// Failed response outcome delivered over a pending reply channel.
class ReplyErr {
    error: root.error.CdpError,
}

/// Outcome of a single CDP command request.
type ReplyOutcome = ReplyOk | ReplyErr;

/// Timestamped reply sent from the WebSocket worker to a `PendingResponse`.
class Reply {
    received_at: baml.time.Instant,
    outcome: ReplyOutcome,
}

/// Outgoing command queued for the WebSocket writer task.
class WorkerSend {
    call: cdp_types.MethodCall,
    reply_ch: baml.sync.Channel<Reply>?,
}

/// Clean shutdown request queued for the WebSocket writer task.
class WorkerClose {}

/// Message sent to the background WebSocket worker.
type WorkerRequest = WorkerSend | WorkerClose;

/// Outcome reported by an internal reader or writer subtask.
class _TaskOk {}

class _TaskErr {
    error: root.error.CdpError,
}

class _TaskPanicked {
    message: string,
}

type _TaskOutcome = _TaskOk | _TaskErr | _TaskPanicked;

/// Map of in-flight CDP call IDs to their optional reply channels (`null` for `post`).
///
/// Protected by `baml.sync.atomic(calls_in_flight, ...)`.
class CallsInFlight {
    entries: map<int, baml.sync.Channel<Reply>?>,

    function new() -> Self {
        CallsInFlight { entries: {} }
    }

    function is_empty(self) -> bool {
        self.entries.length() == 0
    }

    function contains(self, id: cdp_types.CallId) -> bool {
        self.entries.has(id.value)
    }

    function insert(self, id: cdp_types.CallId, reply_ch: baml.sync.Channel<Reply>?) -> void {
        self.entries.set(id.value, reply_ch);
    }

    /// Remove `id` if present, returning `(was_present, reply_ch)`.
    function remove(self, id: cdp_types.CallId) -> (bool, baml.sync.Channel<Reply>?) {
        if (!self.entries.has(id.value)) {
            return (false, null);
        }
        let reply_ch = self.entries.delete(id.value);
        (true, reply_ch)
    }

    /// Close every pending reply channel so awaiting callers wake with disconnection.
    function close_all(self) -> void {
        for (let maybe_ch in self.entries.values()) {
            if let ch: baml.sync.Channel<Reply> = maybe_ch {
                ch.close();
            }
        }
        self.entries.clear();
    }
}

/// Shared mutable lifecycle flags for a `Connection`.
class _ConnectionState {
    next_id: int,
    closing: bool,
    closed: bool,

    function new() -> Self {
        _ConnectionState {
            next_id: 0,
            closing: false,
            closed: false,
        }
    }

    function next_call_id(self) -> cdp_types.CallId {
        baml.sync.atomic(self, () -> {
            let id = self.next_id;
            self.next_id += 1;
            cdp_types.CallId.new(id)
        })
    }

    function is_closing(self) -> bool {
        baml.sync.atomic(self, () -> { self.closing })
    }

    function mark_closing(self) -> bool {
        baml.sync.atomic(self, () -> {
            let already = self.closing;
            self.closing = true;
            already
        })
    }

    function is_closed(self) -> bool {
        baml.sync.atomic(self, () -> { self.closed })
    }

    function mark_closed(self) -> void {
        baml.sync.atomic(self, () -> {
            self.closed = true;
        });
    }
}

/// A submitted command's typed response. Waiting decodes the response payload.
///
/// Dropping or closing this handle discards the response; it does not cancel
/// the command on the browser. Keep the `Connection` alive until outstanding
/// responses have been collected.
class PendingResponse<T extends cdp_types.Command> {
    call_id: cdp_types.CallId,
    method: cdp_types.MethodId,
    _deadline: baml.time.Instant,
    reply_ch: baml.sync.Channel<Reply>,

    /// Wait until the original submission deadline, then decode the response.
    /// A response received before the deadline can be collected after it expires.
    function wait(self) -> T.Response throws root.error.CdpError {
        let reply = self._receive(self._deadline) ?? throw root.error.CdpError.timeout(self.method);
        if ((reply.received_at - self._deadline).to_nanoseconds() > 0n) {
            throw root.error.CdpError.timeout(self.method);
        }
        self._decode(reply.outcome)
    }

    /// The response deadline, set at submission.
    function deadline(self) -> baml.time.Instant throws never {
        self._deadline
    }

    /// Wait until `deadline` for the response, returning `null` if it has not
    /// arrived yet. The handle stays usable, and a received response is always
    /// returned, so polling never loses one.
    function wait_deadline(self, deadline: baml.time.Instant) -> T.Response?
        throws root.error.CdpError
    {
        let reply = self._receive(deadline) ?? return null;
        self._decode(reply.outcome)
    }

    function _receive(self, deadline: baml.time.Instant) -> Reply? throws root.error.CdpError {
        let remaining = deadline - baml.time.Instant.now();
        self.reply_ch.recv_timeout(remaining) catch (_) {
            baml.errors.Timeout => null,
            baml.sync.ChannelClosed => throw root.error.CdpError.disconnected(self.method),
        }
    }

    function _decode(self, outcome: ReplyOutcome) -> T.Response throws root.error.CdpError {
        let payload = match (outcome) {
            let ok: ReplyOk => ok.payload,
            let err: ReplyErr => throw err.error.with_context(`send failed for ${self.method}`),
        };
        log.debug(`got response for ${self.method} (${self.call_id})`);
        baml.json.decode<T.Response>(payload.get()) catch (e) {
            baml.json.ParseError => throw root.error.CdpError.decode(self.method, e.message),
            baml.json.DecodeError => throw root.error.CdpError.decode(self.method, e.message),
        }
    }

    /// Discard this handle and close its reply channel.
    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.reply_ch.close();
        }
    }
}

/// Active Chrome DevTools Protocol WebSocket connection.
class Connection {
    events: root.events.Events,
    _state: _ConnectionState,
    _worker_ch: baml.sync.Channel<WorkerRequest>,
    _cancel_token: baml.spawn.CancelToken,
    _worker_done: baml.sync.Channel<bool>,

    /// Connect to a CDP WebSocket endpoint (`ws://` or `wss://`).
    function connect(
        url: string | baml.url.Url,
        headers: map<string, string> = {},
        timeout: baml.time.Duration = baml.time.Duration.from_seconds(30),
    ) -> Self throws root.error.CdpError {
        let parsed_url = _validate_ws_url(url);
        let ws = baml.ws.connect(parsed_url, headers, timeout = timeout) catch (e) {
            baml.errors.Io => throw root.error.CdpError.transport(
                `failed to connect CDP WebSocket '${parsed_url}': ${e.message}`,
            ),
            baml.errors.Timeout => throw root.error.CdpError.transport(
                `timed out connecting CDP WebSocket '${parsed_url}': ${e.message}`,
            ),
        };

        let worker_ch = _bounded_channel<WorkerRequest>(WORKER_QUEUE_CAPACITY);
        let worker_done = _bounded_channel<bool>(1);
        let subscribers = root.events.Subscribers.new();
        let calls_in_flight = CallsInFlight.new();
        let state = _ConnectionState.new();
        let cancel_token = baml.spawn.CancelToken.new();

        spawn {
            defer {
                baml.sync.atomic(calls_in_flight, () -> {
                    calls_in_flight.close_all();
                });
                worker_ch.close();
                cancel_token.cancel();
                worker_done.try_send(true) catch (_) {
                    baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
                };
                worker_done.close();
            }
            supervise_worker(subscribers, () -> {
                _websocket_worker(
                    ws,
                    worker_ch,
                    calls_in_flight,
                    subscribers,
                    state,
                    cancel_token,
                );
            });
        };

        Connection {
            events: root.events.Events.from_subscribers(subscribers),
            _state: state,
            _worker_ch: worker_ch,
            _cancel_token: cancel_token,
            _worker_done: worker_done,
        }
    }

    /// Send a command and await its typed response.
    function send<T extends cdp_types.Command>(
        self,
        cmd: T,
        session_id: string? = null,
    ) -> T.Response throws root.error.CdpError {
        self.request<T>(cmd, session_id = session_id).wait()
    }

    /// Submit a command without waiting for its response.
    ///
    /// The five-second response deadline starts at submission. Submit independent
    /// commands before calling `PendingResponse.wait` to overlap their waits.
    /// Submission may block on the bounded worker queue, within that deadline.
    function request<T extends cdp_types.Command>(
        self,
        cmd: T,
        session_id: string? = null,
    ) -> PendingResponse<T> throws root.error.CdpError {
        let deadline = baml.time.Instant.now()
            + baml.time.Duration.from_seconds(DEFAULT_REQUEST_TIMEOUT_SECONDS);
        let call_id = self._state.next_call_id();
        let method = cmd.identifier();
        log.debug(
            `sending ${method} (${call_id}), session=${session_id ?? "none"}`,
        );
        let call = _build_method_call<T>(call_id, method, cmd, session_id);
        let reply_ch = _bounded_channel<Reply>(1);
        let remaining = deadline - baml.time.Instant.now();
        self._worker_ch.send_timeout(
            WorkerSend {
                call: call,
                reply_ch: reply_ch,
            },
            remaining,
        ) catch (e) {
            baml.errors.Timeout =>
                throw root.error.CdpError.timeout(method).with_context(`send failed for ${method}`),
            baml.sync.ChannelClosed => throw root.error.CdpError.disconnected(method)
                .with_context(`send failed for ${method}`),
        };
        PendingResponse<T> {
            call_id: call_id,
            method: method,
            _deadline: deadline,
            reply_ch: reply_ch,
        }
    }

    /// Post a command without awaiting its response.
    function post<T extends cdp_types.Command>(self, cmd: T, session_id: string? = null) -> void
        throws root.error.CdpError
    {
        let call_id = self._state.next_call_id();
        let method = cmd.identifier();
        log.debug(
            `posting ${method} (${call_id}), session=${session_id ?? "none"}`,
        );
        let call = _build_method_call<T>(call_id, method, cmd, session_id);
        self._worker_ch.send(WorkerSend {
            call: call,
            reply_ch: null,
        }) catch (_) {
            baml.sync.ChannelClosed => throw root.error.CdpError.disconnected(method)
                .with_context(`post failed for ${method}`),
        };
    }

    /// Close the connection, its event streams, and its background worker.
    function close(self) -> void throws never {
        self.events.close();
        if (self._state.is_closed()) {
            return;
        }
        log.debug("closing CDP websocket");
        let already_closing = self._state.mark_closing();
        if (!already_closing) {
            self._worker_ch
                .send_timeout(WorkerClose {}, baml.time.Duration.from_milliseconds(250)) catch (_) {
                    baml.errors.Timeout | baml.sync.ChannelClosed => {
                        self._cancel_token.cancel();
                    },
                };
            self._worker_ch.close();
        }
        let finished = self._worker_done.recv_timeout(
            baml.time.Duration.from_milliseconds(500),
        ) catch (_) {
            baml.errors.Timeout => false,
            baml.sync.ChannelClosed => true,
        };
        if (!finished) {
            self._cancel_token.cancel();
            self._worker_done.recv() catch (_) {
                baml.sync.ChannelClosed => false,
            };
        }
        self._state.mark_closed();
    }

    /// Finalizer ensuring dropped connections shut down cleanly.
    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.close();
        }
    }
}

// ---------------------------------------------------------------------------
// Internal Helpers & WebSocket Worker
// ---------------------------------------------------------------------------

function _bounded_channel<T>(capacity: int) -> baml.sync.Channel<T> {
    baml.sync.Channel.bounded<T>(capacity) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`invalid channel capacity: ${e.message}`),
    }
}

function _validate_ws_url(url: string | baml.url.Url) -> baml.url.Url throws root.error.CdpError {
    let parsed = match (url) {
        let u: baml.url.Url => u,
        let s: string => baml.url.parse(s) catch (e) {
            baml.url.Error => throw root.error.CdpError.invalid_url(s, e.message),
        },
    };
    if (!(parsed.scheme() is "ws" | "wss")) {
        throw root.error.CdpError.invalid_url(
            parsed.as_str(),
            `unsupported scheme '${parsed.scheme()}', expected 'ws' or 'wss'`,
        );
    }
    parsed
}

function _build_method_call<T extends cdp_types.Command>(
    call_id: cdp_types.CallId,
    method: cdp_types.MethodId,
    cmd: T,
    session_id: string?,
) -> cdp_types.MethodCall throws root.error.CdpError {
    let params = baml.json.from(cmd, omit_nulls = true) catch (e) {
        baml.json.SerializationError => throw root.error.CdpError.serialization(
            `failed to serialize ${method}: ${e.message}`,
            method = method,
        ),
    };
    cdp_types.MethodCall.new(call_id, method, params, session_id = session_id)
}

function _send_reply(reply_ch: baml.sync.Channel<Reply>?, outcome: ReplyOutcome) -> void {
    if let ch: baml.sync.Channel<Reply> = reply_ch {
        ch.try_send(Reply {
            received_at: baml.time.Instant.now(),
            outcome: outcome,
        }) catch (_) {
            baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
        };
    }
}

function _reply_send_error(
    reply_ch: baml.sync.Channel<Reply>?,
    error: root.error.CdpError,
) -> void {
    if let ch: baml.sync.Channel<Reply> = reply_ch {
        _send_reply(ch, ReplyErr { error: error });
    } else {
        log.error(`posted command failed: ${error}`);
    }
}

/// Supervise a background worker function, closing all event subscribers with
/// the error message if it fails or panics.
function supervise_worker(
    subscribers: root.events.Subscribers,
    worker: () -> void throws root.error.CdpError,
) -> void {
    let error: string? = null;
    worker() catch (e) {
        root.error.CdpError => {
            error = e.to_string();
        },
        baml.panics.Panic => {
            error = "websocket worker panicked";
        },
    };
    baml.sync.atomic(subscribers, () -> {
        subscribers.close(error = error);
    });
    if let msg: string = error {
        log.error(`websocket worker died: ${msg}`);
    }
}

function _is_debugger_event(method: string) -> bool {
    method is "Debugger.paused" | "Debugger.resumed"
}

function _is_lifecycle_event(method: string) -> bool {
    method is "Page.frameStartedNavigating"
        | "Page.frameRequestedNavigation"
        | "Page.frameStartedLoading"
        | "Page.frameStoppedLoading"
        | "Page.frameNavigated"
        | "Page.navigatedWithinDocument"
        | "Page.frameDetached"
        | "Runtime.executionContextCreated"
        | "Runtime.executionContextDestroyed"
        | "Runtime.executionContextsCleared"
        | "Target.targetCreated"
        | "Target.attachedToTarget"
        | "Target.targetInfoChanged"
        | "Target.targetDestroyed"
        | "Target.detachedFromTarget"
}

function _route_response(
    envelope: FrameEnvelope,
    id: cdp_types.CallId,
    calls_in_flight: CallsInFlight,
) -> void throws root.error.CdpError {
    if let err: cdp_types.Error = envelope.error {
        log.debug(
            `received command error from websocket: call=${id}, error=${err}`,
        );
    }
    let removed = baml.sync.atomic(calls_in_flight, () -> { calls_in_flight.remove(id) });
    if (!removed.0) {
        throw root.error.CdpError.unexpected_response(id);
    }
    if let reply_ch: baml.sync.Channel<Reply> = removed.1 {
        if let err: cdp_types.Error = envelope.error {
            _send_reply(reply_ch, ReplyErr {
                error: root.error.CdpError.protocol(err, call_id = id),
            });
        } else {
            let payload = ResponsePayload.from_frame(envelope.bytes, envelope.result_range);
            _send_reply(reply_ch, ReplyOk { payload: payload });
        }
    }
}

function _route_event(
    text: string,
    envelope: FrameEnvelope,
    subscribers: root.events.Subscribers,
) -> void throws root.error.CdpError {
    if (!envelope.method) {
        throw root.error.CdpError.parse("event is missing its method");
    }
    baml.sync.atomic(subscribers, () -> {
        if (!subscribers.is_interested_in(envelope.method)) {
            return;
        }
        let params_str = envelope.params_text()
            ?? throw root.error.CdpError.parse(
                `failed to parse event '${text}': missing required field 'params'`,
            );
        let params = baml.json.parse(params_str) catch (e) {
            baml.json.ParseError =>
                throw root.error.CdpError.parse(`failed to parse event '${text}': ${e.message}`),
        };
        let event = cdp_types.CdpJsonEventMessage {
            method: envelope.method,
            session_id: envelope.session_id,
            params: params,
        };
        if (_is_debugger_event(event.method)) {
            log.debug(
                `received ${event.method} from websocket: session=${event.session_id ?? "none"}`,
            );
        }
        if (_is_lifecycle_event(event.method)) {
            log.debug(
                `received ${event.method} from websocket: session=${event.session_id ?? "none"}, params=${params_str}`,
            );
        }
        subscribers.dispatch(event);
    });
}

/// Process a single incoming WebSocket message (text, binary, or close).
function handle_message(
    msg: string | uint8array | baml.ws.CloseEvent,
    calls_in_flight: CallsInFlight,
    subscribers: root.events.Subscribers,
) -> void throws root.error.CdpError {
    match (msg) {
        let raw_text: string => {
            let text = replace_lone_surrogates(raw_text);
            let envelope = parse_frame_envelope(text);
            if let id: cdp_types.CallId = envelope.id {
                _route_response(envelope, id, calls_in_flight);
            } else {
                _route_event(text, envelope, subscribers);
            }
        },
        baml.ws.CloseEvent => {
            throw root.error.CdpError.transport("The websocket connection was closed by the peer.");
        },
        let bin: uint8array => {
            throw root.error.CdpError.unexpected_message(
                `Received unexpected ws message: binary(${bin.length()} bytes)`,
            );
        },
    }
}

function _send_worker_call(
    ws: baml.ws.WebSocket,
    req: WorkerSend,
    calls_in_flight: CallsInFlight,
) -> void throws root.error.CdpError {
    let duplicate = baml.sync.atomic(calls_in_flight, () -> {
        if (calls_in_flight.contains(req.call.id)) {
            return true;
        }
        calls_in_flight.insert(req.call.id, req.reply_ch);
        false
    });
    if (duplicate) {
        _reply_send_error(
            req.reply_ch,
            root.error.CdpError.protocol(
                cdp_types.Error {
                    code: -32600,
                    message: `call ${req.call.id} already in flight`,
                },
                method = req.call.method,
                call_id = req.call.id,
            ),
        );
        return;
    }

    let payload = baml.json.stringify(req.call) catch (e) {
        baml.json.SerializationError => {
            baml.sync.atomic(calls_in_flight, () -> {
                calls_in_flight.remove(req.call.id);
            });
            _reply_send_error(
                req.reply_ch,
                root.error.CdpError.serialization(e.message, method = req.call.method),
            );
            return;
        },
    };

    ws.send(payload) catch (e) {
        baml.errors.Io => {
            baml.sync.atomic(calls_in_flight, () -> {
                calls_in_flight.remove(req.call.id);
            });
            let err = root.error.CdpError.transport(e.message);
            _reply_send_error(req.reply_ch, err);
            throw root.error.CdpError.transport(`failed writing call ${req.call.id}: ${e.message}`);
        },
    };
}

function _writer_loop(
    ws: baml.ws.WebSocket,
    worker_ch: baml.sync.Channel<WorkerRequest>,
    calls_in_flight: CallsInFlight,
    state: _ConnectionState,
) -> void throws root.error.CdpError {
    while (true) {
        let req = worker_ch.recv() catch (_) {
            baml.sync.ChannelClosed => {
                if (state.is_closing()) {
                    return;
                }
                throw root.error.CdpError.worker("command channel closed unexpectedly");
            },
        };
        match (req) {
            let send_req: WorkerSend => {
                _send_worker_call(ws, send_req, calls_in_flight);
            },
            WorkerClose => {
                state.mark_closing();
                ws.close(1000, "") catch (_) {
                    baml.errors.InvalidArgument => {},
                };
                return;
            },
        }
    }
}

function _reader_loop(
    ws: baml.ws.WebSocket,
    calls_in_flight: CallsInFlight,
    subscribers: root.events.Subscribers,
    state: _ConnectionState,
) -> void throws root.error.CdpError {
    while (true) {
        let msg = ws.next() catch (e) {
            baml.errors.Io => {
                if (state.is_closing()) {
                    return;
                }
                throw root.error.CdpError.transport(e.message);
            },
        };
        if (msg is baml.ws.CloseEvent && state.is_closing()) {
            return;
        }
        handle_message(msg, calls_in_flight, subscribers);
    }
}

function _run_subtask(
    outcome_ch: baml.sync.Channel<_TaskOutcome>,
    body: () -> void throws root.error.CdpError,
) -> void {
    let outcome: _TaskOutcome = _TaskOk {};
    body() catch (e) {
        root.error.CdpError => {
            outcome = _TaskErr { error: e };
        },
        baml.panics.Cancelled => {
            outcome = _TaskOk {};
        },
        baml.panics.Panic => {
            outcome = _TaskPanicked {
                message: "websocket worker panicked",
            };
        },
    };
    outcome_ch.try_send(outcome) catch (_) {
        baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
    };
}

function _websocket_worker(
    ws: baml.ws.WebSocket,
    worker_ch: baml.sync.Channel<WorkerRequest>,
    calls_in_flight: CallsInFlight,
    subscribers: root.events.Subscribers,
    state: _ConnectionState,
    cancel_token: baml.spawn.CancelToken,
) -> void throws root.error.CdpError {
    log.debug("starting websocket worker");
    let outcome_ch = _bounded_channel<_TaskOutcome>(2);

    let writer = spawn with cancel_token {
        _run_subtask(outcome_ch, () -> {
            _writer_loop(ws, worker_ch, calls_in_flight, state);
        });
    };
    let reader = spawn with cancel_token {
        _run_subtask(outcome_ch, () -> {
            _reader_loop(ws, calls_in_flight, subscribers, state);
        });
    };

    let first = outcome_ch.recv() catch (_) {
        baml.sync.ChannelClosed => _TaskOk {},
    };

    // Tear down the sibling task cleanly.
    if (!state.is_closing()) {
        ws.close(1000, "") catch (_) {
            baml.errors.InvalidArgument => {},
        };
    }
    worker_ch.close();
    cancel_token.cancel();

    await writer catch (_) {
        baml.panics.Cancelled => {},
    };
    await reader catch (_) {
        baml.panics.Cancelled => {},
    };

    match (first) {
        _TaskOk => {},
        let err: _TaskErr => {
            if (!state.is_closing()) {
                throw err.error;
            }
        },
        let p: _TaskPanicked => {
            baml.sys.panic(p.message);
        },
    }
}
