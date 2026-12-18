// Terminal driver, session, Ghostty VT conversion, and synchronized redraw sampling.
// Port of `lib/bombadil-terminal/src/driver.rs`.

/// Re-exports matching Rust `bombadil_terminal::driver::{TerminalAction, TerminalActionTemplate}`.
type TerminalAction = root.state.TerminalAction;

type TerminalActionTemplate = root.state.TerminalActionTemplate;

type TerminalActionTypeText = root.state.TerminalActionTypeText;

type TerminalActionResize = root.state.TerminalActionResize;

type TerminalActionClick = root.state.TerminalActionClick;

type TerminalActionScrollUp = root.state.TerminalActionScrollUp;

type TerminalActionScrollDown = root.state.TerminalActionScrollDown;

type TerminalActionKind = root.state.TerminalActionKind;

type TerminalActionTemplateTypeText = root.state.TerminalActionTemplateTypeText;

type TerminalActionTemplateResize = root.state.TerminalActionTemplateResize;

type TerminalActionTemplateClick = root.state.TerminalActionTemplateClick;

type TerminalActionTemplateScrollUp = root.state.TerminalActionTemplateScrollUp;

type TerminalActionTemplateScrollDown = root.state.TerminalActionTemplateScrollDown;

type TerminalActionTemplateKind = root.state.TerminalActionTemplateKind;

const INITIATE_STARTUP_DELAY: baml.time.Duration = baml.time.Duration.from_milliseconds(1000n);

/// Limit on how long `drain_output` collects output for a state. This guards
/// against programs that continuously render within the quiescence time.
const DRAIN_DURATION_MAX: baml.time.Duration = baml.time.Duration.from_seconds(1n);

/// If no output has arrived from the child for this long AND input bytes have
/// been dropped since the last output, treat the child as hung and surface it
/// as a driver error (which ends the current run).
const HANG_QUIET_THRESHOLD: baml.time.Duration = baml.time.Duration.from_seconds(5n);

/// How many bytes of an unfinished escape sequence Ghostty retains so that a
/// terminal snapshot taken mid-sequence can still be encoded.
const SNAPSHOT_CONTINUATION_MAX_BYTES: int = 65536;

/// Output collection is bounded by `DRAIN_DURATION_MAX`, including a
/// synchronized redraw whose application never releases its hold.
const STALL_TIMEOUT: baml.time.Duration = baml.time.Duration.from_seconds(3_153_600_000n);

/// Configuration for launching the terminal program under test.
class TerminalProgramOptions {
    size: bombadil_schema.terminal.TerminalSize,
    scrollback_lines_max: int,
    quiescence_timeout: baml.time.Duration,
    program: string,
    arguments: string[],
}

/// Spawns `TerminalSession`s driven by a bundled TypeScript/JS specification.
class TerminalDriver {
    _specification_bundle: string,
    _program_options: TerminalProgramOptions,

    /// Bundles `specification` once so every spawned session shares the compiled code.
    function new(
        specification: bombadil.specification.verifier.Specification,
        program_options: TerminalProgramOptions,
    ) -> TerminalDriver throws bombadil.driver.DriverError {
        let specification_bundle = bombadil.specification.bundler
            .bundle(".", specification.module_specifier) catch (e) {
                let se: bombadil.specification.result.SpecificationError =>
                    throw bombadil.driver.DriverError.new(`bundle failed: ${se.to_string()}`),
            };
        TerminalDriver {
            _specification_bundle: specification_bundle,
            _program_options: program_options,
        }
    }

    implements bombadil.driver.InterfaceDriver {
        type Session = TerminalSession;
        type ActionTemplate = root.state.TerminalActionTemplate;

        function new_session(
            self,
            run_id: bombadil.driver.RunId,
        ) -> (
            TerminalSession,
            bombadil.driver.StepVerifier<root.state.TerminalActionTemplate>,
        ) throws bombadil.driver.DriverError {
            let verifier = bombadil.specification.verifier.Verifier.new<
                root.state.TerminalActionTemplate,
            >(self._specification_bundle, root.js.decode_generated_action) catch (e) {
                let se: bombadil.specification.result.SpecificationError =>
                    throw bombadil.driver.DriverError.new(se.to_string()),
            };
            let extractor = root.extractors.Extractors.initialize(self._specification_bundle);
            let opts = self._program_options;

            let terminal = pty_ghostty.GhosttyTerminal.new(
                opts.size.rows,
                opts.size.columns,
            ) catch (e) {
                let te: pty_ghostty.TerminalError =>
                    throw bombadil.driver.DriverError.new(te.message),
            };
            terminal.set_scrollback_max_lines(opts.scrollback_lines_max) catch (e) {
                let te: pty_ghostty.TerminalError =>
                    throw bombadil.driver.DriverError.new(te.message),
            };
            terminal.set_continuation_max_bytes(SNAPSHOT_CONTINUATION_MAX_BYTES) catch (e) {
                let te: pty_ghostty.TerminalError =>
                    throw bombadil.driver.DriverError.new(te.message),
            };

            let (let process, let output) =
                root.pty.PtyProcess.start(opts.size, opts.program, opts.arguments);

            baml.sys.sleep(INITIATE_STARTUP_DELAY);

            (
                TerminalSession {
                    _extractor: extractor,
                    _terminal: terminal,
                    _process: process,
                    _output: output,
                    _size: opts.size,
                    _quiescence_timeout: opts.quiescence_timeout,
                    _last_action: null,
                    _last_output_at: baml.time.Instant.now(),
                    _snapshot_failed: false,
                },
                verifier,
            )
        }
    }
}

