// End-to-end integration tests running `tests/fixtures/counter-driver.sh`.
// Port of `lib/bombadil-rpc/tests/external_driver_test.rs`.

const _COUNTER_SPECIFICATION: string = `
    import { always } from "@antithesishq/bombadil";
    import { actions, extract, integer } from "@antithesishq/bombadil/external";

    const count = extract((state: { count: number }) => state.count);

    export const countAtMostThree = always(() => count.current <= 3);

    export const counter = actions(() => [
      { Increment: { by: integer([1, 2]) } },
      "Reset",
    ]);
`;

function _counter_driver_script_path() -> string throws baml.errors.Io {
    let cwd = baml.sys.current_dir();
    let candidates = [
        baml.path.join([cwd, "tests/fixtures/counter-driver.sh"]),
        baml.path.join([
            cwd,
            "packages/bombadil_rpc/tests/fixtures/counter-driver.sh",
        ]),
        baml.path.join([
            cwd,
            "port/packages/bombadil_rpc/tests/fixtures/counter-driver.sh",
        ]),
        baml.path.join([
            cwd,
            "bombadil/port/packages/bombadil_rpc/tests/fixtures/counter-driver.sh",
        ]),
    ];
    for (let candidate in candidates) {
        if (baml.fs.exists(candidate)) {
            return candidate;
        }
    }
    baml.sys.panic(
        `could not locate tests/fixtures/counter-driver.sh from ${cwd}`,
    )
}

function _counter_driver(env_assignments: string[]) -> (ExternalDriver, string)
    throws baml.errors.Io | bombadil.specification.result.SpecificationError
{
    let specification_bundle = bombadil.specification.bundler.bundle_source(_COUNTER_SPECIFICATION);
    let script = _counter_driver_script_path();
    let args: string[] = [...env_assignments, "sh", script];
    let driver = ExternalDriver {
        interrupted: bombadil.driver.AtomicBool.new(false),
        deadline: null,
        specification_bundle: specification_bundle,
        program: "env",
        arguments: args,
    };
    (driver, specification_bundle)
}

function _pid_is_alive(pid: int) -> bool throws never {
    let res = baml.sys.run("kill", args = ["-0", `${pid}`], stderr = "ignore") catch (e) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => return false,
    };
    res.ok()
}

