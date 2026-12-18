/// Renders the `bombadil` command tree as Markdown for the reference manual.
///
/// Faithfully ports `lib/cli-reference`: walks a `clap.Command` tree for a
/// selected driver plus shared top-level leaf commands, formatting headings,
/// usage lines, Pandoc definition lists for arguments and options, defaults,
/// and fenced bash example blocks.

const EXAMPLES_PREFIX: string = "Examples:";
const BASH_FENCE_OPEN: string = "```bash";
const CODE_FENCE_CLOSE: string = "```";
const HELP_SUBCOMMAND: string = "help";

// Matches any non-empty run of Unicode whitespace (spaces, tabs, newlines), e.g. "  \n\t ".
const WHITESPACE_RUN: baml.regex.Regex = baml.regex.new("\\s+") catch (e) {
    baml.regex.Error => baml.sys.panic(`invalid whitespace regex: ${e.to_string()}`),
};

/// Raised when `--driver` does not match any top-level subcommand.
class UnknownDriverError {
    driver: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `no such driver: ${self.driver}`
        }
    }
}

/// Raised when a command's `after_help` text does not begin with `"Examples:"`.
class InvalidAfterHelpError {
    command_path: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `after_help of \`${self.command_path}\` must start with "Examples:"`
        }
    }
}

/// Raised when an example block contains no command lines after its `#` comment lines.
class ExampleWithoutCodeError {
    command_path: string?,
    example: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            let detail = `example without code: ${debug_string(self.example)}`;
            if let path: string = self.command_path {
                `${path}: ${detail}`
            } else {
                detail
            }
        }
    }
}

type ReferenceError = UnknownDriverError | InvalidAfterHelpError | ExampleWithoutCodeError;

/// Builds the `clap.Command` definition for `cli-reference`.
function cli_command() -> clap.Command throws never {
    clap.Command.new("cli-reference").arg(clap.Arg.new("driver").long("driver").required(true))
}

/// Parsed CLI options for `cli-reference`.
class Args {
    driver: string,

    function from_matches(matches: clap.ArgMatches) -> Args throws baml.errors.InvalidArgument {
        Args {
            driver: matches.get_one_required("driver"),
        }
    }

    function try_parse_from(args: string[]) -> Args
        throws clap.ParseError | baml.errors.InvalidArgument
    {
        Args.from_matches(cli_command().try_get_matches_from(args))
    }

    function parse() -> Args throws baml.errors.InvalidArgument {
        Args.from_matches(cli_command().get_matches())
    }
}

/// Renders the Markdown CLI reference for `driver_name` from the given `root_cmd` command tree,
/// followed by all visible non-help top-level leaf commands shared across drivers.
function generate_reference(root_cmd: clap.Command, driver_name: string) -> string
    throws ReferenceError
{
    root_cmd.build();
    let driver = root_cmd.get_subcommands().find((command) -> {
        command.get_name() == driver_name
    }) ?? throw UnknownDriverError {
        driver: driver_name,
    };

    let parts: string[] = [
        render_commands([root_cmd.get_name(), driver.get_name()], driver),
    ];

    // Top-level commands without subcommands are shared by all drivers.
    for (let command in root_cmd.get_subcommands()) {
        if (
            command.has_subcommands()
                || command.is_hide_set()
                || command.get_name() == HELP_SUBCOMMAND
        ) {
            continue;
        }
        parts.push(
            render_command([root_cmd.get_name(), command.get_name()], command),
        );
    }

    parts.join("")
}

/// Renders the Markdown CLI reference for `driver_name` using `bombadil_cli.cli_command()`.
function generate_bombadil_reference(driver_name: string) -> string throws ReferenceError {
    generate_reference(bombadil_cli.cli_command(), driver_name)
}

/// Recursively renders all visible non-help leaf subcommands under `parent`.
function render_commands(path: string[], parent: clap.Command) -> string
    throws InvalidAfterHelpError | ExampleWithoutCodeError
{
    let parts: string[] = [];
    for (let command in parent.get_subcommands()) {
        if (command.is_hide_set() || command.get_name() == HELP_SUBCOMMAND) {
            continue;
        }
        let next_path = [...path, command.get_name()];
        if (command.has_subcommands()) {
            parts.push(render_commands(next_path, command));
        } else {
            parts.push(render_command(next_path, command));
        }
    }
    parts.join("")
}