function _saturating_duration_since(
    later: baml.time.Instant,
    earlier: baml.time.Instant,
) -> baml.time.Duration throws never {
    let diff = later - earlier;
    if (diff.to_nanoseconds() < 0n) {
        baml.time.Duration.from_nanoseconds(0n)
    } else {
        diff
    }
}

function _min_duration(a: baml.time.Duration, b: baml.time.Duration) -> baml.time.Duration
    throws never
{
    if (a.to_nanoseconds() <= b.to_nanoseconds()) {
        a
    } else {
        b
    }
}

function _duration_to_secs_f64(d: baml.time.Duration) -> float throws never {
    let micros = d.to_microseconds().to_int() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    micros * 1.0 / 1_000_000.0
}

function _feed_and_flush_pty(
    terminal: pty_ghostty.GhosttyTerminal,
    data: uint8array,
    on_pty_write: ((uint8array) -> void throws never)?,
) -> void throws never {
    terminal.feed(data);
    if let writer: (uint8array) -> void throws never = on_pty_write {
        for (let reply in terminal.take_pty_writes()) {
            writer(reply);
        }
    }
}

/// Collect output until a completed redraw, a quiet gap, EOF, or the collection
/// deadline. The reader and monotonic clock are supplied by the caller so the
/// sampling policy is independent of PTY transport.
function collect_output(
    terminal: pty_ghostty.GhosttyTerminal,
    quiescence_timeout: baml.time.Duration,
    read: (baml.time.Duration) -> root.pty.ReadResult throws never,
    now: () -> baml.time.Instant throws never,
    on_pty_write: ((uint8array) -> void throws never)? = null,
) -> bool throws never {
    let deadline = now() + DRAIN_DURATION_MAX;
    let completed = terminal.render_progress().completed;
    let received_any = false;
    while (true) {
        let remaining = _saturating_duration_since(deadline, now());
        if (remaining.to_nanoseconds() <= 0n) {
            break;
        }
        // A synchronized redraw can span several PTY chunks, with pauses longer
        // than the ordinary quiet gap. Wait for its end, bounded by the same
        // deadline used for continuous output.
        let timeout = if (terminal.render_progress().held) {
            remaining
        } else {
            _min_duration(quiescence_timeout, remaining)
        };
        match (read(timeout)) {
            let chunk: pty_ghostty.PtyChunk => {
                received_any = true;
                _feed_and_flush_pty(terminal, chunk.data, on_pty_write);
                let progress = terminal.render_progress();
                if (progress.completed != completed && !progress.held) {
                    break;
                }
            },
            pty_ghostty.PtyEmpty | pty_ghostty.PtyEnded => break,
        }
    }
    received_any
}

/// Collect the rest of the output of a program that has exited, until EOF or
/// the collection deadline, and return whether EOF came.
function collect_remaining_output(
    terminal: pty_ghostty.GhosttyTerminal,
    read: (baml.time.Duration) -> root.pty.ReadResult throws never,
    now: () -> baml.time.Instant throws never,
    on_pty_write: ((uint8array) -> void throws never)? = null,
) -> bool throws never {
    let deadline = now() + DRAIN_DURATION_MAX;
    while (true) {
        let remaining = _saturating_duration_since(deadline, now());
        if (remaining.to_nanoseconds() <= 0n) {
            return false;
        }
        match (read(remaining)) {
            let chunk: pty_ghostty.PtyChunk => {
                _feed_and_flush_pty(terminal, chunk.data, on_pty_write);
            },
            pty_ghostty.PtyEmpty => {},
            pty_ghostty.PtyEnded => return true,
        }
    }
}

/// Formats an SGR (1006) left-button mouse press and release sequence for 0-based `(row, column)`.
function sgr_mouse_click_sequence(row: int, column: int) -> string throws never {
    let c = column + 1;
    let r = row + 1;
    `\u{001b}[<0;${c};${r}M\u{001b}[<0;${c};${r}m`
}

/// Active session interacting with a PTY child process and Ghostty VT emulator.
class TerminalSession {
    _extractor: root.extractors.Extractors,
    _terminal: pty_ghostty.GhosttyTerminal,
    _process: root.pty.PtyProcess,
    _output: root.pty.PtyOutput,
    _size: bombadil_schema.terminal.TerminalSize,
    _quiescence_timeout: baml.time.Duration,
    _last_action: root.state.TerminalAction?,
    _last_output_at: baml.time.Instant,
    _snapshot_failed: bool,

    function _drain_output(self, quiescence_timeout: baml.time.Duration) -> bool throws never {
        collect_output(
            self._terminal,
            quiescence_timeout,
            (timeout) -> { self._output.read_until(timeout) },
            () -> { baml.time.Instant.now() },
            on_pty_write = (bytes) -> {
                self._process.write(bytes);
            },
        )
    }

    function _drain_remaining_output(self) -> void throws never {
        let ended = collect_remaining_output(
            self._terminal,
            (timeout) -> { self._output.read_until(timeout) },
            () -> { baml.time.Instant.now() },
            on_pty_write = (bytes) -> {
                self._process.write(bytes);
            },
        );
        if (!ended) {
            log.warn(
                `the program exited but its terminal was still open after ${DRAIN_DURATION_MAX.to_milliseconds()}ms, so the final state may lack output from processes it left running`,
            );
        }
    }

    function _encode_terminal_snapshot(self) -> uint8array? throws never {
        self._terminal.encode_snapshot() catch (e) {
            let err: pty_ghostty.TerminalError => {
                if (!self._snapshot_failed) {
                    self._snapshot_failed = true;
                    log.warn(
                        `failed to encode terminal snapshot: ${err.message} (e.g. an escape sequence longer than ${SNAPSHOT_CONTINUATION_MAX_BYTES} bytes was unfinished); the trace has no screen for such states`,
                    );
                } else {
                    log.debug(`failed to encode terminal snapshot: ${err.message}`);
                }
                null
            },
        }
    }

