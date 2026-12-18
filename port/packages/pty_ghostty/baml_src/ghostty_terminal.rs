use std::sync::{Arc, Mutex};

use crate::grid::{
    ATTR_BLINK, ATTR_BOLD, ATTR_DIM, ATTR_INVERSE, ATTR_INVISIBLE, ATTR_ITALIC,
    ATTR_OVERLINE, ATTR_STRIKETHROUGH, GridSnapshot, NativeCell,
    NativeCellKind, NativeColor, NativeCursor, NativeCursorVisualStyle,
    NativeGrid, NativeStyle, NativeUnderline, cursor_to_baml, grid_to_baml,
};
use baml_pty_ghostty::{
    BamlBytes, BamlStr, Throws, impls,
    root::{
        MouseFormat, MouseMode, MouseTracking, RenderProgress, ScrollbarInfo,
        TerminalCursor, TerminalError, TerminalSize, TerminalSnapshot,
    },
};
use libghostty_vt::{
    RenderState, Terminal,
    color::{PaletteIndex, Rgb},
    fmt::{Extras, Format, Formatter},
    mode::{Kind as ModeKind, Mode},
    point::{Coordinate, Point},
    render::{CellIterator, RowIterator, Snapshot as GhosttyRenderSnapshot},
    screen::{CellContentTag, CellWide, Screen, cell},
    selection::Selection,
    style as ghostty_style,
    terminal::{CursorStyle as GhosttyCursorStyle, ScrollViewport},
};

/// Default unfinished escape-sequence bytes retained so snapshots taken mid-sequence succeed.
const DEFAULT_CONTINUATION_MAX_BYTES: usize = 64 * 1024;

#[derive(Clone, Copy, Default)]
struct RenderProgressState {
    held: bool,
    completed: i64,
}

struct SendInner {
    terminal: Terminal<'static, 'static>,
    render_state: RenderState<'static>,
    row_iterator: RowIterator<'static>,
    cell_iterator: CellIterator<'static>,
    snapshot_capacity: usize,
}

// SAFETY: Every libghostty-vt object inside `SendInner` is exclusively owned,
// uses only the thread-safe global allocator, registers only Send+Sync callback
// closures, and is strictly serialized by `GhosttyTerminal.inner: Mutex<SendInner>`.
unsafe impl Send for SendInner {}

/// Stateful VT100/xterm terminal emulator backed by `libghostty-vt`.
pub struct GhosttyTerminal {
    inner: Mutex<SendInner>,
    pty_writes: Arc<Mutex<Vec<Vec<u8>>>>,
    render_progress: Arc<Mutex<RenderProgressState>>,
}

fn validate_dimensions(
    rows: i64,
    cols: i64,
) -> Result<(u16, u16), TerminalError> {
    let r = u16::try_from(rows).ok().filter(|&v| v > 0).ok_or_else(|| {
        TerminalError::new(format!(
            "invalid terminal rows: {rows} (expected 1..=65535)"
        ))
    })?;
    let c = u16::try_from(cols).ok().filter(|&v| v > 0).ok_or_else(|| {
        TerminalError::new(format!(
            "invalid terminal cols: {cols} (expected 1..=65535)"
        ))
    })?;
    Ok((r, c))
}

fn attach_callbacks(
    terminal: &mut Terminal<'static, 'static>,
    pty_writes: &Arc<Mutex<Vec<Vec<u8>>>>,
    render_progress: &Arc<Mutex<RenderProgressState>>,
) -> Result<(), TerminalError> {
    let writes_cb = Arc::clone(pty_writes);
    terminal
        .on_pty_write(move |_, data| {
            let mut queue = writes_cb.lock().unwrap_or_else(|e| e.into_inner());
            queue.push(data.to_vec());
        })
        .map_err(TerminalError::from_display)?;

    let progress_cb = Arc::clone(render_progress);
    terminal
        .on_render_hold(move |_, held| {
            let mut progress =
                progress_cb.lock().unwrap_or_else(|e| e.into_inner());
            if !held {
                progress.completed += 1;
            }
            progress.held = held;
        })
        .map_err(TerminalError::from_display)?;

    Ok(())
}

