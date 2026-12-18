// `bombadil trace`: show the states of a binary trace.
// Port of `lib/bombadil-cli/src/trace.rs`.

const _USIZE_MAX_EXCLUSIVE: int = 9223372036854775807;

class _TempFileCounter {
    count: int,
}

const _TEMP_FILES_CREATED: _TempFileCounter = _TempFileCounter { count: 0 };

/// Error raised by `bombadil trace` commands.
class TraceCliError {
    message: string,
    io_kind: string?,

    function new(message: string) -> TraceCliError throws never {
        TraceCliError {
            message: message,
            io_kind: null,
        }
    }

    function with_io_kind(message: string, io_kind: string) -> TraceCliError throws never {
        TraceCliError {
            message: message,
            io_kind: io_kind,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// States to show, by half-open index range `[start, end)`.
class StateRange {
    start: int,
    end: int,
}

/// CLI options for `bombadil trace`.
class TraceArgs {
    trace_path: string,
    state: StateRange?,
    json: bool,
    screen: bool,
    color: bool,
    screenshots: string?,
    drop_excluded: bool,

    function new(trace_path: string) -> TraceArgs throws never {
        TraceArgs {
            trace_path: trace_path,
            state: null,
            json: false,
            screen: false,
            color: false,
            screenshots: null,
            drop_excluded: false,
        }
    }
}

/// How many screenshots `--screenshots` wrote, and how many were already there.
class Extracted {
    written: int,
    skipped: int,

    function default() -> Extracted throws never {
        Extracted {
            written: 0,
            skipped: 0,
        }
    }
}

/// Mutable container for tracking `Extracted` once extraction starts.
class ExtractedSlot {
    value: Extracted?,
}

class ScreenshotExtracted {
    file: string,
    written: bool,
    /// `null` when format is known (`png` / `jpeg`); `UnknownFormatNone` when
    /// no format was recorded; `UnknownFormatNamed` when an unknown format string was recorded.
    unknown_format: UnknownFormat?,
}

class UnknownFormatNamed {
    format: string,
}

class UnknownFormatNone {}

type UnknownFormat = UnknownFormatNamed | UnknownFormatNone;

class ScreenshotMissing {}

type Screenshot = ScreenshotExtracted | ScreenshotMissing;

/// Formats a `Screenshot` extraction note for text output.
function format_screenshot(shot: Screenshot) -> string throws never {
    match (shot) {
        ScreenshotMissing => "(no screenshot: none was recorded)",
        let ex: ScreenshotExtracted => {
            let already = if (!ex.written) {
                " (already there)"
            } else {
                ""
            };
            let fmt_note = match (ex.unknown_format) {
                null => "",
                UnknownFormatNone => " (no format recorded)",
                let named: UnknownFormatNamed => ` (unknown format ${quoted(named.format)})`,
            };
            `screenshot: ${printable(ex.file)}${already}${fmt_note}`
        },
    }
}

/// Parses a single state index (`4`) or exclusive range (`40..50`, `40..`, `..50`).
function parse_state_range(value: string) -> StateRange throws TraceCliError {
    if let sep: int = value.index_of("..") {
        let start_str = value.slice(0, sep);
        let end_str = value.slice(sep + 2, value.length());
        let start = if (!start_str) {
            0
        } else {
            _parse_state_index(start_str)
        };
        let end = if (!end_str) {
            _USIZE_MAX_EXCLUSIVE
        } else {
            _parse_state_index(end_str)
        };
        if (start >= end) {
            throw TraceCliError.new(`empty state range \`${value}\` (the end is exclusive)`);
        }
        return StateRange {
            start: start,
            end: end,
        };
    }
    let idx = _parse_state_index(value);
    if (idx >= _USIZE_MAX_EXCLUSIVE) {
        throw TraceCliError.new(`invalid state index \`${value}\``);
    }
    StateRange {
        start: idx,
        end: idx + 1,
    }
}

function _parse_state_index(text: string) -> int throws TraceCliError {
    let val = parse_json_u64(text) ?? throw TraceCliError.new(`invalid state index \`${text}\``);
    let as_int = val.to_int() catch (_) {
        baml.errors.InvalidArgument => throw TraceCliError.new(`invalid state index \`${text}\``),
    };
    if (as_int < 0) {
        throw TraceCliError.new(`invalid state index \`${text}\``);
    }
    as_int
}

/// Builds the `clap.Command` for `bombadil trace`.
function trace_command() -> clap.Command throws never {
    let state_parser: clap.ValueParserFn = (raw: string) -> string {
        let _ = parse_state_range(raw) catch (e) {
            let te: TraceCliError => throw clap.ValueParseError {
                message: te.message,
            },
        };
        raw
    };
    clap.Command.new("trace")
        .about("Show the states of a binary trace file (any filename)")
        .arg(
            clap.Arg.new("trace_path")
                .required(true)
                .value_name("TRACE_PATH")
                .help("Trace FILE to read (any filename, not a directory)"),
        )
        .arg(
            clap.Arg.new("state")
                .long("state")
                .value_name("INDEX|START..END")
                .value_parser(state_parser)
                .help(
                    "Only show this state, or a range of states such as `40..50` (from 40 up to but not including 50), `40..` or `..50`",
                ),
        )
        .arg(
            clap.Arg.new("json")
                .long("json")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Print one JSON object per state: its index, metadata and payload size, with --screen its screen (a string, or null without one), and with --screenshots the file its screenshot is in, if it has one",
                ),
        )
        .arg(
            clap.Arg.new("screen")
                .long("screen")
                .action(clap.ArgAction.SetTrue)
                .help("Show each state's screen (terminal traces)"),
        )
        .arg(
            clap.Arg.new("color")
                .long("color")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Show screens with their colors and styles, as ANSI escape sequences (implies --screen)",
                ),
        )
        .arg(
            clap.Arg.new("screenshots")
                .long("screenshots")
                .value_name("DIRECTORY")
                .help(
                    "Write the screenshot of each state shown into this directory, as `<index>.<format>` (browser or external traces), or `<index>.bin` for a format other than png and jpeg. A file already there is left as it is if it holds the same screenshot, and refused otherwise",
                ),
        )
        .arg(
            clap.Arg.new("drop_excluded")
                .long("drop-excluded")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "With --json, leave the snapshots the specification excludes from the state key out of each state's metadata",
                ),
        )
}

