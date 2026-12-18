// Helper to assert that parsing throws a ParseError and return it.
function expect_parse_error(
    cmd: Command,
    args: string[],
    env_vars: map<string, string>? = null,
) -> ParseError {
    let err: ParseError? = null;
    let _ = cmd.try_get_matches_from(args, env_vars = env_vars) catch (e) {
        ParseError => {
            err = e;
            ArgMatches.empty()
        },
    };
    err ?? baml.sys.panic(`expected ParseError for args: ${args.join(" ")}`)
}

// Custom duration parser mirroring bombadil-cli's duration::parse_duration.
function test_parse_duration(raw: string) -> string throws ValueParseError {
    let trimmed = raw.trim();
    if (!trimmed) {
        throw ValueParseError {
            message: "duration cannot be empty",
        };
    }
    let unit = trimmed.at(trimmed.length() - 1) ?? "";
    let digits = trimmed.slice(0, trimmed.length() - 1);
    if (!digits || !digits.is_ascii_numeric()) {
        throw ValueParseError {
            message: `invalid duration '${raw}'`,
        };
    }
    let n = int.parse(digits) catch (e) {
        baml.errors.ParseError => throw ValueParseError {
            message: `invalid number '${digits}'`,
        },
    };
    if (n <= 0) {
        throw ValueParseError {
            message: "duration must be greater than zero",
        };
    }
    if (!(unit is "s" | "m" | "h" | "d")) {
        throw ValueParseError {
            message: `unknown unit '${unit}' (expected s, m, h, or d)`,
        };
    }
    trimmed
}

// Builds a representative Bombadil CLI tree exercising all patterns from
// lib/bombadil-cli/ and lib/cli-reference/.
function build_bombadil_cli() -> Command {
    let coverage_components = Arg.new("coverage_components")
        .long("coverage-components")
        .value_name("PREFIXES")
        .num_args(ValueRange.at_least(0))
        .require_equals(true)
        .value_delimiter(",")
        .value_parser(ValueParsers.non_empty_string())
        .help("Emit coverage hashes per function");

    let browser_test = Command.new("test")
        .about("Run a test with a browser managed by Bombadil")
        .after_help(`
            Examples:
              # Test a website using the default specification
              bombadil browser test https://example.com
        `)
        .args([
            Arg.new("origin")
                .required(true)
                .help("Starting URL of the test"),
            Arg.new("specification_file").help("Optional custom specification file"),
            Arg.new("width")
                .long("width")
                .default_value("1024")
                .value_parser(ValueParsers.u16_parser())
                .help("Browser viewport width in pixels"),
            Arg.new("height")
                .long("height")
                .default_value("768")
                .value_parser(ValueParsers.u16_parser())
                .help("Browser viewport height in pixels"),
            Arg.new("device_scale_factor")
                .long("device-scale-factor")
                .default_value("1.0")
                .value_parser(ValueParsers.float_parser()),
            Arg.new("header")
                .long("header")
                .value_name("KEY=VALUE")
                .action(ArgAction.Append)
                .help("Extra HTTP header"),
            Arg.new("allow_url")
                .long("allow-url")
                .value_name("MATCH_PATTERN")
                .action(ArgAction.Append),
            Arg.new("headless")
                .long("headless")
                .action(ArgAction.SetTrue)
                .help("Run browser headless"),
            Arg.new("chrome_variant")
                .long("chrome-variant")
                .default_value("full")
                .possible_value_names(["full", "headless-shell"])
                .help("Which kind of Chrome/Chromium build to run"),
            Arg.new("exit_on_violation")
                .long("exit-on-violation")
                .action(ArgAction.SetTrue)
                .help("Exit on first failing property"),
            Arg.new("time_limit")
                .long("time-limit")
                .value_parser(test_parse_duration)
                .help("Maximum time to run the test"),
            Arg.new("reproduce")
                .long("reproduce")
                .value_name("TRACE_FILE")
                .conflicts_with_all(["time_limit", "exit_on_violation"])
                .help("Reproduce a previous test run"),
            coverage_components,
        ]);

    let browser_inspect = Command.new("inspect")
        .about("Launch Bombadil Inspect to inspect a trace file")
        .args([
            Arg.new("trace_path")
                .required(true)
                .help("Trace FILE to inspect"),
            Arg.new("port")
                .long("port")
                .default_value("1073")
                .value_parser(ValueParsers.u16_parser())
                .help("Port to bind the inspect server to"),
            Arg.new("no_open")
                .long("no-open")
                .action(ArgAction.SetTrue)
                .help("Skip auto-opening browser"),
        ]);

    let browser_cmd = Command.new("browser")
        .about("Property-based testing for web UIs")
        .subcommand_required(true)
        .arg_required_else_help(true)
        .subcommands([browser_test, browser_inspect]);

    let terminal_test = Command.new("test")
        .about(
            "(EXPERIMENTAL) Test the given program against a TypeScript specification",
        )
        .args([
            Arg.new("specification_file")
                .long("specification")
                .help("Path to a TS spec"),
            Arg.new("time_limit")
                .long("time-limit")
                .value_parser(test_parse_duration),
            Arg.new("columns")
                .long("columns")
                .default_value("100")
                .value_parser(ValueParsers.u16_parser()),
            Arg.new("exit_on_violation")
                .long("exit-on-violation")
                .action(ArgAction.SetTrue),
            Arg.new("command")
                .trailing_var_arg(true)
                .help("The command to run as the system under test"),
        ]);

    let terminal_cmd = Command.new("terminal")
        .about("(EXPERIMENTAL) Property-based testing for terminal UIs")
        .subcommand_required(true)
        .arg_required_else_help(true)
        .subcommand(terminal_test);

    let trace_cmd = Command.new("trace")
        .about("Show the states of a binary trace file (any filename)")
        .args([
            Arg.new("trace_path")
                .required(true)
                .help("Trace FILE to read"),
            Arg.new("state")
                .long("state")
                .value_name("INDEX|START..END"),
            Arg.new("json").long("json").action(ArgAction.SetTrue),
            Arg.new("screen").long("screen").action(ArgAction.SetTrue),
            Arg.new("color").long("color").action(ArgAction.SetTrue),
        ]);

    let skill_setup = Command.new("setup")
        .about(
            "Install Bombadil's agent skills into the agents found on this machine",
        )
        .long_about(
            "Install Bombadil's agent skills into the agents found on this machine\n\nWithout --agent, the skills go into each detected agent.",
        )
        .args([
            Arg.new("project").long("project").action(ArgAction.SetTrue),
            Arg.new("agents")
                .long("agent")
                .value_name("AGENT")
                .action(ArgAction.Append)
                .possible_value_names([
                    "claude",
                    "codex",
                    "copilot",
                    "cursor",
                    "gemini",
                    "opencode",
                    "pi",
                ]),
            Arg.new("dry_run").long("dry-run").action(ArgAction.SetTrue),
            Arg.new("force").long("force").action(ArgAction.SetTrue),
            Arg.new("json").long("json").action(ArgAction.SetTrue),
        ]);

    let skill_show = Command.new("show")
        .about("Print the agent guide for this version of Bombadil")
        .arg(
            Arg.new("topic")
                .default_value("fuzzing")
                .possible_value_names([
                    "fuzzing",
                    "investigating-failures",
                    "writing-specifications",
                ]),
        );

    let skill_cmd = Command.new("skill")
        .about("Set up agents to use Bombadil, or print its agent guide")
        .subcommand_required(true)
        .arg_required_else_help(true)
        .subcommands([skill_setup, skill_show]);

    Command.new("bombadil")
        .version("0.5.0")
        .about("Property-based testing for web UIs")
        .subcommand_required(true)
        .arg_required_else_help(true)
        .subcommands([browser_cmd, terminal_cmd, trace_cmd, skill_cmd])
}

