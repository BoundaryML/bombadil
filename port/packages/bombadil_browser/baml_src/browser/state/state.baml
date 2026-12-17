// Browser state capture: runtime coverage, navigation history, console entries,
// exceptions, pending screenshots, performance resources, and CSS media queries.
// Port of `lib/bombadil-browser/src/browser/state.rs`.

/// Error raised while capturing or interacting with `BrowserState`.
class StateError {
    message: string,

    function new(message: string) -> StateError throws never {
        StateError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Monotonic generation counter for captured browser states.
class Generation {
    value: int,

    function new(value: int) -> Generation throws never {
        Generation { value: value }
    }

    function default() -> Generation throws never {
        Generation { value: 0 }
    }

    function next(self) -> Generation throws never {
        Generation {
            value: self.value + 1,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `${self.value}`
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.value == other.value
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.value.hash(state);
            null
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.value.cmp(other.value)
        }
    }
}

type EdgeIndex = int;

type EdgeBucket = int;

/// Edge and basic-block coverage collected during a state capture.
class Coverage {
    edges_new: (EdgeIndex, EdgeBucket)[],
    /// IDs of the blocks run since the previous capture (sorted).
    branches: int[],
}

class NavigationEntry {
    id: int,
    title: string,
    url: baml.url.Url,
}

class NavigationHistory {
    back: NavigationEntry[],
    current: NavigationEntry,
    forward: NavigationEntry[],
}

class ExceptionRemoteObject {
    type_name: string,
    subtype: string?,
    class_name: string?,
    description: string?,
    value: baml.json.json,
}

class CallFrame {
    name: string,
    line: int,
    column: int,
    url: string,
}

class Exception {
    exception_id: int,
    timestamp: bombadil_schema.Time?,
    text: string,
    line: int,
    column: int,
    url: string?,
    remote_object: ExceptionRemoteObject?,
    stacktrace: CallFrame[]?,

    function from_exception_details(
        details: cdp_protocol.js_protocol.runtime.ExceptionDetails,
        timestamp: bombadil_schema.Time?,
    ) -> Exception throws never {
        let remote_obj: ExceptionRemoteObject? = match (details.exception) {
            let obj: cdp_protocol.js_protocol.runtime.RemoteObject => ExceptionRemoteObject {
                type_name: _remote_type_debug_name(obj.type_),
                subtype: match (obj.subtype) {
                    let st: cdp_protocol.js_protocol.runtime.RemoteObjectSubtype =>
                        _remote_subtype_debug_name(st),
                    null => null,
                },
                class_name: obj.class_name,
                description: obj.description,
                value: obj.value,
            },
            null => null,
        };
        let frames: CallFrame[]? = match (details.stack_trace) {
            let st: cdp_protocol.js_protocol.runtime.StackTrace => st.call_frames.map((frame) -> {
                CallFrame {
                    name: frame.function_name,
                    line: frame.line_number,
                    column: frame.column_number,
                    url: frame.url,
                }
            }),
            null => null,
        };
        Exception {
            exception_id: details.exception_id,
            timestamp: timestamp,
            text: details.text,
            line: details.line_number,
            column: details.column_number,
            url: details.url,
            remote_object: remote_obj,
            stacktrace: frames,
        }
    }
}

function _capitalize_first(s: string) -> string throws never {
    if (!s) {
        return s;
    }
    `${s.slice(0, 1).to_upper_case()}${s.slice(1, s.length())}`
}

function _remote_type_debug_name(t: cdp_protocol.js_protocol.runtime.RemoteObjectType) -> string
    throws never
{
    _capitalize_first(t)
}

function _remote_subtype_debug_name(
    st: cdp_protocol.js_protocol.runtime.RemoteObjectSubtype,
) -> string throws never {
    match (st) {
        "typedarray" => "Typedarray",
        "arraybuffer" => "Arraybuffer",
        "dataview" => "Dataview",
        "webassemblymemory" => "Webassemblymemory",
        "wasmvalue" => "Wasmvalue",
        "trustedtype" => "Trustedtype",
        _ => _capitalize_first(st),
    }
}

/// How many frames we keep of one entry's stack.
const CONSOLE_STACK_FRAMES_MAX: int = 32;

/// How many frames we keep in one state for each level. Entries logged after
/// that are kept without their stack. Otherwise a page that logs errors in a
/// loop would make every state huge.
const CONSOLE_STACK_FRAMES_STATE_MAX: int = 256;

enum ConsoleEntryLevel {
    Warning,
    Error,
}

function console_entry_level_as_str(level: ConsoleEntryLevel) -> string throws never {
    match (level) {
        ConsoleEntryLevel.Warning => "warning",
        ConsoleEntryLevel.Error => "error",
    }
}

class ConsoleEntry {
    timestamp: bombadil_schema.Time,
    level: ConsoleEntryLevel,
    args: baml.json.json[],
    stack_trace: CallFrame[]?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let frames_json: baml.json.json = match (self.stack_trace) {
                let frames: CallFrame[] => baml.json.from(frames),
                null => null,
            };
            {
                "timestamp": baml.json.from(self.timestamp),
                "level": console_entry_level_as_str(self.level),
                "args": self.args,
                "stackTrace": frames_json,
            }
        }
    }
}

