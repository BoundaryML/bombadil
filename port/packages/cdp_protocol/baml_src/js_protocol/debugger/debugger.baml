// Generated from Chrome DevTools Protocol domain `Debugger`. Do not edit.

/// Breakpoint identifier.
type BreakpointId = string;

/// Call frame identifier.
type CallFrameId = string;

/// Location in the source code.
class Location {
    /// Script identifier as reported in the `Debugger.scriptParsed`.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    /// Line number in the script (0-based).
    line_number: int @json.rename("lineNumber"),
    /// Column number in the script (0-based).
    column_number: int? @json.rename("columnNumber"),

    @@json.omit_nulls
}

/// Location in the source code.
class ScriptPosition {
    line_number: int @json.rename("lineNumber"),
    column_number: int @json.rename("columnNumber"),
}

/// Location range within one script.
class LocationRange {
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    start: ScriptPosition,
    end: ScriptPosition,
}

/// JavaScript call frame. Array of call frames form the call stack.
class CallFrame {
    /// Call frame identifier. This identifier is only valid while the virtual machine is paused.
    call_frame_id: CallFrameId @json.rename("callFrameId"),
    /// Name of the JavaScript function called on this call frame.
    function_name: string @json.rename("functionName"),
    /// Location in the source code.
    function_location: Location? @json.rename("functionLocation"),
    /// Location in the source code.
    location: Location,
    /// Scope chain for this call frame.
    scope_chain: Scope[] @json.rename("scopeChain"),
    /// `this` object for this call frame.
    this: root.js_protocol.runtime.RemoteObject,
    /// The value being returned, if the function is at return point.
    return_value: root.js_protocol.runtime.RemoteObject? @json.rename("returnValue"),
    /// Valid only while the VM is paused and indicates whether this frame
    /// can be restarted or not. Note that a `true` value here does not
    /// guarantee that Debugger#restartFrame with this CallFrameId will be
    /// successful, but it is very likely.
    can_be_restarted: bool? @json.rename("canBeRestarted"),

    @@json.omit_nulls
}

/// Scope type.
type ScopeType = "global"
    | "local"
    | "with"
    | "closure"
    | "catch"
    | "block"
    | "script"
    | "eval"
    | "module"
    | "wasm-expression-stack";

/// Present if the scope has no variable values to show. Absent means that
/// the scope declares at least one variable with an available value.
/// Empty scopes are retained in the scope chain because
/// they can be targeted via `evaluateOnCallFrame` (using `scopeNumber`) or
/// matched against scopes in source maps.
type ScopeEmptyReason = "no-variables" | "all-unavailable";

/// Scope description.
class Scope {
    /// Scope type.
    type_: ScopeType @json.rename("type"),
    /// Object representing the scope. For `global` and `with` scopes it represents the actual
    /// object; for the rest of the scopes, it is artificial transient object enumerating scope
    /// variables as its properties.
    object: root.js_protocol.runtime.RemoteObject,
    name: string?,
    /// Location in the source code where scope starts
    start_location: Location? @json.rename("startLocation"),
    /// Location in the source code where scope ends
    end_location: Location? @json.rename("endLocation"),
    /// Present if the scope has no variable values to show. Absent means that
    /// the scope declares at least one variable with an available value.
    /// Empty scopes are retained in the scope chain because
    /// they can be targeted via `evaluateOnCallFrame` (using `scopeNumber`) or
    /// matched against scopes in source maps.
    empty_reason: ScopeEmptyReason? @json.rename("emptyReason"),

    @@json.omit_nulls
}

/// Search match for resource.
class SearchMatch {
    /// Line number in resource content.
    line_number: float @json.rename("lineNumber"),
    /// Line with match content.
    line_content: string @json.rename("lineContent"),
}

type BreakLocationType = "debuggerStatement" | "call" | "return";

class BreakLocation {
    /// Script identifier as reported in the `Debugger.scriptParsed`.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    /// Line number in the script (0-based).
    line_number: int @json.rename("lineNumber"),
    /// Column number in the script (0-based).
    column_number: int? @json.rename("columnNumber"),
    type_: BreakLocationType? @json.rename("type"),

    @@json.omit_nulls
}