    function _extract_state(
        self,
        exit_status: bombadil_schema.terminal.ProcessExitStatus?,
    ) -> root.state.TerminalState throws bombadil.driver.DriverError {
        let terminal_snapshot = self._encode_terminal_snapshot();
        let frame = self._terminal.capture_frame() catch (e) {
            let err: pty_ghostty.TerminalError =>
                throw bombadil.driver.DriverError.new(err.message),
        };
        let cursor = cursor_from_ghostty(frame.cursor());
        root.state.TerminalState {
            timestamp: baml.time.Instant.now(),
            frame: frame,
            scroll_offset: frame.scroll_offset(),
            cursor: cursor,
            exit_status: exit_status,
            last_action: self._last_action,
            terminal_snapshot: terminal_snapshot,
        }
    }

    function _check_hung(self) -> bombadil.driver.DriverError? throws never {
        let quiet_duration =
            _saturating_duration_since(baml.time.Instant.now(), self._last_output_at);
        if (quiet_duration.to_nanoseconds() <= HANG_QUIET_THRESHOLD.to_nanoseconds()) {
            return null;
        }
        let dropped_at = self._process.last_input_dropped() ?? return null;
        if ((dropped_at - self._last_output_at).to_nanoseconds() <= 0n) {
            return null;
        }
        let secs = bombadil.render.format_f64_1dp(_duration_to_secs_f64(quiet_duration));
        bombadil.driver.DriverError.new(
            `SUT appears hung: no output for ${secs}s and input has been dropped since`,
        )
    }

