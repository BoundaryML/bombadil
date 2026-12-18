/// Renders the `--version` / `-V` output for `cmd`.
function render_version_for(cmd: Command) -> string throws never {
    let ver = cmd.ver;
    if (ver) {
        `${cmd.name} ${ver}\n`
    } else {
        `${cmd.name}\n`
    }
}

/// Renders the `Usage: ...` line (without trailing newline) for `cmd` at `path`.
function render_usage_for(cmd: Command, path: string[]) -> string throws never {
    let parts: string[] = [...path];
    let visible_opts = cmd.get_opts().filter((a) -> {
        !a.is_hide_set() && !(a.arg_action is ArgAction.Help | ArgAction.Version)
    });
    let has_optional_opt = visible_opts.some((a) -> { !a.is_required_set() });
    if (has_optional_opt) {
        parts.push("[OPTIONS]");
    }
    for (let opt in visible_opts) {
        if (opt.is_required_set()) {
            parts.push(opt.display_name());
        }
    }
    for (let pos in cmd.get_positionals()) {
        if (!pos.is_hide_set()) {
            parts.push(pos.display_name());
        }
    }
    let visible_subs = cmd.get_subcommands().filter((s) -> { !s.is_hide_set() });
    if (visible_subs.length() > 0) {
        parts.push(if (cmd.is_subcommand_required) {
            "<COMMAND>"
        } else {
            "[COMMAND]"
        });
    }
    `Usage: ${parts.join(" ")}`
}

/// Renders short (`-h`, `long_mode = false`) or long (`--help`, `long_mode = true`) help.
function render_help_for(cmd: Command, path: string[], long_mode: bool) -> string throws never {
    let sections: string[] = [];

    let before = cmd.before_help_text;
    if (before) {
        sections.push(before.trim_end());
    }

    let about = if (long_mode) {
        cmd.long_about_text ?? cmd.about_text
    } else {
        cmd.about_text
    };
    if (about) {
        sections.push(about.trim_end());
    }

    sections.push(render_usage_for(cmd, path));

    let positionals = cmd.get_positionals().filter((a) -> { !a.is_hide_set() });
    if (positionals.length() > 0) {
        sections.push(render_arguments_section(positionals, long_mode));
    }

    let visible_subs = cmd.get_subcommands().filter((s) -> { !s.is_hide_set() });
    if (visible_subs.length() > 0) {
        sections.push(render_commands_section(visible_subs));
    }

    let visible_opts = cmd.get_opts().filter((a) -> { !a.is_hide_set() });
    if (visible_opts.length() > 0) {
        sections.push(render_options_section(visible_opts, long_mode));
    }

    let after = cmd.after_help_text;
    if (after) {
        sections.push(after.trim_end());
    }

    `${sections.join("\n\n")}\n`
}

/// Formats a clap 4.5-style error with usage and `--help` hint.
function format_parse_error(
    kind: ParseErrorKind,
    detail: string,
    cmd: Command,
    path: string[],
) -> ParseError throws never {
    let usage = render_usage_for(cmd, path);
    ParseError {
        kind: kind,
        message: `error: ${detail}\n\n${usage}\n\nFor more information, try '--help'.\n`,
    }
}

function render_arguments_section(args: Arg[], long_mode: bool) -> string throws never {
    let rows = args.map((a) -> {
        (a.display_name(), format_arg_help_body(a, long_mode))
    });
    render_aligned_section("Arguments:", rows, long_mode)
}

function render_commands_section(subs: Command[]) -> string throws never {
    let rows = subs.map((s) -> {
        let summary = first_line(s.about_text ?? "");
        (s.name, summary)
    });
    render_aligned_section("Commands:", rows, false)
}

function render_options_section(opts: Arg[], long_mode: bool) -> string throws never {
    let any_short = opts.some((a) -> { a.short_name != null });
    let rows = opts.map((a) -> {
        (
            format_option_spec(a, any_short),
            format_arg_help_body(a, long_mode),
        )
    });
    render_aligned_section("Options:", rows, long_mode)
}

function format_option_spec(arg: Arg, any_short: bool) -> string throws never {
    let short_part = if let s: string = arg.short_name {
        if (arg.long_name != null) {
            `-${s}, `
        } else {
            `-${s}`
        }
    } else if (any_short) {
        "    "
    } else {
        ""
    };
    let long_part = if let l: string = arg.long_name {
        `--${l}`
    } else {
        ""
    };
    `${short_part}${long_part}${arg.format_value_suffix()}`
}

function format_arg_help_body(arg: Arg, long_mode: bool) -> string throws never {
    let base = if (long_mode) {
        (arg.long_help_text ?? arg.help_text ?? "").trim_end()
    } else {
        first_line(arg.help_text ?? "")
    };
    let hints: string[] = [];
    if let env_name: string = arg.env_var {
        hints.push(`[env: ${env_name}=]`);
    }
    if (arg.takes_values() && arg.default_vals.length() > 0) {
        hints.push(`[default: ${arg.default_vals.join(",")}]`);
    }
    let visible_possible = arg.possible_vals.filter((p) -> { !p.hidden });
    if (visible_possible.length() > 0) {
        let names = visible_possible.map((p) -> { p.name }).join(", ");
        hints.push(`[possible values: ${names}]`);
    }
    if (arg.visible_long_aliases.length() > 0) {
        let label = if (arg.visible_long_aliases.length() == 1) {
            "alias"
        } else {
            "aliases"
        };
        hints.push(`[${label}: ${arg.visible_long_aliases.join(", ")}]`);
    }
    if (hints.length() == 0) {
        return base;
    }
    let hint_text = hints.join(" ");
    if (!base) {
        return hint_text;
    }
    if (long_mode && base.includes("\n")) {
        return `${base}\n\n${hint_text}`;
    }
    `${base} ${hint_text}`
}

function render_aligned_section(
    heading: string,
    rows: (string, string)[],
    long_mode: bool,
) -> string throws never {
    let max_spec = rows.reduce(
        (acc, row) -> {
            let len = row.0.length();
            if (len > acc) {
                len
            } else {
                acc
            }
        },
        0,
    );
    let multiline_mode =
        long_mode && rows.some((row) -> { row.1.includes("\n") || row.0.length() > 28 });

    let lines: string[] = [heading];
    for (let row in rows) {
        let spec = row.0;
        let desc = row.1;
        if (!desc) {
            lines.push(`  ${spec}`);
        } else if (multiline_mode) {
            lines.push(`  ${spec}`);
            for (let desc_line in desc.lines()) {
                if (desc_line.is_empty()) {
                    lines.push("");
                } else {
                    lines.push(`          ${desc_line}`);
                }
            }
            lines.push("");
        } else {
            let pad = " ".repeat(max_spec - spec.length() + 2);
            lines.push(`  ${spec}${pad}${desc}`);
        }
    }
    // Trim trailing blank line inside a multiline section so section joins stay tidy.
    while (lines.length() > 1 && lines.at(lines.length() - 1) == "") {
        let _ = lines.pop();
    }
    lines.join("\n")
}

function first_line(text: string) -> string throws never {
    let trimmed = text.trim();
    if (!trimmed) {
        return "";
    }
    let idx = trimmed.index_of("\n");
    if (idx != null) {
        trimmed.slice(0, idx).trim_end()
    } else {
        trimmed
    }
}
