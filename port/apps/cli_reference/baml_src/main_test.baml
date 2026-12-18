/// Comprehensive unit and integration tests for `cli_reference`.

/// Extracts all `### ...` command section headings in order from rendered Markdown.
function _command_headings(markdown: string) -> string[] throws never {
    markdown.lines().filter((line) -> {
        line.starts_with("### ")
    })
}

testset "cli_args" {
    test "parses_driver_option_and_rejects_missing" {
        let parsed = Args.try_parse_from(["cli-reference", "--driver", "browser"]);
        assert.equal(parsed.driver, "browser");

        let parsed_eq = Args.try_parse_from(["cli-reference", "--driver=terminal"]);
        assert.equal(parsed_eq.driver, "terminal");

        let missing_err = {
            let _ = Args.try_parse_from(["cli-reference"]);
            null
        } catch (e) {
            let pe: clap.ParseError => pe,
        };
        assert.not_null(missing_err);
        if let pe: clap.ParseError = missing_err {
            assert.is_true(pe.use_stderr());
        }

        let help_err = {
            let _ = Args.try_parse_from(["cli-reference", "--help"]);
            null
        } catch (e) {
            let pe: clap.ParseError => pe,
        };
        assert.not_null(help_err);
        if let pe: clap.ParseError = help_err {
            assert.is_true(!pe.use_stderr());
            assert.contains(pe.to_string(), "--driver");
        }
    }
}

testset "text_helpers" {
    test "punctuate_handles_empty_plain_and_existing_punctuation" {
        assert.equal(punctuate(""), "");
        assert.equal(punctuate("Run a test"), "Run a test.");
        assert.equal(punctuate("Already done."), "Already done.");
        assert.equal(punctuate("Watch out!"), "Watch out!");
        assert.equal(punctuate("Ready?"), "Ready?");
        assert.equal(punctuate("Options:"), "Options:")
    }

    test "rejoin_lines_collapses_whitespace_runs" {
        assert.equal(rejoin_lines(""), "");
        assert.equal(rejoin_lines("   \n\t\r\n  "), "");
        assert.equal(
            rejoin_lines("  hello\n   world\t\tfoo  \r\n  bar "),
            "hello world foo bar",
        )
    }

    test "dedent_strips_surrounding_blank_lines_and_shared_indent" {
        assert.equal(dedent(""), "");
        assert.equal(dedent("   \n\n  \t  \n"), "");
        assert.equal(
            dedent("\n    # First   \n    cmd --flag  \n  \n      nested\n\n"),
            "# First\ncmd --flag\n\n  nested",
        )
    }
}

