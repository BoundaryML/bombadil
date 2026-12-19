// External driver traces (`trace.bin` with `TraceDriverExternal` envelope).
// Port of `lib/bombadil-rpc/src/trace.rs`.

/// Re-export of `bombadil_schema.external.ExternalTraceEntry`.
type ExternalTraceEntry = bombadil_schema.external.ExternalTraceEntry;

/// Refuses writing a trace to any path that matches a protected input or template file.
function check_output(path: string, protected: string[]) -> void
    throws bombadil.driver.DriverError
{
    for (let other in protected) {
        if (path == other || stdx.fs.same_file(path, other) || stdx.fs.same_location(path, other)) {
            throw bombadil.driver.DriverError.new(`output ${path} must differ from ${other}`);
        }
    }
}

/// Creates numbered `ExternalTraceWriter` files per fuzz run while protecting input files.
class ExternalOutputWriter {
    root_path: string,
    overwrite: bool,
    /// Inputs and the template table that numbered traces must not replace.
    protected: string[],

    implements bombadil.driver.OutputWriter<
        root.action.ExternalAction,
        root.action.ExternalActionTemplate,
        root.driver.ExternalState,
    > {
        type Writer = ExternalTraceWriter;

        function trace_writer(self, run_id: bombadil.driver.RunId) -> ExternalTraceWriter
            throws bombadil.driver.DriverError
        {
            let run_path = bombadil_trace.numbered_trace_path(self.root_path, run_id.value);
            check_output(run_path, self.protected);
            ExternalTraceWriter.initialize(run_path, self.overwrite)
        }
    }
}

/// Writes a trace file, one `ExternalTraceEntry` per state.
class ExternalTraceWriter {
    _file: bombadil_trace.TraceFileWriter<bombadil_schema.external.ExternalTraceEntry>,

    function initialize(run_path: string, overwrite: bool) -> ExternalTraceWriter
        throws bombadil.driver.DriverError
    {
        let file = bombadil_trace.TraceFileWriter.create<
            bombadil_schema.external.ExternalTraceEntry,
        >(run_path, bombadil_trace.TraceDriverExternal {}, overwrite) catch (e) {
            let err: bombadil_trace.TraceError =>
                throw bombadil.driver.DriverError.new(err.to_string()),
        };
        ExternalTraceWriter { _file: file }
    }

    function close(self) -> void throws never {
        self._file.close();
    }

    implements bombadil.driver.TraceWriter<
        root.action.ExternalAction,
        root.action.ExternalActionTemplate,
        root.driver.ExternalState,
    > {
        function write(
            self,
            state: root.driver.ExternalState,
            snapshots: bombadil_schema.Snapshot[],
            violations: bombadil.runner.PropertyViolation[],
            actions_available: bombadil.tree.Leaves<root.action.ExternalActionTemplate>,
            action_previous: bombadil.model.Picked<root.action.ExternalAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let last_action: baml.json.json = if let picked: bombadil.model.Picked<
                root.action.ExternalAction,
            > = action_previous {
                picked.action.value
            } else {
                null
            };
            let action_taken: bombadil_schema.ActionKey? = if let picked: bombadil.model.Picked<
                root.action.ExternalAction,
            > = action_previous {
                picked.template
            } else {
                null
            };
            let model = bombadil.model.StepModel.new<
                root.action.ExternalAction,
                root.action.ExternalActionTemplate,
            >(actions_available, action_taken);
            let settled: bool? = if (!state.settled) { false } else { null };
            let entry = bombadil_schema.external.ExternalTraceEntry {
                entry: bombadil_schema.TraceEntry<baml.json.json, baml.json.json> {
                    timestamp: state.timestamp(),
                    action: last_action,
                    state: state.value,
                    snapshots: [...snapshots],
                    violations: violations.map((v) -> { v.to_schema() }),
                },
                settled: settled,
                not_applied: state.not_applied,
                actions_available: model.actions_available,
                action_taken: model.action_taken,
            };
            self._file.write_state(entry, state.screenshot_png) catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw bombadil.driver.DriverError.new(err.to_string()),
            };
        }

        function write_error(
            self,
            error: bombadil.model.StepError,
            action: bombadil.model.Picked<root.action.ExternalAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let action_val: baml.json.json? = if let picked: bombadil.model.Picked<
                root.action.ExternalAction,
            > = action {
                picked.action.value
            } else {
                null
            };
            let template_key: bombadil_schema.ActionKey? = if let picked: bombadil.model.Picked<
                root.action.ExternalAction,
            > = action {
                picked.template
            } else {
                null
            };
            self._file.write_error(bombadil.model.TraceError<baml.json.json> {
                action: action_val,
                action_template_key: template_key,
                error: error,
            }) catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw bombadil.driver.DriverError.new(err.to_string()),
            };
        }

        function finish(self) -> void throws bombadil.driver.DriverError {
            self._file.finish() catch (e) {
                let err: bombadil_trace.TraceError =>
                    throw bombadil.driver.DriverError.new(err.to_string()),
            };
        }
    }
}

