// `bombadil terminal`: test, shrink, fuzz for terminal UIs.
// Port of `lib/bombadil-cli/src/terminal.rs`.

const DEFAULT_COLUMNS: int = 100;
const DEFAULT_ROWS: int = 40;
const DEFAULT_SCROLLBACK_LINES_MAX: int = 100;
const DEFAULT_QUIESCENCE_TIMEOUT_MS: int = 5;

const TEST_EXAMPLES: string = "Examples:\n  # Test a program using the default specification\n  bombadil terminal test my-tui --arg value\n\n  # Use a custom specification and stop after one minute\n  bombadil terminal test --specification tui.spec.ts --time-limit 1m my-tui\n\n  # Reproduce a previous test run (best-effort, fails on divergence)\n  bombadil terminal test --reproduce my-test my-tui --arg value\n";

const SHRINK_EXAMPLES: string = "Examples:\n  # Shrink the trace in `my-test`, which violates a single property\n  bombadil terminal shrink --trace my-test my-tui --arg value\n\n  # Shrink for a specific property, running four programs in parallel\n  bombadil terminal shrink --trace my-test --property noCrash --parallelism 4 --specification tui.spec.ts my-tui\n";

class TerminalCliError {
    message: string,

    function new(message: string) -> TerminalCliError throws never {
        TerminalCliError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

class ProgramArgs {
    specification_file: string?,
    columns: int,
    rows: int,
    scrollback_lines_max: int,
    quiescence_timeout_ms: int,
    command: string[],

    function split_command(self) -> (string, string[]) throws TerminalCliError {
        if (self.command.length() == 0) {
            throw TerminalCliError.new("expected `<program> [args...]` after `--`");
        }
        let program = self.command[0];
        let arguments = self.command.slice(1, self.command.length());
        (program, arguments)
    }

    function to_program_options(self) -> bombadil_terminal.driver.TerminalProgramOptions
        throws TerminalCliError
    {
        let (let program, let arguments) = self.split_command();
        bombadil_terminal.driver.TerminalProgramOptions {
            size: bombadil_schema.terminal.TerminalSize {
                columns: self.columns,
                rows: self.rows,
            },
            scrollback_lines_max: self.scrollback_lines_max,
            quiescence_timeout: baml.time.Duration.from_milliseconds(self.quiescence_timeout_ms),
            program: program,
            arguments: arguments,
        }
    }
}

// ---------------------------------------------------------------------------
// Clap CLI definition
// ---------------------------------------------------------------------------

function _program_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("specification_file")
            .long("specification")
            .help(
                "Path to a TypeScript specification file (uses the `@antithesishq/bombadil/terminal` API). Unless specified, Bombadil will use the default specification for terminal UIs.",
            ),
        clap.Arg.new("columns")
            .long("columns")
            .default_value(`${DEFAULT_COLUMNS}`)
            .value_parser(clap.ValueParsers.u16_parser())
            .help("Terminal columns at startup"),
        clap.Arg.new("rows")
            .long("rows")
            .default_value(`${DEFAULT_ROWS}`)
            .value_parser(clap.ValueParsers.u16_parser())
            .help("Terminal rows at startup"),
        clap.Arg.new("scrollback_lines_max")
            .long("scrollback-lines-max")
            .default_value(`${DEFAULT_SCROLLBACK_LINES_MAX}`)
            .value_parser(clap.ValueParsers.u16_parser())
            .help("Maximum line count to keep in scrollback buffer"),
        clap.Arg.new("quiescence_timeout_ms")
            .long("quiescence-timeout-ms")
            .default_value(`${DEFAULT_QUIESCENCE_TIMEOUT_MS}`)
            .value_parser(clap.ValueParsers.non_negative_int())
            .help(
                "How long to wait (in milliseconds) for the program to stop emitting output before extracting the next state. Lower values increase throughput but risk sampling mid-render; higher values give the program more time to finish drawing.",
            ),
        clap.Arg.new("command")
            .trailing_var_arg(true)
            .num_args(clap.ValueRange.at_least(0))
            .help(
                "The command to run as the system under test. Everything after `--` is forwarded as program + arguments.",
            ),
    ]
}