/// Renders a single leaf command section (heading, description, usage, arguments, options, examples).
function render_command(path: string[], command: clap.Command) -> string
    throws InvalidAfterHelpError | ExampleWithoutCodeError
{
    let id = path.slice(1, path.length()).join("-");
    let arguments = command.get_positionals().filter((arg) -> {
        !arg.is_hide_set()
    });
    let options = command.get_arguments().filter((arg) -> {
        !arg.is_positional() && !arg.is_hide_set()
    });

    let sections: string[] = [`### ${path.join(" ")}\n\n`];
    if let about: string = command.get_long_about() ?? command.get_about() {
        sections.push(`${punctuate(rejoin_lines(about))}\n\n`);
    }

    sections.push(`${render_usage(path, id, arguments, options)}\n\n`);

    if (arguments) {
        sections.push(`#### Arguments {#arguments-${id}}\n\n`);
        for (let arg in arguments) {
            sections.push(render_definition(positional_name(arg), arg));
        }
    }

    if (options) {
        sections.push(`#### Options {#options-${id}}\n\n`);
        for (let arg in options) {
            sections.push(render_definition(option_name(arg), arg));
        }
    }

    if let after_help: string = command.get_after_help() {
        let trimmed = after_help.trim();
        if (!trimmed.starts_with(EXAMPLES_PREFIX)) {
            throw InvalidAfterHelpError {
                command_path: path.join(" "),
            };
        }
        let examples = trimmed.slice(EXAMPLES_PREFIX.length(), trimmed.length());
        sections.push(`#### Examples {#examples-${id}}\n\n`);
        sections.push(
            render_examples(dedent(examples), command_path = path.join(" ")),
        );
    }

    sections.join("")
}

/// Builds the inline Markdown usage line with anchor links to options and arguments.
function render_usage(
    path: string[],
    id: string,
    arguments: clap.Arg[],
    options: clap.Arg[],
) -> string throws never {
    let usage = path.map((segment) -> { `\`${segment}\`` });
    if (options) {
        usage.push(`[\`[OPTIONS]\`](#options-${id})`);
    }
    for (let arg in arguments) {
        usage.push(`[\`${positional_name(arg)}\`](#arguments-${id})`);
    }
    usage.join(" ")
}

/// Examples are listed with a `#`-prefixed comment and then a code snippet. Multiple such
/// examples are separated by blank lines and rendered as paragraphs plus fenced bash blocks.
function render_examples(examples: string, command_path: string? = null) -> string
    throws ExampleWithoutCodeError
{
    let parts: string[] = [];
    for (let example in examples.split("\n\n")) {
        let lines = example.lines();
        let comment_count =
            lines.find_index((line) -> { !line.starts_with("#") }) ?? lines.length();
        let comment = lines.slice(0, comment_count);
        let code = lines.slice(comment_count, lines.length());
        if (!code) {
            throw ExampleWithoutCodeError {
                command_path: command_path,
                example: example,
            };
        }
        if (comment) {
            let joined = comment
                .map((line) -> { strip_leading_hashes(line).trim() })
                .join(" ");
            let cleaned = strip_trailing_comment_punct(joined);
            parts.push(`${rejoin_lines(cleaned)}:\n\n`);
        }
        parts.push(
            `${BASH_FENCE_OPEN}\n${code.join("\n")}\n${CODE_FENCE_CLOSE}\n\n`,
        );
    }
    parts.join("")
}

/// Removes surrounding blank lines and shared leading indentation from every line.
function dedent(text: string) -> string throws never {
    let all_lines = text.lines();
    let start = all_lines.find_index((line) -> { !line.trim().is_empty() }) ?? return "";
    let end = all_lines.find_last_index((line) -> { !line.trim().is_empty() }) ?? return "";
    let lines = all_lines.slice(start, end + 1);
    let indentation = lines
        .filter((line) -> { !line.trim().is_empty() })
        .map((line) -> { line.length() - line.trim_start().length() })
        .reduce(
            (acc, n) -> {
                if (n < acc) {
                    n
                } else {
                    acc
                }
            },
            int.max_value(),
        );
    let strip = if (indentation == int.max_value()) {
        0
    } else {
        indentation
    };
    lines
        .map((line) -> { line.slice(strip, line.length()).trim_end() })
        .join("\n")
}

