// Bombadil CLI library root: `cli_command()`, `run_cli()`, and re-exports
// for `apps/cli_reference`. Port of `lib/bombadil-cli/src/lib.rs` and `src/main.rs`.

const VERSION: string = "0.8.1";

/// Builds the full `bombadil` CLI command tree (matching `bombadil_cli::Cli::command()`
/// in Rust, introspected by `apps/cli_reference`).
function cli_command() -> clap.Command throws never {
    clap.Command.new("bombadil")
        .version(VERSION)
        .about("Property-based testing for web UIs")
        .subcommand_required(true)
        .subcommand(root.browser.browser_command())
        .subcommand(root.external.external_command())
        .subcommand(root.terminal.terminal_command())
        .subcommand(root.trace.trace_command())
        .subcommand(root.skill.skill_command())
        .build()
}

/// Normalizes `args` before CLI parsing (ensuring argv[0] is present).
function preprocess_terminal_args(args: string[]) -> string[] throws never {
    if (args.length() == 0) {
        return ["bombadil"];
    }
    [...args]
}

/// Runs the Bombadil CLI with `args` (argv[0] = program name) and returns the
/// process exit code:
/// - `0`: `--help`, `--version`, or passing subcommand
/// - `1`: CLI usage error, missing file, stall, or runtime/driver error
/// - `2`: property violation detected
function run_cli(args: string[]) -> int throws never {
    let argv = preprocess_terminal_args(args);
    let cmd = cli_command();
    let matches = cmd.try_get_matches_from(argv) catch (e) {
        let pe: clap.ParseError => {
            pe.print();
            // clap exits with 2 on usage errors by default, which collides with
            // the documented exit code for property violations. Use 1 instead,
            // keeping 0 for --help and --version.
            return if (pe.use_stderr()) { 1 } else { 0 };
        },
    };
    dispatch_matches(matches)
}

/// Dispatches parsed top-level `clap.ArgMatches` to the matching subcommand.
function dispatch_matches(matches: clap.ArgMatches) -> int throws never {
    let sub = matches.subcommand() ?? {
        baml.io.eprintln("Error: missing subcommand");
        return 1;
    };
    match (sub.name) {
        "browser" => root.browser.run_matches(sub.matches),
        "external" => root.external.run_matches(sub.matches),
        "terminal" => root.terminal.run_matches(sub.matches),
        "trace" => _run_trace(sub.matches),
        "skill" => _run_skill(sub.matches),
        _ => {
            baml.io.eprintln(`Error: unknown subcommand '${sub.name}'`);
            1
        },
    }
}

function _run_trace(matches: clap.ArgMatches) -> int throws never {
    {
        let trace_args = root.trace.args_from_matches(matches);
        root.trace.run(trace_args);
        0
    } catch (e) {
        let te: root.trace.TraceCliError => {
            baml.io.eprintln(`Error: ${te.to_string()}`);
            1
        },
    }
}

function _run_skill(matches: clap.ArgMatches) -> int throws never {
    {
        root.skill.run_matches(matches);
        0
    } catch (e) {
        let se: root.skill.SkillError => {
            baml.io.eprintln(`Error: ${se.to_string()}`);
            1
        },
    }
}

// ---------------------------------------------------------------------------
// CLI & Integration Tests (including `tests/skill.rs` and exit-code parity)
// ---------------------------------------------------------------------------

function _extract_skill_topics_from_cli() -> string[] throws never {
    let cmd = cli_command();
    let skill_sub = cmd.find_subcommand("skill") ?? baml.sys.panic("missing skill subcommand");
    let show_sub = skill_sub.find_subcommand("show") ?? baml.sys.panic("missing show subcommand");
    let topic_arg = show_sub.get_arguments().find((a) -> {
        a.get_id() == "topic"
    }) ?? baml.sys.panic("missing topic arg");
    topic_arg.get_possible_values().map((v) -> { v.get_name() })
}

function _split_whitespace(line: string) -> string[] throws never {
    line.replace_all("\t", " ").split(" ").filter((s) -> {
        !s.is_empty()
    })
}

/// Checks every `bombadil ...` whole-line example and inline `bombadil skill ...`
/// backtick command in `text` parses cleanly against `cli_command()`.
function _check_skill_commands(source: string, text: string) -> void throws never {
    let commands: string[] = [];
    for (let line in text.split("\n")) {
        if (line.starts_with("bombadil ")) {
            commands.push(line);
        }
    }
    let backtick_parts = text.split("`");
    let i = 1;
    while (i < backtick_parts.length()) {
        let code = backtick_parts[i];
        if (code.starts_with("bombadil skill")) {
            commands.push(code);
        }
        i += 2;
    }
    for (let command in commands) {
        let words = _split_whitespace(command);
        let cmd = cli_command();
        let _ = cmd.try_get_matches_from(words) catch (e) {
            let pe: clap.ParseError => baml.sys.panic(
                `invalid command in ${source}: ${command}\n${pe.to_string()}`,
            ),
        };
    }
}

