// End-to-end CLI tests for `bombadil external` (`test`, `fuzz`, `shrink`).
// Port of `lib/bombadil-cli/tests/external.rs`, plus `counter-driver.sh` CLI coverage.

const _SPEC: string = `
    import { eventually } from '@antithesishq/bombadil';
    import { extract, actions } from '@antithesishq/bombadil/external';
    const state = extract((s: {done: boolean, big: boolean}) => s);
    export const finished = eventually(() => state.current.done);
    export const step = actions(() => [state.current.big ? 'X'.repeat(1048576) : null]);
`;

const _DRIVER: string = `
    case "$1" in
      broken) exit 4 ;;
      slow) [ "$BOMBADIL_RUN_ID" = 0 ] || exec sleep 5 ;;
      frozen) stall=5000 ;;
    esac
    echo '{"type":"initialized","name":"test","protocol":0,"stall_timeout_ms":'"\${stall:-100}"'}'
    first='{"type":"state","state":{"done":false,"extra":"\\ud800"}}'
    last='{"type":"state","state":{"done":true}}'
    case "$1" in
      blocked) echo '{"type":"state","state":{"big":true,"done":false}}'; exec sleep 5 ;;
      duplicate) printf '%s\\n%s\\n' "$first" "$last" ;;
      prefix) printf '%s\\n{' "$first" ;;
      frozen)
        for i in $(seq 1 80); do
          echo '{"type":"state","timestamp_us":123456789,"state":{"done":false}}'
          read -r line || exit 3
          [ "$line" != '{"type":"terminate"}' ] || exit 0
          sleep 0.03
        done
        exit 8 ;;
      *) printf '%s\\n' "$first" ;;
    esac
    read -r line || exit 3
    [ "$line" = '{"type":"apply_action","action":null}' ] || exit 4
    case "$1" in
      late) sleep 0.17 ;;
      duplicate) echo '{"type":"error","message":"invalid action"}'; exit 7 ;;
    esac
    echo "$last"
    read -r line || exit 5
    [ "$line" = '{"type":"terminate"}' ] || exit 6
    case "$1" in
      fail) echo '{"type":"error","message":"shutdown failed"}'; exit 7 ;;
      nonzero) exit 9 ;;
    esac
`;

const _NUM_DRIVER: string = `
    echo '{"type":"initialized","protocol":0,"name":"num"}'
    echo '{"type":"state","state":false}'
    read -r a
    echo '{"type":"state","state":true}'
    read -r a
`;

const _COUNTER_SPEC: string = `
    import { always } from "@antithesishq/bombadil";
    import { actions, extract, integer } from "@antithesishq/bombadil/external";

    const count = extract((state: { count: number }) => state.count);

    export const countAtMostThree = always(() => count.current <= 3);

    export const counter = actions(() => [
      { Increment: { by: integer([1, 2]) } },
      "Reset",
    ]);
`;

function _run_external_argv(argv: string[], path_env: string? = null) -> RunResult throws never {
    let cmd = external_command();
    let matches = cmd.try_get_matches_from(argv) catch (e) {
        let pe: clap.ParseError => return RunResult {
            exit_code: if (pe.use_stderr()) { 1 } else { 0 },
            stdout: "",
            stderr: pe.to_string(),
        },
    };
    run_matches_captured(matches, path_env = path_env, emit_io = false)
}

function _invoke(
    dir: string,
    mode: string,
    args: string[],
    spec: string,
    driver: string,
) -> RunResult throws baml.errors.Io {
    let spec_path = baml.path.join([dir, "spec.ts"]);
    baml.fs.write(spec_path, spec);
    let out_path = baml.path.join([dir, mode]);
    let argv: string[] = [
        "external",
        ...args,
        "--specification",
        spec_path,
        "--output-path",
        out_path,
        "--",
        "sh",
        "-c",
        driver,
        "driver",
        mode,
    ];
    _run_external_argv(argv)
}

function _run(dir: string, mode: string, args: string[]) -> RunResult throws baml.errors.Io {
    _invoke(dir, mode, args, _SPEC, _DRIVER)
}

