/// Parses `tokens` (already excluding binary name) against `cmd` at `path`.
function parse_command(
    cmd: Command,
    tokens: string[],
    path: string[],
    inherited_globals: Arg[],
    env_vars: map<string, string>?,
) -> ArgMatches throws ParseError {
    let all_args = merge_global_args(cmd.cmd_args, inherited_globals);
    let state = ParserState {
        cmd: cmd,
        all_args: all_args,
        positionals: all_args.filter((a) -> { a.is_positional() }),
        tokens: tokens,
        path: path,
        env_vars: env_vars,
        idx: 0,
        after_double_dash: false,
        trailing_arg: null,
        matched: {},
        matched_sub: null,
    };
    state.parse_all();
    state.finalize()
}

/// Combines `local_args` with `inherited_globals` not already shadowed by id.
function merge_global_args(local_args: Arg[], inherited_globals: Arg[]) -> Arg[] throws never {
    let combined: Arg[] = [...local_args];
    for (let g in inherited_globals) {
        if (!combined.some((a) -> { a.id == g.id })) {
            combined.push(g);
        }
    }
    combined
}

/// Returns true if `cmd` has at least one non-`help` subcommand.
function has_user_subcommands(cmd: Command) -> bool throws never {
    cmd.cmd_subcommands.some((s) -> { s.name != "help" })
}

/// Returns true if `token` looks like a negative numeric literal (e.g. `-5`, `-3.14`, `-.5`).
function is_negative_number(token: string) -> bool throws never {
    if (!token.starts_with("-") || token.length() < 2) {
        return false;
    }
    let second = token.at(1) ?? "";
    if (second.is_ascii_numeric()) {
        return true;
    }
    if (second == "." && token.length() >= 3) {
        let third = token.at(2) ?? "";
        return third.is_ascii_numeric();
    }
    false
}

/// Returns true if `token` can be consumed as a value for `arg`.
function can_take_as_value(arg: Arg, token: string) -> bool throws never {
    if (token == "-") {
        return true;
    }
    if (!token.starts_with("-")) {
        return true;
    }
    if (arg.is_allow_hyphen_values) {
        return true;
    }
    arg.is_allow_negative_numbers && is_negative_number(token)
}

/// Parses an environment variable value for a boolean flag (`SetTrue` / `SetFalse`).
function parse_env_bool(raw: string) -> bool? throws never {
    match (raw.to_lower_case()) {
        "true" | "1" | "yes" | "on" => true,
        "false" | "0" | "no" | "off" | "" => false,
        _ => null,
    }
}

/// Stateful single-command token parser.
class ParserState {
    cmd: Command,
    all_args: Arg[],
    positionals: Arg[],
    tokens: string[],
    path: string[],
    env_vars: map<string, string>?,
    idx: int,
    after_double_dash: bool,
    trailing_arg: Arg?,
    matched: map<string, MatchedArg>,
    matched_sub: SubcommandMatch?,

    function parse_all(self) -> void throws ParseError {
        while (self.idx < self.tokens.length()) {
            let tok = self.tokens[self.idx];
            if let trailing: Arg = self.trailing_arg {
                self.idx += 1;
                self.record_values(
                    trailing,
                    trailing.display_name(),
                    [tok],
                    ValueSource.CommandLine,
                );
            } else if (self.after_double_dash) {
                self.idx += 1;
                self.assign_positional(tok);
            } else if (tok == "--") {
                self.idx += 1;
                self.after_double_dash = true;
            } else if (tok.starts_with("--")) {
                self.idx += 1;
                self.handle_long_option(tok);
            } else if (tok.starts_with("-") && tok.length() > 1) {
                self.handle_short_or_negative(tok);
            } else {
                self.idx += 1;
                self.handle_non_flag(tok);
            }
        }
    }

    function handle_short_or_negative(self, token: string) -> void throws ParseError {
        let first_ch = token.at(1) ?? "";
        let matching_short = self.find_short(first_ch);
        if (matching_short == null) {
            let pos = self.peek_current_positional();
            if (pos != null && can_take_as_value(pos, token)) {
                self.idx += 1;
                self.assign_positional(token);
                return;
            }
        }
        self.idx += 1;
        self.handle_short_cluster(token);
    }