/// Extracts `TraceArgs` from parsed `clap.ArgMatches`.
function args_from_matches(matches: clap.ArgMatches) -> TraceArgs throws TraceCliError {
    let trace_path = matches.get_one_required("trace_path") catch (e) {
        let ia: baml.errors.InvalidArgument => throw TraceCliError.new(ia.message),
    };
    let state: StateRange? = if let raw: string = matches.get_one("state") {
        parse_state_range(raw)
    } else {
        null
    };
    TraceArgs {
        trace_path: trace_path,
        state: state,
        json: matches.get_flag("json"),
        screen: matches.get_flag("screen"),
        color: matches.get_flag("color"),
        screenshots: matches.get_one("screenshots"),
        drop_excluded: matches.get_flag("drop_excluded"),
    }
}

/// Writer targeting stdout, used by `run`.
class _StdoutWriter {
    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int throws baml.errors.Io {
            let text = string.from_utf8(data) catch (e) {
                baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
            };
            baml.io.print(text);
            data.length()
        }

        function flush(self) -> null throws never {
            null
        }
    }
}

/// Executes `bombadil trace` writing to stdout and printing any `--screenshots`
/// summary to stderr.
function run(args: TraceArgs) -> void throws TraceCliError {
    let extracted = ExtractedSlot { value: null };
    let out = _StdoutWriter {};
    let err: TraceCliError? = {
        show_into(args, out, extracted);
        null
    } catch (e) {
        let te: TraceCliError => if (is_broken_pipe(te)) { null } else { te },
    };
    if let summary: string = extraction_summary(args, extracted.value) {
        baml.io.eprintln(summary);
    }
    if let real_err: TraceCliError = err {
        throw real_err;
    }
}

/// Returns `true` when `err` represents a broken pipe (e.g. `bombadil trace | head`).
function is_broken_pipe(err: TraceCliError) -> bool throws never {
    if (err.io_kind == "broken_pipe") {
        return true;
    }
    let lower = err.message.to_lower_case();
    lower.includes("broken pipe") || lower.includes("os error 32)")
}

/// What `--screenshots` did once extraction started, or `null` if it never started.
function extraction_summary(args: TraceArgs, extracted: Extracted?) -> string? throws never {
    let directory = args.screenshots ?? return null;
    let ex = extracted ?? return null;
    let written = if (ex.written == 1) {
        "1 screenshot"
    } else {
        `${ex.written} screenshots`
    };
    let skipped = if (ex.skipped == 1) {
        "1 was"
    } else {
        `${ex.skipped} were`
    };
    `${written} written to ${printable(directory)}, ${skipped} already there`
}

/// Streaming reader of raw UTF-8 JSON metadata states from an open trace file.
class _RawState {
    index: int,
    metadata_raw: string,
    payload: uint8array?,
    payload_location: bombadil_trace.PayloadLocation?,
    payload_length: int?,
}

