// Client-side WebAssembly entrypoints for the Bombadil Inspector UI.
// Compiled via `baml build --wasm --wasm-embed` and executed directly inside
// the browser tab so trace decoding, reducer state transitions, layout math,
// and SVG/HTML rendering run locally with zero server UI round-trips.

class _WasmStore {
    state: AppState,

    function new() -> _WasmStore throws never {
        _WasmStore {
            state: AppState.new(),
        }
    }
}

const _WASM_STORE: _WasmStore = _WasmStore.new();

function _reset_wasm_store() -> void throws never {
    _WASM_STORE.state = AppState.new();
}

/// Loads a `/api/trace` JSON array (plus response header metadata) into the
/// browser-side WASM `AppState` and returns the rendered `UiResponse`.
function wasm_load_trace(
    raw_json: string,
    unfinished: bool = false,
    trace_error: string? = null,
) -> UiResponse throws never {
    let entries = decode_trace_json(raw_json) catch (e) {
        baml.json.ParseError | baml.json.DecodeError => {
            return wasm_load_error(e.to_string());
        },
    };
    let next = reduce(_WASM_STORE.state, ActionLoadTrace {
        entries: entries,
        unfinished: unfinished,
        trace_error: trace_error,
    });
    let (let final_state, let resp) = render_ui_response(next);
    _WASM_STORE.state = final_state;
    resp
}

/// Records a trace-fetch or parse error in the browser-side WASM `AppState`
/// and returns the rendered `UiResponse`.
function wasm_load_error(message: string) -> UiResponse throws never {
    let next = reduce(_WASM_STORE.state, ActionLoadError { message: message });
    let (let final_state, let resp) = render_ui_response(next);
    _WASM_STORE.state = final_state;
    resp
}

/// Applies one or more JSON-encoded UI actions to the browser-side WASM
/// `AppState` and returns the newly rendered `UiResponse`.
function wasm_dispatch(actions_json: string) -> UiResponse
    throws baml.errors.InvalidArgument | baml.json.ParseError | baml.json.DecodeError
{
    let actions = decode_ui_actions(actions_json);
    let (let next_state, let resp) = apply_ui_actions(_WASM_STORE.state, actions);
    _WASM_STORE.state = next_state;
    resp
}