testset "long and short flags" {
    test "long option space-separated and equals-separated" {
        let cmd = Command.new("app")
            .arg(Arg.new("host").long("host"))
            .arg(Arg.new("header").long("header"));
        let m = cmd.try_get_matches_from([
            "app",
            "--host",
            "localhost",
            "--header=Authorization=Bearer abc==",
        ]);
        assert.equal(m.get_one("host"), "localhost");
        assert.equal(m.get_one("header"), "Authorization=Bearer abc==");
        assert.equal(m.value_source("host"), ValueSource.CommandLine)
    }

    test "long option empty value with equals" {
        let cmd = Command.new("app").arg(Arg.new("prefix").long("prefix"));
        let m = cmd.try_get_matches_from(["app", "--prefix="]);
        assert.equal(m.get_one("prefix"), "")
    }

    test "short flags standalone, attached, equals, and clustered" {
        let cmd = Command.new("app")
            .arg(Arg.new("all").short("a").action(ArgAction.SetTrue))
            .arg(Arg.new("brief").short("b").action(ArgAction.SetTrue))
            .arg(Arg.new("port").short("p"))
            .arg(Arg.new("out").short("o"));

        let m1 = cmd.try_get_matches_from(["app", "-ab", "-p", "8080", "-o=out.txt"]);
        assert.equal(m1.get_flag("all"), true);
        assert.equal(m1.get_flag("brief"), true);
        assert.equal(m1.get_one("port"), "8080");
        assert.equal(m1.get_one("out"), "out.txt");

        let m2 = cmd.try_get_matches_from(["app", "-abp9090"]);
        assert.equal(m2.get_flag("all"), true);
        assert.equal(m2.get_flag("brief"), true);
        assert.equal(m2.get_one("port"), "9090")
    }

    test "boolean SetTrue and SetFalse defaults and presence" {
        let cmd = Command.new("app")
            .arg(Arg.new("debug").long("debug").action(ArgAction.SetTrue))
            .arg(Arg.new("color").long("no-color").action(ArgAction.SetFalse));

        let m1 = cmd.try_get_matches_from(["app"]);
        assert.equal(m1.get_flag("debug"), false);
        assert.equal(m1.get_flag("color"), true);
        assert.equal(m1.value_source("debug"), ValueSource.DefaultValue);
        assert.equal(m1.value_source("color"), ValueSource.DefaultValue);

        let m2 = cmd.try_get_matches_from(["app", "--debug", "--no-color"]);
        assert.equal(m2.get_flag("debug"), true);
        assert.equal(m2.get_flag("color"), false);
        assert.equal(m2.value_source("debug"), ValueSource.CommandLine)
    }

    test "counted flags short cluster and long repeats" {
        let cmd = Command.new("app").arg(
            Arg.new("verbose")
                .short("v")
                .long("verbose")
                .action(ArgAction.Count),
        );

        let m0 = cmd.try_get_matches_from(["app"]);
        assert.equal(m0.get_count("verbose"), 0);
        assert.equal(m0.value_source("verbose"), ValueSource.DefaultValue);

        let m1 = cmd.try_get_matches_from(["app", "-vvv", "--verbose"]);
        assert.equal(m1.get_count("verbose"), 4);
        assert.equal(m1.value_source("verbose"), ValueSource.CommandLine)
    }

    test "repeated Append options preserve order" {
        let cmd = Command.new("app").arg(
            Arg.new("header")
                .short("H")
                .long("header")
                .action(ArgAction.Append),
        );
        let m = cmd.try_get_matches_from([
            "app",
            "--header",
            "X-A=1",
            "-H",
            "X-B=2",
            "--header=X-C=3",
        ]);
        assert.equal(m.get_many("header"), ["X-A=1", "X-B=2", "X-C=3"]);
        assert.equal(m.get_one("header"), "X-C=3")
    }

    test "duplicate Set and SetTrue rejected unless overrides_with_self" {
        let cmd = Command.new("app")
            .arg(Arg.new("port").long("port"))
            .arg(Arg.new("flag").long("flag").action(ArgAction.SetTrue));
        let e1 = expect_parse_error(cmd, ["app", "--port", "80", "--port", "81"]);
        assert.equal(e1.kind, ParseErrorKind.ArgumentConflict);
        assert.contains(e1.message, "cannot be used multiple times");

        let e2 = expect_parse_error(cmd, ["app", "--flag", "--flag"]);
        assert.equal(e2.kind, ParseErrorKind.ArgumentConflict);

        let cmd2 = Command.new("app").arg(Arg.new("port").long("port").overrides_with_self(true));
        let m = cmd2.try_get_matches_from(["app", "--port", "80", "--port", "81"]);
        assert.equal(m.get_one("port"), "81")
    }

    test "option aliases and visible aliases" {
        let cmd = Command.new("app").arg(
            Arg.new("output")
                .long("output")
                .alias("out")
                .visible_alias("dest"),
        );
        let m1 = cmd.try_get_matches_from(["app", "--out", "a.bin"]);
        assert.equal(m1.get_one("output"), "a.bin");
        let m2 = cmd.try_get_matches_from(["app", "--dest=b.bin"]);
        assert.equal(m2.get_one("output"), "b.bin");

        let help = cmd.render_help();
        assert.contains(help, "[alias: dest]");
        assert.is_true(!help.includes("out,"));
        assert.is_true(!help.includes("alias: out"))
    }
}