/// Opens an external driver trace file, verifying its `TraceDriverExternal` envelope.
function open_external_trace(
    path: string,
) -> bombadil_trace.StateReader<bombadil_schema.external.ExternalTraceEntry>
    throws bombadil.driver.DriverError
{
    let reader = bombadil_trace
        .open_trace<bombadil_schema.external.ExternalTraceEntry>(path) catch (e) {
            let err: bombadil_trace.TraceError =>
                throw bombadil.driver.DriverError.new(err.to_string()),
        };
    reader.expect_driver(bombadil_trace.TraceDriverExternal {}) catch (e) {
        let err: bombadil_trace.TraceError => {
            reader.close();
            throw bombadil.driver.DriverError.new(err.to_string());
        },
    }
}

/// Loads the actions of an external driver trace file and the earliest violation
/// of each property, for reproducing and shrinking.
function load_trace_actions(
    path: string,
) -> bombadil.shrink.TraceActions<root.action.ExternalAction> throws bombadil.driver.DriverError {
    let actions: bombadil.model.Recorded<root.action.ExternalAction>[] = [];
    let violations_earliest: map<string, int> = {};
    let states = 0;

    let reader = bombadil_trace.open_trace<baml.json.json>(path) catch (e) {
        let err: bombadil_trace.TraceError =>
            throw bombadil.driver.DriverError.new(err.to_string()),
    };
    reader.expect_driver(bombadil_trace.TraceDriverExternal {}) catch (e) {
        let err: bombadil_trace.TraceError => {
            reader.close();
            throw bombadil.driver.DriverError.new(err.to_string());
        },
    };
    reader.without_payloads();
    defer {
        reader.close();
    }

    while (true) {
        let maybe_state = reader.next_state() catch (e) {
            let err: bombadil_trace.TraceError =>
                throw bombadil.driver.DriverError.new(err.to_string()),
        };
        let state = maybe_state ?? break;
        states += 1;

        let obj = match (state.metadata) {
            let m: map<string, baml.json.json> => m,
            _ => throw bombadil.driver.DriverError.new("expected object for trace state metadata"),
        };
        let action_val: baml.json.json = if (obj.has("action")) {
            obj["action"]
        } else {
            throw bombadil.driver.DriverError.new("missing field `action` in trace state");
        };
        let action_taken: bombadil_schema.ActionKey? = if (
            obj.has("action_taken") && obj["action_taken"] != null
        ) {
            baml.json.to<bombadil_schema.ActionKey>(obj["action_taken"]) catch (e) {
                baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
            }
        } else {
            null
        };
        let violations: bombadil_schema.PropertyViolation[] = if (obj.has("violations")) {
            baml.json.to<bombadil_schema.PropertyViolation[]>(obj["violations"]) catch (e) {
                baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
            }
        } else {
            throw bombadil.driver.DriverError.new("missing field `violations` in trace state");
        };

        // The initial state has no action; later states can follow JSON null.
        if (states > 1 || action_val != null) {
            actions.push(bombadil.model.Recorded {
                action: root.action.ExternalAction.new(action_val),
                template: action_taken,
            });
        }
        for (let violation in violations) {
            if (!violations_earliest.has(violation.name)) {
                violations_earliest.set(violation.name, actions.length());
            }
        }
    }

    if (states == 0) {
        throw bombadil.driver.DriverError.new(`${path} holds no states`);
    }

    let raw_error = reader.error<baml.json.json>() catch (e) {
        let err: bombadil_trace.TraceError =>
            throw bombadil.driver.DriverError.new(err.to_string()),
    };
    if (raw_error != null) {
        let trace_err = bombadil.model.trace_error_from_json<baml.json.json>(raw_error) catch (e) {
            baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
        };
        // Pending actions always have a template key, even for JSON null.
        if (trace_err.action != null || trace_err.action_template_key != null) {
            actions.push(bombadil.model.Recorded {
                action: root.action.ExternalAction.new(trace_err.action ?? null),
                template: trace_err.action_template_key,
            });
        }
    }

    bombadil.shrink.TraceActions {
        actions: actions,
        violations_earliest: violations_earliest,
    }
}
