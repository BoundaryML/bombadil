// `bombadil external`: test, fuzz, shrink for apps with external drivers.
// Port of `lib/bombadil-cli/src/external.rs`.

const EXAMPLES: string = "Examples:\n  # Test an app through its driver, which Bombadil starts as a child process\n  bombadil external test --specification app.spec.ts -- ./my-driver --device emulator-5554\n\n  # Fuzz with four drivers in parallel for ten minutes\n  bombadil external fuzz --specification app.spec.ts --parallelism 4 --time-limit-fuzz 10m -- ./my-driver\n";

/// Error raised by `bombadil external` subcommands.
class ExternalCliError {
    message: string,

    function new(message: string) -> ExternalCliError throws never {
        ExternalCliError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// Captured outcome of running an external subcommand (used by CLI dispatch and tests).
class RunResult {
    exit_code: int,
    stdout: string,
    stderr: string,
}

/// The external driver and the specification to test it against.
class DriverArgs {
    specification_file: string,
    command: string[],

    function to_driver(
        self,
        interrupted: bombadil.driver.AtomicBool,
        limit: baml.time.Duration?,
        output: string,
        input: string?,
        templates: string?,
        path_env: string? = null,
    ) -> (bombadil_rpc.driver.ExternalDriver, string[]) throws ExternalCliError {
        if (self.command.length() == 0) {
            throw ExternalCliError.new("expected `<program> [args...]` after `--`");
        }
        let program = self.command[0];
        let arguments = self.command.slice(1, self.command.length());

        // Prepend "./" to relative paths so the bundler treats them as
        // paths rather than bare specifiers.
        let path = self.specification_file;
        let specifier = if (!path.starts_with("/") && !path.starts_with(".")) {
            `./${path}`
        } else {
            path
        };
        let (let bundle, let bundle_inputs) = bombadil.specification.bundler
            .bundle_with_inputs(".", specifier) catch (e) {
                let se: bombadil.specification.result.SpecificationError =>
                    throw ExternalCliError.new(`bundle failed: ${se.to_string()}`),
            };
        let protected: string[] = [...bundle_inputs];
        if (program.includes("/")) {
            protected.push(program);
        } else {
            // Command searches PATH at spawn time, after templates are opened.
            let sep = if (baml.sys.platform() == "windows") {
                ";"
            } else {
                ":"
            };
            let raw_path = path_env ?? _env_opt("PATH") ?? "/usr/bin:/bin";
            for (let dir in raw_path.split(sep)) {
                let base = if (dir.is_empty()) { "." } else { dir };
                let candidate = baml.path.join([base, program]);
                if (_is_file(candidate)) {
                    protected.push(candidate);
                }
            }
        }
        // Interpreted drivers (`sh driver.sh`) read their script from an
        // argument.
        for (let arg in arguments) {
            if (_is_file(arg)) {
                protected.push(arg);
            }
        }
        if let inp: string = input {
            protected.push(inp);
        }
        if let table: string = templates {
            bombadil_rpc.trace.check_output(table, protected) catch (e) {
                let de: bombadil.driver.DriverError => throw ExternalCliError.new(de.to_string()),
            };
            protected.push(table);
        }
        bombadil_rpc.trace.check_output(output, protected) catch (e) {
            let de: bombadil.driver.DriverError => throw ExternalCliError.new(de.to_string()),
        };

        let deadline: baml.time.Instant? = if let dur: baml.time.Duration = limit {
            baml.time.Instant.now() + dur
        } else {
            null
        };
        let driver = bombadil_rpc.driver.ExternalDriver {
            interrupted: interrupted,
            deadline: deadline,
            specification_bundle: bundle,
            program: program,
            arguments: arguments,
        };
        (driver, protected)
    }
}

// ---------------------------------------------------------------------------
// Clap CLI definition
// ---------------------------------------------------------------------------

function _driver_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("specification_file")
            .long("specification")
            .required(true)
            .help(
                "Path to a TypeScript specification file (uses the `@antithesishq/bombadil/external` API).",
            ),
        clap.Arg.new("command")
            .trailing_var_arg(true)
            .required(true)
            .num_args(clap.ValueRange.at_least(1))
            .help(
                "The driver program to run. Everything after `--` is forwarded as program + arguments. The driver speaks the external driver protocol on its stdin and stdout.",
            ),
    ]
}