    function find_long(self, name: string) -> Arg? throws never {
        self.all_args.find((a) -> { a.matches_long(name) })
    }

    function find_short(self, ch: string) -> Arg? throws never {
        self.all_args.find((a) -> { a.short_name == ch })
    }

    function handle_long_option(self, token: string) -> void throws ParseError {
        let body = token.slice(2, token.length());
        let eq_pos = body.index_of("=");
        let name = if (eq_pos != null) {
            body.slice(0, eq_pos)
        } else {
            body
        };
        let attached: string? = if (eq_pos != null) {
            body.slice(eq_pos + 1, body.length())
        } else {
            null
        };
        let display = `--${name}`;
        let arg = self.find_long(name)
            ?? throw format_parse_error(
                ParseErrorKind.UnknownArgument,
                `unexpected argument '${display}' found`,
                self.cmd,
                self.path,
            );
        self.dispatch_option(arg, display, attached, true);
    }

    function handle_short_cluster(self, token: string) -> void throws ParseError {
        let chars = token.slice(1, token.length());
        let pos = 0;
        while (pos < chars.length()) {
            let ch = chars.at(pos) ?? "";
            let display = `-${ch}`;
            let arg = self.find_short(ch)
                ?? throw format_parse_error(
                    ParseErrorKind.UnknownArgument,
                    `unexpected argument '${display}' found`,
                    self.cmd,
                    self.path,
                );
            if (!arg.takes_values()) {
                self.dispatch_option(arg, display, null, false);
                pos += 1;
            } else {
                let rest = chars.slice(pos + 1, chars.length());
                let attached: string? = if (!rest) {
                    null
                } else if (rest.starts_with("=")) {
                    rest.slice(1, rest.length())
                } else if (arg.is_require_equals) {
                    throw format_parse_error(
                        ParseErrorKind.NoEquals,
                        `equal sign is needed when assigning values to '${display}'`,
                        self.cmd,
                        self.path,
                    );
                } else {
                    rest
                };
                self.dispatch_option(arg, display, attached, false);
                return;
            }
        }
    }

    function dispatch_option(
        self,
        arg: Arg,
        display: string,
        attached: string?,
        is_long: bool,
    ) -> void throws ParseError {
        match (arg.arg_action) {
            ArgAction.Help => {
                if (attached != null) {
                    throw format_parse_error(
                        ParseErrorKind.InvalidValue,
                        `unexpected value '${attached}' for '${display}' found; no more were expected`,
                        self.cmd,
                        self.path,
                    );
                }
                throw ParseError {
                    kind: ParseErrorKind.DisplayHelp,
                    message: render_help_for(self.cmd, self.path, is_long),
                };
            },
            ArgAction.Version => {
                if (attached != null) {
                    throw format_parse_error(
                        ParseErrorKind.InvalidValue,
                        `unexpected value '${attached}' for '${display}' found; no more were expected`,
                        self.cmd,
                        self.path,
                    );
                }
                throw ParseError {
                    kind: ParseErrorKind.DisplayVersion,
                    message: render_version_for(self.cmd),
                };
            },
            ArgAction.SetTrue | ArgAction.SetFalse | ArgAction.Count => {
                if (attached != null) {
                    throw format_parse_error(
                        ParseErrorKind.InvalidValue,
                        `unexpected value '${attached}' for '${display}' found; no more were expected`,
                        self.cmd,
                        self.path,
                    );
                }
                self.apply_flag_action(arg, display);
            },
            ArgAction.Set | ArgAction.Append => {
                self.consume_option_values(arg, display, attached);
            },
        }
    }

