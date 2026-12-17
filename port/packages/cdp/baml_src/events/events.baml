/// How many unread events a subscription can hold before we give up.
const EVENTS_PENDING_MAX: int = 65536;

/// Shared subscriber registry protected by `baml.sync.atomic`.
class Subscribers {
    closed: bool,
    close_error: string?,
    single: map<cdp_types.MethodId, baml.sync.Channel<cdp_types.CdpJsonEventMessage>[]>,
    events_pending_max: int,

    /// Create an open subscriber registry with the default pending-event limit.
    function new() -> Self {
        Subscribers.with_max(EVENTS_PENDING_MAX)
    }

    /// Create an open subscriber registry with an explicit per-subscriber bound.
    function with_max(events_pending_max: int) -> Self {
        Subscribers {
            closed: false,
            close_error: null,
            single: {},
            events_pending_max: events_pending_max,
        }
    }

    /// Whether any active subscriber is listening for `method`.
    function is_interested_in(self, method: cdp_types.MethodId) -> bool {
        baml.sync.atomic(self, () -> { !self.closed && self.single.has(method) })
    }

    /// Dispatch an event to every subscriber registered for `event.method`.
    ///
    /// Never blocks on a slow subscriber: the WebSocket worker must keep
    /// reading command responses. A full subscription closes them all.
    function dispatch(self, event: cdp_types.CdpJsonEventMessage) -> void {
        if (self.closed) {
            baml.sys.panic("Subscribers are closed, can't dispatch");
        }

        let overflowed = false;
        if let subscriptions: baml.sync.Channel<cdp_types.CdpJsonEventMessage>[] = self.single
            .get(event.method)
        {
            let retained: baml.sync.Channel<cdp_types.CdpJsonEventMessage>[] = [];
            for (let ch in subscriptions) {
                let keep = true;
                ch.try_send(event) catch (e) {
                    baml.sync.ChannelFull => {
                        overflowed = true;
                    },
                    baml.sync.ChannelClosed => {
                        keep = false;
                    },
                };
                if (keep) {
                    retained.push(ch);
                }
            }
            if (retained.length() == 0) {
                self.single.delete(event.method);
            } else {
                self.single.set(event.method, retained);
            }
        }

        if (overflowed) {
            let error = `more than ${self.events_pending_max} unprocessed CDP events: the page likely emits events faster than they can be processed`;
            log.error(error);
            self.close(error = error);
        }
    }

    /// Close all subscriptions, preserving buffered events for draining.
    ///
    /// Idempotent: if already closed, the original `close_error` is preserved.
    function close(self, error: string? = null) -> void {
        if (self.closed) {
            return;
        }
        self.closed = true;
        self.close_error = error;
        for (let channels in self.single.values()) {
            for (let ch in channels) {
                ch.close();
            }
        }
        self.single.clear();
    }
}

function _bounded_event_channel(capacity: int) -> baml.sync.Channel<cdp_types.CdpJsonEventMessage> {
    baml.sync.Channel.bounded<cdp_types.CdpJsonEventMessage>(capacity) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`invalid events_pending_max: ${e.message}`),
    }
}

/// Handle for subscribing to CDP events emitted by a `Connection`.
class Events {
    subscribers: Subscribers,

    /// Create a fresh `Events` hub with default capacity.
    function new() -> Self {
        Events {
            subscribers: Subscribers.new(),
        }
    }

    /// Wrap an existing `Subscribers` registry.
    function from_subscribers(subscribers: Subscribers) -> Self {
        Events {
            subscribers: subscribers,
        }
    }

    /// Receive only the selected methods, preserving their arrival order.
    function methods(
        self,
        methods: cdp_types.MethodId[],
    ) -> baml.sync.Channel<cdp_types.CdpJsonEventMessage> throws never {
        baml.sync.atomic(self.subscribers, () -> {
            let ch = _bounded_event_channel(self.subscribers.events_pending_max);
            if (self.subscribers.closed) {
                ch.close();
                return ch;
            }
            let unique: map<cdp_types.MethodId, bool> = {};
            let registered = 0;
            for (let method in methods) {
                if (!unique.has(method)) {
                    unique.set(method, true);
                    let list = self.subscribers.single.get(method) ?? [];
                    list.push(ch);
                    self.subscribers.single.set(method, list);
                    registered += 1;
                }
            }
            if (registered == 0) {
                ch.close();
            }
            ch
        })
    }

    /// Create a cheap typed subscriber that yields decoded events of type `T`.
    function subscribe<T extends cdp_types.MethodType>(self) -> Subscriber<T> throws never {
        let ch = baml.sync.atomic(self.subscribers, () -> {
            let ch = _bounded_event_channel(self.subscribers.events_pending_max);
            if (self.subscribers.closed) {
                ch.close();
            } else {
                let method = T.method_id();
                let list = self.subscribers.single.get(method) ?? [];
                list.push(ch);
                self.subscribers.single.set(method, list);
            }
            ch
        });
        Subscriber<T> {
            rx: ch,
            subscribers: self.subscribers,
        }
    }

