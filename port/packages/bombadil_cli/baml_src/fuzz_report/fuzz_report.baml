// Post-campaign fuzzing summary report and exit-code determination.
// Port of `lib/bombadil-cli/src/fuzz_report.rs`.

const ERRORS_SHOWN_MAX: int = 5;
const RUN_IDS_SHOWN_MAX: int = 10;

/// Error raised when a fuzzing campaign had worker panics or errored runs
/// (and no property violations).
class FuzzExitError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// Renders the summary printed after a fuzzing campaign. `inspect_command` is
/// the command prefix that shows a trace file given as its last argument.
function render(
    result: bombadil.fuzzer.FuzzResult,
    output_path: string,
    inspect_command: string,
) -> string throws never {
    let parts: string[] = [];
    let run_ids = result.violation_run_ids();
    let errored_count = _runs_errored_count(result);
    parts.push(_render_heading(result, run_ids, errored_count));

    for (let setup_err in result.setup_errors) {
        parts.push(`\nSession initialization failed: ${setup_err}\n`);
    }

    for (let panic_msg in result.worker_panics) {
        parts.push(`\nA fuzz worker panicked: ${panic_msg}\n`);
    }

    if let min_err_run: bombadil.driver.RunId = _min_errored_run_id(result) {
        parts.push(
            _render_run_errors(result, errored_count, output_path, min_err_run),
        );
    }

    if let first_violation: bombadil.driver.RunId = run_ids.at(0) {
        let prompt = if (run_ids.length() == 1) {
            "\nInspect the violation using:\n"
        } else {
            "\nInspect a violation like this (replacing the run ID in the path):\n"
        };
        parts.push(prompt);
        parts.push(
            _format_command(output_path, inspect_command, first_violation),
        );
    }

    parts.join("")
}

/// Returns exit code `2` if the campaign found violations, `0` if clean,
/// or throws `FuzzExitError` for worker panics / errored runs without violations.
function exit_code(result: bombadil.fuzzer.FuzzResult) -> int throws FuzzExitError {
    if (result.property_violation_run_ids.length() > 0) {
        return 2;
    }
    if (result.worker_panics.length() > 0) {
        throw FuzzExitError {
            message: `${result.worker_panics.length()} fuzz worker(s) panicked`,
        };
    }
    if (result.setup_errors.length() > 0) {
        throw FuzzExitError {
            message: `${result.setup_errors.length()} fuzz worker(s) failed to initialize`,
        };
    }
    let errored_count = _runs_errored_count(result);
    if (errored_count > 0) {
        throw FuzzExitError {
            message: `${errored_count} fuzz run(s) errored`,
        };
    }
    0
}

function _render_heading(
    result: bombadil.fuzzer.FuzzResult,
    run_ids: bombadil.driver.RunId[],
    errored_count: int,
) -> string throws never {
    let runs = if (result.runs_count == 1) {
        "1 run"
    } else {
        `${result.runs_count} runs`
    };
    let findings = if (run_ids.length() == 0) {
        if (result.run_errors.length() > 0 || result.setup_errors.length() > 0) {
            ` with errors and no violations reported in ${runs}`
        } else {
            ` with no violations in ${runs}`
        }
    } else {
        `, finding violations in ${run_ids.length()} of ${runs}`
    };
    let text = match (result.exit_reason) {
        bombadil.fuzzer.FuzzExitReason.ExitOnViolation => `Fuzzing finished${findings}!`,
        bombadil.fuzzer.FuzzExitReason.TimeLimit => `Fuzzing finished after time limit${findings}!`,
        bombadil.fuzzer.FuzzExitReason.Interrupted =>
            `Fuzzing was interrupted by SIGINT${findings}!`,
        bombadil.fuzzer.FuzzExitReason.WorkersPanicked =>
            `Fuzzing stopped as all workers panicked${findings}!`,
        bombadil.fuzzer.FuzzExitReason.WorkersFailedSetup =>
            `Fuzzing stopped as all workers failed to initialize${findings}!`,
    };
    let is_bad = run_ids.length() > 0
        || result.setup_errors.length() > 0
        || result.worker_panics.length() > 0
        || errored_count > 0;
    let heading = bombadil.styled.red(bombadil.styled.bold(text)).when(is_bad);
    `\n${heading}\n`
}

function _render_run_errors(
    result: bombadil.fuzzer.FuzzResult,
    errored_count: int,
    output_path: string,
    min_run_id: bombadil.driver.RunId,
) -> string throws never {
    let parts: string[] = [];
    if (errored_count == 1) {
        parts.push("\n1 run errored:\n\n");
    } else {
        parts.push(`\n${errored_count} runs errored:\n\n`);
    }

    let error_keys: string[] = result.run_errors.keys().collect();
    error_keys.sort_by((a, b) -> { a.cmp(b) });

    let shown = 0;
    for (let err_msg in error_keys) {
        if (shown >= ERRORS_SHOWN_MAX) {
            break;
        }
        let ids = result.run_errors[err_msg];
        parts.push(_format_error_line(err_msg, ids));
        shown += 1;
    }

    if (error_keys.length() > ERRORS_SHOWN_MAX) {
        parts.push(
            `  and ${error_keys.length() - ERRORS_SHOWN_MAX} other errors\n`,
        );
    }
    // Inspect doesn't show the error, but it's the last entry of the trace.
    parts.push("\nShow the trace of an errored run using:\n");
    parts.push(_format_command(output_path, "bombadil trace", min_run_id));
    parts.join("")
}