/// Builds the `bombadil terminal` clap subcommand tree.
function terminal_command() -> clap.Command throws never {
    let test_cmd = clap.Command.new("test")
        .about(
            "(EXPERIMENTAL) Test the given program against a TypeScript specification",
        )
        .after_help(TEST_EXAMPLES)
        .args([
            clap.Arg.new("specification_file")
                .long("specification")
                .help(
                    "Path to a TypeScript specification file (uses the `@antithesishq/bombadil/terminal` API). Unless specified, Bombadil will use the default specification for terminal UIs.",
                ),
            clap.Arg.new("exit_on_violation")
                .long("exit-on-violation")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Whether to exit the test when first failing property is found (useful in development and CI)",
                ),
            clap.Arg.new("time_limit")
                .long("time-limit")
                .value_parser(root.duration.duration_value_parser())
                .help(
                    "Maximum time to run the test. Accepts a number with a unit suffix: s (seconds), m (minutes), h (hours), or d (days).",
                ),
            clap.Arg.new("columns")
                .long("columns")
                .default_value(`${DEFAULT_COLUMNS}`)
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Terminal columns at startup"),
            clap.Arg.new("rows")
                .long("rows")
                .default_value(`${DEFAULT_ROWS}`)
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Terminal rows at startup"),
            clap.Arg.new("scrollback_lines_max")
                .long("scrollback-lines-max")
                .default_value(`${DEFAULT_SCROLLBACK_LINES_MAX}`)
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Maximum line count to keep in scrollback buffer"),
            clap.Arg.new("quiescence_timeout_ms")
                .long("quiescence-timeout-ms")
                .default_value(`${DEFAULT_QUIESCENCE_TIMEOUT_MS}`)
                .value_parser(clap.ValueParsers.non_negative_int())
                .help(
                    "How long to wait (in milliseconds) for the program to stop emitting output before extracting the next state. Lower values increase throughput but risk sampling mid-render; higher values give the program more time to finish drawing.",
                ),
            clap.Arg.new("output_path").long("output-path").help(
                "Trace FILE to write (any filename). Defaults to a unique file in system temp. Parent directories must already exist.",
            ),
            clap.Arg.new("output_path_overwrite")
                .long("output-path-overwrite")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Overwrite any existing trace at `--output-path`. Without this flag, Bombadil refuses to replace an existing file.",
                ),
            clap.Arg.new("reproduce")
                .long("reproduce")
                .value_name("TRACE_FILE")
                .help(
                    "Reproduce a previous test run from a trace file, not a directory. Replays the recorded actions in order instead of generating new ones.",
                ),
            root.action_templates.action_templates_arg(),
            clap.Arg.new("command")
                .trailing_var_arg(true)
                .num_args(clap.ValueRange.at_least(0))
                .help(
                    "The command to run as the system under test. Everything after `--` is forwarded as program + arguments.",
                ),
        ]);

    let shrink_cmd = clap.Command.new("shrink")
        .about(
            "(EXPERIMENTAL) Shrink a trace with a property violation into a smaller one that still violates it (best-effort, as with reproduce)",
        )
        .after_help(SHRINK_EXAMPLES)
        .args(root.shrink.shrink_args())
        .args(_program_args());

    let fuzz_cmd = clap.Command.new("fuzz")
        .about(
            "(EXPERIMENTAL) Fuzz (running many short test runs) the given program against a TypeScript specification",
        )
        .args([
            clap.Arg.new("specification_file")
                .long("specification")
                .help(
                    "Path to a TypeScript specification file (uses the `@antithesishq/bombadil/terminal` API). Unless specified, Bombadil will use the default specification for terminal UIs.",
                ),
            clap.Arg.new("exit_on_violation")
                .long("exit-on-violation")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Whether to exit the test when first failing property is found (useful in development and CI)",
                ),
            clap.Arg.new("time_limit_run")
                .long("time-limit-run")
                .default_value("10s")
                .value_parser(root.duration.duration_value_parser())
                .help(
                    "Maximum time to run an individual test run. Accepts a number with a unit suffix: s (seconds), m (minutes), h (hours), or d (days).",
                ),
            clap.Arg.new("time_limit_fuzz")
                .long("time-limit-fuzz")
                .default_value("5m")
                .value_parser(root.duration.duration_value_parser())
                .help(
                    "Maximum time to run the full fuzzing campaign. Accepts a number with a unit suffix: s (seconds), m (minutes), h (hours), or d (days).",
                ),
            clap.Arg.new("swarm")
                .long("swarm")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Whether to apply swarm testing to actions. Otherwise all actions are enabled.",
                ),
            clap.Arg.new("parallelism")
                .long("parallelism")
                .default_value("1")
                .value_parser(clap.ValueParsers.non_zero_usize())
                .help("Number of test runs to execute in parallel."),
            clap.Arg.new("weights")
                .long("weights")
                .value_name("WEIGHTS_FILE")
                .help(
                    "Learned action weights (JSON) to pick actions by in the states they cover. Other states use spec weights.",
                ),
            clap.Arg.new("columns")
                .long("columns")
                .default_value(`${DEFAULT_COLUMNS}`)
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Terminal columns at startup"),
            clap.Arg.new("rows")
                .long("rows")
                .default_value(`${DEFAULT_ROWS}`)
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Terminal rows at startup"),
            clap.Arg.new("scrollback_lines_max")
                .long("scrollback-lines-max")
                .default_value(`${DEFAULT_SCROLLBACK_LINES_MAX}`)
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Maximum line count to keep in scrollback buffer"),
            clap.Arg.new("quiescence_timeout_ms")
                .long("quiescence-timeout-ms")
                .default_value(`${DEFAULT_QUIESCENCE_TIMEOUT_MS}`)
                .value_parser(clap.ValueParsers.non_negative_int())
                .help(
                    "How long to wait (in milliseconds) for the program to stop emitting output before extracting the next state. Lower values increase throughput but risk sampling mid-render; higher values give the program more time to finish drawing.",
                ),
            root.action_templates.action_templates_arg(),
            clap.Arg.new("command")
                .trailing_var_arg(true)
                .num_args(clap.ValueRange.at_least(0))
                .help(
                    "The command to run as the system under test. Everything after `--` is forwarded as program + arguments.",
                ),
            clap.Arg.new("output_path").long("output-path").help(
                "Trace file base: run.bin writes sibling files run-0.bin, run-1.bin, etc. Defaults to a unique base in system temp.",
            ),
            clap.Arg.new("output_path_overwrite")
                .long("output-path-overwrite")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Overwrite any existing trace at `--output-path`. Without this flag, Bombadil refuses to replace an existing numbered file.",
                ),
        ]);

    clap.Command.new("terminal")
        .about("(EXPERIMENTAL) Property-based testing for terminal UIs")
        .subcommand_required(true)
        .subcommand(test_cmd)
        .subcommand(shrink_cmd)
        .subcommand(fuzz_cmd)
}