function _show_trace_text(path: string) -> string
    throws root.trace.TraceCliError | baml.errors.InvalidArgument
{
    let buf = bombadil_trace.ByteBuffer.new();
    let slot = root.trace.ExtractedSlot { value: null };
    root.trace.show_into(root.trace.TraceArgs.new(path), buf, slot);
    string.from_utf8(buf.to_bytes())
}

function _counter_driver_script_path() -> string throws baml.errors.Io {
    let cwd = baml.sys.current_dir();
    let candidates = [
        baml.path.join([
            cwd,
            "packages/bombadil_rpc/tests/fixtures/counter-driver.sh",
        ]),
        baml.path.join([cwd, "../bombadil_rpc/tests/fixtures/counter-driver.sh"]),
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
        `could not locate bombadil_rpc/tests/fixtures/counter-driver.sh from ${cwd}`,
    )
}

function _pid_is_alive(pid: int) -> bool throws never {
    let res = baml.sys.run("kill", args = ["-0", `${pid}`], stderr = "ignore") catch (_) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => return false,
    };
    res.ok()
}

testset "external" {
    test "outputs_cannot_overwrite_inputs" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-ext-protect-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        assert.equal(_run(dir, "trace", ["test"]).exit_code, 0);

        let trace_path = baml.path.join([dir, "trace"]);
        let trace_sym = baml.path.join([dir, "trace-sym"]);
        let trace_hard = baml.path.join([dir, "trace-hard"]);
        baml.fs.symlink(trace_path, trace_sym);
        let ln_res = baml.sys.run("ln", args = [trace_path, trace_hard]);
        assert.is_true(ln_res.ok());

        let spec_path = baml.path.join([dir, "spec.ts"]);
        let mid_path = baml.path.join([dir, "mid.ts"]);
        let dep_path = baml.path.join([dir, "dep.ts"]);
        let driver_path = baml.path.join([dir, "driver"]);
        baml.fs.write(spec_path, `import './mid.ts';\n${_SPEC}`);
        baml.fs.write(mid_path, "import './dep.ts';");
        baml.fs.write(dep_path, "export const x = 1;");
        baml.fs.write(driver_path, `#!/bin/sh\n${_DRIVER}`);
        let chmod_res = baml.sys.run("chmod", args = ["755", driver_path]);
        assert.is_true(chmod_res.ok());

        let cases: (string[], string)[] = [
            ([driver_path], trace_path),
            ([driver_path], trace_sym),
            ([driver_path], trace_hard),
            ([driver_path], spec_path),
            ([driver_path], dep_path),
            ([driver_path], driver_path),
            (["driver"], driver_path),
            (["sh", driver_path], driver_path),
        ];
        let custom_path = `${dir}:/bin:/usr/bin`;
        for (let pair in cases) {
            let (let program, let input_path) = pair;
            let original = bombadil_trace.read_file_bytes(input_path);
            for (let flag in ["--action-templates", "--output-path"]) {
                let argv: string[] = [
                    "external",
                    "test",
                    "--specification",
                    spec_path,
                    "--reproduce",
                    trace_path,
                    "--output-path-overwrite",
                    flag,
                    input_path,
                    "--",
                    ...program,
                ];
                let res = _run_external_argv(argv, path_env = custom_path);
                assert.equal(bombadil_trace.read_file_bytes(input_path), original);
                assert.equal(res.exit_code, 1);
                assert.contains(res.stderr, "must differ");
            }
        }
        assert.is_true(true)
    }

    test "decimals_survive_states_replay_and_weights" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let header = "import {always, eventually} from '@antithesishq/bombadil'; import {actions, extract} from '@antithesishq/bombadil/external'; const v = extract(s => s);";
        for (let n in ["0.5", "0.009900990099009901"]) {
            let dir1 = baml.fs.make_temp_dir("bombadil-ext-dec1-");
            defer {
                baml.fs.remove_dir_all(dir1) catch (_) {
                    baml.errors.Io => {},
                };
            }
            let spec1 = `${header} export const p = always(() => v.current === ${n}).within(1, 'milliseconds'); export const a = actions(() => [null]);`;
            let drv1 = _NUM_DRIVER
                .replace_all("\"state\":false", `"timestamp_us":0,"state":${n}`)
                .replace_all("\"state\":true", `"timestamp_us":5000,"state":${n}`);
            let equal = _invoke(dir1, "out", ["test", "--exit-on-violation"], spec1, drv1);
            assert.equal(equal.exit_code, 0);

            let dir2 = baml.fs.make_temp_dir("bombadil-ext-dec2-");
            defer {
                baml.fs.remove_dir_all(dir2) catch (_) {
                    baml.errors.Io => {},
                };
            }
            let rows_path = baml.path.join([dir2, "rows"]);
            let first_path = baml.path.join([dir2, "first"]);
            let spec2 = `${header} export const p = eventually(() => v.current); export const a = actions(() => [${n}]);`;
            let first = _invoke(
                dir2,
                "first",
                ["test", "--action-templates", rows_path],
                spec2,
                _NUM_DRIVER,
            );
            assert.equal(first.exit_code, 0);

            let again = _invoke(
                dir2,
                "again",
                ["test", "--reproduce", first_path],
                spec2,
                _NUM_DRIVER,
            );
            assert.equal(again.exit_code, 0);

            let row_json = baml.json.parse(baml.fs.read(rows_path).trim());
            let key_str = baml.json.stringify(baml.json.field(row_json, "key"));
            let weights_path = baml.path.join([dir2, "weights"]);
            baml.fs.write(
                weights_path,
                `{"format":${bombadil.model.WEIGHTS_FORMAT},"key":{"components":["place"]},"states":{},"templates":{${key_str}:{"Literal":${n}}}}`,
            );
            let _ = bombadil.model.Weights.load<
                bombadil_rpc.action.ExternalAction,
                bombadil_rpc.action.ExternalActionTemplate,
            >(weights_path);
        }
        assert.is_true(true)
    }

    test "no_observations_cannot_pass" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let silent_driver = `echo '{"type":"initialized","protocol":0,"name":"t"}'; exec sleep 4`;
        let codes: int[] = [];
        for (
            let args in [
                ["test", "--time-limit", "1s"],
                ["fuzz", "--time-limit-fuzz", "1s"],
            ]
        ) {
            let dir = baml.fs.make_temp_dir("bombadil-ext-noobs-");
            defer {
                baml.fs.remove_dir_all(dir) catch (_) {
                    baml.errors.Io => {},
                };
            }
            let out = _invoke(dir, "empty", args, _SPEC, silent_driver);
            codes.push(out.exit_code);
        }
        assert.equal(codes, [1, 1])
    }

    test "null_action_and_surrogate_state_survive_reproduction" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-ext-null-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let first = _run(dir, "first", ["test"]);
        assert.equal(first.exit_code, 0);

        let first_path = baml.path.join([dir, "first"]);
        let replay = _run(dir, "again", ["test", "--reproduce", first_path]);
        assert.equal(replay.exit_code, 0);

        let again_path = baml.path.join([dir, "again"]);
        let actions = bombadil_rpc.trace.load_trace_actions(again_path).actions;
        assert.equal(actions.length(), 1);
        assert.equal(actions[0].action.value, null);

        let text = _show_trace_text(again_path);
        let init_matches = text.split("(initial state)").length() - 1;
        assert.equal(init_matches, 1);
        assert.is_true(
            text.lines().some((line) -> {
                line.starts_with("#1 ") && line.ends_with("  null")
            }),
        );

        let reader = bombadil_trace.open_trace<bombadil_rpc.ExternalTraceEntry>(again_path);
        defer {
            reader.close();
        }
        let initial = reader.next_state() ?? baml.sys.panic("missing initial state");
        assert.equal(
            baml.json.field(initial.metadata.entry.state, "extra"),
            "\u{fffd}",
        );
        let second = reader.next_state() ?? baml.sys.panic("missing second state");
        assert.equal(baml.json.field(second.metadata.entry.state, "done"), true)
    }

    test "unsolicited_states_and_shutdown_failures_fail_the_run" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let cases: (string, string)[] = [
            ("duplicate", "unsolicited"),
            ("prefix", "unsolicited"),
            ("fail", "shutdown failed"),
            ("nonzero", "exit status: 9"),
        ];
        for (let pair in cases) {
            let dir = baml.fs.make_temp_dir("bombadil-ext-unsol-");
            defer {
                baml.fs.remove_dir_all(dir) catch (_) {
                    baml.errors.Io => {},
                };
            }
            let out = _run(dir, pair.0, ["test"]);
            assert.equal(out.exit_code, 1);
            assert.contains(out.stderr, pair.1);
        }
        assert.is_true(true)
    }

    test "stall_deadline_includes_writes_and_preserves_pending_actions" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-ext-stall-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        for (let mode in ["late", "blocked"]) {
            let start = baml.time.Instant.now();
            let out = _run(dir, mode, ["test"]);
            assert.is_true(start.elapsed().to_seconds() < 4n);
            assert.equal(out.exit_code, 1);
            assert.contains(out.stdout, "driver stalled");
            let actions =
                bombadil_rpc.trace.load_trace_actions(baml.path.join([dir, mode])).actions;
            assert.equal(actions.length(), 1);
            assert.equal(actions[0].action.value == null, mode == "late");
        }
        assert.is_true(true)
    }

    test "frozen_driver_clock_does_not_extend_the_test" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-ext-frozen-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let out = _run(dir, "frozen", ["test", "--time-limit", "1s"]);
        assert.equal(out.exit_code, 0);
        assert.contains(out.stdout, "time limit hit");
        let actions = bombadil_rpc.trace.load_trace_actions(baml.path.join([dir, "frozen"]));
        assert.is_true(actions.actions.length() > 0)
    }

    test "interrupt_during_partial_handshake_stops_the_driver_group" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-ext-int-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let spec_path = baml.path.join([dir, "spec.ts"]);
        let pids_tmp = baml.path.join([dir, "pids.tmp"]);
        let pids_path = baml.path.join([dir, "pids"]);
        baml.fs.write(spec_path, _SPEC);
        let interrupted = bombadil.driver.AtomicBool.new(false);
        let driver_args = DriverArgs {
            specification_file: spec_path,
            command: [
                "sh",
                "-c",
                `sleep 10 & printf '{'; echo $$ $! >"${pids_tmp}"; mv "${pids_tmp}" "${pids_path}"; wait`,
            ],
        };
        let (let driver, let _protected) =
            driver_args.to_driver(interrupted, null, baml.path.join([dir, "out"]), null, null);
        let handle = spawn {
            {
                let s = driver.new_session(bombadil.driver.RunId.default());
                s.terminate() catch (_) {
                    bombadil.driver.DriverError => null,
                };
                ""
            } catch (e) {
                let de: bombadil.driver.DriverError => de.to_string(),
            }
        };
        let start = baml.time.Instant.now();
        while (!baml.fs.exists(pids_path)) {
            assert.is_true(start.elapsed().to_seconds() < 5n);
            baml.sys.sleep(baml.time.Duration.from_milliseconds(10n));
        }
        interrupted.store(true);
        let err_msg = await handle;
        assert.contains(err_msg, "initialization interrupted");
        let pids_text = baml.fs.read(pids_path).trim();
        let pids = pids_text.split(" ").filter((p) -> { !p.is_empty() });
        assert.is_true(pids.length() == 2);
        for (let raw_pid in pids) {
            let pid = int.parse(raw_pid);
            assert.is_true(!_pid_is_alive(pid));
        }
        assert.is_true(true)
    }

    test "fuzz_runs_are_accounted_for" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let silent_after_first = `
            if [ "$BOMBADIL_RUN_ID" != 0 ]; then
                echo '{"type":"initialized","protocol":0,"name":"silent","stall_timeout_ms":5000}'
                exec sleep 5
            fi
            ${_DRIVER}
        `;
        let slow_first_state = `
            echo '{"type":"initialized","protocol":0,"name":"t","stall_timeout_ms":5000}'
            sleep 0.3
            echo '{"type":"state","state":{"done":false}}'
            read -r line
            [ "$line" != '{"type":"terminate"}' ] || exit 0
            echo '{"type":"state","state":{"done":true}}'
            read -r line
        `;
        let delayed_driver = `sleep 2\n${_DRIVER}`;

        let cases: (string, string, string, string, int, string)[] = [
            // Each run must evaluate a state.
            (
                "mixed",
                silent_after_first,
                "1s",
                "2s",
                1,
                "before evaluating any state",
            ),
            // A run's limit includes the handshake.
            (
                "delayed",
                delayed_driver,
                "1s",
                "3s",
                1,
                "during session initialization",
            ),
            // The campaign ending before a run's first state is not its failure,
            ("cut", slow_first_state, "2s", "1s", 0, "no violations"),
            // nor during a later handshake,
            ("slow", _DRIVER, "10s", "1s", 0, "in 1 run!"),
            // but a driver that fails to start is.
            (
                "broken",
                _DRIVER,
                "10s",
                "1s",
                1,
                "Session initialization failed",
            ),
            ("late", _DRIVER, "10s", "1s", 1, "driver stalled"),
        ];
        for (let item in cases) {
            let (
                let mode,
                let drv,
                let run_lim,
                let fuzz_lim,
                let code,
                let excerpt,
            ) = item;
            let dir = baml.fs.make_temp_dir("bombadil-ext-fuzz-");
            defer {
                baml.fs.remove_dir_all(dir) catch (_) {
                    baml.errors.Io => {},
                };
            }
            let res = _invoke(
                dir,
                mode,
                [
                    "fuzz",
                    "--parallelism",
                    "1",
                    "--time-limit-run",
                    run_lim,
                    "--time-limit-fuzz",
                    fuzz_lim,
                ],
                _SPEC,
                drv,
            );
            assert.equal(res.exit_code, code);
            assert.contains(res.stdout, excerpt);
            assert.equal(
                res.stdout.includes("bombadil trace"),
                mode == "mixed" || mode == "late",
            );
        }
        assert.is_true(true)
    }

    test "counter_driver_test_fuzz_and_shrink_end_to_end" {
        if (baml.sys.platform() == "windows") {
            assert.is_true(true);
            return;
        }
        let dir = baml.fs.make_temp_dir("bombadil-ext-counter-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let spec_path = baml.path.join([dir, "counter.spec.ts"]);
        baml.fs.write(spec_path, _COUNTER_SPEC);
        let script = _counter_driver_script_path();

        let trace_path = baml.path.join([dir, "run.bin"]);
        let test_res = _run_external_argv([
            "external",
            "test",
            "--exit-on-violation",
            "--time-limit",
            "10s",
            "--output-path",
            trace_path,
            "--specification",
            spec_path,
            "--",
            "sh",
            script,
        ]);
        assert.equal(test_res.exit_code, 2);
        assert.contains(test_res.stdout, "Exited due to violation");

        let original_actions = bombadil_rpc.trace.load_trace_actions(trace_path).actions;
        assert.is_true(original_actions.length() >= 2);

        let shrunk_path = baml.path.join([dir, "shrunk.bin"]);
        let shrink_res = _run_external_argv([
            "external",
            "shrink",
            "--trace",
            trace_path,
            "--output-path",
            shrunk_path,
            "--calibration-runs",
            "2",
            "--confirmation-runs-max",
            "2",
            "--specification",
            spec_path,
            "--",
            "sh",
            script,
        ]);
        assert.equal(shrink_res.exit_code, 0);
        assert.contains(shrink_res.stdout, "Shrinking finished!");
        assert.contains(shrink_res.stdout, "Property:   countAtMostThree");

        let shrunk_actions = bombadil_rpc.trace.load_trace_actions(shrunk_path).actions;
        assert.is_true(shrunk_actions.length() <= original_actions.length());
        assert.is_true(shrunk_actions.length() <= 3);

        let fuzz_path = baml.path.join([dir, "fuzz.bin"]);
        let fuzz_res = _run_external_argv([
            "external",
            "fuzz",
            "--exit-on-violation",
            "--parallelism",
            "1",
            "--time-limit-run",
            "5s",
            "--time-limit-fuzz",
            "10s",
            "--output-path",
            fuzz_path,
            "--specification",
            spec_path,
            "--",
            "sh",
            script,
        ]);
        assert.equal(fuzz_res.exit_code, 2);
        assert.contains(fuzz_res.stdout, "bombadil trace")
    }
}