function console_stack_trace(
    stack_trace: cdp_protocol.js_protocol.runtime.StackTrace,
) -> CallFrame[] throws never {
    let frames = stack_trace.call_frames;
    let limit = if (frames.length() < CONSOLE_STACK_FRAMES_MAX) {
        frames.length()
    } else {
        CONSOLE_STACK_FRAMES_MAX
    };
    frames.slice(0, limit).map((frame) -> {
        CallFrame {
            name: frame.function_name,
            line: frame.line_number,
            column: frame.column_number,
            url: frame.url,
        }
    })
}

/// Bounded collection of console entries per state, capping retained stack frames per level.
class ConsoleEntries {
    entries: ConsoleEntry[],
    _stack_frames: int[],

    function default() -> ConsoleEntries throws never {
        ConsoleEntries {
            entries: [],
            _stack_frames: [0, 0],
        }
    }

    function push(self, entry: ConsoleEntry) -> void throws never {
        let stored = entry;
        if let frames: CallFrame[] = entry.stack_trace {
            let level_idx = match (entry.level) {
                ConsoleEntryLevel.Warning => 0,
                ConsoleEntryLevel.Error => 1,
            };
            let total = self._stack_frames[level_idx] + frames.length();
            if (total > CONSOLE_STACK_FRAMES_STATE_MAX) {
                stored = ConsoleEntry {
                    ...entry,
                    stack_trace: null,
                };
            } else {
                self._stack_frames[level_idx] = total;
            }
        }
        self.entries.push(stored);
    }

    function clear(self) -> void throws never {
        self.entries = [];
        self._stack_frames = [0, 0];
    }

    function len(self) -> int throws never {
        self.entries.length()
    }

    function as_slice(self) -> ConsoleEntry[] throws never {
        self.entries
    }
}

enum ScreenshotFormat {
    Png,
    Jpeg,
}

function screenshot_format_extension(fmt: ScreenshotFormat) -> string throws never {
    match (fmt) {
        ScreenshotFormat.Png => "png",
        ScreenshotFormat.Jpeg => "jpeg",
    }
}

function screenshot_format_to_capture(
    fmt: ScreenshotFormat,
) -> cdp_protocol.browser_protocol.page.CaptureScreenshotFormat throws never {
    match (fmt) {
        ScreenshotFormat.Png => "png",
        ScreenshotFormat.Jpeg => "jpeg",
    }
}

function screenshot_format_to_headless(
    fmt: ScreenshotFormat,
) -> cdp_protocol.browser_protocol.headless_experimental.ScreenshotParamsFormat throws never {
    match (fmt) {
        ScreenshotFormat.Png => "png",
        ScreenshotFormat.Jpeg => "jpeg",
    }
}

function screenshot_format_to_screencast(
    fmt: ScreenshotFormat,
) -> cdp_protocol.browser_protocol.page.StartScreencastFormat throws never {
    match (fmt) {
        ScreenshotFormat.Png => "png",
        ScreenshotFormat.Jpeg => "jpeg",
    }
}

class Screenshot {
    format: ScreenshotFormat,
    data: uint8array,

    implements baml.ToString {
        function to_string(self) -> string {
            `Screenshot { format: ${self.format}, data: [${self.data.length()} bytes] }`
        }
    }
}

class _ScreenshotReady {
    screenshot: Screenshot,
}

class _ScreenshotFailed {
    error: StateError,
}

type _ScreenshotOutcome = _ScreenshotReady | _ScreenshotFailed;