function program_args_from_matches(matches: clap.ArgMatches) -> ProgramArgs throws never {
    ProgramArgs {
        specification_file: matches.get_one("specification_file"),
        columns: _parse_int_opt(matches.get_one("columns"), DEFAULT_COLUMNS),
        rows: _parse_int_opt(matches.get_one("rows"), DEFAULT_ROWS),
        scrollback_lines_max: _parse_int_opt(
            matches.get_one("scrollback_lines_max"),
            DEFAULT_SCROLLBACK_LINES_MAX,
        ),
        quiescence_timeout_ms: _parse_int_opt(
            matches.get_one("quiescence_timeout_ms"),
            DEFAULT_QUIESCENCE_TIMEOUT_MS,
        ),
        command: matches.get_many("command"),
    }
}

function _parse_int_opt(raw: string?, fallback: int) -> int throws never {
    let s = raw ?? return fallback;
    int.parse(s) catch (_) {
        baml.errors.ParseError => fallback,
    }
}

/// Bundles a user-provided specification, or the defaults provided by Bombadil.
function bundle_specification(specification_file: string?) -> string throws TerminalCliError {
    let specification = load_specification(specification_file);
    bombadil.specification.bundler.bundle(".", specification.module_specifier) catch (e) {
        let se: bombadil.specification.result.SpecificationError =>
            throw TerminalCliError.new(`bundle failed: ${se.to_string()}`),
    }
}

