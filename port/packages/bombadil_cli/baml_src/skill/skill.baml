// `bombadil skill`: install/remove/status/show Bombadil's agent skills.
// Port of `lib/bombadil-cli/src/skill.rs`.

/// Every pointer skill carries this metadata key. Its presence marks a file
/// that Bombadil may update or remove.
const MARKER: string = "bombadil-stub:";

class SkillError {
    message: string,

    function new(message: string) -> SkillError throws never {
        SkillError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

enum Agent {
    Claude,
    Codex,
    Copilot,
    Cursor,
    Gemini,
    Opencode,
    Pi,
}

function all_agents() -> Agent[] throws never {
    [
        Agent.Claude,
        Agent.Codex,
        Agent.Copilot,
        Agent.Cursor,
        Agent.Gemini,
        Agent.Opencode,
        Agent.Pi,
    ]
}

function agent_name(agent: Agent) -> string throws never {
    match (agent) {
        Agent.Claude => "claude",
        Agent.Codex => "codex",
        Agent.Copilot => "copilot",
        Agent.Cursor => "cursor",
        Agent.Gemini => "gemini",
        Agent.Opencode => "opencode",
        Agent.Pi => "pi",
    }
}

function parse_agent(name: string) -> Agent throws SkillError {
    match (name.to_lower_case()) {
        "claude" => Agent.Claude,
        "codex" => Agent.Codex,
        "copilot" => Agent.Copilot,
        "cursor" => Agent.Cursor,
        "gemini" => Agent.Gemini,
        "opencode" => Agent.Opencode,
        "pi" => Agent.Pi,
        _ => throw SkillError.new(`unknown agent '${name}'`),
    }
}

/// The skill directory the agent reads, relative to the scope's base.
function agent_skill_dir(agent: Agent) -> string throws never {
    match (agent) {
        Agent.Claude => ".claude/skills",
        _ => ".agents/skills",
    }
}

/// The directory, relative to the home directory, whose presence shows that
/// the agent is installed.
function agent_config_dir(agent: Agent) -> string throws never {
    match (agent) {
        Agent.Claude => ".claude",
        Agent.Codex => ".codex",
        Agent.Copilot => ".copilot",
        Agent.Cursor => ".cursor",
        Agent.Gemini => ".gemini",
        Agent.Opencode => ".config/opencode",
        Agent.Pi => ".pi",
    }
}

class SkillSpec {
    topic: string,
    name: string,
    guide: string,
    stub: string,
}

function all_skills() -> SkillSpec[] throws never {
    [
        SkillSpec {
            topic: "fuzzing",
            name: "fuzzing-with-bombadil",
            guide: GUIDE_FUZZING,
            stub: STUB_FUZZING,
        },
        SkillSpec {
            topic: "investigating-failures",
            name: "investigating-bombadil-failures",
            guide: GUIDE_INVESTIGATING_FAILURES,
            stub: STUB_INVESTIGATING_FAILURES,
        },
        SkillSpec {
            topic: "writing-specifications",
            name: "writing-bombadil-specifications",
            guide: GUIDE_WRITING_SPECIFICATIONS,
            stub: STUB_WRITING_SPECIFICATIONS,
        },
    ]
}

function skill_dirs() -> string[] throws never {
    [".agents/skills", ".claude/skills"]
}

enum State {
    Current,
    Outdated,
    Missing,
    Foreign,
    Unreadable,
}

function state_name(state: State) -> string throws never {
    match (state) {
        State.Current => "current",
        State.Outdated => "outdated",
        State.Missing => "missing",
        State.Foreign => "foreign",
        State.Unreadable => "unreadable",
    }
}

enum Action {
    Install,
    Update,
    Replace,
    Remove,
    Conflict,
    Skip,
}

function action_name(action: Action) -> string throws never {
    match (action) {
        Action.Install => "install",
        Action.Update => "update",
        Action.Replace => "replace",
        Action.Remove => "remove",
        Action.Conflict => "conflict",
        Action.Skip => "skip",
    }
}

class Scope {
    project: bool,
}

class Found {
    agent: Agent,
    found: bool,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws never {
            { "agent": agent_name(self.agent), "found": self.found }
        }
    }
}

class Item {
    path: string,
    agents: Agent[],
    state: State,
    action: Action?,
    expected: string,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws never {
            let agent_names: baml.json.json[] = self.agents.map((a) -> { agent_name(a) });
            let obj: map<string, baml.json.json> = {
                "path": self.path,
                "agents": agent_names,
                "state": state_name(self.state),
            };
            if let act: Action = self.action {
                obj.set("action", action_name(act));
            }
            obj
        }
    }
}

