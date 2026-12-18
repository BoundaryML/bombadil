/// Low-level PTY child process backed by `portable-pty`.
///
/// Spawns a child attached to a native PTY with dedicated background reader
/// and writer OS threads so writes never deadlock and reads support bounded
/// timeouts via `baml.spawn_blocking`. Automatically kills and reaps the child
/// on `Drop`.
rust class RawPty {
    /// Starts a new PTY child process with the given configuration.
    rust function start(config: PtySpawnConfig) -> RawPty throws PtyError

    /// Waits up to `timeout_ms` milliseconds for the next output chunk.
    /// Returns `PtyChunk`, `PtyEmpty` on timeout, or `PtyEnded` on EOF.
    //rust:async
    rust function read_timeout(self, timeout_ms: int) -> PtyReadResult throws PtyError

    /// Immediately returns the next queued output chunk without blocking.
    rust function try_read(self) -> PtyReadResult throws PtyError

    /// Enqueues raw bytes to write to the PTY input stream.
    /// Returns `true` if queued, `false` if the input queue was full and dropped.
    rust function write(self, data: uint8array) -> bool throws PtyError

    /// Enqueues UTF-8 text to write to the PTY input stream.
    /// Returns `true` if queued, `false` if the input queue was full and dropped.
    rust function write_text(self, text: string) -> bool throws PtyError

    /// Resizes the PTY window to `rows` x `cols`.
    rust function resize(self, rows: int, cols: int) -> void throws PtyError

    /// Non-blocking check for child exit status; returns `null` if still running.
    rust function try_wait(self) -> ProcessExitStatus? throws PtyError

    /// Waits asynchronously until the child process exits and returns its status.
    //rust:async
    rust function wait(self) -> ProcessExitStatus throws PtyError

    /// Terminates and reaps the child process and closes the PTY. Idempotent.
    rust function kill(self) -> void

    /// Returns `true` if the child process is still running.
    rust function is_alive(self) -> bool

    /// Number of input writes dropped because the PTY input queue was full.
    rust function dropped_input_count(self) -> int

    /// Monotonic milliseconds since PTY spawn when input was last dropped, or `null`.
    rust function last_input_dropped_ms(self) -> int?

    /// Monotonic milliseconds elapsed since this PTY was spawned.
    rust function elapsed_ms(self) -> int
}

/// Convenience helper to spawn a PTY with common defaults.
function spawn_pty(
    command: string,
    args: string[] = [],
    rows: int = 24,
    cols: int = 80,
    env: map<string, string>? = null,
    cwd: string? = null,
) -> RawPty throws PtyError {
    RawPty.start(PtySpawnConfig {
        command: command,
        args: args,
        rows: rows,
        cols: cols,
        env: env,
        cwd: cwd,
    })
}