function _format_error_line(error_msg: string, ids: bombadil.driver.RunId[]) -> string
    throws never
{
    let sorted = [...ids];
    sorted.sort_by((a, b) -> { a.cmp(b) });
    let prefix = if (sorted.length() > 1) {
        "  runs "
    } else {
        "  run "
    };
    let take_count = if (sorted.length() > RUN_IDS_SHOWN_MAX) {
        RUN_IDS_SHOWN_MAX
    } else {
        sorted.length()
    };
    let shown_ids = sorted
        .slice(0, take_count)
        .map((id) -> { `${id}` })
        .join(", ");
    let suffix = if (sorted.length() > RUN_IDS_SHOWN_MAX) {
        ` and ${sorted.length() - RUN_IDS_SHOWN_MAX} more`
    } else {
        ""
    };
    `${prefix}${shown_ids}${suffix}: ${error_msg}\n`
}

function _format_command(
    output_path: string,
    command: string,
    run_id: bombadil.driver.RunId,
) -> string throws never {
    let trace_path = bombadil_trace.numbered_trace_path(output_path, run_id.value);
    let styled_cmd = bombadil.styled.italic(`${command} ${trace_path}`);
    `\n  ${styled_cmd}\n`
}

function _runs_errored_count(result: bombadil.fuzzer.FuzzResult) -> int throws never {
    let total = 0;
    for (let key in result.run_errors.keys()) {
        total += result.run_errors[key].length();
    }
    total
}

function _min_errored_run_id(result: bombadil.fuzzer.FuzzResult) -> bombadil.driver.RunId?
    throws never
{
    let min_id: bombadil.driver.RunId? = null;
    for (let key in result.run_errors.keys()) {
        for (let id in result.run_errors[key]) {
            if let current: bombadil.driver.RunId = min_id {
                if (id < current) {
                    min_id = id;
                }
            } else {
                min_id = id;
            }
        }
    }
    min_id
}

// ============================================================================
// Tests (port of lib/bombadil-cli/src/fuzz_report.rs)
// ============================================================================

function _add_unique_run_id(
    table: map<string, bombadil.driver.RunId[]>,
    key: string,
    id: bombadil.driver.RunId,
) -> void throws never {
    let list = table.get(key) ?? [];
    if (!list.some((existing) -> { existing == id })) {
        list.push(id);
        list.sort_by((a, b) -> { a.cmp(b) });
    }
    table.set(key, list);
}

function _results_gen() -> hegel_test.Generator<bombadil.fuzzer.FuzzResult> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> bombadil.fuzzer.FuzzResult {
        let runs_count = tc.draw(hegel_test.integers(0, 8));
        let prop_viols: map<string, bombadil.driver.RunId[]> = {};
        if (runs_count > 0) {
            let names = tc.draw(hegel_test.lists(hegel_test.text(max_len = 8), 0, 3));
            for (let name in names) {
                let ids = tc.draw(
                    hegel_test.lists(hegel_test.integers(0, runs_count - 1), 1, 4),
                );
                for (let raw_id in ids) {
                    _add_unique_run_id(prop_viols, name, bombadil.driver.RunId.new(raw_id));
                }
            }
        }
        let run_errors: map<string, bombadil.driver.RunId[]> = {};
        if (runs_count > 0) {
            let errs = tc.draw(hegel_test.lists(hegel_test.text(max_len = 8), 0, 3));
            for (let err in errs) {
                let raw_id = tc.draw(hegel_test.integers(0, runs_count - 1));
                _add_unique_run_id(run_errors, err, bombadil.driver.RunId.new(raw_id));
            }
        }
        let exit_reason = tc.draw_silent(hegel_test.sampled_from([
            bombadil.fuzzer.FuzzExitReason.TimeLimit,
            bombadil.fuzzer.FuzzExitReason.Interrupted,
            bombadil.fuzzer.FuzzExitReason.ExitOnViolation,
            bombadil.fuzzer.FuzzExitReason.WorkersPanicked,
            bombadil.fuzzer.FuzzExitReason.WorkersFailedSetup,
        ]));
        let setup_errors = tc.draw(hegel_test.lists(hegel_test.text(max_len = 8), 0, 2));
        let worker_panics = tc.draw(hegel_test.lists(hegel_test.text(max_len = 8), 0, 2));
        bombadil.fuzzer.FuzzResult {
            exit_reason: exit_reason,
            runs_count: runs_count,
            property_violation_run_ids: prop_viols,
            run_errors: run_errors,
            setup_errors: setup_errors,
            worker_panics: worker_panics,
        }
    })
}