/// Loads a user-provided specification, or uses the default terminal specification.
function load_specification(
    specification_file: string?,
) -> bombadil.specification.verifier.Specification throws never {
    if let path: string = specification_file {
        let specifier = if (!path.starts_with("/") && !path.starts_with(".")) {
            `./${path}`
        } else {
            path
        };
        return bombadil.specification.verifier.Specification {
            module_specifier: specifier,
        };
    }
    bombadil.specification.verifier.Specification {
        module_specifier: "@antithesishq/bombadil/terminal/defaults",
    }
}

function load_reproduce_actions(
    path: string,
) -> bombadil.model.Recorded<bombadil_terminal.state.TerminalAction>[] throws TerminalCliError {
    let loaded = bombadil_terminal.trace.load_trace_actions(path) catch (e) {
        let te: bombadil_terminal.trace.TerminalTraceError =>
            throw TerminalCliError.new(te.to_string()),
    };
    loaded.actions.map((rec) -> {
        bombadil.model.Recorded {
            action: bombadil_terminal.state.TerminalAction.from_schema(rec.action),
            template: rec.template,
        }
    })
}

// ---------------------------------------------------------------------------
// Subcommand execution (returns process exit code: 0, 1, or 2)
// ---------------------------------------------------------------------------

/// Runs `bombadil terminal <subcommand>` from parsed clap matches.
/// Returns exit code `0` (success), `1` (error), or `2` (property violation).
function run_matches(matches: clap.ArgMatches) -> int throws never {
    let sub = matches.subcommand() ?? {
        baml.io.eprintln("terminal failed: missing subcommand");
        return 1;
    };
    match (sub.name) {
        "test" => _run_test(sub.matches) catch (e) {
            let te: TerminalCliError => {
                baml.io.eprintln(`\n\nterminal test failed: ${te.to_string()}`);
                1
            },
        },
        "fuzz" => _run_fuzz(sub.matches) catch (e) {
            let te: TerminalCliError => {
                baml.io.eprintln(`\n\nterminal fuzz failed: ${te.to_string()}`);
                1
            },
        },
        "shrink" => _run_shrink(sub.matches) catch (e) {
            let te: TerminalCliError => {
                baml.io.eprintln(`\n\nterminal shrink failed: ${te.to_string()}`);
                1
            },
        },
        _ => {
            baml.io.eprintln(`terminal failed: unknown subcommand '${sub.name}'`);
            1
        },
    }
}

