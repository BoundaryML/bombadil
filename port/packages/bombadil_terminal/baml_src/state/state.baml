// Terminal state, concrete actions, and action templates.
// Port of `lib/bombadil-terminal/src/state.rs` and action definitions from `driver.rs`.

/// Number of `TerminalAction` / `TerminalActionTemplate` variants.
const TERMINAL_ACTION_VARIANT_COUNT: int = 5;

/// Viewport geometry and scrollback offset of a terminal state.
class TerminalViewport {
    size: bombadil_schema.terminal.TerminalSize,
    scroll_offset: int,
}

// ============================================================================
// Concrete TerminalAction
// ============================================================================

class TerminalActionTypeText {
    text: string,
}

class TerminalActionResize {
    size: bombadil_schema.terminal.TerminalSize,
}

class TerminalActionClick {
    row: int,
    column: int,
}

class TerminalActionScrollUp {}

class TerminalActionScrollDown {}

type TerminalActionKind = TerminalActionTypeText
    | TerminalActionResize
    | TerminalActionClick
    | TerminalActionScrollUp
    | TerminalActionScrollDown;

/// Concrete action applied by `TerminalSession.apply`.
class TerminalAction {
    kind: TerminalActionKind,

    function type_text(text: string) -> TerminalAction throws never {
        TerminalAction {
            kind: TerminalActionTypeText { text: text },
        }
    }

    function resize(size: bombadil_schema.terminal.TerminalSize) -> TerminalAction throws never {
        TerminalAction {
            kind: TerminalActionResize { size: size },
        }
    }

    function click(row: int, column: int) -> TerminalAction throws never {
        TerminalAction {
            kind: TerminalActionClick {
                row: row,
                column: column,
            },
        }
    }

    function scroll_up() -> TerminalAction throws never {
        TerminalAction {
            kind: TerminalActionScrollUp {},
        }
    }

    function scroll_down() -> TerminalAction throws never {
        TerminalAction {
            kind: TerminalActionScrollDown {},
        }
    }

    /// Converts to the schema-level `bombadil_schema.terminal.TerminalAction`.
    function to_schema(self) -> bombadil_schema.terminal.TerminalAction throws never {
        match (self.kind) {
            let tt: TerminalActionTypeText =>
                bombadil_schema.terminal.TerminalActionTypeText { text: tt.text },
            let r: TerminalActionResize =>
                bombadil_schema.terminal.TerminalActionResize { size: r.size },
            let c: TerminalActionClick => bombadil_schema.terminal.TerminalActionClick {
                row: c.row,
                column: c.column,
            },
            TerminalActionScrollUp => bombadil_schema.terminal.TerminalActionScrollUp {},
            TerminalActionScrollDown => bombadil_schema.terminal.TerminalActionScrollDown {},
        }
    }

    /// Converts from the schema-level `bombadil_schema.terminal.TerminalAction`.
    function from_schema(action: bombadil_schema.terminal.TerminalAction) -> TerminalAction
        throws never
    {
        match (action) {
            let tt: bombadil_schema.terminal.TerminalActionTypeText =>
                TerminalAction.type_text(tt.text),
            let r: bombadil_schema.terminal.TerminalActionResize => TerminalAction.resize(r.size),
            let c: bombadil_schema.terminal.TerminalActionClick =>
                TerminalAction.click(c.row, c.column),
            bombadil_schema.terminal.TerminalActionScrollUp => TerminalAction.scroll_up(),
            bombadil_schema.terminal.TerminalActionScrollDown => TerminalAction.scroll_down(),
        }
    }

