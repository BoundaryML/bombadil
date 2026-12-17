// FNV-1a, for hashes that end up in files (traces, cached scripts, coverage
// tables): a fixed algorithm, so they are the same across versions, unlike
// `DefaultHasher`'s. See:
// https://en.wikipedia.org/wiki/Fowler%E2%80%93Noll%E2%80%93Vo_hash_function
//
// BAML's `int` is a 64-bit two's-complement signed word with wrapping
// arithmetic, so bitwise XOR (`^`) and wrapping multiplication (`*`) produce
// the exact same 64-bit pattern as Rust's `u64`.

/// FNV-1a 64-bit offset basis (`0xcbf2_9ce4_8422_2325` as a 64-bit bit pattern).
const FNV_OFFSET = (0xcbf2_9ce4 << 32) | 0x8422_2325;

/// FNV-1a 64-bit prime (`0x0000_0100_0000_01b3`).
const FNV_PRIME = 0x0000_0100_0000_01b3;

/// Computes the 64-bit FNV-1a hash of `bytes`.
function fnv1a64(bytes: uint8array) -> int throws never {
    fnv1a64_from(FNV_OFFSET, bytes)
}

/// Continues the FNV-1a hash `hash` with `bytes`.
function fnv1a64_from(hash: int, bytes: uint8array) -> int throws never {
    let h = hash;
    let i = 0;
    let n = bytes.length();
    while (i < n) {
        h = (h ^ (bytes[i] & 0xFF)) * FNV_PRIME;
        i += 1;
    }
    h
}

/// Interprets a 64-bit hash `bits` as an unsigned 64-bit `bigint` in `[0, 2^64 - 1]`.
function as_u64(bits: int) -> bigint throws never {
    if (bits >= 0) {
        bits + 0n
    } else {
        bits + 0n + (1n << 64)
    }
}

/// Formats a 64-bit hash `bits` as a 16-digit lowercase hex string.
function to_hex64(bits: int) -> string throws never {
    let buf = uint8array.zeroes(8) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let i = 0;
    while (i < 8) {
        buf[i] = (bits >> ((7 - i) * 8)) & 0xFF;
        i += 1;
    }
    buf.to_hex()
}

/// FNV-1a, with integers written little-endian and `usize`/`isize` as 64 bits,
/// so that hashes are the same on every platform.
class StableHasher {
    state: int,

    /// Creates a new `StableHasher` initialized to `FNV_OFFSET`.
    function new() -> Self throws never {
        StableHasher { state: FNV_OFFSET }
    }

    /// Creates a new `StableHasher` initialized to `FNV_OFFSET` (matches Rust `Default`).
    function default() -> Self throws never {
        StableHasher.new()
    }

    implements baml.hash.Hasher {
        function write(self, bytes: uint8array) -> null {
            self.state = fnv1a64_from(self.state, bytes);
        }

        function finish(self) -> int {
            self.state
        }
    }

    function write_u8(self, value: int) -> void throws never {
        self.state = (self.state ^ (value & 0xFF)) * FNV_PRIME;
    }

    function write_u16(self, value: int) -> void throws never {
        self.write_le_int(value, 2);
    }

    function write_u32(self, value: int) -> void throws never {
        self.write_le_int(value, 4);
    }

    function write_u64(self, value: int) -> void throws never {
        self.write_le_int(value, 8);
    }

    function write_u128(self, value: bigint) -> void throws never {
        let i = 0;
        let h = self.state;
        while (i < 16) {
            let byte = ((value >> (i * 8)) & 0xFFn).to_int() catch (e) {
                baml.errors.InvalidArgument => 0,
            };
            h = (h ^ byte) * FNV_PRIME;
            i += 1;
        }
        self.state = h;
    }

    function write_usize(self, value: int) -> void throws never {
        self.write_u64(value);
    }

    function write_isize(self, value: int) -> void throws never {
        self.write_u64(value);
    }

    function write_i64(self, value: int) -> void throws never {
        self.write_u64(value);
    }

