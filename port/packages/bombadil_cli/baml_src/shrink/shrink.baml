// Shared CLI options and summary output for `browser shrink` and `terminal shrink`.
// Port of `lib/bombadil-cli/src/shrink.rs`.

/// Error raised when resolving shrink CLI options fails.
class ShrinkCliError {
    message: string,

    function new(message: string) -> ShrinkCliError throws never {
        ShrinkCliError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// Options shared by the shrink commands of all drivers.
class ShrinkOptions {
    trace_path: string,
    property: string?,
    output_path: string?,
    output_path_overwrite: bool,
    time_limit: baml.time.Duration?,
    parallelism: int,
    calibration_runs: int,
    confirmation_runs_max: int,

    /// Loads the driver's trace from `trace_path` (always a trace file, never a
    /// directory), validates that `--output-path` does not alias the input, and
    /// prepares `ResolvedShrinkOptions`.
    function resolve<A>(
        self,
        load_trace: (string) -> bombadil.shrink.TraceActions<A> throws ShrinkCliError,
    ) -> ResolvedShrinkOptions<A> throws ShrinkCliError {
        let trace = load_trace(self.trace_path);
        let output_path = root.output_path.resolve_output_path(self.output_path) catch (e) {
            let oe: root.output_path.OutputPathError => throw ShrinkCliError.new(oe.to_string()),
        };
        if (stdx.fs.same_file(self.trace_path, output_path)) {
            throw ShrinkCliError.new(
                "the output path must differ from the trace file being shrunk",
            );
        }

        let defaults = bombadil.shrink.ShrinkSettings.default();
        ResolvedShrinkOptions {
            trace: trace,
            property_name: self.property,
            output_path: output_path,
            output_path_overwrite: self.output_path_overwrite,
            time_limit: self.time_limit,
            parallelism: self.parallelism,
            settings: bombadil.shrink.ShrinkSettings {
                ...defaults,
                calibration_runs: self.calibration_runs,
                confirmation_runs_max: self.confirmation_runs_max,
            },
            interrupted: bombadil.driver.AtomicBool.new(false),
        }
    }
}

/// Resolved inputs ready to pass into `bombadil.shrink.shrink`.
class ResolvedShrinkOptions<A> {
    trace: bombadil.shrink.TraceActions<A>,
    property_name: string?,
    output_path: string,
    output_path_overwrite: bool,
    time_limit: baml.time.Duration?,
    parallelism: int,
    settings: bombadil.shrink.ShrinkSettings,
    interrupted: bombadil.driver.AtomicBool,
}

/// Clap argument definitions shared by `browser shrink` and `terminal shrink`.
function shrink_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("trace_path")
            .long("trace")
            .value_name("TRACE_PATH")
            .required(true)
            .help("Trace FILE to shrink (any filename, not a directory)"),
        clap.Arg.new("property").long("property").help(
            "Name of the property to shrink for. Required if the trace has violations of more than one property.",
        ),
        clap.Arg.new("output_path").long("output-path").help(
            "Trace FILE to write. Defaults to a unique file in system temp. Parent directories must already exist. Must not alias the input.",
        ),
        clap.Arg.new("output_path_overwrite")
            .long("output-path-overwrite")
            .action(clap.ArgAction.SetTrue)
            .help("Overwrite any existing file at `--output-path`."),
        clap.Arg.new("time_limit")
            .long("time-limit")
            .value_parser(root.duration.duration_value_parser())
            .help(
                "Maximum time to shrink for, after which the smallest trace found so far is kept. Accepts a number with a unit suffix: s (seconds), m (minutes), h (hours), or d (days).",
            ),
        clap.Arg.new("parallelism")
            .long("parallelism")
            .default_value("1")
            .value_parser(clap.ValueParsers.non_zero_usize())
            .help(
                "Number of test runs to execute in parallel. Only use this if runs are isolated from each other (e.g. not sharing files or a backend).",
            ),
        clap.Arg.new("calibration_runs")
            .long("calibration-runs")
            .default_value("3")
            .value_parser(clap.ValueParsers.non_zero_usize())
            .help(
                "Number of times to replay the original trace to measure how reliably it reproduces the violation.",
            ),
        clap.Arg.new("confirmation_runs_max")
            .long("confirmation-runs-max")
            .default_value("5")
            .value_parser(clap.ValueParsers.non_zero_usize())
            .help(
                "Maximum number of runs used to confirm that a smaller trace reproduces reliably enough.",
            ),
    ]
}