fn native_color_from_ghostty(value: &ghostty_style::StyleColor) -> NativeColor {
    match value {
        ghostty_style::StyleColor::None => NativeColor::None,
        ghostty_style::StyleColor::Palette(PaletteIndex(index)) => {
            NativeColor::Palette(*index)
        }
        ghostty_style::StyleColor::Rgb(Rgb { r, g, b }) => NativeColor::Rgb {
            r: *r,
            g: *g,
            b: *b,
        },
    }
}

fn native_style_from_ghostty(value: &ghostty_style::Style) -> NativeStyle {
    let mut attributes = 0u8;
    if value.bold {
        attributes |= ATTR_BOLD;
    }
    if value.italic {
        attributes |= ATTR_ITALIC;
    }
    if value.blink {
        attributes |= ATTR_BLINK;
    }
    if value.inverse {
        attributes |= ATTR_INVERSE;
    }
    if value.strikethrough {
        attributes |= ATTR_STRIKETHROUGH;
    }
    if value.faint {
        attributes |= ATTR_DIM;
    }
    if value.invisible {
        attributes |= ATTR_INVISIBLE;
    }
    if value.overline {
        attributes |= ATTR_OVERLINE;
    }
    NativeStyle {
        fg: native_color_from_ghostty(&value.fg_color),
        bg: native_color_from_ghostty(&value.bg_color),
        underline_color: native_color_from_ghostty(&value.underline_color),
        underline: match value.underline {
            ghostty_style::Underline::None => NativeUnderline::None,
            ghostty_style::Underline::Single => NativeUnderline::Single,
            ghostty_style::Underline::Double => NativeUnderline::Double,
            ghostty_style::Underline::Curly => NativeUnderline::Curly,
            ghostty_style::Underline::Dotted => NativeUnderline::Dotted,
            ghostty_style::Underline::Dashed => NativeUnderline::Dashed,
            _ => NativeUnderline::None,
        },
        attributes,
    }
}

fn native_cursor_visual_style_from_ghostty(
    value: GhosttyCursorStyle,
) -> NativeCursorVisualStyle {
    match value {
        GhosttyCursorStyle::Bar => NativeCursorVisualStyle::Bar,
        GhosttyCursorStyle::Block => NativeCursorVisualStyle::Block,
        GhosttyCursorStyle::Underline => NativeCursorVisualStyle::Underline,
        GhosttyCursorStyle::BlockHollow => NativeCursorVisualStyle::BlockHollow,
        _ => NativeCursorVisualStyle::Unknown,
    }
}

fn extract_native_cursor(
    terminal: &Terminal<'_, '_>,
    snapshot: &GhosttyRenderSnapshot<'_, '_>,
) -> Result<NativeCursor, TerminalError> {
    let cursor = snapshot.cursor().map_err(TerminalError::from_display)?;
    let color = snapshot
        .cursor_color()
        .map_err(TerminalError::from_display)?
        .map_or(NativeColor::None, |Rgb { r, g, b }| NativeColor::Rgb {
            r,
            g,
            b,
        });
    Ok(NativeCursor {
        row: terminal.cursor_y().map_err(TerminalError::from_display)?,
        col: terminal.cursor_x().map_err(TerminalError::from_display)?,
        visible: cursor.visible,
        blinking: cursor.blinking,
        visual_style: native_cursor_visual_style_from_ghostty(
            cursor.visual_style,
        ),
        color,
    })
}

