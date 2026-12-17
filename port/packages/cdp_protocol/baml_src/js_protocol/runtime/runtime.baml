// Generated from Chrome DevTools Protocol domain `Runtime`. Do not edit.

/// Unique script identifier.
type ScriptId = string;

type SerializationOptionsSerialization = "deep" | "json" | "idOnly";

/// Represents options for serialization. Overrides `generatePreview` and `returnByValue`.
class SerializationOptions {
    serialization: SerializationOptionsSerialization,
    /// Deep serialization depth. Default is full depth. Respected only in `deep` serialization mode.
    max_depth: int? @json.rename("maxDepth"),
    /// Embedder-specific parameters. For example if connected to V8 in Chrome these control DOM
    /// serialization via `maxNodeDepth: integer` and `includeShadowTree: "none" | "open" | "all"`.
    /// Values can be only of type string or integer.
    additional_parameters: baml.json.json @json.rename("additionalParameters"),

    @@json.omit_nulls
}

type DeepSerializedValueType = "undefined"
    | "null"
    | "string"
    | "number"
    | "boolean"
    | "bigint"
    | "regexp"
    | "date"
    | "symbol"
    | "array"
    | "object"
    | "function"
    | "map"
    | "set"
    | "weakmap"
    | "weakset"
    | "error"
    | "proxy"
    | "promise"
    | "typedarray"
    | "arraybuffer"
    | "node"
    | "window"
    | "generator";

/// Represents deep serialized value.
class DeepSerializedValue {
    type_: DeepSerializedValueType @json.rename("type"),
    value: baml.json.json,
    object_id: string? @json.rename("objectId"),
    /// Set if value reference met more then once during serialization. In such
    /// case, value is provided only to one of the serialized values. Unique
    /// per value in the scope of one CDP call.
    weak_local_object_reference: int? @json.rename("weakLocalObjectReference"),

    @@json.omit_nulls
}

/// Unique object identifier.
type RemoteObjectId = string;

/// Primitive value which cannot be JSON-stringified. Includes values `-0`, `NaN`, `Infinity`,
/// `-Infinity`, and bigint literals.
type UnserializableValue = string;

/// Object type.
type RemoteObjectType = "object"
    | "function"
    | "undefined"
    | "string"
    | "number"
    | "boolean"
    | "symbol"
    | "bigint";

/// Object subtype hint. Specified for `object` type values only.
/// NOTE: If you change anything here, make sure to also update
/// `subtype` in `ObjectPreview` and `PropertyPreview` below.
type RemoteObjectSubtype = "array"
    | "null"
    | "node"
    | "regexp"
    | "date"
    | "map"
    | "set"
    | "weakmap"
    | "weakset"
    | "iterator"
    | "generator"
    | "error"
    | "proxy"
    | "promise"
    | "typedarray"
    | "arraybuffer"
    | "dataview"
    | "webassemblymemory"
    | "wasmvalue"
    | "deferredmodule"
    | "trustedtype";

/// Mirror object referencing original JavaScript object.
class RemoteObject {
    /// Object type.
    type_: RemoteObjectType @json.rename("type"),
    /// Object subtype hint. Specified for `object` type values only.
    /// NOTE: If you change anything here, make sure to also update
    /// `subtype` in `ObjectPreview` and `PropertyPreview` below.
    subtype: RemoteObjectSubtype?,
    /// Object class (constructor) name. Specified for `object` type values only.
    class_name: string? @json.rename("className"),
    /// Remote object value in case of primitive values or JSON values (if it was requested).
    value: baml.json.json,
    /// Primitive value which can not be JSON-stringified does not have `value`, but gets this
    /// property.
    unserializable_value: UnserializableValue? @json.rename("unserializableValue"),
    /// String representation of the object.
    description: string?,
    /// Deep serialized value.
    deep_serialized_value: DeepSerializedValue? @json.rename("deepSerializedValue"),
    /// Unique object identifier (for non-primitive values).
    object_id: RemoteObjectId? @json.rename("objectId"),
    /// Preview containing abbreviated property values. Specified for `object` type values only.
    preview: ObjectPreview?,
    custom_preview: CustomPreview? @json.rename("customPreview"),

    @@json.omit_nulls
}

