// Port of lib/bombadil-inspect/src/lib.rs.
// Top-level inspector state machine (`AppState`, `AppAction`, `reduce`) and
// full-application HTML rendering (`render_app_html`, `render_loading_html`).

enum LoadStatus {
    Loading,
    Ready,
    Error,
}

/// Complete pure-BAML state of the Bombadil Inspector UI.
class AppState {
    trace: bombadil_schema.browser.BrowserTraceEntry[]?,
    /// Selected index of the *after* state (1-based, matching `lib.rs`).
    selected_index: int,
    load_status: LoadStatus,
    error_message: string?,
    unfinished: bool,
    trace_error: string?,
    is_timeline_dragging: bool,
    viewport: root.container_size.ViewportMetrics,
    autoscroll: root.list_autoscroll.ListAutoscroll,
    before_violations_open: bool,
    before_snapshots_open: bool,
    after_violations_open: bool,
    after_snapshots_open: bool,
    collapsed_json_paths: map<string, bool>,

    function new() -> AppState {
        AppState {
            trace: null,
            selected_index: 1,
            load_status: LoadStatus.Loading,
            error_message: null,
            unfinished: false,
            trace_error: null,
            is_timeline_dragging: false,
            viewport: root.container_size.ViewportMetrics.default(),
            autoscroll: root.list_autoscroll.ListAutoscroll.new(),
            before_violations_open: true,
            before_snapshots_open: false,
            after_violations_open: true,
            after_snapshots_open: false,
            collapsed_json_paths: {},
        }
    }

    function entry_count(self) -> int {
        if let entries: bombadil_schema.browser.BrowserTraceEntry[] = self.trace {
            entries.length()
        } else {
            0
        }
    }

    function test_start(self) -> bombadil_schema.Time? {
        if let entries: bombadil_schema.browser.BrowserTraceEntry[] = self.trace {
            entries.at(0)?.timestamp
        } else {
            null
        }
    }

    function before_entry(self) -> bombadil_schema.browser.BrowserTraceEntry? {
        let entries = self.trace ?? return null;
        let idx = if (self.selected_index > 0) {
            self.selected_index - 1
        } else {
            0
        };
        entries.at(idx)
    }

    function after_entry(self) -> bombadil_schema.browser.BrowserTraceEntry? {
        let entries = self.trace ?? return null;
        entries.at(self.selected_index)
    }

    function selected_action(self) -> bombadil_schema.browser.BrowserAction? {
        let after = self.after_entry() ?? return null;
        after.action
    }
}

// Closed union of reducer actions covering every interactive inspector event.

class ActionLoadTrace {
    entries: bombadil_schema.browser.BrowserTraceEntry[],
    unfinished: bool,
    trace_error: string?,
}

/// Appends a live trace entry (e.g. received over SSE).
class ActionAppendTraceEntry {
    entry: bombadil_schema.browser.BrowserTraceEntry,
}

class ActionLoadError {
    message: string,
}

class ActionSelectIndex {
    index: int,
}

class ActionSelectPrev {}

class ActionSelectNext {}

class ActionTimelineMouseDown {
    client_x: float,
}

class ActionTimelineMouseMove {
    client_x: float,
}

class ActionTimelineMouseUp {}

class ActionResizeContainer {
    container_id: string,
    width: float,
    height: float,
}

class ActionResizeActionItem {
    index: int,
    width: float,
    height: float,
}

class ActionScreenshotLoaded {
    role: "before" | "after",
    natural_width: float,
    natural_height: float,
}

class ActionToggleDetailsSection {
    pane: "before" | "after",
    section: "violations" | "snapshots",
    open: bool,
}

class ActionToggleJsonPath {
    path: string,
}

class ActionConsumeAutoscroll {}

type AppAction = ActionLoadTrace
    | ActionAppendTraceEntry
    | ActionLoadError
    | ActionSelectIndex
    | ActionSelectPrev
    | ActionSelectNext
    | ActionTimelineMouseDown
    | ActionTimelineMouseMove
    | ActionTimelineMouseUp
    | ActionResizeContainer
    | ActionResizeActionItem
    | ActionScreenshotLoaded
    | ActionToggleDetailsSection
    | ActionToggleJsonPath
    | ActionConsumeAutoscroll;

function _select_index(state: AppState, index: int) -> AppState {
    let clamped = if let entries: bombadil_schema.browser.BrowserTraceEntry[] = state.trace {
        if (!entries) {
            index
        } else if (index < 0) {
            0
        } else if (index >= entries.length()) {
            entries.length() - 1
        } else {
            index
        }
    } else if (index < 0) {
        0
    } else {
        index
    };
    AppState {
        ...state,
        selected_index: clamped,
        autoscroll: state.autoscroll.on_select(clamped),
    }
}

