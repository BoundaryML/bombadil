enum JsErrorKind {
    Runtime,
    Syntax,
    Type,
    InvalidArgument,
    UndefinedValue,
    Specification,
}

class JsError {
    kind: JsErrorKind,
    name: string,
    message: string,
    stack: string,

    implements baml.ToString {
        function to_string(self) -> string {
            if (self.stack) {
                `${self.name}: ${self.message}\n${self.stack}`
            } else if (self.name) {
                `${self.name}: ${self.message}`
            } else {
                self.message
            }
        }
    }
}

enum ConsoleLevel {
    Log,
    Warn,
    Error,
}

class ConsoleEntry {
    level: ConsoleLevel,
    message: string,
}

class JsUndefined {}

class JsValue {
    value: baml.json.json,
}

type JsEvalResult = JsUndefined | JsValue;

class StringKey {
    name: string,
}

class SymbolKey {
    description: string?,
}

type JsPropertyKey = StringKey | SymbolKey;

class FormulaPure {
    value: bool,
    pretty: string,
}

class FormulaThunk {
    func_id: int,
    pretty: string,
}

class FormulaNot {
    subformula: JsFormula,
}

class FormulaAnd {
    left: JsFormula,
    right: JsFormula,
}

class FormulaOr {
    left: JsFormula,
    right: JsFormula,
}

class FormulaImplies {
    left: JsFormula,
    right: JsFormula,
}

class FormulaNext {
    subformula: JsFormula,
}

class FormulaAlways {
    subformula: JsFormula,
    bound_millis: int?,
}

class FormulaEventually {
    subformula: JsFormula,
    bound_millis: int?,
}

type JsFormula = FormulaPure
    | FormulaThunk
    | FormulaNot
    | FormulaAnd
    | FormulaOr
    | FormulaImplies
    | FormulaNext
    | FormulaAlways
    | FormulaEventually;

class NamedFormula {
    name: string,
    formula: JsFormula,
}

class ActionGeneratorRef {
    name: string,
    id: int,
}

class LoadedSpec {
    properties: NamedFormula[],
    action_generators: ActionGeneratorRef[],
    extractor_count: int,
}

class ThunkEvalResult {
    accessed_indices: int[],
    formula: JsFormula,
}

/// Replaces lone UTF-16 surrogate escapes (`\ud800`..`\udfff`) in JSON text
/// with `\ufffd`. Returns `null` when no lone surrogates are present.
rust function replace_lone_surrogates(json_text: string) -> string?

/// Persistent, thread-safe Boa JavaScript runtime.
rust class JsRuntime {
    rust function new() -> JsRuntime throws JsError

    // Script & module evaluation
    rust function eval(self, code: string) -> void throws JsError
    rust function eval_value(self, code: string) -> JsEvalResult throws JsError
    rust function eval_json(self, code: string) -> baml.json.json throws JsError
    rust function eval_string(self, code: string) -> string throws JsError
    rust function eval_handle(self, code: string) -> int throws JsError
    rust function eval_module(self, code: string) -> int throws JsError

    // Global state and function invocation
    rust function set_global_json(self, name: string, value: baml.json.json) -> void throws JsError
    rust function get_global_value(self, name: string) -> JsEvalResult throws JsError
    rust function get_global_json(self, name: string) -> baml.json.json throws JsError
    rust function has_global(self, name: string) -> bool throws JsError
    rust function delete_global(self, name: string) -> bool throws JsError
    rust function set_global_handle(self, name: string, handle: int) -> void throws JsError
    rust function get_global_handle(self, name: string) -> int throws JsError
    rust function call_global(self, name: string, args: baml.json.json[]) -> JsEvalResult
        throws JsError
    rust function call_path(self, path: string[], args: baml.json.json[]) -> JsEvalResult
        throws JsError

    // Object handles, reflection, and calls
    rust function handle_to_value(self, handle: int) -> JsEvalResult throws JsError
    rust function handle_type_of(self, handle: int) -> string throws JsError
    rust function handle_display(self, handle: int) -> string throws JsError
    rust function get_property_handle(self, handle: int, key: string) -> int throws JsError
    rust function get_property_value(self, handle: int, key: string) -> JsEvalResult throws JsError
    rust function set_property_json(self, handle: int, key: string, value: baml.json.json) -> void
        throws JsError
    rust function set_property_handle(self, handle: int, key: string, value_handle: int) -> void
        throws JsError
    rust function own_property_keys(self, handle: int) -> JsPropertyKey[] throws JsError
    rust function instance_of(self, handle: int, constructor_handle: int) -> bool throws JsError
    rust function has_prototype_of(self, handle: int, constructor_handle: int) -> bool
        throws JsError
    rust function call_handle(
        self,
        fn_handle: int,
        this_handle: int?,
        args: baml.json.json[],
    ) -> JsEvalResult throws JsError
    rust function call_handle_raw(
        self,
        fn_handle: int,
        this_handle: int?,
        arg_handles: int[],
    ) -> int throws JsError
    rust function call_method(
        self,
        obj_handle: int,
        method: string,
        args: baml.json.json[],
    ) -> JsEvalResult throws JsError
    rust function release_handle(self, handle: int) -> bool
    rust function handle_count(self) -> int

    // Console capture
    rust function drain_console_logs(self) -> ConsoleEntry[]
    rust function console_logs(self) -> ConsoleEntry[]

    // Bombadil specification & extractor runtime
    rust function load_bombadil_spec(self, bundle_code: string) -> LoadedSpec throws JsError
    rust function load_bombadil_runtime(self, bundle_code: string) -> int throws JsError
    rust function update_extractors(self, values: baml.json.json[]) -> void throws JsError
    rust function eval_thunk_tracked(self, thunk_id: int) -> ThunkEvalResult throws JsError
    rust function generate_actions(self, generator_id: int) -> baml.json.json throws JsError
    rust function run_extractors(self, state: baml.json.json) -> baml.json.json throws JsError
    rust function run_extractors_with_handle(self, state_handle: int) -> baml.json.json
        throws JsError
    rust function run_terminal_extractors(
        self,
        frame: pty_ghostty.GridSnapshot,
        exit_status: baml.json.json,
        last_action: baml.json.json,
    ) -> baml.json.json throws JsError
}