class Report {
    dry_run: bool,
    agents: Found[],
    skills: Item[],

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let agents_json: baml.json.json[] = self.agents.map((f) -> { baml.json.from(f) });
            let skills_json: baml.json.json[] = self.skills.map((it) -> { baml.json.from(it) });
            {
                "dry_run": self.dry_run,
                "agents": agents_json,
                "skills": skills_json,
            }
        }
    }
}

class SkillContext {
    home_override: string?,
    cwd_override: string?,

    function system() -> SkillContext throws never {
        SkillContext {
            home_override: null,
            cwd_override: null,
        }
    }
}

function _scope_arg() -> clap.Arg throws never {
    clap.Arg.new("project")
        .long("project")
        .action(clap.ArgAction.SetTrue)
        .help("Use the current directory instead of your home directory")
}

function _agent_arg() -> clap.Arg throws never {
    let names = all_agents().map((a) -> { agent_name(a) });
    clap.Arg.new("agents")
        .long("agent")
        .value_name("AGENT")
        .action(clap.ArgAction.Append)
        .possible_value_names(names)
        .help("Use only AGENT (repeatable)")
}

/// Builds the `bombadil skill` clap subcommand tree.
function skill_command() -> clap.Command throws never {
    let topics = all_skills().map((s) -> { s.topic });
    let setup_cmd = clap.Command.new("setup")
        .about(
            "Install Bombadil's agent skills into the agents found on this machine",
        )
        .long_about(
            "Install Bombadil's agent skills into the agents found on this machine\n\nWithout --agent, the skills go into the skill directory of each agent whose configuration directory exists. If no agent is found, they go into the shared .agents/skills directory that most agents read.",
        )
        .args([
            _scope_arg(),
            _agent_arg(),
            clap.Arg.new("dry_run")
                .long("dry-run")
                .action(clap.ArgAction.SetTrue)
                .help("Report what would change without changing anything"),
            clap.Arg.new("force")
                .long("force")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Replace skills of the same name that Bombadil did not install",
                ),
            clap.Arg.new("json")
                .long("json")
                .action(clap.ArgAction.SetTrue)
                .help("Print the result as JSON"),
        ]);

    let status_cmd = clap.Command.new("status")
        .about(
            "Report whether Bombadil's agent skills are installed and current",
        )
        .args([
            _scope_arg(),
            clap.Arg.new("json")
                .long("json")
                .action(clap.ArgAction.SetTrue)
                .help("Print the report as JSON"),
        ]);

    let remove_cmd = clap.Command.new("remove")
        .about("Remove the agent skills that Bombadil installed")
        .long_about(
            "Remove the agent skills that Bombadil installed\n\nWithout --agent, removes them from every skill directory Bombadil knows, including those of agents that are no longer installed.",
        )
        .args([
            _scope_arg(),
            _agent_arg(),
            clap.Arg.new("dry_run")
                .long("dry-run")
                .action(clap.ArgAction.SetTrue)
                .help("Report what would change without changing anything"),
            clap.Arg.new("json")
                .long("json")
                .action(clap.ArgAction.SetTrue)
                .help("Print the result as JSON"),
        ]);

    let show_cmd = clap.Command.new("show")
        .about("Print the agent guide for this version of Bombadil")
        .arg(
            clap.Arg.new("topic")
                .default_value("fuzzing")
                .possible_value_names(topics),
        );

    clap.Command.new("skill")
        .about("Set up agents to use Bombadil, or print its agent guide")
        .subcommand_required(true)
        .subcommand(setup_cmd)
        .subcommand(status_cmd)
        .subcommand(remove_cmd)
        .subcommand(show_cmd)
}

