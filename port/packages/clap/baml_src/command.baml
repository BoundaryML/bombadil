/// Definition of a command or subcommand in a CLI tree, mirroring `clap::Command`.
class Command {
    name: string,
    ver: string?,
    about_text: string?,
    long_about_text: string?,
    before_help_text: string?,
    after_help_text: string?,
    cmd_args: Arg[],
    cmd_subcommands: Command[],
    cmd_aliases: string[],
    cmd_visible_aliases: string[],
    is_subcommand_required: bool,
    is_arg_required_else_help: bool,
    is_disable_help_subcommand: bool,
    is_disable_help_flag: bool,
    is_disable_version_flag: bool,
    is_propagate_version: bool,
    is_no_binary_name: bool,
    hidden: bool,
    is_built: bool,

    function new(name: string) -> Command throws never {
        Command {
            name: name,
            ver: null,
            about_text: null,
            long_about_text: null,
            before_help_text: null,
            after_help_text: null,
            cmd_args: [],
            cmd_subcommands: [],
            cmd_aliases: [],
            cmd_visible_aliases: [],
            is_subcommand_required: false,
            is_arg_required_else_help: false,
            is_disable_help_subcommand: false,
            is_disable_help_flag: false,
            is_disable_version_flag: false,
            is_propagate_version: false,
            is_no_binary_name: false,
            hidden: false,
            is_built: false,
        }
    }

    // --- Builder methods ---

    function version(self, v: string) -> Self throws never {
        self.ver = v;
        self
    }

    function about(self, text: string) -> Self throws never {
        self.about_text = text;
        self
    }

    function long_about(self, text: string) -> Self throws never {
        self.long_about_text = text;
        self
    }

    function before_help(self, text: string) -> Self throws never {
        self.before_help_text = text;
        self
    }

    function after_help(self, text: string) -> Self throws never {
        self.after_help_text = text;
        self
    }

    function arg(self, arg: Arg) -> Self throws never {
        self.cmd_args.push(arg);
        self
    }

    function args(self, args: Arg[]) -> Self throws never {
        for (let a in args) {
            self.cmd_args.push(a);
        }
        self
    }

    function subcommand(self, sub: Command) -> Self throws never {
        self.cmd_subcommands.push(sub);
        self
    }

    function subcommands(self, subs: Command[]) -> Self throws never {
        for (let s in subs) {
            self.cmd_subcommands.push(s);
        }
        self
    }

    function alias(self, name: string) -> Self throws never {
        self.cmd_aliases.push(name);
        self
    }

    function visible_alias(self, name: string) -> Self throws never {
        self.cmd_aliases.push(name);
        self.cmd_visible_aliases.push(name);
        self
    }

    function subcommand_required(self, yes: bool) -> Self throws never {
        self.is_subcommand_required = yes;
        self
    }

    function arg_required_else_help(self, yes: bool) -> Self throws never {
        self.is_arg_required_else_help = yes;
        self
    }

    function disable_help_subcommand(self, yes: bool) -> Self throws never {
        self.is_disable_help_subcommand = yes;
        self
    }

    function disable_help_flag(self, yes: bool) -> Self throws never {
        self.is_disable_help_flag = yes;
        self
    }

    function disable_version_flag(self, yes: bool) -> Self throws never {
        self.is_disable_version_flag = yes;
        self
    }

    function propagate_version(self, yes: bool) -> Self throws never {
        self.is_propagate_version = yes;
        self
    }

    function no_binary_name(self, yes: bool) -> Self throws never {
        self.is_no_binary_name = yes;
        self
    }

    function hide(self, yes: bool) -> Self throws never {
        self.hidden = yes;
        self
    }

    /// Materializes automatic `-h`/`--help`, `-V`/`--version`, and `help` subcommand
    /// across the entire command tree. Safe to call multiple times (idempotent).
    function build(self) -> Self throws never {
        if (self.is_built) {
            return self;
        }
        self.is_built = true;

        self.ensure_help_flag();
        self.ensure_version_flag();
        self.ensure_help_subcommand();

        for (let sub in self.cmd_subcommands) {
            if (self.is_propagate_version && sub.ver == null) {
                let v = self.ver;
                if (v) {
                    sub.ver = v;
                    sub.is_propagate_version = true;
                }
            }
            sub.build();
        }
        self
    }

