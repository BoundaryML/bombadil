// JSON action decoder and UI response helpers bridging the thin browser DOM forwarder
// with the pure-BAML `AppState` / `reduce` / `render_app_html` state machine.

/// JSON response payload returned by `/api/ui` and `/api/ui/action`.
class UiResponse {
    html: string,
    selected_index: int,
    entry_count: int,
    autoscroll_index: int?,
    unfinished: bool,
}

function _req_string(obj: map<string, baml.json.json>, key: string) -> string
    throws baml.errors.InvalidArgument
{
    let val = obj.get(key)
        ?? throw baml.errors.InvalidArgument {
            message: `missing required string field "${key}"`,
        };
    match (val) {
        let s: string => s,
        _ => throw baml.errors.InvalidArgument {
            message: `field "${key}" must be a string`,
        },
    }
}

function _req_int(obj: map<string, baml.json.json>, key: string) -> int
    throws baml.errors.InvalidArgument
{
    let val = obj.get(key)
        ?? throw baml.errors.InvalidArgument {
            message: `missing required int field "${key}"`,
        };
    match (val) {
        let n: int => n,
        let f: float => f.itrunc() catch (_) {
            baml.errors.InvalidArgument => throw baml.errors.InvalidArgument {
                message: `field "${key}" must be an integer`,
            },
        },
        _ => throw baml.errors.InvalidArgument {
            message: `field "${key}" must be an integer`,
        },
    }
}

function _req_float(obj: map<string, baml.json.json>, key: string) -> float
    throws baml.errors.InvalidArgument
{
    let val = obj.get(key)
        ?? throw baml.errors.InvalidArgument {
            message: `missing required number field "${key}"`,
        };
    match (val) {
        let f: float => f,
        let n: int => n * 1.0,
        _ => throw baml.errors.InvalidArgument {
            message: `field "${key}" must be a number`,
        },
    }
}

function _req_bool(obj: map<string, baml.json.json>, key: string) -> bool
    throws baml.errors.InvalidArgument
{
    let val = obj.get(key)
        ?? throw baml.errors.InvalidArgument {
            message: `missing required bool field "${key}"`,
        };
    match (val) {
        let b: bool => b,
        _ => throw baml.errors.InvalidArgument {
            message: `field "${key}" must be a boolean`,
        },
    }
}

function _req_role(obj: map<string, baml.json.json>, key: string) -> "before" | "after"
    throws baml.errors.InvalidArgument
{
    match (_req_string(obj, key)) {
        "before" => "before",
        "after" => "after",
        let other => throw baml.errors.InvalidArgument {
            message: `invalid ${key}: ${other}`,
        },
    }
}

function _req_section(obj: map<string, baml.json.json>, key: string) -> "violations" | "snapshots"
    throws baml.errors.InvalidArgument
{
    match (_req_string(obj, key)) {
        "violations" => "violations",
        "snapshots" => "snapshots",
        let other => throw baml.errors.InvalidArgument {
            message: `invalid ${key}: ${other}`,
        },
    }
}

function _decode_one_action(val: baml.json.json) -> AppAction
    throws baml.errors.InvalidArgument | baml.json.ParseError | baml.json.DecodeError
{
    let obj = match (val) {
        let m: map<string, baml.json.json> => m,
        _ => throw baml.errors.InvalidArgument {
            message: "UI action must be a JSON object",
        },
    };
    let kind = _req_string(obj, "type");
    match (kind) {
        "select_index" => ActionSelectIndex {
            index: _req_int(obj, "index"),
        },
        "select_prev" => ActionSelectPrev {},
        "select_next" => ActionSelectNext {},
        "timeline_mouse_down" => ActionTimelineMouseDown {
            client_x: _req_float(obj, "client_x"),
        },
        "timeline_mouse_move" => ActionTimelineMouseMove {
            client_x: _req_float(obj, "client_x"),
        },
        "timeline_mouse_up" => ActionTimelineMouseUp {},
        "resize_container" => ActionResizeContainer {
            container_id: _req_string(obj, "container_id"),
            width: _req_float(obj, "width"),
            height: _req_float(obj, "height"),
        },
        "resize_action_item" => ActionResizeActionItem {
            index: _req_int(obj, "index"),
            width: _req_float(obj, "width"),
            height: _req_float(obj, "height"),
        },
        "screenshot_loaded" => ActionScreenshotLoaded {
            role: _req_role(obj, "role"),
            natural_width: _req_float(obj, "natural_width"),
            natural_height: _req_float(obj, "natural_height"),
        },
        "toggle_details_section" => ActionToggleDetailsSection {
            pane: _req_role(obj, "pane"),
            section: _req_section(obj, "section"),
            open: _req_bool(obj, "open"),
        },
        "toggle_json_path" => ActionToggleJsonPath {
            path: _req_string(obj, "path"),
        },
        "append_entry" => ActionAppendTraceEntry {
            entry: decode_trace_entry_json(_req_string(obj, "entry_json")),
        },
        "consume_autoscroll" => ActionConsumeAutoscroll {},
        _ => throw baml.errors.InvalidArgument {
            message: `unknown UI action type: ${kind}`,
        },
    }
}

/// Decodes a JSON payload representing either a single UI action object or a JSON array of actions.
function decode_ui_actions(raw_json: string) -> AppAction[]
    throws baml.errors.InvalidArgument | baml.json.ParseError | baml.json.DecodeError
{
    let parsed = baml.json.parse(raw_json);
    match (parsed) {
        let arr: baml.json.json[] => arr.map((item) -> { _decode_one_action(item) }),
        let obj: map<string, baml.json.json> => [_decode_one_action(obj)],
        _ => throw baml.errors.InvalidArgument {
            message: "UI action payload must be a JSON object or array",
        },
    }
}

/// Applies `actions` to `state`, renders the updated HTML, consumes any pending autoscroll
/// target into the returned `UiResponse`, and returns `(next_state, response)`.
function apply_ui_actions(state: AppState, actions: AppAction[]) -> (AppState, UiResponse)
    throws never
{
    let cur = state;
    for (let action in actions) {
        cur = reduce(cur, action);
    }
    let autoscroll_index = cur.autoscroll.pending_index;
    let next_state = if (autoscroll_index != null) {
        reduce(cur, ActionConsumeAutoscroll {})
    } else {
        cur
    };
    let response = UiResponse {
        html: render_app_html(next_state),
        selected_index: next_state.selected_index,
        entry_count: next_state.entry_count(),
        autoscroll_index: autoscroll_index,
        unfinished: next_state.unfinished,
    };
    (next_state, response)
}

/// Renders the current `AppState` into a `UiResponse`, consuming any pending autoscroll target.
function render_ui_response(state: AppState) -> (AppState, UiResponse) throws never {
    apply_ui_actions(state, [])
}
