use std::fmt::Write as _;
use std::sync::Arc;

use baml_pty_ghostty::{
    BamlStr, Ref, impls,
    root::{
        CellAttributes, CellStyle, ColorNone, ColorPalette, ColorRgb,
        ContinuationCell, CursorVisualStyle, EmptyCell, OccupiedCell,
        TerminalCell, TerminalColor, TerminalCursor, TerminalGrid,
        TerminalSize, UnderlineStyle,
    },
};

/// Compact pure-Rust color representation shared directly across `pty_ghostty`
/// and `boa_js` via `RustObject::get::<GridSnapshot>()` with zero BAML heap allocations.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum NativeColor {
    #[default]
    None,
    Palette(u8),
    Rgb {
        r: u8,
        g: u8,
        b: u8,
    },
}

/// Compact pure-Rust underline style matching Bombadil's JS/schema names.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum NativeUnderline {
    #[default]
    None,
    Single,
    Double,
    Curly,
    Dotted,
    Dashed,
}

impl NativeUnderline {
    pub const fn as_js_name(self) -> &'static str {
        match self {
            Self::None => "None",
            Self::Single => "Single",
            Self::Double => "Double",
            Self::Curly => "Curly",
            Self::Dotted => "Dotted",
            Self::Dashed => "Dashed",
        }
    }
}

/// Compact pure-Rust cursor visual style matching Bombadil's JS/schema names.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum NativeCursorVisualStyle {
    Bar,
    #[default]
    Block,
    Underline,
    BlockHollow,
    Unknown,
}

impl NativeCursorVisualStyle {
    pub const fn as_js_name(self) -> &'static str {
        match self {
            Self::Bar => "Bar",
            Self::Block => "Block",
            Self::Underline => "Underline",
            Self::BlockHollow => "BlockHollow",
            Self::Unknown => "Unknown",
        }
    }
}

/// Bitmask constants matching `bombadil_schema.terminal.TerminalAttributes`.
pub const ATTR_BOLD: u8 = 1 << 0;
pub const ATTR_ITALIC: u8 = 1 << 1;
pub const ATTR_BLINK: u8 = 1 << 2;
pub const ATTR_INVERSE: u8 = 1 << 3;
pub const ATTR_STRIKETHROUGH: u8 = 1 << 4;
pub const ATTR_DIM: u8 = 1 << 5;
pub const ATTR_INVISIBLE: u8 = 1 << 6;
pub const ATTR_OVERLINE: u8 = 1 << 7;

/// Compact `Copy` cell visual style.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct NativeStyle {
    pub fg: NativeColor,
    pub bg: NativeColor,
    pub underline_color: NativeColor,
    pub underline: NativeUnderline,
    pub attributes: u8,
}

/// Content classification of a single terminal cell.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NativeCellKind {
    Empty,
    Continuation,
    Occupied { text: String, wide: bool },
}

/// A single cell in a [`NativeGrid`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeCell {
    pub kind: NativeCellKind,
    pub style: NativeStyle,
}

/// Row-major native Rust terminal grid.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeGrid {
    pub rows: u16,
    pub cols: u16,
    pub cells: Vec<NativeCell>,
}

impl NativeGrid {
    pub fn empty(rows: u16, cols: u16) -> Self {
        let count = usize::from(rows) * usize::from(cols);
        Self {
            rows,
            cols,
            cells: vec![
                NativeCell {
                    kind: NativeCellKind::Empty,
                    style: NativeStyle::default(),
                };
                count
            ],
        }
    }

    pub fn row_slice(&self, row: usize) -> Option<&[NativeCell]> {
        if row >= usize::from(self.rows) {
            return None;
        }
        let cols = usize::from(self.cols);
        let start = row * cols;
        self.cells.get(start..start + cols)
    }