class _TraceStream {
    records: bombadil_trace.record.RecordReader,
    keep_payloads: bool,
    states_read: int,
    ended: bool,
    pending_meta: string?,
    pending_rec_idx: int,
    error_bytes: uint8array?,

    function new(file: baml.fs.File, keep_payloads: bool) -> _TraceStream throws never {
        _TraceStream {
            records: bombadil_trace.record.RecordReader.new(file),
            keep_payloads: keep_payloads,
            states_read: 0,
            ended: false,
            pending_meta: null,
            pending_rec_idx: 0,
            error_bytes: null,
        }
    }

    function next_state(self) -> _RawState? throws TraceCliError {
        while (!self.ended) {
            let rec = self.records.next_record(self.keep_payloads) catch (e) {
                let te: bombadil_trace.TraceError => throw TraceCliError.new(te.to_string()),
            };
            let raw_rec = rec ?? {
                if (self.pending_meta != null) {
                    log.warn(
                        `trace ends before the payload of state ${self.states_read}; reading up to that state`,
                    );
                }
                self.ended = true;
                return null;
            };
            if let state: _RawState = self._process_record(raw_rec) {
                return state;
            }
        }
        null
    }

    function _process_record(self, raw_rec: bombadil_trace.record.RawRecord) -> _RawState?
        throws TraceCliError
    {
        if (raw_rec.tag == bombadil_trace.tag.END) {
            _handle_end_tag(
                self.records,
                raw_rec,
                self.pending_meta,
                self.states_read,
                self.pending_rec_idx,
            );
            self.ended = true;
            return null;
        }
        if (raw_rec.tag == bombadil_trace.tag.ERROR) {
            self.error_bytes = raw_rec.payload;
            return null;
        }
        let is_state_tag = raw_rec.tag == bombadil_trace.tag.STATE
            || raw_rec.tag == bombadil_trace.tag.STATE_WITH_PAYLOAD
            || raw_rec.tag == bombadil_trace.tag.STATE_PAYLOAD;
        if (!is_state_tag) {
            if ((raw_rec.tag & bombadil_trace.tag.OPTIONAL) != 0) {
                return null;
            }
            throw TraceCliError.new(
                `unsupported tag ${raw_rec.tag} in trace record ${raw_rec.index}`,
            );
        }
        let step = _advance_raw_state(
            raw_rec,
            self.pending_meta,
            self.pending_rec_idx,
            self.states_read,
        );
        self.pending_meta = step.next_pending;
        self.pending_rec_idx = step.next_pending_rec;
        if let completed: _RawState = step.completed {
            self.states_read += 1;
            return completed;
        }
        null
    }
}

function _emit_trailing_error(
    args: TraceArgs,
    out: baml.io.Write,
    err_raw: uint8array,
    external: bool,
) -> void throws TraceCliError {
    let err_json = string.from_utf8(err_raw) catch (e) {
        baml.errors.InvalidArgument =>
            throw TraceCliError.new(`invalid error record in trace: ${e.message}`),
    };
    if (args.json) {
        _write_line(out, escape_json_line(err_json));
    } else {
        _write_error_record(out, err_json, external);
    }
}

/// Reads states from `trace_path` and writes formatted output to `out`.
/// Records screenshot extraction counts in `extracted_slot`.
function show_into(args: TraceArgs, out: baml.io.Write, extracted_slot: ExtractedSlot) -> void
    throws TraceCliError
{
    let show_screen = args.screen || args.color;
    let trace_path = args.trace_path;

    // Open once so screenshots are read from the exact file whose states are read,
    // even if another trace is renamed over `trace_path` meanwhile.
    let opened = baml.fs.open(trace_path, "r") catch (e) {
        baml.errors.Io | baml.errors.InvalidArgument =>
            throw TraceCliError.new(`failed to open trace file ${trace_path}: ${e.to_string()}`),
    };
    defer {
        opened.close() catch (_) {
            baml.errors.Io => {},
        };
    }

    let driver = bombadil_trace.envelope.read_envelope(opened) catch (e) {
        let te: bombadil_trace.TraceError =>
            throw TraceCliError.new(`failed to read ${trace_path}: ${te.to_string()}`),
    };
    _validate_trace_flags(args, show_screen, driver);
    let external = driver is bombadil_trace.TraceDriverExternal;

    let extracted: Extracted? = if (args.screenshots != null) {
        let ex = Extracted.default();
        extracted_slot.value = ex;
        ex
    } else {
        null
    };

    let stream = _TraceStream.new(opened, show_screen);
    let range = args.state
        ?? StateRange {
            start: 0,
            end: _USIZE_MAX_EXCLUSIVE,
        };

    if (!args.json) {
        _write_line(out, `${driver} trace`);
    }

    let start_time: bigint? = null;
    while (stream.states_read < range.end) {
        let state = stream.next_state() ?? break;
        let time = read_timestamp(state.metadata_raw);
        if (start_time == null && time != null) {
            start_time = time;
        }
        if (state.index < range.start) {
            continue;
        }
        _emit_state(
            args,
            show_screen,
            trace_path,
            opened,
            out,
            extracted,
            state,
            time,
            start_time,
            external,
        );
    }

    if (stream.ended) {
        if let err_raw: uint8array = stream.error_bytes {
            _emit_trailing_error(args, out, err_raw, external);
        }
    }

    if (args.state != null && stream.states_read <= range.start) {
        let noun = if (stream.states_read == 1) {
            "state"
        } else {
            "states"
        };
        throw TraceCliError.new(
            `no state ${range.start} in a trace of ${stream.states_read} ${noun}`,
        );
    }
}