testset "defaults, env vars, and required args" {
    test "default values and CLI precedence" {
        let cmd = Command.new("app")
            .arg(Arg.new("port").long("port").default_value("1073"))
            .arg(
                Arg.new("tags")
                    .long("tags")
                    .value_delimiter(",")
                    .default_value("a,b"),
            );

        let m1 = cmd.try_get_matches_from(["app"]);
        assert.equal(m1.get_int("port"), 1073);
        assert.equal(m1.value_source("port"), ValueSource.DefaultValue);
        assert.equal(m1.get_many("tags"), ["a", "b"]);

        let m2 = cmd.try_get_matches_from(["app", "--port", "8080"]);
        assert.equal(m2.get_int("port"), 8080);
        assert.equal(m2.value_source("port"), ValueSource.CommandLine)
    }

    test "env var fallback precedence: CLI > env > default" {
        let cmd = Command.new("app")
            .arg(
                Arg.new("port")
                    .long("port")
                    .env("APP_PORT")
                    .default_value("1073"),
            )
            .arg(
                Arg.new("headless")
                    .long("headless")
                    .env("APP_HEADLESS")
                    .action(ArgAction.SetTrue),
            )
            .arg(
                Arg.new("verbosity")
                    .short("v")
                    .env("APP_VERBOSE")
                    .action(ArgAction.Count),
            );

        let m_env = cmd.try_get_matches_from(["app"], env_vars = {
            "APP_PORT": "9000",
            "APP_HEADLESS": "true",
            "APP_VERBOSE": "3",
        });
        assert.equal(m_env.get_int("port"), 9000);
        assert.equal(m_env.value_source("port"), ValueSource.EnvVariable);
        assert.equal(m_env.get_flag("headless"), true);
        assert.equal(m_env.value_source("headless"), ValueSource.EnvVariable);
        assert.equal(m_env.get_count("verbosity"), 3);

        let m_cli = cmd.try_get_matches_from(["app", "--port", "4000"], env_vars = {
            "APP_PORT": "9000",
            "APP_HEADLESS": "0",
        });
        assert.equal(m_cli.get_int("port"), 4000);
        assert.equal(m_cli.value_source("port"), ValueSource.CommandLine);
        assert.equal(m_cli.get_flag("headless"), false)
    }

    test "env var satisfies required and runs value parser" {
        let cmd = Command.new("app").arg(
            Arg.new("port")
                .long("port")
                .required(true)
                .env("APP_PORT")
                .value_parser(ValueParsers.u16_parser()),
        );
        let m = cmd.try_get_matches_from(["app"], env_vars = { "APP_PORT": "8080" });
        assert.equal(m.get_int("port"), 8080);

        let e = expect_parse_error(cmd, ["app"], env_vars = { "APP_PORT": "99999" });
        assert.equal(e.kind, ParseErrorKind.ValueValidation);
        assert.contains(e.message, "99999 is not in 0..=65535")
    }

    test "invalid env bool raises InvalidValue" {
        let cmd = Command.new("app").arg(
            Arg.new("flag")
                .long("flag")
                .env("FLAG")
                .action(ArgAction.SetTrue),
        );
        let e = expect_parse_error(cmd, ["app"], env_vars = { "FLAG": "maybe" });
        assert.equal(e.kind, ParseErrorKind.InvalidValue);
        assert.contains(e.message, "from env 'FLAG'")
    }

    test "missing required positional and option reported together" {
        let cmd = Command.new("app")
            .arg(Arg.new("origin").required(true))
            .arg(
                Arg.new("trace")
                    .long("trace")
                    .value_name("TRACE_PATH")
                    .required(true),
            );
        let e = expect_parse_error(cmd, ["app"]);
        assert.equal(e.kind, ParseErrorKind.MissingRequiredArgument);
        assert.equal(e.use_stderr(), true);
        assert.equal(e.exit_code(), 2);
        assert.contains(e.message, "<ORIGIN>");
        assert.contains(e.message, "--trace <TRACE_PATH>")
    }
}