/// Runs `bombadil skill` from parsed clap matches, writing to stdout.
function run_matches(matches: clap.ArgMatches) -> void throws SkillError {
    let text = run_matches_to_string(matches, SkillContext.system());
    baml.io.print(text);
}

/// Runs `bombadil skill` from parsed clap matches and returns the output string.
function run_matches_to_string(matches: clap.ArgMatches, ctx: SkillContext) -> string
    throws SkillError
{
    let sub = matches.subcommand() ?? throw SkillError.new("missing skill subcommand");
    let sub_m = sub.matches;
    match (sub.name) {
        "show" => {
            let topic = sub_m.get_one("topic") ?? "fuzzing";
            show_guide(topic)
        },
        "status" => {
            let scope = Scope {
                project: sub_m.get_flag("project"),
            };
            let json = sub_m.get_flag("json");
            status(scope, json, ctx)
        },
        "setup" => {
            let scope = Scope {
                project: sub_m.get_flag("project"),
            };
            let agents = _parse_agents(sub_m.get_many("agents"));
            let dry_run = sub_m.get_flag("dry_run");
            let force = sub_m.get_flag("force");
            let json = sub_m.get_flag("json");
            setup(scope, agents, dry_run, force, json, ctx)
        },
        "remove" => {
            let scope = Scope {
                project: sub_m.get_flag("project"),
            };
            let agents = _parse_agents(sub_m.get_many("agents"));
            let dry_run = sub_m.get_flag("dry_run");
            let json = sub_m.get_flag("json");
            remove(scope, agents, dry_run, json, ctx)
        },
        _ => throw SkillError.new(`unknown skill subcommand '${sub.name}'`),
    }
}

function _parse_agents(values: string[]) -> Agent[] throws SkillError {
    let out: Agent[] = [];
    for (let v in values) {
        out.push(parse_agent(v));
    }
    out
}

function show_guide(topic: string) -> string throws SkillError {
    for (let s in all_skills()) {
        if (s.topic == topic) {
            return s.guide;
        }
    }
    throw SkillError.new(`unknown skill topic '${topic}'`);
}

function status(scope: Scope, json: bool, ctx: SkillContext) -> string throws SkillError {
    let report = Report {
        dry_run: false,
        agents: found_agents(ctx),
        skills: collect_items(resolve_base(scope, ctx), skill_dirs()),
    };
    format_report(report, json)
}

function setup(
    scope: Scope,
    agents: Agent[],
    dry_run: bool,
    force: bool,
    json: bool,
    ctx: SkillContext,
) -> string throws SkillError {
    let found = found_agents(ctx);
    let selected = if (agents.length() == 0) {
        found.filter((f) -> { f.found }).map((f) -> { f.agent })
    } else {
        agents
    };
    let dirs = if (selected.length() == 0) {
        [agent_skill_dir(Agent.Codex)]
    } else {
        dirs_for(selected)
    };
    let skills = collect_items(resolve_base(scope, ctx), dirs);
    let conflicts = 0;
    for (let item in skills) {
        let act: Action? = match (item.state) {
            State.Current => null,
            State.Missing => Action.Install,
            State.Outdated => Action.Update,
            State.Foreign | State.Unreadable => if (force) {
                Action.Replace
            } else {
                conflicts += 1;
                Action.Conflict
            },
        };
        item.action = act;
        let writes = match (act) {
            Action.Install | Action.Update | Action.Replace => true,
            _ => false,
        };
        if (writes && !dry_run) {
            let parent = baml.path.parent(item.path)
                ?? throw SkillError.new(`skill file has no parent: ${item.path}`);
            baml.fs.mkdir(parent, baml.fs.MkdirOptions { recursive: true }) catch (e) {
                let io: baml.errors.Io => throw SkillError.new(`creating ${parent}: ${io.message}`),
            };
            baml.fs.write(item.path, item.expected) catch (e) {
                let io: baml.errors.Io =>
                    throw SkillError.new(`writing ${item.path}: ${io.message}`),
            };
        }
    }
    let output = format_report(
        Report {
            dry_run: dry_run,
            agents: found,
            skills: skills,
        },
        json,
    );
    if (conflicts > 0) {
        baml.io.print(output);
        throw SkillError.new(
            `${conflicts} skill(s) were not installed by Bombadil and were left unchanged; pass --force to replace them`,
        );
    }
    output
}

