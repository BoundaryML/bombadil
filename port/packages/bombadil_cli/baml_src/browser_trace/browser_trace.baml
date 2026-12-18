// Reading binary browser traces and their embedded screenshots.
// Port of `lib/bombadil-cli/src/browser_trace.rs`.

/// Error raised when reading or validating a browser trace file fails.
class BrowserTraceError {
    message: string,

    function new(message: string) -> BrowserTraceError throws never {
        BrowserTraceError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// The media type of a screenshot format recorded in a binary trace, or `null`
/// for a format Bombadil doesn't write.
function screenshot_media_type(format: string) -> string? throws never {
    match (format) {
        "png" => "image/png",
        "jpeg" => "image/jpeg",
        _ => null,
    }
}

type BrowserStates = bombadil_trace.StateReader<bombadil_schema.browser.BrowserTraceEntry>;

/// Opens a binary browser trace.
function open_binary(file: string) -> BrowserStates throws BrowserTraceError {
    let reader = bombadil_trace
        .open_trace<bombadil_schema.browser.BrowserTraceEntry>(file) catch (e) {
            let te: bombadil_trace.TraceError => throw BrowserTraceError.new(te.to_string()),
        };
    reader.expect_driver(bombadil_trace.TraceDriverBrowser {}) catch (e) {
        let te: bombadil_trace.TraceError => {
            reader.close();
            throw BrowserTraceError.new(te.to_string());
        },
    }
}

/// The recorded actions of the browser trace at `path`, for replaying.
function load_actions(
    path: string,
) -> bombadil.model.Recorded<bombadil_schema.browser.BrowserAction>[] throws BrowserTraceError {
    load_trace_actions(path).actions
}

/// The actions of the browser trace at `path` and the earliest violation of
/// each property, for shrinking. Reads only `action`, `state.action_taken`, and
/// `violations[*].name`, skipping `snapshots` and payloads.
function load_trace_actions(
    path: string,
) -> bombadil.shrink.TraceActions<bombadil_schema.browser.BrowserAction> throws BrowserTraceError {
    let file = root.output_path.resolve_browser_trace_file(path) catch (e) {
        let oe: root.output_path.OutputPathError => throw BrowserTraceError.new(oe.to_string()),
    };

    let reader = bombadil_trace.open_trace<baml.json.json>(file) catch (e) {
        let te: bombadil_trace.TraceError => throw BrowserTraceError.new(te.to_string()),
    };
    let browser_reader = reader.expect_driver(bombadil_trace.TraceDriverBrowser {}) catch (e) {
        let te: bombadil_trace.TraceError => {
            reader.close();
            throw BrowserTraceError.new(te.to_string());
        },
    };
    browser_reader.without_payloads();
    defer {
        browser_reader.close();
    }

    let actions: bombadil.model.Recorded<bombadil_schema.browser.BrowserAction>[] = [];
    let violations_earliest: map<string, int> = {};
    let states = 0;

    while (true) {
        let maybe_state = browser_reader.next_state() catch (e) {
            let te: bombadil_trace.TraceError => throw BrowserTraceError.new(te.to_string()),
        };
        let state = maybe_state ?? break;
        states += 1;
        _extract_browser_entry(state.metadata, actions, violations_earliest);
    }

    if (states == 0) {
        throw BrowserTraceError.new(`${path} holds no states`);
    }

    let raw_error = browser_reader.error<baml.json.json>() catch (e) {
        let te: bombadil_trace.TraceError => throw BrowserTraceError.new(te.to_string()),
    };
    if (raw_error != null) {
        let trace_err = bombadil.model
            .trace_error_from_json<bombadil_schema.browser.BrowserAction>(raw_error) catch (e) {
                baml.json.DecodeError => throw BrowserTraceError.new(e.message),
            };
        if let rec: bombadil.model.Recorded<bombadil_schema.browser.BrowserAction> = trace_err
            .recorded()
        {
            actions.push(rec);
        }
    }

    bombadil.shrink.TraceActions {
        actions: actions,
        violations_earliest: violations_earliest,
    }
}

function _extract_browser_entry(
    metadata: baml.json.json,
    actions: bombadil.model.Recorded<bombadil_schema.browser.BrowserAction>[],
    violations_earliest: map<string, int>,
) -> void throws BrowserTraceError {
    let obj = match (metadata) {
        let m: map<string, baml.json.json> => m,
        _ => throw BrowserTraceError.new("expected object for browser trace state"),
    };
    if (obj.has("action") && obj["action"] != null) {
        let action = baml.json.to<bombadil_schema.browser.BrowserAction>(obj["action"]) catch (e) {
            baml.json.DecodeError => throw BrowserTraceError.new(e.message),
        };
        let template = _extract_action_taken(obj.get("state"));
        actions.push(bombadil.model.Recorded {
            action: action,
            template: template,
        });
    }
    if (obj.has("violations") && obj["violations"] != null) {
        let viols = match (obj["violations"]) {
            let arr: baml.json.json[] => arr,
            _ => throw BrowserTraceError.new("expected array for browser trace violations"),
        };
        for (let v in viols) {
            let vobj = match (v) {
                let m: map<string, baml.json.json> => m,
                _ => throw BrowserTraceError.new("expected object for violation"),
            };
            let name_raw =
                vobj.get("name") ?? throw BrowserTraceError.new("missing `name` in violation");
            let name = baml.json.to<string>(name_raw) catch (e) {
                baml.json.DecodeError => throw BrowserTraceError.new(e.message),
            };
            if (!violations_earliest.has(name)) {
                violations_earliest.set(name, actions.length());
            }
        }
    }
}

function _extract_action_taken(state_raw: baml.json.json?) -> bombadil_schema.ActionKey?
    throws BrowserTraceError
{
    let raw = state_raw ?? return null;
    let state_obj = match (raw) {
        let m: map<string, baml.json.json> => m,
        _ => return null,
    };
    let taken_raw = state_obj.get("action_taken") ?? return null;
    baml.json.to<bombadil_schema.ActionKey>(taken_raw) catch (e) {
        baml.json.DecodeError => throw BrowserTraceError.new(e.message),
    }
}

// ============================================================================
// Tests (port of lib/bombadil-cli/src/browser_trace.rs)
// ============================================================================

const _TEST_STATE: string = `{"timestamp":0,"action":"Back","state":{"url":"https://example.com/","screenshot":"jpeg","resources":{"js_heap_used":0,"js_heap_total":0,"dom_nodes":0,"documents":0,"js_event_listeners":0,"layout_objects":0,"timestamp":0.0,"thread_time":0.0,"task_duration":0.0,"script_duration":0.0}},"snapshots":[],"violations":[]}`;

function _write_binary_trace(directory: string) -> string throws baml.errors.Io {
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_WITH_PAYLOAD, [
        _TEST_STATE.to_utf8(),
    ]);
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_PAYLOAD, [b"image"]);
    bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
    let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
    baml.fs.write_bytes(path, buf.to_bytes());
    path
}