/// Builds the `bombadil external` clap subcommand tree.
function external_command() -> clap.Command throws never {
    let test_cmd = clap.Command.new("test")
        .about("(EXPERIMENTAL) Test an app through an external driver")
        .after_help(EXAMPLES)
        .args([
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
            clap.Arg.new("output_path").long("output-path").help(
                "Trace FILE to write (any filename). Defaults to a unique file in system temp. Parent directories must already exist.",
            ),
            clap.Arg.new("output_path_overwrite")
                .long("output-path-overwrite")
                .action(clap.ArgAction.SetTrue)
                .help("Overwrite any existing trace at `--output-path`."),
            clap.Arg.new("reproduce")
                .long("reproduce")
                .value_name("TRACE_FILE")
                .help(
                    "Reproduce a previous test run from a trace FILE (not a directory).",
                ),
            root.action_templates.action_templates_arg(),
        ])
        .args(_driver_args());

    let fuzz_cmd = clap.Command.new("fuzz")
        .about(
            "(EXPERIMENTAL) Fuzz (running many short test runs) an app through an external driver",
        )
        .args([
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
                .help(
                    "Number of test runs to execute in parallel, each with its own driver process.",
                ),
            clap.Arg.new("weights")
                .long("weights")
                .help("Learned action weights (JSON) for states they cover."),
            clap.Arg.new("output_path").long("output-path").help(
                "Trace file base: run.bin writes sibling files run-0.bin, run-1.bin, etc. Defaults to a unique base in system temp.",
            ),
            clap.Arg.new("output_path_overwrite")
                .long("output-path-overwrite")
                .action(clap.ArgAction.SetTrue)
                .help("Overwrite any existing traces at `--output-path`."),
            root.action_templates.action_templates_arg(),
        ])
        .args(_driver_args());

    let shrink_cmd = clap.Command.new("shrink")
        .about(
            "(EXPERIMENTAL) Shrink a trace with a property violation into a smaller one that still violates it",
        )
        .args(root.shrink.shrink_args())
        .args(_driver_args());

    clap.Command.new("external")
        .about(
            "(EXPERIMENTAL) Property-based testing for apps with external drivers, such as SwiftUI, Jetpack Compose or Flutter apps",
        )
        .subcommand_required(true)
        .subcommand(test_cmd)
        .subcommand(fuzz_cmd)
        .subcommand(shrink_cmd)
}

function driver_args_from_matches(matches: clap.ArgMatches) -> DriverArgs throws ExternalCliError {
    let specification_file = matches.get_one_required("specification_file") catch (e) {
        let ia: baml.errors.InvalidArgument => throw ExternalCliError.new(ia.message),
    };
    DriverArgs {
        specification_file: specification_file,
        command: matches.get_many("command"),
    }
}

// ---------------------------------------------------------------------------
// Subcommand execution (returns process exit code: 0, 1, or 2)
// ---------------------------------------------------------------------------

/// Runs `bombadil external <subcommand>` from parsed clap matches.
/// Returns exit code `0` (success), `1` (error/stall), or `2` (property violation).
function run_matches(matches: clap.ArgMatches) -> int throws never {
    let result = run_matches_captured(matches, emit_io = true);
    if (!result.stderr.is_empty()) {
        baml.io.eprintln(`Error: ${result.stderr}`);
    }
    result.exit_code
}