class CustomPreview {
    /// The JSON-stringified result of formatter.header(object, config) call.
    /// It contains json ML array that represents RemoteObject.
    header: string,
    /// If formatter returns true as a result of formatter.hasBody call then bodyGetterId will
    /// contain RemoteObjectId for the function that returns result of formatter.body(object, config) call.
    /// The result value is json ML array.
    body_getter_id: RemoteObjectId? @json.rename("bodyGetterId"),

    @@json.omit_nulls
}

/// Object type.
type ObjectPreviewType = "object"
    | "function"
    | "undefined"
    | "string"
    | "number"
    | "boolean"
    | "symbol"
    | "bigint";

/// Object subtype hint. Specified for `object` type values only.
type ObjectPreviewSubtype = "array"
    | "null"
    | "node"
    | "regexp"
    | "date"
    | "map"
    | "set"
    | "weakmap"
    | "weakset"
    | "iterator"
    | "generator"
    | "error"
    | "proxy"
    | "promise"
    | "typedarray"
    | "arraybuffer"
    | "dataview"
    | "webassemblymemory"
    | "wasmvalue"
    | "deferredmodule"
    | "trustedtype";

/// Object containing abbreviated remote object value.
class ObjectPreview {
    /// Object type.
    type_: ObjectPreviewType @json.rename("type"),
    /// Object subtype hint. Specified for `object` type values only.
    subtype: ObjectPreviewSubtype?,
    /// String representation of the object.
    description: string?,
    /// True iff some of the properties or entries of the original object did not fit.
    overflow: bool,
    /// List of the properties.
    properties: PropertyPreview[],
    /// List of the entries. Specified for `map` and `set` subtype values only.
    entries: EntryPreview[]?,

    @@json.omit_nulls
}

/// Object type. Accessor means that the property itself is an accessor property.
type PropertyPreviewType = "object"
    | "function"
    | "undefined"
    | "string"
    | "number"
    | "boolean"
    | "symbol"
    | "accessor"
    | "bigint";

/// Object subtype hint. Specified for `object` type values only.
type PropertyPreviewSubtype = "array"
    | "null"
    | "node"
    | "regexp"
    | "date"
    | "map"
    | "set"
    | "weakmap"
    | "weakset"
    | "iterator"
    | "generator"
    | "error"
    | "proxy"
    | "promise"
    | "typedarray"
    | "arraybuffer"
    | "dataview"
    | "webassemblymemory"
    | "wasmvalue"
    | "deferredmodule"
    | "trustedtype";

class PropertyPreview {
    /// Property name.
    name: string,
    /// Object type. Accessor means that the property itself is an accessor property.
    type_: PropertyPreviewType @json.rename("type"),
    /// User-friendly property value string.
    value: string?,
    /// Nested value preview.
    value_preview: ObjectPreview? @json.rename("valuePreview"),
    /// Object subtype hint. Specified for `object` type values only.
    subtype: PropertyPreviewSubtype?,

    @@json.omit_nulls
}

class EntryPreview {
    /// Preview of the key. Specified for map-like collection entries.
    key: ObjectPreview?,
    /// Preview of the value.
    value: ObjectPreview,

    @@json.omit_nulls
}

/// Object property descriptor.
class PropertyDescriptor {
    /// Property name or symbol description.
    name: string,
    /// The value associated with the property.
    value: RemoteObject?,
    /// True if the value associated with the property may be changed (data descriptors only).
    writable: bool?,
    /// A function which serves as a getter for the property, or `undefined` if there is no getter
    /// (accessor descriptors only).
    get: RemoteObject?,
    /// A function which serves as a setter for the property, or `undefined` if there is no setter
    /// (accessor descriptors only).
    set: RemoteObject?,
    /// True if the type of this property descriptor may be changed and if the property may be
    /// deleted from the corresponding object.
    configurable: bool,
    /// True if this property shows up during enumeration of the properties on the corresponding
    /// object.
    enumerable: bool,
    /// True if the result was thrown during the evaluation.
    was_thrown: bool? @json.rename("wasThrown"),
    /// True if the property is owned for the object.
    is_own: bool? @json.rename("isOwn"),
    /// Property symbol object, if the property is of the `symbol` type.
    symbol: RemoteObject?,

    @@json.omit_nulls
}

/// Object internal property descriptor. This property isn't normally visible in JavaScript code.
class InternalPropertyDescriptor {
    /// Conventional property name.
    name: string,
    /// The value associated with the property.
    value: RemoteObject?,

    @@json.omit_nulls
}