testset "arg_formatting" {
    test "positional_name_covers_required_optional_custom_and_multi" {
        let req = clap.Arg.new("origin").required(true);
        assert.equal(positional_name(req), "<ORIGIN>");

        let opt = clap.Arg.new("spec").value_name("SPEC_FILE");
        assert.equal(positional_name(opt), "[SPEC_FILE]");

        let multi_names = clap.Arg.new("pair").required(true).value_names([
            "SRC",
            "DST",
        ]);
        assert.equal(positional_name(multi_names), "<SRC DST>");

        let req_many = clap.Arg.new("files").required(true).num_args(
            clap.ValueRange.at_least(1),
        );
        assert.equal(positional_name(req_many), "<FILES>...");

        let opt_many = clap.Arg.new("command").trailing_var_arg(true).num_args(
            clap.ValueRange.at_least(0),
        );
        assert.equal(positional_name(opt_many), "[COMMAND]...")
    }

    test "option_name_covers_short_long_flags_and_value_options" {
        let short_flag = clap.Arg.new("v").short("v").action(clap.ArgAction.SetTrue);
        assert.equal(option_name(short_flag), "-v");

        let long_flag = clap.Arg.new("headless")
            .long("headless")
            .action(clap.ArgAction.SetTrue);
        assert.equal(option_name(long_flag), "--headless");

        let both_help = clap.Arg.new("help")
            .short("h")
            .long("help")
            .action(clap.ArgAction.Help);
        assert.equal(option_name(both_help), "-h, --help");

        let count_flag = clap.Arg.new("verbose")
            .short("v")
            .long("verbose")
            .action(clap.ArgAction.Count);
        assert.equal(option_name(count_flag), "-v, --verbose");

        let default_val_name = clap.Arg.new("width").long("width");
        assert.equal(option_name(default_val_name), "--width <WIDTH>");

        let custom_val = clap.Arg.new("header")
            .short("H")
            .long("header")
            .value_name("KEY=VALUE")
            .action(clap.ArgAction.Append);
        assert.equal(option_name(custom_val), "-H, --header <KEY=VALUE>")
    }

    test "arg_default_and_help_respect_actions_and_paragraphs" {
        let bool_flag = clap.Arg.new("flag")
            .long("flag")
            .action(clap.ArgAction.SetTrue)
            .default_value("false");
        assert.equal(arg_default(bool_flag), null);

        let no_default = clap.Arg.new("out").long("out");
        assert.equal(arg_default(no_default), null);

        let single_default = clap.Arg.new("port").long("port").default_value("1073");
        assert.equal(arg_default(single_default), "1073");

        let multi_default = clap.Arg.new("items")
            .long("item")
            .action(clap.ArgAction.Append)
            .default_values(["files", "inline"]);
        assert.equal(arg_default(multi_default), "files,inline");

        let no_help = clap.Arg.new("bare").long("bare");
        assert.equal(arg_help(no_help), []);

        let long_overrides = clap.Arg.new("mode")
            .long("mode")
            .help("Short help")
            .long_help("First\nline of paragraph\n\nSecond paragraph?\n\n   ");
        assert.equal(arg_help(long_overrides), [
            "First line of paragraph.",
            "Second paragraph?",
        ])
    }

    test "render_definition_formats_zero_one_and_multi_paragraphs_for_pandoc" {
        let bare = clap.Arg.new("bare")
            .long("bare")
            .action(clap.ArgAction.SetTrue);
        assert.equal(render_definition("--bare", bare), "`--bare`\n:   \n\n");

        let single_help = clap.Arg.new("headless")
            .long("headless")
            .action(clap.ArgAction.SetTrue)
            .help("Run without a window");
        assert.equal(
            render_definition("--headless", single_help),
            "`--headless`\n:   Run without a window.\n\n",
        );

        let default_only = clap.Arg.new("time_limit_fuzz")
            .long("time-limit-fuzz")
            .default_value("5m");
        assert.equal(
            render_definition("--time-limit-fuzz <TIME_LIMIT_FUZZ>", default_only),
            "`--time-limit-fuzz <TIME_LIMIT_FUZZ>`\n:   Default: `5m`\n\n",
        );

        let help_and_default = clap.Arg.new("port")
            .long("port")
            .default_value("1073")
            .help("Port to bind");
        assert.equal(
            render_definition("--port <PORT>", help_and_default),
            "`--port <PORT>`\n\n:   Port to bind.\n\n    Default: `1073`\n\n",
        );

        let multi_para = clap.Arg.new("mode")
            .long("mode")
            .default_value("auto")
            .long_help("First paragraph\n\nSecond paragraph:");
        assert.equal(
            render_definition("--mode <MODE>", multi_para),
            "`--mode <MODE>`\n\n:   First paragraph.\n\n    Second paragraph:\n\n    Default: `auto`\n\n",
        )
    }
}