testset "browser_trace" {
    test "reads_binary_traces" {
        let directory = baml.fs.make_temp_dir("bombadil-bt-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_binary_trace(directory);
        assert.equal(load_actions(path).length(), 1);

        let states = open_binary(path);
        defer {
            states.close();
        }
        let state = states.next_state() ?? baml.sys.panic("expected state");
        assert.equal(state.metadata.state.screenshot, "jpeg");
        assert.equal(state.payload, b"image");
        assert.equal(states.next_state(), null);
        assert.is_true(states.finished())
    }

    test "reads_states_with_transition_hashes" {
        let state = _TEST_STATE.replace(
            `"screenshot"`,
            `"hash_previous":null,"hash_current":7,"screenshot"`,
        );
        assert.is_true(state != _TEST_STATE);
        assert.equal(
            baml.json.decode<bombadil_schema.browser.BrowserTraceEntry>(state),
            baml.json.decode<bombadil_schema.browser.BrowserTraceEntry>(_TEST_STATE),
        )
    }

    test "reads_actions_whatever_the_snapshots" {
        let directory = baml.fs.make_temp_dir("bombadil-bt-snap-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let state = _TEST_STATE.replace(
            `"snapshots":[]`,
            `"snapshots":[{"index":0,"name":"x","value":{"$serde_json::private::RawValue":5},"time":0}]`,
        );
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [state.to_utf8()]);
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
        let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, buf.to_bytes());
        assert.equal(load_actions(path).length(), 1)
    }

    test "finds_the_earliest_violations" {
        let directory = baml.fs.make_temp_dir("bombadil-bt-viol-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let make_state = (action: string, violations: string[]) -> string {
            let viol_json = violations
                .map((name) -> {
                    `{"name":"${name}","violation":{"False":{"time":0,"condition":"c","snapshots":[]}}}`
                })
                .join(",");
            _TEST_STATE
                .replace(`"action":"Back"`, `"action":${action}`)
                .replace(`"violations":[]`, `"violations":[${viol_json}]`)
        };
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        for (
            let metadata in [
                make_state("null", []),
                make_state(`"Back"`, []),
                make_state(`"Forward"`, ["p"]),
                make_state(`"Reload"`, ["p", "q"]),
            ]
        ) {
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [metadata.to_utf8()]);
        }
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
        let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, buf.to_bytes());

        let trace = load_trace_actions(path);
        assert.equal(trace.actions.length(), 3);
        assert.equal(trace.violations_earliest, { "p": 2, "q": 3 })
    }

    test "reads_the_recorded_template_keys" {
        let directory = baml.fs.make_temp_dir("bombadil-bt-keys-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let with_key = _TEST_STATE.replace(
            `"screenshot"`,
            `"action_taken":"00000000000000a1","screenshot"`,
        );
        assert.is_true(with_key != _TEST_STATE);
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        for (let metadata in [with_key, _TEST_STATE]) {
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [metadata.to_utf8()]);
        }
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
        let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, buf.to_bytes());

        let key = bombadil_schema.ActionKey.new(0xa1n);
        let expected: bombadil.model.Recorded<bombadil_schema.browser.BrowserAction>[] = [
            bombadil.model.Recorded {
                action: bombadil_schema.browser.BrowserActionBack {},
                template: key,
            },
            bombadil.model.Recorded {
                action: bombadil_schema.browser.BrowserActionBack {},
                template: null,
            },
        ];
        assert.equal(load_actions(path), expected)
    }

    test "refuses_an_empty_binary_trace" {
        let directory = baml.fs.make_temp_dir("bombadil-bt-empty-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
        let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, buf.to_bytes());

        let err = {
            load_actions(path);
            ""
        } catch (e) {
            let bte: BrowserTraceError => bte.to_string(),
        };
        assert.equal(err, `${path} holds no states`)
    }

    test "refuses_json_lines_instead_of_a_binary_trace" {
        let directory = baml.fs.make_temp_dir("bombadil-bt-jsonl-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let file = baml.path.join([directory, "trace.jsonl"]);
        baml.fs.write(file, `${_TEST_STATE}\n`);
        let file_err = {
            load_actions(file);
            false
        } catch (_) {
            BrowserTraceError => true,
        };
        assert.is_true(file_err);
        let dir_err = {
            load_actions(directory);
            false
        } catch (_) {
            BrowserTraceError => true,
        };
        assert.is_true(dir_err)
    }
}