    function apply_flag_action(self, arg: Arg, display: string) -> void throws ParseError {
        let existing = self.matched.get(arg.id);
        match (arg.arg_action) {
            ArgAction.Count => {
                let prev = existing?.count ?? 0;
                self.matched.set(arg.id, MatchedArg {
                    values: [],
                    flag_value: null,
                    count: prev + 1,
                    source: ValueSource.CommandLine,
                });
            },
            ArgAction.SetTrue | ArgAction.SetFalse => {
                if (
                    existing != null
                        && existing.source == ValueSource.CommandLine
                        && !arg.is_overrides_with_self
                ) {
                    throw format_parse_error(
                        ParseErrorKind.ArgumentConflict,
                        `the argument '${display}' cannot be used multiple times`,
                        self.cmd,
                        self.path,
                    );
                }
                let val = arg.arg_action == ArgAction.SetTrue;
                self.matched.set(arg.id, MatchedArg {
                    values: [],
                    flag_value: val,
                    count: 1,
                    source: ValueSource.CommandLine,
                });
            },
            _ => {},
        }
    }

    function consume_option_values(self, arg: Arg, display: string, attached: string?) -> void
        throws ParseError
    {
        let existing = self.matched.get(arg.id);
        if (
            arg.arg_action == ArgAction.Set
                && existing != null
                && existing.source == ValueSource.CommandLine
                && !arg.is_overrides_with_self
        ) {
            throw format_parse_error(
                ParseErrorKind.ArgumentConflict,
                `the argument '${display}' cannot be used multiple times`,
                self.cmd,
                self.path,
            );
        }

        let range = arg.get_num_args();
        if (arg.is_require_equals && attached == null) {
            if (range.min == 0) {
                self.record_values(arg, display, [], ValueSource.CommandLine);
                return;
            }
            throw format_parse_error(
                ParseErrorKind.NoEquals,
                `equal sign is needed when assigning values to '${display}'`,
                self.cmd,
                self.path,
            );
        }

        let raw_values: string[] = if (attached != null) {
            let split = self.split_value(arg, attached);
            if (arg.delimiter == null) {
                self.check_value_count(arg, display, range, split.length());
            } else if (split.length() < range.min) {
                self.check_value_count(arg, display, range, split.length());
            }
            split
        } else {
            self.collect_following_values(arg, display, range)
        };

        self.record_values(arg, display, raw_values, ValueSource.CommandLine);
    }

    function split_value(self, arg: Arg, raw: string) -> string[] throws never {
        let delim = arg.delimiter;
        if (delim) {
            raw.split(delim)
        } else {
            [raw]
        }
    }

    function collect_following_values(
        self,
        arg: Arg,
        display: string,
        range: ValueRange,
    ) -> string[] throws ParseError {
        let collected: string[] = [];
        let tokens_taken = 0;
        let max_vals = range.max_values();
        while (tokens_taken < max_vals && self.idx < self.tokens.length()) {
            let next = self.tokens[self.idx];
            if (next == "--" && !arg.is_allow_hyphen_values) {
                break;
            }
            if (!can_take_as_value(arg, next)) {
                break;
            }
            self.idx += 1;
            tokens_taken += 1;
            for (let part in self.split_value(arg, next)) {
                collected.push(part);
            }
            if (range.min == 1 && max_vals == 1) {
                break;
            }
        }
        let check_count = if (arg.delimiter != null) {
            tokens_taken
        } else {
            collected.length()
        };
        self.check_value_count(arg, display, range, check_count);
        collected
    }

    function check_value_count(
        self,
        arg: Arg,
        display: string,
        range: ValueRange,
        count: int,
    ) -> void throws ParseError {
        if (count == 0 && range.min > 0) {
            throw format_parse_error(
                ParseErrorKind.InvalidValue,
                `a value is required for '${arg.display_name()}' but none was supplied`,
                self.cmd,
                self.path,
            );
        }
        if (count < range.min) {
            throw format_parse_error(
                ParseErrorKind.TooFewValues,
                `${range.min} values required by '${display}'; only ${count} were provided`,
                self.cmd,
                self.path,
            );
        }
        if (count > range.max_values()) {
            throw format_parse_error(
                ParseErrorKind.TooManyValues,
                `at most ${range.max_values()} values allowed for '${display}'; ${count} were provided`,
                self.cmd,
                self.path,
            );
        }
    }

