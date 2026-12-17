// Loading the actions and property violations of a recorded trace.
// Port of `lib/bombadil/src/shrink/trace_actions.rs`.

/// Error raised during trace loading or shrinking.
class ShrinkError {
    message: string,
    io_kind: string?,

    function new(message: string) -> ShrinkError throws never {
        ShrinkError {
            message: message,
            io_kind: null,
        }
    }

    function with_io_kind(message: string, io_kind: string) -> ShrinkError throws never {
        ShrinkError {
            message: message,
            io_kind: io_kind,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Actions and earliest property violation offsets extracted from a trace file.
class TraceActions<A> {
    actions: root.model.Recorded<A>[],
    /// Number of actions before each property's earliest violation.
    violations_earliest: map<string, int>,

    /// Maps the actions, keeping their recorded template keys.
    function map_actions<B>(self, f: (A) -> B throws never) -> TraceActions<B> throws never {
        TraceActions<B> {
            actions: self.actions.map((rec) -> { rec.map(f) }),
            violations_earliest: { ...self.violations_earliest },
        }
    }

    /// Returns `(property_name, action_count)` for the given property, or the
    /// only violated property when `property_name` is `null`.
    function select_property(self, property_name: string?) -> (string, int) throws ShrinkError {
        let keys: string[] = self.violations_earliest.keys().collect();
        keys.sort_by((a, b) -> { a.cmp(b) });
        if (!keys) {
            throw ShrinkError.new("the trace has no property violations to shrink");
        }
        let formatted_names = keys.map((n) -> { `  - ${n}` }).join("\n");
        if let name: string = property_name {
            let idx = self.violations_earliest.get(name)
                ?? throw ShrinkError.new(
                    `property \`${name}\` is not violated in the trace, violated properties are:\n${formatted_names}`,
                );
            return (name, idx);
        }
        if (keys.length() == 1) {
            let only = keys[0];
            return (only, self.violations_earliest[only]);
        }
        throw ShrinkError.new(
            `the trace has violations of multiple properties, pick one with --property:\n${formatted_names}`,
        );
    }
}

/// Loads actions and earliest property violation positions from a trace file,
/// skipping state payloads without allocating them.
function load_trace_actions<A>(trace_file_path: string) -> TraceActions<A> throws ShrinkError {
    let reader = bombadil_trace.open_trace<baml.json.json>(trace_file_path) catch (e) {
        let err: bombadil_trace.TraceError => throw ShrinkError.new(err.to_string()),
    };
    reader.without_payloads();
    defer {
        reader.close();
    }

    let actions: root.model.Recorded<A>[] = [];
    let violations_earliest: map<string, int> = {};

    while (true) {
        let maybe_state = reader.next_state() catch (e) {
            let err: bombadil_trace.TraceError => throw ShrinkError.new(err.to_string()),
        };
        let state = maybe_state ?? break;
        _extract_trace_entry<A>(state.metadata, actions, violations_earliest);
    }

    let raw_error = reader.error<baml.json.json>() catch (e) {
        let err: bombadil_trace.TraceError => throw ShrinkError.new(err.to_string()),
    };
    if (raw_error != null) {
        let trace_err = root.model.trace_error_from_json<A>(raw_error) catch (e) {
            baml.json.DecodeError => throw ShrinkError.new(e.message),
        };
        if let rec: root.model.Recorded<A> = trace_err.recorded() {
            actions.push(rec);
        }
    }

    TraceActions<A> {
        actions: actions,
        violations_earliest: violations_earliest,
    }
}

function _extract_trace_entry<A>(
    metadata: baml.json.json,
    actions: root.model.Recorded<A>[],
    violations_earliest: map<string, int>,
) -> void throws ShrinkError {
    let obj = match (metadata) {
        let m: map<string, baml.json.json> => m,
        _ => throw ShrinkError.new("expected object for trace state metadata"),
    };
    if (obj.has("action") && obj["action"] != null) {
        let action = baml.json.to<A>(obj["action"]) catch (e) {
            baml.json.DecodeError => throw ShrinkError.new(e.message),
        };
        let action_taken = _extract_action_taken(obj.get("state"));
        actions.push(root.model.Recorded<A> {
            action: action,
            template: action_taken,
        });
    }
    if let viols_raw: baml.json.json = obj.get("violations") {
        let viols = match (viols_raw) {
            let arr: baml.json.json[] => arr,
            _ => throw ShrinkError.new("expected array for trace violations"),
        };
        for (let v in viols) {
            let vobj = match (v) {
                let m: map<string, baml.json.json> => m,
                _ => throw ShrinkError.new("expected object for trace violation"),
            };
            let name_raw = vobj.get("name")
                ?? throw ShrinkError.new("missing field `name` in trace violation");
            let name = baml.json.to<string>(name_raw) catch (e) {
                baml.json.DecodeError => throw ShrinkError.new(e.message),
            };
            if (!violations_earliest.has(name)) {
                violations_earliest.set(name, actions.length());
            }
        }
    }
}

function _extract_action_taken(state_raw: baml.json.json?) -> bombadil_schema.ActionKey?
    throws ShrinkError
{
    let raw = state_raw ?? return null;
    let state_obj = match (raw) {
        let m: map<string, baml.json.json> => m,
        _ => return null,
    };
    let taken_raw = state_obj.get("action_taken") ?? return null;
    baml.json.to<bombadil_schema.ActionKey>(taken_raw) catch (e) {
        baml.json.DecodeError => throw ShrinkError.new(e.message),
    }
}

testset "trace_actions" {
    test "loads_actions_and_earliest_violations" {
        let dir = baml.fs.make_temp_dir("bombadil-trace-actions-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, "trace.bin"]);
        let file = baml.fs.open(path, "w");
        bombadil_trace.write_envelope(file, bombadil_trace.TraceDriverBrowser {});
        let lines = [
            `{"timestamp":0,"action":null,"state":{"big":[1,2,3]},"snapshots":[],"violations":[]}`,
            `{"timestamp":1,"action":"a","state":{"action_taken":"00000000000000a1"},"snapshots":[],"violations":[{"name":"p","violation":{}}]}`,
            `{"timestamp":2,"action":"b","state":{},"snapshots":[],"violations":[{"name":"q","violation":{}}]}`,
            `{"timestamp":3,"action":"c","snapshots":[],"violations":[{"name":"p","violation":{}}]}`,
        ];
        for (let line in lines) {
            bombadil_trace.write_record(file, bombadil_trace.tag.STATE, [line.to_utf8()]);
        }
        bombadil_trace.write_record(file, bombadil_trace.tag.END, []);
        file.close();

        let trace = load_trace_actions<string>(path);
        let a1 = bombadil_schema.ActionKey.new(0xa1n);
        assert.equal(trace.actions, [
            root.model.Recorded {
                action: "a",
                template: a1,
            },
            root.model.Recorded {
                action: "b",
                template: null,
            },
            root.model.Recorded {
                action: "c",
                template: null,
            },
        ]);
        assert.equal(trace.select_property("p"), ("p", 1));
        assert.equal(trace.select_property("q"), ("q", 2));
        let none_failed = {
            trace.select_property(null);
            false
        } catch (e) {
            ShrinkError => true,
        };
        assert.is_true(none_failed);
        let missing_failed = {
            trace.select_property("r");
            false
        } catch (e) {
            ShrinkError => true,
        };
        assert.is_true(missing_failed)
    }
}