class WasmDisassemblyChunk {
    /// The next chunk of disassembled lines.
    lines: string[],
    /// The bytecode offsets describing the start of each line.
    bytecode_offsets: int[] @json.rename("bytecodeOffsets"),
}

/// Enum of possible script languages.
type ScriptLanguage = "JavaScript" | "WebAssembly";

/// Type of the debug symbols.
type DebugSymbolsType = "SourceMap" | "EmbeddedDWARF" | "ExternalDWARF";

/// Debug symbols available for a wasm script.
class DebugSymbols {
    /// Type of the debug symbols.
    type_: DebugSymbolsType @json.rename("type"),
    /// URL of the external symbol source.
    external_url: string? @json.rename("externalURL"),

    @@json.omit_nulls
}

class ResolvedBreakpoint {
    /// Breakpoint unique identifier.
    breakpoint_id: BreakpointId @json.rename("breakpointId"),
    /// Actual breakpoint location.
    location: Location,
}

type ContinueToLocationTargetCallFrames = "any" | "current";

/// Continues execution until specific location is reached.
class ContinueToLocationParams {
    /// Location to continue to.
    location: Location,
    target_call_frames: ContinueToLocationTargetCallFrames? @json.rename("targetCallFrames"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.continueToLocation"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.continueToLocation"
        }
    }

    implements cdp_types.Command {
        type Response = ContinueToLocationReturns;
    }
}

/// Continues execution until specific location is reached.
class ContinueToLocationReturns {}

/// Disables debugger for given page.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables debugger for given page.
class DisableReturns {}

/// Enables debugger for the given page. Clients should not assume that the debugging has been
/// enabled until the result for this command is received.
class EnableParams {
    /// The maximum size in bytes of collected scripts (not referenced by other heap objects)
    /// the debugger can hold. Puts no limit if parameter is omitted.
    max_scripts_cache_size: float? @json.rename("maxScriptsCacheSize"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables debugger for the given page. Clients should not assume that the debugging has been
/// enabled until the result for this command is received.
class EnableReturns {
    /// Unique identifier of the debugger.
    debugger_id: root.js_protocol.runtime.UniqueDebuggerId @json.rename("debuggerId"),
}

/// Evaluates expression on a given call frame.
class EvaluateOnCallFrameParams {
    /// Call frame identifier to evaluate on.
    call_frame_id: CallFrameId @json.rename("callFrameId"),
    /// Expression to evaluate.
    expression: string,
    /// String object group name to put result into (allows rapid releasing resulting object handles
    /// using `releaseObjectGroup`).
    object_group: string? @json.rename("objectGroup"),
    /// Specifies whether command line API should be available to the evaluated expression, defaults
    /// to false.
    include_command_line_api: bool? @json.rename("includeCommandLineAPI"),
    /// In silent mode exceptions thrown during evaluation are not reported and do not pause
    /// execution. Overrides `setPauseOnException` state.
    silent: bool?,
    /// Whether the result is expected to be a JSON object that should be sent by value.
    return_by_value: bool? @json.rename("returnByValue"),
    /// Whether preview should be generated for the result.
    generate_preview: bool? @json.rename("generatePreview"),
    /// Whether to throw an exception if side effect cannot be ruled out during evaluation.
    throw_on_side_effect: bool? @json.rename("throwOnSideEffect"),
    /// Terminate execution after timing out (number of milliseconds).
    timeout: root.js_protocol.runtime.TimeDelta?,
    /// Specifies the scope number to evaluate the expression in (default: 0, innermost scope).
    scope_number: int? @json.rename("scopeNumber"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.evaluateOnCallFrame"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.evaluateOnCallFrame"
        }
    }

    implements cdp_types.Command {
        type Response = EvaluateOnCallFrameReturns;
    }
}

/// Evaluates expression on a given call frame.
class EvaluateOnCallFrameReturns {
    /// Object wrapper for the evaluation result.
    result: root.js_protocol.runtime.RemoteObject,
    /// Exception details.
    exception_details: root.js_protocol.runtime.ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Returns possible locations for breakpoint. scriptId in start and end range locations should be
/// the same.
class GetPossibleBreakpointsParams {
    /// Start of range to search possible breakpoint locations in.
    start: Location,
    /// End of range to search possible breakpoint locations in (excluding). When not specified, end
    /// of scripts is used as end of range.
    end: Location?,
    /// Only consider locations which are in the same (non-nested) function as start.
    restrict_to_function: bool? @json.rename("restrictToFunction"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.getPossibleBreakpoints"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.getPossibleBreakpoints"
        }
    }