/// Object private field descriptor.
class PrivatePropertyDescriptor {
    /// Private property name.
    name: string,
    /// The value associated with the private property.
    value: RemoteObject?,
    /// A function which serves as a getter for the private property,
    /// or `undefined` if there is no getter (accessor descriptors only).
    get: RemoteObject?,
    /// A function which serves as a setter for the private property,
    /// or `undefined` if there is no setter (accessor descriptors only).
    set: RemoteObject?,

    @@json.omit_nulls
}

/// Represents function call argument. Either remote object id `objectId`, primitive `value`,
/// unserializable primitive value or neither of (for undefined) them should be specified.
class CallArgument {
    /// Primitive value or serializable javascript object.
    value: baml.json.json,
    /// Primitive value which can not be JSON-stringified.
    unserializable_value: UnserializableValue? @json.rename("unserializableValue"),
    /// Remote object handle.
    object_id: RemoteObjectId? @json.rename("objectId"),

    @@json.omit_nulls
}

/// Id of an execution context.
type ExecutionContextId = int;

/// Description of an isolated world.
class ExecutionContextDescription {
    /// Unique id of the execution context. It can be used to specify in which execution context
    /// script evaluation should be performed.
    id: ExecutionContextId,
    /// Execution context origin.
    origin: string,
    /// Human readable name describing given context.
    name: string,
    /// A system-unique execution context identifier. Unlike the id, this is unique across
    /// multiple processes, so can be reliably used to identify specific context while backend
    /// performs a cross-process navigation.
    unique_id: string @json.rename("uniqueId"),
    /// Embedder-specific auxiliary data likely matching {isDefault: boolean, type: 'default'|'isolated'|'worker', frameId: string}
    aux_data: baml.json.json @json.rename("auxData"),

    @@json.omit_nulls
}

/// Detailed information about exception (or error) that was thrown during script compilation or
/// execution.
class ExceptionDetails {
    /// Exception id.
    exception_id: int @json.rename("exceptionId"),
    /// Exception text, which should be used together with exception object when available.
    text: string,
    /// Line number of the exception location (0-based).
    line_number: int @json.rename("lineNumber"),
    /// Column number of the exception location (0-based).
    column_number: int @json.rename("columnNumber"),
    /// Script ID of the exception location.
    script_id: ScriptId? @json.rename("scriptId"),
    /// URL of the exception location, to be used when the script was not reported.
    url: string?,
    /// JavaScript stack trace if available.
    stack_trace: StackTrace? @json.rename("stackTrace"),
    /// Exception object if available.
    exception: RemoteObject?,
    /// Identifier of the context where exception happened.
    execution_context_id: ExecutionContextId? @json.rename("executionContextId"),
    /// Dictionary with entries of meta data that the client associated
    /// with this exception, such as information about associated network
    /// requests, etc.
    exception_meta_data: baml.json.json @json.rename("exceptionMetaData"),

    @@json.omit_nulls
}

/// Number of milliseconds since epoch.
type Timestamp = float;

/// Number of milliseconds.
type TimeDelta = float;

/// Stack entry for runtime errors and assertions.
class CallFrame {
    /// JavaScript function name.
    function_name: string @json.rename("functionName"),
    /// JavaScript script id.
    script_id: ScriptId @json.rename("scriptId"),
    /// JavaScript script name or url.
    url: string,
    /// JavaScript script line number (0-based).
    line_number: int @json.rename("lineNumber"),
    /// JavaScript script column number (0-based).
    column_number: int @json.rename("columnNumber"),
}

/// Call frames for assertions or error messages.
class StackTrace {
    /// String label of this stack trace. For async traces this may be a name of the function that
    /// initiated the async call.
    description: string?,
    /// JavaScript function name.
    call_frames: CallFrame[] @json.rename("callFrames"),
    /// Asynchronous JavaScript stack trace that preceded this stack, if available.
    parent: StackTrace?,
    /// Asynchronous JavaScript stack trace that preceded this stack, if available.
    parent_id: StackTraceId? @json.rename("parentId"),

    @@json.omit_nulls
}

/// Unique identifier of current debugger.
type UniqueDebuggerId = string;

/// If `debuggerId` is set stack trace comes from another debugger and can be resolved there. This
/// allows to track cross-debugger calls. See `Runtime.StackTrace` and `Debugger.paused` for usages.
class StackTraceId {
    id: string,
    debugger_id: UniqueDebuggerId? @json.rename("debuggerId"),

    @@json.omit_nulls
}

