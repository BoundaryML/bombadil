// Manual CDP protocol helpers and revision constants ported from
// `lib/cdp/protocol/src/lib.rs` (kept separate from generated files).

/// Currently built Chromium / CDP revision number.
const CHROMIUM_REVISION: int = root.revision.CHROMIUM_REVISION;

/// Currently built CDP `Revision`.
const REVISION: root.revision.Revision = root.revision.REVISION;

/// Currently built CDP `Revision` (mirrors Rust `CURRENT_REVISION`).
const CURRENT_REVISION: root.revision.Revision = root.revision.CURRENT_REVISION;

/// Convenience constructor mirroring Rust `Default for CreateTargetParams` (`url: "about:blank"`).
function default_create_target_params() -> root.browser_protocol.target.CreateTargetParams {
    root.browser_protocol.target.CreateTargetParams { url: "about:blank" }
}

/// Convert a `Network.CookieParam` into `Network.DeleteCookiesParams`,
/// mirroring Rust `DeleteCookiesParams::from_cookie`.
function delete_cookies_from_cookie(
    param: root.browser_protocol.network.CookieParam,
) -> root.browser_protocol.network.DeleteCookiesParams {
    root.browser_protocol.network.DeleteCookiesParams {
        name: param.name,
        url: param.url,
        domain: param.domain,
        path: param.path,
        partition_key: param.partition_key,
    }
}

/// Convert `Runtime.EvaluateParams` into `Runtime.CallFunctionOnParams`,
/// mirroring Rust `From<EvaluateParams> for CallFunctionOnParams`.
function call_function_on_from_evaluate(
    params: root.js_protocol.runtime.EvaluateParams,
) -> root.js_protocol.runtime.CallFunctionOnParams {
    root.js_protocol.runtime.CallFunctionOnParams {
        function_declaration: params.expression,
        silent: params.silent,
        return_by_value: params.return_by_value,
        generate_preview: params.generate_preview,
        user_gesture: params.user_gesture,
        await_promise: params.await_promise,
        execution_context_id: params.context_id,
        object_group: params.object_group,
    }
}

/// Format a `Runtime.StackTrace` identically to Rust `fmt::Display for StackTrace`.
function format_stack_trace(stack: root.js_protocol.runtime.StackTrace) -> string {
    let header = if let desc: string = stack.description {
        `${desc}\n`
    } else {
        ""
    };
    let frames = stack.call_frames
        .map((frame) -> {
            `${frame.function_name}@${frame.url}:${frame.line_number}:${frame.column_number}\n`
        })
        .join("");
    `${header}${frames}`
}

/// Format `Runtime.ExceptionDetails` identically to Rust `fmt::Display for ExceptionDetails`.
function format_exception_details(details: root.js_protocol.runtime.ExceptionDetails) -> string {
    let header = `${details.line_number}:${details.column_number}: ${details.text}\n`;
    if let stack: root.js_protocol.runtime.StackTrace = details.stack_trace {
        `${header}${format_stack_trace(stack)}`
    } else {
        header
    }
}