    implements cdp_types.Command {
        type Response = GetPossibleBreakpointsReturns;
    }
}

/// Returns possible locations for breakpoint. scriptId in start and end range locations should be
/// the same.
class GetPossibleBreakpointsReturns {
    /// List of the possible breakpoint locations.
    locations: BreakLocation[],
}

/// Returns source for the script with given id.
class GetScriptSourceParams {
    /// Id of the script to get source for.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.getScriptSource"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.getScriptSource"
        }
    }

    implements cdp_types.Command {
        type Response = GetScriptSourceReturns;
    }
}

/// Returns source for the script with given id.
class GetScriptSourceReturns {
    /// Script source (empty in case of Wasm bytecode).
    script_source: string @json.rename("scriptSource"),
    /// Wasm bytecode.
    bytecode: cdp_types.Binary?,

    @@json.omit_nulls
}

class DisassembleWasmModuleParams {
    /// Id of the script to disassemble
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.disassembleWasmModule"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.disassembleWasmModule"
        }
    }

    implements cdp_types.Command {
        type Response = DisassembleWasmModuleReturns;
    }
}

class DisassembleWasmModuleReturns {
    /// For large modules, return a stream from which additional chunks of
    /// disassembly can be read successively.
    stream_id: string? @json.rename("streamId"),
    /// The total number of lines in the disassembly text.
    total_number_of_lines: int @json.rename("totalNumberOfLines"),
    /// The offsets of all function bodies, in the format [start1, end1,
    /// start2, end2, ...] where all ends are exclusive.
    function_body_offsets: int[] @json.rename("functionBodyOffsets"),
    /// The first chunk of disassembly.
    chunk: WasmDisassemblyChunk,

    @@json.omit_nulls
}

/// Disassemble the next chunk of lines for the module corresponding to the
/// stream. If disassembly is complete, this API will invalidate the streamId
/// and return an empty chunk. Any subsequent calls for the now invalid stream
/// will return errors.
class NextWasmDisassemblyChunkParams {
    stream_id: string @json.rename("streamId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.nextWasmDisassemblyChunk"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.nextWasmDisassemblyChunk"
        }
    }

    implements cdp_types.Command {
        type Response = NextWasmDisassemblyChunkReturns;
    }
}

/// Disassemble the next chunk of lines for the module corresponding to the
/// stream. If disassembly is complete, this API will invalidate the streamId
/// and return an empty chunk. Any subsequent calls for the now invalid stream
/// will return errors.
class NextWasmDisassemblyChunkReturns {
    /// The next chunk of disassembly.
    chunk: WasmDisassemblyChunk,
}

/// Returns stack trace with given `stackTraceId`.
class GetStackTraceParams {
    stack_trace_id: root.js_protocol.runtime.StackTraceId @json.rename("stackTraceId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.getStackTrace"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.getStackTrace"
        }
    }

    implements cdp_types.Command {
        type Response = GetStackTraceReturns;
    }
}

/// Returns stack trace with given `stackTraceId`.
class GetStackTraceReturns {
    stack_trace: root.js_protocol.runtime.StackTrace @json.rename("stackTrace"),
}

/// Stops on the next JavaScript statement.
class PauseParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.pause"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.pause"
        }
    }

    implements cdp_types.Command {
        type Response = PauseReturns;
    }
}

/// Stops on the next JavaScript statement.
class PauseReturns {}

/// Removes JavaScript breakpoint.
class RemoveBreakpointParams {
    breakpoint_id: BreakpointId @json.rename("breakpointId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.removeBreakpoint"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.removeBreakpoint"
        }
    }

    implements cdp_types.Command {
        type Response = RemoveBreakpointReturns;
    }
}

/// Removes JavaScript breakpoint.
class RemoveBreakpointReturns {}

/// The `mode` parameter must be present and set to 'StepInto', otherwise
/// `restartFrame` will error out.
type RestartFrameMode = "StepInto";