/// Runs `bombadil external <subcommand>` capturing summary stdout/stderr in `RunResult`.
function run_matches_captured(
    matches: clap.ArgMatches,
    path_env: string? = null,
    emit_io: bool = false,
) -> RunResult throws never {
    let sub = matches.subcommand()
        ?? return RunResult {
            exit_code: 1,
            stdout: "",
            stderr: "missing external subcommand",
        };
    match (sub.name) {
        "test" => _run_test(sub.matches, path_env, emit_io) catch (e) {
            let ee: ExternalCliError => RunResult {
                exit_code: 1,
                stdout: "",
                stderr: ee.to_string(),
            },
        },
        "fuzz" => _run_fuzz(sub.matches, path_env, emit_io) catch (e) {
            let ee: ExternalCliError => RunResult {
                exit_code: 1,
                stdout: "",
                stderr: ee.to_string(),
            },
        },
        "shrink" => _run_shrink(sub.matches, path_env, emit_io) catch (e) {
            let ee: ExternalCliError => RunResult {
                exit_code: 1,
                stdout: "",
                stderr: ee.to_string(),
            },
        },
        _ => RunResult {
            exit_code: 1,
            stdout: "",
            stderr: `unknown external subcommand '${sub.name}'`,
        },
    }
}

function _run_test(matches: clap.ArgMatches, path_env: string?, emit_io: bool) -> RunResult
    throws ExternalCliError
{
    let exit_on_violation = matches.get_flag("exit_on_violation");
    let time_limit: baml.time.Duration? = if let tl: string = matches.get_one("time_limit") {
        root.duration.parse_duration(tl) catch (e) {
            let de: root.duration.DurationParseError => throw ExternalCliError.new(de.to_string()),
        }
    } else {
        null
    };
    let output_path = root.output_path.resolve_output_path(
        matches.get_one("output_path"),
    ) catch (e) {
        let oe: root.output_path.OutputPathError => throw ExternalCliError.new(oe.to_string()),
    };
    let output_path_overwrite = matches.get_flag("output_path_overwrite");
    let reproduce = matches.get_one("reproduce");
    let action_templates_opts = root.action_templates.options_from_matches(matches);
    let driver_args = driver_args_from_matches(matches);

    let interrupted = bombadil.driver.AtomicBool.new(false);
    let (let driver, let _protected) = driver_args.to_driver(
        interrupted,
        time_limit,
        output_path,
        reproduce,
        action_templates_opts.action_templates_path,
        path_env = path_env,
    );
    let mode: bombadil_rpc.ExternalTestMode = if let rpath: string = reproduce {
        let loaded = bombadil_rpc.trace.load_trace_actions(rpath) catch (e) {
            let de: bombadil.driver.DriverError => throw ExternalCliError.new(de.to_string()),
        };
        bombadil_rpc.ExternalTestModeReproduce {
            actions: loaded.actions,
        }
    } else {
        bombadil_rpc.ExternalTestModeRandomWalk {}
    };
    let verifier = bombadil.specification.verifier
        .new_verifier<bombadil_rpc.action.ExternalActionTemplate>(
            driver.specification_bundle,
        ) catch (e) {
            let se: bombadil.specification.result.SpecificationError =>
                throw ExternalCliError.new(se.to_string()),
        };
    let action_templates = root.action_templates.ActionTemplates.create(
        action_templates_opts,
    ) catch (e) {
        let ae: root.action_templates.ActionTemplatesError =>
            throw ExternalCliError.new(ae.to_string()),
    };
    let session = driver.new_session(bombadil.driver.RunId.default()) catch (e) {
        let de: bombadil.driver.DriverError => throw ExternalCliError.new(de.to_string()),
    };
    let strategy = bombadil_rpc.ExternalStrategy {
        rng: root.browser.AntithesisRng {},
        mode: mode,
        test_start: null,
        violations_count: 0,
        exit_on_violation: exit_on_violation,
        deadline: driver.deadline,
        quiet: !emit_io,
    };
    let trace_writer = bombadil_rpc.trace.ExternalTraceWriter.initialize(
        output_path,
        output_path_overwrite,
    ) catch (e) {
        let de: bombadil.driver.DriverError => {
            session.terminate() catch (_) {
                bombadil.driver.DriverError => null,
            };
            throw ExternalCliError.new(de.to_string());
        },
    };
    defer {
        trace_writer.close();
    }
    let templates_reg: bombadil.model.TemplateRegistry? =
        if let at: root.action_templates.ActionTemplates = action_templates {
            at.registry()
        } else {
            null
        };

    let run_outcome: root.output_path.Outcome<bombadil_rpc.ExitReason> = {
        let reason = bombadil.runner
            .run<
                bombadil_rpc.action.ExternalAction,
                bombadil_rpc.action.ExternalActionTemplate,
                bombadil_rpc.driver.ExternalState,
                bombadil_rpc.driver.ExternalSession,
                bombadil_rpc.ExternalStrategy,
                bombadil_rpc.trace.ExternalTraceWriter,
            >(
                session,
                strategy,
                verifier,
                trace_writer,
                templates_reg,
                null,
                interrupted,
            );
        root.output_path.OutcomeOk { value: reason }
    } catch (e) {
        let de: bombadil.driver.DriverError => root.output_path.OutcomeErr {
            error: de.to_string(),
        },
    };
    let written_outcome = _finish_templates_outcome(action_templates);
    let exit_reason = root.output_path.or_logged(run_outcome, written_outcome) catch (e) {
        let oe: root.output_path.OutputPathError => throw ExternalCliError.new(oe.to_string()),
    };

    let reason_line = match (exit_reason) {
        bombadil_rpc.ExitReason.ExitOnViolation => "Exited due to violation",
        bombadil_rpc.ExitReason.TimeLimit => "Exited after time limit hit",
        bombadil_rpc.ExitReason.Stalled => "Exited after the driver stalled",
        bombadil_rpc.ExitReason.Interrupted => "Interrupted",
        bombadil_rpc.ExitReason.Reproduced => "Exited after reproduction finished",
        bombadil_rpc.ExitReason.AllDefinite => "Exited as all properties are definite",
    };
    let summary = `\n${reason_line}\nTrace written to: ${output_path}\n`;
    if (emit_io) {
        baml.io.print(summary);
    }

    let code = if (strategy.violations_count > 0) {
        2
    } else if (exit_reason == bombadil_rpc.ExitReason.Stalled) {
        1
    } else {
        0
    };
    RunResult {
        exit_code: code,
        stdout: summary,
        stderr: "",
    }
}