    pub fn cell(&self, row: usize, col: usize) -> Option<&NativeCell> {
        if row >= usize::from(self.rows) || col >= usize::from(self.cols) {
            return None;
        }
        self.cells.get(row * usize::from(self.cols) + col)
    }

    /// Returns the text of `row` as Bombadil's JS `rowText(i)` defines it:
    /// a space per empty cell, nothing for continuation cells, exact contents for occupied cells.
    pub fn row_text(&self, row: usize) -> Option<String> {
        let slice = self.row_slice(row)?;
        let mut out = String::with_capacity(usize::from(self.cols));
        for cell in slice {
            match &cell.kind {
                NativeCellKind::Occupied { text, .. } => out.push_str(text),
                NativeCellKind::Empty => out.push(' '),
                NativeCellKind::Continuation => {}
            }
        }
        Some(out)
    }

    /// Returns every row with trailing ASCII spaces trimmed.
    pub fn plain_lines(&self) -> Vec<String> {
        (0..usize::from(self.rows))
            .map(|r| {
                self.row_text(r)
                    .unwrap_or_default()
                    .trim_end_matches(' ')
                    .to_owned()
            })
            .collect()
    }

    /// Renders the screen with ANSI SGR styling matching Bombadil's terminal display.
    pub fn render_ansi(&self) -> String {
        let rows = usize::from(self.rows);
        let cols = usize::from(self.cols);
        let mut out = String::with_capacity(rows * (cols + 1) + 16);
        out.push_str("\x1b[2J\x1b[H");
        for r in 0..rows {
            if let Some(slice) = self.row_slice(r) {
                for cell in slice {
                    match &cell.kind {
                        NativeCellKind::Continuation => {}
                        NativeCellKind::Empty => {
                            write_styled_text(&mut out, " ", cell.style);
                        }
                        NativeCellKind::Occupied { text, .. } => {
                            let glyph = if text.is_empty() {
                                " "
                            } else {
                                text.as_str()
                            };
                            write_styled_text(&mut out, glyph, cell.style);
                        }
                    }
                }
            }
            out.push('\n');
        }
        out
    }
}

fn write_styled_text(out: &mut String, text: &str, style: NativeStyle) {
    let has_fg = !matches!(style.fg, NativeColor::None);
    let has_bg = !matches!(style.bg, NativeColor::None);
    let has_attrs = (style.attributes
        & (ATTR_BOLD
            | ATTR_ITALIC
            | ATTR_BLINK
            | ATTR_STRIKETHROUGH
            | ATTR_DIM))
        != 0;
    let has_underline = style.underline != NativeUnderline::None;
    if !has_fg && !has_bg && !has_attrs && !has_underline {
        out.push_str(text);
        return;
    }

    out.push_str("\x1b[");
    let mut first = true;
    let mut sep = |buf: &mut String| {
        if !first {
            buf.push(';');
        }
        first = false;
    };

    match style.fg {
        NativeColor::None => {}
        NativeColor::Palette(idx) => {
            sep(out);
            let _ = write!(out, "38;5;{idx}");
        }
        NativeColor::Rgb { r, g, b } => {
            sep(out);
            let _ = write!(out, "38;2;{r};{g};{b}");
        }
    }
    match style.bg {
        NativeColor::None => {}
        NativeColor::Palette(idx) => {
            sep(out);
            let _ = write!(out, "48;5;{idx}");
        }
        NativeColor::Rgb { r, g, b } => {
            sep(out);
            let _ = write!(out, "48;2;{r};{g};{b}");
        }
    }
    if (style.attributes & ATTR_BOLD) != 0 {
        sep(out);
        out.push('1');
    }
    if (style.attributes & ATTR_ITALIC) != 0 {
        sep(out);
        out.push('3');
    }
    if (style.attributes & ATTR_BLINK) != 0 {
        sep(out);
        out.push('5');
    }
    if (style.attributes & ATTR_STRIKETHROUGH) != 0 {
        sep(out);
        out.push('9');
    }
    if (style.attributes & ATTR_DIM) != 0 {
        sep(out);
        out.push('2');
    }
    if has_underline {
        sep(out);
        out.push('4');
    }
    out.push('m');
    out.push_str(text);
    out.push_str("\x1b[0m");
}