class _StateStep {
    completed: _RawState?,
    next_pending: string?,
    next_pending_rec: int,
}

function _advance_raw_state(
    raw_rec: bombadil_trace.record.RawRecord,
    pending_meta: string?,
    pending_rec_idx: int,
    states_read: int,
) -> _StateStep throws TraceCliError {
    if (
        raw_rec.tag == bombadil_trace.tag.STATE
            || raw_rec.tag == bombadil_trace.tag.STATE_WITH_PAYLOAD
    ) {
        if (pending_meta != null) {
            throw TraceCliError.new(
                `state ${states_read} in trace record ${pending_rec_idx} is missing its payload (trace record ${raw_rec.index} is another state)`,
            );
        }
        let meta_text = string.from_utf8(raw_rec.payload ?? b"") catch (e) {
            baml.errors.InvalidArgument => throw TraceCliError.new(
                `invalid state in trace record ${raw_rec.index}: ${e.message}`,
            ),
        };
        if (raw_rec.tag == bombadil_trace.tag.STATE) {
            return _StateStep {
                completed: _RawState {
                    index: states_read,
                    metadata_raw: meta_text,
                    payload: null,
                    payload_location: null,
                    payload_length: null,
                },
                next_pending: null,
                next_pending_rec: 0,
            };
        }
        return _StateStep {
            completed: null,
            next_pending: meta_text,
            next_pending_rec: raw_rec.index,
        };
    }

    let meta_text = pending_meta
        ?? throw TraceCliError.new(
            `state payload without a state expecting one in trace record ${raw_rec.index}`,
        );
    _StateStep {
        completed: _RawState {
            index: states_read,
            metadata_raw: meta_text,
            payload: raw_rec.payload,
            payload_location: raw_rec.location,
            payload_length: raw_rec.payload_length,
        },
        next_pending: null,
        next_pending_rec: 0,
    }
}

function _handle_end_tag(
    records: bombadil_trace.record.RecordReader,
    raw_rec: bombadil_trace.record.RawRecord,
    pending_meta: string?,
    states_read: int,
    pending_rec_idx: int,
) -> void throws TraceCliError {
    if (pending_meta != null) {
        throw TraceCliError.new(
            `state ${states_read} in trace record ${pending_rec_idx} is missing its payload (trace record ${raw_rec.index} is the end)`,
        );
    }
    if (raw_rec.payload_length != 0) {
        throw TraceCliError.new(
            `invalid end of trace in trace record ${raw_rec.index} (it has a payload)`,
        );
    }
    records.expect_end() catch (e) {
        let te: bombadil_trace.TraceError => throw TraceCliError.new(te.to_string()),
    };
}

function _validate_trace_flags(
    args: TraceArgs,
    show_screen: bool,
    driver: bombadil_trace.TraceDriver,
) -> void throws TraceCliError {
    if (show_screen && !(driver is bombadil_trace.TraceDriverTerminal)) {
        throw TraceCliError.new("--screen only applies to terminal traces");
    }
    let external = driver is bombadil_trace.TraceDriverExternal;
    if (args.screenshots != null && !(driver is bombadil_trace.TraceDriverBrowser) && !external) {
        throw TraceCliError.new("--screenshots only applies to browser or external traces");
    }
    if (args.drop_excluded && !args.json) {
        throw TraceCliError.new("--drop-excluded only applies with --json");
    }
}