function _extract_commands(rendered: string, prefix: string) -> string[] throws never {
    let parts = rendered.split(prefix);
    if (parts.length() <= 1) {
        return [];
    }
    let out: string[] = [];
    let i = 1;
    while (i < parts.length()) {
        let rest = parts[i];
        let seg = rest.split(".bin").at(0) ?? "";
        out.push(seg);
        i += 1;
    }
    out
}

testset "fuzz_report" {
    test "trace_command_names_an_errored_run" {
        hegel_test.hegel(
            (tc) -> {
                let result = tc.draw(_results_gen());
                let rendered = render(result, "out/run.bin", "inspect");
                for (let err in result.run_errors.keys()) {
                    assert.is_true(rendered.includes(err));
                }
                let commands = _extract_commands(rendered, "bombadil trace out/run-");
                if (result.run_errors.length() == 0) {
                    assert.equal(commands.length(), 0);
                    return;
                }
                assert.equal(commands.length(), 1);
                let run_num = int.parse(commands[0]) catch (_) {
                    baml.errors.ParseError => baml.sys.panic(`bad run id: ${commands[0]}`),
                };
                let run_id = bombadil.driver.RunId.new(run_num);
                let found = result.run_errors.keys().collect().some((k) -> {
                    result.run_errors[k].some((id) -> { id == run_id })
                });
                assert.is_true(found);
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "inspect_command_names_a_violating_run" {
        hegel_test.hegel(
            (tc) -> {
                let result = tc.draw(_results_gen());
                let rendered = render(result, "out/run.bin", "inspect");
                let commands = _extract_commands(rendered, "inspect out/run-");
                for (let panic_msg in result.worker_panics) {
                    assert.is_true(rendered.includes(panic_msg));
                }
                for (let setup_err in result.setup_errors) {
                    assert.is_true(rendered.includes(setup_err));
                }

                let run_ids = result.violation_run_ids();
                if (run_ids.length() == 0) {
                    assert.equal(commands.length(), 0);
                    assert.is_true(rendered.includes("no violations"));
                    return;
                }
                assert.equal(commands.length(), 1);
                let run_num = int.parse(commands[0]) catch (_) {
                    baml.errors.ParseError => baml.sys.panic(`bad run id: ${commands[0]}`),
                };
                let run_id = bombadil.driver.RunId.new(run_num);
                assert.is_true(run_ids.some((id) -> { id == run_id }));
                assert.equal(
                    rendered.includes("replacing the run ID"),
                    run_ids.length() > 1,
                );
                assert.is_true(
                    rendered.includes(`violations in ${run_ids.length()} of ${result.runs_count}`),
                );
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "exit_code_matches_rust_semantics" {
        let clean = bombadil.fuzzer.FuzzResult {
            exit_reason: bombadil.fuzzer.FuzzExitReason.TimeLimit,
            runs_count: 3,
            property_violation_run_ids: {},
            run_errors: {},
            setup_errors: [],
            worker_panics: [],
        };
        assert.equal(exit_code(clean), 0);

        let violated = bombadil.fuzzer.FuzzResult {
            exit_reason: bombadil.fuzzer.FuzzExitReason.ExitOnViolation,
            runs_count: 3,
            property_violation_run_ids: { "p": [bombadil.driver.RunId.new(1)] },
            run_errors: { "err": [bombadil.driver.RunId.new(0)] },
            setup_errors: [],
            worker_panics: ["boom"],
        };
        assert.equal(exit_code(violated), 2);

        let panicked = bombadil.fuzzer.FuzzResult {
            exit_reason: bombadil.fuzzer.FuzzExitReason.WorkersPanicked,
            runs_count: 1,
            property_violation_run_ids: {},
            run_errors: {},
            setup_errors: [],
            worker_panics: ["boom"],
        };
        let panic_err = {
            exit_code(panicked);
            ""
        } catch (e) {
            let fe: FuzzExitError => fe.to_string(),
        };
        assert.equal(panic_err, "1 fuzz worker(s) panicked");

        let setup_failed = bombadil.fuzzer.FuzzResult {
            exit_reason: bombadil.fuzzer.FuzzExitReason.WorkersFailedSetup,
            runs_count: 0,
            property_violation_run_ids: {},
            run_errors: {},
            setup_errors: ["driver exited"],
            worker_panics: [],
        };
        let setup_err = {
            exit_code(setup_failed);
            ""
        } catch (e) {
            let fe: FuzzExitError => fe.to_string(),
        };
        assert.equal(setup_err, "1 fuzz worker(s) failed to initialize");

        let errored = bombadil.fuzzer.FuzzResult {
            exit_reason: bombadil.fuzzer.FuzzExitReason.TimeLimit,
            runs_count: 2,
            property_violation_run_ids: {},
            run_errors: {
                "failed": [bombadil.driver.RunId.new(0), bombadil.driver.RunId.new(1)],
            },
            setup_errors: [],
            worker_panics: [],
        };
        let run_err = {
            exit_code(errored);
            ""
        } catch (e) {
            let fe: FuzzExitError => fe.to_string(),
        };
        assert.equal(run_err, "2 fuzz run(s) errored")
    }
}