testset "external_driver_test" {
    test "handshake_rejects_other_protocols_and_driver_errors" {
        let cases: (string, string)[] = [
            ("PROTOCOL=7", "protocol version 7"),
            ("INIT_ERROR=emulator not found", "emulator not found"),
        ];
        for (let pair in cases) {
            let (let driver, let _bundle) = _counter_driver([pair.0]);
            let err_msg = {
                let s = driver.new_session(bombadil.driver.RunId.default());
                s.terminate() catch (e) {
                    bombadil.driver.DriverError => null,
                };
                ""
            } catch (e) {
                let de: bombadil.driver.DriverError => de.to_string(),
            };
            assert.contains(err_msg, pair.1);
        }
        assert.is_true(true)
    }

    test "terminating_a_session_stops_what_its_driver_started" {
        let dir = baml.fs.make_temp_dir("bombadil-rpc-pgid-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let pidfile = baml.path.join([dir, "child.pid"]);
        let (let driver, let _bundle) = _counter_driver([`CHILD_PIDFILE=${pidfile}`]);
        let session = driver.new_session(bombadil.driver.RunId.default());
        let child_pid = int.parse(baml.fs.read(pidfile).trim());
        assert.is_true(_pid_is_alive(child_pid));
        session.terminate();
        // The driver exits on `terminate`, but its child would live on without process-group stop.
        assert.is_true(!_pid_is_alive(child_pid))
    }

    test "counter_runs_match_the_model" {
        // Bytes that are neither UTF-8 nor free of newlines, as in a real PNG.
        let png = b"\x89PNG\r\n\x1a\nexternal\n\xff\x00 screenshot fixture\n";
        let dir = baml.fs.make_temp_dir("bombadil-rpc-counter-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let screenshot_path = baml.path.join([dir, "screenshot.png"]);
        baml.fs.write_bytes(screenshot_path, png);
        let screenshot_env = `SCREENSHOT_FILE=${screenshot_path}`;
        let run_idx = 0;

        hegel_test.hegel(
            (tc) -> {
                let epoch = tc.draw(hegel_test.integers(1_000_000, 2_000_000_000)) + 0n;
                let increments = tc.draw(hegel_test.lists(hegel_test.integers(0, 2), 0, 15));
                let (let driver, let bundle) = _counter_driver([`EXTRAS=${epoch}`, screenshot_env]);
                let trace_path = baml.path.join([dir, `trace-${run_idx}.bin`]);
                run_idx += 1;
                let trace_writer = ExternalTraceWriter.initialize(trace_path, false);

                let count = 0;
                let expected_counts: int[] = [];
                let expected_actions: baml.json.json[] = [];
                let expected_timestamps: bigint[] = [];
                let expected_settled: bool?[] = [];
                let expected_not_applied: string?[] = [];
                let actions: bombadil.model.Recorded<ExternalAction>[] = [];

                let steps: int?[] = [null];
                for (let inc in increments) {
                    steps.push(inc);
                }

                let step_idx = 0;
                while (step_idx < steps.length()) {
                    let inc = steps[step_idx];
                    let action_json: baml.json.json = if let by: int = inc {
                        if (by == 0) {
                            "Reset"
                        } else {
                            { "Increment": { "by": by } }
                        }
                    } else {
                        null
                    };
                    let not_applied: string? = if (inc == 0 && count == 0) {
                        "already zero"
                    } else {
                        null
                    };
                    count = if let by: int = inc {
                        if (by == 0) {
                            0
                        } else {
                            count + by
                        }
                    } else {
                        0
                    };
                    let settled: bool? = if let by: int = inc {
                        if (by > 0) {
                            false
                        } else {
                            null
                        }
                    } else {
                        null
                    };
                    expected_counts.push(count);
                    expected_actions.push(action_json);
                    expected_timestamps.push(epoch + (step_idx + 0n) * 1000n);
                    expected_settled.push(settled);
                    expected_not_applied.push(not_applied);
                    if (inc != null) {
                        actions.push(bombadil.model.Recorded {
                            action: ExternalAction.new(action_json),
                            template: null,
                        });
                    }
                    if (count > 3) {
                        break;
                    }
                    step_idx += 1;
                }

                let strategy = ExternalStrategy {
                    rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
                    mode: ExternalTestModeReproduce {
                        actions: [...actions],
                    },
                    test_start: null,
                    violations_count: 0,
                    exit_on_violation: true,
                    deadline: null,
                    quiet: true,
                };
                let (let templates, let template_rows) =
                    bombadil.model.TemplateRegistry.with_channel();
                let session = driver.new_session(bombadil.driver.RunId.default());
                let verifier =
                    bombadil.specification.verifier.new_verifier<ExternalActionTemplate>(bundle);
                let exit = bombadil.runner
                    .run<
                        ExternalAction,
                        ExternalActionTemplate,
                        ExternalState,
                        ExternalSession,
                        ExternalStrategy,
                        ExternalTraceWriter,
                    >(
                        session,
                        strategy,
                        verifier,
                        trace_writer,
                        templates,
                        null,
                        bombadil.driver.AtomicBool.new(false),
                    );
                templates.close();

                let registered_keys: map<string, bool> = {};
                while (true) {
                    let row_opt: uint8array? = template_rows.try_recv() catch (e) {
                        baml.sync.ChannelEmpty | baml.sync.ChannelClosed => null,
                    };
                    let row = row_opt ?? break;
                    let entry = baml.json.parse(string.from_utf8(row));
                    let key =
                        baml.json.to<bombadil_schema.ActionKey>(baml.json.field(entry, "key"));
                    registered_keys.set(key.to_string(), true);
                }
                assert.equal(registered_keys.length(), 2);
                assert.equal(exit == ExitReason.ExitOnViolation, count > 3);
                assert.is_true(
                    exit == ExitReason.ExitOnViolation || exit == ExitReason.Reproduced,
                );
                trace_writer.close();

                let reader = bombadil_trace.open_trace<baml.json.json>(trace_path);
                defer {
                    reader.close();
                }
                assert.equal(reader.driver, bombadil_trace.TraceDriverExternal {});
                let states = reader.collect_states();
                assert.is_true(reader.finished());
                assert.equal(states.length(), expected_counts.length());

                let idx = 0;
                while (idx < states.length()) {
                    let meta = match (states[idx].metadata) {
                        let m: map<string, baml.json.json> => m,
                        _ => baml.sys.panic("expected metadata object"),
                    };
                    assert.equal(meta["state"], { "count": expected_counts[idx] });
                    assert.equal(meta["action"], expected_actions[idx]);
                    assert.equal(
                        baml.json
                            .to<bombadil_schema.Time>(meta["timestamp"])
                            .as_micros(),
                        expected_timestamps[idx],
                    );
                    let got_settled: bool? = if (meta.has("settled")) {
                        baml.json.to<bool?>(meta["settled"])
                    } else {
                        null
                    };
                    assert.equal(got_settled, expected_settled[idx]);
                    let got_not_applied: string? = if (meta.has("not_applied")) {
                        baml.json.to<string?>(meta["not_applied"])
                    } else {
                        null
                    };
                    assert.equal(got_not_applied, expected_not_applied[idx]);
                    assert.is_true(!meta.has("blobs"));

                    let available = baml.json
                        .to<(bombadil_schema.ActionKey, float)[]>(meta["actions_available"]);
                    assert.equal(available.length(), 2);
                    for (let avail in available) {
                        assert.is_true(registered_keys.has(avail.0.to_string()));
                    }
                    let has_action_taken = meta.has("action_taken") && meta["action_taken"] != null;
                    assert.equal(has_action_taken, idx > 0);
                    if (has_action_taken) {
                        let taken = baml.json.to<bombadil_schema.ActionKey>(meta["action_taken"]);
                        assert.is_true(registered_keys.has(taken.to_string()));
                    }
                    let expected_payload: uint8array? = if (expected_counts[idx] == 0) {
                        png
                    } else {
                        null
                    };
                    assert.equal(states[idx].payload, expected_payload);
                    idx += 1;
                }

                let loaded = root.trace.load_trace_actions(trace_path);
                assert.equal(loaded.actions.length(), actions.length());
                let ai = 0;
                while (ai < actions.length()) {
                    assert.equal(loaded.actions[ai].action, actions[ai].action);
                    let tk = loaded.actions[ai].template ?? baml.sys.panic("missing template key");
                    assert.is_true(registered_keys.has(tk.to_string()));
                    ai += 1;
                }
                let expected_earliest: int? = if (count > 3) { actions.length() } else { null };
                assert.equal(
                    loaded.violations_earliest.get("countAtMostThree"),
                    expected_earliest,
                );
                let expected_viols = if (count > 3) { 1 } else { 0 };
                assert.equal(strategy.violations_count, expected_viols);
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "screenshots_must_match_their_declaration" {
        let dir = baml.fs.make_temp_dir("bombadil-rpc-shot-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let png = b"\x89PNG\r\n\x1a\nexternal screenshot fixture";
        let jpeg = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\xff\xd9";
        let cases: (uint8array, string, string?)[] = [
            (jpeg, "SCREENSHOT_TYPE=image/jpeg", null),
            (b"not png", "X=", "not a PNG"),
            (
                png,
                "SCREENSHOT_BYTES=18446744073709551615",
                "exceeds the trace payload limit",
            ),
            (png, "SCREENSHOT_BYTES=-1", "invalid message"),
            (
                png,
                "SCREENSHOT_TYPE=image/webp",
                "only allows image/png or image/jpeg",
            ),
            (png, "SCREENSHOT_TYPE=image/jpeg", "not a JPEG"),
            (png, "SCREENSHOT_TWICE=1", "allows at most 1"),
        ];
        let i = 0;
        for (let item in cases) {
            let shot_path = baml.path.join([dir, `shot-${i}.bin`]);
            baml.fs.write_bytes(shot_path, item.0);
            i += 1;
            let (let driver, let _bundle) =
                _counter_driver([`SCREENSHOT_FILE=${shot_path}`, item.1]);
            let session = driver.new_session(bombadil.driver.RunId.default());
            let event = session.next_event(baml.time.Duration.from_seconds(10n));
            if let expected_err: string = item.2 {
                match (event) {
                    let err: bombadil.driver.DriverEventError => {
                        assert.contains(err.error.to_string(), expected_err);
                    },
                    _ => baml.sys.panic(`${item.1}: expected error containing ${expected_err}`),
                }
            } else {
                match (event) {
                    let sc: bombadil.driver.DriverEventStateChanged<ExternalState> => {
                        assert.equal(sc.state.screenshot_png, item.0);
                    },
                    _ => baml.sys.panic(`${item.1}: expected StateChanged`),
                }
            }
            session.terminate();
        }
        assert.is_true(true)
    }

    test "refuses_other_drivers_and_empty_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-rpc-empty-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let drivers: bombadil_trace.TraceDriver[] = [
            bombadil_trace.TraceDriverBrowser {},
            bombadil_trace.TraceDriverTerminal {},
            bombadil_trace.TraceDriverExternal {},
        ];
        let idx = 0;
        for (let drv in drivers) {
            let path = baml.path.join([dir, `trace-${idx}.bin`]);
            idx += 1;
            let writer = bombadil_trace.TraceFileWriter.create<baml.json.json>(path, drv, false);
            writer.finish();
            let err_msg = {
                root.trace.load_trace_actions(path);
                ""
            } catch (e) {
                let de: bombadil.driver.DriverError => de.to_string(),
            };
            if (drv == bombadil_trace.TraceDriverExternal {}) {
                assert.contains(err_msg, "holds no states");
            } else {
                assert.contains(err_msg, "external");
            }
        }
        assert.is_true(true)
    }

    test "a_state_waiting_at_the_deadline_is_still_checked" {
        // A slow startup can use up the time limit before the first state.
        let (let driver, let bundle) = _counter_driver([]);
        let dir = baml.fs.make_temp_dir("bombadil-rpc-dl-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, "trace.bin"]);
        let trace_writer = ExternalTraceWriter.initialize(path, false);
        let strategy = ExternalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
            mode: ExternalTestModeRandomWalk {},
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: baml.time.Instant.now(),
            quiet: true,
        };
        let session = driver.new_session(bombadil.driver.RunId.default());
        let verifier = bombadil.specification.verifier.new_verifier<ExternalActionTemplate>(bundle);
        let exit = bombadil.runner
            .run<
                ExternalAction,
                ExternalActionTemplate,
                ExternalState,
                ExternalSession,
                ExternalStrategy,
                ExternalTraceWriter,
            >(
                session,
                strategy,
                verifier,
                trace_writer,
                null,
                null,
                bombadil.driver.AtomicBool.new(false),
            );
        assert.equal(exit, ExitReason.TimeLimit);
        trace_writer.close();

        let reader = bombadil_trace.open_trace<ExternalTraceEntry>(path);
        defer {
            reader.close();
        }
        let states = reader.collect_states();
        assert.equal(states.length(), 1)
    }
}