    implements bombadil.driver.InterfaceSession {
        type Action = root.state.TerminalAction;
        type ActionTemplate = root.state.TerminalActionTemplate;
        type State = root.state.TerminalState;

        function stall_timeout(self) -> baml.time.Duration {
            STALL_TIMEOUT
        }

        function terminate(self) -> void {
            self._process.kill();
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> bombadil.driver.DriverEvent<root.state.TerminalState>? {
            let received = self._drain_output(self._quiescence_timeout);
            let exit_status = self._process.exit_status() catch (e) {
                let err: bombadil.driver.DriverError =>
                    return bombadil.driver.DriverEventError { error: err },
            };
            if (exit_status != null) {
                self._drain_remaining_output();
            }
            if (received) {
                self._last_output_at = baml.time.Instant.now();
            }
            if let hung_err: bombadil.driver.DriverError = self._check_hung() {
                return bombadil.driver.DriverEventError { error: hung_err };
            }
            let state = self._extract_state(exit_status) catch (e) {
                let err: bombadil.driver.DriverError =>
                    return bombadil.driver.DriverEventError { error: err },
            };
            bombadil.driver.DriverEventStateChanged { state: state }
        }

        function apply(
            self,
            action: root.state.TerminalAction,
            state: root.state.TerminalState,
        ) -> void throws bombadil.driver.DriverError {
            match (action.kind) {
                let tt: root.state.TerminalActionTypeText => {
                    self._process.write(tt.text.to_utf8());
                },
                let r: root.state.TerminalActionResize => {
                    self._size = r.size;
                    self._terminal.resize(r.size.rows, r.size.columns) catch (e) {
                        let te: pty_ghostty.TerminalError =>
                            throw bombadil.driver.DriverError.new(te.message),
                    };
                    self._process.resize(r.size);
                },
                root.state.TerminalActionScrollUp => {
                    self._terminal.scroll_top() catch (e) {
                        let te: pty_ghostty.TerminalError =>
                            throw bombadil.driver.DriverError.new(te.message),
                    };
                },
                root.state.TerminalActionScrollDown => {
                    self._terminal.scroll_bottom() catch (e) {
                        let te: pty_ghostty.TerminalError =>
                            throw bombadil.driver.DriverError.new(te.message),
                    };
                },
                let c: root.state.TerminalActionClick => {
                    self._process.write(sgr_mouse_click_sequence(c.row, c.column).to_utf8());
                },
            }
            self._last_action = action;
        }

        function extract_snapshots(
            self,
            state: root.state.TerminalState,
            last_action: root.state.TerminalAction?,
        ) -> bombadil_schema.Snapshot[] throws bombadil.driver.DriverError {
            self._extractor.run_extractors(state)
        }

        function state_timestamp(self, state: root.state.TerminalState) -> baml.time.Instant {
            state.timestamp
        }
    }
}

// ============================================================================
// Ghostty -> Bombadil Schema Conversions
// ============================================================================

/// Converts a single `pty_ghostty.TerminalCell` into a `bombadil_schema.terminal.TerminalCell`.
function cell_from_ghostty(cell: pty_ghostty.TerminalCell) -> bombadil_schema.terminal.TerminalCell
    throws never
{
    match (cell) {
        let occ: pty_ghostty.OccupiedCell => bombadil_schema.terminal.TerminalCellOccupied {
            contents: occ.text,
            wide: occ.wide,
            style: style_from_ghostty(occ.style),
        },
        let empty: pty_ghostty.EmptyCell => bombadil_schema.terminal.TerminalCellEmpty {
            style: style_from_ghostty(empty.style),
        },
        let cont: pty_ghostty.ContinuationCell => bombadil_schema.terminal.TerminalCellContinuation {
            style: style_from_ghostty(cont.style),
        },
    }
}

/// Converts a `pty_ghostty.TerminalGrid` into a `bombadil_schema.terminal.TerminalGrid`.
function viewport_grid_from_ghostty(
    grid: pty_ghostty.TerminalGrid,
) -> bombadil_schema.terminal.TerminalGrid throws never {
    let size = bombadil_schema.terminal.TerminalSize {
        columns: grid.size.cols,
        rows: grid.size.rows,
    };
    let cells: bombadil_schema.terminal.TerminalCell[] = grid.cells.map(cell_from_ghostty);
    bombadil_schema.terminal.TerminalGrid.from_cells(size, cells)
}

/// Converts a `pty_ghostty.TerminalCursor` into a `bombadil_schema.terminal.TerminalCursor`.
function cursor_from_ghostty(
    cursor: pty_ghostty.TerminalCursor,
) -> bombadil_schema.terminal.TerminalCursor throws never {
    bombadil_schema.terminal.TerminalCursor {
        position: bombadil_schema.terminal.TerminalCursorPosition {
            column: cursor.col,
            row: cursor.row,
        },
        visible: cursor.visible,
        blinking: cursor.blinking,
        visual_style: cursor_visual_style_from_ghostty(cursor.visual_style),
        color: color_from_ghostty(cursor.color),
    }
}

/// Converts a `pty_ghostty.CellStyle` into a `bombadil_schema.terminal.TerminalStyle`.
function style_from_ghostty(value: pty_ghostty.CellStyle) -> bombadil_schema.terminal.TerminalStyle
    throws never
{
    bombadil_schema.terminal.TerminalStyle {
        foreground_color: color_from_ghostty(value.foreground),
        background_color: color_from_ghostty(value.background),
        underline_color: color_from_ghostty(value.underline_color),
        underline: underline_from_ghostty(value.underline),
        attributes: bombadil_schema.terminal.TerminalAttributes.from_bits_truncate(
            value.attributes.to_bitmask(),
        ),
    }
}

/// Converts a `pty_ghostty.TerminalColor` into a `bombadil_schema.terminal.TerminalColor`.
function color_from_ghostty(
    value: pty_ghostty.TerminalColor,
) -> bombadil_schema.terminal.TerminalColor throws never {
    match (value) {
        pty_ghostty.ColorNone => bombadil_schema.terminal.TerminalColorNone {},
        let p: pty_ghostty.ColorPalette =>
            bombadil_schema.terminal.TerminalColorPalette { index: p.index },
        let rgb: pty_ghostty.ColorRgb => bombadil_schema.terminal.TerminalColorRgb {
            r: rgb.r,
            g: rgb.g,
            b: rgb.b,
        },
    }
}

/// Converts a `pty_ghostty.UnderlineStyle` into a `bombadil_schema.terminal.TerminalUnderline`.
function underline_from_ghostty(
    value: pty_ghostty.UnderlineStyle,
) -> bombadil_schema.terminal.TerminalUnderline throws never {
    match (value) {
        pty_ghostty.UnderlineStyle.None => bombadil_schema.terminal.TerminalUnderline.None,
        pty_ghostty.UnderlineStyle.Single => bombadil_schema.terminal.TerminalUnderline.Single,
        pty_ghostty.UnderlineStyle.Double => bombadil_schema.terminal.TerminalUnderline.Double,
        pty_ghostty.UnderlineStyle.Curly => bombadil_schema.terminal.TerminalUnderline.Curly,
        pty_ghostty.UnderlineStyle.Dotted => bombadil_schema.terminal.TerminalUnderline.Dotted,
        pty_ghostty.UnderlineStyle.Dashed => bombadil_schema.terminal.TerminalUnderline.Dashed,
    }
}

/// Converts a `pty_ghostty.CursorVisualStyle` into a `bombadil_schema.terminal.TerminalCursorVisualStyle`.
function cursor_visual_style_from_ghostty(
    value: pty_ghostty.CursorVisualStyle,
) -> bombadil_schema.terminal.TerminalCursorVisualStyle throws never {
    match (value) {
        pty_ghostty.CursorVisualStyle.Bar => bombadil_schema.terminal.TerminalCursorVisualStyle.Bar,
        pty_ghostty.CursorVisualStyle.Block =>
            bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
        pty_ghostty.CursorVisualStyle.Underline =>
            bombadil_schema.terminal.TerminalCursorVisualStyle.Underline,
        pty_ghostty.CursorVisualStyle.BlockHollow =>
            bombadil_schema.terminal.TerminalCursorVisualStyle.BlockHollow,
        pty_ghostty.CursorVisualStyle.Unknown =>
            bombadil_schema.terminal.TerminalCursorVisualStyle.Unknown,
    }
}

// ============================================================================
// Unit & Property Tests (port of `driver.rs` `mod tests`)
// ============================================================================

const _U16_MAX: int = 65535;
const _VARIANT_COUNT: int = root.state.TERMINAL_ACTION_VARIANT_COUNT;

function _draw_u16_range(
    tc: hegel_test.TestCase,
    max_val: int = _U16_MAX,
) -> bombadil.render.RangeInclusive<int> throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let start = tc.draw(hegel_test.integers(0, max_val));
    let end = tc.draw(hegel_test.integers(start, max_val));
    bombadil.render.RangeInclusive.new(start, end)
}

function _draw_template(
    tc: hegel_test.TestCase,
    variant: int,
    max_text_len: int = _U16_MAX,
) -> root.state.TerminalActionTemplate throws hegel_test.Rejected | baml.errors.InvalidArgument {
    match (variant) {
        0 => root.state.TerminalActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                _draw_u16_range(tc, max_val = max_text_len),
            ),
        ),
        1 => root.state.TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
            columns: _draw_u16_range(tc),
            rows: _draw_u16_range(tc),
        }),
        2 => root.state.TerminalActionTemplate.click(_draw_u16_range(tc), _draw_u16_range(tc)),
        3 => root.state.TerminalActionTemplate.scroll_up(),
        _ => root.state.TerminalActionTemplate.scroll_down(),
    }
}