function remove(
    scope: Scope,
    agents: Agent[],
    dry_run: bool,
    json: bool,
    ctx: SkillContext,
) -> string throws SkillError {
    let dirs = if (agents.length() == 0) {
        skill_dirs()
    } else {
        dirs_for(agents)
    };
    let skills = collect_items(resolve_base(scope, ctx), dirs);
    for (let item in skills) {
        let act: Action? = match (item.state) {
            State.Current | State.Outdated => Action.Remove,
            State.Foreign | State.Unreadable => Action.Skip,
            State.Missing => null,
        };
        item.action = act;
        if (act == Action.Remove && !dry_run) {
            baml.fs.remove(item.path) catch (e) {
                let io: baml.errors.Io =>
                    throw SkillError.new(`removing ${item.path}: ${io.message}`),
            };
            // Keep the directory if anything else was put in it.
            if let parent: string = baml.path.parent(item.path) {
                baml.fs.remove_dir(parent) catch (_) {
                    baml.errors.Io => {},
                };
            }
        }
    }
    format_report(
        Report {
            dry_run: dry_run,
            agents: found_agents(ctx),
            skills: skills,
        },
        json,
    )
}

function format_report(report: Report, json: bool) -> string throws SkillError {
    if (json) {
        let val = baml.json.from(report) catch (e) {
            baml.json.SerializationError => throw SkillError.new(e.to_string()),
        };
        let encoded = baml.json.stringify(val, indent = 2) catch (e) {
            baml.json.SerializationError => throw SkillError.new(e.to_string()),
        };
        return `${encoded}\n`;
    }
    format_text_report(report)
}

function format_text_report(report: Report) -> string throws never {
    let found_names: string[] = report.agents.filter((f) -> { f.found }).map((f) -> {
        agent_name(f.agent)
    });
    let header_val = if (found_names.length() == 0) {
        "none"
    } else {
        found_names.join(", ")
    };
    let lines: string[] = [`agents found: ${header_val}`];
    for (let item in report.skills) {
        let label = match (item.action) {
            Action.Conflict => "conflict",
            Action.Skip => "skip",
            let act: Action => if (report.dry_run) {
                `would ${action_name(act)}`
            } else {
                action_name(act)
            },
            null => state_name(item.state),
        };
        let padded = _pad_right(label, 14);
        lines.push(`${padded}  ${item.path}`);
    }
    `${lines.join("\n")}\n`
}

function _pad_right(text: string, width: int) -> string throws never {
    if (text.length() >= width) {
        text
    } else {
        `${text}${" ".repeat(width - text.length())}`
    }
}

/// Agents are found by their configuration directory in the home directory,
/// whatever the scope.
function found_agents(ctx: SkillContext) -> Found[] throws never {
    let home: string? = match (ctx.home_override) {
        let h: string => h,
        null => baml.env.get("HOME") catch (_) {
            baml.errors.Io | baml.errors.ParseError => null,
        },
    };
    all_agents().map((agent) -> {
        let is_found = if let h: string = home {
            let dir = baml.path.join([h, agent_config_dir(agent)]);
            let meta = baml.fs.metadata(dir) catch (_) {
                baml.errors.Io => null,
            };
            match (meta) {
                let m: baml.fs.Metadata => m.is_dir,
                null => false,
            }
        } else {
            false
        };
        Found {
            agent: agent,
            found: is_found,
        }
    })
}