/// Either an already-captured screenshot or an in-flight capture resolved once on first read.
class PendingScreenshot {
    _outcome: _ScreenshotOutcome?,
    _capture: (() -> Screenshot throws StateError)?,
    _lock: baml.sync.Semaphore,

    function ready(screenshot: Screenshot) -> PendingScreenshot throws never {
        let sem = baml.sync.Semaphore.new(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        PendingScreenshot {
            _outcome: _ScreenshotReady {
                screenshot: screenshot,
            },
            _capture: null,
            _lock: sem,
        }
    }

    function capturing(capture: () -> Screenshot throws StateError) -> PendingScreenshot
        throws never
    {
        let sem = baml.sync.Semaphore.new(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        PendingScreenshot {
            _outcome: null,
            _capture: capture,
            _lock: sem,
        }
    }

    function get(self) -> Screenshot throws StateError {
        let cached = baml.sync.atomic(self, () -> _ScreenshotOutcome? { self._outcome });
        if let out: _ScreenshotOutcome = cached {
            return _unwrap_screenshot_outcome(out);
        }

        let outcome = self._lock.with(() -> _ScreenshotOutcome {
            let rechecked = baml.sync.atomic(self, () -> _ScreenshotOutcome? { self._outcome });
            if let existing: _ScreenshotOutcome = rechecked {
                return existing;
            }
            let fn_opt = baml.sync.atomic(self, () -> (() -> Screenshot throws StateError)? {
                let f = self._capture;
                self._capture = null;
                f
            });
            let computed: _ScreenshotOutcome = match (fn_opt) {
                null => _ScreenshotFailed {
                    error: StateError.new("capturing screenshot: capture closure already consumed"),
                },
                let capture_fn => ({
                    _ScreenshotReady {
                        screenshot: capture_fn(),
                    }
                } catch (e) {
                    StateError => _ScreenshotFailed {
                        error: StateError.new(`capturing screenshot: ${e.message}`),
                    },
                }),
            };
            baml.sync.atomic(self, () -> void {
                self._outcome = computed;
            });
            computed
        });
        _unwrap_screenshot_outcome(outcome)
    }

    function wait(self) -> void throws StateError {
        self.get();
    }
}

function _unwrap_screenshot_outcome(outcome: _ScreenshotOutcome) -> Screenshot throws StateError {
    match (outcome) {
        let ok: _ScreenshotReady => ok.screenshot,
        let err: _ScreenshotFailed => throw err.error,
    }
}

class Resources {
    js_heap_used: int,
    js_heap_total: int,
    dom_nodes: int,
    documents: int,
    js_event_listeners: int,
    layout_objects: int,
    timestamp: float,
    thread_time: float,
    task_duration: float,
    script_duration: float,

    function from_metrics(metrics: cdp_protocol.browser_protocol.performance.Metric[]) -> Resources
        throws never
    {
        let get = (name: string) -> float {
            let i = metrics.length() - 1;
            while (i >= 0) {
                if (metrics[i].name == name) {
                    return metrics[i].value;
                }
                i -= 1;
            }
            0.0
        };
        let to_u64_int = (v: float) -> int {
            if (!v.is_finite() || v <= 0.0) {
                0
            } else {
                v.itrunc() catch (_) {
                    baml.errors.InvalidArgument => 0,
                }
            }
        };
        Resources {
            js_heap_used: to_u64_int(get("JSHeapUsedSize")),
            js_heap_total: to_u64_int(get("JSHeapTotalSize")),
            dom_nodes: to_u64_int(get("Nodes")),
            documents: to_u64_int(get("Documents")),
            js_event_listeners: to_u64_int(get("JSEventListeners")),
            layout_objects: to_u64_int(get("LayoutObjects")),
            timestamp: get("Timestamp"),
            thread_time: get("ThreadTime"),
            task_duration: get("TaskDuration"),
            script_duration: get("ScriptDuration"),
        }
    }

    /// Main-thread CPU utilization between two snapshots, as 0.0–1.0.
    function cpu_utilization(self, previous: Resources) -> float throws never {
        let wall = self.timestamp - previous.timestamp;
        if (wall <= 0.0) {
            return 0.0;
        }
        let ratio = (self.thread_time - previous.thread_time) / wall;
        if (ratio < 0.0) {
            0.0
        } else if (ratio > 1.0) {
            1.0
        } else {
            ratio
        }
    }
}

class MediaExpression {
    feature: string,
    value: float,
    unit: string,
    pixels: float?,
}

class MediaQuery {
    text: string,
    active: bool,
    expressions: MediaExpression[],

    /// One entry per distinct query text, sorted by text.
    function from_medias(medias: cdp_protocol.browser_protocol.css.CssMedia[]) -> MediaQuery[]
        throws never
    {
        let queries: MediaQuery[] = [];
        for (let media in medias) {
            if (!media.text) {
                continue;
            }
            let active = false;
            let expressions: MediaExpression[] = [];
            if let list: cdp_protocol.browser_protocol.css.MediaQuery[] = media.media_list {
                for (let q in list) {
                    if (q.active) {
                        active = true;
                    }
                    for (let expr in q.expressions) {
                        expressions.push(MediaExpression {
                            feature: expr.feature,
                            value: expr.value,
                            unit: expr.unit,
                            pixels: expr.computed_length,
                        });
                    }
                }
            }
            queries.push(MediaQuery {
                text: media.text,
                active: active,
                expressions: expressions,
            });
        }

        queries.sort_by((a, b) -> { a.text.cmp(b.text) });
        let deduped: MediaQuery[] = [];
        for (let q in queries) {
            if let last: MediaQuery = deduped.at(deduped.length() - 1) {
                if (last.text == q.text) {
                    if (q.active) {
                        last.active = true;
                    }
                    continue;
                }
            }
            deduped.push(q);
        }
        deduped
    }
}

class _RuntimeStateSnapshot {
    url: string,
    title: string,
    content_type: string,
    edges_new: (EdgeIndex, EdgeBucket)[],
    branches: int[],
}

function _capture_runtime_state_expression() -> string throws never {
    let ns = root.instrumentation.NAMESPACE;
    let hits = root.instrumentation.HITS;
    let hits_cache = root.instrumentation.HITS_CACHE;
    let edges_curr = root.instrumentation.EDGES_CURRENT;
    let edges_prev = root.instrumentation.EDGES_PREVIOUS;
    `
        (() => {
            const snapshot = (edgesNew, branches) => ({
                url: window.location.href,
                title: document.title,
                content_type: document.contentType,
                edges_new: edgesNew,
                branches,
            });
            const coverage = window.${ns};
            if (!coverage) return snapshot([], []);

            const branches = Array.from(coverage.${hits});
            coverage.${hits}.clear();
            coverage.${hits_cache}.fill(-1);

            function bucket(hits) {
                if (hits <= 3) return hits;
                let msb = 0;
                let n = hits;
                while (n > 0) {
                    n = n >> 1;
                    msb++;
                }
                return Math.min(msb + 1, 8);
            }

            const differences = [];
            for (let edge = 0; edge < coverage.${edges_curr}.length; edge++) {
                const current = bucket(coverage.${edges_curr}[edge]);
                coverage.${edges_curr}[edge] = current;

                if (current !== coverage.${edges_prev}[edge]) {
                    differences.push([edge, current]);
                }
            }

            const reusable = coverage.${edges_prev};
            coverage.${edges_prev} = coverage.${edges_curr};
            reusable.fill(0);
            coverage.${edges_curr} = reusable;

            return snapshot(differences, branches);
        })()
    `
}

/// Snapshot of browser state captured while paused at a debugger call frame.
class BrowserState {
    _connection: cdp.Connection,
    _session_id: cdp_protocol.browser_protocol.target.SessionId,
    _call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId,

    generation: Generation,
    timestamp: baml.time.Instant,
    url: baml.url.Url,
    title: string,
    content_type: string,
    console_entries: ConsoleEntries,
    navigation_history: NavigationHistory,
    exceptions: Exception[],
    coverage: Coverage,
    screenshot: PendingScreenshot,
    resources: Resources,
    media_queries: MediaQuery[],
    hashes: map<string, bigint>,

    implements bombadil.driver.RunState {
        function timestamp(self) -> bombadil_schema.Time {
            bombadil_schema.Time.from_system_time(self.timestamp)
        }

        function hashes(self) -> map<string, bigint> {
            self.hashes
        }
    }

    function current(
        connection: cdp.Connection,
        session_id: cdp_protocol.browser_protocol.target.SessionId,
        call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId,
        console_entries: ConsoleEntries,
        exceptions: Exception[],
        screenshot: PendingScreenshot,
        generation: Generation,
    ) -> BrowserState throws StateError {
        let runtime_pending = root.browser.evaluation.request_expression_in_debugger(
            connection,
            session_id,
            call_frame_id,
            _capture_runtime_state_expression(),
        ) catch (e) {
            root.browser.evaluation.EvaluationError =>
                throw StateError.new(`requesting capture runtime state: ${e}`),
        };

        let nav_pending = connection.request(
            cdp_protocol.browser_protocol.page.GetNavigationHistoryParams {},
            session_id = session_id,
        ) catch (e) {
            cdp.CdpError => throw StateError.new(`requesting capture navigation history: ${e}`),
        };

        let media_pending = connection.request(
            cdp_protocol.browser_protocol.css.GetMediaQueriesParams {},
            session_id = session_id,
        ) catch (e) {
            cdp.CdpError => throw StateError.new(`requesting capture media queries: ${e}`),
        };

        let runtime_returns = runtime_pending.wait() catch (e) {
            cdp.CdpError => throw StateError.new(`evaluating capture runtime state: ${e}`),
        };
        let runtime_state = root.browser.evaluation
            .parse_expression_response<_RuntimeStateSnapshot>(runtime_returns) catch (e) {
                root.browser.evaluation.EvaluationError =>
                    throw StateError.new(`parsing capture runtime state: ${e}`),
            };

        let nav_result = nav_pending.wait() catch (e) {
            cdp.CdpError => throw StateError.new(`reading capture navigation history: ${e}`),
        };
        let media_result = media_pending.wait() catch (e) {
            cdp.CdpError => throw StateError.new(`reading capture media queries: ${e}`),
        };
        let perf_result = connection.send(
            cdp_protocol.browser_protocol.performance.GetMetricsParams {},
            session_id = session_id,
        ) catch (e) {
            cdp.CdpError => throw StateError.new(`reading capture performance metrics: ${e}`),
        };

        let url = baml.url.parse(runtime_state.url) catch (e) {
            baml.url.Error => throw StateError.new(e.to_string()),
        };

        let nav_history = _build_navigation_history(nav_result);
        let branches = [...runtime_state.branches];
        branches.sort_by((a, b) -> { a.cmp(b) });

        BrowserState {
            _connection: connection,
            _session_id: session_id,
            _call_frame_id: call_frame_id,
            generation: generation,
            timestamp: baml.time.Instant.now(),
            url: url,
            title: runtime_state.title,
            content_type: runtime_state.content_type,
            console_entries: console_entries,
            navigation_history: nav_history,
            exceptions: exceptions,
            coverage: Coverage {
                edges_new: runtime_state.edges_new,
                branches: branches,
            },
            screenshot: screenshot,
            resources: Resources.from_metrics(perf_result.metrics),
            media_queries: MediaQuery.from_medias(media_result.medias),
            hashes: {},
        }
    }

    function evaluate_script(self, script: string) -> void throws StateError {
        root.browser.evaluation.evaluate_script_in_debugger(
            self._connection,
            self._session_id,
            self._call_frame_id,
            script,
        ) catch (e) {
            root.browser.evaluation.EvaluationError => throw StateError.new(e.message),
        };
    }

    function evaluate_function_call<Output>(
        self,
        function_expression: string,
        arguments: baml.json.json[],
    ) -> Output throws StateError {
        root.browser.evaluation.evaluate_function_call_in_debugger<Output>(
            self._connection,
            self._session_id,
            self._call_frame_id,
            function_expression,
            arguments,
        ) catch (e) {
            root.browser.evaluation.EvaluationError => throw StateError.new(e.message),
        }
    }
}

function _build_navigation_history(
    nav_result: cdp_protocol.browser_protocol.page.GetNavigationHistoryReturns,
) -> NavigationHistory throws never {
    let entries = nav_result.entries.map((entry) -> {
        let parsed = baml.url.parse(entry.url) catch (e) {
            baml.url.Error => baml.sys.panic(
                `url from getNavigationHistory doesn't parse: ${e.to_string()}`,
            ),
        };
        NavigationEntry {
            id: entry.id,
            title: entry.title,
            url: parsed,
        }
    });
    let index = nav_result.current_index;
    let is_real = (entry: NavigationEntry) -> bool { entry.url.as_str() != "about:blank" };
    let back = entries.slice(0, index).filter(is_real);
    let current =
        entries.at(index) ?? baml.sys.panic("current navigation entry missing from history");
    let forward = entries.slice(index + 1, entries.length()).filter(is_real);
    NavigationHistory {
        back: back,
        current: current,
        forward: forward,
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/browser/state.rs)
// ============================================================================

function _levels_gen() -> hegel_test.Generator<ConsoleEntryLevel> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> ConsoleEntryLevel {
        if (tc.draw(hegel_test.booleans())) {
            ConsoleEntryLevel.Error
        } else {
            ConsoleEntryLevel.Warning
        }
    })
}

function _cdp_call_frames_gen() -> hegel_test.Generator<cdp_protocol.js_protocol.runtime.CallFrame>
    throws never
{
    hegel_test.from_fn(
        (tc: hegel_test.TestCase) -> cdp_protocol.js_protocol.runtime.CallFrame {
            cdp_protocol.js_protocol.runtime.CallFrame {
                function_name: tc.draw(hegel_test.text(max_len = 8)),
                script_id: "1",
                url: tc.draw(hegel_test.text(max_len = 8)),
                line_number: tc.draw(hegel_test.integers(0, 100000)),
                column_number: tc.draw(hegel_test.integers(0, 100000)),
            }
        },
    )
}

function _frames_json(frames: cdp_protocol.js_protocol.runtime.CallFrame[]) -> baml.json.json
    throws never
{
    frames.map((frame) -> {
        let obj: baml.json.json = {
            "name": frame.function_name,
            "line": frame.line_number,
            "column": frame.column_number,
            "url": frame.url,
        };
        obj
    })
}

function _make_console_entry(level: ConsoleEntryLevel, frames_count: int?) -> ConsoleEntry
    throws never
{
    let trace: CallFrame[]? = match (frames_count) {
        null => null,
        let count: int => {
            let out: CallFrame[] = [];
            let i = 0;
            while (i < count) {
                out.push(CallFrame {
                    name: "",
                    line: i,
                    column: 0,
                    url: "",
                });
                i += 1;
            }
            out
        },
    };
    let t = bombadil_schema.Time.from_micros(0) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    ConsoleEntry {
        timestamp: t,
        level: level,
        args: [],
        stack_trace: trace,
    }
}

testset "browser_state" {
    test "console_stack_trace_is_the_innermost_frames" {
        hegel_test.hegel<baml.errors.InvalidArgument | baml.json.SerializationError>(
            (tc) -> {
                let frames = tc.draw(
                    hegel_test.lists(_cdp_call_frames_gen(), 0, CONSOLE_STACK_FRAMES_MAX + 8),
                );
                let kept = console_stack_trace(cdp_protocol.js_protocol.runtime.StackTrace {
                    call_frames: frames,
                });
                let kept_count = if (frames.length() < CONSOLE_STACK_FRAMES_MAX) {
                    frames.length()
                } else {
                    CONSOLE_STACK_FRAMES_MAX
                };
                assert.equal(
                    baml.json.from(kept),
                    _frames_json(frames.slice(0, kept_count)),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "exception_json_has_the_timestamp_in_microseconds" {
        hegel_test.hegel<baml.errors.InvalidArgument | baml.json.SerializationError>(
            (tc) -> {
                let micros = tc.draw(hegel_test.integers(0, 1 << 50));
                let has_ts = tc.draw(hegel_test.booleans());
                let ts: bombadil_schema.Time? = if (has_ts) {
                    bombadil_schema.Time.from_micros(micros)
                } else {
                    null
                };
                let exc = Exception {
                    exception_id: 0,
                    timestamp: ts,
                    text: tc.draw(hegel_test.text(max_len = 12)),
                    line: 0,
                    column: 0,
                    url: null,
                    remote_object: null,
                    stacktrace: null,
                };
                let encoded = baml.json.from(exc);
                let expected_ts: baml.json.json = if (has_ts) { micros } else { null };
                match (encoded) {
                    let obj: map<string, baml.json.json> =>
                        assert.equal(obj.get("timestamp"), expected_ts),
                    _ => baml.sys.panic("expected JSON object"),
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "console_entry_json_is_the_specification_shape" {
        hegel_test.hegel<baml.errors.InvalidArgument | baml.json.SerializationError>(
            (tc) -> {
                let micros = tc.draw(hegel_test.integers(0, 1 << 50));
                let level = tc.draw(_levels_gen());
                let args: baml.json.json[] = tc
                    .draw(hegel_test.lists(hegel_test.text(max_len = 8), 0, 3))
                    .map((s) -> {
                        let v: baml.json.json = s;
                        v
                    });
                let frames: cdp_protocol.js_protocol.runtime.CallFrame[]? = if (
                    tc.draw(hegel_test.booleans())
                ) {
                    tc.draw(hegel_test.lists(_cdp_call_frames_gen(), 0, 3))
                } else {
                    null
                };
                let entry = ConsoleEntry {
                    timestamp: bombadil_schema.Time.from_micros(micros),
                    level: level,
                    args: args,
                    stack_trace: match (frames) {
                        let fs: cdp_protocol.js_protocol.runtime.CallFrame[] => console_stack_trace(
                            cdp_protocol.js_protocol.runtime.StackTrace { call_frames: fs },
                        ),
                        null => null,
                    },
                };
                let expected_frames: baml.json.json = match (frames) {
                    let fs: cdp_protocol.js_protocol.runtime.CallFrame[] => _frames_json(fs),
                    null => null,
                };
                let expected: baml.json.json = {
                    "timestamp": micros,
                    "level": console_entry_level_as_str(level),
                    "args": args,
                    "stackTrace": expected_frames,
                };
                assert.equal(entry.to_json(), expected);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "console_entries_keep_few_stack_frames" {
        hegel_test.hegel(
            (tc) -> {
                let entries = ConsoleEntries.default();
                let pushes = tc.draw(hegel_test.integers(0, 64));
                let i = 0;
                while (i < pushes) {
                    let level = tc.draw(_levels_gen());
                    let count = tc.draw(hegel_test.integers(0, CONSOLE_STACK_FRAMES_MAX));
                    entries.push(_make_console_entry(level, count));
                    i += 1;
                }
                assert.equal(entries.len(), pushes);
                for (let level in [ConsoleEntryLevel.Error, ConsoleEntryLevel.Warning]) {
                    let frames = entries
                        .as_slice()
                        .filter((e) -> { e.level == level })
                        .reduce(
                            (acc, e) -> { acc + match (e.stack_trace) {
                                    let st: CallFrame[] => st.length(),
                                    null => 0,
                                } },
                            0,
                        );
                    assert.is_true(frames <= CONSOLE_STACK_FRAMES_STATE_MAX);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "resources_and_media_queries_and_pending_screenshot" {
        let r1 = Resources.from_metrics([
            cdp_protocol.browser_protocol.performance.Metric {
                name: "Nodes",
                value: 42.0,
            },
            cdp_protocol.browser_protocol.performance.Metric {
                name: "Timestamp",
                value: 10.0,
            },
            cdp_protocol.browser_protocol.performance.Metric {
                name: "ThreadTime",
                value: 2.0,
            },
        ]);
        let r2 = Resources.from_metrics([
            cdp_protocol.browser_protocol.performance.Metric {
                name: "Timestamp",
                value: 12.0,
            },
            cdp_protocol.browser_protocol.performance.Metric {
                name: "ThreadTime",
                value: 3.0,
            },
        ]);
        assert.equal(r1.dom_nodes, 42);
        assert.approx_equal(r2.cpu_utilization(r1), 0.5, 1e-12);

        let calls = bombadil.driver.AtomicInt.new(0);
        let pending = PendingScreenshot.capturing(() -> Screenshot {
            calls.fetch_add(1);
            Screenshot {
                format: ScreenshotFormat.Jpeg,
                data: b"abc",
            }
        });
        assert.equal(pending.get().data, b"abc");
        assert.equal(pending.get().data, b"abc");
        assert.equal(calls.load(), 1);

        let mq = MediaQuery.from_medias([
            cdp_protocol.browser_protocol.css.CssMedia {
                text: "(min-width: 600px)",
                source: "mediaRule",
                media_list: [
                    cdp_protocol.browser_protocol.css.MediaQuery {
                        active: false,
                        expressions: [],
                    },
                ],
            },
            cdp_protocol.browser_protocol.css.CssMedia {
                text: "(min-width: 600px)",
                source: "mediaRule",
                media_list: [
                    cdp_protocol.browser_protocol.css.MediaQuery {
                        active: true,
                        expressions: [],
                    },
                ],
            },
        ]);
        assert.equal(mq.length(), 1);
        assert.is_true(mq[0].active)
    }
}