fn extract_native_grid<'alloc>(
    snapshot: &GhosttyRenderSnapshot<'alloc, '_>,
    row_iterator: &mut RowIterator<'alloc>,
    cell_iterator: &mut CellIterator<'alloc>,
    rows: u16,
    cols: u16,
) -> Result<NativeGrid, TerminalError> {
    let mut row_iter = row_iterator
        .update(snapshot)
        .map_err(TerminalError::from_display)?;
    let mut cells = Vec::with_capacity(usize::from(rows) * usize::from(cols));
    while let Some(row) = row_iter.next() {
        let mut cell_iter = cell_iterator
            .update(row)
            .map_err(TerminalError::from_display)?;
        for (column, raw) in row
            .cells_raw()
            .map_err(TerminalError::from_display)?
            .enumerate()
        {
            let (wide, tag, codepoint, styled) = raw
                .get_multi((
                    cell::Wide,
                    cell::ContentTag,
                    cell::Codepoint,
                    cell::HasStyling,
                ))
                .map_err(TerminalError::from_display)?;
            let cluster = tag == CellContentTag::CodepointGrapheme;
            if styled || cluster {
                cell_iter
                    .select(column as u16)
                    .map_err(TerminalError::from_display)?;
            }
            let style = if styled {
                native_style_from_ghostty(
                    &cell_iter.style().map_err(TerminalError::from_display)?,
                )
            } else {
                NativeStyle::default()
            };
            let kind = match wide {
                CellWide::SpacerTail => NativeCellKind::Continuation,
                CellWide::SpacerHead => NativeCellKind::Empty,
                kind => {
                    if codepoint == '\0' {
                        NativeCellKind::Empty
                    } else {
                        let text = if cluster {
                            let length = cell_iter
                                .graphemes_len()
                                .map_err(TerminalError::from_display)?
                                as usize;
                            let mut buf = vec!['\0'; length];
                            cell_iter
                                .graphemes_buf(&mut buf)
                                .map_err(TerminalError::from_display)?;
                            buf.into_iter().collect::<String>()
                        } else {
                            codepoint.to_string()
                        };
                        NativeCellKind::Occupied {
                            text,
                            wide: kind == CellWide::Wide,
                        }
                    }
                }
            };
            cells.push(NativeCell { kind, style });
        }
    }
    Ok(NativeGrid { rows, cols, cells })
}

fn extract_mouse_mode(
    terminal: &Terminal<'_, '_>,
) -> Result<MouseMode, TerminalError> {
    let tracking = if terminal.mode(Mode::ANY_MOUSE).unwrap_or(false) {
        MouseTracking::Any
    } else if terminal.mode(Mode::BUTTON_MOUSE).unwrap_or(false) {
        MouseTracking::Button
    } else if terminal.mode(Mode::NORMAL_MOUSE).unwrap_or(false) {
        MouseTracking::Normal
    } else if terminal.mode(Mode::X10_MOUSE).unwrap_or(false) {
        MouseTracking::X10
    } else {
        MouseTracking::None
    };

    let format = if terminal.mode(Mode::SGR_PIXELS_MOUSE).unwrap_or(false) {
        MouseFormat::SgrPixels
    } else if terminal.mode(Mode::SGR_MOUSE).unwrap_or(false) {
        MouseFormat::Sgr
    } else if terminal.mode(Mode::URXVT_MOUSE).unwrap_or(false) {
        MouseFormat::Urxvt
    } else if terminal.mode(Mode::UTF8_MOUSE).unwrap_or(false) {
        MouseFormat::Utf8
    } else {
        MouseFormat::X10
    };

    let enabled = terminal
        .is_mouse_tracking()
        .map_err(TerminalError::from_display)?;
    Ok(MouseMode {
        tracking,
        format,
        enabled,
    })
}

fn extract_scrollbar(
    terminal: &Terminal<'_, '_>,
) -> Result<ScrollbarInfo, TerminalError> {
    let bar = terminal.scrollbar().map_err(TerminalError::from_display)?;
    let scrollback_rows = terminal
        .scrollback_rows()
        .map_err(TerminalError::from_display)?;
    let total_rows =
        terminal.total_rows().map_err(TerminalError::from_display)?;
    let viewport_active = terminal
        .viewport_active()
        .map_err(TerminalError::from_display)?;
    Ok(ScrollbarInfo {
        total: bar.total as i64,
        offset: bar.offset as i64,
        len: bar.len as i64,
        scrollback_rows: scrollback_rows as i64,
        total_rows: total_rows as i64,
        viewport_active,
    })
}

fn render_ansi_lines_from_terminal(
    terminal: &Terminal<'_, '_>,
) -> Result<Vec<String>, TerminalError> {
    let cols = terminal.cols().map_err(TerminalError::from_display)?;
    let rows = terminal.rows().map_err(TerminalError::from_display)?;
    let corner = |x: u16, y: u32| {
        terminal
            .grid_ref(Point::Viewport(Coordinate { x, y }))
            .map_err(TerminalError::from_display)
    };
    (0..u32::from(rows))
        .map(|y| {
            let row = Selection::new(
                terminal,
                corner(0, y)?,
                corner(cols - 1, y)?,
                false,
            );
            let mut formatter = Formatter::new(terminal)
                .map_err(TerminalError::from_display)?;
            formatter
                .set_format(Format::Vt)
                .map_err(TerminalError::from_display)?
                .set_extras(Extras::NONE)
                .map_err(TerminalError::from_display)?
                .set_trim(true)
                .map_err(TerminalError::from_display)?;
            formatter
                .set_selection(Some(row))
                .map_err(TerminalError::from_display)?;
            let line = formatter
                .format_alloc(None)
                .map_err(TerminalError::from_display)?;
            let mut line = String::from_utf8_lossy(&line).into_owned();
            // Strip OSC 8 cell hyperlinks while preserving their visible text.
            while let Some(start) = line.find("\x1b]8;") {
                let Some(end) = line[start..].find("\x1b\\") else {
                    break;
                };
                line.replace_range(start..start + end + 2, "");
            }
            Ok(line)
        })
        .collect()
}

