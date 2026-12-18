/// Immutable, `Arc`-shared terminal frame snapshot captured from `GhosttyTerminal`.
/// Shared zero-copy with `boa_js` so JS extractors read rows lazily without JSON marshaling.
rust class GridSnapshot {
    /// Constructs a `GridSnapshot` from explicit BAML grids (used by synthetic tests).
    rust function from_grids(
        screen: TerminalGrid,
        scrollback: TerminalGrid,
        scroll_offset: int,
        cursor: TerminalCursor,
    ) -> GridSnapshot

    /// Number of viewport screen rows.
    rust function rows(self) -> int

    /// Number of viewport screen columns.
    rust function cols(self) -> int

    /// Number of scrollback rows.
    rust function scrollback_rows(self) -> int

    /// Number of scrollback columns.
    rust function scrollback_cols(self) -> int

    /// Scrollbar offset from the top of scrollback.
    rust function scroll_offset(self) -> int

    /// Cursor state captured with this frame.
    rust function cursor(self) -> TerminalCursor

    /// Plain text of 0-based screen `row` (a space per empty cell), or `null` if out of bounds.
    rust function row_text(self, row: int) -> string?

    /// Cell at 0-based `(row, col)` on the screen, or `null` if out of bounds.
    rust function cell_at(self, row: int, col: int) -> TerminalCell?

    /// Renders the screen with ANSI SGR styling for live terminal output.
    rust function render_ansi(self) -> string

    /// Materializes the full screen `TerminalGrid` on demand.
    rust function to_grid(self) -> TerminalGrid

    /// Materializes the full scrollback `TerminalGrid` on demand.
    rust function to_scrollback_grid(self) -> TerminalGrid
}

/// Stateful VT100/xterm terminal emulator backed by `libghostty-vt`.
rust class GhosttyTerminal {
    /// Creates a new Ghostty terminal with the given `rows` and `cols`.
    rust function new(rows: int, cols: int) -> GhosttyTerminal throws TerminalError

    /// Decodes a Ghostty binary snapshot (`GHOSTSNP`) into a live terminal.
    rust function from_snapshot(data: uint8array) -> GhosttyTerminal throws TerminalError

    /// Configures the maximum scrollback line limit (`null` for unlimited).
    rust function set_scrollback_max_lines(self, max_lines: int?) -> void throws TerminalError

    /// Configures the maximum unfinished escape-sequence bytes kept for snapshots.
    rust function set_continuation_max_bytes(self, max_bytes: int) -> void throws TerminalError

    /// Feeds raw VT bytes into the terminal parser.
    rust function feed(self, data: uint8array) -> void

    /// Feeds UTF-8 text / escape sequences into the terminal parser.
    rust function feed_text(self, text: string) -> void

    /// Drains any response bytes emitted by the terminal (e.g. DSR / DA replies).
    rust function take_pty_writes(self) -> uint8array[]

    /// Resizes the terminal to `rows` x `cols`.
    rust function resize(self, rows: int, cols: int) -> void throws TerminalError

    /// Performs a full terminal reset (RIS).
    rust function reset(self) -> void

    /// Scrolls the viewport to the top of scrollback.
    rust function scroll_top(self) -> void throws TerminalError

    /// Scrolls the viewport to the active bottom area.
    rust function scroll_bottom(self) -> void throws TerminalError

    /// Scrolls the viewport by `delta` rows (negative scrolls up into history).
    rust function scroll_delta(self, delta: int) -> void throws TerminalError

    /// Scrolls the viewport to an absolute 0-based `row` offset from scrollback top.
    rust function scroll_to_row(self, row: int) -> void throws TerminalError

    /// Returns the current terminal dimensions.
    rust function size(self) -> TerminalSize

    /// Returns the current terminal window title (set via OSC 0 / OSC 2).
    rust function title(self) -> string throws TerminalError

    /// Returns the current working directory (set via OSC 7).
    rust function pwd(self) -> string throws TerminalError

    /// Returns `true` if the alternate screen buffer is active.
    rust function is_alt_screen(self) -> bool throws TerminalError

    /// Returns `true` if synchronized output (DEC mode 2026) is currently held.
    rust function is_synchronized_output(self) -> bool throws TerminalError

    /// Returns synchronized-output hold state and completed redraw count.
    rust function render_progress(self) -> RenderProgress

    /// Returns the current mouse tracking and wire-format mode.
    rust function mouse_mode(self) -> MouseMode throws TerminalError

    /// Queries an arbitrary DEC (`is_dec = true`) or ANSI (`is_dec = false`) mode.
    rust function mode(self, mode_num: int, is_dec: bool) -> bool throws TerminalError

    /// Sets an arbitrary DEC (`is_dec = true`) or ANSI (`is_dec = false`) mode.
    rust function set_mode(self, mode_num: int, is_dec: bool, value: bool) -> void
        throws TerminalError

    /// Returns scrollbar geometry and scrollback line counts.
    rust function scrollbar(self) -> ScrollbarInfo throws TerminalError

    /// Returns the current cursor state.
    rust function cursor(self) -> TerminalCursor throws TerminalError

    /// Captures a compact, `Arc`-shared frame snapshot (screen grid, cursor, scroll offset)
    /// without allocating per-cell BAML objects.
    rust function capture_frame(self) -> GridSnapshot throws TerminalError

    /// Extracts a complete structured snapshot of the viewport, cursor, and modes.
    rust function snapshot(self) -> TerminalSnapshot throws TerminalError

    /// Encodes Ghostty's full binary snapshot (`GHOSTSNP`) of screens, scrollback, and modes.
    rust function encode_snapshot(self) -> uint8array throws TerminalError

    /// Renders every viewport row as plain text (trailing spaces trimmed, blank rows kept).
    rust function render_plain_lines(self) -> string[] throws TerminalError

    /// Renders the viewport as plain text with rows joined by `\n`.
    rust function render_plain_text(self) -> string throws TerminalError

    /// Renders every viewport row with ANSI/VT style escape sequences (OSC 8 stripped).
    rust function render_ansi_lines(self) -> string[] throws TerminalError

    /// Renders the viewport with ANSI/VT escape sequences joined by `\n`.
    rust function render_ansi_text(self) -> string throws TerminalError
}

/// Renders the viewport screen of an encoded Ghostty binary snapshot (`GHOSTSNP`).
/// If `scroll_offset` is `null`, renders the active screen at the bottom of scrollback.
rust function render_snapshot_screen(
    snapshot: uint8array,
    scroll_offset: int?,
    color: bool,
) -> string[] throws TerminalError