testset "value enums and value parsers" {
    test "possible values exact, aliases, and ignore_case" {
        let cmd = Command.new("app").arg(
            Arg.new("variant")
                .long("chrome-variant")
                .possible_values([
                    PossibleValue.new("full"),
                    PossibleValue.new("headless-shell").alias("hs"),
                    PossibleValue.new("canary").hide(true),
                ])
                .ignore_case(true),
        );

        let m1 = cmd.try_get_matches_from(["app", "--chrome-variant", "HEADLESS-SHELL"]);
        assert.equal(m1.get_one("variant"), "headless-shell");

        let m2 = cmd.try_get_matches_from(["app", "--chrome-variant", "hs"]);
        assert.equal(m2.get_one("variant"), "headless-shell");

        let e = expect_parse_error(cmd, ["app", "--chrome-variant", "firefox"]);
        assert.equal(e.kind, ParseErrorKind.InvalidValue);
        assert.contains(e.message, "possible values: full, headless-shell");
        assert.is_true(!e.message.includes("canary"))
    }

    test "built-in int, float, bool, u16, non_zero_usize, non_empty_string parsers" {
        let cmd = Command.new("app")
            .arg(
                Arg.new("port").long("port").value_parser(
                    ValueParsers.u16_parser(),
                ),
            )
            .arg(
                Arg.new("jobs").long("jobs").value_parser(
                    ValueParsers.non_zero_usize(),
                ),
            )
            .arg(
                Arg.new("scale").long("scale").value_parser(
                    ValueParsers.float_parser(),
                ),
            )
            .arg(
                Arg.new("enabled").long("enabled").value_parser(
                    ValueParsers.bool_parser(),
                ),
            )
            .arg(
                Arg.new("name").long("name").value_parser(
                    ValueParsers.non_empty_string(),
                ),
            );

        let m = cmd.try_get_matches_from([
            "app",
            "--port",
            "8080",
            "--jobs",
            "4",
            "--scale",
            "2.5",
            "--enabled",
            "TRUE",
            "--name",
            "ok",
        ]);
        assert.equal(m.get_int("port"), 8080);
        assert.equal(m.get_int("jobs"), 4);
        assert.equal(m.get_float("scale"), 2.5);
        assert.equal(m.get_one("enabled"), "true");
        assert.equal(m.get_one("name"), "ok");

        let e_zero = expect_parse_error(cmd, ["app", "--jobs", "0"]);
        assert.equal(e_zero.kind, ParseErrorKind.ValueValidation);

        let e_empty = expect_parse_error(cmd, ["app", "--name="]);
        assert.equal(e_empty.kind, ParseErrorKind.ValueValidation);

        let e_float = expect_parse_error(cmd, ["app", "--scale", "abc"]);
        assert.equal(e_float.kind, ParseErrorKind.ValueValidation)
    }

    test "custom duration value parser" {
        let cmd = Command.new("app").arg(
            Arg.new("time_limit")
                .long("time-limit")
                .value_parser(test_parse_duration),
        );
        let m = cmd.try_get_matches_from(["app", "--time-limit", "5m"]);
        assert.equal(m.get_one("time_limit"), "5m");

        let e1 = expect_parse_error(cmd, ["app", "--time-limit", "0s"]);
        assert.equal(e1.kind, ParseErrorKind.ValueValidation);
        assert.contains(e1.message, "duration must be greater than zero");

        let e2 = expect_parse_error(cmd, ["app", "--time-limit", "10x"]);
        assert.equal(e2.kind, ParseErrorKind.ValueValidation);
        assert.contains(e2.message, "unknown unit 'x'")
    }
}