function _run_test(matches: clap.ArgMatches) -> int throws TerminalCliError {
    let program = program_args_from_matches(matches);
    let program_options = program.to_program_options();
    let exit_on_violation = matches.get_flag("exit_on_violation");
    let time_limit: baml.time.Duration? = if let tl: string = matches.get_one("time_limit") {
        root.duration.parse_duration(tl) catch (e) {
            let de: root.duration.DurationParseError => throw TerminalCliError.new(de.to_string()),
        }
    } else {
        null
    };
    let output_path = root.output_path.resolve_output_path(
        matches.get_one("output_path"),
    ) catch (e) {
        let oe: root.output_path.OutputPathError => throw TerminalCliError.new(oe.to_string()),
    };
    let output_path_overwrite = matches.get_flag("output_path_overwrite");
    let action_templates = root.action_templates.ActionTemplates.create(root.action_templates
        .options_from_matches(matches)) catch (e) {
        let ae: root.action_templates.ActionTemplatesError =>
            throw TerminalCliError.new(ae.to_string()),
    };
    let mode: bombadil_terminal.TerminalTestMode = if let rpath: string = matches
        .get_one("reproduce")
    {
        bombadil_terminal.TerminalTestModeReproduce {
            actions: load_reproduce_actions(rpath),
        }
    } else {
        bombadil_terminal.TerminalTestModeRandomWalk {}
    };
    let specification_bundle = bundle_specification(program.specification_file);
    let driver = bombadil_terminal.driver.TerminalDriver {
        specification_bundle: specification_bundle,
        program_options: program_options,
    };

    let test_start = baml.time.Instant.now();
    let deadline: baml.time.Instant? = if let d: baml.time.Duration = time_limit {
        test_start + d
    } else {
        null
    };
    let strategy = bombadil_terminal.TerminalStrategy {
        rng: root.browser.AntithesisRng {},
        mode: mode,
        test_start: bombadil_schema.Time.from_system_time(test_start),
        violations_count: 0,
        exit_on_violation: exit_on_violation,
        deadline: deadline,
        states_seen: 0,
        quiet: false,
    };
    let verifier = bombadil.specification.verifier
        .new_verifier<bombadil_terminal.state.TerminalActionTemplate>(
            driver.specification_bundle,
        ) catch (e) {
            let se: bombadil.specification.result.SpecificationError =>
                throw TerminalCliError.new(se.to_string()),
        };
    let session = driver.new_session(bombadil.driver.RunId.default()) catch (e) {
        let de: bombadil.driver.DriverError => throw TerminalCliError.new(de.to_string()),
    };
    let trace_writer = bombadil_terminal.trace.TerminalTraceWriter.initialize(
        output_path,
        output_path_overwrite,
    ) catch (e) {
        let te: bombadil_terminal.trace.TerminalTraceError =>
            throw TerminalCliError.new(te.to_string()),
    };
    let templates_reg: bombadil.model.TemplateRegistry? =
        if let at: root.action_templates.ActionTemplates = action_templates {
            at.registry()
        } else {
            null
        };

    let exit_reason: bombadil_terminal.ExitReason? = null;
    let run_err: string? = null;
    {
        exit_reason = bombadil.runner
            .run<
                bombadil_terminal.state.TerminalAction,
                bombadil_terminal.state.TerminalActionTemplate,
                bombadil_terminal.state.TerminalState,
                bombadil_terminal.driver.TerminalSession,
                bombadil_terminal.TerminalStrategy,
                bombadil_terminal.trace.TerminalTraceWriter,
            >(
                session,
                strategy,
                verifier,
                trace_writer,
                templates_reg,
                null,
                bombadil.driver.AtomicBool.new(false),
            );
    } catch (e) {
        let de: bombadil.driver.DriverError => {
            run_err = de.to_string();
        },
    };
    let tmpl_err = _finish_templates(action_templates);
    let final_err = _combine_errors(run_err, tmpl_err);
    if let err_msg: string = final_err {
        throw TerminalCliError.new(err_msg);
    }
    let reason = exit_reason ?? throw TerminalCliError.new("terminal test returned no exit reason");
    _print_exit_reason(reason);
    let elapsed_ms = test_start.elapsed().to_milliseconds();
    baml.io.println(
        `Throughput (state samples/sec): ${_format_throughput(strategy.states_seen, elapsed_ms)}`,
    );
    baml.io.println(`Output written to: ${output_path}`);

    if (strategy.violations_count > 0) {
        2
    } else {
        0
    }
}

function _print_exit_reason(reason: bombadil_terminal.ExitReason) -> void throws never {
    baml.io.println("");
    match (reason.kind) {
        bombadil_terminal.ExitReasonExitOnViolation => baml.io.println("Exited due to violation"),
        bombadil_terminal.ExitReasonTimeLimit => baml.io.println("Exited after time limit hit"),
        bombadil_terminal.ExitReasonStalled => baml.io.println("Exited after the terminal stalled"),
        bombadil_terminal.ExitReasonInterrupted => baml.io.println("Exited after SIGINT"),
        let term: bombadil_terminal.ExitReasonTerminated => match (term.status.signal) {
            null => baml.io.println(
                `Exited as process terminated with exit code ${term.status.code}`,
            ),
            let sig: string => baml.io.println(
                `Exited as process terminated with exit code ${term.status.code} after signal ${sig}`,
            ),
        },
        bombadil_terminal.ExitReasonReproduced =>
            baml.io.println("Exited after reproduction finished"),
        bombadil_terminal.ExitReasonAllDefinite =>
            baml.io.println("Exited as all properties are definite"),
    }
}