function _select_timeline_x(state: AppState, client_x: float) -> AppState {
    let entries = state.trace ?? return state;
    let first = entries.at(0) ?? return state;
    let size = state.viewport.timeline ?? return state;
    let data = root.timeline.build_timeline_data(entries, first.timestamp);
    let idx = root.timeline.select_index_at_x(data, size.width, client_x) ?? return state;
    _select_index(state, idx)
}

function _toggle_details(
    state: AppState,
    pane: "before" | "after",
    section: "violations" | "snapshots",
    open: bool,
) -> AppState {
    match (pane) {
        "before" => match (section) {
            "violations" => AppState {
                ...state,
                before_violations_open: open,
            },
            "snapshots" => AppState {
                ...state,
                before_snapshots_open: open,
            },
        },
        "after" => match (section) {
            "violations" => AppState {
                ...state,
                after_violations_open: open,
            },
            "snapshots" => AppState {
                ...state,
                after_snapshots_open: open,
            },
        },
    }
}

/// Pure state reducer applying `action` to `state`.
function reduce(state: AppState, action: AppAction) -> AppState throws never {
    match (action) {
        let a: ActionLoadTrace => {
            let next_index = if (
                a.entries.length() > 1 && state.selected_index >= a.entries.length()
            ) {
                a.entries.length() - 1
            } else {
                state.selected_index
            };
            AppState {
                ...state,
                trace: a.entries,
                selected_index: next_index,
                load_status: LoadStatus.Ready,
                error_message: null,
                unfinished: a.unfinished,
                trace_error: a.trace_error,
                autoscroll: if (a.entries.length() > 1) {
                    state.autoscroll.on_select(next_index)
                } else {
                    state.autoscroll
                },
            }
        },
        let a: ActionAppendTraceEntry => {
            let existing = state.trace ?? [];
            let next_entries = [...existing, a.entry];
            AppState {
                ...state,
                trace: next_entries,
                load_status: LoadStatus.Ready,
                error_message: null,
            }
        },
        let a: ActionLoadError => AppState {
            ...state,
            load_status: LoadStatus.Error,
            error_message: a.message,
        },
        let a: ActionSelectIndex => _select_index(state, a.index),
        ActionSelectPrev => {
            let target = if (state.selected_index > 1) {
                state.selected_index - 1
            } else {
                1
            };
            _select_index(state, target)
        },
        ActionSelectNext => {
            let count = state.entry_count();
            if (count < 2) {
                state
            } else {
                let target = if (state.selected_index + 1 < count) {
                    state.selected_index + 1
                } else {
                    count - 1
                };
                _select_index(state, target)
            }
        },
        let a: ActionTimelineMouseDown => {
            let dragging = AppState {
                ...state,
                is_timeline_dragging: true,
            };
            _select_timeline_x(dragging, a.client_x)
        },
        let a: ActionTimelineMouseMove => {
            if (!state.is_timeline_dragging) {
                state
            } else {
                _select_timeline_x(state, a.client_x)
            }
        },
        ActionTimelineMouseUp => AppState {
            ...state,
            is_timeline_dragging: false,
        },
        let a: ActionResizeContainer => AppState {
            ...state,
            viewport: state.viewport.with_container(
                a.container_id,
                root.container_size.Size.new(a.width, a.height),
            ),
        },
        let a: ActionResizeActionItem => AppState {
            ...state,
            viewport: state.viewport
                .with_action_item(a.index, root.container_size.Size.new(a.width, a.height)),
        },
        let a: ActionScreenshotLoaded => AppState {
            ...state,
            viewport: state.viewport.with_natural_size(
                a.role,
                root.container_size.Size.new(a.natural_width, a.natural_height),
            ),
        },
        let a: ActionToggleDetailsSection => _toggle_details(state, a.pane, a.section, a.open),
        let a: ActionToggleJsonPath => {
            let next_map: map<string, bool> = { ...state.collapsed_json_paths };
            let prev = next_map.get(a.path) ?? false;
            next_map.set(a.path, !prev);
            AppState {
                ...state,
                collapsed_json_paths: next_map,
            }
        },
        ActionConsumeAutoscroll => AppState {
            ...state,
            autoscroll: state.autoscroll.clear_pending(),
        },
    }
}

/// Decodes a JSON array of `BrowserTraceEntry` as served by `/api/trace`.
function decode_trace_json(raw_json: string) -> bombadil_schema.browser.BrowserTraceEntry[]
    throws baml.json.ParseError | baml.json.DecodeError
{
    baml.json.decode<bombadil_schema.browser.BrowserTraceEntry[]>(raw_json)
}