/// Add handler to promise with given promise object id.
class AwaitPromiseParams {
    /// Identifier of the promise.
    promise_object_id: RemoteObjectId @json.rename("promiseObjectId"),
    /// Whether the result is expected to be a JSON object that should be sent by value.
    return_by_value: bool? @json.rename("returnByValue"),
    /// Whether preview should be generated for the result.
    generate_preview: bool? @json.rename("generatePreview"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.awaitPromise"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.awaitPromise"
        }
    }

    implements cdp_types.Command {
        type Response = AwaitPromiseReturns;
    }
}

/// Add handler to promise with given promise object id.
class AwaitPromiseReturns {
    /// Promise result. Will contain rejected value if promise was rejected.
    result: RemoteObject,
    /// Exception details if stack strace is available.
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Calls function with given declaration on the given object. Object group of the result is
/// inherited from the target object.
class CallFunctionOnParams {
    /// Declaration of the function to call.
    function_declaration: string @json.rename("functionDeclaration"),
    /// Identifier of the object to call function on. Either objectId or executionContextId should
    /// be specified.
    object_id: RemoteObjectId? @json.rename("objectId"),
    /// Call arguments. All call arguments must belong to the same JavaScript world as the target
    /// object.
    arguments: CallArgument[]?,
    /// In silent mode exceptions thrown during evaluation are not reported and do not pause
    /// execution. Overrides `setPauseOnException` state.
    silent: bool?,
    /// Whether the result is expected to be a JSON object which should be sent by value.
    /// Can be overriden by `serializationOptions`.
    return_by_value: bool? @json.rename("returnByValue"),
    /// Whether preview should be generated for the result.
    generate_preview: bool? @json.rename("generatePreview"),
    /// Whether execution should be treated as initiated by user in the UI.
    user_gesture: bool? @json.rename("userGesture"),
    /// Whether execution should `await` for resulting value and return once awaited promise is
    /// resolved.
    await_promise: bool? @json.rename("awaitPromise"),
    /// Specifies execution context which global object will be used to call function on. Either
    /// executionContextId or objectId should be specified.
    execution_context_id: ExecutionContextId? @json.rename("executionContextId"),
    /// Symbolic group name that can be used to release multiple objects. If objectGroup is not
    /// specified and objectId is, objectGroup will be inherited from object.
    object_group: string? @json.rename("objectGroup"),
    /// Whether to throw an exception if side effect cannot be ruled out during evaluation.
    throw_on_side_effect: bool? @json.rename("throwOnSideEffect"),
    /// An alternative way to specify the execution context to call function on.
    /// Compared to contextId that may be reused across processes, this is guaranteed to be
    /// system-unique, so it can be used to prevent accidental function call
    /// in context different than intended (e.g. as a result of navigation across process
    /// boundaries).
    /// This is mutually exclusive with `executionContextId`.
    unique_context_id: string? @json.rename("uniqueContextId"),
    /// Specifies the result serialization. If provided, overrides
    /// `generatePreview` and `returnByValue`.
    serialization_options: SerializationOptions? @json.rename("serializationOptions"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.callFunctionOn"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.callFunctionOn"
        }
    }

    implements cdp_types.Command {
        type Response = CallFunctionOnReturns;
    }
}

/// Calls function with given declaration on the given object. Object group of the result is
/// inherited from the target object.
class CallFunctionOnReturns {
    /// Call result.
    result: RemoteObject,
    /// Exception details.
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Compiles expression.
class CompileScriptParams {
    /// Expression to compile.
    expression: string,
    /// Source url to be set for the script.
    source_url: string @json.rename("sourceURL"),
    /// Specifies whether the compiled script should be persisted.
    persist_script: bool @json.rename("persistScript"),
    /// Specifies in which execution context to perform script run. If the parameter is omitted the
    /// evaluation will be performed in the context of the inspected page.
    execution_context_id: ExecutionContextId? @json.rename("executionContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.compileScript"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.compileScript"
        }
    }

    implements cdp_types.Command {
        type Response = CompileScriptReturns;
    }
}

/// Compiles expression.
class CompileScriptReturns {
    /// Id of the script.
    script_id: ScriptId? @json.rename("scriptId"),
    /// Exception details.
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Disables reporting of execution contexts creation.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables reporting of execution contexts creation.
class DisableReturns {}

/// Discards collected exceptions and console API calls.
class DiscardConsoleEntriesParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.discardConsoleEntries"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.discardConsoleEntries"
        }
    }

    implements cdp_types.Command {
        type Response = DiscardConsoleEntriesReturns;
    }
}