/// Restarts particular call frame from the beginning. The old, deprecated
/// behavior of `restartFrame` is to stay paused and allow further CDP commands
/// after a restart was scheduled. This can cause problems with restarting, so
/// we now continue execution immediatly after it has been scheduled until we
/// reach the beginning of the restarted frame.
///
/// To stay back-wards compatible, `restartFrame` now expects a `mode`
/// parameter to be present. If the `mode` parameter is missing, `restartFrame`
/// errors out.
///
/// The various return values are deprecated and `callFrames` is always empty.
/// Use the call frames from the `Debugger#paused` events instead, that fires
/// once V8 pauses at the beginning of the restarted function.
class RestartFrameParams {
    /// Call frame identifier to evaluate on.
    call_frame_id: CallFrameId @json.rename("callFrameId"),
    /// The `mode` parameter must be present and set to 'StepInto', otherwise
    /// `restartFrame` will error out.
    mode: RestartFrameMode?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.restartFrame"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.restartFrame"
        }
    }

    implements cdp_types.Command {
        type Response = RestartFrameReturns;
    }
}

/// Restarts particular call frame from the beginning. The old, deprecated
/// behavior of `restartFrame` is to stay paused and allow further CDP commands
/// after a restart was scheduled. This can cause problems with restarting, so
/// we now continue execution immediatly after it has been scheduled until we
/// reach the beginning of the restarted frame.
///
/// To stay back-wards compatible, `restartFrame` now expects a `mode`
/// parameter to be present. If the `mode` parameter is missing, `restartFrame`
/// errors out.
///
/// The various return values are deprecated and `callFrames` is always empty.
/// Use the call frames from the `Debugger#paused` events instead, that fires
/// once V8 pauses at the beginning of the restarted function.
class RestartFrameReturns {}

/// Resumes JavaScript execution.
class ResumeParams {
    /// Set to true to terminate execution upon resuming execution. In contrast
    /// to Runtime.terminateExecution, this will allows to execute further
    /// JavaScript (i.e. via evaluation) until execution of the paused code
    /// is actually resumed, at which point termination is triggered.
    /// If execution is currently not paused, this parameter has no effect.
    terminate_on_resume: bool? @json.rename("terminateOnResume"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.resume"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.resume"
        }
    }

    implements cdp_types.Command {
        type Response = ResumeReturns;
    }
}

/// Resumes JavaScript execution.
class ResumeReturns {}

/// Searches for given string in script content.
class SearchInContentParams {
    /// Id of the script to search in.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    /// String to search for.
    query: string,
    /// If true, search is case sensitive.
    case_sensitive: bool? @json.rename("caseSensitive"),
    /// If true, treats string parameter as regex.
    is_regex: bool? @json.rename("isRegex"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.searchInContent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.searchInContent"
        }
    }

    implements cdp_types.Command {
        type Response = SearchInContentReturns;
    }
}

/// Searches for given string in script content.
class SearchInContentReturns {
    /// List of search matches.
    result: SearchMatch[],
}

/// Enables or disables async call stacks tracking.
class SetAsyncCallStackDepthParams {
    /// Maximum depth of async call stacks. Setting to `0` will effectively disable collecting async
    /// call stacks (default).
    max_depth: int @json.rename("maxDepth"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setAsyncCallStackDepth"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setAsyncCallStackDepth"
        }
    }

    implements cdp_types.Command {
        type Response = SetAsyncCallStackDepthReturns;
    }
}

/// Enables or disables async call stacks tracking.
class SetAsyncCallStackDepthReturns {}

/// Replace previous blackbox execution contexts with passed ones. Forces backend to skip
/// stepping/pausing in scripts in these execution contexts. VM will try to leave blackboxed script by
/// performing 'step in' several times, finally resorting to 'step out' if unsuccessful.
class SetBlackboxExecutionContextsParams {
    /// Array of execution context unique ids for the debugger to ignore.
    unique_ids: string[] @json.rename("uniqueIds"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBlackboxExecutionContexts"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBlackboxExecutionContexts"
        }
    }

    implements cdp_types.Command {
        type Response = SetBlackboxExecutionContextsReturns;
    }
}