/// Extracts `ShrinkOptions` from parsed `clap.ArgMatches`.
function options_from_matches(matches: clap.ArgMatches) -> ShrinkOptions throws ShrinkCliError {
    let trace_path = matches.get_one_required("trace_path") catch (e) {
        let ia: baml.errors.InvalidArgument => throw ShrinkCliError.new(ia.message),
    };
    let time_limit: baml.time.Duration? = if let raw: string = matches.get_one("time_limit") {
        root.duration.parse_duration(raw) catch (e) {
            let de: root.duration.DurationParseError => throw ShrinkCliError.new(de.message),
        }
    } else {
        null
    };
    let parallelism = (matches.get_int("parallelism") catch (e) {
        baml.errors.ParseError => throw ShrinkCliError.new(e.message),
    }) ?? 1;
    let calibration_runs = (matches.get_int("calibration_runs") catch (e) {
        baml.errors.ParseError => throw ShrinkCliError.new(e.message),
    }) ?? 3;
    let confirmation_runs_max = (matches.get_int("confirmation_runs_max") catch (e) {
        baml.errors.ParseError => throw ShrinkCliError.new(e.message),
    }) ?? 5;
    ShrinkOptions {
        trace_path: trace_path,
        property: matches.get_one("property"),
        output_path: matches.get_one("output_path"),
        output_path_overwrite: matches.get_flag("output_path_overwrite"),
        time_limit: time_limit,
        parallelism: parallelism,
        calibration_runs: calibration_runs,
        confirmation_runs_max: confirmation_runs_max,
    }
}

/// Formats the shrink summary text matching `shrink::print_result`.
function format_result(result: bombadil.shrink.ShrinkResult) -> string throws never {
    let heading = match (result.exit_reason) {
        bombadil.shrink.ShrinkExitReason.Minimal => "Shrinking finished!",
        bombadil.shrink.ShrinkExitReason.TimeLimit => "Shrinking stopped after time limit!",
        bombadil.shrink.ShrinkExitReason.Interrupted => "Shrinking was interrupted by SIGINT!",
    };
    let elapsed = root.duration.format_duration(result.elapsed);
    let bold_heading = bombadil.styled.bold(heading);
    `\n${bold_heading}\n\n  Property:   ${result.property_name}\n  Actions:    ${result.trace_length_original} → ${result.trace_length_shrunk} (${result.trace_length_truncated} up to earliest violation)\n  Reproduced: ${result.confirmation.hit_count}/${result.confirmation.run_count} (original: ${result.calibration.hit_count}/${result.calibration.run_count})\n  Runs:       ${result.run_count} in ${elapsed}\n\n`
}

/// Prints the shrink summary to stdout.
function print_result(result: bombadil.shrink.ShrinkResult) -> void throws never {
    baml.io.print(format_result(result));
}

// ============================================================================
// Tests
// ============================================================================

testset "shrink" {
    test "resolve_rejects_aliased_output_path" {
        let dir = baml.fs.make_temp_dir("bombadil-shrink-cli-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let trace_file = baml.path.join([dir, "in.bin"]);
        baml.fs.write(trace_file, "data");
        let opts = ShrinkOptions {
            trace_path: trace_file,
            property: null,
            output_path: trace_file,
            output_path_overwrite: true,
            time_limit: null,
            parallelism: 1,
            calibration_runs: 3,
            confirmation_runs_max: 5,
        };
        let err = {
            opts.resolve<string>((_p) -> {
                bombadil.shrink.TraceActions {
                    actions: [],
                    violations_earliest: {},
                }
            });
            ""
        } catch (e) {
            let se: ShrinkCliError => se.to_string(),
        };
        assert.equal(
            err,
            "the output path must differ from the trace file being shrunk",
        )
    }

    test "format_result_renders_expected_summary" {
        let rendered = format_result(bombadil.shrink.ShrinkResult {
            property_name: "noErrors",
            exit_reason: bombadil.shrink.ShrinkExitReason.Minimal,
            trace_length_original: 50,
            trace_length_truncated: 20,
            trace_length_shrunk: 3,
            calibration: bombadil.shrink.Reproductions {
                hit_count: 3,
                run_count: 3,
            },
            confirmation: bombadil.shrink.Reproductions {
                hit_count: 5,
                run_count: 5,
            },
            run_count: 14,
            elapsed: baml.time.Duration.from_seconds(12n),
        });
        assert.contains(rendered, "Shrinking finished!");
        assert.contains(rendered, "Property:   noErrors");
        assert.contains(rendered, "Actions:    50 → 3 (20 up to earliest violation)");
        assert.contains(rendered, "Reproduced: 5/5 (original: 3/3)");
        assert.contains(rendered, "Runs:       14 in 12s")
    }
}
