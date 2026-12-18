/// Sentinel stored in unused slots of `RingBuffer` so nullable `T` values
/// remain distinct from uninitialized slots and popped entries can be GC'd.
class _EmptySlot {}

/// Fixed-capacity FIFO ring buffer that evicts the oldest item when full.
class RingBuffer<T> {
    data: (T | _EmptySlot)[],
    cap: int,
    head: int,
    tail: int,
    count: int,

    /// Creates an empty `RingBuffer` with the given positive `capacity`.
    function new(capacity: int) -> RingBuffer<T> throws baml.errors.InvalidArgument {
        if (capacity <= 0) {
            throw baml.errors.InvalidArgument {
                message: `ring buffer capacity must be positive, got ${capacity}`,
            };
        }
        let data: (T | _EmptySlot)[] = [];
        let i = 0;
        while (i < capacity) {
            data.push(_EmptySlot {});
            i += 1;
        }
        RingBuffer {
            data: data,
            cap: capacity,
            head: 0,
            tail: 0,
            count: 0,
        }
    }

    /// Maximum number of elements the ring buffer can hold.
    function capacity(self) -> int throws never {
        self.cap
    }

    /// Appends `value` to the back of the buffer. If the buffer was already at
    /// capacity, evicts and returns the oldest element; otherwise returns `null`.
    function push(self, value: T) -> T? throws never {
        let evicted: T? = if (self.count == self.cap) {
            let old = self.read_slot(self.head);
            self.head = (self.head + 1) % self.cap;
            old
        } else {
            self.count += 1;
            null
        };
        self.data[self.tail] = value;
        self.tail = (self.tail + 1) % self.cap;
        evicted
    }

    /// Removes and returns the oldest element, or `null` if empty.
    function pop(self) -> T? throws never {
        if (self.count == 0) {
            return null;
        }
        let value = self.read_slot(self.head);
        self.data[self.head] = _EmptySlot {};
        self.head = (self.head + 1) % self.cap;
        self.count -= 1;
        value
    }

    /// Number of elements currently stored.
    function len(self) -> int throws never {
        self.count
    }

    /// Returns `true` if the buffer contains no elements.
    function is_empty(self) -> bool throws never {
        self.count == 0
    }

    /// Returns the oldest element without removing it, or `null` if empty.
    function first(self) -> T? throws never {
        if (self.count == 0) {
            return null;
        }
        self.read_slot(self.head)
    }

    /// Returns the newest element without removing it, or `null` if empty.
    function last(self) -> T? throws never {
        if (self.count == 0) {
            return null;
        }
        let index = if (self.tail == 0) {
            self.cap - 1
        } else {
            self.tail - 1
        };
        self.read_slot(index)
    }

    /// Removes all elements from the buffer.
    function clear(self) -> void throws never {
        while (self.count > 0) {
            self.data[self.head] = _EmptySlot {};
            self.head = (self.head + 1) % self.cap;
            self.count -= 1;
        }
        self.head = 0;
        self.tail = 0;
    }

    /// Collects all elements from oldest to newest into an array.
    function to_array(self) -> T[] throws never {
        let out: T[] = [];
        let i = 0;
        while (i < self.count) {
            let idx = (self.head + i) % self.cap;
            out.push(self.read_slot(idx));
            i += 1;
        }
        out
    }

    function read_slot(self, index: int) -> T {
        match (self.data[index]) {
            _EmptySlot => baml.sys.panic(`ring buffer slot ${index} unexpectedly empty`),
            let val: T => val,
        }
    }

    implements baml.iter.Iterable {
        type Item = T;
        type Error = never;

        function iter(self) -> baml.iter.Iterator<Item = T, Error = never> {
            Iter {
                buffer: self,
                current: 0,
                remaining: self.count,
            }
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            let items = self.to_array().map((v) -> { `${v}` }).join(", ");
            `RingBuffer { len: ${self.count}, values: [${items}] }`
        }
    }
}

/// Iterator yielding elements of a `RingBuffer` from oldest to newest.
class Iter<T> {
    buffer: RingBuffer<T>,
    current: int,
    remaining: int,

    /// Exact number of elements remaining in this iterator.
    function len(self) -> int throws never {
        self.remaining
    }

    implements baml.iter.Iterable {
        type Item = T;
        type Error = never;

        function iter(self) -> baml.iter.Iterator<Item = T, Error = never> {
            self
        }
    }