function dirs_for(agents: Agent[]) -> string[] throws never {
    skill_dirs().filter((dir) -> {
        agents.some((a) -> { agent_skill_dir(a) == dir })
    })
}

function resolve_base(scope: Scope, ctx: SkillContext) -> string throws SkillError {
    if (scope.project) {
        if let cwd: string = ctx.cwd_override {
            return cwd;
        }
        return baml.path.absolute(".") catch (e) {
            let io: baml.errors.Io =>
                throw SkillError.new(`reading the current directory: ${io.message}`),
        };
    }
    if let h: string = ctx.home_override {
        return h;
    }
    let env_home = baml.env.get("HOME") catch (e) {
        baml.errors.Io | baml.errors.ParseError =>
            throw SkillError.new(`reading HOME: ${e.to_string()}`),
    };
    env_home ?? throw SkillError.new("HOME is not set")
}

function collect_items(base: string, dirs: string[]) -> Item[] throws never {
    let out: Item[] = [];
    for (let dir in dirs) {
        let agents_for_dir = all_agents().filter((a) -> { agent_skill_dir(a) == dir });
        for (let s in all_skills()) {
            let path = baml.path.join([base, dir, s.name, "SKILL.md"]);
            out.push(Item {
                path: path,
                agents: agents_for_dir,
                state: inspect_skill_state(path, s.stub),
                action: null,
                expected: s.stub,
            });
        }
    }
    out
}

function inspect_skill_state(path: string, expected: string) -> State throws never {
    let content = baml.fs.read(path) catch (e) {
        let io: baml.errors.Io => {
            if (_is_not_found(io)) {
                let parent_exists = if let p: string = baml.path.parent(path) {
                    baml.fs.exists(p) catch (_) {
                        baml.errors.Io => false,
                    }
                } else {
                    false
                };
                return if (parent_exists) {
                    State.Foreign
                } else {
                    State.Missing
                };
            }
            return State.Unreadable;
        },
        baml.errors.ParseError => return State.Unreadable,
    };
    if (content == expected) {
        State.Current
    } else if (content.includes(MARKER)) {
        State.Outdated
    } else {
        State.Foreign
    }
}

function _is_not_found(err: baml.errors.Io) -> bool throws never {
    let lower = err.message.to_lower_case();
    lower.includes("no such file or directory")
        || lower.includes("os error 2)")
        || lower.includes("cannot find the file")
}

// ---------------------------------------------------------------------------
// Tests (port of `lib/bombadil-cli/tests/skill.rs` + unit tests)
// ---------------------------------------------------------------------------