    implements bombadil.render.Format {
        function format(self) -> string {
            match (self.kind) {
                let tt: TerminalActionTypeText => `${bombadil.styled.bold("Typing")} ${bombadil.styled.blue(bombadil.render.formatted(tt.text))}`,
                let r: TerminalActionResize => `${bombadil.styled.bold("Resizing")} (columns: ${bombadil.styled.blue(bombadil.render.formatted(r.size.columns))}, rows: ${bombadil.styled.blue(bombadil.render.formatted(r.size.rows))})`,
                TerminalActionScrollUp => `${bombadil.styled.bold("Scrolling up")}`,
                TerminalActionScrollDown => `${bombadil.styled.bold("Scrolling down")}`,
                let c: TerminalActionClick => `${bombadil.styled.bold("Clicking")} at row ${bombadil.styled.blue(bombadil.render.formatted(c.row))}, column ${bombadil.styled.blue(bombadil.render.formatted(c.column))}`,
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let tt: TerminalActionTypeText => {
                    0.hash(state);
                    tt.text.hash(state);
                },
                let r: TerminalActionResize => {
                    1.hash(state);
                    r.size.columns.hash(state);
                    r.size.rows.hash(state);
                },
                let c: TerminalActionClick => {
                    2.hash(state);
                    c.row.hash(state);
                    c.column.hash(state);
                },
                TerminalActionScrollUp => {
                    3.hash(state);
                },
                TerminalActionScrollDown => {
                    4.hash(state);
                },
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            baml.json.from(self.to_schema())
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            TerminalAction.from_schema(baml.json.to<bombadil_schema.terminal.TerminalAction>(j))
        }
    }
}

// ============================================================================
// TerminalActionTemplate
// ============================================================================

class TerminalActionTemplateTypeText {
    text: bombadil.specification.generators.StringGenerator,
}

class TerminalActionTemplateResize {
    size: bombadil_schema.terminal.TerminalSizeOf<bombadil.render.RangeInclusive<int>>,
}

class TerminalActionTemplateClick {
    row: bombadil.render.RangeInclusive<int>,
    column: bombadil.render.RangeInclusive<int>,
}

class TerminalActionTemplateScrollUp {}

class TerminalActionTemplateScrollDown {}

type TerminalActionTemplateKind = TerminalActionTemplateTypeText
    | TerminalActionTemplateResize
    | TerminalActionTemplateClick
    | TerminalActionTemplateScrollUp
    | TerminalActionTemplateScrollDown;

function _random_u16_in_range(
    range: bombadil.render.RangeInclusive<int>,
    rng: baml.random.Rng,
) -> int throws never {
    int.random(range.start, range.end + 1, rng = rng) catch (e) {
        baml.errors.InvalidArgument => range.start,
    }
}

function _range_contains_value(range: bombadil.render.RangeInclusive<int>, value: int) -> bool
    throws never
{
    range.start <= value && value <= range.end
}

/// Writes a string to `StableHasher` identically to Rust's `str::hash`
/// (`hasher.write(bytes); hasher.write_u8(0xff)`).
function _write_rust_str(hasher: stdx.hash.StableHasher, text: string) -> void throws never {
    hasher.write(text.to_utf8());
    hasher.write_u8(0xFF);
}

/// Hashes `CharSetEntry` identically to Rust's `#[derive(Hash)]` (`write_isize` discriminant + fields).
function _hash_charset_entry_rust(
    entry: bombadil.specification.generators.CharSetEntry,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    match (entry.kind) {
        let r: bombadil.specification.generators.CharSetEntryRange => {
            hasher.write_isize(0);
            r.range.hash_stable(hasher);
        },
        let lit: bombadil.specification.generators.CharSetEntryLiteral => {
            hasher.write_isize(1);
            _write_rust_str(hasher, lit.value);
        },
    }
}

/// Hashes `StringGenerator` identically to Rust's `#[derive(Hash)]`, keeping
/// trace `ActionKey` values bit-for-bit identical across Rust and BAML.
function _hash_string_generator_rust(
    gen: bombadil.specification.generators.StringGenerator,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    match (gen.kind) {
        let t: bombadil.specification.generators.StringGeneratorText => {
            hasher.write_isize(0);
            bombadil.specification.generators.hash_u16_range(t.length, hasher);
        },
        bombadil.specification.generators.StringGeneratorEmail => {
            hasher.write_isize(1);
        },
        let re: bombadil.specification.generators.StringGeneratorRegexp => {
            hasher.write_isize(2);
            _write_rust_str(hasher, re.regexp.pattern);
        },
        let cs: bombadil.specification.generators.StringGeneratorCharSet => {
            hasher.write_isize(3);
            hasher.write_usize(cs.entries.length());
            for (let entry in cs.entries) {
                _hash_charset_entry_rust(entry, hasher);
            }
        },
    }
}

function _range_to_json(range: bombadil.render.RangeInclusive<int>) -> baml.json.json throws never {
    { "start": range.start, "end": range.end }
}

/// Action template produced by a terminal specification, capable of sampling
/// concrete `TerminalAction`s and matching replayed actions.
class TerminalActionTemplate {
    kind: TerminalActionTemplateKind,