    implements baml.iter.Iterator {
        type Item = T;
        type Error = never;

        function next(self) -> T | baml.iter.Done {
            if (self.remaining == 0) {
                return baml.iter.Done {};
            }
            let index = (self.buffer.head + self.current) % self.buffer.cap;
            self.current += 1;
            self.remaining -= 1;
            self.buffer.read_slot(index)
        }
    }
}

// ============================================================================
// Tests
// ============================================================================

const TEST_CAP = 8;

function check_ring_matches_model(ring: RingBuffer<int>, model: int[]) -> void {
    assert.equal(ring.len(), model.length());
    assert.equal(ring.is_empty(), model.length() == 0);
    assert.equal(ring.to_array(), model);
    assert.equal(ring.first(), model.at(0));
    assert.equal(ring.last(), model.at(-1));

    let iterated: int[] = [];
    for (let v in ring) {
        iterated.push(v);
    }
    assert.equal(iterated, model);
}

testset "ring_buffer" {
    test "ring_buffer_matches_vecdeque" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            7,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            26,
            27,
            28,
            29,
            30,
            31,
        ]));

        let trial = 0;
        while (trial < 100) {
            let ring = RingBuffer.new<int>(TEST_CAP);
            let model: int[] = [];

            let step = 0;
            while (step < 40) {
                let is_push = int.random(0, 2, rng = rng) == 1;
                if (is_push) {
                    let value = int.random(-1000, 1000, rng = rng);
                    if (model.length() < TEST_CAP) {
                        assert.equal(ring.push(value), null);
                        model.push(value);
                    } else {
                        let expected_evicted = model.shift();
                        assert.equal(ring.push(value), expected_evicted);
                        model.push(value);
                    }
                } else {
                    assert.equal(ring.pop(), model.shift());
                }
                assert.is_true(model.length() <= TEST_CAP);
                check_ring_matches_model(ring, model);
                step += 1;
            }
            trial += 1;
        }
        assert.equal(trial, 100)
    }

    test "drains_to_empty_in_lockstep" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            99,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            26,
            27,
            28,
            29,
            30,
            31,
        ]));

        let trial = 0;
        while (trial < 100) {
            let ring = RingBuffer.new<int>(TEST_CAP);
            let model: int[] = [];
            let op_count = int.random(0, 51, rng = rng);

            let i = 0;
            while (i < op_count) {
                if (int.random(0, 2, rng = rng) == 1) {
                    let v = int.random(-10000, 10000, rng = rng);
                    if (model.length() < TEST_CAP) {
                        assert.equal(ring.push(v), null);
                        model.push(v);
                    } else {
                        assert.equal(ring.push(v), model.shift());
                        model.push(v);
                    }
                } else {
                    assert.equal(ring.pop(), model.shift());
                }
                i += 1;
            }

            while (true) {
                let a = ring.pop();
                let b = model.shift();
                assert.equal(a, b);
                if (a == null) {
                    break;
                }
            }
            assert.is_true(ring.is_empty());
            trial += 1;
        }
        assert.equal(trial, 100)
    }

    test "formatting_clear_and_invalid_capacity" {
        let ring = RingBuffer.new<int>(3);
        assert.equal(ring.capacity(), 3);
        assert.equal(`${ring}`, "RingBuffer { len: 0, values: [] }");
        ring.push(1);
        ring.push(2);
        ring.push(3);
        ring.push(4);
        assert.equal(`${ring}`, "RingBuffer { len: 3, values: [2, 3, 4] }");

        ring.clear();
        assert.is_true(ring.is_empty());
        assert.equal(ring.first(), null);
        assert.equal(ring.last(), null);

        let err = RingBuffer.new<int>(0) catch (e) {
            baml.errors.InvalidArgument => "invalid",
        };
        assert.equal(err, "invalid")
    }

    test "supports_nullable_elements_and_iterator_adapters" {
        let ring = RingBuffer.new<int?>(3);
        ring.push(1);
        ring.push(null);
        ring.push(3);
        assert.equal(ring.to_array(), [1, null, 3]);
        assert.equal(ring.iter().collect(), [1, null, 3]);

        // Evicting 1 when pushing null preserves the remaining [null, 3, null]
        assert.equal(ring.push(null), 1);
        assert.equal(ring.to_array(), [null, 3, null]);
        assert.equal(ring.pop(), null);
        assert.equal(ring.pop(), 3);
        assert.equal(ring.pop(), null);
        assert.is_true(ring.is_empty())
    }
}
