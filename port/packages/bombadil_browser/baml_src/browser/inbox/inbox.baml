// Priority event inbox where the consumer can enqueue own events without blocking.
// Uses `baml.sync.Channel<Event>.bounded(capacity)` + `baml.spawn.TaskId.current()`.
// Port of `lib/bombadil-browser/src/browser/inbox.rs`.

const OWN_CAPACITY: int = 4;

/// Once-initialized consumer `TaskId` shared between `InboxSender` and `InboxReceiver`.
class _ConsumerTaskSlot {
    task_id: baml.spawn.TaskId?,

    function new() -> _ConsumerTaskSlot throws never {
        _ConsumerTaskSlot { task_id: null }
    }

    function get(self) -> baml.spawn.TaskId? throws never {
        baml.sync.atomic(self, () -> baml.spawn.TaskId? { self.task_id })
    }

    function get_or_init(self, id: baml.spawn.TaskId) -> baml.spawn.TaskId throws never {
        baml.sync.atomic(self, () -> baml.spawn.TaskId {
            if let existing: baml.spawn.TaskId = self.task_id {
                existing
            } else {
                self.task_id = id;
                id
            }
        })
    }
}

/// An event queue whose consumer can send to itself without blocking. Own
/// events are taken before external ones.
class InboxReceiver<Event> {
    external_rx: baml.sync.Channel<Event>,
    own: stdx.ring_buffer.RingBuffer<Event>,
    _consumer: _ConsumerTaskSlot,

    function next(self) -> Event? throws never {
        self._consumer.get_or_init(baml.spawn.TaskId.current());
        if let own_ev: Event = self.own.pop() {
            return own_ev;
        }
        self.external_rx.recv() catch (_) {
            baml.sync.ChannelClosed => null,
        }
    }

    function send_to_self(self, event: Event) -> void throws never {
        if (self.own.len() >= OWN_CAPACITY) {
            baml.sys.panic("too many events sent to self");
        }
        self.own.push(event);
    }

    /// Closes the underlying external channel.
    function close(self) -> void throws never {
        self.external_rx.close();
    }
}

/// Sender handle to an `InboxReceiver<Event>`.
class InboxSender<Event> {
    external_tx: baml.sync.Channel<Event>,
    _consumer: _ConsumerTaskSlot,

    /// Panics on the consumer task, where a full queue would deadlock.
    function send(self, event: Event) -> void throws baml.sync.ChannelClosed {
        if let consumer_id: baml.spawn.TaskId = self._consumer.get() {
            if (consumer_id == baml.spawn.TaskId.current()) {
                baml.sys.panic("the inbox consumer must use InboxReceiver::send_to_self");
            }
        }
        self.external_tx.send(event);
    }

    /// Closes the underlying channel so `InboxReceiver.next()` returns `null`
    /// once buffered items drain.
    function close(self) -> void throws never {
        self.external_tx.close();
    }

    function clone(self) -> InboxSender<Event> throws never {
        InboxSender<Event> {
            external_tx: self.external_tx,
            _consumer: self._consumer,
        }
    }
}

/// Creates a bounded `(InboxSender<Event>, InboxReceiver<Event>)` pair.
function inbox<Event>(capacity: int) -> (InboxSender<Event>, InboxReceiver<Event>)
    throws baml.errors.InvalidArgument
{
    let ch: baml.sync.Channel<Event> = baml.sync.Channel.bounded(capacity);
    let consumer = _ConsumerTaskSlot.new();
    let own = stdx.ring_buffer.RingBuffer.new<Event>(OWN_CAPACITY) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    (
        InboxSender<Event> {
            external_tx: ch,
            _consumer: consumer,
        },
        InboxReceiver<Event> {
            external_rx: ch,
            own: own,
            _consumer: consumer,
        },
    )
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/browser/inbox.rs)
// ============================================================================

testset "inbox" {
    test "inbox_takes_own_events_first" {
        hegel_test.hegel(
            (tc) -> {
                let capacity = tc.draw(hegel_test.integers(1, 4));
                let (let sender, let events_rx) = inbox<int>(capacity);
                let own_expected: int[] = [];
                let external_expected: int[] = [];
                let steps = tc.draw(hegel_test.integers(0, 64));
                let step = 0;
                while (step < steps) {
                    let op = tc.draw(hegel_test.integers(0, 2));
                    if (op == 0 && external_expected.length() < capacity) {
                        let ev = tc.draw(hegel_test.integers(0, 255));
                        sender.external_tx.send(ev);
                        external_expected.push(ev);
                    } else if (op == 1 && own_expected.length() < OWN_CAPACITY) {
                        let ev = tc.draw(hegel_test.integers(0, 255));
                        events_rx.send_to_self(ev);
                        own_expected.push(ev);
                    } else if (own_expected || external_expected) {
                        let expected = if (own_expected) {
                            own_expected.shift()
                        } else {
                            external_expected.shift()
                        };
                        assert.equal(events_rx.next(), expected);
                    }
                    step += 1;
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "inbox_sender_delivers_from_other_threads" {
        let (let sender, let events_rx) = inbox<int>(1);
        events_rx.send_to_self(1);
        assert.equal(events_rx.next(), 1);
        let producer = spawn {
            sender.send(2) catch (_) {
                baml.sync.ChannelClosed => {},
            };
            sender.close();
        };
        assert.equal(events_rx.next(), 2);
        await producer;
        assert.equal(events_rx.next(), null)
    }

    test "inbox_sender_panics_on_consumer_thread" {
        let (let sender, let events_rx) = inbox<int>(1);
        events_rx.send_to_self(1);
        assert.equal(events_rx.next(), 1);
        let panic_msg = {
            sender.send(2) catch (_) {
                baml.sync.ChannelClosed => {},
            };
            ""
        } catch (e) {
            let p: baml.panics.Panic => p.to_string(),
        };
        assert.contains(panic_msg, "must use InboxReceiver::send_to_self")
    }

    test "inbox_panics_on_too_many_own_events" {
        let (_, let events_rx) = inbox<int>(1);
        let panic_msg = {
            let i = 0;
            while (i <= OWN_CAPACITY) {
                events_rx.send_to_self(i);
                i += 1;
            }
            ""
        } catch (e) {
            let p: baml.panics.Panic => p.to_string(),
        };
        assert.contains(panic_msg, "too many events sent to self")
    }
}