/// Decodes a single `BrowserTraceEntry` JSON payload (e.g. from an SSE event).
function decode_trace_entry_json(raw_json: string) -> bombadil_schema.browser.BrowserTraceEntry
    throws baml.json.ParseError | baml.json.DecodeError
{
    baml.json.decode<bombadil_schema.browser.BrowserTraceEntry>(raw_json)
}

function _render_status_text(state: AppState) -> string {
    if let err: string = state.error_message {
        return root.html.escape_html(`Error: ${err}`);
    }
    let parts: string[] = [];
    if (state.unfinished) {
        parts.push("Unfinished trace");
    }
    if let trace_err: string = state.trace_error {
        parts.push(`Truncated: ${trace_err}`);
    }
    root.html.escape_html(parts.join(" · "))
}

function _render_svg_defs() -> string {
    `<svg width="0" height="0" aria-hidden="true" focusable="false"><defs><pattern id="dither" width="2" height="2" patternUnits="userSpaceOnUse"><circle cx="1" cy="1" r="1" opacity="0.3" /></pattern><pattern id="violation" width="1" height="2" patternUnits="userSpaceOnUse"><rect width="1" height="1" opacity="0.3" /></pattern></defs></svg>`
}

/// Renders the initial loading placeholder from `index.html`.
function render_loading_html() -> string throws never {
    `<p class="loading"><span>Loading <strong>bombadil inspect</strong>...</span></p>`
}

/// Renders the full `<main class="grid">` inspector UI for `state`, matching `lib.rs`.
function render_app_html(state: AppState) -> string throws never {
    let actions_html = if let entries: bombadil_schema.browser.BrowserTraceEntry[] = state.trace {
        if (entries) {
            root.actions.render_actions_list(root.actions.ActionsListProps {
                trace: entries,
                selected_index: state.selected_index,
                item_sizes: state.viewport.action_items,
            })
        } else {
            ""
        }
    } else {
        ""
    };

    let before_screenshot_html = if let entry: bombadil_schema.browser.BrowserTraceEntry = state
        .before_entry()
    {
        root.screenshot.render_screenshot(root.screenshot.ScreenshotProps {
            entry: entry,
            action: state.selected_action(),
            container_size: state.viewport.screenshot_before,
            natural_size: state.viewport.screenshot_before_natural,
            role: "before",
        })
    } else {
        ""
    };

    let after_screenshot_html = if let entry: bombadil_schema.browser.BrowserTraceEntry = state
        .after_entry()
    {
        root.screenshot.render_screenshot(root.screenshot.ScreenshotProps {
            entry: entry,
            action: null,
            container_size: state.viewport.screenshot_after,
            natural_size: state.viewport.screenshot_after_natural,
            role: "after",
        })
    } else {
        ""
    };

    let before_details_html = match ((state.before_entry(), state.test_start())) {
        (
            let entry: bombadil_schema.browser.BrowserTraceEntry,
            let start: bombadil_schema.Time,
        ) => root.state_details.render_state_details(root.state_details.StateDetailsProps {
            entry: entry,
            test_start: start,
            container_size: state.viewport.details_before,
            violations_open: state.before_violations_open,
            snapshots_open: state.before_snapshots_open,
            collapsed_paths: state.collapsed_json_paths,
            role: "before",
        }),
        _ => "",
    };

    let after_details_html = match ((state.after_entry(), state.test_start())) {
        (
            let entry: bombadil_schema.browser.BrowserTraceEntry,
            let start: bombadil_schema.Time,
        ) => root.state_details.render_state_details(root.state_details.StateDetailsProps {
            entry: entry,
            test_start: start,
            container_size: state.viewport.details_after,
            violations_open: state.after_violations_open,
            snapshots_open: state.after_snapshots_open,
            collapsed_paths: state.collapsed_json_paths,
            role: "after",
        }),
        _ => "",
    };

    let timeline_html = match ((state.trace, state.test_start())) {
        (
            let entries: bombadil_schema.browser.BrowserTraceEntry[],
            let start: bombadil_schema.Time,
        ) => root.timeline.render_timeline(root.timeline.TimelineProps {
            entries: entries,
            test_start: start,
            selected_index: state.selected_index,
            container_size: state.viewport.timeline,
        }),
        _ => "",
    };

    let status_text = _render_status_text(state);
    `<main class="grid">${_render_svg_defs()}<header class="pane"><h1>Bombadil Inspect</h1><span class="status">${status_text}</span></header><div class="pane actions"><h2>Actions</h2><div class="content">${actions_html}</div></div><div class="pane state-screenshot before"><h2>State before</h2>${before_screenshot_html}</div><div class="pane state-screenshot after"><h2>State after</h2>${after_screenshot_html}</div><div class="pane state-details before"><div class="content">${before_details_html}</div></div><div class="pane state-details after"><div class="content">${after_details_html}</div></div><footer class="pane">${timeline_html}</footer></main>`
}