testset "positionals, double-dash, trailing_var_arg, hyphen values" {
    test "ordered positionals, optional positional, and lone dash" {
        let cmd = Command.new("app").arg(Arg.new("input").required(true)).arg(
            Arg.new("output"),
        );

        let m1 = cmd.try_get_matches_from(["app", "-"]);
        assert.equal(m1.get_one("input"), "-");
        assert.equal(m1.get_one("output"), null);

        let m2 = cmd.try_get_matches_from(["app", "in.txt", "out.txt"]);
        assert.equal(m2.get_one("input"), "in.txt");
        assert.equal(m2.get_one("output"), "out.txt");

        let e = expect_parse_error(cmd, ["app", "a", "b", "c"]);
        assert.equal(e.kind, ParseErrorKind.UnknownArgument)
    }

    test "double-dash ends option parsing and feeds positionals including last(true)" {
        let cmd = Command.new("app")
            .arg(Arg.new("flag").short("f").action(ArgAction.SetTrue))
            .arg(Arg.new("target").required(true))
            .arg(Arg.new("extra").last(true).action(ArgAction.Append));

        let m = cmd.try_get_matches_from(["app", "-f", "main", "--", "-f", "--help", "--unknown"]);
        assert.equal(m.get_flag("flag"), true);
        assert.equal(m.get_one("target"), "main");
        assert.equal(m.get_many("extra"), ["-f", "--help", "--unknown"])
    }

    test "trailing_var_arg forwards all tokens after program name with or without --" {
        let cli = build_bombadil_cli();

        let m1 = cli.try_get_matches_from([
            "bombadil",
            "terminal",
            "test",
            "--time-limit",
            "1m",
            "my-tui",
            "--arg",
            "value",
            "--help",
        ]);
        let term = m1.subcommand_matches("terminal") ?? baml.sys.panic("missing terminal");
        let ttest = term.subcommand_matches("test") ?? baml.sys.panic("missing test");
        assert.equal(ttest.get_one("time_limit"), "1m");
        assert.equal(ttest.get_many("command"), [
            "my-tui",
            "--arg",
            "value",
            "--help",
        ]);

        let m2 = cli.try_get_matches_from([
            "bombadil",
            "terminal",
            "test",
            "--columns",
            "120",
            "--",
            "my-tui",
            "--",
            "--inner",
        ]);
        let term2 = m2.subcommand_matches("terminal") ?? baml.sys.panic("missing terminal");
        let ttest2 = term2.subcommand_matches("test") ?? baml.sys.panic("missing test");
        assert.equal(ttest2.get_int("columns"), 120);
        assert.equal(ttest2.get_many("command"), ["my-tui", "--", "--inner"])
    }

    test "allow_hyphen_values and allow_negative_numbers" {
        let strict = Command.new("app").arg(Arg.new("pat").long("pattern"));
        let e = expect_parse_error(strict, ["app", "--pattern", "-foo"]);
        assert.equal(e.kind, ParseErrorKind.InvalidValue);

        // Equals syntax always attaches hyphenated values.
        let m_eq = strict.try_get_matches_from(["app", "--pattern=-foo"]);
        assert.equal(m_eq.get_one("pat"), "-foo");

        let permissive =
            Command.new("app").arg(Arg.new("pat").long("pattern").allow_hyphen_values(true));
        let m_perm = permissive.try_get_matches_from(["app", "--pattern", "--weird"]);
        assert.equal(m_perm.get_one("pat"), "--weird");

        let nums = Command.new("app")
            .arg(Arg.new("delta").long("delta").allow_negative_numbers(true))
            .arg(Arg.new("offset").allow_negative_numbers(true));
        let m_num = nums.try_get_matches_from(["app", "--delta", "-42", "-3.5"]);
        assert.equal(m_num.get_int("delta"), -42);
        assert.equal(m_num.get_float("offset"), -3.5)
    }

    test "require_equals with num_args(0..), value_delimiter, and non_empty_string" {
        let cli = build_bombadil_cli();

        // Case 1: absent
        let m0 = cli.try_get_matches_from(["bombadil", "browser", "test", "https://example.com"]);
        let bt0 = m0.subcommand_matches("browser")?.subcommand_matches("test")
            ?? baml.sys.panic("missing browser test");
        assert.equal(bt0.contains_id("coverage_components"), false);

        // Case 2: bare flag without `=` takes 0 values and does NOT swallow positional URL
        let m1 = cli.try_get_matches_from([
            "bombadil",
            "browser",
            "test",
            "--coverage-components",
            "https://example.com",
        ]);
        let bt1 = m1.subcommand_matches("browser")?.subcommand_matches("test")
            ?? baml.sys.panic("missing browser test");
        assert.equal(bt1.contains_id("coverage_components"), true);
        assert.equal(bt1.get_many("coverage_components"), []);
        assert.equal(bt1.get_one("origin"), "https://example.com");

        // Case 3: with `=` and comma-separated prefixes
        let m2 = cli.try_get_matches_from([
            "bombadil",
            "browser",
            "test",
            "--coverage-components=/app.js,/assets/theme",
            "https://example.com",
        ]);
        let bt2 = m2.subcommand_matches("browser")?.subcommand_matches("test")
            ?? baml.sys.panic("missing browser test");
        assert.equal(bt2.get_many("coverage_components"), [
            "/app.js",
            "/assets/theme",
        ]);

        // Case 4: `--coverage-components=` with empty string fails non_empty_string
        let e = expect_parse_error(cli, [
            "bombadil",
            "browser",
            "test",
            "--coverage-components=",
            "https://example.com",
        ]);
        assert.equal(e.kind, ParseErrorKind.ValueValidation)
    }

    test "require_equals with min >= 1 raises NoEquals when omitted" {
        let cmd =
            Command.new("app").arg(Arg.new("mode").short("m").long("mode").require_equals(true));
        let e1 = expect_parse_error(cmd, ["app", "--mode", "fast"]);
        assert.equal(e1.kind, ParseErrorKind.NoEquals);

        let e2 = expect_parse_error(cmd, ["app", "-mfast"]);
        assert.equal(e2.kind, ParseErrorKind.NoEquals);

        let m = cmd.try_get_matches_from(["app", "--mode=fast"]);
        assert.equal(m.get_one("mode"), "fast")
    }

    test "multi-value option with exact num_args and TooFewValues" {
        let cmd =
            Command.new("app").arg(Arg.new("pair").long("pair").num_args(ValueRange.exact(2)));
        let m = cmd.try_get_matches_from(["app", "--pair", "left", "right"]);
        assert.equal(m.get_many("pair"), ["left", "right"]);

        let e = expect_parse_error(cmd, ["app", "--pair", "only-one"]);
        assert.equal(e.kind, ParseErrorKind.TooFewValues)
    }

    test "value_delimiter on Append option splits single token without consuming positional" {
        let cmd = Command.new("app")
            .arg(
                Arg.new("perms")
                    .long("perms")
                    .action(ArgAction.Append)
                    .value_delimiter(","),
            )
            .arg(Arg.new("url").required(true));
        let m = cmd.try_get_matches_from(["app", "--perms", "geo,notif", "https://example.com"]);
        assert.equal(m.get_many("perms"), ["geo", "notif"]);
        assert.equal(m.get_one("url"), "https://example.com")
    }
}