/// Replace previous blackbox execution contexts with passed ones. Forces backend to skip
/// stepping/pausing in scripts in these execution contexts. VM will try to leave blackboxed script by
/// performing 'step in' several times, finally resorting to 'step out' if unsuccessful.
class SetBlackboxExecutionContextsReturns {}

/// Replace previous blackbox patterns with passed ones. Forces backend to skip stepping/pausing in
/// scripts with url matching one of the patterns. VM will try to leave blackboxed script by
/// performing 'step in' several times, finally resorting to 'step out' if unsuccessful.
class SetBlackboxPatternsParams {
    /// Array of regexps that will be used to check script url for blackbox state.
    patterns: string[],
    /// If true, also ignore scripts with no source url.
    skip_anonymous: bool? @json.rename("skipAnonymous"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBlackboxPatterns"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBlackboxPatterns"
        }
    }

    implements cdp_types.Command {
        type Response = SetBlackboxPatternsReturns;
    }
}

/// Replace previous blackbox patterns with passed ones. Forces backend to skip stepping/pausing in
/// scripts with url matching one of the patterns. VM will try to leave blackboxed script by
/// performing 'step in' several times, finally resorting to 'step out' if unsuccessful.
class SetBlackboxPatternsReturns {}

/// Makes backend skip steps in the script in blackboxed ranges. VM will try leave blacklisted
/// scripts by performing 'step in' several times, finally resorting to 'step out' if unsuccessful.
/// Positions array contains positions where blackbox state is changed. First interval isn't
/// blackboxed. Array should be sorted.
class SetBlackboxedRangesParams {
    /// Id of the script.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    positions: ScriptPosition[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBlackboxedRanges"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBlackboxedRanges"
        }
    }

    implements cdp_types.Command {
        type Response = SetBlackboxedRangesReturns;
    }
}

/// Makes backend skip steps in the script in blackboxed ranges. VM will try leave blacklisted
/// scripts by performing 'step in' several times, finally resorting to 'step out' if unsuccessful.
/// Positions array contains positions where blackbox state is changed. First interval isn't
/// blackboxed. Array should be sorted.
class SetBlackboxedRangesReturns {}

/// Sets JavaScript breakpoint at a given location.
class SetBreakpointParams {
    /// Location to set breakpoint in.
    location: Location,
    /// Expression to use as a breakpoint condition. When specified, debugger will only stop on the
    /// breakpoint if this expression evaluates to true.
    condition: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBreakpoint"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBreakpoint"
        }
    }

    implements cdp_types.Command {
        type Response = SetBreakpointReturns;
    }
}

/// Sets JavaScript breakpoint at a given location.
class SetBreakpointReturns {
    /// Id of the created breakpoint for further reference.
    breakpoint_id: BreakpointId @json.rename("breakpointId"),
    /// Location this breakpoint resolved into.
    actual_location: Location @json.rename("actualLocation"),
}

/// Instrumentation name.
type SetInstrumentationBreakpointInstrumentation = "beforeScriptExecution"
    | "beforeScriptWithSourceMapExecution";

/// Sets instrumentation breakpoint.
class SetInstrumentationBreakpointParams {
    /// Instrumentation name.
    instrumentation: SetInstrumentationBreakpointInstrumentation,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setInstrumentationBreakpoint"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setInstrumentationBreakpoint"
        }
    }

    implements cdp_types.Command {
        type Response = SetInstrumentationBreakpointReturns;
    }
}

/// Sets instrumentation breakpoint.
class SetInstrumentationBreakpointReturns {
    /// Id of the created breakpoint for further reference.
    breakpoint_id: BreakpointId @json.rename("breakpointId"),
}