    function type_text(
        text: bombadil.specification.generators.StringGenerator,
    ) -> TerminalActionTemplate throws never {
        TerminalActionTemplate {
            kind: TerminalActionTemplateTypeText { text: text },
        }
    }

    function resize(
        size: bombadil_schema.terminal.TerminalSizeOf<bombadil.render.RangeInclusive<int>>,
    ) -> TerminalActionTemplate throws never {
        TerminalActionTemplate {
            kind: TerminalActionTemplateResize { size: size },
        }
    }

    function click(
        row: bombadil.render.RangeInclusive<int>,
        column: bombadil.render.RangeInclusive<int>,
    ) -> TerminalActionTemplate throws never {
        TerminalActionTemplate {
            kind: TerminalActionTemplateClick {
                row: row,
                column: column,
            },
        }
    }

    function scroll_up() -> TerminalActionTemplate throws never {
        TerminalActionTemplate {
            kind: TerminalActionTemplateScrollUp {},
        }
    }

    function scroll_down() -> TerminalActionTemplate throws never {
        TerminalActionTemplate {
            kind: TerminalActionTemplateScrollDown {},
        }
    }

    implements bombadil.driver.ActionTemplate<TerminalAction> {
        function generate(self, rng: baml.random.Rng) -> TerminalAction {
            match (self.kind) {
                let tt: TerminalActionTemplateTypeText =>
                    TerminalAction.type_text(tt.text.generate(rng)),
                let r: TerminalActionTemplateResize => TerminalAction.resize(
                    bombadil_schema.terminal.TerminalSize {
                        rows: _random_u16_in_range(r.size.rows, rng),
                        columns: _random_u16_in_range(r.size.columns, rng),
                    },
                ),
                TerminalActionTemplateScrollUp => TerminalAction.scroll_up(),
                TerminalActionTemplateScrollDown => TerminalAction.scroll_down(),
                let c: TerminalActionTemplateClick => TerminalAction.click(
                    _random_u16_in_range(c.row, rng),
                    _random_u16_in_range(c.column, rng),
                ),
            }
        }

        function accepts(self, original: TerminalAction) -> bool {
            match ((self.kind, original.kind)) {
                (
                    let tt: TerminalActionTemplateTypeText,
                    let act: TerminalActionTypeText,
                ) => tt.text.accepts(act.text),
                (
                    let r: TerminalActionTemplateResize,
                    let act: TerminalActionResize,
                ) => _range_contains_value(r.size.rows, act.size.rows)
                    && _range_contains_value(r.size.columns, act.size.columns),
                (
                    let c: TerminalActionTemplateClick,
                    let act: TerminalActionClick,
                ) => _range_contains_value(c.row, act.row)
                    && _range_contains_value(c.column, act.column),
                (
                    let _a: TerminalActionTemplateScrollUp,
                    let _b: TerminalActionScrollUp,
                ) => true,
                (
                    let _a: TerminalActionTemplateScrollDown,
                    let _b: TerminalActionScrollDown,
                ) => true,
                _ => false,
            }
        }

        function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
            match (self.kind) {
                let tt: TerminalActionTemplateTypeText => {
                    _write_rust_str(hasher, "TypeText");
                    _hash_string_generator_rust(tt.text, hasher);
                },
                let r: TerminalActionTemplateResize => {
                    _write_rust_str(hasher, "Resize");
                    bombadil.specification.generators.hash_u16_range(r.size.columns, hasher);
                    bombadil.specification.generators.hash_u16_range(r.size.rows, hasher);
                },
                let c: TerminalActionTemplateClick => {
                    _write_rust_str(hasher, "Click");
                    bombadil.specification.generators.hash_u16_range(c.row, hasher);
                    bombadil.specification.generators.hash_u16_range(c.column, hasher);
                },
                TerminalActionTemplateScrollUp => {
                    _write_rust_str(hasher, "ScrollUp");
                },
                TerminalActionTemplateScrollDown => {
                    _write_rust_str(hasher, "ScrollDown");
                },
            }
        }