function _emit_state(
    args: TraceArgs,
    show_screen: bool,
    trace_path: string,
    opened: baml.fs.File,
    out: baml.io.Write,
    extracted: Extracted?,
    state: _RawState,
    time: bigint?,
    start_time: bigint?,
    external: bool,
) -> void throws TraceCliError {
    let screen: string[]? = if (show_screen) {
        if let snapshot: uint8array = state.payload {
            let scroll_offset = read_scroll_offset(state.metadata_raw);
            if (args.json && !args.color) {
                render_screen(snapshot, scroll_offset, false)
            } else {
                printable_screen(snapshot, scroll_offset, args.color)
            }
        } else {
            null
        }
    } else {
        null
    };

    let screenshot: Screenshot? = if let dir: string = args.screenshots {
        if let ex: Extracted = extracted {
            extract_screenshot(trace_path, opened, dir, state, ex, external)
        } else {
            null
        }
    } else {
        null
    };

    if (args.json) {
        let line = _format_json_state_line(args, show_screen, state, screen, screenshot);
        _write_line(out, escape_json_line(line));
    } else {
        _write_text_state(out, state, time, start_time, external);
        if let lines: string[] = screen {
            for (let line in lines) {
                _write_line(out, `       | ${line}`);
            }
        } else if (show_screen) {
            _write_line(out, "       (no screen: no terminal snapshot was recorded)");
        }
        if let shot: Screenshot = screenshot {
            _write_line(out, `       ${format_screenshot(shot)}`);
        }
    }
}

function _format_json_state_line(
    args: TraceArgs,
    show_screen: bool,
    state: _RawState,
    screen: string[]?,
    screenshot: Screenshot?,
) -> string throws TraceCliError {
    let meta_part = if (args.drop_excluded) {
        without_excluded_snapshots(state.metadata_raw)
    } else {
        state.metadata_raw
    };
    let payload_part = match (state.payload_length) {
        let len: int => `${len}`,
        null => "null",
    };
    let parts: string[] = [
        `{"index":${state.index},"metadata":${meta_part},"payload_bytes":${payload_part}`,
    ];
    if (show_screen) {
        let screen_val: string? = match (screen) {
            let lines: string[] => lines.join("\n"),
            null => null,
        };
        let encoded = baml.json.stringify(screen_val) catch (e) {
            baml.json.SerializationError => throw TraceCliError.new(e.message),
        };
        parts.push(`,"screen":${encoded}`);
    }
    if let ex: ScreenshotExtracted = screenshot {
        let encoded_file = baml.json.stringify(ex.file) catch (e) {
            baml.json.SerializationError => throw TraceCliError.new(e.message),
        };
        parts.push(`,"screenshot_file":${encoded_file}`);
    }
    parts.push("}");
    parts.join("")
}

function _write_text_state(
    out: baml.io.Write,
    state: _RawState,
    time: bigint?,
    start_time: bigint?,
    external: bool,
) -> void throws TraceCliError {
    let elapsed = _format_elapsed(time, start_time);
    let metadata = read_metadata(state.metadata_raw);
    let action = match (metadata) {
        null => `(unexpected metadata) ${printable(state.metadata_raw)}`,
        let parsed: ParsedMetadata => match (parsed.action_raw) {
            let raw_act: string if raw_act.trim() != "null" || (external && state.index > 0) =>
                describe_action(raw_act),
            _ => "(initial state)",
        },
    };
    let idx_col = _pad_right(`${state.index}`, 5);
    let elapsed_col = _pad_left(elapsed, 10);
    let payload_suffix = match (state.payload_length) {
        let len: int => `  (${format_bytes(len)} payload)`,
        null => "",
    };
    _write_line(
        out,
        `#${idx_col} ${elapsed_col}  ${action}${payload_suffix}`,
    );

    if let parsed: ParsedMetadata = metadata {
        if let url: string = read_browser_state(state.metadata_raw).url {
            _write_line(out, `       url: ${quoted(url)}`);
        }
        if (parsed.violations.length() > 0) {
            let quoted_viols = parsed.violations.map((v) -> { quoted(v) }).join(", ");
            _write_line(out, `       violated: ${quoted_viols}`);
        }
    }
}

function _write_error_record(out: baml.io.Write, json: string, external: bool) -> void
    throws TraceCliError
{
    let members = parse_json_object_members(json);
    let parsed_err = if let ms: JsonMember[] = members {
        _parse_error_record_members(ms)
    } else {
        null
    };
    match (parsed_err) {
        null => _write_line(out, `(unexpected error record) ${printable(json)}`),
        let rec: _ParsedErrorRecord => match (rec.action_raw) {
            let act: string if act.trim() != "null" || (external && rec.has_action_template_key) => _write_line(
                out,
                `end                ${describe_action(act)}: no state followed, ${printable(rec.error_text)}`,
            ),
            _ => _write_line(out, `end                ${printable(rec.error_text)}`),
        },
    }
}

class _ParsedErrorRecord {
    action_raw: string?,
    has_action_template_key: bool,
    error_text: string,
}