/// Compact native Rust cursor state.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct NativeCursor {
    pub row: u16,
    pub col: u16,
    pub visible: bool,
    pub blinking: bool,
    pub visual_style: NativeCursorVisualStyle,
    pub color: NativeColor,
}

pub fn color_to_baml(color: NativeColor) -> TerminalColor {
    match color {
        NativeColor::None => TerminalColor::ColorNone(ColorNone {}),
        NativeColor::Palette(index) => {
            TerminalColor::ColorPalette(ColorPalette {
                index: i64::from(index),
            })
        }
        NativeColor::Rgb { r, g, b } => TerminalColor::ColorRgb(ColorRgb {
            r: i64::from(r),
            g: i64::from(g),
            b: i64::from(b),
        }),
    }
}

fn color_from_baml_ref(
    color: TerminalColor<
        Ref<'_, ColorNone>,
        Ref<'_, ColorPalette>,
        Ref<'_, ColorRgb>,
    >,
) -> NativeColor {
    match color {
        TerminalColor::ColorNone(_) => NativeColor::None,
        TerminalColor::ColorPalette(p) => {
            NativeColor::Palette(p.index().clamp(0, 255) as u8)
        }
        TerminalColor::ColorRgb(rgb) => NativeColor::Rgb {
            r: rgb.r().clamp(0, 255) as u8,
            g: rgb.g().clamp(0, 255) as u8,
            b: rgb.b().clamp(0, 255) as u8,
        },
    }
}

fn underline_to_baml(underline: NativeUnderline) -> UnderlineStyle {
    match underline {
        NativeUnderline::None => UnderlineStyle::None,
        NativeUnderline::Single => UnderlineStyle::Single,
        NativeUnderline::Double => UnderlineStyle::Double,
        NativeUnderline::Curly => UnderlineStyle::Curly,
        NativeUnderline::Dotted => UnderlineStyle::Dotted,
        NativeUnderline::Dashed => UnderlineStyle::Dashed,
    }
}

fn underline_from_baml(underline: UnderlineStyle) -> NativeUnderline {
    match underline {
        UnderlineStyle::None => NativeUnderline::None,
        UnderlineStyle::Single => NativeUnderline::Single,
        UnderlineStyle::Double => NativeUnderline::Double,
        UnderlineStyle::Curly => NativeUnderline::Curly,
        UnderlineStyle::Dotted => NativeUnderline::Dotted,
        UnderlineStyle::Dashed => NativeUnderline::Dashed,
    }
}

fn cursor_style_to_baml(style: NativeCursorVisualStyle) -> CursorVisualStyle {
    match style {
        NativeCursorVisualStyle::Bar => CursorVisualStyle::Bar,
        NativeCursorVisualStyle::Block => CursorVisualStyle::Block,
        NativeCursorVisualStyle::Underline => CursorVisualStyle::Underline,
        NativeCursorVisualStyle::BlockHollow => CursorVisualStyle::BlockHollow,
        NativeCursorVisualStyle::Unknown => CursorVisualStyle::Unknown,
    }
}

fn cursor_style_from_baml(style: CursorVisualStyle) -> NativeCursorVisualStyle {
    match style {
        CursorVisualStyle::Bar => NativeCursorVisualStyle::Bar,
        CursorVisualStyle::Block => NativeCursorVisualStyle::Block,
        CursorVisualStyle::Underline => NativeCursorVisualStyle::Underline,
        CursorVisualStyle::BlockHollow => NativeCursorVisualStyle::BlockHollow,
        CursorVisualStyle::Unknown => NativeCursorVisualStyle::Unknown,
    }
}