function _run_fuzz(matches: clap.ArgMatches, path_env: string?, emit_io: bool) -> RunResult
    throws ExternalCliError
{
    if (bombadil.antithesis.is_in_guest()) {
        throw ExternalCliError.new(
            "bombadil fuzzing mode is not available in antithesis; use `test`",
        );
    }
    let exit_on_violation = matches.get_flag("exit_on_violation");
    let time_limit_run = root.duration
        .parse_duration(matches.get_one("time_limit_run") ?? "10s") catch (e) {
            let de: root.duration.DurationParseError => throw ExternalCliError.new(de.to_string()),
        };
    let time_limit_fuzz = root.duration
        .parse_duration(matches.get_one("time_limit_fuzz") ?? "5m") catch (e) {
            let de: root.duration.DurationParseError => throw ExternalCliError.new(de.to_string()),
        };
    let swarm = matches.get_flag("swarm");
    let parallelism = _parse_int_opt(matches.get_one("parallelism"), 1);
    let weights_path = matches.get_one("weights");
    let output_path = root.output_path.resolve_output_path(
        matches.get_one("output_path"),
    ) catch (e) {
        let oe: root.output_path.OutputPathError => throw ExternalCliError.new(oe.to_string()),
    };
    let output_path_overwrite = matches.get_flag("output_path_overwrite");
    let action_templates_opts = root.action_templates.options_from_matches(matches);
    let driver_args = driver_args_from_matches(matches);

    let interrupted = bombadil.driver.AtomicBool.new(false);
    let (let driver, let protected) = driver_args.to_driver(
        interrupted,
        time_limit_fuzz,
        output_path,
        weights_path,
        action_templates_opts.action_templates_path,
        path_env = path_env,
    );
    let specification_bundle = driver.specification_bundle;
    let weights: bombadil.model.Weights<
        bombadil_rpc.action.ExternalAction,
        bombadil_rpc.action.ExternalActionTemplate,
    >? = if let wpath: string = weights_path {
        bombadil.model.Weights.load<
            bombadil_rpc.action.ExternalAction,
            bombadil_rpc.action.ExternalActionTemplate,
        >(wpath) catch (e) {
            let me: bombadil.model.ModelError => throw ExternalCliError.new(me.to_string()),
        }
    } else {
        null
    };
    bombadil_rpc.trace.check_output(
        bombadil_trace.numbered_trace_path(output_path, 0),
        protected,
    ) catch (e) {
        let de: bombadil.driver.DriverError => throw ExternalCliError.new(de.to_string()),
    };
    let action_templates = root.action_templates.ActionTemplates.create(
        action_templates_opts,
    ) catch (e) {
        let ae: root.action_templates.ActionTemplatesError =>
            throw ExternalCliError.new(ae.to_string()),
    };
    let header_line = `Storing traces in ${output_path}\n`;
    if (emit_io) {
        baml.io.print(header_line);
    }
    let templates_reg: bombadil.model.TemplateRegistry? =
        if let at: root.action_templates.ActionTemplates = action_templates {
            at.registry()
        } else {
            null
        };
    let run_outcome: root.output_path.Outcome<bombadil.fuzzer.FuzzResult> = {
        let res = bombadil.fuzzer
            .fuzz<
                bombadil_rpc.action.ExternalAction,
                bombadil_rpc.action.ExternalActionTemplate,
                bombadil_rpc.driver.ExternalState,
                bombadil_rpc.driver.ExternalSession,
                bombadil_rpc.driver.ExternalDriver,
                bombadil_rpc.trace.ExternalOutputWriter,
                bombadil_rpc.ExternalStrategy,
            >(bombadil.fuzzer.FuzzOptions {
                rng: root.browser.AntithesisRng {},
                driver: driver,
                specification_bundle: specification_bundle,
                strategy: _quiet_strategy,
                output_writer: bombadil_rpc.trace.ExternalOutputWriter {
                    root_path: output_path,
                    overwrite: output_path_overwrite,
                    protected: protected,
                },
                templates: templates_reg,
                weights: weights,
                interrupted: interrupted,
                time_limit_fuzz: time_limit_fuzz,
                time_limit_run: time_limit_run,
                swarm: swarm,
                parallelism: parallelism,
                exit_on_violation: exit_on_violation,
            });
        root.output_path.OutcomeOk { value: res }
    } catch (e) {
        let de: bombadil.driver.DriverError => root.output_path.OutcomeErr {
            error: de.to_string(),
        },
    };
    let written_outcome = _finish_templates_outcome(action_templates);
    let result = root.output_path.or_logged(run_outcome, written_outcome) catch (e) {
        let oe: root.output_path.OutputPathError => throw ExternalCliError.new(oe.to_string()),
    };
    let report = root.fuzz_report.render(result, output_path, "bombadil trace");
    if (emit_io) {
        baml.io.print(report);
    }
    let full_stdout = `${header_line}${report}`;
    let exit_err: string? = null;
    let code = root.fuzz_report.exit_code(result) catch (e) {
        let fe: root.fuzz_report.FuzzExitError => {
            exit_err = fe.to_string();
            1
        },
    };
    RunResult {
        exit_code: code,
        stdout: full_stdout,
        stderr: exit_err ?? "",
    }
}