        function contains(self, other: Self) -> bool {
            match ((self.kind, other.kind)) {
                (
                    let a: TerminalActionTemplateTypeText,
                    let b: TerminalActionTemplateTypeText,
                ) => a.text.contains(b.text),
                (
                    let a: TerminalActionTemplateResize,
                    let b: TerminalActionTemplateResize,
                ) => bombadil.specification.generators
                    .range_contains(a.size.columns, b.size.columns)
                    && bombadil.specification.generators.range_contains(a.size.rows, b.size.rows),
                (
                    let a: TerminalActionTemplateClick,
                    let b: TerminalActionTemplateClick,
                ) => bombadil.specification.generators.range_contains(a.row, b.row)
                    && bombadil.specification.generators.range_contains(a.column, b.column),
                (
                    let _a: TerminalActionTemplateScrollUp,
                    let _b: TerminalActionTemplateScrollUp,
                ) => true,
                (
                    let _a: TerminalActionTemplateScrollDown,
                    let _b: TerminalActionTemplateScrollDown,
                ) => true,
                _ => false,
            }
        }
    }

    implements bombadil.driver.FromGeneratedAction {
        function from_generated(value: baml.json.json) -> Self throws bombadil.driver.DriverError {
            root.js.decode_generated_action(value)
        }
    }

    implements bombadil.render.Format {
        function format(self) -> string {
            match (self.kind) {
                let tt: TerminalActionTemplateTypeText => `${bombadil.styled.bold("Typing")} ${bombadil.styled.blue(bombadil.render.formatted(tt.text))}`,
                let r: TerminalActionTemplateResize => `${bombadil.styled.bold("Resizing")} (columns: ${bombadil.styled.blue(bombadil.render.formatted(r.size.columns))}, rows: ${bombadil.styled.blue(bombadil.render.formatted(r.size.rows))})`,
                TerminalActionTemplateScrollUp => `${bombadil.styled.bold("Scrolling up")}`,
                TerminalActionTemplateScrollDown => `${bombadil.styled.bold("Scrolling down")}`,
                let c: TerminalActionTemplateClick => `${bombadil.styled.bold("Clicking")} at row ${bombadil.styled.blue(bombadil.render.formatted(c.row))}, column ${bombadil.styled.blue(bombadil.render.formatted(c.column))}`,
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let tt: TerminalActionTemplateTypeText => {
                    0.hash(state);
                    tt.text.hash(state);
                },
                let r: TerminalActionTemplateResize => {
                    1.hash(state);
                    r.size.columns.start.hash(state);
                    r.size.columns.end.hash(state);
                    r.size.rows.start.hash(state);
                    r.size.rows.end.hash(state);
                },
                let c: TerminalActionTemplateClick => {
                    2.hash(state);
                    c.row.start.hash(state);
                    c.row.end.hash(state);
                    c.column.start.hash(state);
                    c.column.end.hash(state);
                },
                TerminalActionTemplateScrollUp => {
                    3.hash(state);
                },
                TerminalActionTemplateScrollDown => {
                    4.hash(state);
                },
            }
            null
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let tt: TerminalActionTemplateTypeText =>
                    ({ "TypeText": { "text": baml.json.from(tt.text) } }),
                let r: TerminalActionTemplateResize => ({
                    "Resize": {
                        "size": {
                            "columns": _range_to_json(r.size.columns),
                            "rows": _range_to_json(r.size.rows),
                        },
                    },
                }),
                let c: TerminalActionTemplateClick => ({
                    "Click": {
                        "row": _range_to_json(c.row),
                        "column": _range_to_json(c.column),
                    },
                }),
                TerminalActionTemplateScrollUp => {
                    let empty: map<string, baml.json.json> = {};
                    { "ScrollUp": empty }
                },
                TerminalActionTemplateScrollDown => {
                    let empty: map<string, baml.json.json> = {};
                    { "ScrollDown": empty }
                },
            }
        }
    }
}

// ============================================================================
// TerminalState
// ============================================================================

function _color_to_ghostty(
    value: bombadil_schema.terminal.TerminalColor,
) -> pty_ghostty.TerminalColor throws never {
    match (value) {
        bombadil_schema.terminal.TerminalColorNone => pty_ghostty.ColorNone {},
        let p: bombadil_schema.terminal.TerminalColorPalette =>
            pty_ghostty.ColorPalette { index: p.index },
        let rgb: bombadil_schema.terminal.TerminalColorRgb => pty_ghostty.ColorRgb {
            r: rgb.r,
            g: rgb.g,
            b: rgb.b,
        },
    }
}