/// Discards collected exceptions and console API calls.
class DiscardConsoleEntriesReturns {}

/// Enables reporting of execution contexts creation by means of `executionContextCreated` event.
/// When the reporting gets enabled the event will be sent immediately for each existing execution
/// context.
class EnableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables reporting of execution contexts creation by means of `executionContextCreated` event.
/// When the reporting gets enabled the event will be sent immediately for each existing execution
/// context.
class EnableReturns {}

/// Evaluates expression on global object.
class EvaluateParams {
    /// Expression to evaluate.
    expression: string,
    /// Symbolic group name that can be used to release multiple objects.
    object_group: string? @json.rename("objectGroup"),
    /// Determines whether Command Line API should be available during the evaluation.
    include_command_line_api: bool? @json.rename("includeCommandLineAPI"),
    /// In silent mode exceptions thrown during evaluation are not reported and do not pause
    /// execution. Overrides `setPauseOnException` state.
    silent: bool?,
    /// Specifies in which execution context to perform evaluation. If the parameter is omitted the
    /// evaluation will be performed in the context of the inspected page.
    /// This is mutually exclusive with `uniqueContextId`, which offers an
    /// alternative way to identify the execution context that is more reliable
    /// in a multi-process environment.
    context_id: ExecutionContextId? @json.rename("contextId"),
    /// Whether the result is expected to be a JSON object that should be sent by value.
    return_by_value: bool? @json.rename("returnByValue"),
    /// Whether preview should be generated for the result.
    generate_preview: bool? @json.rename("generatePreview"),
    /// Whether execution should be treated as initiated by user in the UI.
    user_gesture: bool? @json.rename("userGesture"),
    /// Whether execution should `await` for resulting value and return once awaited promise is
    /// resolved.
    await_promise: bool? @json.rename("awaitPromise"),
    /// Whether to throw an exception if side effect cannot be ruled out during evaluation.
    /// This implies `disableBreaks` below.
    throw_on_side_effect: bool? @json.rename("throwOnSideEffect"),
    /// Terminate execution after timing out (number of milliseconds).
    timeout: TimeDelta?,
    /// Disable breakpoints during execution.
    disable_breaks: bool? @json.rename("disableBreaks"),
    /// Setting this flag to true enables `let` re-declaration and top-level `await`.
    /// Note that `let` variables can only be re-declared if they originate from
    /// `replMode` themselves.
    repl_mode: bool? @json.rename("replMode"),
    /// The Content Security Policy (CSP) for the target might block 'unsafe-eval'
    /// which includes eval(), Function(), setTimeout() and setInterval()
    /// when called with non-callable arguments. This flag bypasses CSP for this
    /// evaluation and allows unsafe-eval. Defaults to true.
    allow_unsafe_eval_blocked_by_csp: bool? @json.rename("allowUnsafeEvalBlockedByCSP"),
    /// An alternative way to specify the execution context to evaluate in.
    /// Compared to contextId that may be reused across processes, this is guaranteed to be
    /// system-unique, so it can be used to prevent accidental evaluation of the expression
    /// in context different than intended (e.g. as a result of navigation across process
    /// boundaries).
    /// This is mutually exclusive with `contextId`.
    unique_context_id: string? @json.rename("uniqueContextId"),
    /// Specifies the result serialization. If provided, overrides
    /// `generatePreview` and `returnByValue`.
    serialization_options: SerializationOptions? @json.rename("serializationOptions"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.evaluate"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.evaluate"
        }
    }

    implements cdp_types.Command {
        type Response = EvaluateReturns;
    }
}

/// Evaluates expression on global object.
class EvaluateReturns {
    /// Evaluation result.
    result: RemoteObject,
    /// Exception details.
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Returns the isolate id.
class GetIsolateIdParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.getIsolateId"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.getIsolateId"
        }
    }

    implements cdp_types.Command {
        type Response = GetIsolateIdReturns;
    }
}

/// Returns the isolate id.
class GetIsolateIdReturns {
    /// The isolate id.
    id: string,
}

/// Returns the JavaScript heap usage.
/// It is the total usage of the corresponding isolate not scoped to a particular Runtime.
class GetHeapUsageParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.getHeapUsage"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.getHeapUsage"
        }
    }

    implements cdp_types.Command {
        type Response = GetHeapUsageReturns;
    }
}

