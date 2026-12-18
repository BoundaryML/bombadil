/// Error raised by PTY lifecycle or I/O operations.
class PtyError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `PtyError: ${self.message}`
        }
    }
}

/// Error raised by Ghostty VT emulation, snapshot, or rendering operations.
class TerminalError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `TerminalError: ${self.message}`
        }
    }
}

/// Configuration for spawning a child process inside a PTY.
class PtySpawnConfig {
    command: string,
    args: string[],
    rows: int,
    cols: int,
    env: map<string, string>?,
    cwd: string?,
}

/// Exit status of a terminated child process.
class ProcessExitStatus {
    code: int,
    signal: string?,

    function is_success(self) -> bool {
        self.code == 0 && self.signal == null
    }
}

/// A non-empty chunk of bytes read from the PTY.
class PtyChunk {
    data: uint8array,
}

/// No bytes arrived before the read timeout elapsed.
class PtyEmpty {}

/// The PTY output stream reached EOF.
class PtyEnded {}

/// Result of a PTY read operation.
type PtyReadResult = PtyChunk | PtyEmpty | PtyEnded;

/// Dimensions of a terminal grid in rows and columns.
class TerminalSize {
    rows: int,
    cols: int,

    function cell_count(self) -> int {
        self.rows * self.cols
    }
}

/// Visual shape of the terminal cursor.
enum CursorVisualStyle {
    Bar,
    Block,
    Underline,
    BlockHollow,
    Unknown,
}

/// Default / unset terminal color.
class ColorNone {}

/// Indexed 256-color palette entry (0..255).
class ColorPalette {
    index: int,
}

/// 24-bit truecolor RGB color (each channel 0..255).
class ColorRgb {
    r: int,
    g: int,
    b: int,
}

/// Terminal foreground, background, underline, or cursor color.
type TerminalColor = ColorNone | ColorPalette | ColorRgb;

/// Terminal cell underline decoration style.
enum UnderlineStyle {
    None,
    Single,
    Double,
    Curly,
    Dotted,
    Dashed,
}

/// Boolean text-styling flags on a terminal cell.
class CellAttributes {
    bold: bool,
    italic: bool,
    blink: bool,
    inverse: bool,
    strikethrough: bool,
    dim: bool,
    invisible: bool,
    overline: bool,

    function is_empty(self) -> bool {
        !self.bold
            && !self.italic
            && !self.blink
            && !self.inverse
            && !self.strikethrough
            && !self.dim
            && !self.invisible
            && !self.overline
    }

    /// Encodes attributes into the 8-bit Bombadil schema bitmask.
    function to_bitmask(self) -> int {
        let bits: (bool, int)[] = [
            (self.bold, 1),
            (self.italic, 2),
            (self.blink, 4),
            (self.inverse, 8),
            (self.strikethrough, 16),
            (self.dim, 32),
            (self.invisible, 64),
            (self.overline, 128),
        ];
        bits.reduce(
            (acc, entry) -> {
                if (entry.0) {
                    acc + entry.1
                } else {
                    acc
                }
            },
            0,
        )
    }
}

/// Complete visual style of a terminal cell.
class CellStyle {
    foreground: TerminalColor,
    background: TerminalColor,
    underline_color: TerminalColor,
    underline: UnderlineStyle,
    attributes: CellAttributes,
}

/// A cell containing a visible character or grapheme cluster.
class OccupiedCell {
    text: string,
    wide: bool,
    style: CellStyle,
}

/// An empty / blank cell.
class EmptyCell {
    style: CellStyle,
}

/// Trailing half of a double-width character.
class ContinuationCell {
    style: CellStyle,
}

/// One cell in a terminal viewport grid.
type TerminalCell = OccupiedCell | EmptyCell | ContinuationCell;

/// Row-major viewport grid of terminal cells.
class TerminalGrid {
    size: TerminalSize,
    cells: TerminalCell[],

    /// Returns the cell at 0-based `(row, col)`, or `null` if out of bounds.
    function cell_at(self, row: int, col: int) -> TerminalCell? {
        if (row < 0 || row >= self.size.rows || col < 0 || col >= self.size.cols) {
            return null;
        }
        self.cells.at(row * self.size.cols + col)
    }

    /// Returns the text of a single 0-based row (without trimming trailing spaces).
    function row_text(self, row: int) -> string {
        if (row < 0 || row >= self.size.rows) {
            return "";
        }
        let start = row * self.size.cols;
        self.cells
            .slice(start, start + self.size.cols)
            .map((cell) -> {
                match (cell) {
                    let occ: OccupiedCell => occ.text,
                    EmptyCell => " ",
                    ContinuationCell => "",
                }
            })
            .join("")
    }

    /// Returns every row of the grid with trailing ASCII spaces stripped.
    function plain_lines(self) -> string[] {
        let lines: string[] = [];
        let row = 0;
        while (row < self.size.rows) {
            lines.push(self.row_text(row).trim_end());
            row += 1;
        }
        lines
    }
}

/// Cursor position and visual state in the terminal viewport.
class TerminalCursor {
    row: int,
    col: int,
    visible: bool,
    blinking: bool,
    visual_style: CursorVisualStyle,
    color: TerminalColor,
}

/// Active mouse tracking mode reported by the terminal.
enum MouseTracking {
    None,
    X10,
    Normal,
    Button,
    Any,
}

/// Wire encoding format used for mouse event reports.
enum MouseFormat {
    X10,
    Utf8,
    Sgr,
    Urxvt,
    SgrPixels,
}

/// Combined mouse tracking and format state.
class MouseMode {
    tracking: MouseTracking,
    format: MouseFormat,
    enabled: bool,
}

/// Synchronized-output (DEC mode 2026) redraw progress.
class RenderProgress {
    held: bool,
    completed: int,
}

/// Scrollbar geometry and scrollback metrics.
class ScrollbarInfo {
    total: int,
    offset: int,
    len: int,
    scrollback_rows: int,
    total_rows: int,
    viewport_active: bool,
}

/// Full structured snapshot of the Ghostty terminal state.
class TerminalSnapshot {
    size: TerminalSize,
    grid: TerminalGrid,
    cursor: TerminalCursor,
    title: string,
    pwd: string,
    is_alt_screen: bool,
    is_synchronized_output: bool,
    render_progress: RenderProgress,
    mouse_mode: MouseMode,
    scrollbar: ScrollbarInfo,
}