function _run_shrink(matches: clap.ArgMatches, path_env: string?, emit_io: bool) -> RunResult
    throws ExternalCliError
{
    let shrink_opts = root.shrink.options_from_matches(matches) catch (e) {
        let se: root.shrink.ShrinkCliError => throw ExternalCliError.new(se.to_string()),
    };
    let driver_args = driver_args_from_matches(matches);
    let options = shrink_opts.resolve<bombadil_rpc.action.ExternalAction>(
        (p: string) -> bombadil.shrink.TraceActions<bombadil_rpc.action.ExternalAction>
            throws root.shrink.ShrinkCliError
        {
            bombadil_rpc.trace.load_trace_actions(p) catch (e) {
                let de: bombadil.driver.DriverError =>
                    throw root.shrink.ShrinkCliError.new(de.to_string()),
            }
        },
    ) catch (e) {
        let se: root.shrink.ShrinkCliError => throw ExternalCliError.new(se.to_string()),
    };
    let (let driver, let _protected) = driver_args.to_driver(
        options.interrupted,
        options.time_limit,
        options.output_path,
        null,
        null,
        path_env = path_env,
    );
    let specification_bundle = driver.specification_bundle;
    let result = bombadil.shrink
        .shrink<
            bombadil_rpc.action.ExternalAction,
            bombadil_rpc.action.ExternalActionTemplate,
            bombadil_rpc.driver.ExternalState,
            bombadil_rpc.driver.ExternalSession,
            bombadil_rpc.driver.ExternalDriver,
            bombadil_rpc.ExternalStrategy,
            bombadil_rpc.trace.ExternalTraceWriter,
        >(bombadil.shrink.ShrinkOptions {
            driver: driver,
            specification_bundle: specification_bundle,
            strategy: _quiet_strategy,
            trace_writer: (path: string) -> bombadil_rpc.trace.ExternalTraceWriter
                throws bombadil.driver.DriverError
            {
                bombadil_rpc.trace.ExternalTraceWriter.initialize(path, false)
            },
            trace: options.trace,
            property_name: options.property_name,
            output_path: options.output_path,
            output_path_overwrite: options.output_path_overwrite,
            parallelism: options.parallelism,
            interrupted: options.interrupted,
            time_limit: options.time_limit,
            settings: options.settings,
        }) catch (e) {
            let se: bombadil.shrink.ShrinkError => throw ExternalCliError.new(se.to_string()),
        };
    let summary =
        `${root.shrink.format_result(result)}Shrunk trace written to: ${options.output_path}\n\n`;
    if (emit_io) {
        baml.io.print(summary);
    }
    RunResult {
        exit_code: 0,
        stdout: summary,
        stderr: "",
    }
}