    function ensure_help_flag(self) -> void throws never {
        if (self.is_disable_help_flag) {
            return;
        }
        let has_help = self.cmd_args.some((a) -> {
            a.arg_action == ArgAction.Help || a.long_name == "help"
        });
        if (has_help) {
            return;
        }
        let has_short_h = self.cmd_args.some((a) -> { a.short_name == "h" });
        let has_long_details =
            self.long_about_text != null || self.cmd_args.some((a) -> { a.long_help_text != null });
        let help_arg = Arg.new("help").long("help").action(ArgAction.Help).help(
            if (has_long_details) {
                "Print help (see more with '--help')"
            } else {
                "Print help"
            },
        );
        if (has_long_details) {
            help_arg.long_help("Print help (see a summary with '-h')");
        }
        if (!has_short_h) {
            help_arg.short("h");
        }
        self.cmd_args.push(help_arg);
    }

    function ensure_version_flag(self) -> void throws never {
        if (self.is_disable_version_flag || self.ver == null) {
            return;
        }
        let has_ver = self.cmd_args.some((a) -> {
            a.arg_action == ArgAction.Version || a.long_name == "version"
        });
        if (has_ver) {
            return;
        }
        let has_short_v = self.cmd_args.some((a) -> { a.short_name == "V" });
        let ver_arg = Arg.new("version")
            .long("version")
            .action(ArgAction.Version)
            .help("Print version");
        if (!has_short_v) {
            ver_arg.short("V");
        }
        self.cmd_args.push(ver_arg);
    }

    function ensure_help_subcommand(self) -> void throws never {
        if (self.is_disable_help_subcommand || self.cmd_subcommands.length() == 0) {
            return;
        }
        let has_help_sub = self.cmd_subcommands.some((s) -> { s.name == "help" });
        if (has_help_sub) {
            return;
        }
        let help_sub = Command.new("help")
            .about("Print this message or the help of the given subcommand(s)")
            .disable_help_subcommand(true)
            .arg(
                Arg.new("subcommand")
                    .value_name("COMMAND")
                    .action(ArgAction.Append)
                    .help("Print help for the subcommand(s)"),
            );
        self.cmd_subcommands.push(help_sub);
    }

    // --- Introspection getters (matching clap::Command) ---

    function get_name(self) -> string throws never {
        self.name
    }

    function get_version(self) -> string? throws never {
        self.ver
    }

    function get_about(self) -> string? throws never {
        self.about_text
    }

    function get_long_about(self) -> string? throws never {
        self.long_about_text
    }

    function get_before_help(self) -> string? throws never {
        self.before_help_text
    }

    function get_after_help(self) -> string? throws never {
        self.after_help_text
    }

    function is_hide_set(self) -> bool throws never {
        self.hidden
    }

    function has_subcommands(self) -> bool throws never {
        self.cmd_subcommands.length() > 0
    }

    function get_subcommands(self) -> Command[] throws never {
        self.cmd_subcommands
    }

    function find_subcommand(self, name: string) -> Command? throws never {
        self.cmd_subcommands.find((s) -> { s.name == name || s.cmd_aliases.includes(name) })
    }

    function get_arguments(self) -> Arg[] throws never {
        self.cmd_args
    }

    function get_positionals(self) -> Arg[] throws never {
        self.cmd_args.filter((a) -> { a.is_positional() })
    }

    function get_opts(self) -> Arg[] throws never {
        self.cmd_args.filter((a) -> { !a.is_positional() })
    }

    function find_argument(self, id: string) -> Arg? throws never {
        self.cmd_args.find((a) -> { a.id == id })
    }

    // --- Rendering ---

    function render_usage(self) -> string throws never {
        self.build();
        render_usage_for(self, [self.name])
    }

    function render_help(self) -> string throws never {
        self.build();
        render_help_for(self, [self.name], false)
    }

    function render_long_help(self) -> string throws never {
        self.build();
        render_help_for(self, [self.name], true)
    }

    function render_version(self) -> string throws never {
        render_version_for(self)
    }

    // --- Parsing ---

    /// Parses `args` (including binary name at index 0 unless `no_binary_name(true)`).
    /// Pass `env_vars` to override environment lookup (primarily for deterministic testing).
    function try_get_matches_from(
        self,
        args: string[],
        env_vars: map<string, string>? = null,
    ) -> ArgMatches throws ParseError {
        self.build();
        let tokens = if (self.is_no_binary_name) {
            args
        } else if (args.length() > 0) {
            args.slice(1, args.length())
        } else {
            []
        };
        parse_command(self, tokens, [self.name], [], env_vars)
    }

    /// Parses process arguments from `baml.sys.argv()`.
    function try_get_matches(self) -> ArgMatches throws ParseError {
        self.try_get_matches_from(baml.sys.argv())
    }

    /// Parses process arguments, printing and exiting on help, version, or parse error.
    function get_matches(self) -> ArgMatches throws never {
        self.try_get_matches() catch (e) {
            ParseError => e.exit(),
        }
    }
}