testset "conflicts, subcommands, and globals" {
    test "conflicts_with_all rejects conflicting CLI flags in either order, ignores defaults" {
        let cli = build_bombadil_cli();

        // Alone: ok (exit_on_violation has default false, not provided)
        let ok = cli.try_get_matches_from([
            "bombadil",
            "browser",
            "test",
            "--reproduce",
            "my-test",
            "https://example.com",
        ]);
        let bt = ok.subcommand_matches("browser")?.subcommand_matches("test")
            ?? baml.sys.panic("missing browser test");
        assert.equal(bt.get_one("reproduce"), "my-test");

        // With --time-limit (either order): conflict
        let e1 = expect_parse_error(cli, [
            "bombadil",
            "browser",
            "test",
            "--reproduce",
            "my-test",
            "--time-limit",
            "5m",
            "https://example.com",
        ]);
        assert.equal(e1.kind, ParseErrorKind.ArgumentConflict);

        let e2 = expect_parse_error(cli, [
            "bombadil",
            "browser",
            "test",
            "--exit-on-violation",
            "--reproduce",
            "my-test",
            "https://example.com",
        ]);
        assert.equal(e2.kind, ParseErrorKind.ArgumentConflict)
    }

    test "nested subcommands browser, trace, skill" {
        let cli = build_bombadil_cli();

        let m_trace = cli.try_get_matches_from([
            "bombadil",
            "trace",
            "--json",
            "--state",
            "10..20",
            "run.bin",
        ]);
        assert.equal(m_trace.subcommand_name(), "trace");
        let tm = m_trace.subcommand_matches("trace") ?? baml.sys.panic("missing trace");
        assert.equal(tm.get_one("trace_path"), "run.bin");
        assert.equal(tm.get_one("state"), "10..20");
        assert.equal(tm.get_flag("json"), true);
        assert.equal(tm.get_flag("screen"), false);

        let m_skill = cli.try_get_matches_from([
            "bombadil",
            "skill",
            "setup",
            "--project",
            "--agent",
            "claude",
            "--agent",
            "codex",
            "--dry-run",
        ]);
        let setup = m_skill
            .subcommand_matches("skill")
            ?.subcommand_matches("setup")
            ?? baml.sys.panic("missing skill setup");
        assert.equal(setup.get_flag("project"), true);
        assert.equal(setup.get_flag("dry_run"), true);
        assert.equal(setup.get_many("agents"), ["claude", "codex"]);

        let m_show = cli.try_get_matches_from(["bombadil", "skill", "show"]);
        let show = m_show
            .subcommand_matches("skill")
            ?.subcommand_matches("show")
            ?? baml.sys.panic("missing skill show");
        assert.equal(show.get_one("topic"), "fuzzing")
    }

    test "subcommand aliases" {
        let cmd = Command.new("app")
            .subcommand_required(true)
            .subcommand(Command.new("check").alias("c").visible_alias("chk"));
        let m = cmd.try_get_matches_from(["app", "c"]);
        assert.equal(m.subcommand_name(), "check");
        let m2 = cmd.try_get_matches_from(["app", "chk"]);
        assert.equal(m2.subcommand_name(), "check")
    }

    test "global arguments propagate in both directions" {
        let cmd = Command.new("app")
            .arg(
                Arg.new("verbose")
                    .short("v")
                    .long("verbose")
                    .action(ArgAction.Count)
                    .global(true),
            )
            .arg(Arg.new("config").long("config").global(true))
            .subcommand(Command.new("run"));

        let m1 = cmd.try_get_matches_from(["app", "-v", "--config", "a.toml", "run", "-vv"]);
        assert.equal(m1.get_count("verbose"), 3);
        assert.equal(m1.get_one("config"), "a.toml");
        let sub1 = m1.subcommand_matches("run") ?? baml.sys.panic("missing run");
        assert.equal(sub1.get_count("verbose"), 3);
        assert.equal(sub1.get_one("config"), "a.toml");

        let m2 = cmd.try_get_matches_from(["app", "run", "--config", "b.toml"]);
        assert.equal(m2.get_one("config"), "b.toml")
    }

    test "missing subcommand vs arg_required_else_help" {
        let cli = build_bombadil_cli();
        let e1 = expect_parse_error(cli, ["bombadil"]);
        assert.equal(
            e1.kind,
            ParseErrorKind.DisplayHelpOnMissingArgumentOrSubcommand,
        );
        assert.equal(e1.use_stderr(), true);
        assert.equal(e1.exit_code(), 2);
        assert.contains(e1.message, "Usage: bombadil <COMMAND>");

        let sub_only = Command.new("tool").subcommand_required(true).subcommand(
            Command.new("go"),
        );
        let e2 = expect_parse_error(sub_only, ["tool"]);
        assert.equal(e2.kind, ParseErrorKind.MissingSubcommand);
        assert.contains(e2.message, "requires a subcommand")
    }

    test "unrecognized subcommand error" {
        let cli = build_bombadil_cli();
        let e = expect_parse_error(cli, ["bombadil", "bogus"]);
        assert.equal(e.kind, ParseErrorKind.InvalidSubcommand);
        assert.contains(e.message, "unrecognized subcommand 'bogus'")
    }
}