function _underline_to_ghostty(
    value: bombadil_schema.terminal.TerminalUnderline,
) -> pty_ghostty.UnderlineStyle throws never {
    match (value) {
        bombadil_schema.terminal.TerminalUnderline.None => pty_ghostty.UnderlineStyle.None,
        bombadil_schema.terminal.TerminalUnderline.Single => pty_ghostty.UnderlineStyle.Single,
        bombadil_schema.terminal.TerminalUnderline.Double => pty_ghostty.UnderlineStyle.Double,
        bombadil_schema.terminal.TerminalUnderline.Curly => pty_ghostty.UnderlineStyle.Curly,
        bombadil_schema.terminal.TerminalUnderline.Dotted => pty_ghostty.UnderlineStyle.Dotted,
        bombadil_schema.terminal.TerminalUnderline.Dashed => pty_ghostty.UnderlineStyle.Dashed,
    }
}

function _style_to_ghostty(style: bombadil_schema.terminal.TerminalStyle) -> pty_ghostty.CellStyle
    throws never
{
    let a = style.attributes;
    pty_ghostty.CellStyle {
        foreground: _color_to_ghostty(style.foreground_color),
        background: _color_to_ghostty(style.background_color),
        underline_color: _color_to_ghostty(style.underline_color),
        underline: _underline_to_ghostty(style.underline),
        attributes: pty_ghostty.CellAttributes {
            bold: a.contains(bombadil_schema.terminal.TerminalAttributes.bold()),
            italic: a.contains(bombadil_schema.terminal.TerminalAttributes.italic()),
            blink: a.contains(bombadil_schema.terminal.TerminalAttributes.blink()),
            inverse: a.contains(bombadil_schema.terminal.TerminalAttributes.inverse()),
            strikethrough: a.contains(bombadil_schema.terminal.TerminalAttributes.strikethrough()),
            dim: a.contains(bombadil_schema.terminal.TerminalAttributes.dim()),
            invisible: a.contains(bombadil_schema.terminal.TerminalAttributes.invisible()),
            overline: a.contains(bombadil_schema.terminal.TerminalAttributes.overline()),
        },
    }
}

function _grid_to_ghostty(grid: bombadil_schema.terminal.TerminalGrid) -> pty_ghostty.TerminalGrid
    throws never
{
    let cells: pty_ghostty.TerminalCell[] = grid.cells.map((cell) -> {
        match (cell) {
            let occ: bombadil_schema.terminal.TerminalCellOccupied => pty_ghostty.OccupiedCell {
                text: occ.contents,
                wide: occ.wide,
                style: _style_to_ghostty(occ.style),
            },
            let empty: bombadil_schema.terminal.TerminalCellEmpty => pty_ghostty.EmptyCell {
                style: _style_to_ghostty(empty.style),
            },
            let cont: bombadil_schema.terminal.TerminalCellContinuation => pty_ghostty.ContinuationCell {
                style: _style_to_ghostty(cont.style),
            },
        }
    });
    pty_ghostty.TerminalGrid {
        size: pty_ghostty.TerminalSize {
            rows: grid.size.rows,
            cols: grid.size.columns,
        },
        cells: cells,
    }
}

function _cursor_style_to_ghostty(
    value: bombadil_schema.terminal.TerminalCursorVisualStyle,
) -> pty_ghostty.CursorVisualStyle throws never {
    match (value) {
        bombadil_schema.terminal.TerminalCursorVisualStyle.Bar => pty_ghostty.CursorVisualStyle.Bar,
        bombadil_schema.terminal.TerminalCursorVisualStyle.Block =>
            pty_ghostty.CursorVisualStyle.Block,
        bombadil_schema.terminal.TerminalCursorVisualStyle.Underline =>
            pty_ghostty.CursorVisualStyle.Underline,
        bombadil_schema.terminal.TerminalCursorVisualStyle.BlockHollow =>
            pty_ghostty.CursorVisualStyle.BlockHollow,
        bombadil_schema.terminal.TerminalCursorVisualStyle.Unknown =>
            pty_ghostty.CursorVisualStyle.Unknown,
    }
}

function _cursor_to_ghostty(
    cursor: bombadil_schema.terminal.TerminalCursor,
) -> pty_ghostty.TerminalCursor throws never {
    pty_ghostty.TerminalCursor {
        row: cursor.position.row,
        col: cursor.position.column,
        visible: cursor.visible,
        blinking: cursor.blinking,
        visual_style: _cursor_style_to_ghostty(cursor.visual_style),
        color: _color_to_ghostty(cursor.color),
    }
}