function _format_throughput(states_seen: int, elapsed_ms: bigint) -> string throws never {
    if (elapsed_ms <= 0n) {
        return "0.0";
    }
    let states = bigint.parse(`${states_seen}`) catch (_) {
        baml.errors.ParseError => 0n,
    };
    let tenths = (states * 10000n + elapsed_ms / 2n) / elapsed_ms;
    let whole = tenths / 10n;
    let frac = tenths % 10n;
    `${whole}.${frac}`
}

function _run_fuzz(matches: clap.ArgMatches) -> int throws TerminalCliError {
    if (bombadil.antithesis.is_in_guest()) {
        throw TerminalCliError.new(
            "bombadil fuzzing mode is not available in antithesis; use `test` or `test-external`",
        );
    }
    let program = program_args_from_matches(matches);
    let program_options = program.to_program_options();
    let exit_on_violation = matches.get_flag("exit_on_violation");
    let time_limit_run = root.duration
        .parse_duration(matches.get_one("time_limit_run") ?? "10s") catch (e) {
            let de: root.duration.DurationParseError => throw TerminalCliError.new(de.to_string()),
        };
    let time_limit_fuzz = root.duration
        .parse_duration(matches.get_one("time_limit_fuzz") ?? "5m") catch (e) {
            let de: root.duration.DurationParseError => throw TerminalCliError.new(de.to_string()),
        };
    let swarm = matches.get_flag("swarm");
    let parallelism = _parse_int_opt(matches.get_one("parallelism"), 1);
    let weights: bombadil.model.Weights<
        bombadil_terminal.state.TerminalAction,
        bombadil_terminal.state.TerminalActionTemplate,
    >? = if let wpath: string = matches.get_one("weights") {
        bombadil.model.Weights.load<
            bombadil_terminal.state.TerminalAction,
            bombadil_terminal.state.TerminalActionTemplate,
        >(wpath) catch (e) {
            let me: bombadil.model.ModelError => throw TerminalCliError.new(me.to_string()),
        }
    } else {
        null
    };
    let specification_bundle = bundle_specification(program.specification_file);
    let output_path = root.output_path.resolve_output_path(
        matches.get_one("output_path"),
    ) catch (e) {
        let oe: root.output_path.OutputPathError => throw TerminalCliError.new(oe.to_string()),
    };
    let output_path_overwrite = matches.get_flag("output_path_overwrite");
    let action_templates = root.action_templates.ActionTemplates.create(root.action_templates
        .options_from_matches(matches)) catch (e) {
        let ae: root.action_templates.ActionTemplatesError =>
            throw TerminalCliError.new(ae.to_string()),
    };
    let output_writer = bombadil_terminal.trace.TerminalOutputWriter {
        root_path: output_path,
        overwrite: output_path_overwrite,
    };
    let driver = bombadil_terminal.driver.TerminalDriver {
        specification_bundle: specification_bundle,
        program_options: program_options,
    };
    let templates_reg: bombadil.model.TemplateRegistry? =
        if let at: root.action_templates.ActionTemplates = action_templates {
            at.registry()
        } else {
            null
        };

    let fuzz_result: bombadil.fuzzer.FuzzResult? = null;
    let run_err: string? = null;
    {
        fuzz_result = bombadil.fuzzer
            .fuzz<
                bombadil_terminal.state.TerminalAction,
                bombadil_terminal.state.TerminalActionTemplate,
                bombadil_terminal.state.TerminalState,
                bombadil_terminal.driver.TerminalSession,
                bombadil_terminal.driver.TerminalDriver,
                bombadil_terminal.trace.TerminalOutputWriter,
                bombadil_terminal.TerminalStrategy,
            >(bombadil.fuzzer.FuzzOptions {
                rng: root.browser.AntithesisRng {},
                driver: driver,
                specification_bundle: driver.specification_bundle,
                strategy: () -> bombadil_terminal.TerminalStrategy throws never {
                    bombadil_terminal.TerminalStrategy {
                        rng: root.browser.AntithesisRng {},
                        mode: bombadil_terminal.TerminalTestModeRandomWalk {},
                        test_start: null,
                        violations_count: 0,
                        exit_on_violation: false,
                        deadline: null,
                        states_seen: 0,
                        quiet: true,
                    }
                },
                weights: weights,
                interrupted: bombadil.driver.AtomicBool.new(false),
                time_limit_fuzz: time_limit_fuzz,
                time_limit_run: time_limit_run,
                swarm: swarm,
                parallelism: parallelism,
                exit_on_violation: exit_on_violation,
                output_writer: output_writer,
                templates: templates_reg,
            });
    } catch (e) {
        let de: bombadil.driver.DriverError => {
            run_err = de.to_string();
        },
    };
    let tmpl_err = _finish_templates(action_templates);
    let final_err = _combine_errors(run_err, tmpl_err);
    if let err_msg: string = final_err {
        throw TerminalCliError.new(err_msg);
    }
    let result = fuzz_result ?? throw TerminalCliError.new("terminal fuzz returned no result");
    baml.io.print(
        root.fuzz_report.render(result, output_path, "bombadil trace"),
    );
    root.fuzz_report.exit_code(result) catch (e) {
        let fe: root.fuzz_report.FuzzExitError => throw TerminalCliError.new(fe.to_string()),
    }
}