testset "cli" {
    test "guides_and_stubs_name_valid_commands" {
        let topics = _extract_skill_topics_from_cli();
        assert.equal(topics, [
            "fuzzing",
            "investigating-failures",
            "writing-specifications",
        ]);
        // Default `skill show` matches `skill show fuzzing`.
        let show_default = root.skill.run_matches_to_string(
            root.skill.skill_command().try_get_matches_from([
                "skill",
                "show",
            ]),
            root.skill.SkillContext.system(),
        );
        let show_fuzz = root.skill.show_guide("fuzzing");
        assert.equal(show_default, show_fuzz);

        let titles: map<string, bool> = {};
        for (let topic in topics) {
            let guide = root.skill.show_guide(topic);
            let title = guide.split("\n").at(0) ?? "";
            assert.is_true(title.starts_with("# "));
            assert.is_true(!titles.has(title));
            titles.set(title, true);
            _check_skill_commands(topic, guide);
        }

        let routed: map<string, bool> = {};
        for (let spec in root.skill.all_skills()) {
            assert.is_true(spec.stub.includes(`\nname: ${spec.name}\n`));
            assert.is_true(spec.stub.includes(root.skill.MARKER));
            _check_skill_commands(spec.name, spec.stub);
            for (let t in topics) {
                let command = `bombadil skill show ${t}`;
                if (spec.stub.includes(`${command}\``) || spec.stub.includes(`${command}\n`)) {
                    routed.set(t, true);
                }
            }
        }
        for (let t in topics) {
            assert.is_true(routed.has(t));
        }
        assert.equal(routed.length(), topics.length())
    }

    test "cli_command_exposes_expected_subcommand_tree_for_cli_reference" {
        let non_help = (c: clap.Command) -> string[] {
            c
                .get_subcommands()
                .map((s) -> { s.get_name() })
                .filter((name) -> { name != "help" })
        };
        let cmd = cli_command();
        assert.equal(cmd.get_name(), "bombadil");
        assert.equal(non_help(cmd), [
            "browser",
            "external",
            "terminal",
            "trace",
            "skill",
        ]);

        let browser = cmd.find_subcommand("browser") ?? baml.sys.panic("missing browser");
        assert.equal(non_help(browser), [
            "test",
            "test-external",
            "fuzz",
            "shrink",
            "inspect",
        ]);
        // Subcommands with examples must have after_help starting with "Examples:" for cli_reference.
        for (let sub_name in ["test", "test-external", "shrink", "inspect"]) {
            let sub = browser.find_subcommand(sub_name) ?? baml.sys.panic(sub_name);
            let after = sub.get_after_help() ?? "";
            assert.is_true(after.starts_with("Examples:"));
        }

        let external = cmd.find_subcommand("external") ?? baml.sys.panic("missing external");
        assert.equal(non_help(external), ["test", "fuzz", "shrink"]);
        let ext_test = external.find_subcommand("test") ?? baml.sys.panic("missing external test");
        assert.is_true((ext_test.get_after_help() ?? "").starts_with("Examples:"));

        let terminal = cmd.find_subcommand("terminal") ?? baml.sys.panic("missing terminal");
        assert.equal(non_help(terminal), ["test", "shrink", "fuzz"]);
        for (let sub_name in ["test", "shrink"]) {
            let sub = terminal.find_subcommand(sub_name) ?? baml.sys.panic(sub_name);
            let after = sub.get_after_help() ?? "";
            assert.is_true(after.starts_with("Examples:"));
        }

        let trace = cmd.find_subcommand("trace") ?? baml.sys.panic("missing trace");
        assert.equal(
            trace.get_about(),
            "Show the states of a binary trace file (any filename)",
        );
        assert.equal(trace.get_positionals().length(), 1);

        let skill = cmd.find_subcommand("skill") ?? baml.sys.panic("missing skill");
        assert.equal(non_help(skill), ["setup", "status", "remove", "show"])
    }

    test "exit_code_parity_for_help_version_usage_and_errors" {
        assert.equal(run_cli(["bombadil", "--help"]), 0);
        assert.equal(run_cli(["bombadil", "--version"]), 0);
        assert.equal(run_cli(["bombadil", "browser", "--help"]), 0);
        assert.equal(run_cli(["bombadil", "external", "--help"]), 0);
        assert.equal(run_cli(["bombadil", "terminal", "--help"]), 0);
        assert.equal(run_cli(["bombadil", "trace", "--help"]), 0);
        assert.equal(run_cli(["bombadil", "skill", "--help"]), 0);
        assert.equal(run_cli(["bombadil", "skill", "show"]), 0);

        // Usage errors MUST exit 1 (never 2, which is reserved for property violations).
        assert.equal(run_cli(["bombadil"]), 1);
        assert.equal(run_cli(["bombadil", "--no-such-flag"]), 1);
        assert.equal(
            run_cli([
                "bombadil",
                "terminal",
                "test",
                "--no-such-flag",
                "--",
                "cat",
            ]),
            1,
        );
        assert.equal(
            run_cli([
                "bombadil",
                "browser",
                "test",
                "--reproduce",
                "trace.bin",
                "--time-limit",
                "5s",
                "https://example.com",
            ]),
            1,
        );
        assert.equal(
            run_cli([
                "bombadil",
                "browser",
                "test",
                "--reproduce",
                "trace.bin",
                "--exit-on-violation",
                "https://example.com",
            ]),
            1,
        );
        // Runtime error on missing trace file exits 1.
        assert.equal(
            run_cli(["bombadil", "trace", "/nonexistent/bombadil-trace.bin"]),
            1,
        );
        // Missing spec file on terminal test exits 1.
        assert.equal(
            run_cli([
                "bombadil",
                "terminal",
                "test",
                "--specification",
                "/nonexistent/missing-spec.ts",
                "--",
                "cat",
            ]),
            1,
        )
    }
}