    function handle_non_flag(self, token: string) -> void throws ParseError {
        if (!self.has_unfilled_required_positional()) {
            if (
                token == "help"
                    && !self.cmd.is_disable_help_subcommand
                    && has_user_subcommands(self.cmd)
            ) {
                let rest = self.tokens.slice(self.idx, self.tokens.length());
                self.resolve_help_subcommand(rest);
            }
            let sub = self.cmd.find_subcommand(token);
            if (sub != null && sub.name != "help") {
                self.run_subcommand(sub);
                return;
            }
        }
        self.assign_positional(token);
    }

    function has_unfilled_required_positional(self) -> bool throws never {
        let pos = self.peek_current_positional() ?? return false;
        pos.is_required && self.matched.get(pos.id) == null
    }

    function peek_current_positional(self) -> Arg? throws never {
        self.positionals.find((candidate) -> {
            if (candidate.is_last && !self.after_double_dash) {
                return false;
            }
            let current_count = self.matched.get(candidate.id)?.values.length() ?? 0;
            current_count < candidate.get_num_args().max_values()
        })
    }

    function assign_positional(self, token: string) -> void throws ParseError {
        let pos = self.peek_current_positional();
        if (pos == null) {
            if (has_user_subcommands(self.cmd) && !self.after_double_dash) {
                throw format_parse_error(
                    ParseErrorKind.InvalidSubcommand,
                    `unrecognized subcommand '${token}'`,
                    self.cmd,
                    self.path,
                );
            }
            throw format_parse_error(
                ParseErrorKind.UnknownArgument,
                `unexpected argument '${token}' found`,
                self.cmd,
                self.path,
            );
        }

        let values = self.split_value(pos, token);
        self.record_values(pos, pos.display_name(), values, ValueSource.CommandLine);
        if (pos.is_trailing_var_arg) {
            self.trailing_arg = pos;
        }
    }

    function run_subcommand(self, sub: Command) -> void throws ParseError {
        let rest = self.tokens.slice(self.idx, self.tokens.length());
        self.idx = self.tokens.length();
        let globals = self.all_args.filter((a) -> { a.is_global });
        let sub_path = [...self.path, sub.name];
        let sub_matches = parse_command(sub, rest, sub_path, globals, self.env_vars);

        // Propagate global arguments bidirectionally between parent and subcommand.
        for (let g in globals) {
            let parent_val = self.matched.get(g.id);
            let child_val = sub_matches.args.get(g.id);
            if (child_val != null && child_val.source == ValueSource.CommandLine) {
                if (parent_val != null && parent_val.source == ValueSource.CommandLine) {
                    let merged = merge_matched_globals(g, parent_val, child_val);
                    self.matched.set(g.id, merged);
                    sub_matches.args.set(g.id, merged);
                } else {
                    self.matched.set(g.id, child_val);
                }
            } else if (parent_val != null && parent_val.source == ValueSource.CommandLine) {
                sub_matches.args.set(g.id, parent_val);
            }
        }
        self.matched_sub = SubcommandMatch {
            name: sub.name,
            matches: sub_matches,
        };
    }

    function resolve_help_subcommand(self, rest: string[]) -> never throws ParseError {
        let target = self.cmd;
        let target_path: string[] = [...self.path];
        for (let seg in rest) {
            if (seg == "-h" || seg == "--help") {
                let help_cmd = target.find_subcommand("help") ?? target;
                let help_path = if (help_cmd.name == "help") {
                    [...target_path, "help"]
                } else {
                    target_path
                };
                throw ParseError {
                    kind: ParseErrorKind.DisplayHelp,
                    message: render_help_for(help_cmd, help_path, seg == "--help"),
                };
            }
            let next = target.find_subcommand(seg)
                ?? throw format_parse_error(
                    ParseErrorKind.InvalidSubcommand,
                    `unrecognized subcommand '${seg}'`,
                    target,
                    target_path,
                );
            target = next;
            target_path.push(next.name);
        }
        throw ParseError {
            kind: ParseErrorKind.DisplayHelp,
            message: render_help_for(target, target_path, true),
        };
    }