function _run_shrink(matches: clap.ArgMatches) -> int throws TerminalCliError {
    let program = program_args_from_matches(matches);
    let program_options = program.to_program_options();
    let shrink_opts = root.shrink.options_from_matches(matches) catch (e) {
        let se: root.shrink.ShrinkCliError => throw TerminalCliError.new(se.to_string()),
    };
    let options = shrink_opts.resolve<bombadil_schema.terminal.TerminalAction>(
        (p: string) -> bombadil.shrink.TraceActions<bombadil_schema.terminal.TerminalAction>
            throws root.shrink.ShrinkCliError
        {
            bombadil_terminal.trace.load_trace_actions(p) catch (e) {
                let te: bombadil_terminal.trace.TerminalTraceError =>
                    throw root.shrink.ShrinkCliError.new(te.to_string()),
            }
        },
    ) catch (e) {
        let se: root.shrink.ShrinkCliError => throw TerminalCliError.new(se.to_string()),
    };
    let specification_bundle = bundle_specification(program.specification_file);
    let driver = bombadil_terminal.driver.TerminalDriver {
        specification_bundle: specification_bundle,
        program_options: program_options,
    };
    let internal_actions: bombadil.model.Recorded<bombadil_terminal.state.TerminalAction>[] = options.trace.actions
        .map((rec) -> {
            bombadil.model.Recorded {
                action: bombadil_terminal.state.TerminalAction.from_schema(rec.action),
                template: rec.template,
            }
        });
    let internal_trace = bombadil.shrink.TraceActions {
        actions: internal_actions,
        violations_earliest: options.trace.violations_earliest,
    };
    let result = bombadil.shrink
        .shrink<
            bombadil_terminal.state.TerminalAction,
            bombadil_terminal.state.TerminalActionTemplate,
            bombadil_terminal.state.TerminalState,
            bombadil_terminal.driver.TerminalSession,
            bombadil_terminal.driver.TerminalDriver,
            bombadil_terminal.TerminalStrategy,
            bombadil_terminal.trace.TerminalTraceWriter,
        >(bombadil.shrink.ShrinkOptions {
            driver: driver,
            specification_bundle: driver.specification_bundle,
            strategy: () -> bombadil_terminal.TerminalStrategy throws never {
                bombadil_terminal.TerminalStrategy {
                    rng: root.browser.AntithesisRng {},
                    mode: bombadil_terminal.TerminalTestModeRandomWalk {},
                    test_start: null,
                    violations_count: 0,
                    exit_on_violation: false,
                    deadline: null,
                    states_seen: 0,
                    quiet: true,
                }
            },
            trace_writer: (p: string) -> bombadil_terminal.trace.TerminalTraceWriter
                throws bombadil.driver.DriverError
            {
                bombadil_terminal.trace.TerminalTraceWriter.initialize(p, false) catch (e) {
                    let te: bombadil_terminal.trace.TerminalTraceError =>
                        throw bombadil.driver.DriverError.new(te.to_string()),
                }
            },
            trace: internal_trace,
            property_name: options.property_name,
            output_path: options.output_path,
            output_path_overwrite: options.output_path_overwrite,
            parallelism: options.parallelism,
            interrupted: options.interrupted,
            time_limit: options.time_limit,
            settings: options.settings,
        }) catch (e) {
            let se: bombadil.shrink.ShrinkError => throw TerminalCliError.new(se.to_string()),
        };
    root.shrink.print_result(result);
    baml.io.println(`Shrunk trace written to: ${options.output_path}\n`);
    0
}

