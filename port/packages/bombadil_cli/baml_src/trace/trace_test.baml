// Tests for `bombadil trace`.
// Port of `mod tests` in `lib/bombadil-cli/src/trace.rs`.

function _show_to_buf(args: TraceArgs, out: baml.io.Write) -> Extracted throws TraceCliError {
    let slot = ExtractedSlot { value: null };
    show_into(args, out, slot);
    slot.value ?? Extracted.default()
}

function _output(args: TraceArgs) -> string throws TraceCliError | baml.errors.InvalidArgument {
    let buf = bombadil_trace.ByteBuffer.new();
    let _ = _show_to_buf(args, buf);
    string.from_utf8(buf.to_bytes())
}

function _write_trace(directory: string, finished: bool) -> string throws baml.errors.Io {
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverTerminal {});
    let zero_payload = uint8array.zeroes(2048) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_WITH_PAYLOAD, [
        `{"timestamp":1000000,"action":null,"violations":[]}`.to_utf8(),
    ]);
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_PAYLOAD, [zero_payload]);
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [
        `{"timestamp":1500000,"action":{"TypeText":{"text":"hi"}},"violations":[{"name":"exitSuccess"}]}`
            .to_utf8(),
    ]);
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [
        `{"timestamp":2000000,"action":{"ScrollUp":{}},"violations":[]}`.to_utf8(),
    ]);
    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [
        `{"timestamp":2500000,"action":"Back","violations":[]}`.to_utf8(),
    ]);
    if (finished) {
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
    }
    let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
    baml.fs.write_bytes(path, buf.to_bytes());
    path
}

function _write_states(directory: string, states: string[]) -> string throws baml.errors.Io {
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverTerminal {});
    for (let s in states) {
        bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [s.to_utf8()]);
    }
    bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
    let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
    baml.fs.write_bytes(path, buf.to_bytes());
    path
}

function _write_browser_states(directory: string, states: (string, uint8array?)[]) -> string
    throws baml.errors.Io
{
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
    for (let item in states) {
        let (let meta, let payload) = item;
        if let p: uint8array = payload {
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_WITH_PAYLOAD, [
                meta.to_utf8(),
            ]);
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_PAYLOAD, [p]);
        } else {
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [meta.to_utf8()]);
        }
    }
    bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
    let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
    baml.fs.write_bytes(path, buf.to_bytes());
    path
}

function _write_terminal_screens(directory: string, states: (string, uint8array?)[]) -> string
    throws baml.errors.Io
{
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverTerminal {});
    for (let item in states) {
        let (let meta, let payload) = item;
        if let p: uint8array = payload {
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_WITH_PAYLOAD, [
                meta.to_utf8(),
            ]);
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_PAYLOAD, [p]);
        } else {
            bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [meta.to_utf8()]);
        }
    }
    bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
    let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
    baml.fs.write_bytes(path, buf.to_bytes());
    path
}

function _screenshot_args(directory: string, screenshots: string) -> TraceArgs throws never {
    TraceArgs {
        ...TraceArgs.new(baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME])),
        screenshots: screenshots,
    }
}

class _FailingWriter {
    error_message: string,

    implements baml.io.Write {
        function write_some(self, _data: uint8array) -> int throws baml.errors.Io {
            throw baml.errors.Io {
                message: self.error_message,
            };
        }

        function flush(self) -> null throws baml.errors.Io {
            throw baml.errors.Io {
                message: self.error_message,
            };
        }
    }
}

class _ReplacesTraceWriter {
    directory: string,
    replaced: bool,

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int throws baml.errors.Io {
            if (!self.replaced) {
                self.replaced = true;
                let other = baml.fs.make_temp_dir("bombadil-repl-") catch (e) {
                    baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
                };
                defer {
                    baml.fs.remove_dir_all(other) catch (_) {
                        baml.errors.Io => {},
                    };
                }
                let src =
                    _write_browser_states(other, [(`{"state":{"screenshot":"jpeg"}}`, b"NEW!!")]);
                let dst = baml.path.join([self.directory, bombadil_trace.TRACE_FILE_NAME]);
                baml.fs.rename(src, dst);
            }
            data.length()
        }

        function flush(self) -> null throws never {
            null
        }
    }
}

function _make_term_snapshot(input: uint8array) -> uint8array throws pty_ghostty.TerminalError {
    let term = pty_ghostty.GhosttyTerminal.new(2, 12);
    term.feed(input);
    term.scroll_top();
    term.encode_snapshot()
}

function _json_str_field(obj: baml.json.json, key: string) -> string {
    match (obj) {
        let m: map<string, baml.json.json> => match (m.get(key)) {
            let s: string => s,
            _ => baml.sys.panic(`expected string field ${key}`),
        },
        _ => baml.sys.panic("expected json object"),
    }
}

function _json_field(obj: baml.json.json, key: string) -> baml.json.json {
    match (obj) {
        let m: map<string, baml.json.json> => m.get(key) ?? null,
        _ => baml.sys.panic("expected json object"),
    }
}