/// The strategy of fuzz and shrink runs, whose actions are chosen for them.
function _quiet_strategy() -> bombadil_rpc.ExternalStrategy throws never {
    bombadil_rpc.ExternalStrategy {
        rng: root.browser.AntithesisRng {},
        mode: bombadil_rpc.ExternalTestModeRandomWalk {},
        test_start: null,
        violations_count: 0,
        exit_on_violation: false,
        deadline: null,
        quiet: true,
    }
}

function _finish_templates_outcome(
    templates: root.action_templates.ActionTemplates?,
) -> root.output_path.Outcome<null> throws never {
    let at = templates ?? return root.output_path.OutcomeOk { value: null };
    at.finish() catch (e) {
        let ae: root.action_templates.ActionTemplatesError => return root.output_path.OutcomeErr {
            error: ae.to_string(),
        },
    };
    root.output_path.OutcomeOk { value: null }
}

function _parse_int_opt(raw: string?, fallback: int) -> int throws never {
    let s = raw ?? return fallback;
    int.parse(s) catch (_) {
        baml.errors.ParseError => fallback,
    }
}

function _is_file(path: string) -> bool throws never {
    let meta = baml.fs.metadata(path) catch (_) {
        baml.errors.Io => return false,
    };
    meta.is_file
}

function _env_opt(key: string) -> string? throws never {
    baml.env.get(key) catch (_) {
        baml.errors.Io | baml.errors.ParseError => null,
    }
}