/// Sets JavaScript breakpoint at given location specified either by URL or URL regex. Once this
/// command is issued, all existing parsed scripts will have breakpoints resolved and returned in
/// `locations` property. Further matching script parsing will result in subsequent
/// `breakpointResolved` events issued. This logical breakpoint will survive page reloads.
class SetBreakpointByUrlParams {
    /// Line number to set breakpoint at.
    line_number: int @json.rename("lineNumber"),
    /// URL of the resources to set breakpoint on.
    url: string?,
    /// Regex pattern for the URLs of the resources to set breakpoints on. Either `url` or
    /// `urlRegex` must be specified.
    url_regex: string? @json.rename("urlRegex"),
    /// Script hash of the resources to set breakpoint on.
    script_hash: string? @json.rename("scriptHash"),
    /// Offset in the line to set breakpoint at.
    column_number: int? @json.rename("columnNumber"),
    /// Expression to use as a breakpoint condition. When specified, debugger will only stop on the
    /// breakpoint if this expression evaluates to true.
    condition: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBreakpointByUrl"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBreakpointByUrl"
        }
    }

    implements cdp_types.Command {
        type Response = SetBreakpointByUrlReturns;
    }
}

/// Sets JavaScript breakpoint at given location specified either by URL or URL regex. Once this
/// command is issued, all existing parsed scripts will have breakpoints resolved and returned in
/// `locations` property. Further matching script parsing will result in subsequent
/// `breakpointResolved` events issued. This logical breakpoint will survive page reloads.
class SetBreakpointByUrlReturns {
    /// Id of the created breakpoint for further reference.
    breakpoint_id: BreakpointId @json.rename("breakpointId"),
    /// List of the locations this breakpoint resolved into upon addition.
    locations: Location[],
}

/// Sets JavaScript breakpoint before each call to the given function.
/// If another function was created from the same source as a given one,
/// calling it will also trigger the breakpoint.
class SetBreakpointOnFunctionCallParams {
    /// Function object id.
    object_id: root.js_protocol.runtime.RemoteObjectId @json.rename("objectId"),
    /// Expression to use as a breakpoint condition. When specified, debugger will
    /// stop on the breakpoint if this expression evaluates to true.
    condition: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBreakpointOnFunctionCall"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBreakpointOnFunctionCall"
        }
    }

    implements cdp_types.Command {
        type Response = SetBreakpointOnFunctionCallReturns;
    }
}

/// Sets JavaScript breakpoint before each call to the given function.
/// If another function was created from the same source as a given one,
/// calling it will also trigger the breakpoint.
class SetBreakpointOnFunctionCallReturns {
    /// Id of the created breakpoint for further reference.
    breakpoint_id: BreakpointId @json.rename("breakpointId"),
}

/// Activates / deactivates all breakpoints on the page.
class SetBreakpointsActiveParams {
    /// New value for breakpoints active state.
    active: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setBreakpointsActive"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setBreakpointsActive"
        }
    }

    implements cdp_types.Command {
        type Response = SetBreakpointsActiveReturns;
    }
}

/// Activates / deactivates all breakpoints on the page.
class SetBreakpointsActiveReturns {}

/// Pause on exceptions mode.
type SetPauseOnExceptionsState = "none" | "caught" | "uncaught" | "all";

/// Defines pause on exceptions state. Can be set to stop on all exceptions, uncaught exceptions,
/// or caught exceptions, no exceptions. Initial pause on exceptions state is `none`.
class SetPauseOnExceptionsParams {
    /// Pause on exceptions mode.
    state: SetPauseOnExceptionsState,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setPauseOnExceptions"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setPauseOnExceptions"
        }
    }

    implements cdp_types.Command {
        type Response = SetPauseOnExceptionsReturns;
    }
}

/// Defines pause on exceptions state. Can be set to stop on all exceptions, uncaught exceptions,
/// or caught exceptions, no exceptions. Initial pause on exceptions state is `none`.
class SetPauseOnExceptionsReturns {}

/// Changes return value in top frame. Available only at return break position.
class SetReturnValueParams {
    /// New return value.
    new_value: root.js_protocol.runtime.CallArgument @json.rename("newValue"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setReturnValue"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setReturnValue"
        }
    }

    implements cdp_types.Command {
        type Response = SetReturnValueReturns;
    }
}

/// Changes return value in top frame. Available only at return break position.
class SetReturnValueReturns {}

/// Makes page not interrupt on any pauses (breakpoint, exception, dom exception etc).
class SetSkipAllPausesParams {
    /// New value for skip pauses state.
    skip: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setSkipAllPauses"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setSkipAllPauses"
        }
    }

    implements cdp_types.Command {
        type Response = SetSkipAllPausesReturns;
    }
}

/// Makes page not interrupt on any pauses (breakpoint, exception, dom exception etc).
class SetSkipAllPausesReturns {}