function _parse_error_record_members(members: JsonMember[]) -> _ParsedErrorRecord? throws never {
    let action_raw: string? = null;
    let has_action_template_key = false;
    let error_raw: string? = null;
    for (let m in members) {
        if (m.name == "action") {
            action_raw = m.raw_value;
        } else if (m.name == "action_template_key") {
            has_action_template_key = m.raw_value.trim() != "null";
        } else if (m.name == "error") {
            error_raw = m.raw_value;
        }
    }
    let err_json_str = error_raw ?? return null;
    let err_json = baml.json.parse(err_json_str) catch (_) {
        baml.json.ParseError => return null,
    };
    let step_err = bombadil.model.step_error_from_json(err_json) catch (_) {
        baml.json.DecodeError => return null,
    };
    _ParsedErrorRecord {
        action_raw: action_raw,
        has_action_template_key: has_action_template_key,
        error_text: step_err.to_string(),
    }
}

function _bytes_start_with(bytes: uint8array, prefix: uint8array) -> bool throws never {
    let plen = prefix.length();
    if (bytes.length() < plen) {
        return false;
    }
    let i = 0;
    while (i < plen) {
        if (bytes[i] != prefix[i]) {
            return false;
        }
        i += 1;
    }
    true
}

function extract_screenshot(
    trace_path: string,
    trace_file: baml.fs.File,
    directory: string,
    state: _RawState,
    extracted: Extracted,
    external: bool,
) -> Screenshot throws TraceCliError {
    let location = state.payload_location ?? return ScreenshotMissing {};
    let screenshot = bombadil_trace.read_payload_from(trace_file, location) catch (e) {
        let te: bombadil_trace.TraceError =>
            throw TraceCliError.new(`failed to read ${trace_path}: ${te.to_string()}`),
    };
    let format: string? = if (external) {
        if (_bytes_start_with(screenshot, b"\x89PNG\r\n\x1a\n")) {
            "png"
        } else if (_bytes_start_with(screenshot, b"\xff\xd8\xff")) {
            "jpeg"
        } else {
            null
        }
    } else {
        read_browser_state(state.metadata_raw).screenshot
    };
    let format_info: (string, UnknownFormat?) = match (format) {
        let fmt: string if root.browser_trace.screenshot_media_type(fmt) != null => (fmt, null),
        let fmt: string => ("bin", UnknownFormatNamed { format: fmt }),
        null => ("bin", UnknownFormatNone {}),
    };
    let (let extension, let unknown_format) = format_info;

    baml.fs.mkdir(directory, baml.fs.MkdirOptions { recursive: true }) catch (e) {
        let io: baml.errors.Io =>
            throw TraceCliError.new(`failed to create ${directory}: ${io.message}`),
    };
    let file = baml.path.join([directory, `${state.index}.${extension}`]);
    let differs = `${file} already exists and differs from the screenshot of state ${state.index}; remove it or choose another directory`;

    let written = match (holds(file, screenshot)) {
        true => false,
        false => throw TraceCliError.new(differs),
        null => if (create_file(file, screenshot)) {
            true
        } else {
            match (holds(file, screenshot)) {
                true => false,
                _ => throw TraceCliError.new(differs),
            }
        },
    };
    if (written) {
        extracted.written += 1;
    } else {
        extracted.skipped += 1;
    }
    ScreenshotExtracted {
        file: file,
        written: written,
        unknown_format: unknown_format,
    }
}

/// Checks whether `file` is a regular file (never a symlink, directory, or FIFO)
/// holding `data`. Returns `null` if no entry exists at `file`.
function holds(file: string, data: uint8array) -> bool? throws TraceCliError {
    if (_is_symlink(file)) {
        throw TraceCliError.new(`${file} exists and isn't a regular file`);
    }
    let meta = baml.fs.metadata(file) catch (e) {
        let io: baml.errors.Io => {
            if (_is_not_found(io)) {
                return null;
            }
            throw TraceCliError.new(`failed to read ${file}: ${io.message}`);
        },
    };
    if (!meta.is_file) {
        throw TraceCliError.new(`${file} exists and isn't a regular file`);
    }
    let existing_size = baml.fs.size(file) catch (e) {
        let io: baml.errors.Io => throw TraceCliError.new(`failed to read ${file}: ${io.message}`),
    };
    if (existing_size != data.length()) {
        return false;
    }
    let handle = baml.fs.open(file, "r") catch (e) {
        let io: baml.errors.Io => throw TraceCliError.new(`failed to read ${file}: ${io.message}`),
        let ia: baml.errors.InvalidArgument =>
            throw TraceCliError.new(`failed to read ${file}: ${ia.message}`),
    };
    defer {
        handle.close() catch (_) {
            baml.errors.Io => {},
        };
    }
    let offset = 0;
    let total = data.length();
    while (true) {
        let chunk = handle.read(65536) catch (e) {
            let io: baml.errors.Io =>
                throw TraceCliError.new(`failed to read ${file}: ${io.message}`),
        };
        let bytes = chunk ?? return offset == total;
        let n = bytes.length();
        if (n == 0) {
            return offset == total;
        }
        if (offset + n > total || bytes != data.slice(offset, offset + n)) {
            return false;
        }
        offset += n;
    }
}