    /// Cleanly close all event subscriptions.
    function close(self) -> void throws never {
        baml.sync.atomic(self.subscribers, () -> {
            self.subscribers.close();
        });
    }

    /// Return the error that caused the event stream to close, if any.
    function close_error(self) -> string? throws never {
        baml.sync.atomic(self.subscribers, () -> { self.subscribers.close_error })
    }
}

/// Typed CDP event stream returned by `Events.subscribe<T>()`.
class Subscriber<T extends cdp_types.MethodType> {
    rx: baml.sync.Channel<cdp_types.CdpJsonEventMessage>,
    subscribers: Subscribers,

    /// Return the next decoded event of type `T`, or `null` on a clean close.
    ///
    /// Throws `CdpError` if the worker failed or if event params fail to decode.
    function next(self) -> T? throws root.error.CdpError {
        let expected_method = T.method_id();
        while (true) {
            let message = self.rx.recv() catch (_) {
                baml.sync.ChannelClosed => {
                    let error =
                        baml.sync.atomic(self.subscribers, () -> { self.subscribers.close_error });
                    if let err: string = error {
                        throw root.error.CdpError.worker(err);
                    }
                    return null;
                },
            };
            if (message.method == expected_method) {
                return baml.json.to<T>(message.params) catch (e) {
                    baml.json.DecodeError =>
                        throw root.error.CdpError.decode(message.method, e.message),
                };
            }
        }
    }

    /// Unsubscribe and close the underlying channel so future dispatches prune it.
    function close(self) -> void throws never {
        self.rx.close();
    }

    /// Finalizer ensuring dropped subscribers are closed and pruned.
    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.rx.close();
        }
    }
}

// ============================================================================
// Tests
// ============================================================================

class _TestEvent {
    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Test.event"
        }
    }
}

class _PayloadEvent {
    count: int,

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Test.payload"
        }
    }
}

function _make_test_event(
    method: string = "Test.event",
    params: baml.json.json = {},
) -> cdp_types.CdpJsonEventMessage {
    cdp_types.CdpJsonEventMessage {
        method: method,
        session_id: null,
        params: params,
    }
}

function _assert_channel_closed(ch: baml.sync.Channel<cdp_types.CdpJsonEventMessage>) -> void {
    let closed = false;
    ch.try_recv() catch (e) {
        baml.sync.ChannelClosed => {
            closed = true;
            _make_test_event()
        },
        baml.sync.ChannelEmpty => baml.sys.panic("expected ChannelClosed, got ChannelEmpty"),
    };
    assert.is_true(closed);
}

