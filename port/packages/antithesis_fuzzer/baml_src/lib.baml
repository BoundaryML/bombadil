class AntithesisError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

enum AssertType {
    Always,
    Sometimes,
    Reachability,
}

class RawAssertion {
    condition: bool,
    message: string,
    details_json: string,
    class_name: string,
    function_name: string,
    file: string,
    begin_line: int,
    begin_column: int,
    hit: bool,
    must_hit: bool,
    assert_type: AssertType,
    display_type: string,
    id: string,
}

// Coverage & fuzzer hooks (libvoidstar shim)
rust function init_coverage_module(edge_count: int, symbol_file_name: string) -> int
    throws AntithesisError

rust function notify_coverage(edge_index: int) -> void throws AntithesisError

rust function mark_state_boundary() -> void

rust function fuzz_getchar() -> int

rust function fuzz_json_data(json_payload: string) -> void throws AntithesisError

rust function is_libvoidstar_loaded() -> bool

// Environment detection
rust function is_in_guest() -> bool

rust function is_antithesis_environment() -> bool

// SDK initialization & lifecycle
rust function antithesis_init() -> void

rust function setup_complete_raw(details_json: string) -> void throws AntithesisError

rust function send_event_raw(name: string, details_json: string) -> void throws AntithesisError

// SDK assertions
rust function assert_raw(assertion: RawAssertion) -> void throws AntithesisError

// SDK randomness
rust function get_random() -> int

rust function random_bytes(length: int) -> uint8array throws AntithesisError

rust function random_int_below(bound: int) -> int throws AntithesisError

rust function random_choice_index(length: int) -> int?

function setup_complete(details_json: string = "{}") -> void throws AntithesisError {
    setup_complete_raw(details_json);
}

function send_event(name: string, details_json: string = "{}") -> void throws AntithesisError {
    send_event_raw(name, details_json);
}

function assert_always(condition: bool, message: string, details_json: string = "{}") -> void
    throws AntithesisError
{
    assert_raw(RawAssertion {
        condition: condition,
        message: message,
        details_json: details_json,
        class_name: "",
        function_name: "",
        file: "",
        begin_line: 0,
        begin_column: 0,
        hit: true,
        must_hit: true,
        assert_type: AssertType.Always,
        display_type: "Always",
        id: message,
    });
}

function assert_always_or_unreachable(
    condition: bool,
    message: string,
    details_json: string = "{}",
) -> void throws AntithesisError {
    assert_raw(RawAssertion {
        condition: condition,
        message: message,
        details_json: details_json,
        class_name: "",
        function_name: "",
        file: "",
        begin_line: 0,
        begin_column: 0,
        hit: true,
        must_hit: false,
        assert_type: AssertType.Always,
        display_type: "AlwaysOrUnreachable",
        id: message,
    });
}

function assert_sometimes(condition: bool, message: string, details_json: string = "{}") -> void
    throws AntithesisError
{
    assert_raw(RawAssertion {
        condition: condition,
        message: message,
        details_json: details_json,
        class_name: "",
        function_name: "",
        file: "",
        begin_line: 0,
        begin_column: 0,
        hit: true,
        must_hit: true,
        assert_type: AssertType.Sometimes,
        display_type: "Sometimes",
        id: message,
    });
}

function assert_reachable(message: string, details_json: string = "{}") -> void
    throws AntithesisError
{
    assert_raw(RawAssertion {
        condition: true,
        message: message,
        details_json: details_json,
        class_name: "",
        function_name: "",
        file: "",
        begin_line: 0,
        begin_column: 0,
        hit: true,
        must_hit: true,
        assert_type: AssertType.Reachability,
        display_type: "Reachable",
        id: message,
    });
}

function assert_unreachable(message: string, details_json: string = "{}") -> void
    throws AntithesisError
{
    assert_raw(RawAssertion {
        condition: false,
        message: message,
        details_json: details_json,
        class_name: "",
        function_name: "",
        file: "",
        begin_line: 0,
        begin_column: 0,
        hit: true,
        must_hit: false,
        assert_type: AssertType.Reachability,
        display_type: "Unreachable",
        id: message,
    });
}