/// Returns the JavaScript heap usage.
/// It is the total usage of the corresponding isolate not scoped to a particular Runtime.
class GetHeapUsageReturns {
    /// Used JavaScript heap size in bytes.
    used_size: float @json.rename("usedSize"),
    /// Allocated JavaScript heap size in bytes.
    total_size: float @json.rename("totalSize"),
    /// Used size in bytes in the embedder's garbage-collected heap.
    embedder_heap_used_size: float @json.rename("embedderHeapUsedSize"),
    /// Size in bytes of backing storage for array buffers and external strings.
    backing_storage_size: float @json.rename("backingStorageSize"),
}

/// Returns properties of a given object. Object group of the result is inherited from the target
/// object.
class GetPropertiesParams {
    /// Identifier of the object to return properties for.
    object_id: RemoteObjectId @json.rename("objectId"),
    /// If true, returns properties belonging only to the element itself, not to its prototype
    /// chain.
    own_properties: bool? @json.rename("ownProperties"),
    /// If true, returns accessor properties (with getter/setter) only; internal properties are not
    /// returned either.
    accessor_properties_only: bool? @json.rename("accessorPropertiesOnly"),
    /// Whether preview should be generated for the results.
    generate_preview: bool? @json.rename("generatePreview"),
    /// If true, returns non-indexed properties only.
    non_indexed_properties_only: bool? @json.rename("nonIndexedPropertiesOnly"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.getProperties"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.getProperties"
        }
    }

    implements cdp_types.Command {
        type Response = GetPropertiesReturns;
    }
}

/// Returns properties of a given object. Object group of the result is inherited from the target
/// object.
class GetPropertiesReturns {
    /// Object properties.
    result: PropertyDescriptor[],
    /// Internal object properties (only of the element itself).
    internal_properties: InternalPropertyDescriptor[]? @json.rename("internalProperties"),
    /// Object private properties.
    private_properties: PrivatePropertyDescriptor[]? @json.rename("privateProperties"),
    /// Exception details.
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Returns all let, const and class variables from global scope.
class GlobalLexicalScopeNamesParams {
    /// Specifies in which execution context to lookup global scope variables.
    execution_context_id: ExecutionContextId? @json.rename("executionContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.globalLexicalScopeNames"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.globalLexicalScopeNames"
        }
    }

    implements cdp_types.Command {
        type Response = GlobalLexicalScopeNamesReturns;
    }
}

/// Returns all let, const and class variables from global scope.
class GlobalLexicalScopeNamesReturns {
    names: string[],
}

class QueryObjectsParams {
    /// Identifier of the prototype to return objects for.
    prototype_object_id: RemoteObjectId @json.rename("prototypeObjectId"),
    /// Symbolic group name that can be used to release the results.
    object_group: string? @json.rename("objectGroup"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.queryObjects"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.queryObjects"
        }
    }

    implements cdp_types.Command {
        type Response = QueryObjectsReturns;
    }
}

class QueryObjectsReturns {
    /// Array with objects.
    objects: RemoteObject,
}

/// Releases remote object with given id.
class ReleaseObjectParams {
    /// Identifier of the object to release.
    object_id: RemoteObjectId @json.rename("objectId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.releaseObject"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.releaseObject"
        }
    }

    implements cdp_types.Command {
        type Response = ReleaseObjectReturns;
    }
}

/// Releases remote object with given id.
class ReleaseObjectReturns {}

/// Releases all remote objects that belong to a given group.
class ReleaseObjectGroupParams {
    /// Symbolic object group name.
    object_group: string @json.rename("objectGroup"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.releaseObjectGroup"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.releaseObjectGroup"
        }
    }

    implements cdp_types.Command {
        type Response = ReleaseObjectGroupReturns;
    }
}

/// Releases all remote objects that belong to a given group.
class ReleaseObjectGroupReturns {}

/// Tells inspected instance to run if it was waiting for debugger to attach.
class RunIfWaitingForDebuggerParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.runIfWaitingForDebugger"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.runIfWaitingForDebugger"
        }
    }

    implements cdp_types.Command {
        type Response = RunIfWaitingForDebuggerReturns;
    }
}

/// Tells inspected instance to run if it was waiting for debugger to attach.
class RunIfWaitingForDebuggerReturns {}