/// Creates `file` holding `data`, unless a file already exists there: returns
/// whether it created the file. Writes to a temporary sibling first and links
/// atomically so `file` is never observed partially written.
function create_file(file: string, data: uint8array) -> bool throws TraceCliError {
    let directory = baml.path.parent(file) ?? ".";
    let dir_effective = if (!directory) { "." } else { directory };
    let name = _file_name_of(file);
    let pid = baml.sys.pid();

    let (let temp_path, let temp_file) = _create_temp_sibling(dir_effective, name, pid, file);
    defer {
        baml.fs.remove(temp_path) catch (_) {
            baml.errors.Io => {},
        };
    }

    let write_err: string? = {
        temp_file.write(data);
        temp_file.flush();
        temp_file.close();
        null
    } catch (e) {
        let io: baml.errors.Io => {
            temp_file.close() catch (_) {
                baml.errors.Io => {},
            };
            io.message
        },
    };
    if let werr: string = write_err {
        throw TraceCliError.new(`failed to write ${file}: ${werr}`);
    }

    // Atomically link `temp_path` -> `file` without replacing an existing target.
    let res = baml.sys.run("ln", args = [temp_path, file], capture_output = true) catch (e) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument =>
            throw TraceCliError.new(`failed to write ${file}: ${e.to_string()}`),
    };
    if (res.ok()) {
        return true;
    }
    let stderr_text = res.stderr.to_string();
    let stderr_lower = stderr_text.to_lower_case();
    if (stderr_lower.includes("file exists") || stderr_lower.includes("already exists")) {
        return false;
    }
    throw TraceCliError.new(`failed to write ${file}: ${stderr_text.trim()}`);
}

function _create_temp_sibling(
    directory: string,
    name: string,
    pid: int,
    target_file: string,
) -> (string, baml.fs.File) throws TraceCliError {
    let attempt = 0;
    while (attempt < 64) {
        let n = baml.sync.atomic(_TEMP_FILES_CREATED, () -> int {
            let cur = _TEMP_FILES_CREATED.count;
            _TEMP_FILES_CREATED.count += 1;
            cur
        });
        let temp_path = baml.path.join([directory, `.${name}.${pid}.${n}.tmp`]);
        let exists = baml.fs.exists(temp_path) catch (e) {
            let io: baml.errors.Io =>
                throw TraceCliError.new(`failed to write ${target_file}: ${io.message}`),
        };
        if (exists) {
            attempt += 1;
            continue;
        }
        let handle = baml.fs.open(temp_path, "w") catch (e) {
            let io: baml.errors.Io =>
                throw TraceCliError.new(`failed to write ${target_file}: ${io.message}`),
            let ia: baml.errors.InvalidArgument =>
                throw TraceCliError.new(`failed to write ${target_file}: ${ia.message}`),
        };
        return (temp_path, handle);
    }
    throw TraceCliError.new(
        `failed to write ${target_file}: temporary file name conflict`,
    );
}

/// Renders a terminal snapshot screen as lines of printable text, optionally
/// preserving ANSI SGR styling sequences.
function printable_screen(snapshot: uint8array, scroll_offset: int?, color: bool) -> string[]
    throws TraceCliError
{
    let plain = render_screen(snapshot, scroll_offset, false);
    if (!color) {
        return plain.map((line) -> { printable(line) });
    }
    let styled = render_screen(snapshot, scroll_offset, true);
    if (styled.length() != plain.length()) {
        throw TraceCliError.new("failed to render terminal snapshot: rows differ with color");
    }
    let out: string[] = [];
    let i = 0;
    while (i < plain.length()) {
        out.push(printable_styled(plain[i], styled[i]));
        i += 1;
    }
    out
}

/// Preserves SGR sequences (`ESC [ ... m`) from `styled`, escapes everything
/// else via `printable`, and appends a reset if needed. Falls back to plain
/// `printable` if `plain` itself contains ESC.
function printable_styled(plain: string, styled: string) -> string throws never {
    if (plain.includes("\u{001b}")) {
        return printable(plain);
    }
    let out: string[] = [];
    let styles = false;
    let pos = 0;
    let n = styled.length();
    while (pos < n) {
        let rest = styled.slice(pos, n);
        if let sgr: string = sgr_prefix(rest) {
            out.push(sgr);
            styles = true;
            pos += sgr.length();
        } else {
            let ch = styled.at(pos) ?? "";
            out.push(printable(ch));
            pos += 1;
        }
    }
    let line = out.join("");
    if (styles && !line.ends_with("\u{001b}[0m") && !line.ends_with("\u{001b}[m")) {
        return `${line}\u{001b}[0m`;
    }
    line
}

