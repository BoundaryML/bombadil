// Evaluating JavaScript expressions, scripts, and function calls on a paused CDP call frame.
// Port of `lib/bombadil-browser/src/browser/evaluation.rs`.

/// Error raised when evaluating JavaScript via CDP debugger call frame fails.
class EvaluationError {
    message: string,

    function new(message: string) -> EvaluationError throws never {
        EvaluationError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Evaluates `expression` on `call_frame_id` and decodes the returned JSON value as `Output`.
function evaluate_expression_in_debugger<Output>(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId,
    expression: string,
) -> Output throws EvaluationError {
    let pending = request_expression_in_debugger(connection, session_id, call_frame_id, expression);
    let response = pending.wait() catch (e) {
        cdp.CdpError => throw EvaluationError.new(e.to_string()),
    };
    parse_expression_response<Output>(response)
}

/// Submits `Debugger.evaluateOnCallFrame` without waiting for its response.
function request_expression_in_debugger(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId,
    expression: string,
) -> cdp.PendingResponse<cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameParams>
    throws EvaluationError
{
    let params = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameParams {
        call_frame_id: call_frame_id,
        expression: expression,
        throw_on_side_effect: false,
        return_by_value: true,
    };
    connection.request(params, session_id = session_id) catch (e) {
        cdp.CdpError => throw EvaluationError.new(e.to_string()),
    }
}

/// Parses a `Debugger.evaluateOnCallFrame` response into `Output`.
function parse_expression_response<Output>(
    returns: cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameReturns,
) -> Output throws EvaluationError {
    if let exception: cdp_protocol.js_protocol.runtime.ExceptionDetails = returns.exception_details {
        throw EvaluationError.new(
            `evaluate_function failed: ${format_exception_details(exception)}`,
        );
    }

    let obj = returns.result;
    if (obj.value != null) {
        return baml.json.to<Output>(obj.value) catch (e) {
            baml.json.DecodeError => throw EvaluationError.new(e.message),
        };
    }

    if (obj.subtype == "null") {
        return baml.json.to<Output>(null) catch (e) {
            baml.json.DecodeError => throw EvaluationError.new(e.message),
        };
    }

    if (obj.type_ == "bigint") {
        if let raw: string = obj.unserializable_value {
            let stripped = if (raw.ends_with("n")) {
                raw.slice(0, raw.length() - 1)
            } else {
                raw
            };
            return baml.json.to<Output>(stripped) catch (e) {
                baml.json.DecodeError => throw EvaluationError.new(
                    `failed to parse bigint string as output: ${e.message}`,
                ),
            };
        }
    }

    throw EvaluationError.new(`no return value from function call: ${obj.type_}`);
}

/// Evaluates `script` wrapped in an IIFE on `call_frame_id` and verifies it returns no value.
function evaluate_script_in_debugger(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId,
    script: string,
) -> void throws EvaluationError {
    let params = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameParams {
        call_frame_id: call_frame_id,
        expression: `(() => { ${script} })()`,
        throw_on_side_effect: false,
        return_by_value: true,
    };
    let returns = connection.send(params, session_id = session_id) catch (e) {
        cdp.CdpError => throw EvaluationError.new(e.to_string()),
    };
    if let exception: cdp_protocol.js_protocol.runtime.ExceptionDetails = returns.exception_details {
        throw EvaluationError.new(
            `evaluate_function failed: ${format_exception_details(exception)}`,
        );
    }
    if (returns.result.value != null) {
        throw EvaluationError.new("evaluated script shouldn't return a value");
    }
}

/// Formats CDP `ExceptionDetails` into a human-readable error message with stack trace.
function format_exception_details(
    details: cdp_protocol.js_protocol.runtime.ExceptionDetails,
) -> string throws never {
    if let exc_obj: cdp_protocol.js_protocol.runtime.RemoteObject = details.exception {
        if let desc: string = exc_obj.description {
            return desc;
        }
    }

    if let stack_trace: cdp_protocol.js_protocol.runtime.StackTrace = details.stack_trace {
        let lines: string[] = [details.text];
        for (let frame in stack_trace.call_frames) {
            let location = match (details.url) {
                let u: string if u.length() > 0 =>
                    `${u}:${frame.line_number}:${frame.column_number}`,
                _ => `<anonymous>:${frame.line_number}:${frame.column_number}`,
            };
            if (!frame.function_name) {
                lines.push(`    at ${location}`);
            } else {
                lines.push(`    at ${frame.function_name} (${location})`);
            }
        }
        return lines.join("\n");
    }

    `${details.text}: line ${details.line_number}, column ${details.column_number}`
}

/// Invokes `function_expression` with JSON-encoded `arguments` on `call_frame_id`.
function evaluate_function_call_in_debugger<Output>(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId,
    function_expression: string,
    arguments: baml.json.json[],
) -> Output throws EvaluationError {
    let encoded_args = arguments.map((arg) -> {
        baml.json.stringify(arg) catch (e) {
            baml.json.SerializationError => throw EvaluationError.new(e.message),
        }
    });
    let expression = `(${function_expression})(${encoded_args.join(", ")})`;
    evaluate_expression_in_debugger<Output>(connection, session_id, call_frame_id, expression)
}

// ============================================================================
// Tests
// ============================================================================

testset "evaluation" {
    test "parse_expression_response_handles_value_null_bigint_and_errors" {
        let ok_num = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameReturns {
            result: cdp_protocol.js_protocol.runtime.RemoteObject {
                type_: "number",
                value: 42,
            },
            exception_details: null,
        };
        assert.equal(parse_expression_response<int>(ok_num), 42);

        let ok_false = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameReturns {
            result: cdp_protocol.js_protocol.runtime.RemoteObject {
                type_: "boolean",
                value: false,
            },
            exception_details: null,
        };
        assert.equal(parse_expression_response<bool>(ok_false), false);

        let ok_null = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameReturns {
            result: cdp_protocol.js_protocol.runtime.RemoteObject {
                type_: "object",
                subtype: "null",
                value: null,
            },
            exception_details: null,
        };
        assert.equal(parse_expression_response<string?>(ok_null), null);

        let ok_bigint = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameReturns {
            result: cdp_protocol.js_protocol.runtime.RemoteObject {
                type_: "bigint",
                value: null,
                unserializable_value: "9007199254740993n",
            },
            exception_details: null,
        };
        assert.equal(
            parse_expression_response<string>(ok_bigint),
            "9007199254740993",
        );

        let no_val = cdp_protocol.js_protocol.debugger.EvaluateOnCallFrameReturns {
            result: cdp_protocol.js_protocol.runtime.RemoteObject {
                type_: "undefined",
                value: null,
            },
            exception_details: null,
        };
        let err_msg = {
            parse_expression_response<int>(no_val);
            ""
        } catch (e) {
            let ee: EvaluationError => ee.message,
        };
        assert.contains(err_msg, "no return value")
    }

    test "format_exception_details_prefers_description_then_stack_then_location" {
        let with_desc = cdp_protocol.js_protocol.runtime.ExceptionDetails {
            exception_id: 1,
            text: "Uncaught",
            line_number: 5,
            column_number: 2,
            exception: cdp_protocol.js_protocol.runtime.RemoteObject {
                type_: "object",
                value: null,
                description: "TypeError: boom",
            },
            exception_meta_data: null,
        };
        assert.equal(format_exception_details(with_desc), "TypeError: boom");

        let with_stack = cdp_protocol.js_protocol.runtime.ExceptionDetails {
            exception_id: 2,
            text: "Uncaught Error",
            line_number: 1,
            column_number: 0,
            url: "app.js",
            stack_trace: cdp_protocol.js_protocol.runtime.StackTrace {
                call_frames: [
                    cdp_protocol.js_protocol.runtime.CallFrame {
                        function_name: "run",
                        script_id: "1",
                        url: "app.js",
                        line_number: 10,
                        column_number: 4,
                    },
                    cdp_protocol.js_protocol.runtime.CallFrame {
                        function_name: "",
                        script_id: "1",
                        url: "app.js",
                        line_number: 20,
                        column_number: 1,
                    },
                ],
            },
            exception_meta_data: null,
        };
        assert.equal(
            format_exception_details(with_stack),
            "Uncaught Error\n    at run (app.js:10:4)\n    at app.js:20:1",
        );

        let plain = cdp_protocol.js_protocol.runtime.ExceptionDetails {
            exception_id: 3,
            text: "SyntaxError",
            line_number: 7,
            column_number: 9,
            exception_meta_data: null,
        };
        assert.equal(
            format_exception_details(plain),
            "SyntaxError: line 7, column 9",
        )
    }
}