/// Observed state of a terminal program at a single sampling boundary.
///
/// Backed by an immutable, `Arc`-shared `pty_ghostty.GridSnapshot` so the hot
/// fuzzing loop never copies cells through BAML objects or JSON when running
/// Boa extractors or rendering ANSI frames.
class TerminalState {
    timestamp: baml.time.Instant,
    frame: pty_ghostty.GridSnapshot,
    scroll_offset: int,
    cursor: bombadil_schema.terminal.TerminalCursor,
    exit_status: bombadil_schema.terminal.ProcessExitStatus?,
    last_action: TerminalAction?,
    /// Ghostty's binary snapshot of the full terminal (screens, modes,
    /// scrollback, unfinished VT input), or `null` if encoding failed.
    terminal_snapshot: uint8array?,

    /// Constructs a `TerminalState` from explicit `bombadil_schema` grids (for tests).
    function from_grids(
        timestamp: baml.time.Instant,
        grid: bombadil_schema.terminal.TerminalGrid,
        scrollback: bombadil_schema.terminal.TerminalGrid,
        scroll_offset: int,
        cursor: bombadil_schema.terminal.TerminalCursor,
        exit_status: bombadil_schema.terminal.ProcessExitStatus?,
        last_action: TerminalAction?,
        terminal_snapshot: uint8array?,
    ) -> TerminalState throws never {
        let frame = pty_ghostty.GridSnapshot.from_grids(
            _grid_to_ghostty(grid),
            _grid_to_ghostty(scrollback),
            scroll_offset,
            _cursor_to_ghostty(cursor),
        );
        TerminalState {
            timestamp: timestamp,
            frame: frame,
            scroll_offset: scroll_offset,
            cursor: cursor,
            exit_status: exit_status,
            last_action: last_action,
            terminal_snapshot: terminal_snapshot,
        }
    }

    function size(self) -> bombadil_schema.terminal.TerminalSize throws never {
        bombadil_schema.terminal.TerminalSize {
            columns: self.frame.cols(),
            rows: self.frame.rows(),
        }
    }

    /// Materializes the viewport grid on demand.
    function grid(self) -> bombadil_schema.terminal.TerminalGrid throws never {
        root.driver.viewport_grid_from_ghostty(self.frame.to_grid())
    }

    /// Materializes the scrollback grid on demand.
    function scrollback(self) -> bombadil_schema.terminal.TerminalGrid throws never {
        root.driver.viewport_grid_from_ghostty(self.frame.to_scrollback_grid())
    }

    /// Returns the text of 0-based screen `row` (a space per empty cell) without copying the grid.
    function row_text(self, row: int) -> string throws never {
        self.frame.row_text(row) ?? ""
    }

    /// Returns the single cell at 0-based `(row, col)` without materializing the full grid.
    function cell_at(self, row: int, col: int) -> bombadil_schema.terminal.TerminalCell?
        throws never
    {
        let raw = self.frame.cell_at(row, col) ?? return null;
        root.driver.cell_from_ghostty(raw)
    }

    /// Renders the screen with ANSI SGR styling directly in Rust without per-cell BAML allocations.
    function render_ansi(self) -> string throws never {
        self.frame.render_ansi()
    }

    function viewport(self) -> TerminalViewport throws never {
        TerminalViewport {
            size: self.size(),
            scroll_offset: self.scroll_offset,
        }
    }

    implements bombadil.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.from_system_time(self.timestamp)
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "timestamp": baml.json.from(self.timestamp),
                "grid": baml.json.from(self.grid()),
                "scrollback": baml.json.from(self.scrollback()),
                "scroll_offset": self.scroll_offset,
                "cursor": baml.json.from(self.cursor),
                "exit_status": baml.json.from(self.exit_status),
                "last_action": baml.json.from(self.last_action),
            }
        }
    }
}