testset "help, version, and error metadata" {
    test "--version and -V return DisplayVersion with exit code 0" {
        let cli = build_bombadil_cli();
        let e1 = expect_parse_error(cli, ["bombadil", "--version"]);
        assert.equal(e1.kind, ParseErrorKind.DisplayVersion);
        assert.equal(e1.use_stderr(), false);
        assert.equal(e1.exit_code(), 0);
        assert.equal(e1.message, "bombadil 0.5.0\n");

        let e2 = expect_parse_error(cli, ["bombadil", "-V"]);
        assert.equal(e2.kind, ParseErrorKind.DisplayVersion);
        assert.equal(e2.message, "bombadil 0.5.0\n")
    }

    test "propagate_version enables --version on subcommands" {
        let cmd = Command.new("tool")
            .version("2.1.0")
            .propagate_version(true)
            .subcommand(Command.new("sub"));
        let e = expect_parse_error(cmd, ["tool", "sub", "-V"]);
        assert.equal(e.kind, ParseErrorKind.DisplayVersion);
        assert.equal(e.message, "sub 2.1.0\n")
    }

    test "--help, -h, and nested help subcommand" {
        let cli = build_bombadil_cli();

        let e_root = expect_parse_error(cli, ["bombadil", "--help"]);
        assert.equal(e_root.kind, ParseErrorKind.DisplayHelp);
        assert.equal(e_root.use_stderr(), false);
        assert.equal(e_root.exit_code(), 0);
        assert.contains(e_root.message, "Property-based testing for web UIs");
        assert.contains(e_root.message, "Usage: bombadil <COMMAND>");
        assert.contains(e_root.message, "Commands:");
        assert.contains(e_root.message, "browser");
        assert.contains(e_root.message, "help");
        assert.contains(e_root.message, "-h, --help");
        assert.contains(e_root.message, "-V, --version");

        let e_nested = expect_parse_error(cli, ["bombadil", "help", "browser", "test"]);
        assert.equal(e_nested.kind, ParseErrorKind.DisplayHelp);
        assert.equal(e_nested.exit_code(), 0);
        assert.contains(
            e_nested.message,
            "Usage: bombadil browser test [OPTIONS] <ORIGIN> [SPECIFICATION_FILE]",
        );
        assert.contains(e_nested.message, "[default: 1024]");
        assert.contains(e_nested.message, "[possible values: full, headless-shell]");
        assert.contains(e_nested.message, "Examples:");

        let e_short = expect_parse_error(cli, ["bombadil", "skill", "setup", "-h"]);
        assert.equal(e_short.kind, ParseErrorKind.DisplayHelp);
        assert.is_true(!e_short.message.includes("Without --agent"));

        let e_long = expect_parse_error(cli, ["bombadil", "skill", "setup", "--help"]);
        assert.equal(e_long.kind, ParseErrorKind.DisplayHelp);
        assert.contains(e_long.message, "Without --agent");

        let e_bad_help = expect_parse_error(cli, ["bombadil", "help", "unknown"]);
        assert.equal(e_bad_help.kind, ParseErrorKind.InvalidSubcommand);
        assert.equal(e_bad_help.use_stderr(), true)
    }

    test "custom -h flag does not clash with auto --help" {
        let cmd =
            Command.new("app").arg(Arg.new("host").short("h").long("host").help("Server host"));
        let m = cmd.try_get_matches_from(["app", "-h", "127.0.0.1"]);
        assert.equal(m.get_one("host"), "127.0.0.1");

        let e = expect_parse_error(cmd, ["app", "--help"]);
        assert.equal(e.kind, ParseErrorKind.DisplayHelp);
        assert.contains(e.message, "-h, --host <HOST>");
        assert.contains(e.message, "--help")
    }

    test "no_binary_name and disable flags" {
        let cmd = Command.new("app")
            .no_binary_name(true)
            .disable_help_flag(true)
            .disable_version_flag(true)
            .version("1.0.0")
            .arg(Arg.new("name").required(true));
        let m = cmd.try_get_matches_from(["hello"]);
        assert.equal(m.get_one("name"), "hello");

        let e = expect_parse_error(cmd, ["--help"]);
        assert.equal(e.kind, ParseErrorKind.UnknownArgument);

        let e2 = expect_parse_error(cmd, ["--version"]);
        assert.equal(e2.kind, ParseErrorKind.UnknownArgument)
    }

    test "unexpected value on bool, help, and version flags" {
        let cmd = Command.new("app")
            .version("1.0")
            .arg(Arg.new("flag").long("flag").action(ArgAction.SetTrue));
        let e1 = expect_parse_error(cmd, ["app", "--flag=true"]);
        assert.equal(e1.kind, ParseErrorKind.InvalidValue);
        let e2 = expect_parse_error(cmd, ["app", "--help=1"]);
        assert.equal(e2.kind, ParseErrorKind.InvalidValue);
        let e3 = expect_parse_error(cmd, ["app", "--version=1"]);
        assert.equal(e3.kind, ParseErrorKind.InvalidValue)
    }

    test "help output includes before_help, env hint, and hides hidden args/subcommands" {
        let cmd = Command.new("app")
            .before_help("BANNER")
            .arg(
                Arg.new("token")
                    .long("token")
                    .env("API_TOKEN")
                    .help("Auth token"),
            )
            .arg(Arg.new("secret").long("secret").hide(true))
            .subcommand(Command.new("visible").about("Shown"))
            .subcommand(Command.new("internal").hide(true));
        let h = cmd.render_help();
        assert.contains(h, "BANNER");
        assert.contains(h, "[env: API_TOKEN=]");
        assert.is_true(!h.includes("--secret"));
        assert.contains(h, "visible");
        assert.is_true(!h.includes("internal"))
    }
}