    function write_le_int(self, value: int, byte_count: int) -> void {
        let i = 0;
        let h = self.state;
        while (i < byte_count) {
            h = (h ^ ((value >> (i * 8)) & 0xFF)) * FNV_PRIME;
            i += 1;
        }
        self.state = h;
    }
}

// ============================================================================
// Tests
// ============================================================================

function to_le_bytes(value: int, byte_count: int) -> uint8array {
    let buf = uint8array.zeroes(byte_count) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let i = 0;
    while (i < byte_count) {
        buf[i] = (value >> (i * 8)) & 0xFF;
        i += 1;
    }
    buf
}

testset "hash" {
    test "fnv1a64_known_vectors" {
        assert.equal(
            fnv1a64(uint8array.zeroes(0)),
            (0xcbf2_9ce4 << 32) | 0x8422_2325,
        );
        assert.equal(fnv1a64("a".to_utf8()), (0xaf63_dc4c << 32) | 0x8601_ec8c);
        assert.equal(
            fnv1a64("foobar".to_utf8()),
            (0x8594_4171 << 32) | 0xf739_67e8,
        );
        assert.equal(to_hex64(fnv1a64(uint8array.zeroes(0))), "cbf29ce484222325");
        assert.equal(to_hex64(fnv1a64("a".to_utf8())), "af63dc4c8601ec8c");
        assert.equal(to_hex64(fnv1a64("foobar".to_utf8())), "85944171f73967e8");
        assert.equal(as_u64(FNV_OFFSET), 0xcbf2_9ce4_8422_2325n)
    }

    test "fnv1a64_from_streams_identically_to_concatenation" {
        let full = fnv1a64("foobar".to_utf8());
        let step1 = fnv1a64_from(FNV_OFFSET, "foo".to_utf8());
        let step2 = fnv1a64_from(step1, "bar".to_utf8());
        assert.equal(step2, full)
    }

    test "stable_hasher_writes_integers_little_endian" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            10,
            20,
            30,
            40,
            50,
            60,
            70,
            80,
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
        ]));

        let i = 0;
        while (i < 100) {
            let value = rng.random_int();
            let bytes = to_le_bytes(value, 8);

            let h64 = StableHasher.default();
            h64.write_u64(value);
            assert.equal(h64.finish(), fnv1a64(bytes));

            let h32 = StableHasher.default();
            h32.write_u32(value);
            assert.equal(h32.finish(), fnv1a64(bytes.slice(0, 4)));

            let h16 = StableHasher.default();
            h16.write_u16(value);
            assert.equal(h16.finish(), fnv1a64(bytes.slice(0, 2)));

            let husize = StableHasher.default();
            husize.write_usize(value);
            assert.equal(husize.finish(), h64.finish());

            let hisize = StableHasher.default();
            hisize.write_isize(value);
            let hi64 = StableHasher.default();
            hi64.write_i64(value);
            assert.equal(hisize.finish(), hi64.finish());

            i += 1;
        }
        assert.equal(i, 100)
    }

    test "stable_hasher_write_u128_and_hasher_interface" {
        let h128 = StableHasher.default();
        let val = 0x0102_0304_0506_0708_090a_0b0c_0d0e_0f10n;
        h128.write_u128(val);
        let expected_bytes = uint8array.from_array([
            0x10,
            0x0f,
            0x0e,
            0x0d,
            0x0c,
            0x0b,
            0x0a,
            0x09,
            0x08,
            0x07,
            0x06,
            0x05,
            0x04,
            0x03,
            0x02,
            0x01,
        ]);
        assert.equal(h128.finish(), fnv1a64(expected_bytes));

        // Implements baml.hash.Hasher, so stdlib Equals.hash works directly
        let hs = StableHasher.default();
        "foobar".hash(hs);
        let hs2 = StableHasher.default();
        "foobar".hash(hs2);
        assert.equal(hs.finish(), hs2.finish())
    }
}