/// Changes value of variable in a callframe. Object-based scopes are not supported and must be
/// mutated manually.
class SetVariableValueParams {
    /// 0-based number of scope as was listed in scope chain. Only 'local', 'closure' and 'catch'
    /// scope types are allowed. Other scopes could be manipulated manually.
    scope_number: int @json.rename("scopeNumber"),
    /// Variable name.
    variable_name: string @json.rename("variableName"),
    /// New variable value.
    new_value: root.js_protocol.runtime.CallArgument @json.rename("newValue"),
    /// Id of callframe that holds variable.
    call_frame_id: CallFrameId @json.rename("callFrameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.setVariableValue"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.setVariableValue"
        }
    }

    implements cdp_types.Command {
        type Response = SetVariableValueReturns;
    }
}

/// Changes value of variable in a callframe. Object-based scopes are not supported and must be
/// mutated manually.
class SetVariableValueReturns {}

/// Steps into the function call.
class StepIntoParams {
    /// Debugger will pause on the execution of the first async task which was scheduled
    /// before next pause.
    break_on_async_call: bool? @json.rename("breakOnAsyncCall"),
    /// The skipList specifies location ranges that should be skipped on step into.
    skip_list: LocationRange[]? @json.rename("skipList"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.stepInto"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.stepInto"
        }
    }

    implements cdp_types.Command {
        type Response = StepIntoReturns;
    }
}

/// Steps into the function call.
class StepIntoReturns {}

/// Steps out of the function call.
class StepOutParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.stepOut"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.stepOut"
        }
    }

    implements cdp_types.Command {
        type Response = StepOutReturns;
    }
}

/// Steps out of the function call.
class StepOutReturns {}

/// Steps over the statement.
class StepOverParams {
    /// The skipList specifies location ranges that should be skipped on step over.
    skip_list: LocationRange[]? @json.rename("skipList"),
    /// Functions whose source range lies within one of the enterRanges are
    /// entered as if by stepInto, even when they are called (directly or
    /// indirectly) from a call that is stepped over.
    enter_ranges: LocationRange[]? @json.rename("enterRanges"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.stepOver"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.stepOver"
        }
    }

    implements cdp_types.Command {
        type Response = StepOverReturns;
    }
}

/// Steps over the statement.
class StepOverReturns {}

/// Pause reason.
type PausedReason = "ambiguous"
    | "assert"
    | "CSPViolation"
    | "debugCommand"
    | "DOM"
    | "EventListener"
    | "exception"
    | "instrumentation"
    | "OOM"
    | "other"
    | "promiseRejection"
    | "XHR"
    | "step";

/// Fired when the virtual machine stopped on breakpoint or exception or any other stop criteria.
class EventPaused {
    /// Call stack the virtual machine stopped on.
    call_frames: CallFrame[] @json.rename("callFrames"),
    /// Pause reason.
    reason: PausedReason,
    /// Object containing break-specific auxiliary properties.
    data: baml.json.json,
    /// Hit breakpoints IDs
    hit_breakpoints: string[]? @json.rename("hitBreakpoints"),
    /// Async stack trace, if any.
    async_stack_trace: root.js_protocol.runtime.StackTrace? @json.rename("asyncStackTrace"),
    /// Async stack trace, if any.
    async_stack_trace_id: root.js_protocol.runtime.StackTraceId? @json.rename("asyncStackTraceId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.paused"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.paused"
        }
    }
}

/// Fired when the virtual machine resumed execution.
class EventResumed {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.resumed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.resumed"
        }
    }
}

