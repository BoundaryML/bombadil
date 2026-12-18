/// Definition of a single command-line argument (flag, option, or positional),
/// mirroring `clap::Arg`.
class Arg {
    id: string,
    short_name: string?,
    long_name: string?,
    long_aliases: string[],
    visible_long_aliases: string[],
    arg_action: ArgAction,
    is_required: bool,
    default_vals: string[],
    env_var: string?,
    val_names: string[],
    help_text: string?,
    long_help_text: string?,
    hidden: bool,
    explicit_num_args: ValueRange?,
    is_require_equals: bool,
    delimiter: string?,
    is_trailing_var_arg: bool,
    is_allow_hyphen_values: bool,
    is_allow_negative_numbers: bool,
    is_global: bool,
    is_last: bool,
    is_ignore_case: bool,
    is_overrides_with_self: bool,
    conflicts: string[],
    possible_vals: PossibleValue[],
    parser_fn: ValueParserFn?,

    function new(id: string) -> Arg throws never {
        Arg {
            id: id,
            short_name: null,
            long_name: null,
            long_aliases: [],
            visible_long_aliases: [],
            arg_action: ArgAction.Set,
            is_required: false,
            default_vals: [],
            env_var: null,
            val_names: [],
            help_text: null,
            long_help_text: null,
            hidden: false,
            explicit_num_args: null,
            is_require_equals: false,
            delimiter: null,
            is_trailing_var_arg: false,
            is_allow_hyphen_values: false,
            is_allow_negative_numbers: false,
            is_global: false,
            is_last: false,
            is_ignore_case: false,
            is_overrides_with_self: false,
            conflicts: [],
            possible_vals: [],
            parser_fn: null,
        }
    }

    // --- Builder methods ---

    function short(self, ch: string) -> Self throws never {
        self.short_name = ch;
        self
    }

    function long(self, name: string) -> Self throws never {
        self.long_name = name;
        self
    }

    function alias(self, name: string) -> Self throws never {
        self.long_aliases.push(name);
        self
    }

    function visible_alias(self, name: string) -> Self throws never {
        self.long_aliases.push(name);
        self.visible_long_aliases.push(name);
        self
    }

    function action(self, action: ArgAction) -> Self throws never {
        self.arg_action = action;
        self
    }

    function required(self, yes: bool) -> Self throws never {
        self.is_required = yes;
        self
    }

    function default_value(self, value: string) -> Self throws never {
        self.default_vals = [value];
        self
    }

    function default_values(self, values: string[]) -> Self throws never {
        self.default_vals = [...values];
        self
    }

    function env(self, var_name: string) -> Self throws never {
        self.env_var = var_name;
        self
    }

    function value_name(self, name: string) -> Self throws never {
        self.val_names = [name];
        self
    }

    function value_names(self, names: string[]) -> Self throws never {
        self.val_names = [...names];
        self
    }

    function help(self, text: string) -> Self throws never {
        self.help_text = text;
        self
    }

    function long_help(self, text: string) -> Self throws never {
        self.long_help_text = text;
        self
    }

    function hide(self, yes: bool) -> Self throws never {
        self.hidden = yes;
        self
    }

    function num_args(self, range: ValueRange) -> Self throws never {
        self.explicit_num_args = range;
        self
    }

    function require_equals(self, yes: bool) -> Self throws never {
        self.is_require_equals = yes;
        self
    }

    function value_delimiter(self, delim: string) -> Self throws never {
        self.delimiter = delim;
        self
    }

    function trailing_var_arg(self, yes: bool) -> Self throws never {
        self.is_trailing_var_arg = yes;
        if (yes && self.arg_action == ArgAction.Set) {
            self.arg_action = ArgAction.Append;
        }
        self
    }

    function allow_hyphen_values(self, yes: bool) -> Self throws never {
        self.is_allow_hyphen_values = yes;
        self
    }

    function allow_negative_numbers(self, yes: bool) -> Self throws never {
        self.is_allow_negative_numbers = yes;
        self
    }

    function global(self, yes: bool) -> Self throws never {
        self.is_global = yes;
        self
    }

    function last(self, yes: bool) -> Self throws never {
        self.is_last = yes;
        self
    }

    function ignore_case(self, yes: bool) -> Self throws never {
        self.is_ignore_case = yes;
        self
    }

    function overrides_with_self(self, yes: bool) -> Self throws never {
        self.is_overrides_with_self = yes;
        self
    }

    function conflicts_with(self, id: string) -> Self throws never {
        self.conflicts.push(id);
        self
    }

    function conflicts_with_all(self, ids: string[]) -> Self throws never {
        for (let id in ids) {
            self.conflicts.push(id);
        }
        self
    }

