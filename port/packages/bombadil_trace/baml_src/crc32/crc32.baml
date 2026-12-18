// IEEE 802.3 CRC-32 (polynomial 0xEDB88320), matching `crc32fast` and `gzip`.

const CRC32_POLY: int = 0xEDB88320;
const U32_MASK: int = 0xFFFFFFFF;

function build_table() -> int[] throws never {
    let table: int[] = [];
    let i = 0;
    while (i < 256) {
        let crc = i;
        let bit = 0;
        while (bit < 8) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ CRC32_POLY;
            } else {
                crc = crc >> 1;
            }
            bit += 1;
        }
        table.push(crc & U32_MASK);
        i += 1;
    }
    table
}

const CRC32_TABLE: int[] = build_table();

/// Streaming IEEE CRC-32 hasher matching `crc32fast::Hasher`.
class Hasher {
    state: int,

    /// Creates a new CRC-32 hasher in its initial state.
    function new() -> Self throws never {
        Hasher { state: U32_MASK }
    }

    /// Feeds `data` into the running CRC-32 computation.
    function update(self, data: uint8array) -> void throws never {
        let crc = self.state;
        let len = data.length();
        let i = 0;
        while (i < len) {
            let idx = (crc ^ data[i]) & 0xFF;
            crc = (crc >> 8) ^ CRC32_TABLE[idx];
            i += 1;
        }
        self.state = crc & U32_MASK;
    }

    /// Returns the finalized unsigned 32-bit IEEE CRC-32 checksum.
    function finalize(self) -> int throws never {
        (self.state ^ U32_MASK) & U32_MASK
    }
}

/// Computes the IEEE CRC-32 checksum of `data`.
function hash(data: uint8array) -> int throws never {
    let hasher = Hasher.new();
    hasher.update(data);
    hasher.finalize()
}

testset "crc32" {
    test "matches IEEE check value and bombadil golden checksums" {
        assert.equal(hash(b""), 0);
        assert.equal(hash(b"123456789"), 0xCBF43926);
        assert.equal(hash(b"{}"), 0xA3A6BF43);
        assert.equal(hash(b"ab"), 0x9E83486D);

        // Envelope header for Terminal: "BMBDTRC\0", version 1, driver 1
        let env_prefix = uint8array.from_array([66, 77, 66, 68, 84, 82, 67, 0, 1, 0, 1, 0]);
        assert.equal(hash(env_prefix), 0xEE2D153A);

        // Streaming produces identical results to one-shot.
        let h = Hasher.new();
        h.update(b"1234");
        h.update(b"");
        h.update(b"56789");
        assert.equal(h.finalize(), 0xCBF43926)
    }

    test "streaming splits at every boundary match one-shot" {
        let sample = b"The quick brown fox jumps over the lazy dog";
        let expected = hash(sample);
        assert.equal(expected, 0x414FA339);
        let split = 0;
        while (split <= sample.length()) {
            let h = Hasher.new();
            h.update(sample.slice(0, split));
            h.update(sample.slice(split, sample.length()));
            assert.equal(h.finalize(), expected);
            split += 1;
        }
        assert.is_true(true)
    }

    test "handles high bytes 0x80..0xFF without sign extension" {
        let all_bytes: int[] = [];
        let i = 0;
        while (i < 256) {
            all_bytes.push(i);
            i += 1;
        }
        let data = uint8array.from_array(all_bytes);
        // Standard IEEE CRC-32 of bytes 0x00..=0xFF is 0x29058C73.
        assert.equal(hash(data), 0x29058C73)
    }

    test "large repeated buffer streaming equals one-shot" {
        let chunk = root.repeat_byte(0xAB, 4096);
        let full = root.repeat_byte(0xAB, 16384);
        let h = Hasher.new();
        h.update(chunk);
        h.update(chunk);
        h.update(chunk);
        h.update(chunk);
        assert.equal(h.finalize(), hash(full))
    }
}