/// Fired when virtual machine fails to parse the script.
class EventScriptFailedToParse {
    /// Identifier of the script parsed.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    /// URL or name of the script parsed (if any).
    url: string,
    /// Line offset of the script within the resource with given URL (for script tags).
    start_line: int @json.rename("startLine"),
    /// Column offset of the script within the resource with given URL.
    start_column: int @json.rename("startColumn"),
    /// Last line of the script.
    end_line: int @json.rename("endLine"),
    /// Length of the last line of the script.
    end_column: int @json.rename("endColumn"),
    /// Specifies script creation context.
    execution_context_id: root.js_protocol.runtime.ExecutionContextId
        @json.rename("executionContextId"),
    /// Content hash of the script, SHA-256.
    hash: string,
    /// For Wasm modules, the content of the `build_id` custom section. For JavaScript the `debugId` magic comment.
    build_id: string @json.rename("buildId"),
    /// Embedder-specific auxiliary data likely matching {isDefault: boolean, type: 'default'|'isolated'|'worker', frameId: string}
    execution_context_aux_data: baml.json.json @json.rename("executionContextAuxData"),
    /// URL of source map associated with script (if any).
    source_map_url: string? @json.rename("sourceMapURL"),
    /// True, if this script has sourceURL.
    has_source_url: bool? @json.rename("hasSourceURL"),
    /// True, if this script is ES6 module.
    is_module: bool? @json.rename("isModule"),
    /// This script length.
    length: int?,
    /// JavaScript top stack frame of where the script parsed event was triggered if available.
    stack_trace: root.js_protocol.runtime.StackTrace? @json.rename("stackTrace"),
    /// If the scriptLanguage is WebAssembly, the code section offset in the module.
    code_offset: int? @json.rename("codeOffset"),
    /// The language of the script.
    script_language: root.js_protocol.debugger.ScriptLanguage? @json.rename("scriptLanguage"),
    /// The name the embedder supplied for this script.
    embedder_name: string? @json.rename("embedderName"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.scriptFailedToParse"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.scriptFailedToParse"
        }
    }
}

/// Fired when virtual machine parses script. This event is also fired for all known and uncollected
/// scripts upon enabling debugger.
class EventScriptParsed {
    /// Identifier of the script parsed.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    /// URL or name of the script parsed (if any).
    url: string,
    /// Line offset of the script within the resource with given URL (for script tags).
    start_line: int @json.rename("startLine"),
    /// Column offset of the script within the resource with given URL.
    start_column: int @json.rename("startColumn"),
    /// Last line of the script.
    end_line: int @json.rename("endLine"),
    /// Length of the last line of the script.
    end_column: int @json.rename("endColumn"),
    /// Specifies script creation context.
    execution_context_id: root.js_protocol.runtime.ExecutionContextId
        @json.rename("executionContextId"),
    /// Content hash of the script, SHA-256.
    hash: string,
    /// For Wasm modules, the content of the `build_id` custom section. For JavaScript the `debugId` magic comment.
    build_id: string @json.rename("buildId"),
    /// Embedder-specific auxiliary data likely matching {isDefault: boolean, type: 'default'|'isolated'|'worker', frameId: string}
    execution_context_aux_data: baml.json.json @json.rename("executionContextAuxData"),
    /// True, if this script is generated as a result of the live edit operation.
    is_live_edit: bool? @json.rename("isLiveEdit"),
    /// URL of source map associated with script (if any).
    source_map_url: string? @json.rename("sourceMapURL"),
    /// True, if this script has sourceURL.
    has_source_url: bool? @json.rename("hasSourceURL"),
    /// True, if this script is ES6 module.
    is_module: bool? @json.rename("isModule"),
    /// This script length.
    length: int?,
    /// JavaScript top stack frame of where the script parsed event was triggered if available.
    stack_trace: root.js_protocol.runtime.StackTrace? @json.rename("stackTrace"),
    /// If the scriptLanguage is WebAssembly, the code section offset in the module.
    code_offset: int? @json.rename("codeOffset"),
    /// The language of the script.
    script_language: root.js_protocol.debugger.ScriptLanguage? @json.rename("scriptLanguage"),
    /// If the scriptLanguage is WebAssembly, the source of debug symbols for the module.
    debug_symbols: root.js_protocol.debugger.DebugSymbols[]? @json.rename("debugSymbols"),
    /// The name the embedder supplied for this script.
    embedder_name: string? @json.rename("embedderName"),
    /// The list of set breakpoints in this script if calls to `setBreakpointByUrl`
    /// matches this script's URL or hash. Clients that use this list can ignore the
    /// `breakpointResolved` event. They are equivalent.
    resolved_breakpoints: ResolvedBreakpoint[]? @json.rename("resolvedBreakpoints"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Debugger.scriptParsed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Debugger.scriptParsed"
        }
    }
}