    function possible_values(self, values: PossibleValue[]) -> Self throws never {
        self.possible_vals = [...values];
        self
    }

    function possible_value_names(self, names: string[]) -> Self throws never {
        self.possible_vals = names.map((n) -> { PossibleValue.new(n) });
        self
    }

    function value_parser(self, parser: ValueParserFn) -> Self throws never {
        self.parser_fn = parser;
        self
    }

    // --- Introspection getters (matching clap::Arg) ---

    function get_id(self) -> string throws never {
        self.id
    }

    function get_short(self) -> string? throws never {
        self.short_name
    }

    function get_long(self) -> string? throws never {
        self.long_name
    }

    function get_action(self) -> ArgAction throws never {
        self.arg_action
    }

    function takes_values(self) -> bool throws never {
        action_takes_values(self.arg_action) && self.get_num_args().takes_values()
    }

    function is_positional(self) -> bool throws never {
        self.short_name == null && self.long_name == null
    }

    function is_required_set(self) -> bool throws never {
        self.is_required
    }

    function is_hide_set(self) -> bool throws never {
        self.hidden
    }

    function is_global_set(self) -> bool throws never {
        self.is_global
    }

    function is_require_equals_set(self) -> bool throws never {
        self.is_require_equals
    }

    function is_trailing_var_arg_set(self) -> bool throws never {
        self.is_trailing_var_arg
    }

    function is_allow_hyphen_values_set(self) -> bool throws never {
        self.is_allow_hyphen_values
    }

    function is_allow_negative_numbers_set(self) -> bool throws never {
        self.is_allow_negative_numbers
    }

    function is_last_set(self) -> bool throws never {
        self.is_last
    }

    function get_value_names(self) -> string[] throws never {
        self.val_names
    }

    function get_default_values(self) -> string[] throws never {
        self.default_vals
    }

    function get_env(self) -> string? throws never {
        self.env_var
    }

    function get_help(self) -> string? throws never {
        self.help_text
    }

    function get_long_help(self) -> string? throws never {
        self.long_help_text
    }

    function get_possible_values(self) -> PossibleValue[] throws never {
        self.possible_vals
    }

    function get_conflicts(self) -> string[] throws never {
        self.conflicts
    }

    function get_num_args(self) -> ValueRange throws never {
        let explicit = self.explicit_num_args;
        if (explicit) {
            return explicit;
        }
        if (!action_takes_values(self.arg_action)) {
            return ValueRange.exact(0);
        }
        if (
            self.is_positional()
                && (self.arg_action == ArgAction.Append || self.is_trailing_var_arg)
        ) {
            return ValueRange.at_least(if (self.is_required) { 1 } else { 0 });
        }
        ValueRange.exact(1)
    }

    /// Returns the display placeholder name for this argument's value(s),
    /// e.g. `"TRACE_FILE"` or `id.to_upper_case()`.
    function display_value_name(self) -> string throws never {
        if (self.val_names.length() > 0) {
            return self.val_names.join(" ");
        }
        self.id.to_upper_case()
    }

    /// Formats the value placeholder suffix for an option (e.g. `" <FILE>"`, `"[=<PREFIXES>...]"`, or `""`).
    function format_value_suffix(self) -> string throws never {
        if (!self.takes_values()) {
            return "";
        }
        let val_name = self.display_value_name();
        let range = self.get_num_args();
        let multi = if (range.max_values() > 1) { "..." } else { "" };
        if (!self.is_require_equals) {
            return ` <${val_name}>${multi}`;
        }
        if (range.min == 0) {
            `[=<${val_name}>${multi}]`
        } else {
            `=<${val_name}>${multi}`
        }
    }

    /// Formats the argument as shown in error messages and usage,
    /// e.g. `"--trace <TRACE_PATH>"`, `"-v"`, or `"<ORIGIN>"`.
    function display_name(self) -> string throws never {
        if (self.is_positional()) {
            let val_name = self.display_value_name();
            let base = if (self.is_required) {
                `<${val_name}>`
            } else {
                `[${val_name}]`
            };
            return if (self.get_num_args().max_values() > 1) {
                `${base}...`
            } else {
                base
            };
        }
        let flag = if let l: string = self.long_name {
            `--${l}`
        } else if let s: string = self.short_name {
            `-${s}`
        } else {
            self.id
        };
        `${flag}${self.format_value_suffix()}`
    }

    /// Matches a long flag name against this argument's primary long name or aliases.
    function matches_long(self, name: string) -> bool throws never {
        self.long_name == name || self.long_aliases.includes(name)
    }
}