fn render_plain_lines_from_terminal<'alloc>(
    terminal: &Terminal<'alloc, '_>,
    render_state: &mut RenderState<'alloc>,
    row_iterator: &mut RowIterator<'alloc>,
    cell_iterator: &mut CellIterator<'alloc>,
) -> Result<Vec<String>, TerminalError> {
    let cols = terminal.cols().map_err(TerminalError::from_display)?;
    let rows = terminal.rows().map_err(TerminalError::from_display)?;
    let snapshot = render_state
        .update(terminal)
        .map_err(TerminalError::from_display)?;
    let grid = extract_native_grid(
        &snapshot,
        row_iterator,
        cell_iterator,
        rows,
        cols,
    )?;
    Ok(grid.plain_lines())
}

pub fn render_snapshot_screen_impl(
    snapshot: &[u8],
    scroll_offset: Option<i64>,
    color: bool,
) -> Result<Vec<String>, TerminalError> {
    let mut terminal = libghostty_vt::snapshot::Decoder::new_buf(snapshot)
        .and_then(|decoder| decoder.decode())
        .map_err(|e| {
            TerminalError::new(format!(
                "failed to decode terminal snapshot: {e}"
            ))
        })?;

    let viewport = match scroll_offset {
        Some(offset) => {
            let offset_usize = usize::try_from(offset).map_err(|_| {
                TerminalError::new(format!(
                    "scroll_offset must be non-negative, got {offset}"
                ))
            })?;
            ScrollViewport::Row(offset_usize)
        }
        None => ScrollViewport::Bottom,
    };
    terminal
        .scroll_viewport(viewport)
        .map_err(TerminalError::from_display)?;

    if color {
        render_ansi_lines_from_terminal(&terminal)
    } else {
        let mut render_state =
            RenderState::new().map_err(TerminalError::from_display)?;
        let mut row_iterator =
            RowIterator::new().map_err(TerminalError::from_display)?;
        let mut cell_iterator =
            CellIterator::new().map_err(TerminalError::from_display)?;
        render_plain_lines_from_terminal(
            &terminal,
            &mut render_state,
            &mut row_iterator,
            &mut cell_iterator,
        )
    }
}

fn pack_mode(mode_num: i64, is_dec: bool) -> Result<Mode, TerminalError> {
    let num = u16::try_from(mode_num)
        .ok()
        .filter(|&v| v <= 0x7fff)
        .ok_or_else(|| {
            TerminalError::new(format!(
                "invalid mode number: {mode_num} (expected 0..=32767)"
            ))
        })?;
    let kind = if is_dec {
        ModeKind::Dec
    } else {
        ModeKind::Ansi
    };
    Ok(Mode::new(num, kind))
}

impl GhosttyTerminal {
    fn lock_inner(&self) -> std::sync::MutexGuard<'_, SendInner> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn from_raw_terminal(
        mut terminal: Terminal<'static, 'static>,
    ) -> Result<Arc<Self>, TerminalError> {
        let pty_writes = Arc::new(Mutex::new(Vec::new()));
        let render_progress =
            Arc::new(Mutex::new(RenderProgressState::default()));
        attach_callbacks(&mut terminal, &pty_writes, &render_progress)?;
        Ok(Arc::new(Self {
            inner: Mutex::new(SendInner {
                terminal,
                render_state: RenderState::new()
                    .map_err(TerminalError::from_display)?,
                row_iterator: RowIterator::new()
                    .map_err(TerminalError::from_display)?,
                cell_iterator: CellIterator::new()
                    .map_err(TerminalError::from_display)?,
                snapshot_capacity: 0,
            }),
            pty_writes,
            render_progress,
        }))
    }
}