/// Returns the leading SGR sequence (`ESC [ <digits/;/:>* m`) of `text`, if any.
function sgr_prefix(text: string) -> string? throws never {
    if (!text.starts_with("\u{001b}[")) {
        return null;
    }
    let i = 2;
    let n = text.length();
    while (i < n) {
        let cp = text.code_point_at(i) ?? return null;
        if ((cp >= 0x30 && cp <= 0x39) || cp == 0x3b || cp == 0x3a) {
            i += 1;
            continue;
        }
        return if (cp == 0x6d) {
            text.slice(0, i + 1)
        } else {
            null
        };
    }
    null
}

function render_screen(snapshot: uint8array, scroll_offset: int?, color: bool) -> string[]
    throws TraceCliError
{
    bombadil_terminal.trace.render_screen(snapshot, scroll_offset, color) catch (e) {
        let te: bombadil_terminal.trace.TerminalTraceError => throw TraceCliError.new(te.message),
    }
}

/// Formats a byte count as `N B`, `X.X KB`, `X.X MB`, or `X.X GB`.
function format_bytes(bytes: int) -> string throws never {
    if (bytes < 1024) {
        return `${bytes} B`;
    }
    let size = bytes * 1.0 / 1024.0;
    if (size < 1024.0) {
        return `${bombadil.render.format_f64_1dp(size)} KB`;
    }
    let mb = size / 1024.0;
    if (mb < 1024.0) {
        return `${bombadil.render.format_f64_1dp(mb)} MB`;
    }
    `${bombadil.render.format_f64_1dp(mb / 1024.0)} GB`
}

// --- Formatting & I/O helpers ---

function _write_line(out: baml.io.Write, line: string) -> void throws TraceCliError {
    out.write(`${line}\n`) catch (e) {
        let io: baml.errors.Io => {
            let kind = _classify_io_kind(io.message);
            if let k: string = kind {
                throw TraceCliError.with_io_kind(io.message, k);
            }
            throw TraceCliError.new(io.message);
        },
    };
}

function _classify_io_kind(message: string) -> string? throws never {
    let lower = message.to_lower_case();
    if (lower.includes("broken pipe") || lower.includes("os error 32)")) {
        return "broken_pipe";
    }
    if (lower.includes("storagefull") || lower.includes("no space left")) {
        return "storage_full";
    }
    null
}

function _format_elapsed(time: bigint?, start_time: bigint?) -> string throws never {
    let t = time ?? return "?";
    let s = start_time ?? return "?";
    let diff_us = t - s;
    let sign = if (diff_us < 0n) { "-" } else { "+" };
    let abs_us = if (diff_us < 0n) {
        0n - diff_us
    } else {
        diff_us
    };
    // Round half-to-even / half-up to milliseconds (3 decimal places of seconds).
    let millis = (abs_us + 500n) / 1000n;
    let secs = millis / 1000n;
    let sub_ms = (millis % 1000n).to_string();
    let padded_ms = `${"0".repeat(3 - sub_ms.length())}${sub_ms}`;
    `${sign}${secs}.${padded_ms}s`
}

function _pad_left(text: string, width: int) -> string throws never {
    if (text.length() >= width) {
        text
    } else {
        `${" ".repeat(width - text.length())}${text}`
    }
}

function _pad_right(text: string, width: int) -> string throws never {
    if (text.length() >= width) {
        text
    } else {
        `${text}${" ".repeat(width - text.length())}`
    }
}

function _is_symlink(path: string) -> bool throws never {
    if (baml.sys.platform() == "windows") {
        return false;
    }
    let res = baml.sys.run("test", args = ["-L", path], capture_output = true) catch (_) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => return false,
    };
    res.ok()
}

function _is_not_found(err: baml.errors.Io) -> bool throws never {
    let lower = err.message.to_lower_case();
    lower.includes("no such file or directory")
        || lower.includes("os error 2)")
        || lower.includes("cannot find the file")
}

function _file_name_of(path: string) -> string throws never {
    let trimmed = path;
    while (trimmed.length() > 1 && trimmed.ends_with("/")) {
        trimmed = trimmed.slice(0, trimmed.length() - 1);
    }
    if let idx: int = trimmed.last_index_of("/") {
        trimmed.slice(idx + 1, trimmed.length())
    } else {
        trimmed
    }
}