testset "command tree introspection (cli-reference)" {
    test "build() is idempotent and exposes full Command and Arg introspection" {
        let cli = build_bombadil_cli();
        cli.build();
        cli.build();

        assert.equal(cli.get_name(), "bombadil");
        assert.equal(cli.get_version(), "0.5.0");
        assert.equal(cli.has_subcommands(), true);

        // Top-level help subcommand is materialized once.
        let help_subs = cli.get_subcommands().filter((s) -> {
            s.get_name() == "help"
        });
        assert.equal(help_subs.length(), 1);

        // Walk `browser -> test` like cli-reference does.
        let browser = cli.find_subcommand("browser") ?? baml.sys.panic("missing browser");
        assert.equal(browser.has_subcommands(), true);
        let btest = browser.find_subcommand("test") ?? baml.sys.panic("missing test");
        assert.equal(btest.has_subcommands(), false);
        assert.contains(btest.get_after_help() ?? "", "Examples:");

        let positionals = btest.get_positionals().filter((a) -> { !a.is_hide_set() });
        assert.equal(positionals.length(), 2);
        assert.equal(positionals[0].get_id(), "origin");
        assert.equal(positionals[0].is_required_set(), true);
        assert.equal(positionals[1].get_id(), "specification_file");
        assert.equal(positionals[1].is_required_set(), false);

        let options = btest.get_arguments().filter((a) -> {
            !a.is_positional() && !a.is_hide_set()
        });
        assert.is_true(
            options.some((a) -> { a.get_long() == "help" && a.get_short() == "h" }),
        );
        assert.is_true(options.some((a) -> {
            a.get_long() == "width" && a.get_default_values() == ["1024"] && a.takes_values()
        }));
        assert.is_true(options.some((a) -> {
            a.get_long() == "headless" && !a.takes_values() && !action_takes_values(a.get_action())
        }));

        // Walk `terminal -> test` positional num_args for `[COMMAND]...`
        let terminal = cli.find_subcommand("terminal") ?? baml.sys.panic("missing terminal");
        let ttest = terminal.find_subcommand("test") ?? baml.sys.panic("missing terminal test");
        let cmd_arg = ttest.find_argument("command") ?? baml.sys.panic("missing command arg");
        assert.is_true(cmd_arg.is_positional());
        assert.is_true(cmd_arg.get_num_args().max_values() > 1);

        // Walk `skill -> show` possible values like tests/skill.rs does.
        let skill = cli.find_subcommand("skill") ?? baml.sys.panic("missing skill");
        let show = skill.find_subcommand("show") ?? baml.sys.panic("missing skill show");
        let topic = show.find_argument("topic") ?? baml.sys.panic("missing topic");
        let topics = topic.get_possible_values().map((v) -> { v.get_name() });
        assert.equal(topics, [
            "fuzzing",
            "investigating-failures",
            "writing-specifications",
        ])
    }

    test "ArgMatches helpers: get_one_required, get_int/get_float absent and invalid" {
        let cmd = Command.new("app")
            .arg(Arg.new("name").long("name"))
            .arg(Arg.new("num").long("num"));
        let m = cmd.try_get_matches_from(["app", "--num", "not-a-number"]);
        assert.equal(m.get_int("name"), null);
        assert.equal(m.get_float("name"), null);

        let missing_threw = false;
        let _ = m.get_one_required("name") catch (e) {
            baml.errors.InvalidArgument => {
                missing_threw = true;
                ""
            },
        };
        assert.is_true(missing_threw);

        let parse_threw = false;
        let _ = m.get_int("num") catch (e) {
            baml.errors.ParseError => {
                parse_threw = true;
                null
            },
        };
        assert.is_true(parse_threw);

        let m2 = cmd.try_get_matches_from(["app", "--name", "alice"]);
        assert.equal(m2.get_one_required("name"), "alice")
    }

    test "ValueRange and PossibleValue API methods" {
        let exact = ValueRange.exact(2);
        assert.equal(exact.min_values(), 2);
        assert.equal(exact.max_values(), 2);
        assert.equal(exact.is_unbounded(), false);
        assert.equal(exact.contains(2), true);
        assert.equal(exact.contains(1), false);

        let bounded = ValueRange.range(1, 3);
        assert.equal(bounded.contains(1), true);
        assert.equal(bounded.contains(3), true);
        assert.equal(bounded.contains(4), false);

        let unbounded = ValueRange.at_least(0);
        assert.equal(unbounded.is_unbounded(), true);
        assert.equal(unbounded.contains(0), true);
        assert.equal(unbounded.contains(100), true);

        let pv = PossibleValue.new("fast").help("Fast mode").alias("f");
        assert.equal(pv.get_name(), "fast");
        assert.equal(pv.get_help(), "Fast mode");
        assert.equal(pv.is_hide_set(), false);
        assert.is_true(pv.matches("f", false))
    }

    test "ValueParsers int_parser, non_negative_int, and possible_values standalone" {
        let int_p = ValueParsers.int_parser();
        assert.equal((int_p)("-42"), "-42");

        let nn_p = ValueParsers.non_negative_int();
        assert.equal((nn_p)("0"), "0");
        let neg_err = false;
        let _ = (nn_p)("-1") catch (e) {
            ValueParseError => {
                neg_err = true;
                ""
            },
        };
        assert.is_true(neg_err);

        let pv_p = ValueParsers.possible_values(["red", "blue"], ignore_case = true);
        assert.equal((pv_p)("BLUE"), "blue")
    }

    test "short flag cluster ending in -h displays short help" {
        let cmd = Command.new("app").arg(Arg.new("verbose").short("v").action(ArgAction.Count));
        let e = expect_parse_error(cmd, ["app", "-vh"]);
        assert.equal(e.kind, ParseErrorKind.DisplayHelp);
        assert.equal(e.exit_code(), 0);
        assert.contains(e.to_string(), "Usage: app [OPTIONS]")
    }

    test "help subcommand with no args and help help" {
        let cli = build_bombadil_cli();
        let e1 = expect_parse_error(cli, ["bombadil", "help"]);
        assert.equal(e1.kind, ParseErrorKind.DisplayHelp);
        assert.contains(e1.message, "Usage: bombadil <COMMAND>");

        let e2 = expect_parse_error(cli, ["bombadil", "help", "help"]);
        assert.equal(e2.kind, ParseErrorKind.DisplayHelp);
        assert.contains(e2.message, "Usage: bombadil help")
    }

    test "unknown long and short arguments include usage and --help hint" {
        let cmd = Command.new("app")
            .arg(Arg.new("trace").long("trace").required(true))
            .arg(Arg.new("verbose").short("v").action(ArgAction.SetTrue));
        let e1 = expect_parse_error(cmd, ["app", "--nope"]);
        assert.equal(e1.kind, ParseErrorKind.UnknownArgument);
        assert.contains(e1.message, "unexpected argument '--nope' found");
        assert.contains(e1.message, "Usage: app [OPTIONS] --trace <TRACE>");
        assert.contains(e1.message, "For more information, try '--help'.");

        let e2 = expect_parse_error(cmd, ["app", "-z"]);
        assert.equal(e2.kind, ParseErrorKind.UnknownArgument);
        assert.contains(e2.message, "unexpected argument '-z' found")
    }

    test "conflict triggered between CLI flag and env variable" {
        let cmd = Command.new("app")
            .arg(Arg.new("a").long("a").conflicts_with("b"))
            .arg(Arg.new("b").long("b").env("APP_B"));
        let e = expect_parse_error(cmd, ["app", "--a", "1"], env_vars = { "APP_B": "2" });
        assert.equal(e.kind, ParseErrorKind.ArgumentConflict)
    }

    test "long_help rendered for --help while short help rendered for -h" {
        let cmd = Command.new("app").arg(
            Arg.new("mode")
                .long("mode")
                .help("Short mode description")
                .long_help("Detailed mode description\n\nSecond paragraph."),
        );
        let short_h = cmd.render_help();
        assert.contains(short_h, "Short mode description");
        assert.is_true(!short_h.includes("Second paragraph."));

        let long_h = cmd.render_long_help();
        assert.contains(long_h, "Detailed mode description");
        assert.contains(long_h, "Second paragraph.")
    }
}