testset "trace" {
    test "shows_how_the_run_ended" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-end-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let error_rec = `{"action":"Back","action_template_key":null,"error":{"kind":"stalled"}}`;
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverTerminal {});
        bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [
            `{"timestamp":1,"action":null,"violations":[]}`.to_utf8(),
        ]);
        bombadil_trace.write_record(buf, bombadil_trace.tag.ERROR, [error_rec.to_utf8()]);
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, buf.to_bytes());

        let text = _output(TraceArgs.new(path));
        assert.is_true(
            text.ends_with("Back: no state followed, the driver stalled\n"),
        );

        let json = _output(TraceArgs {
            ...TraceArgs.new(path),
            json: true,
        });
        let lines: string[] = json.trim_end().split("\n");
        assert.equal(lines.at(lines.length() - 1), error_rec)
    }

    test "shows_states" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-states-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_trace(dir, true);
        let expected1 = [
            "terminal trace",
            "#0        +0.000s  (initial state)  (2.0 KB payload)",
            "#1        +0.500s  TypeText {\"text\":\"hi\"}",
            "       violated: \"exitSuccess\"",
            "#2        +1.000s  ScrollUp",
            "#3        +1.500s  Back",
            "",
        ]
        .join("\n");
        assert.equal(_output(TraceArgs.new(path)), expected1);

        let path2 = _write_states(dir, [
            `{"timestamp":2000000,"action":"Foo {\\"x\\":1}","violations":[{"name":"a, b"},{"name":"c\\"d"}]}`,
            `{"timestamp":1000000,"action":{"Foo":{"x":1}}}`,
            `{"action":"(initial state)"}`,
            `{"timestamp":2000000,"action":{"(initial state)":{}}}`,
            `{"action":"true"}`,
            `{"action":"_x9"}`,
            `{"action":"9x"}`,
            `{"action":"false"}`,
            `{"action":"null"}`,
            `{"action":{"A":1,"B":2}}`,
            `{"action": {"Foo": {"n": 12345678901234567890123, "f": 1.50}}}`,
            `{"action":{"Foo":{"x":1},"Foo":{"y":2}}}`,
            `{"action":{"A":{},"A":{}}}`,
        ]);
        let expected2 = [
            "terminal trace",
            "#0        +0.000s  \"Foo {\\\"x\\\":1}\"",
            "       violated: \"a, b\", \"c\\\"d\"",
            "#1        -1.000s  Foo {\"x\":1}",
            "#2              ?  \"(initial state)\"",
            "#3        +0.000s  \"(initial state)\"",
            "#4              ?  \"true\"",
            "#5              ?  _x9",
            "#6              ?  \"9x\"",
            "#7              ?  \"false\"",
            "#8              ?  \"null\"",
            "#9              ?  {\"A\":1,\"B\":2}",
            "#10             ?  Foo {\"n\":12345678901234567890123,\"f\":1.50}",
            "#11             ?  {\"Foo\":{\"x\":1},\"Foo\":{\"y\":2}}",
            "#12             ?  {\"A\":{},\"A\":{}}",
            "",
        ]
        .join("\n");
        assert.equal(_output(TraceArgs.new(path2)), expected2)
    }

    test "marks_unexpected_metadata" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-unexp-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_states(dir, [
            `{"timestamp":1000000,"action":null}`,
            `["Back"]`,
            `{"timestamp":1500000,"violations":[{"name":"a"},{"name":1}]}`,
            `{"violations":{"name":"a"}}`,
            `{"timestamp":"2000000","action":"Back"}`,
            "{\"timestamp\":1e400,\n\"x\":\"\\u001b\"}",
            `[1000000,null,[]]`,
            `[5]`,
            `{"violations":[["a"]]}`,
            `{"timestamp":null}`,
            `{"violations":null}`,
        ]);
        let expected = [
            "terminal trace",
            "#0        +0.000s  (initial state)",
            "#1              ?  (unexpected metadata) [\"Back\"]",
            "#2        +0.500s  (unexpected metadata) {\"timestamp\":1500000,\"violations\":[{\"name\":\"a\"},{\"name\":1}]}",
            "#3              ?  (unexpected metadata) {\"violations\":{\"name\":\"a\"}}",
            "#4              ?  (unexpected metadata) {\"timestamp\":\"2000000\",\"action\":\"Back\"}",
            "#5              ?  (unexpected metadata) {\"timestamp\":1e400,\\n\"x\":\"\\\\u001b\"}",
            "#6              ?  (unexpected metadata) [1000000,null,[]]",
            "#7              ?  (unexpected metadata) [5]",
            "#8              ?  (unexpected metadata) {\"violations\":[[\"a\"]]}",
            "#9              ?  (unexpected metadata) {\"timestamp\":null}",
            "#10             ?  (unexpected metadata) {\"violations\":null}",
            "",
        ]
        .join("\n");
        assert.equal(_output(TraceArgs.new(path)), expected)
    }

    test "shows_the_raw_value_token_as_written" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-rawtok-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_states(dir, [
            `{"$serde_json::private::RawValue":"{\\"action\\":\\"Back\\"}"}`,
            `{"action":{"$serde_json::private::RawValue":"{\\"Foo\\":{\\"x\\":1}}"}}`,
            `{"\\u0024serde_json::private::RawValue":"{\\"action\\":null,\\"timestamp\\":7}"}`,
            `{"violations":[{"$serde_json::private::RawValue":"{\\"name\\":\\"fake\\"}"}]}`,
            `{"violations":[{"\\u0024serde_json::private::RawValue":"{\\"name\\":\\"fake\\"}","name":"real"}]}`,
            `{"action":{"Foo":{"$serde_json::private::RawValue":"\\"x\\""}}}`,
            `{"action":{"$serde_json::private::RawValue":"\\"Back\\"","Foo":{}}}`,
            `{"action":"Foo_bar"}`,
        ]);
        let expected = [
            "terminal trace",
            `#0              ?  (unexpected metadata) {"$serde_json::private::RawValue":"{\\\\"action\\\\":\\\\"Back\\\\"}"}`,
            `#1              ?  "$serde_json::private::RawValue" "{\\\\"Foo\\\\":{\\\\"x\\\\":1}}"`,
            `#2              ?  (unexpected metadata) {"\\\\u0024serde_json::private::RawValue":"{\\\\"action\\\\":null,\\\\"timestamp\\\\":7}"}`,
            `#3              ?  (unexpected metadata) {"violations":[{"$serde_json::private::RawValue":"{\\\\"name\\\\":\\\\"fake\\\\"}"}]}`,
            "#4              ?  (initial state)",
            `       violated: "real"`,
            `#5              ?  Foo {"$serde_json::private::RawValue":"\\\\"x\\\\""}`,
            `#6              ?  {"$serde_json::private::RawValue":"\\\\"Back\\\\"","Foo":{}}`,
            "#7              ?  Foo_bar",
            "",
        ]
        .join("\n");
        assert.equal(_output(TraceArgs.new(path)), expected)
    }

    test "passes_metadata_through_as_json" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-json-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_states(dir, [
            `{"big":18446744073709551616,"small":1e300,"x":[1.50]}`,
            "{ \"a\" :\n[1,\t\"b c\\\"\\\\\"]\r\n}",
        ]);
        let json = _output(TraceArgs {
            ...TraceArgs.new(path),
            json: true,
        });
        let expected = [
            `{"index":0,"metadata":{"big":18446744073709551616,"small":1e300,"x":[1.50]},"payload_bytes":null}`,
            `{"index":1,"metadata":{"a":[1,"b c\\"\\\\"]},"payload_bytes":null}`,
            "",
        ]
        .join("\n");
        assert.equal(json, expected);
        for (let line in json.trim_end().split("\n")) {
            let _ = baml.json.parse(line);
        }
        assert.is_true(true)
    }

    test "drops_excluded_snapshots" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-excl-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_states(dir, [
            `{"a":1.50,"snapshots":[{"name":"x","excluded":true},{"name":"y"}],"b":2}`,
            `{"snapshots":[{"name":"x","excluded":true}],"b":1e400}`,
            `{"snapshots": [ {"name":"x", "excluded" : true} , {"name":"y","excluded":false} ]}`,
            `{"snapshots":[{"excluded":"true"},{"excluded":null},{"value":{"excluded":true}},[{"excluded":true}],null]}`,
            `{"snapshots":[{"excluded":true},{"excluded":true}],"excluded":true}`,
            `{"action":null}`,
            `{"snapshots":{"excluded":true}}`,
            `[{"snapshots":[{"excluded":true}]}]`,
        ]);
        let args = TraceArgs {
            ...TraceArgs.new(path),
            json: true,
            drop_excluded: true,
        };
        let expected = [
            `{"index":0,"metadata":{"a":1.5,"snapshots":[{"name":"y"}],"b":2},"payload_bytes":null}`,
            `{"index":1,"metadata":{"snapshots":[{"name":"x","excluded":true}],"b":1e400},"payload_bytes":null}`,
            `{"index":2,"metadata":{"snapshots":[{"name":"y","excluded":false}]},"payload_bytes":null}`,
            `{"index":3,"metadata":{"snapshots":[{"excluded":"true"},{"excluded":null},{"value":{"excluded":true}},[{"excluded":true}],null]},"payload_bytes":null}`,
            `{"index":4,"metadata":{"snapshots":[],"excluded":true},"payload_bytes":null}`,
            `{"index":5,"metadata":{"action":null},"payload_bytes":null}`,
            `{"index":6,"metadata":{"snapshots":{"excluded":true}},"payload_bytes":null}`,
            `{"index":7,"metadata":[{"snapshots":[{"excluded":true}]}],"payload_bytes":null}`,
            "",
        ]
        .join("\n");
        assert.equal(_output(args), expected);

        let err = {
            _show_to_buf(
                TraceArgs {
                    ...args,
                    json: false,
                },
                bombadil_trace.ByteBuffer.new(),
            );
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(err, "--drop-excluded only applies with --json")
    }

    test "reads_no_further_than_the_range" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-range-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_states(dir, [`{"action":null}`, `{"action":"Back"}`, `{`]);
        for (let range_str in ["1", "..2"]) {
            let out = _output(TraceArgs {
                ...TraceArgs.new(path),
                state: parse_state_range(range_str),
            });
            assert.is_true(out.ends_with("  Back\n"));
        }
        // Broken state 2 is read past range 1.. — wait: in Rust StateReader decodes metadata as RawValue
        // which validates JSON syntax! Here we check invalid JSON in state 2 fails when formatted or parsed.
        let path_corrupt = baml.path.join([dir, "corrupt.bin"]);
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverTerminal {});
        bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [`{"action":null}`.to_utf8()]);
        bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [
            `{"action":"Back"}`.to_utf8(),
        ]);
        bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [
            `{"action":"Reload"}`.to_utf8(),
        ]);
        let raw = buf.to_bytes();
        // Corrupt the third record's payload checksum.
        raw[raw.length() - 1] = raw[raw.length() - 1] ^ 0x01;
        baml.fs.write_bytes(path_corrupt, raw);

        let ok_out = _output(TraceArgs {
            ...TraceArgs.new(path_corrupt),
            state: parse_state_range("..2"),
        });
        assert.is_true(ok_out.ends_with("  Back\n"));

        let past_failed = {
            _show_to_buf(
                TraceArgs {
                    ...TraceArgs.new(path_corrupt),
                    state: parse_state_range("1.."),
                },
                bombadil_trace.ByteBuffer.new(),
            );
            false
        } catch (_) {
            TraceCliError => true,
        };
        assert.is_true(past_failed)
    }

    test "stops_quietly_on_a_broken_pipe" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-pipe-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_trace(dir, true);
        let args = TraceArgs.new(path);

        let broken = _FailingWriter {
            error_message: "broken pipe (os error 32)",
        };
        let broken_err = {
            _show_to_buf(args, broken);
            null
        } catch (e) {
            let te: TraceCliError => te,
        };
        assert.is_true(broken_err != null && is_broken_pipe(broken_err));

        let full = _FailingWriter {
            error_message: "no space left on device (StorageFull)",
        };
        let full_err = {
            _show_to_buf(args, full);
            null
        } catch (e) {
            let te: TraceCliError => te,
        };
        assert.is_true(full_err != null && !is_broken_pipe(full_err));
        assert.equal(full_err?.io_kind, "storage_full")
    }

    test "shows_a_range_as_json" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-rangejson-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_trace(dir, true);
        let args = TraceArgs {
            ...TraceArgs.new(path),
            state: parse_state_range("1.."),
            json: true,
        };
        let lines = _output(args).trim_end().split("\n").map((line) -> {
            baml.json.parse(line)
        });
        assert.equal(lines.length(), 3);
        assert.equal(_json_field(lines[0], "index"), 1);
        let act0 = _json_field(_json_field(lines[0], "metadata"), "action");
        assert.equal(_json_str_field(_json_field(act0, "TypeText"), "text"), "hi");
        assert.equal(_json_field(lines[2], "payload_bytes"), null);

        let first = baml.json.parse(
            _output(TraceArgs {
                ...TraceArgs.new(path),
                state: parse_state_range("0"),
                json: true,
            })
            .trim_end(),
        );
        assert.equal(_json_field(first, "payload_bytes"), 2048);

        let text = _output(TraceArgs {
            ...args,
            json: false,
        });
        assert.is_true(text.starts_with(
            "terminal trace\n#1        +0.500s  TypeText {\"text\":\"hi\"}\n",
        ))
    }

    test "refuses_non_binary_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-nonbin-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let damaged = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write(damaged, "{}\n");
        let text = baml.path.join([dir, "text"]);
        baml.fs.write(text, "[]\n");
        for (let p in [damaged, text]) {
            let err = {
                _show_to_buf(TraceArgs.new(p), bombadil_trace.ByteBuffer.new());
                ""
            } catch (e) {
                let te: TraceCliError => te.to_string(),
            };
            assert.contains(err, `failed to read ${p}`);
            assert.contains(err, "not a bombadil trace");
        }

        let valid_path = _write_trace(dir, true);
        let dir_err = {
            _show_to_buf(TraceArgs.new(dir), bombadil_trace.ByteBuffer.new());
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.contains(dir_err.to_lower_case(), "directory");
        let shown = _output(TraceArgs.new(valid_path));
        assert.is_true(shown.ends_with("#3        +1.500s  Back\n"))
    }

    test "reads_a_pipe_once" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-tr-pipeonce-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let fifo = baml.path.join([dir, "pipe.bin"]);
        let mk = baml.sys.run("mkfifo", args = [fifo], capture_output = true);
        assert.is_true(mk.ok());
        // Spawn an OS child writer that feeds 10,000 '{' bytes into the FIFO
        // (invalid trace), so it never blocks a BAML worker thread.
        let producer = spawn {
            let _ = baml.sys.run(
                "sh",
                args = [
                    "-c",
                    "head -c 10000 /dev/zero | tr '\\0' '{' > \"$1\" 2>/dev/null || true",
                    "sh",
                    fifo,
                ],
                capture_output = true,
                timeout = baml.time.Duration.from_seconds(5),
            ) catch (_) {
                baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => null,
            };
        };
        let err = {
            _show_to_buf(TraceArgs.new(fifo), bombadil_trace.ByteBuffer.new());
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        let _ = await producer;
        assert.contains(err, `failed to read ${fifo}`);
        assert.contains(err, "not a bombadil trace")
    }

    test "refuses_states_of_an_empty_trace" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-empty-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_states(dir, []);
        assert.equal(_output(TraceArgs.new(path)), "terminal trace\n");
        for (let range_str in ["0", "..2", "0.."]) {
            let err = {
                _show_to_buf(
                    TraceArgs {
                        ...TraceArgs.new(path),
                        state: parse_state_range(range_str),
                    },
                    bombadil_trace.ByteBuffer.new(),
                );
                ""
            } catch (e) {
                let te: TraceCliError => te.to_string(),
            };
            assert.equal(err, "no state 0 in a trace of 0 states");
        }
        assert.is_true(true)
    }

    test "extracts_external_screenshots_with_shared_and_missing_payloads" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-ext-shots-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let png = b"\x89PNG\r\n\x1a\nexternal screenshot fixture";
        let trace_path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let writer = bombadil_trace.TraceFileWriter.create<baml.json.json>(
            trace_path,
            bombadil_trace.TraceDriverExternal {},
            false,
        );
        let payloads: uint8array?[] = [png, null, png];
        for (let payload in payloads) {
            writer.write_state({ "state": { "screenshot": "not-a-format" } }, payload);
        }
        writer.finish();
        let screenshots = baml.path.join([dir, "screenshots"]);
        let args = _screenshot_args(dir, screenshots);
        let result = _show_to_buf(args, bombadil_trace.ByteBuffer.new());
        assert.equal(result.written, 2);
        assert.equal(
            bombadil_trace.read_file_bytes(baml.path.join([screenshots, "0.png"])),
            png,
        );
        assert.equal(
            bombadil_trace.read_file_bytes(baml.path.join([screenshots, "2.png"])),
            png,
        );
        assert.is_true(!baml.fs.exists(baml.path.join([screenshots, "1.png"])))
    }

    test "extracts_browser_screenshots" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-shots-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let _ = _write_browser_states(dir, [
            (
                `{"timestamp":0,"action":null,"state":{"url":"https://example.com/","screenshot":"jpeg"},"violations":[]}`,
                b"image",
            ),
            (
                `{"timestamp":1,"action":"Back","state":{"url":"https://example.com/b","screenshot":"png"},"violations":[]}`,
                b"png image",
            ),
        ]);
        let screenshots = baml.path.join([dir, "screenshots"]);
        let args = _screenshot_args(dir, screenshots);
        let out_buf = bombadil_trace.ByteBuffer.new();
        let extracted = _show_to_buf(args, out_buf);
        assert.equal(extracted, Extracted {
            written: 2,
            skipped: 0,
        });

        let first = baml.path.join([screenshots, "0.jpeg"]);
        let second = baml.path.join([screenshots, "1.png"]);
        let expected_out = [
            "browser trace",
            "#0        +0.000s  (initial state)  (5 B payload)",
            "       url: \"https://example.com/\"",
            `       screenshot: ${first}`,
            "#1        +0.000s  Back  (9 B payload)",
            "       url: \"https://example.com/b\"",
            `       screenshot: ${second}`,
            "",
        ]
        .join("\n");
        assert.equal(string.from_utf8(out_buf.to_bytes()), expected_out);
        assert.equal(bombadil_trace.read_file_bytes(first), b"image");
        assert.equal(bombadil_trace.read_file_bytes(second), b"png image");

        // Running again leaves identical screenshots untouched.
        let out_buf2 = bombadil_trace.ByteBuffer.new();
        let extracted2 = _show_to_buf(args, out_buf2);
        assert.equal(extracted2, Extracted {
            written: 0,
            skipped: 2,
        });
        assert.contains(
            string.from_utf8(out_buf2.to_bytes()),
            `screenshot: ${first} (already there)\n`,
        );

        // Only the states shown are extracted.
        baml.fs.remove(first);
        let extracted3 = _show_to_buf(
            TraceArgs {
                ...args,
                state: parse_state_range("1"),
            },
            bombadil_trace.ByteBuffer.new(),
        );
        assert.equal(extracted3, Extracted {
            written: 0,
            skipped: 1,
        });
        assert.is_true(!baml.fs.exists(first));

        // A differing file is refused and left intact.
        baml.fs.write(first, "other");
        let diff_err = {
            _show_to_buf(args, bombadil_trace.ByteBuffer.new());
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(
            diff_err,
            `${first} already exists and differs from the screenshot of state 0; remove it or choose another directory`,
        );
        assert.equal(baml.fs.read(first), "other");

        // JSON mode includes screenshot_file.
        baml.fs.remove(first);
        let json_lines = _output(TraceArgs {
            ...args,
            json: true,
        })
        .trim_end()
        .split("\n")
        .map((line) -> { baml.json.parse(line) });
        assert.equal(_json_str_field(json_lines[0], "screenshot_file"), first);

        // Again when already present: still named.
        let json_lines2 = _output(TraceArgs {
            ...args,
            json: true,
        })
        .trim_end()
        .split("\n")
        .map((line) -> { baml.json.parse(line) });
        assert.equal(_json_str_field(json_lines2[0], "screenshot_file"), first);
        assert.equal(_json_str_field(json_lines2[1], "screenshot_file"), second);

        // --screen rejected on browser traces.
        let screen_err = {
            _show_to_buf(
                TraceArgs {
                    ...TraceArgs.new(baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME])),
                    screen: true,
                },
                bombadil_trace.ByteBuffer.new(),
            );
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.contains(screen_err, "terminal traces")
    }

    test "refuses_screenshot_files_it_cant_compare" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-refuse-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let _ = _write_browser_states(dir, [(`{"state":{"screenshot":"jpeg"}}`, b"image")]);
        let screenshots = baml.path.join([dir, "shots"]);
        baml.fs.mkdir(screenshots, baml.fs.MkdirOptions { recursive: true });
        let file = baml.path.join([screenshots, "0.jpeg"]);
        let args = _screenshot_args(dir, screenshots);

        let same = baml.path.join([dir, "same"]);
        baml.fs.write(same, "image");
        if (baml.sys.platform() != "windows") {
            baml.fs.symlink(same, file);
            let sym_err = {
                _show_to_buf(args, bombadil_trace.ByteBuffer.new());
                ""
            } catch (e) {
                let te: TraceCliError => te.to_string(),
            };
            assert.equal(sym_err, `${file} exists and isn't a regular file`);
            baml.fs.remove(file);
        }

        baml.fs.mkdir(file, baml.fs.MkdirOptions { recursive: false });
        let dir_err = {
            _show_to_buf(args, bombadil_trace.ByteBuffer.new());
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(dir_err, `${file} exists and isn't a regular file`);
        baml.fs.remove_dir(file);

        baml.fs.write(file, "imagf");
        let diff_err = {
            _show_to_buf(args, bombadil_trace.ByteBuffer.new());
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.contains(diff_err, "differs");

        baml.fs.write(file, "image");
        assert.equal(
            _show_to_buf(args, bombadil_trace.ByteBuffer.new()),
            Extracted {
                written: 0,
                skipped: 1,
            },
        );
        assert.equal(bombadil_trace.list_dir_names(screenshots), ["0.jpeg"])
    }

    test "creates_files_whole" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-whole-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let file = baml.path.join([dir, "0.jpeg"]);
        assert.is_true(create_file(file, b"image"));
        assert.is_true(!create_file(file, b"other"));
        assert.equal(bombadil_trace.read_file_bytes(file), b"image");
        assert.equal(bombadil_trace.list_dir_names(dir), ["0.jpeg"]);

        let missing = baml.path.join([dir, "missing/0.jpeg"]);
        let missing_failed = {
            create_file(missing, b"image");
            false
        } catch (_) {
            TraceCliError => true,
        };
        assert.is_true(missing_failed)
    }

    test "extracts_screenshots_of_the_trace_read" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-repl-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let _ = _write_browser_states(dir, [(`{"state":{"screenshot":"jpeg"}}`, b"image")]);
        let screenshots = baml.path.join([dir, "shots"]);
        let args = _screenshot_args(dir, screenshots);
        let out = _ReplacesTraceWriter {
            directory: dir,
            replaced: false,
        };
        let _ = _show_to_buf(args, out);
        assert.is_true(out.replaced);
        assert.equal(
            bombadil_trace.read_file_bytes(baml.path.join([screenshots, "0.jpeg"])),
            b"image",
        )
    }

    test "summarizes_extraction_once_started" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-sum-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let screenshots = baml.path.join([dir, "shots"]);
        let run_summary = (a: TraceArgs) -> (bool, string?) {
            let slot = ExtractedSlot { value: null };
            let ok = {
                show_into(a, bombadil_trace.ByteBuffer.new(), slot);
                true
            } catch (_) {
                TraceCliError => false,
            };
            (ok, extraction_summary(a, slot.value))
        };

        let missing = baml.path.join([dir, "missing"]);
        assert.equal(
            run_summary(_screenshot_args(missing, screenshots)),
            (false, null),
        );

        let _ = _write_trace(dir, true);
        assert.equal(
            run_summary(_screenshot_args(dir, screenshots)),
            (false, null),
        );

        let _ = _write_browser_states(dir, [(`{"state":{"screenshot":"jpeg"}}`, b"image")]);
        baml.fs.mkdir(
            baml.path.join([screenshots, "0.jpeg"]),
            baml.fs.MkdirOptions { recursive: true },
        );
        let args = _screenshot_args(dir, screenshots);
        assert.equal(
            run_summary(args),
            (
                false,
                `0 screenshots written to ${screenshots}, 0 were already there`,
            ),
        );
        assert.equal(
            extraction_summary(args, Extracted {
                written: 1,
                skipped: 1,
            }),
            `1 screenshot written to ${screenshots}, 1 was already there`,
        );
        assert.equal(
            run_summary(
                TraceArgs.new(baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME])),
            ),
            (true, null),
        )
    }

    test "refuses_screenshots_of_other_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-other-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let _ = _write_trace(dir, true);
        let args = _screenshot_args(dir, baml.path.join([dir, "s"]));
        let err = {
            _show_to_buf(args, bombadil_trace.ByteBuffer.new());
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(
            err,
            "--screenshots only applies to browser or external traces",
        )
    }

    test "names_screenshots_by_known_formats_only" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-fmt-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let _ = _write_browser_states(dir, [
            (`{"state":{"screenshot":"d/../../escaped"}}`, b"image"),
            (`{"state":{"screenshot":"html"}}`, b"<script>"),
            (`{"state":{"screenshot":"PNG"}}`, b"image"),
            (`{"state":{}}`, b"image"),
            (`{"state":{"screenshot":1}}`, b"image"),
            (`{"state":{"screenshot":"jpeg"}}`, null),
        ]);
        let screenshots = baml.path.join([dir, "out/shots"]);
        baml.fs.mkdir(baml.path.join([screenshots, "0.d"]), baml.fs.MkdirOptions {
            recursive: true,
        });
        let out = _output(_screenshot_args(dir, screenshots));
        let notes = out
            .trim_end()
            .split("\n")
            .filter((line) -> { line.starts_with("       ") })
            .map((line) -> {
                let trimmed = line.trim_start();
                if let idx: int = trimmed.index_of(".bin") {
                    trimmed.slice(idx + 4, trimmed.length())
                } else {
                    line
                }
            });
        assert.equal(notes, [
            ` (unknown format "d/../../escaped")`,
            ` (unknown format "html")`,
            ` (unknown format "PNG")`,
            " (no format recorded)",
            " (no format recorded)",
            "       (no screenshot: none was recorded)",
        ]);
        assert.equal(bombadil_trace.list_dir_names(screenshots), [
            "0.bin",
            "0.d",
            "1.bin",
            "2.bin",
            "3.bin",
            "4.bin",
        ]);
        assert.is_true(!baml.fs.exists(baml.path.join([dir, "out/escaped"])))
    }

    test "escapes_urls" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-url-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_browser_states(dir, [
            (
                `{"action":null,"state":{"url":"https://x/\\u001b[31m\\u202e\\"a\\\\b"}}`,
                null,
            ),
            (
                `{"action":null,"state":{"$serde_json::private::RawValue":"{\\"url\\":\\"fake\\"}"}}`,
                null,
            ),
            (`{"action":null,"state":{"url":1}}`, null),
            (`{"action":null,"state":"https://x/"}`, null),
            (`{"timestamp":"x","state":{"url":"https://x/"}}`, null),
        ]);
        let expected = [
            "browser trace",
            "#0              ?  (initial state)",
            `       url: "https://x/\\u{1b}[31m\\u{202e}\\"a\\\\b"`,
            "#1              ?  (initial state)",
            "#2              ?  (initial state)",
            "#3              ?  (initial state)",
            `#4              ?  (unexpected metadata) {"timestamp":"x","state":{"url":"https://x/"}}`,
            "",
        ]
        .join("\n");
        assert.equal(_output(TraceArgs.new(path)), expected)
    }

    test "parses_state_ranges" {
        assert.equal(parse_state_range("4"), StateRange { start: 4, end: 5 });
        assert.equal(parse_state_range("4..6"), StateRange { start: 4, end: 6 });
        assert.equal(parse_state_range("4.."), StateRange {
            start: 4,
            end: _USIZE_MAX_EXCLUSIVE,
        });
        assert.equal(parse_state_range("..6"), StateRange { start: 0, end: 6 });
        for (let invalid in ["x", "18446744073709551615", "6..4", "4..4", "1..=2"]) {
            let failed = {
                parse_state_range(invalid);
                false
            } catch (_) {
                TraceCliError => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }

    test "refuses_states_past_the_end" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-past-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_trace(dir, true);
        let err4 = {
            _show_to_buf(
                TraceArgs {
                    ...TraceArgs.new(path),
                    state: parse_state_range("4"),
                },
                bombadil_trace.ByteBuffer.new(),
            );
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(err4, "no state 4 in a trace of 4 states");

        let path1 = _write_states(dir, [`{"action":null}`]);
        let err1 = {
            _show_to_buf(
                TraceArgs {
                    ...TraceArgs.new(path1),
                    state: parse_state_range("1"),
                },
                bombadil_trace.ByteBuffer.new(),
            );
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(err1, "no state 1 in a trace of 1 state")
    }

    test "escapes_control_characters" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-ctrl-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let raw = "{\"raw\":\"a\u{009b}\u{007f}\u{202e}\u{2028}\u{e0041}b\"}";
        let path = _write_states(dir, [
            `{"action":{"Evil\\u001b[31m\\u007f\\u0080\\u009b\\u009f\\u202e\\u2028\\udb40\\udc41\\\\u{1b}":{}},"violations":[{"name":"Bad\\u001b[31m\\u009b\\u202e\\u2029"}]}`,
            raw,
            "{\"action\":{\"Type\":{\"t\":\"a\u{009b}31m\u{202e}b\u{007f}\"}}}",
            "{\"action\":[\"\u{009b}\u{202e}\"]}",
        ]);
        let evil = [
            "\u{001b}",
            "\u{007f}",
            "\u{0080}",
            "\u{009b}",
            "\u{009f}",
            "\u{202e}",
            "\u{2028}",
            "\u{2029}",
            "\u{e0041}",
        ];
        let args = TraceArgs.new(path);
        let text = _output(args);
        assert.contains(
            text,
            `Evil\\u{1b}[31m\\u{7f}\\u{80}\\u{9b}\\u{9f}\\u{202e}\\u{2028}\\u{e0041}\\\\u{1b}`,
        );
        assert.contains(text, `violated: "Bad\\u{1b}[31m\\u{9b}\\u{202e}\\u{2029}"`);
        assert.is_true(text.ends_with(
            "#2              ?  Type {\"t\":\"a\\u{9b}31m\\u{202e}b\\u{7f}\"}\n#3              ?  [\"\\u{9b}\\u{202e}\"]\n",
        ));
        for (let ch in evil) {
            assert.is_true(!text.includes(ch));
        }

        let json = _output(TraceArgs {
            ...args,
            json: true,
        });
        assert.contains(
            json,
            `Evil\\u001b[31m\\u007f\\u0080\\u009b\\u009f\\u202e\\u2028\\udb40\\udc41\\\\u{1b}`,
        );
        assert.contains(json, `Bad\\u001b[31m\\u009b\\u202e\\u2029`);
        for (let ch in evil) {
            assert.is_true(!json.includes(ch));
        }
        let lines = json.trim_end().split("\n").map((l) -> {
            baml.json.parse(l)
        });
        assert.equal(lines.length(), 4);
        assert.equal(_json_field(lines[1], "metadata"), baml.json.parse(raw))
    }

    test "escapes_format_characters" {
        let pairs: (string, string)[] = [
            ("\u{00ad}", "\\u{ad}"),
            ("\u{061c}", "\\u{61c}"),
            ("\u{200b}", "\\u{200b}"),
            ("\u{200f}", "\\u{200f}"),
            ("\u{2028}", "\\u{2028}"),
            ("\u{2029}", "\\u{2029}"),
            ("\u{202a}", "\\u{202a}"),
            ("\u{2060}", "\\u{2060}"),
            ("\u{2066}", "\\u{2066}"),
            ("\u{2069}", "\\u{2069}"),
            ("\u{feff}", "\\u{feff}"),
            ("\u{fff9}", "\\u{fff9}"),
            ("\u{e0041}", "\\u{e0041}"),
        ];
        for (let pair in pairs) {
            assert.equal(printable(`a${pair.0}b`), `a${pair.1}b`);
        }
        assert.equal(printable("café ✓"), "café ✓")
    }

    test "formats_sizes" {
        assert.equal(format_bytes(1023), "1023 B");
        assert.equal(format_bytes(2048), "2.0 KB");
        assert.equal(format_bytes(100_000_000), "95.4 MB");
        assert.equal(format_bytes(3 << 30), "3.0 GB")
    }

    test "shows_a_truncated_trace_up_to_the_cut" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-trunc-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_trace(dir, false);
        let file = bombadil_trace.read_file_bytes(path);
        baml.fs.write_bytes(path, file.slice(0, file.length() - 1));
        let out = _output(TraceArgs.new(path));
        assert.is_true(out.includes("#2 ") && !out.includes("#3 "))
    }

    test "keeps_only_sgr_styling" {
        assert.equal(
            printable_styled(
                "ok",
                "\u{001b}[0m\u{001b}[38;5;1;48:2::1:2:3mok\u{001b}]8;;x\u{0007}\u{001b}[2J\u{001b}[m",
            ),
            "\u{001b}[0m\u{001b}[38;5;1;48:2::1:2:3mok\\u{1b}]8;;x\\u{7}\\u{1b}[2J\u{001b}[m",
        );
        assert.equal(
            printable_styled("ok", "\u{001b}[1mok"),
            "\u{001b}[1mok\u{001b}[0m",
        );
        assert.equal(printable_styled("a\u{202e}b", "a\u{202e}b"), "a\\u{202e}b");
        assert.equal(
            printable_styled("\u{001b}[31mx", "\u{001b}[0m\u{001b}[31mx\u{001b}[0m"),
            "\\u{1b}[31mx",
        );
        assert.equal(sgr_prefix("\u{001b}[1;2mx"), "\u{001b}[1;2m");
        assert.equal(sgr_prefix("\u{001b}[mx"), "\u{001b}[m");
        for (
            let not_sgr in [
                "\u{001b}[1;2",
                "\u{001b}[?25h",
                "\u{001b}[1 m",
                "\u{001b}]0m",
                "x",
                "\u{001b}[>4;2m",
                "\u{001b}[?1m",
            ]
        ) {
            assert.equal(sgr_prefix(not_sgr), null);
        }
        assert.is_true(true)
    }

    test "shows_screens_full_height_at_the_scroll_offset" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-scr-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let snapshot = _make_term_snapshot(b"one\r\ntwo\r\nthree\r\nfour\r\nfive");
        let blank = _make_term_snapshot(b"");
        let path = _write_terminal_screens(dir, [
            (`{"action":null,"state":{"scroll_offset":0}}`, snapshot),
            (`{"action":null,"state":{"scroll_offset":2}}`, snapshot),
            (`{"action":null}`, snapshot),
            (`{"action":null,"state":{"scroll_offset":"0"}}`, snapshot),
            (`{"action":null,"state":{"scroll_offset":0}}`, blank),
            (`{"action":null}`, null),
        ]);
        let shown = _output(TraceArgs {
            ...TraceArgs.new(path),
            screen: true,
        });
        let screens = shown.trim_end().split("\n").filter((line) -> {
            !line.starts_with("#")
        });
        assert.equal(screens, [
            "terminal trace",
            "       | one",
            "       | two",
            "       | three",
            "       | four",
            "       | four",
            "       | five",
            "       | four",
            "       | five",
            "       | ",
            "       | ",
            "       (no screen: no terminal snapshot was recorded)",
        ])
    }

    test "escapes_screens" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-escr-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let snapshot = _make_term_snapshot(
            "\u{001b}]0;title\u{0007}\u{001b}[31ma\u{202e}b\\c\u{001b}[0m\r\n\u{001b}]8;;http://x\u{001b}\\d\u{009b}2Je\u{200b}\u{001b}]8;;\u{001b}\\"
                .to_utf8(),
        );
        let path = _write_terminal_screens(dir, [
            (`{"action":null,"state":{"scroll_offset":0}}`, snapshot),
        ]);

        let plain = _output(TraceArgs {
            ...TraceArgs.new(path),
            screen: true,
        });
        assert.is_true(
            plain.ends_with("       | a\\u{202e}b\\\\c\n       | d2Je\\u{200b}\n"),
        );

        let colored = _output(TraceArgs {
            ...TraceArgs.new(path),
            color: true,
        });
        let lines = colored.trim_end().split("\n");
        assert.equal(lines.length(), 4);
        assert.contains(lines[2], "\u{001b}[38;5;1m");
        assert.is_true(lines[2].ends_with("\u{001b}[0m"));
        for (let evil in ["\u{0007}", "\u{009b}", "\u{202e}", "\u{200b}", "\u{001b}]"]) {
            assert.is_true(!colored.includes(evil));
        }

        let json = _output(TraceArgs {
            ...TraceArgs.new(path),
            json: true,
            color: true,
        });
        let parsed = baml.json.parse(json.trim_end());
        let screen_lines = _json_str_field(parsed, "screen").split("\n");
        let shown = lines.slice(2, lines.length()).map((l) -> {
            l.slice(9, l.length())
        });
        assert.equal(screen_lines, shown)
    }

    test "adds_screens_to_json" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-scrjson-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let snapshot = _make_term_snapshot("\u{001b}[31mred\u{202e}\u{001b}[0m\r\nx".to_utf8());
        let path = _write_terminal_screens(dir, [
            (`{"action":null,"state":{"scroll_offset":0}}`, snapshot),
            (`{"action":null}`, null),
        ]);
        for (let color in [false, true]) {
            let json = _output(TraceArgs {
                ...TraceArgs.new(path),
                screen: true,
                json: true,
                color: color,
            });
            assert.is_true(!json.includes("\u{001b}"));
            assert.is_true(!json.includes("\u{202e}"));
            let lines = json.trim_end().split("\n").map((l) -> {
                baml.json.parse(l)
            });
            assert.equal(lines.length(), 2);
            let scr = _json_str_field(lines[0], "screen");
            if (color) {
                assert.contains(scr, "\u{001b}[38;5;1mred");
            } else {
                assert.equal(scr, "red\u{202e}\nx");
            }
            assert.equal(_json_field(lines[1], "screen"), null);
        }

        let plain_json = _output(TraceArgs {
            ...TraceArgs.new(path),
            json: true,
        });
        assert.is_true(!plain_json.includes("screen"))
    }

    test "refuses_screens_of_other_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-tr-scrbr-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = _write_browser_states(dir, []);
        let err = {
            _show_to_buf(
                TraceArgs {
                    ...TraceArgs.new(path),
                    screen: true,
                },
                bombadil_trace.ByteBuffer.new(),
            );
            ""
        } catch (e) {
            let te: TraceCliError => te.to_string(),
        };
        assert.equal(err, "--screen only applies to terminal traces")
    }
}