/// Runs script with given id in a given context.
class RunScriptParams {
    /// Id of the script to run.
    script_id: ScriptId @json.rename("scriptId"),
    /// Specifies in which execution context to perform script run. If the parameter is omitted the
    /// evaluation will be performed in the context of the inspected page.
    execution_context_id: ExecutionContextId? @json.rename("executionContextId"),
    /// Symbolic group name that can be used to release multiple objects.
    object_group: string? @json.rename("objectGroup"),
    /// In silent mode exceptions thrown during evaluation are not reported and do not pause
    /// execution. Overrides `setPauseOnException` state.
    silent: bool?,
    /// Determines whether Command Line API should be available during the evaluation.
    include_command_line_api: bool? @json.rename("includeCommandLineAPI"),
    /// Whether the result is expected to be a JSON object which should be sent by value.
    return_by_value: bool? @json.rename("returnByValue"),
    /// Whether preview should be generated for the result.
    generate_preview: bool? @json.rename("generatePreview"),
    /// Whether execution should `await` for resulting value and return once awaited promise is
    /// resolved.
    await_promise: bool? @json.rename("awaitPromise"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.runScript"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.runScript"
        }
    }

    implements cdp_types.Command {
        type Response = RunScriptReturns;
    }
}

/// Runs script with given id in a given context.
class RunScriptReturns {
    /// Run result.
    result: RemoteObject,
    /// Exception details.
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Enables or disables async call stacks tracking.
class SetAsyncCallStackDepthParams {
    /// Maximum depth of async call stacks. Setting to `0` will effectively disable collecting async
    /// call stacks (default).
    max_depth: int @json.rename("maxDepth"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.setAsyncCallStackDepth"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.setAsyncCallStackDepth"
        }
    }

    implements cdp_types.Command {
        type Response = SetAsyncCallStackDepthReturns;
    }
}

/// Enables or disables async call stacks tracking.
class SetAsyncCallStackDepthReturns {}

class SetCustomObjectFormatterEnabledParams {
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.setCustomObjectFormatterEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.setCustomObjectFormatterEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetCustomObjectFormatterEnabledReturns;
    }
}

class SetCustomObjectFormatterEnabledReturns {}

class SetMaxCallStackSizeToCaptureParams {
    size: int,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.setMaxCallStackSizeToCapture"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.setMaxCallStackSizeToCapture"
        }
    }

    implements cdp_types.Command {
        type Response = SetMaxCallStackSizeToCaptureReturns;
    }
}

class SetMaxCallStackSizeToCaptureReturns {}

/// Terminate current or next JavaScript execution.
/// Will cancel the termination when the outer-most script execution ends.
class TerminateExecutionParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.terminateExecution"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.terminateExecution"
        }
    }

    implements cdp_types.Command {
        type Response = TerminateExecutionReturns;
    }
}

/// Terminate current or next JavaScript execution.
/// Will cancel the termination when the outer-most script execution ends.
class TerminateExecutionReturns {}

/// If executionContextId is empty, adds binding with the given name on the
/// global objects of all inspected contexts, including those created later,
/// bindings survive reloads.
/// Binding function takes exactly one argument, this argument should be string,
/// in case of any other input, function throws an exception.
/// Each binding function call produces Runtime.bindingCalled notification.
class AddBindingParams {
    name: string,
    /// If specified, the binding is exposed to the executionContext with
    /// matching name, even for contexts created after the binding is added.
    /// See also `ExecutionContext.name` and `worldName` parameter to
    /// `Page.addScriptToEvaluateOnNewDocument`.
    /// This parameter is mutually exclusive with `executionContextId`.
    execution_context_name: string? @json.rename("executionContextName"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.addBinding"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.addBinding"
        }
    }

    implements cdp_types.Command {
        type Response = AddBindingReturns;
    }
}

/// If executionContextId is empty, adds binding with the given name on the
/// global objects of all inspected contexts, including those created later,
/// bindings survive reloads.
/// Binding function takes exactly one argument, this argument should be string,
/// in case of any other input, function throws an exception.
/// Each binding function call produces Runtime.bindingCalled notification.
class AddBindingReturns {}

/// This method does not remove binding function from global object but
/// unsubscribes current runtime agent from Runtime.bindingCalled notifications.
class RemoveBindingParams {
    name: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.removeBinding"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.removeBinding"
        }
    }

    implements cdp_types.Command {
        type Response = RemoveBindingReturns;
    }
}