fn style_to_baml(style: NativeStyle) -> CellStyle {
    CellStyle {
        foreground: color_to_baml(style.fg),
        background: color_to_baml(style.bg),
        underline_color: color_to_baml(style.underline_color),
        underline: underline_to_baml(style.underline),
        attributes: CellAttributes {
            bold: (style.attributes & ATTR_BOLD) != 0,
            italic: (style.attributes & ATTR_ITALIC) != 0,
            blink: (style.attributes & ATTR_BLINK) != 0,
            inverse: (style.attributes & ATTR_INVERSE) != 0,
            strikethrough: (style.attributes & ATTR_STRIKETHROUGH) != 0,
            dim: (style.attributes & ATTR_DIM) != 0,
            invisible: (style.attributes & ATTR_INVISIBLE) != 0,
            overline: (style.attributes & ATTR_OVERLINE) != 0,
        },
    }
}

fn style_from_baml_ref(style: Ref<'_, CellStyle>) -> NativeStyle {
    let attrs = style.attributes();
    let mut attributes = 0u8;
    if attrs.bold() {
        attributes |= ATTR_BOLD;
    }
    if attrs.italic() {
        attributes |= ATTR_ITALIC;
    }
    if attrs.blink() {
        attributes |= ATTR_BLINK;
    }
    if attrs.inverse() {
        attributes |= ATTR_INVERSE;
    }
    if attrs.strikethrough() {
        attributes |= ATTR_STRIKETHROUGH;
    }
    if attrs.dim() {
        attributes |= ATTR_DIM;
    }
    if attrs.invisible() {
        attributes |= ATTR_INVISIBLE;
    }
    if attrs.overline() {
        attributes |= ATTR_OVERLINE;
    }
    NativeStyle {
        fg: color_from_baml_ref(style.foreground()),
        bg: color_from_baml_ref(style.background()),
        underline_color: color_from_baml_ref(style.underline_color()),
        underline: underline_from_baml(style.underline()),
        attributes,
    }
}

fn cell_to_baml(cell: &NativeCell) -> TerminalCell {
    let style = style_to_baml(cell.style);
    match &cell.kind {
        NativeCellKind::Empty => TerminalCell::EmptyCell(EmptyCell { style }),
        NativeCellKind::Continuation => {
            TerminalCell::ContinuationCell(ContinuationCell { style })
        }
        NativeCellKind::Occupied { text, wide } => {
            TerminalCell::OccupiedCell(OccupiedCell {
                text: BamlStr::from(text.as_str()),
                wide: *wide,
                style,
            })
        }
    }
}

fn cell_from_baml_ref(
    cell: TerminalCell<
        Ref<'_, OccupiedCell>,
        Ref<'_, EmptyCell>,
        Ref<'_, ContinuationCell>,
    >,
) -> NativeCell {
    match cell {
        TerminalCell::EmptyCell(e) => NativeCell {
            kind: NativeCellKind::Empty,
            style: style_from_baml_ref(e.style()),
        },
        TerminalCell::ContinuationCell(c) => NativeCell {
            kind: NativeCellKind::Continuation,
            style: style_from_baml_ref(c.style()),
        },
        TerminalCell::OccupiedCell(o) => NativeCell {
            kind: NativeCellKind::Occupied {
                text: o.text().as_str().to_owned(),
                wide: o.wide(),
            },
            style: style_from_baml_ref(o.style()),
        },
    }
}

pub fn grid_to_baml(grid: &NativeGrid) -> TerminalGrid {
    TerminalGrid {
        size: TerminalSize {
            rows: i64::from(grid.rows),
            cols: i64::from(grid.cols),
        },
        cells: grid.cells.iter().map(cell_to_baml).collect(),
    }
}