testset "examples_rendering" {
    test "render_examples_formats_comments_multiline_code_and_bare_snippets" {
        let input = "# First line\n# second line.\ntool run https://example.com\n\n## Start server:\nserver --port 9222\ntool connect http://localhost:9222\n\ntool bare-only";
        let rendered = render_examples(input);
        let expected = "First line second line:\n\n```bash\ntool run https://example.com\n```\n\nStart server:\n\n```bash\nserver --port 9222\ntool connect http://localhost:9222\n```\n\n```bash\ntool bare-only\n```\n\n";
        assert.equal(rendered, expected)
    }

    test "render_examples_throws_when_code_lines_are_missing" {
        let bare_err = {
            let _ = render_examples("# Only a comment");
            null
        } catch (e) {
            let err: ExampleWithoutCodeError => err,
        };
        assert.not_null(bare_err);
        if let err: ExampleWithoutCodeError = bare_err {
            assert.equal(
                err.to_string(),
                "example without code: \"# Only a comment\"",
            );
        }

        let pathed_err = {
            let _ = render_examples("", command_path = "bombadil demo");
            null
        } catch (e) {
            let err: ExampleWithoutCodeError => err,
        };
        assert.not_null(pathed_err);
        if let err: ExampleWithoutCodeError = pathed_err {
            assert.equal(err.to_string(), "bombadil demo: example without code: \"\"");
        }
    }
}

testset "command_and_tree_rendering" {
    test "render_command_full_section_and_hidden_arg_filtering" {
        let cmd = clap.Command.new("run")
            .about("Short about")
            .long_about("Detailed\ndescription")
            .arg(clap.Arg.new("target").required(true).help("Target URL"))
            .arg(
                clap.Arg.new("secret_pos")
                    .hide(true)
                    .help("Should not appear"),
            )
            .arg(
                clap.Arg.new("mode")
                    .short("m")
                    .long("mode")
                    .env("APP_MODE")
                    .possible_value_names(["fast", "slow"])
                    .default_value("fast")
                    .help("Execution mode"),
            )
            .arg(
                clap.Arg.new("internal_flag")
                    .long("internal")
                    .action(clap.ArgAction.SetTrue)
                    .hide(true),
            )
            .after_help(
                "Examples:\n  # Run fast.\n  app web run --mode fast https://example.com\n",
            );

        let rendered = render_command(["app", "web", "run"], cmd);
        let expected = "### app web run\n\nDetailed description.\n\n`app` `web` `run` [`[OPTIONS]`](#options-web-run) [`<TARGET>`](#arguments-web-run)\n\n#### Arguments {#arguments-web-run}\n\n`<TARGET>`\n:   Target URL.\n\n#### Options {#options-web-run}\n\n`-m, --mode <MODE>`\n\n:   Execution mode.\n\n    Default: `fast`\n\n#### Examples {#examples-web-run}\n\nRun fast:\n\n```bash\napp web run --mode fast https://example.com\n```\n\n";
        assert.equal(rendered, expected);
        assert.is_true(!rendered.includes("secret_pos"));
        assert.is_true(!rendered.includes("internal"))
    }

    test "render_command_without_options_arguments_or_about" {
        let cmd = clap.Command.new("ping").disable_help_flag(true);
        let rendered = render_command(["app", "ping"], cmd);
        assert.equal(rendered, "### app ping\n\n`app` `ping`\n\n")
    }

    test "render_command_rejects_after_help_without_examples_prefix" {
        let cmd = clap.Command.new("broken").after_help("Note: not examples");
        let err = {
            let _ = render_command(["app", "broken"], cmd);
            null
        } catch (e) {
            let e2: InvalidAfterHelpError => e2,
        };
        assert.not_null(err);
        if let e2: InvalidAfterHelpError = err {
            assert.equal(
                e2.to_string(),
                "after_help of `app broken` must start with \"Examples:\"",
            );
        }
    }

    test "generate_reference_walks_nested_groups_skips_hidden_and_appends_shared_leaves" {
        let root_cmd = clap.Command.new("tool")
            .subcommand(
                clap.Command.new("drv")
                    .subcommand(
                        clap.Command.new("group")
                            .subcommand(clap.Command.new("deep").about("Deep leaf"))
                            .subcommand(clap.Command.new("secret").hide(true).about("Hidden")),
                    )
                    .subcommand(clap.Command.new("flat").about("Flat leaf")),
            )
            .subcommand(
                clap.Command.new("other").subcommand(clap.Command.new("sub").about("Other driver")),
            )
            .subcommand(clap.Command.new("shared").about("Shared leaf"))
            .subcommand(
                clap.Command.new("hidden-top")
                    .hide(true)
                    .about("Hidden leaf"),
            );

        let rendered = generate_reference(root_cmd, "drv");
        assert.equal(_command_headings(rendered), [
            "### tool drv group deep",
            "### tool drv flat",
            "### tool shared",
        ]);
        assert.contains(rendered, "[`[OPTIONS]`](#options-drv-group-deep)");
        assert.contains(rendered, "#### Options {#options-shared}");
        assert.contains(rendered, "`-h, --help`\n:   Print help.\n\n");
        assert.is_true(!rendered.includes("secret"));
        assert.is_true(!rendered.includes("hidden-top"));
        assert.is_true(!rendered.includes("tool other"));
        assert.is_true(!rendered.includes("### tool help"))
    }

    test "generate_reference_throws_on_unknown_driver" {
        let root_cmd = clap.Command.new("tool").subcommand(clap.Command.new("drv"));
        let err = {
            let _ = generate_reference(root_cmd, "missing");
            null
        } catch (e) {
            let e2: UnknownDriverError => e2,
        };
        assert.not_null(err);
        if let e2: UnknownDriverError = err {
            assert.equal(e2.to_string(), "no such driver: missing");
        }
    }
}