testset "state" {
    test "terminal_action_schema_and_json_roundtrip" {
        let actions: TerminalAction[] = [
            TerminalAction.type_text("hello"),
            TerminalAction.resize(bombadil_schema.terminal.TerminalSize {
                columns: 80,
                rows: 24,
            }),
            TerminalAction.click(3, 12),
            TerminalAction.scroll_up(),
            TerminalAction.scroll_down(),
        ];
        for (let action in actions) {
            assert.equal(TerminalAction.from_schema(action.to_schema()), action);
            let encoded = baml.json.stringify(action);
            let decoded = baml.json.decode<TerminalAction>(encoded);
            assert.equal(decoded, action);
        }
        assert.equal(actions.length(), 5)
    }

    test "terminal_action_format" {
        assert.contains(TerminalAction.type_text("hi").format(), "Typing");
        assert.contains(TerminalAction.type_text("hi").format(), "\"hi\"");
        assert.contains(
            TerminalAction.resize(bombadil_schema.terminal.TerminalSize {
                columns: 80,
                rows: 24,
            })
            .format(),
            "columns: 80, rows: 24",
        );
        assert.contains(TerminalAction.click(2, 5).format(), "row 2, column 5");
        assert.contains(TerminalAction.scroll_up().format(), "Scrolling up");
        assert.contains(TerminalAction.scroll_down().format(), "Scrolling down")
    }

    test "terminal_state_run_state_and_viewport" {
        let now = baml.time.Instant.now();
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 10,
            rows: 4,
        };
        let state = TerminalState.from_grids(
            now,
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 10,
                rows: 0,
            }),
            7,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 2, row: 1 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            TerminalAction.scroll_up(),
            b"GHOSTSNP",
        );
        assert.equal(
            state.timestamp(),
            bombadil_schema.Time.from_system_time(now),
        );
        assert.equal(state.viewport().scroll_offset, 7);
        assert.equal(state.viewport().size, size);
        // `terminal_snapshot` is skipped when serializing to JSON.
        let json_text = baml.json.stringify(state);
        assert.is_true(!json_text.includes("GHOSTSNP"))
    }

    test "terminal_action_template_generate_within_bounds" {
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(7));
        let rz_tmpl = TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
            columns: bombadil.render.RangeInclusive.new(20, 30),
            rows: bombadil.render.RangeInclusive.new(5, 10),
        });
        let rz = rz_tmpl.generate(rng);
        assert.is_true(rz_tmpl.accepts(rz));

        let clk_tmpl = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(1, 3),
            bombadil.render.RangeInclusive.new(4, 8),
        );
        let clk = clk_tmpl.generate(rng);
        assert.is_true(clk_tmpl.accepts(clk));

        let tt_tmpl = TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(2, 5),
            ),
        );
        let tt = tt_tmpl.generate(rng);
        assert.is_true(tt_tmpl.accepts(tt));

        assert.equal(
            TerminalActionTemplate.scroll_up().generate(rng),
            TerminalAction.scroll_up(),
        );
        assert.equal(
            TerminalActionTemplate.scroll_down().generate(rng),
            TerminalAction.scroll_down(),
        )
    }

    test "terminal_action_template_accepts_all_variants_and_mismatches" {
        let tt = TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.charset([
                bombadil.specification.generators.CharSetEntry.literal("ok"),
            ]),
        );
        assert.is_true(tt.accepts(TerminalAction.type_text("ok")));
        assert.is_true(!tt.accepts(TerminalAction.type_text("no")));
        assert.is_true(!tt.accepts(TerminalAction.scroll_up()));

        let rz = TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
            columns: bombadil.render.RangeInclusive.new(80, 100),
            rows: bombadil.render.RangeInclusive.new(20, 40),
        });
        assert.is_true(rz.accepts(TerminalAction.resize(bombadil_schema.terminal.TerminalSize {
            columns: 80,
            rows: 40,
        })));
        assert.is_true(
            !rz.accepts(TerminalAction.resize(bombadil_schema.terminal.TerminalSize {
                columns: 79,
                rows: 24,
            })),
        );

        let clk = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 5),
            bombadil.render.RangeInclusive.new(10, 20),
        );
        assert.is_true(clk.accepts(TerminalAction.click(3, 15)));
        assert.is_true(!clk.accepts(TerminalAction.click(6, 15)));
        assert.is_true(!clk.accepts(TerminalAction.scroll_down()));

        assert.is_true(
            TerminalActionTemplate.scroll_up().accepts(TerminalAction.scroll_up()),
        );
        assert.is_true(
            !TerminalActionTemplate.scroll_up().accepts(TerminalAction.scroll_down()),
        );
        assert.is_true(
            TerminalActionTemplate.scroll_down().accepts(TerminalAction.scroll_down()),
        );
        assert.is_true(
            !TerminalActionTemplate.scroll_down().accepts(TerminalAction.scroll_up()),
        )
    }

    test "terminal_action_template_contains_semantics" {
        let wide_clk = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 10),
            bombadil.render.RangeInclusive.new(0, 20),
        );
        let narrow_clk = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(2, 5),
            bombadil.render.RangeInclusive.new(5, 15),
        );
        assert.is_true(wide_clk.contains(narrow_clk));
        assert.is_true(!narrow_clk.contains(wide_clk));
        assert.is_true(!wide_clk.contains(TerminalActionTemplate.scroll_up()));

        assert.is_true(
            TerminalActionTemplate.scroll_up().contains(TerminalActionTemplate.scroll_up()),
        );
        assert.is_true(
            !TerminalActionTemplate.scroll_up().contains(TerminalActionTemplate.scroll_down()),
        )
    }

    test "terminal_action_template_format_all_variants" {
        let tt = TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.email(),
        );
        assert.contains(tt.format(), "Typing");
        assert.contains(tt.format(), "<email>");

        let rz = TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
            columns: bombadil.render.RangeInclusive.new(40, 80),
            rows: bombadil.render.RangeInclusive.new(10, 24),
        });
        assert.contains(rz.format(), "40..=80");
        assert.contains(rz.format(), "10..=24");

        let clk = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 5),
            bombadil.render.RangeInclusive.new(1, 9),
        );
        assert.contains(clk.format(), "0..=5");
        assert.contains(clk.format(), "1..=9");
        assert.contains(TerminalActionTemplate.scroll_up().format(), "Scrolling up");
        assert.contains(
            TerminalActionTemplate.scroll_down().format(),
            "Scrolling down",
        )
    }

    test "terminal_action_template_to_json_all_variants" {
        let tt = TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 4),
            ),
        );
        assert.contains(baml.json.stringify(tt), "\"TypeText\"");

        let rz = TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
            columns: bombadil.render.RangeInclusive.new(40, 80),
            rows: bombadil.render.RangeInclusive.new(10, 24),
        });
        assert.contains(baml.json.stringify(rz), "\"Resize\"");

        let clk = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 5),
            bombadil.render.RangeInclusive.new(1, 9),
        );
        assert.contains(baml.json.stringify(clk), "\"Click\"");
        assert.equal(
            baml.json.stringify(TerminalActionTemplate.scroll_up()),
            `{"ScrollUp":{}}`,
        );
        assert.equal(
            baml.json.stringify(TerminalActionTemplate.scroll_down()),
            `{"ScrollDown":{}}`,
        )
    }

    test "terminal_action_template_category_hash_distinguishes_generators" {
        let k_text = bombadil.model.action_key<TerminalAction, TerminalActionTemplate>(
            TerminalActionTemplate.type_text(bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 8),
            )),
        );
        let k_email = bombadil.model.action_key<TerminalAction, TerminalActionTemplate>(
            TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.email(),
            ),
        );
        let k_regex = bombadil.model.action_key<TerminalAction, TerminalActionTemplate>(
            TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.regexp("[a-z]+"),
            ),
        );
        let k_charset = bombadil.model.action_key<TerminalAction, TerminalActionTemplate>(
            TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.charset([
                    bombadil.specification.generators.CharSetEntry.literal("a"),
                ]),
            ),
        );
        assert.is_true(k_text != k_email);
        assert.is_true(k_email != k_regex);
        assert.is_true(k_regex != k_charset);
        assert.is_true(k_text != k_charset)
    }

    test "terminal_action_template_from_generated_action_interface" {
        let empty: map<string, baml.json.json> = {};
        let decoded = TerminalActionTemplate.from_generated({ "ScrollUp": empty });
        assert.equal(decoded, TerminalActionTemplate.scroll_up())
    }

    test "terminal_action_equals_and_hash" {
        let h1 = stdx.hash.StableHasher.default();
        let h2 = stdx.hash.StableHasher.default();
        TerminalAction.click(3, 7).hash(h1);
        TerminalAction.click(3, 7).hash(h2);
        assert.equal(h1.finish(), h2.finish());
        assert.is_true(TerminalAction.click(3, 7) != TerminalAction.click(3, 8))
    }

    test "terminal_action_template_equals_and_hash" {
        let a = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 5),
            bombadil.render.RangeInclusive.new(1, 9),
        );
        let b = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 5),
            bombadil.render.RangeInclusive.new(1, 9),
        );
        let c = TerminalActionTemplate.click(
            bombadil.render.RangeInclusive.new(0, 6),
            bombadil.render.RangeInclusive.new(1, 9),
        );
        assert.equal(a, b);
        assert.is_true(a != c);
        let h1 = stdx.hash.StableHasher.default();
        let h2 = stdx.hash.StableHasher.default();
        a.hash(h1);
        b.hash(h2);
        assert.equal(h1.finish(), h2.finish())
    }
}
