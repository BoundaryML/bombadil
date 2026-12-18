pub const FNV_OFFSET: u64 = 0xcbf2_9ce4_8422_2325;
pub const BLOCK_ID_BITS: u32 = 31;
const BLOCK_ID_MASK: u64 = (1 << BLOCK_ID_BITS) - 1;

/// Continues the FNV-1a 64-bit hash `hash` with `bytes`.
pub fn fnv1a64_from(mut hash: u64, bytes: impl IntoIterator<Item = u8>) -> u64 {
    for byte in bytes {
        hash ^= u64::from(byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// The ID of the `ordinal`th block of `function` in `script`. Structural,
/// so stable across loads; 31 bits, so exact in JavaScript's int32
/// operations.
pub fn block_id(script: &str, function: &str, ordinal: u32) -> u32 {
    BlockIdPrefix::new(script, function).id(ordinal)
}

/// The script and function part of a block ID, hashed once.
#[derive(Clone, Copy, Debug)]
pub struct BlockIdPrefix(u64);

impl BlockIdPrefix {
    pub fn new(script: &str, function: &str) -> Self {
        let bytes =
            script.bytes().chain([0]).chain(function.bytes()).chain([0]);
        BlockIdPrefix(fnv1a64_from(FNV_OFFSET, bytes))
    }

    pub fn id(self, ordinal: u32) -> u32 {
        self.id_attempt(ordinal, 0)
    }

    /// The ID of a block, where `attempt` is how many IDs we tried before
    /// and found taken. A block gets the first ID that no earlier block in
    /// its script has, so IDs never repeat within a script.
    pub fn id_attempt(self, ordinal: u32, attempt: u32) -> u32 {
        let mut hash = fnv1a64_from(self.0, ordinal.to_le_bytes());
        if attempt > 0 {
            hash = fnv1a64_from(hash, attempt.to_le_bytes());
        }
        ((hash ^ (hash >> BLOCK_ID_BITS) ^ (hash >> (2 * BLOCK_ID_BITS)))
            & BLOCK_ID_MASK) as u32
    }
}