/// This method does not remove binding function from global object but
/// unsubscribes current runtime agent from Runtime.bindingCalled notifications.
class RemoveBindingReturns {}

/// This method tries to lookup and populate exception details for a
/// JavaScript Error object.
/// Note that the stackTrace portion of the resulting exceptionDetails will
/// only be populated if the Runtime domain was enabled at the time when the
/// Error was thrown.
class GetExceptionDetailsParams {
    /// The error object for which to resolve the exception details.
    error_object_id: RemoteObjectId @json.rename("errorObjectId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.getExceptionDetails"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.getExceptionDetails"
        }
    }

    implements cdp_types.Command {
        type Response = GetExceptionDetailsReturns;
    }
}

/// This method tries to lookup and populate exception details for a
/// JavaScript Error object.
/// Note that the stackTrace portion of the resulting exceptionDetails will
/// only be populated if the Runtime domain was enabled at the time when the
/// Error was thrown.
class GetExceptionDetailsReturns {
    exception_details: ExceptionDetails? @json.rename("exceptionDetails"),

    @@json.omit_nulls
}

/// Notification is issued every time when binding is called.
class EventBindingCalled {
    name: string,
    payload: string,
    /// Identifier of the context where the call was made.
    execution_context_id: ExecutionContextId @json.rename("executionContextId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.bindingCalled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.bindingCalled"
        }
    }
}

/// Type of the call.
type ConsoleApiCalledType = "log"
    | "debug"
    | "info"
    | "error"
    | "warning"
    | "dir"
    | "dirxml"
    | "table"
    | "trace"
    | "clear"
    | "startGroup"
    | "startGroupCollapsed"
    | "endGroup"
    | "assert"
    | "profile"
    | "profileEnd"
    | "count"
    | "timeEnd";

/// Issued when console API was called.
class EventConsoleApiCalled {
    /// Type of the call.
    type_: ConsoleApiCalledType @json.rename("type"),
    /// Call arguments.
    args: RemoteObject[],
    /// Identifier of the context where the call was made.
    execution_context_id: ExecutionContextId @json.rename("executionContextId"),
    /// Call timestamp.
    timestamp: Timestamp,
    /// Stack trace captured when the call was made. The async stack chain is automatically reported for
    /// the following call types: `assert`, `error`, `trace`, `warning`. For other types the async call
    /// chain can be retrieved using `Debugger.getStackTrace` and `stackTrace.parentId` field.
    stack_trace: StackTrace? @json.rename("stackTrace"),
    /// Console context descriptor for calls on non-default console context (not console.*):
    /// 'anonymous#unique-logger-id' for call on unnamed context, 'name#unique-logger-id' for call
    /// on named context.
    context: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.consoleAPICalled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.consoleAPICalled"
        }
    }
}

/// Issued when unhandled exception was revoked.
class EventExceptionRevoked {
    /// Reason describing why exception was revoked.
    reason: string,
    /// The id of revoked exception, as reported in `exceptionThrown`.
    exception_id: int @json.rename("exceptionId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.exceptionRevoked"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.exceptionRevoked"
        }
    }
}

/// Issued when exception was thrown and unhandled.
class EventExceptionThrown {
    /// Timestamp of the exception.
    timestamp: Timestamp,
    exception_details: ExceptionDetails @json.rename("exceptionDetails"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.exceptionThrown"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.exceptionThrown"
        }
    }
}

/// Issued when new execution context is created.
class EventExecutionContextCreated {
    /// A newly created execution context.
    context: ExecutionContextDescription,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.executionContextCreated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.executionContextCreated"
        }
    }
}

/// Issued when execution context is destroyed.
class EventExecutionContextDestroyed {
    /// Unique Id of the destroyed context
    execution_context_unique_id: string @json.rename("executionContextUniqueId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.executionContextDestroyed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.executionContextDestroyed"
        }
    }
}

/// Issued when all executionContexts were cleared in browser
class EventExecutionContextsCleared {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.executionContextsCleared"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.executionContextsCleared"
        }
    }
}

/// Issued when object should be inspected (for example, as a result of inspect() command line API
/// call).
class EventInspectRequested {
    object: RemoteObject,
    hints: baml.json.json,
    /// Identifier of the context where the call was made.
    execution_context_id: ExecutionContextId? @json.rename("executionContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Runtime.inspectRequested"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Runtime.inspectRequested"
        }
    }
}