impl impls::root::GhosttyTerminal for GhosttyTerminal {
    type GridSnapshot = GridSnapshot;

    fn new(rows: i64, cols: i64) -> Result<Arc<Self>, Throws<TerminalError>> {
        let (rows, cols) = validate_dimensions(rows, cols)?;
        let mut terminal =
            Terminal::new(cols, rows).map_err(TerminalError::from_display)?;
        terminal
            .set_scrollback_max_bytes(None)
            .map_err(TerminalError::from_display)?
            .set_continuation_max_bytes(DEFAULT_CONTINUATION_MAX_BYTES)
            .map_err(TerminalError::from_display)?;
        Ok(Self::from_raw_terminal(terminal)?)
    }

    fn from_snapshot(
        data: BamlBytes,
    ) -> Result<Arc<Self>, Throws<TerminalError>> {
        let terminal =
            libghostty_vt::snapshot::Decoder::new_buf(data.as_slice())
                .and_then(|decoder| decoder.decode())
                .map_err(|e| {
                    TerminalError::new(format!(
                        "failed to decode terminal snapshot: {e}"
                    ))
                })?;
        Ok(Self::from_raw_terminal(terminal)?)
    }

    fn set_scrollback_max_lines(
        self: Arc<Self>,
        max_lines: Option<i64>,
    ) -> Result<(), Throws<TerminalError>> {
        let lines = match max_lines {
            Some(v) => Some(usize::try_from(v).map_err(|_| {
                TerminalError::new(format!(
                    "max_lines must be non-negative, got {v}"
                ))
            })?),
            None => None,
        };
        let mut inner = self.lock_inner();
        inner
            .terminal
            .set_scrollback_max_bytes(None)
            .map_err(TerminalError::from_display)?
            .set_scrollback_max_lines(lines)
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn set_continuation_max_bytes(
        self: Arc<Self>,
        max_bytes: i64,
    ) -> Result<(), Throws<TerminalError>> {
        let bytes = usize::try_from(max_bytes).map_err(|_| {
            TerminalError::new(format!(
                "max_bytes must be non-negative, got {max_bytes}"
            ))
        })?;
        let mut inner = self.lock_inner();
        inner
            .terminal
            .set_continuation_max_bytes(bytes)
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn feed(self: Arc<Self>, data: BamlBytes) {
        let mut inner = self.lock_inner();
        inner.terminal.vt_write(data.as_slice());
    }

    fn feed_text(self: Arc<Self>, text: BamlStr) {
        let mut inner = self.lock_inner();
        inner.terminal.vt_write(text.as_bytes());
    }

    fn take_pty_writes(self: Arc<Self>) -> Vec<BamlBytes> {
        let mut queue =
            self.pty_writes.lock().unwrap_or_else(|e| e.into_inner());
        queue
            .drain(..)
            .map(|bytes| BamlBytes::from_slice(&bytes))
            .collect()
    }

    fn resize(
        self: Arc<Self>,
        rows: i64,
        cols: i64,
    ) -> Result<(), Throws<TerminalError>> {
        let (rows, cols) = validate_dimensions(rows, cols)?;
        let mut inner = self.lock_inner();
        inner
            .terminal
            .resize(cols, rows, 0, 0)
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn reset(self: Arc<Self>) {
        let mut inner = self.lock_inner();
        inner.terminal.reset();
    }

    fn scroll_top(self: Arc<Self>) -> Result<(), Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        inner
            .terminal
            .scroll_viewport(ScrollViewport::Top)
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn scroll_bottom(self: Arc<Self>) -> Result<(), Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        inner
            .terminal
            .scroll_viewport(ScrollViewport::Bottom)
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn scroll_delta(
        self: Arc<Self>,
        delta: i64,
    ) -> Result<(), Throws<TerminalError>> {
        let d = isize::try_from(delta).map_err(|_| {
            TerminalError::new(format!("scroll delta out of range: {delta}"))
        })?;
        let mut inner = self.lock_inner();
        inner
            .terminal
            .scroll_viewport(ScrollViewport::Delta(d))
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn scroll_to_row(
        self: Arc<Self>,
        row: i64,
    ) -> Result<(), Throws<TerminalError>> {
        let r = usize::try_from(row).map_err(|_| {
            TerminalError::new(format!(
                "row offset must be non-negative, got {row}"
            ))
        })?;
        let mut inner = self.lock_inner();
        inner
            .terminal
            .scroll_viewport(ScrollViewport::Row(r))
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn size(self: Arc<Self>) -> TerminalSize {
        let inner = self.lock_inner();
        TerminalSize {
            rows: i64::from(inner.terminal.rows().unwrap_or(0)),
            cols: i64::from(inner.terminal.cols().unwrap_or(0)),
        }
    }

    fn title(self: Arc<Self>) -> Result<BamlStr, Throws<TerminalError>> {
        let inner = self.lock_inner();
        let bytes = inner
            .terminal
            .title()
            .map_err(TerminalError::from_display)?;
        Ok(BamlStr::from(String::from_utf8_lossy(bytes).into_owned()))
    }

    fn pwd(self: Arc<Self>) -> Result<BamlStr, Throws<TerminalError>> {
        let inner = self.lock_inner();
        let bytes =
            inner.terminal.pwd().map_err(TerminalError::from_display)?;
        Ok(BamlStr::from(String::from_utf8_lossy(bytes).into_owned()))
    }

    fn is_alt_screen(self: Arc<Self>) -> Result<bool, Throws<TerminalError>> {
        let inner = self.lock_inner();
        let screen = inner
            .terminal
            .active_screen()
            .map_err(TerminalError::from_display)?;
        Ok(screen == Screen::Alternate)
    }

    fn is_synchronized_output(
        self: Arc<Self>,
    ) -> Result<bool, Throws<TerminalError>> {
        let inner = self.lock_inner();
        let sync = inner
            .terminal
            .mode(Mode::SYNC_OUTPUT)
            .map_err(TerminalError::from_display)?;
        Ok(sync)
    }

    fn render_progress(self: Arc<Self>) -> RenderProgress {
        let progress = *self
            .render_progress
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        RenderProgress {
            held: progress.held,
            completed: progress.completed,
        }
    }

    fn mouse_mode(self: Arc<Self>) -> Result<MouseMode, Throws<TerminalError>> {
        let inner = self.lock_inner();
        Ok(extract_mouse_mode(&inner.terminal)?)
    }

    fn mode(
        self: Arc<Self>,
        mode_num: i64,
        is_dec: bool,
    ) -> Result<bool, Throws<TerminalError>> {
        let mode = pack_mode(mode_num, is_dec)?;
        let inner = self.lock_inner();
        Ok(inner
            .terminal
            .mode(mode)
            .map_err(TerminalError::from_display)?)
    }

    fn set_mode(
        self: Arc<Self>,
        mode_num: i64,
        is_dec: bool,
        value: bool,
    ) -> Result<(), Throws<TerminalError>> {
        let mode = pack_mode(mode_num, is_dec)?;
        let mut inner = self.lock_inner();
        inner
            .terminal
            .set_mode(mode, value)
            .map_err(TerminalError::from_display)?;
        Ok(())
    }

    fn scrollbar(
        self: Arc<Self>,
    ) -> Result<ScrollbarInfo, Throws<TerminalError>> {
        let inner = self.lock_inner();
        Ok(extract_scrollbar(&inner.terminal)?)
    }

    fn cursor(
        self: Arc<Self>,
    ) -> Result<TerminalCursor, Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        let SendInner {
            terminal,
            render_state,
            ..
        } = &mut *inner;
        let snapshot = render_state
            .update(terminal)
            .map_err(TerminalError::from_display)?;
        Ok(cursor_to_baml(extract_native_cursor(terminal, &snapshot)?))
    }

    fn capture_frame(
        self: Arc<Self>,
    ) -> Result<Arc<GridSnapshot>, Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        let SendInner {
            terminal,
            render_state,
            row_iterator,
            cell_iterator,
            ..
        } = &mut *inner;
        let cols = terminal.cols().map_err(TerminalError::from_display)?;
        let rows = terminal.rows().map_err(TerminalError::from_display)?;
        let render_snap = render_state
            .update(terminal)
            .map_err(TerminalError::from_display)?;
        let cursor = extract_native_cursor(terminal, &render_snap)?;
        let screen = extract_native_grid(
            &render_snap,
            row_iterator,
            cell_iterator,
            rows,
            cols,
        )?;
        drop(render_snap);

        let bar = terminal.scrollbar().map_err(TerminalError::from_display)?;
        Ok(Arc::new(GridSnapshot {
            screen,
            scrollback: NativeGrid::empty(0, cols),
            scroll_offset: bar.offset as i64,
            cursor,
        }))
    }

    fn snapshot(
        self: Arc<Self>,
    ) -> Result<TerminalSnapshot, Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        let SendInner {
            terminal,
            render_state,
            row_iterator,
            cell_iterator,
            ..
        } = &mut *inner;
        let cols = terminal.cols().map_err(TerminalError::from_display)?;
        let rows = terminal.rows().map_err(TerminalError::from_display)?;
        let render_snap = render_state
            .update(terminal)
            .map_err(TerminalError::from_display)?;
        let cursor =
            cursor_to_baml(extract_native_cursor(terminal, &render_snap)?);
        let grid = grid_to_baml(&extract_native_grid(
            &render_snap,
            row_iterator,
            cell_iterator,
            rows,
            cols,
        )?);
        drop(render_snap);

        let title = String::from_utf8_lossy(
            terminal.title().map_err(TerminalError::from_display)?,
        )
        .into_owned();
        let pwd = String::from_utf8_lossy(
            terminal.pwd().map_err(TerminalError::from_display)?,
        )
        .into_owned();
        let is_alt_screen = terminal
            .active_screen()
            .map_err(TerminalError::from_display)?
            == Screen::Alternate;
        let is_synchronized_output = terminal
            .mode(Mode::SYNC_OUTPUT)
            .map_err(TerminalError::from_display)?;
        let mouse_mode = extract_mouse_mode(terminal)?;
        let scrollbar = extract_scrollbar(terminal)?;
        let progress = *self
            .render_progress
            .lock()
            .unwrap_or_else(|e| e.into_inner());

        Ok(TerminalSnapshot {
            size: TerminalSize {
                rows: i64::from(rows),
                cols: i64::from(cols),
            },
            grid,
            cursor,
            title: BamlStr::from(title),
            pwd: BamlStr::from(pwd),
            is_alt_screen,
            is_synchronized_output,
            render_progress: RenderProgress {
                held: progress.held,
                completed: progress.completed,
            },
            mouse_mode,
            scrollbar,
        })
    }

    fn encode_snapshot(
        self: Arc<Self>,
    ) -> Result<BamlBytes, Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        let mut buffer = Vec::with_capacity(
            inner.snapshot_capacity + inner.snapshot_capacity / 8,
        );
        inner
            .terminal
            .encode_snapshot(&mut buffer)
            .map_err(TerminalError::from_display)?;
        inner.snapshot_capacity = buffer.len();
        Ok(BamlBytes::from_slice(&buffer))
    }

    fn render_plain_lines(
        self: Arc<Self>,
    ) -> Result<Vec<BamlStr>, Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        let SendInner {
            terminal,
            render_state,
            row_iterator,
            cell_iterator,
            ..
        } = &mut *inner;
        let lines = render_plain_lines_from_terminal(
            terminal,
            render_state,
            row_iterator,
            cell_iterator,
        )?;
        Ok(lines.into_iter().map(BamlStr::from).collect())
    }

    fn render_plain_text(
        self: Arc<Self>,
    ) -> Result<BamlStr, Throws<TerminalError>> {
        let mut inner = self.lock_inner();
        let SendInner {
            terminal,
            render_state,
            row_iterator,
            cell_iterator,
            ..
        } = &mut *inner;
        let lines = render_plain_lines_from_terminal(
            terminal,
            render_state,
            row_iterator,
            cell_iterator,
        )?;
        Ok(BamlStr::from(lines.join("\n")))
    }

    fn render_ansi_lines(
        self: Arc<Self>,
    ) -> Result<Vec<BamlStr>, Throws<TerminalError>> {
        let inner = self.lock_inner();
        let lines = render_ansi_lines_from_terminal(&inner.terminal)?;
        Ok(lines.into_iter().map(BamlStr::from).collect())
    }

    fn render_ansi_text(
        self: Arc<Self>,
    ) -> Result<BamlStr, Throws<TerminalError>> {
        let inner = self.lock_inner();
        let lines = render_ansi_lines_from_terminal(&inner.terminal)?;
        Ok(BamlStr::from(lines.join("\n")))
    }
}