testset "bombadil_cli_integration" {
    test "renders_browser_driver_reference_with_shared_trace" {
        let md = generate_bombadil_reference("browser");
        assert.equal(_command_headings(md), [
            "### bombadil browser test",
            "### bombadil browser test-external",
            "### bombadil browser fuzz",
            "### bombadil browser shrink",
            "### bombadil browser inspect",
            "### bombadil trace",
        ]);

        // Usage lines & anchor links.
        assert.contains(
            md,
            "`bombadil` `browser` `test` [`[OPTIONS]`](#options-browser-test) [`<ORIGIN>`](#arguments-browser-test) [`[SPECIFICATION_FILE]`](#arguments-browser-test)",
        );
        assert.contains(md, "#### Arguments {#arguments-browser-test}");
        assert.contains(md, "#### Options {#options-browser-test}");
        assert.contains(md, "#### Examples {#examples-browser-test}");

        // Options, custom value names, defaults, and Pandoc multi-paragraph spacing.
        assert.contains(
            md,
            "`--width <WIDTH>`\n\n:   Browser viewport width in pixels.\n\n    Default: `1024`\n\n",
        );
        assert.contains(md, "`--header <KEY=VALUE>`");
        assert.contains(md, "`--cookie <SET-COOKIE>`");
        assert.contains(md, "`--allow-url <MATCH_PATTERN>`");
        assert.contains(md, "`--chrome-variant <CHROME_VARIANT>`");
        assert.contains(md, "    Default: `full`\n\n");
        assert.contains(
            md,
            "`--time-limit-fuzz <TIME_LIMIT_FUZZ>`\n:   Default: `5m`\n\n",
        );
        assert.contains(
            md,
            "`--port <PORT>`\n\n:   Port to bind the inspect server to.\n\n    Default: `1073`\n\n",
        );
        assert.contains(md, "`-h, --help`\n:   Print help.\n\n");

        // Rendered bash examples.
        assert.contains(
            md,
            "Test a website using the default specification:\n\n```bash\nbombadil browser test https://example.com\n```\n\n",
        );
        assert.contains(
            md,
            "```bash\nchromium --remote-debugging-port=9222 https://example.com\nbombadil browser test-external --remote-debugger http://localhost:9222 https://example.com\n```\n\n",
        );

        // Shared `bombadil trace` command appears at the end; other drivers do not.
        assert.contains(
            md,
            "`bombadil` `trace` [`[OPTIONS]`](#options-trace) [`<TRACE_PATH>`](#arguments-trace)",
        );
        assert.contains(md, "`--state <INDEX|START..END>`");
        assert.is_true(!md.includes("### bombadil terminal"));
        assert.is_true(!md.includes("### bombadil skill"))
    }

    test "renders_terminal_driver_reference_with_shared_trace" {
        let md = generate_bombadil_reference("terminal");
        assert.equal(_command_headings(md), [
            "### bombadil terminal test",
            "### bombadil terminal shrink",
            "### bombadil terminal fuzz",
            "### bombadil trace",
        ]);

        // Variadic trailing positional `[COMMAND]...`.
        assert.contains(
            md,
            "`bombadil` `terminal` `test` [`[OPTIONS]`](#options-terminal-test) [`[COMMAND]...`](#arguments-terminal-test)",
        );
        assert.contains(
            md,
            "`[COMMAND]...`\n:   The command to run as the system under test.",
        );
        assert.contains(
            md,
            "`--columns <COLUMNS>`\n\n:   Terminal columns at startup.\n\n    Default: `100`\n\n",
        );
        assert.contains(
            md,
            "`--rows <ROWS>`\n\n:   Terminal rows at startup.\n\n    Default: `40`\n\n",
        );
        assert.contains(md, "`--quiescence-timeout-ms <QUIESCENCE_TIMEOUT_MS>`");
        assert.contains(md, "    Default: `5`\n\n");
        assert.contains(
            md,
            "Test a program using the default specification:\n\n```bash\nbombadil terminal test my-tui --arg value\n```\n\n",
        );
        assert.is_true(!md.includes("### bombadil browser"))
    }

    test "renders_external_driver_reference_with_shared_trace" {
        let md = generate_bombadil_reference("external");
        assert.equal(_command_headings(md), [
            "### bombadil external test",
            "### bombadil external fuzz",
            "### bombadil external shrink",
            "### bombadil trace",
        ]);
        assert.contains(
            md,
            "`bombadil` `external` `test` [`[OPTIONS]`](#options-external-test) [`<COMMAND>...`](#arguments-external-test)",
        );
        assert.contains(md, "`--specification <SPECIFICATION_FILE>`");
        assert.contains(
            md,
            "Test an app through its driver, which Bombadil starts as a child process:\n\n```bash\nbombadil external test --specification app.spec.ts -- ./my-driver --device emulator-5554\n```\n\n",
        );
        assert.is_true(!md.includes("### bombadil browser"));
        assert.is_true(!md.includes("### bombadil terminal"))
    }

    test "renders_skill_driver_reference_with_long_about_and_shared_trace" {
        let md = generate_bombadil_reference("skill");
        assert.equal(_command_headings(md), [
            "### bombadil skill setup",
            "### bombadil skill status",
            "### bombadil skill remove",
            "### bombadil skill show",
            "### bombadil trace",
        ]);
        // `skill setup` has `long_about`, which takes precedence over `about`.
        assert.contains(
            md,
            "Without --agent, the skills go into the skill directory of each agent whose configuration directory exists.",
        );
        assert.contains(md, "`--agent <AGENT>`");
        assert.contains(md, "`[TOPIC]`\n:   Default: `fuzzing`\n\n")
    }

    test "bombadil_reference_throws_on_unknown_driver" {
        let err = {
            let _ = generate_bombadil_reference("mobile");
            null
        } catch (e) {
            let e2: UnknownDriverError => e2,
        };
        assert.not_null(err);
        if let e2: UnknownDriverError = err {
            assert.equal(e2.to_string(), "no such driver: mobile");
        }
    }
}
