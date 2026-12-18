// Record tags for Bombadil binary traces (`trace.bin`).

/// The JSON metadata of a state without a payload.
const STATE: int = 1;

/// Driver-defined bytes for the `STATE_WITH_PAYLOAD` record before it.
const STATE_PAYLOAD: int = 2;

/// The JSON metadata of a state whose payload follows.
const STATE_WITH_PAYLOAD: int = 3;

// 4 is reserved for payload references.

/// Marks the trace as finished. Empty, and last in the file.
const END: int = 5;

/// A zstd-compressed chunk of records.
const CHUNK: int = 6;

/// Set on tags that readers which don't know them may skip.
const OPTIONAL: int = 0x8000;

/// How the run ended, if not after a state. Driver-defined JSON, after
/// the last state.
const ERROR: int = OPTIONAL | 1;