/// Formats a positional argument placeholder, e.g. `<ORIGIN>`, `[SPECIFICATION_FILE]`, or `[COMMAND]...`.
function positional_name(arg: clap.Arg) -> string throws never {
    let raw_name = arg.display_value_name();
    let wrapped = if (arg.is_required_set()) {
        `<${raw_name}>`
    } else {
        `[${raw_name}]`
    };
    if (arg.get_num_args().max_values() > 1) {
        `${wrapped}...`
    } else {
        wrapped
    }
}

/// Formats an option signature, e.g. `-h, --help` or `--width <WIDTH>`.
function option_name(arg: clap.Arg) -> string throws never {
    let names: string[] = [];
    if let short: string = arg.get_short() {
        names.push(`-${short}`);
    }
    if let long: string = arg.get_long() {
        names.push(`--${long}`);
    }
    let name = names.join(", ");
    if (clap.action_takes_values(arg.get_action())) {
        `${name} <${arg.display_value_name()}>`
    } else {
        name
    }
}

/// Renders a Pandoc definition-list entry for an argument or option.
function render_definition(term: string, arg: clap.Arg) -> string throws never {
    let paragraphs = arg_help(arg);
    if let default_val: string = arg_default(arg) {
        paragraphs.push(`Default: \`${default_val}\``);
    }
    let parts: string[] = [`\`${term}\`\n`];
    // Pandoc 3.8 and later only keeps the paragraphs of a definition apart
    // when a blank line separates it from the term.
    if (paragraphs.length() > 1) {
        parts.push("\n");
    }
    if (!paragraphs) {
        parts.push(":   \n\n");
    } else {
        let index = 0;
        for (let paragraph in paragraphs) {
            let marker = if (index == 0) { ":   " } else { "    " };
            parts.push(`${marker}${paragraph}\n\n`);
            index += 1;
        }
    }
    parts.join("")
}

/// Extracts punctuated, line-rejoined help paragraphs for `arg` (preferring `long_help` over `help`).
function arg_help(arg: clap.Arg) -> string[] throws never {
    let raw = arg.get_long_help() ?? arg.get_help() ?? return [];
    raw
        .split("\n\n")
        .map((paragraph) -> { punctuate(rejoin_lines(paragraph)) })
        .filter((paragraph) -> { !paragraph.is_empty() })
}

/// Returns the comma-joined default value(s) for `arg` if its action takes values.
function arg_default(arg: clap.Arg) -> string? throws never {
    if (!clap.action_takes_values(arg.get_action())) {
        return null;
    }
    let values = arg.get_default_values();
    if (!values) {
        null
    } else {
        values.join(",")
    }
}

/// Ends the text with a period unless it is empty or already ends with sentence punctuation
/// (clap strips trailing periods automatically).
function punctuate(text: string) -> string throws never {
    if (text.is_empty() || text.at(-1) is "." | "!" | "?" | ":") {
        text
    } else {
        `${text}.`
    }
}

/// Collapses all Unicode whitespace runs into single spaces and trims ends.
function rejoin_lines(text: string) -> string throws never {
    text.trim().replace_all(WHITESPACE_RUN, " ")
}

function strip_leading_hashes(text: string) -> string throws never {
    let idx = 0;
    while (text.at(idx) == "#") {
        idx += 1;
    }
    text.slice(idx, text.length())
}

function strip_trailing_comment_punct(text: string) -> string throws never {
    let end = text.length();
    while (end > 0 && text.at(end - 1) is "." | ":") {
        end -= 1;
    }
    text.slice(0, end)
}

function debug_string(text: string) -> string throws never {
    let escaped = text
        .replace_all("\\", "\\\\")
        .replace_all("\"", "\\\"")
        .replace_all("\n", "\\n")
        .replace_all("\r", "\\r")
        .replace_all("\t", "\\t");
    `"${escaped}"`
}

/// CLI entry point for `cli-reference`.
function main() -> void throws ReferenceError | baml.errors.InvalidArgument {
    let args = Args.parse();
    baml.io.print(generate_bombadil_reference(args.driver));
}