function _finish_templates(templates: root.action_templates.ActionTemplates?) -> string?
    throws never
{
    let at = templates ?? return null;
    at.finish() catch (e) {
        let ae: root.action_templates.ActionTemplatesError => return ae.to_string(),
    };
    null
}

function _combine_errors(primary: string?, secondary: string?) -> string? throws never {
    if let a: string = primary {
        if let b: string = secondary {
            baml.io.eprintln(b);
        }
        return a;
    }
    secondary
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

testset "terminal" {
    test "parses_terminal_test_with_trailing_command_args" {
        let cmd = terminal_command();
        let m = cmd.try_get_matches_from([
            "terminal",
            "test",
            "--specification",
            "tui.spec.ts",
            "--time-limit",
            "1m",
            "--columns",
            "120",
            "--rows",
            "50",
            "my-tui",
            "--arg",
            "value",
        ]);
        let sub = m.subcommand() ?? baml.sys.panic("expected test subcommand");
        assert.equal(sub.name, "test");
        let prog = program_args_from_matches(sub.matches);
        assert.equal(prog.specification_file, "tui.spec.ts");
        assert.equal(prog.columns, 120);
        assert.equal(prog.rows, 50);
        assert.equal(prog.command, ["my-tui", "--arg", "value"]);
        let (let bin, let rest) = prog.split_command();
        assert.equal(bin, "my-tui");
        assert.equal(rest, ["--arg", "value"])
    }

    test "load_specification_prefixes_relative_paths_and_uses_defaults" {
        assert.equal(
            load_specification(null).module_specifier,
            "@antithesishq/bombadil/terminal/defaults",
        );
        assert.equal(
            load_specification("tui.spec.ts").module_specifier,
            "./tui.spec.ts",
        );
        assert.equal(
            load_specification("./tui.spec.ts").module_specifier,
            "./tui.spec.ts",
        );
        assert.equal(
            load_specification("/abs/tui.spec.ts").module_specifier,
            "/abs/tui.spec.ts",
        )
    }

    test "empty_command_fails_with_expected_error" {
        let prog = ProgramArgs {
            specification_file: null,
            columns: DEFAULT_COLUMNS,
            rows: DEFAULT_ROWS,
            scrollback_lines_max: DEFAULT_SCROLLBACK_LINES_MAX,
            quiescence_timeout_ms: DEFAULT_QUIESCENCE_TIMEOUT_MS,
            command: [],
        };
        let err = {
            let _ = prog.split_command();
            ""
        } catch (e) {
            let te: TerminalCliError => te.to_string(),
        };
        assert.equal(err, "expected `<program> [args...]` after `--`")
    }
}