fn grid_from_baml_ref(grid: Ref<'_, TerminalGrid>) -> NativeGrid {
    let size = grid.size();
    let rows = size.rows().clamp(0, i64::from(u16::MAX)) as u16;
    let cols = size.cols().clamp(0, i64::from(u16::MAX)) as u16;
    let expected = usize::from(rows) * usize::from(cols);
    let mut cells: Vec<NativeCell> =
        grid.cells().iter().map(cell_from_baml_ref).collect();
    cells.resize(
        expected,
        NativeCell {
            kind: NativeCellKind::Empty,
            style: NativeStyle::default(),
        },
    );
    NativeGrid { rows, cols, cells }
}

pub fn cursor_to_baml(cursor: NativeCursor) -> TerminalCursor {
    TerminalCursor {
        row: i64::from(cursor.row),
        col: i64::from(cursor.col),
        visible: cursor.visible,
        blinking: cursor.blinking,
        visual_style: cursor_style_to_baml(cursor.visual_style),
        color: color_to_baml(cursor.color),
    }
}

fn cursor_from_baml_ref(cursor: Ref<'_, TerminalCursor>) -> NativeCursor {
    NativeCursor {
        row: cursor.row().clamp(0, i64::from(u16::MAX)) as u16,
        col: cursor.col().clamp(0, i64::from(u16::MAX)) as u16,
        visible: cursor.visible(),
        blinking: cursor.blinking(),
        visual_style: cursor_style_from_baml(cursor.visual_style()),
        color: color_from_baml_ref(cursor.color()),
    }
}

/// Immutable, `Arc`-shared terminal frame snapshot captured from `GhosttyTerminal`.
///
/// Passed directly from `pty_ghostty` to `boa_js` via BAML `RustObject::get::<GridSnapshot>()`
/// with zero cell copies, zero JSON serialization, and zero global registry.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GridSnapshot {
    pub screen: NativeGrid,
    pub scrollback: NativeGrid,
    pub scroll_offset: i64,
    pub cursor: NativeCursor,
}

impl impls::root::GridSnapshot for GridSnapshot {
    fn from_grids(
        screen: Ref<'_, TerminalGrid>,
        scrollback: Ref<'_, TerminalGrid>,
        scroll_offset: i64,
        cursor: Ref<'_, TerminalCursor>,
    ) -> Arc<Self> {
        Arc::new(Self {
            screen: grid_from_baml_ref(screen),
            scrollback: grid_from_baml_ref(scrollback),
            scroll_offset,
            cursor: cursor_from_baml_ref(cursor),
        })
    }

    fn rows(self: Arc<Self>) -> i64 {
        i64::from(self.screen.rows)
    }

    fn cols(self: Arc<Self>) -> i64 {
        i64::from(self.screen.cols)
    }

    fn scrollback_rows(self: Arc<Self>) -> i64 {
        i64::from(self.scrollback.rows)
    }

    fn scrollback_cols(self: Arc<Self>) -> i64 {
        i64::from(self.scrollback.cols)
    }

    fn scroll_offset(self: Arc<Self>) -> i64 {
        self.scroll_offset
    }

    fn cursor(self: Arc<Self>) -> TerminalCursor {
        cursor_to_baml(self.cursor)
    }

    fn row_text(self: Arc<Self>, row: i64) -> Option<BamlStr> {
        let r = usize::try_from(row).ok()?;
        self.screen.row_text(r).map(BamlStr::from)
    }

    fn cell_at(self: Arc<Self>, row: i64, col: i64) -> Option<TerminalCell> {
        let r = usize::try_from(row).ok()?;
        let c = usize::try_from(col).ok()?;
        self.screen.cell(r, c).map(cell_to_baml)
    }

    fn render_ansi(self: Arc<Self>) -> BamlStr {
        BamlStr::from(self.screen.render_ansi())
    }

    fn to_grid(self: Arc<Self>) -> TerminalGrid {
        grid_to_baml(&self.screen)
    }

    fn to_scrollback_grid(self: Arc<Self>) -> TerminalGrid {
        grid_to_baml(&self.scrollback)
    }
}