function _widen_u16_range(
    range: bombadil.render.RangeInclusive<int>,
) -> bombadil.render.RangeInclusive<int> throws never {
    let start = if (range.start > 0) {
        range.start - 1
    } else {
        0
    };
    let end = if (range.end < _U16_MAX) {
        range.end + 1
    } else {
        _U16_MAX
    };
    bombadil.render.RangeInclusive.new(start, end)
}

function _letter_entry(last_cp: int) -> bombadil.specification.generators.CharSetEntry
    throws never
{
    let range = bombadil.specification.generators.CharRange.try_from_range(
        0x61,
        last_cp,
    ) catch (e) {
        bombadil.specification.generators.CharRangeError => baml.sys.panic(e.message),
    };
    bombadil.specification.generators.CharSetEntry.range(range)
}

function _overlapping_templates_for(
    tmpl: root.state.TerminalActionTemplate,
) -> root.state.TerminalActionTemplate[] throws never {
    match (tmpl.kind) {
        root.state.TerminalActionTemplateTypeText => [
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.text(
                    bombadil.render.RangeInclusive.new(0, 64),
                ),
            ),
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.charset([_letter_entry(0x63)]),
            ),
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.charset([
                    _letter_entry(0x7A),
                    bombadil.specification.generators.CharSetEntry.literal("ab"),
                ]),
            ),
        ],
        let r: root.state.TerminalActionTemplateResize => [
            root.state.TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
                columns: _widen_u16_range(r.size.columns),
                rows: _widen_u16_range(r.size.rows),
            }),
        ],
        let c: root.state.TerminalActionTemplateClick => [
            root.state.TerminalActionTemplate.click(
                _widen_u16_range(c.row),
                _widen_u16_range(c.column),
            ),
        ],
        root.state.TerminalActionTemplateScrollUp | root.state.TerminalActionTemplateScrollDown =>
            [],
    }
}

function _draw_templates_with_overlaps(
    tc: hegel_test.TestCase,
) -> root.state.TerminalActionTemplate[] throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let templates: root.state.TerminalActionTemplate[] = [];
    let variant = 0;
    while (variant < _VARIANT_COUNT) {
        templates.push(_draw_template(tc, variant, max_text_len = 32));
        variant += 1;
    }
    let overlapping: root.state.TerminalActionTemplate[] = [];
    for (let tmpl in templates) {
        for (let extra in _overlapping_templates_for(tmpl)) {
            overlapping.push(extra);
        }
    }
    for (let extra in overlapping) {
        templates.push(extra);
    }
    let last = templates.length() - 1;
    while (last >= 1) {
        let other = tc.draw_silent(hegel_test.integers(0, last));
        let tmp = templates[last];
        templates[last] = templates[other];
        templates[other] = tmp;
        last -= 1;
    }
    tc.note(`templates: ${templates.length()}`);
    templates
}

function _draw_range_within(
    tc: hegel_test.TestCase,
    outer: bombadil.render.RangeInclusive<int>,
) -> bombadil.render.RangeInclusive<int> throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let start = tc.draw(hegel_test.integers(outer.start, outer.end));
    let end = tc.draw(hegel_test.integers(start, outer.end));
    bombadil.render.RangeInclusive.new(start, end)
}

function _draw_narrowed_template(
    tc: hegel_test.TestCase,
    tmpl: root.state.TerminalActionTemplate,
) -> root.state.TerminalActionTemplate throws hegel_test.Rejected | baml.errors.InvalidArgument {
    match (tmpl.kind) {
        let tt: root.state.TerminalActionTemplateTypeText => match (tt.text.kind) {
            let text_gen: bombadil.specification.generators.StringGeneratorText => root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.text(
                    _draw_range_within(tc, text_gen.length),
                ),
            ),
            _ => tmpl,
        },
        let r: root.state.TerminalActionTemplateResize => root.state.TerminalActionTemplate.resize(
            bombadil_schema.terminal.TerminalSizeOf {
                columns: _draw_range_within(tc, r.size.columns),
                rows: _draw_range_within(tc, r.size.rows),
            },
        ),
        let c: root.state.TerminalActionTemplateClick => root.state.TerminalActionTemplate.click(
            _draw_range_within(tc, c.row),
            _draw_range_within(tc, c.column),
        ),
        _ => tmpl,
    }
}

/// A stream with scheduled chunks and a monotonic virtual clock.
/// A read delivers the next due chunk or advances to its timeout.
class _TimedOutput {
    now: baml.time.Instant,
    chunks: (baml.time.Instant, root.pty.ReadResult)[],
    cursor: int,

    function from_bytes(chunks: (int, uint8array)[]) -> _TimedOutput throws never {
        let start = baml.time.Instant.now();
        let scheduled: (baml.time.Instant, root.pty.ReadResult)[] = chunks.map((entry) -> {
            let res: root.pty.ReadResult = pty_ghostty.PtyChunk { data: entry.1 };
            (
                start + baml.time.Duration.from_milliseconds(entry.0 + 0n),
                res,
            )
        });
        _TimedOutput {
            now: start,
            chunks: scheduled,
            cursor: 0,
        }
    }

    function has_remaining(self) -> bool throws never {
        self.cursor < self.chunks.length()
    }

    function read(self, timeout: baml.time.Duration) -> root.pty.ReadResult throws never {
        let until = self.now + timeout;
        if let front: (baml.time.Instant, root.pty.ReadResult) = self.chunks.at(self.cursor) {
            if ((front.0 - until).to_nanoseconds() <= 0n) {
                self.cursor += 1;
                self.now = front.0;
                return front.1;
            }
        }
        self.now = until;
        pty_ghostty.PtyEmpty {}
    }
}