    function record_values(
        self,
        arg: Arg,
        display: string,
        raw_values: string[],
        source: ValueSource,
    ) -> void throws ParseError {
        let validated: string[] = [];
        for (let raw in raw_values) {
            validated.push(self.validate_value(arg, display, raw));
        }
        let existing = self.matched.get(arg.id);
        let should_append = arg.arg_action == ArgAction.Append
            || (arg.is_positional() && arg.get_num_args().max_values() > 1);
        let combined = if (should_append && existing != null && existing.source == source) {
            [...existing.values, ...validated]
        } else {
            validated
        };
        let prev_count = if (existing != null && existing.source == source) {
            existing.count
        } else {
            0
        };
        self.matched.set(arg.id, MatchedArg {
            values: combined,
            flag_value: null,
            count: prev_count + 1,
            source: source,
        });
    }

    function validate_value(self, arg: Arg, display: string, raw: string) -> string
        throws ParseError
    {
        let current = raw;
        if (arg.possible_vals.length() > 0) {
            let found = arg.possible_vals.find((p) -> { p.matches(current, arg.is_ignore_case) });
            if (found == null) {
                let allowed = arg.possible_vals
                    .filter((p) -> { !p.hidden })
                    .map((p) -> { p.name })
                    .join(", ");
                throw format_parse_error(
                    ParseErrorKind.InvalidValue,
                    `invalid value '${raw}' for '${display}'\n  [possible values: ${allowed}]`,
                    self.cmd,
                    self.path,
                );
            }
            current = found.name;
        }
        if let parser: ValueParserFn = arg.parser_fn {
            current = (parser)(current) catch (e) {
                ValueParseError => throw format_parse_error(
                    ParseErrorKind.ValueValidation,
                    `invalid value '${raw}' for '${display}': ${e.message}`,
                    self.cmd,
                    self.path,
                ),
            };
        }
        current
    }

    function finalize(self) -> ArgMatches throws ParseError {
        if (self.tokens.length() == 0 && self.cmd.is_arg_required_else_help) {
            throw ParseError {
                kind: ParseErrorKind.DisplayHelpOnMissingArgumentOrSubcommand,
                message: render_help_for(self.cmd, self.path, false),
            };
        }
        if (self.cmd.is_subcommand_required && self.matched_sub == null) {
            throw format_parse_error(
                ParseErrorKind.MissingSubcommand,
                `'${self.path.join(" ")}' requires a subcommand but one was not provided`,
                self.cmd,
                self.path,
            );
        }

        self.apply_env_fallbacks();
        self.check_conflicts();
        self.apply_defaults();
        self.check_required();

        ArgMatches {
            args: self.matched,
            sub: self.matched_sub,
        }
    }

    function lookup_env(self, key: string) -> string? throws never {
        let override_map = self.env_vars;
        if (override_map != null) {
            return override_map.get(key);
        }
        baml.env.get(key) catch (e) {
            baml.errors.Io => null,
            baml.errors.ParseError => null,
        }
    }

    function apply_env_fallbacks(self) -> void throws ParseError {
        for (let arg in self.all_args) {
            if (self.matched.get(arg.id) != null) {
                continue;
            }
            let env_name = arg.env_var ?? continue;
            let raw = self.lookup_env(env_name) ?? continue;
            let display = arg.display_name();
            match (arg.arg_action) {
                ArgAction.SetTrue | ArgAction.SetFalse => {
                    let parsed = parse_env_bool(raw)
                        ?? throw format_parse_error(
                            ParseErrorKind.InvalidValue,
                            `invalid value '${raw}' for '${display}' (from env '${env_name}')`,
                            self.cmd,
                            self.path,
                        );
                    let flag_val = if (arg.arg_action == ArgAction.SetTrue) {
                        parsed
                    } else {
                        !parsed
                    };
                    self.matched.set(arg.id, MatchedArg {
                        values: [],
                        flag_value: flag_val,
                        count: if (parsed) { 1 } else { 0 },
                        source: ValueSource.EnvVariable,
                    });
                },
                ArgAction.Count => {
                    let n = int.parse(raw) catch (e) {
                        baml.errors.ParseError => throw format_parse_error(
                            ParseErrorKind.InvalidValue,
                            `invalid value '${raw}' for '${display}' (from env '${env_name}')`,
                            self.cmd,
                            self.path,
                        ),
                    };
                    self.matched.set(arg.id, MatchedArg {
                        values: [],
                        flag_value: null,
                        count: n,
                        source: ValueSource.EnvVariable,
                    });
                },
                ArgAction.Set | ArgAction.Append => {
                    let parts = self.split_value(arg, raw);
                    self.record_values(arg, display, parts, ValueSource.EnvVariable);
                },
                ArgAction.Help | ArgAction.Version => {},
            }
        }
    }