testset "skill" {
    test "show_returns_all_guides_with_default_fuzzing" {
        assert.equal(show_guide("fuzzing"), GUIDE_FUZZING);
        assert.equal(
            show_guide("investigating-failures"),
            GUIDE_INVESTIGATING_FAILURES,
        );
        assert.equal(
            show_guide("writing-specifications"),
            GUIDE_WRITING_SPECIFICATIONS,
        );
        let cmd = skill_command();
        let m = cmd.try_get_matches_from(["skill", "show"]);
        assert.equal(
            run_matches_to_string(m, SkillContext.system()),
            GUIDE_FUZZING,
        )
    }

    test "setup_and_remove_leave_foreign_skills_alone" {
        let home = baml.fs.make_temp_dir("bombadil-skill-test-");
        defer {
            baml.fs.remove_dir_all(home) catch (_) {
                baml.errors.Io => {},
            };
        }
        let ctx = SkillContext {
            home_override: home,
            cwd_override: null,
        };
        let skills = all_skills();
        let first_name = skills[0].name;
        let agents_dir = baml.path.join([home, ".agents/skills"]);
        let claude_dir = baml.path.join([home, ".claude/skills"]);

        baml.fs.mkdir(baml.path.join([home, ".claude"]), baml.fs.MkdirOptions {
            recursive: true,
        });
        baml.fs.mkdir(baml.path.join([home, ".codex"]), baml.fs.MkdirOptions {
            recursive: true,
        });

        // Dry run creates nothing.
        let dry_out = setup(Scope { project: false }, [], true, false, false, ctx);
        assert.contains(dry_out, "agents found: claude, codex");
        assert.contains(dry_out, "would install");
        assert.is_true(!baml.fs.exists(agents_dir));
        assert.is_true(!baml.fs.exists(claude_dir));

        // Outdated copy of ours + foreign skill.
        let outdated = baml.path.join([claude_dir, first_name, "SKILL.md"]);
        baml.fs.mkdir(
            baml.path.join([claude_dir, first_name]),
            baml.fs.MkdirOptions { recursive: true },
        );
        baml.fs.write(outdated, "metadata:\n  bombadil-stub: \"0\"\n");

        let foreign = baml.path.join([agents_dir, first_name, "SKILL.md"]);
        baml.fs.mkdir(
            baml.path.join([agents_dir, first_name]),
            baml.fs.MkdirOptions { recursive: true },
        );
        baml.fs.write(foreign, "someone else's skill");

        // Setup must fail due to conflict, leaving foreign untouched while installing others.
        let conflict_err = {
            let _ = setup(Scope { project: false }, [], false, false, false, ctx);
            ""
        } catch (e) {
            let se: SkillError => se.to_string(),
        };
        assert.contains(conflict_err, "1 skill(s) were not installed by Bombadil");
        assert.equal(baml.fs.read(foreign), "someone else's skill");
        for (let dir in [agents_dir, claude_dir]) {
            for (let s in skills) {
                let p = baml.path.join([dir, s.name, "SKILL.md"]);
                if (p != foreign) {
                    assert.equal(baml.fs.read(p), s.stub);
                }
            }
        }

        // Force replaces foreign skill.
        let force_out = setup(Scope { project: false }, [], false, true, false, ctx);
        assert.contains(force_out, "replace");
        assert.equal(baml.fs.read(foreign), skills[0].stub);

        // Status JSON reports valid JSON with agents and skills.
        let status_json = status(Scope { project: false }, true, ctx);
        let parsed = baml.json.parse(status_json);
        match (parsed) {
            let obj: map<string, baml.json.json> => {
                assert.equal(obj["dry_run"], false);
            },
            _ => assert.is_true(false),
        };

        // Removal keeps foreign skills and directories holding other files.
        baml.fs.write(
            baml.path.join([agents_dir, first_name, "notes.txt"]),
            "mine",
        );
        baml.fs.write(outdated, "someone else's skill");
        let _rem_out = remove(Scope { project: false }, [], false, false, ctx);
        assert.equal(baml.fs.read(outdated), "someone else's skill");
        assert.is_true(
            baml.fs.exists(baml.path.join([agents_dir, first_name, "notes.txt"])),
        );
        assert.is_true(!baml.fs.exists(foreign));
        let idx = 1;
        while (idx < skills.length()) {
            let other = skills[idx].name;
            assert.is_true(!baml.fs.exists(baml.path.join([agents_dir, other])));
            assert.is_true(!baml.fs.exists(baml.path.join([claude_dir, other])));
            idx += 1;
        }
        assert.is_true(true)
    }

    test "directory_without_skill_md_is_foreign" {
        let home = baml.fs.make_temp_dir("bombadil-skill-dir-");
        defer {
            baml.fs.remove_dir_all(home) catch (_) {
                baml.errors.Io => {},
            };
        }
        let dir = baml.path.join([home, ".agents/skills/fuzzing-with-bombadil"]);
        baml.fs.mkdir(dir, baml.fs.MkdirOptions { recursive: true });
        let p = baml.path.join([dir, "SKILL.md"]);
        assert.equal(inspect_skill_state(p, STUB_FUZZING), State.Foreign)
    }
}