function _screen_row0(terminal: pty_ghostty.GhosttyTerminal) -> string
    throws pty_ghostty.TerminalError
{
    let grid = viewport_grid_from_ghostty(terminal.snapshot().grid);
    root.js.row_text(grid, 0).trim_end()
}

function _full_screen(
    terminal: pty_ghostty.GhosttyTerminal,
) -> bombadil_schema.terminal.TerminalGrid throws pty_ghostty.TerminalError {
    viewport_grid_from_ghostty(terminal.snapshot().grid)
}

testset "driver" {
    test "templates_of_different_variants_have_different_keys" {
        hegel_test.hegel((tc) -> {
            let first_idx = tc.draw(hegel_test.integers(0, _VARIANT_COUNT - 1));
            let offset = tc.draw(hegel_test.integers(1, _VARIANT_COUNT - 1));
            let second_idx = (first_idx + offset) % _VARIANT_COUNT;
            let first = _draw_template(tc, first_idx);
            let second = _draw_template(tc, second_idx);
            let k1 = bombadil.model
                .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(first);
            let k2 = bombadil.model
                .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(second);
            assert.is_true(k1 != k2);
        });
        assert.is_true(true)
    }

    test "replayed_action_is_credited_to_the_template_that_generated_it" {
        hegel_test.hegel(
            (tc) -> {
                let seed = tc.draw(hegel_test.integers(0, 1_000_000));
                let templates = _draw_templates_with_overlaps(tc);
                let branches: (int, bombadil.tree.Tree<root.state.TerminalActionTemplate>)[] =
                    templates.map((t) -> { (1, bombadil.tree.Tree.leaf(t)) });
                let leaves = bombadil.tree.Tree.branch(branches).leaves();
                for (let tmpl in templates) {
                    let rng =
                        baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                    let picked = bombadil.model.Picked.generate<
                        root.state.TerminalAction,
                        root.state.TerminalActionTemplate,
                    >(tmpl, rng);
                    let recorded = bombadil.model.Recorded {
                        action: picked.action,
                        template: picked.template,
                    };
                    let accepted = bombadil.model
                        .accepting_key<
                            root.state.TerminalAction,
                            root.state.TerminalActionTemplate,
                        >(leaves, recorded);
                    let expected = bombadil.model
                        .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(
                            tmpl,
                        );
                    assert.equal(accepted, expected);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "templates_contain_their_narrowings" {
        hegel_test.hegel((tc) -> {
            let variant = tc.draw(hegel_test.integers(0, _VARIANT_COUNT - 1));
            let tmpl = _draw_template(tc, variant);
            let narrowed = _draw_narrowed_template(tc, tmpl);
            assert.is_true(tmpl.contains(narrowed));
        });
        assert.is_true(true)
    }

    test "templates_accept_the_actions_of_the_templates_they_contain" {
        hegel_test.hegel((tc) -> {
            let first = tc.draw(hegel_test.integers(0, _VARIANT_COUNT - 1));
            let containing = _draw_template(tc, first, max_text_len = 64);
            let contained = if (tc.draw(hegel_test.booleans())) {
                _draw_narrowed_template(tc, containing)
            } else {
                let second = tc.draw(hegel_test.integers(0, _VARIANT_COUNT - 1));
                _draw_template(tc, second, max_text_len = 64)
            };
            let seed = tc.draw(hegel_test.integers(0, 1_000_000));
            if (containing.contains(contained)) {
                let rng = baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                let action = contained.generate(rng);
                assert.is_true(containing.accepts(action));
            }
        });
        assert.is_true(true)
    }

    // Keys are recorded in traces, so a change here invalidates them.
    test "action_keys_are_pinned" {
        let templates: root.state.TerminalActionTemplate[] = [
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.text(
                    bombadil.render.RangeInclusive.new(1, 8),
                ),
            ),
            root.state.TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
                columns: bombadil.render.RangeInclusive.new(40, 120),
                rows: bombadil.render.RangeInclusive.new(10, 50),
            }),
            root.state.TerminalActionTemplate.click(
                bombadil.render.RangeInclusive.new(0, 23),
                bombadil.render.RangeInclusive.new(0, 79),
            ),
            root.state.TerminalActionTemplate.scroll_up(),
            root.state.TerminalActionTemplate.scroll_down(),
        ];
        let keys = templates.map((t) -> {
            bombadil.model
                .action_key<root.state.TerminalAction, root.state.TerminalActionTemplate>(t)
                .to_string()
        });
        assert.equal(keys, [
            "9432d62189972886",
            "92827768b588b6a2",
            "d660c22cb5624b1e",
            "85945a0874e9846a",
            "e809786b3eb1b325",
        ])
    }

    test "redraw_sampling" {
        let cases: ((int, uint8array)[], string, int)[] = [
            // Ordinary output still waits for the quiet gap.
            ([(0, b"PLAIN"), (20, b"LATE")], "PLAIN", 5),
            // A completed redraw is sampled before later output, without paying the quiet gap.
            (
                [
                    (0, "\u{001b}[?2026hFRAME\u{001b}[?2026l".to_utf8()),
                    (1, "\rLATER".to_utf8()),
                ],
                "FRAME",
                0,
            ),
            // The opening and closing sequences span chunks; the pause inside the hold is longer
            // than the five-millisecond gap.
            (
                [
                    (0, "\u{001b}[?20".to_utf8()),
                    (1, b"26hPART"),
                    (20, "\rFINAL\u{001b}[?202".to_utf8()),
                    (30, b"6l"),
                ],
                "FINAL",
                30,
            ),
            // One exact chunk ends a frame and opens the next redraw.
            (
                [
                    (
                        0,
                        "\u{001b}[?2026hFIRST\u{001b}[?2026l\u{001b}[?2026h\rPART".to_utf8(),
                    ),
                    (20, "\rFINAL\u{001b}[?2026l".to_utf8()),
                ],
                "FINAL",
                20,
            ),
            // A hold that is never released expires at the collection deadline, not at the quiet
            // gap or an unbounded wait.
            ([(0, "\u{001b}[?2026hSTUCK".to_utf8())], "STUCK", 1000),
        ];

        for (let entry in cases) {
            let (let chunks, let expected, let elapsed_ms) = entry;
            let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
            let output = _TimedOutput.from_bytes(chunks);
            let start = output.now;
            let received = collect_output(
                terminal,
                baml.time.Duration.from_milliseconds(5n),
                (timeout) -> { output.read(timeout) },
                () -> { output.now },
            );
            assert.is_true(received);
            assert.equal(_screen_row0(terminal), expected);
            assert.equal(
                output.now - start,
                baml.time.Duration.from_milliseconds(elapsed_ms + 0n),
            );
        }
        assert.equal(cases.length(), 5)
    }

    // After exit, all output up to EOF is read, whatever the gaps between
    // chunks, unless EOF comes after the deadline: then exactly the output
    // up to the deadline is read.
    test "remaining_output_is_read_to_eof_or_deadline" {
        let deadline_ms = 1000;
        let chunk_gen = hegel_test.tuples2(hegel_test.integers(0, 400), hegel_test.bytes(1, 16));
        hegel_test.hegel(
            (tc) -> {
                let chunks = tc.draw(hegel_test.lists(chunk_gen, 0, 12));
                let end_gap = tc.draw(hegel_test.optional(hegel_test.integers(0, 400)));

                let start = baml.time.Instant.now();
                let at = 0;
                let schedule: (baml.time.Instant, root.pty.ReadResult)[] = [];
                for (let entry in chunks) {
                    at += entry.0;
                    let res: root.pty.ReadResult = pty_ghostty.PtyChunk { data: entry.1 };
                    schedule.push((start + baml.time.Duration.from_milliseconds(at + 0n), res));
                }
                let end_at: int? = if let gap: int = end_gap {
                    let e = at + gap;
                    schedule.push(
                        (
                            start + baml.time.Duration.from_milliseconds(e + 0n),
                            pty_ghostty.PtyEnded {},
                        ),
                    );
                    e
                } else {
                    null
                };

                let output = _TimedOutput {
                    now: start,
                    chunks: schedule,
                    cursor: 0,
                };
                let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
                let ended = collect_remaining_output(
                    terminal,
                    (timeout) -> { output.read(timeout) },
                    () -> { output.now },
                );

                let ended_in_time = if let e: int = end_at {
                    e <= deadline_ms
                } else {
                    false
                };
                assert.equal(ended, ended_in_time);
                let stop = if (ended_in_time) {
                    end_at ?? deadline_ms
                } else {
                    deadline_ms
                };
                assert.equal(
                    output.now - start,
                    baml.time.Duration.from_milliseconds(stop + 0n),
                );

                let expected = pty_ghostty.GhosttyTerminal.new(2, 10);
                let acc = 0;
                for (let entry in chunks) {
                    acc += entry.0;
                    if (acc <= stop) {
                        expected.feed(entry.1);
                    }
                }
                assert.equal(_full_screen(terminal), _full_screen(expected));
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "redraw_completion_does_not_leak_into_next_state" {
        let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
        let output = _TimedOutput.from_bytes([
            (0, "\u{001b}[?2026hFIRST\u{001b}[?2026l".to_utf8()),
            (1, "\rSECOND".to_utf8()),
            (3, b"!"),
        ]);
        for (let expected in ["FIRST", "SECOND!"]) {
            collect_output(
                terminal,
                baml.time.Duration.from_milliseconds(5n),
                (timeout) -> { output.read(timeout) },
                () -> { output.now },
            );
            assert.equal(_screen_row0(terminal), expected);
        }
        assert.is_true(true)
    }

    test "continuous_output_does_not_extend_deadline" {
        let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
        let chunks: (int, uint8array)[] = [];
        let i = 0;
        while (i < 300) {
            chunks.push((i * 4, b"x"));
            i += 1;
        }
        let output = _TimedOutput.from_bytes(chunks);
        let start = output.now;
        collect_output(
            terminal,
            baml.time.Duration.from_milliseconds(5n),
            (timeout) -> { output.read(timeout) },
            () -> { output.now },
        );
        assert.equal(output.now - start, baml.time.Duration.from_seconds(1n));
        assert.is_true(output.has_remaining())
    }

    test "sgr_mouse_click_sequence_is_one_based" {
        assert.equal(
            sgr_mouse_click_sequence(0, 0),
            "\u{001b}[<0;1;1M\u{001b}[<0;1;1m",
        );
        assert.equal(
            sgr_mouse_click_sequence(4, 9),
            "\u{001b}[<0;10;5M\u{001b}[<0;10;5m",
        )
    }

    test "color_from_ghostty_all_variants" {
        assert.equal(
            color_from_ghostty(pty_ghostty.ColorNone {}),
            bombadil_schema.terminal.TerminalColorNone {},
        );
        assert.equal(
            color_from_ghostty(pty_ghostty.ColorPalette { index: 196 }),
            bombadil_schema.terminal.TerminalColorPalette { index: 196 },
        );
        assert.equal(
            color_from_ghostty(pty_ghostty.ColorRgb {
                r: 12,
                g: 34,
                b: 56,
            }),
            bombadil_schema.terminal.TerminalColorRgb {
                r: 12,
                g: 34,
                b: 56,
            },
        )
    }

    test "underline_from_ghostty_all_variants" {
        assert.equal(
            underline_from_ghostty(pty_ghostty.UnderlineStyle.None),
            bombadil_schema.terminal.TerminalUnderline.None,
        );
        assert.equal(
            underline_from_ghostty(pty_ghostty.UnderlineStyle.Single),
            bombadil_schema.terminal.TerminalUnderline.Single,
        );
        assert.equal(
            underline_from_ghostty(pty_ghostty.UnderlineStyle.Double),
            bombadil_schema.terminal.TerminalUnderline.Double,
        );
        assert.equal(
            underline_from_ghostty(pty_ghostty.UnderlineStyle.Curly),
            bombadil_schema.terminal.TerminalUnderline.Curly,
        );
        assert.equal(
            underline_from_ghostty(pty_ghostty.UnderlineStyle.Dotted),
            bombadil_schema.terminal.TerminalUnderline.Dotted,
        );
        assert.equal(
            underline_from_ghostty(pty_ghostty.UnderlineStyle.Dashed),
            bombadil_schema.terminal.TerminalUnderline.Dashed,
        )
    }

    test "cursor_visual_style_from_ghostty_all_variants" {
        assert.equal(
            cursor_visual_style_from_ghostty(pty_ghostty.CursorVisualStyle.Bar),
            bombadil_schema.terminal.TerminalCursorVisualStyle.Bar,
        );
        assert.equal(
            cursor_visual_style_from_ghostty(pty_ghostty.CursorVisualStyle.Block),
            bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
        );
        assert.equal(
            cursor_visual_style_from_ghostty(pty_ghostty.CursorVisualStyle.Underline),
            bombadil_schema.terminal.TerminalCursorVisualStyle.Underline,
        );
        assert.equal(
            cursor_visual_style_from_ghostty(pty_ghostty.CursorVisualStyle.BlockHollow),
            bombadil_schema.terminal.TerminalCursorVisualStyle.BlockHollow,
        );
        assert.equal(
            cursor_visual_style_from_ghostty(pty_ghostty.CursorVisualStyle.Unknown),
            bombadil_schema.terminal.TerminalCursorVisualStyle.Unknown,
        )
    }

    test "style_from_ghostty_preserves_all_attribute_bits" {
        let converted = style_from_ghostty(pty_ghostty.CellStyle {
            foreground: pty_ghostty.ColorPalette { index: 3 },
            background: pty_ghostty.ColorRgb { r: 1, g: 2, b: 3 },
            underline_color: pty_ghostty.ColorNone {},
            underline: pty_ghostty.UnderlineStyle.Double,
            attributes: pty_ghostty.CellAttributes {
                bold: true,
                italic: true,
                blink: true,
                inverse: true,
                strikethrough: true,
                dim: true,
                invisible: true,
                overline: true,
            },
        });
        assert.is_true(converted.attributes.is_all());
        assert.equal(
            converted.underline,
            bombadil_schema.terminal.TerminalUnderline.Double,
        )
    }

    test "cursor_and_viewport_grid_from_ghostty_roundtrip" {
        let terminal = pty_ghostty.GhosttyTerminal.new(2, 6);
        terminal.feed("hi\u{001b}[2;4H".to_utf8());
        let snap = terminal.snapshot();
        let cursor = cursor_from_ghostty(snap.cursor);
        let grid = viewport_grid_from_ghostty(snap.grid);
        assert.equal(cursor.position.row, 1);
        assert.equal(cursor.position.column, 3);
        assert.equal(root.js.row_text(grid, 0), "hi    ")
    }

    test "collect_output_forwards_pty_write_responses" {
        let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
        // DSR cursor position query: Ghostty responds with `\x1b[1;4R`.
        let output = _TimedOutput.from_bytes([(0, "abc\u{001b}[6n".to_utf8())]);
        let replies: uint8array[] = [];
        let received = collect_output(
            terminal,
            baml.time.Duration.from_milliseconds(5n),
            (timeout) -> { output.read(timeout) },
            () -> { output.now },
            on_pty_write = (bytes) -> {
                replies.push(bytes);
            },
        );
        assert.is_true(received);
        assert.equal(replies.length(), 1);
        assert.equal(replies[0], "\u{001b}[1;4R".to_utf8())
    }

    test "collect_output_returns_false_on_empty_or_eof" {
        let terminal = pty_ghostty.GhosttyTerminal.new(2, 10);
        let now = baml.time.Instant.now();
        let received_eof = collect_output(
            terminal,
            baml.time.Duration.from_milliseconds(5n),
            (timeout) -> { pty_ghostty.PtyEnded {} },
            () -> { now },
        );
        assert.is_true(!received_eof);

        let received_empty = collect_output(
            terminal,
            baml.time.Duration.from_milliseconds(5n),
            (timeout) -> { pty_ghostty.PtyEmpty {} },
            () -> { now },
        );
        assert.is_true(!received_empty)
    }

    test "terminal_driver_new_rejects_missing_spec_file" {
        let err_msg = {
            TerminalDriver.new(
                bombadil.specification.verifier.Specification.new(
                    "/nonexistent/does-not-exist-spec.ts",
                ),
                TerminalProgramOptions {
                    size: bombadil_schema.terminal.TerminalSize {
                        columns: 80,
                        rows: 24,
                    },
                    scrollback_lines_max: 100,
                    quiescence_timeout: baml.time.Duration.from_milliseconds(10n),
                    program: "sh",
                    arguments: [],
                },
            );
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(err_msg, "bundle failed")
    }
}