testset "events" {
    test "slow_subscriber_does_not_block_dispatch" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);
        let receiver = events.methods([_TestEvent.method_id()]);
        let done = baml.sync.Channel.bounded<bool>(1);

        let worker = spawn {
            baml.sync.atomic(subscribers, () -> {
                let i = 0;
                while (i < 100) {
                    subscribers.dispatch(_make_test_event());
                    i += 1;
                }
            });
            done.send(true);
        };

        let finished = done.recv_timeout(baml.time.Duration.from_seconds(1));
        await worker;
        assert.is_true(finished);
        assert.equal(receiver.len(), 100)
    }

    test "full_subscription_closes_all" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            11,
            22,
            33,
            44,
            55,
            66,
            77,
            88,
            99,
            100,
            101,
            102,
            103,
            104,
            105,
            106,
            107,
            108,
            109,
            110,
            111,
            112,
            113,
            114,
            115,
            116,
            117,
            118,
            119,
            120,
            121,
            122,
        ]));

        let trial = 0;
        while (trial < 100) {
            let events_pending_max = int.random(1, 9, rng = rng);
            let subscribers = Subscribers.with_max(events_pending_max);
            let events = Events.from_subscribers(subscribers);
            let drained = events.methods([_TestEvent.method_id()]);
            let slow = events.methods([_TestEvent.method_id()]);
            let pending = 0;
            let steps = int.random(0, 65, rng = rng);
            let step = 0;
            let overflowed = false;

            while (step < steps) {
                if (int.random(0, 2, rng = rng) == 1) {
                    baml.sync.atomic(subscribers, () -> {
                        subscribers.dispatch(_make_test_event());
                    });
                    drained.try_recv();
                    if (pending == events_pending_max) {
                        let error = events.close_error() ?? baml.sys.panic("expected close error");
                        assert.contains(error, "faster than");
                        _assert_channel_closed(drained);
                        overflowed = true;
                        break;
                    }
                    pending += 1;
                } else if (pending > 0) {
                    slow.try_recv();
                    pending -= 1;
                }
                assert.equal(events.close_error(), null);
                assert.equal(slow.len(), pending);
                step += 1;
            }
            if (!overflowed) {
                assert.equal(events.close_error(), null);
            }
            trial += 1;
        }
        assert.equal(trial, 100)
    }

    test "closed_full_subscription_keeps_buffered_events" {
        let subscribers = Subscribers.with_max(2);
        let events = Events.from_subscribers(subscribers);
        let receiver = events.methods([_TestEvent.method_id()]);

        let i = 0;
        while (i < 3) {
            baml.sync.atomic(subscribers, () -> {
                subscribers.dispatch(_make_test_event());
            });
            i += 1;
        }

        let drained_count = 0;
        while (true) {
            let got = true;
            receiver.try_recv() catch (e) {
                baml.sync.ChannelClosed | baml.sync.ChannelEmpty => {
                    got = false;
                    _make_test_event()
                },
            };
            if (!got) {
                break;
            }
            drained_count += 1;
        }
        assert.equal(drained_count, 2);
        _assert_channel_closed(receiver);
        let interested = baml.sync.atomic(subscribers, () -> {
            subscribers.is_interested_in(_TestEvent.method_id())
        });
        assert.equal(interested, false)
    }

    test "typed_subscriber_reports_worker_error" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);
        let receiver = events.subscribe<_TestEvent>();

        baml.sync.atomic(subscribers, () -> {
            subscribers.close(error = "worker failed");
        });

        let err_msg = "";
        receiver.next() catch (e) {
            root.error.CdpError => {
                err_msg = e.to_string();
                null
            },
        };
        assert.equal(err_msg, "worker failed")
    }

    test "subscribing_after_worker_failure_returns_disconnected_receivers" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);

        baml.sync.atomic(subscribers, () -> {
            subscribers.close(error = "worker failed");
        });

        _assert_channel_closed(events.methods([_TestEvent.method_id()]));

        let err_msg = "";
        events.subscribe<_TestEvent>().next() catch (e) {
            root.error.CdpError => {
                err_msg = e.to_string();
                null
            },
        };
        assert.equal(err_msg, "worker failed")
    }

    test "prunes_closed_subscribers_and_clears_interest" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);
        let rx1 = events.methods([_TestEvent.method_id()]);
        let rx2 = events.methods([_TestEvent.method_id()]);

        assert.is_true(subscribers.is_interested_in(_TestEvent.method_id()));

        rx1.close();
        baml.sync.atomic(subscribers, () -> {
            subscribers.dispatch(_make_test_event());
        });
        // rx2 still receives the event while rx1 was pruned
        assert.equal(rx2.try_recv().method, "Test.event");
        assert.is_true(subscribers.is_interested_in(_TestEvent.method_id()));

        rx2.close();
        baml.sync.atomic(subscribers, () -> {
            subscribers.dispatch(_make_test_event());
        });
        // Now no subscribers remain, so interest is cleared
        assert.equal(subscribers.is_interested_in(_TestEvent.method_id()), false)
    }

    test "clean_close_returns_null_and_typed_subscriber_decodes_payload" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);
        let sub = events.subscribe<_PayloadEvent>();

        baml.sync.atomic(subscribers, () -> {
            subscribers.dispatch(
                _make_test_event(method = "Test.payload", params = { "count": 42 }),
            );
        });
        let first = sub.next();
        assert.equal(first, _PayloadEvent { count: 42 });

        events.close();
        assert.equal(events.close_error(), null);
        assert.equal(sub.next(), null)
    }

    test "typed_subscriber_reports_decode_error_on_malformed_params" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);
        let sub = events.subscribe<_PayloadEvent>();

        baml.sync.atomic(subscribers, () -> {
            subscribers.dispatch(
                _make_test_event(method = "Test.payload", params = { "count": "not_an_int" }),
            );
        });

        let kind: root.error.CdpErrorKind? = null;
        sub.next() catch (e) {
            root.error.CdpError => {
                kind = e.kind;
                null
            },
        };
        assert.equal(kind, root.error.CdpErrorKind.Decode)
    }

    test "empty_methods_subscription_is_immediately_closed" {
        let events = Events.new();
        let rx = events.methods([]);
        _assert_channel_closed(rx)
    }

    test "duplicate_methods_deliver_each_event_once" {
        let subscribers = Subscribers.new();
        let events = Events.from_subscribers(subscribers);
        let rx = events.methods(["Test.event", "Test.event", "Test.other"]);

        baml.sync.atomic(subscribers, () -> {
            subscribers.dispatch(_make_test_event());
        });
        assert.equal(rx.len(), 1);
        assert.equal(rx.try_recv().method, "Test.event")
    }
}