    function check_conflicts(self) -> void throws ParseError {
        for (let arg in self.all_args) {
            let entry = self.matched.get(arg.id) ?? continue;
            if (entry.source == ValueSource.DefaultValue) {
                continue;
            }
            for (let conflict_id in arg.conflicts) {
                let other_entry = self.matched.get(conflict_id) ?? continue;
                if (other_entry.source == ValueSource.DefaultValue) {
                    continue;
                }
                let other = self.all_args.find((a) -> { a.id == conflict_id });
                let other_name = other?.display_name() ?? conflict_id;
                throw format_parse_error(
                    ParseErrorKind.ArgumentConflict,
                    `the argument '${arg.display_name()}' cannot be used with '${other_name}'`,
                    self.cmd,
                    self.path,
                );
            }
        }
    }

    function apply_defaults(self) -> void throws ParseError {
        for (let arg in self.all_args) {
            if (self.matched.get(arg.id) != null) {
                continue;
            }
            match (arg.arg_action) {
                ArgAction.SetTrue => {
                    self.matched.set(arg.id, MatchedArg {
                        values: [],
                        flag_value: false,
                        count: 0,
                        source: ValueSource.DefaultValue,
                    });
                },
                ArgAction.SetFalse => {
                    self.matched.set(arg.id, MatchedArg {
                        values: [],
                        flag_value: true,
                        count: 0,
                        source: ValueSource.DefaultValue,
                    });
                },
                ArgAction.Count => {
                    self.matched.set(arg.id, MatchedArg {
                        values: [],
                        flag_value: null,
                        count: 0,
                        source: ValueSource.DefaultValue,
                    });
                },
                ArgAction.Set | ArgAction.Append => {
                    if (arg.default_vals.length() > 0) {
                        let expanded: string[] = [];
                        for (let dv in arg.default_vals) {
                            for (let part in self.split_value(arg, dv)) {
                                expanded.push(part);
                            }
                        }
                        self.record_values(
                            arg,
                            arg.display_name(),
                            expanded,
                            ValueSource.DefaultValue,
                        );
                    }
                },
                ArgAction.Help | ArgAction.Version => {},
            }
        }
    }

    function check_required(self) -> void throws ParseError {
        let missing: string[] = [];
        for (let arg in self.all_args) {
            if (!arg.is_required) {
                continue;
            }
            let entry = self.matched.get(arg.id);
            if (entry == null) {
                missing.push(`  ${arg.display_name()}`);
            } else if (arg.takes_values() && entry.values.length() < arg.get_num_args().min) {
                missing.push(`  ${arg.display_name()}`);
            }
        }
        if (missing.length() > 0) {
            throw format_parse_error(
                ParseErrorKind.MissingRequiredArgument,
                `the following required arguments were not provided:\n${missing.join("\n")}`,
                self.cmd,
                self.path,
            );
        }
    }
}

function merge_matched_globals(arg: Arg, parent: MatchedArg, child: MatchedArg) -> MatchedArg
    throws never
{
    match (arg.arg_action) {
        ArgAction.Count => MatchedArg {
            values: [],
            flag_value: null,
            count: parent.count + child.count,
            source: ValueSource.CommandLine,
        },
        ArgAction.Append => MatchedArg {
            values: [...parent.values, ...child.values],
            flag_value: null,
            count: parent.count + child.count,
            source: ValueSource.CommandLine,
        },
        _ => child,
    }
}
