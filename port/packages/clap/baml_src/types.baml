/// How an argument behaves when matched on the command line.
enum ArgAction {
    /// Store a single value (errors if specified more than once unless overridden).
    Set,
    /// Store `true` when the flag is present (default `false`).
    SetTrue,
    /// Store `false` when the flag is present (default `true`).
    SetFalse,
    /// Append values from every occurrence into a list.
    Append,
    /// Count the number of occurrences of the flag.
    Count,
    /// Display help information and exit.
    Help,
    /// Display version information and exit.
    Version,
}

/// Returns true if an argument with this action accepts value tokens.
function action_takes_values(action: ArgAction) -> bool throws never {
    action is ArgAction.Set | ArgAction.Append
}

/// Where a matched argument's value originated.
enum ValueSource {
    CommandLine,
    EnvVariable,
    DefaultValue,
}

/// Inclusive range `[min, max]` of value counts accepted by an argument.
/// A `null` `max` means unbounded (`min..`).
class ValueRange {
    min: int,
    max: int?,

    function exact(n: int) -> ValueRange throws never {
        ValueRange { min: n, max: n }
    }

    function range(min: int, max: int) -> ValueRange throws never {
        ValueRange { min: min, max: max }
    }

    function at_least(min: int) -> ValueRange throws never {
        ValueRange {
            min: min,
            max: null,
        }
    }

    function min_values(self) -> int throws never {
        self.min
    }

    function max_values(self) -> int throws never {
        self.max ?? int.max_value()
    }

    function is_unbounded(self) -> bool throws never {
        self.max == null
    }

    function takes_values(self) -> bool throws never {
        self.max_values() > 0
    }

    function contains(self, count: int) -> bool throws never {
        count >= self.min && count <= self.max_values()
    }
}

/// A single allowed value for an enum-like argument.
class PossibleValue {
    name: string,
    help_text: string?,
    aliases: string[],
    hidden: bool,

    function new(name: string) -> PossibleValue throws never {
        PossibleValue {
            name: name,
            help_text: null,
            aliases: [],
            hidden: false,
        }
    }

    function help(self, text: string) -> Self throws never {
        self.help_text = text;
        self
    }

    function alias(self, name: string) -> Self throws never {
        self.aliases.push(name);
        self
    }

    function hide(self, yes: bool) -> Self throws never {
        self.hidden = yes;
        self
    }

    function get_name(self) -> string throws never {
        self.name
    }

    function get_help(self) -> string? throws never {
        self.help_text
    }

    function is_hide_set(self) -> bool throws never {
        self.hidden
    }

    function matches(self, candidate: string, ignore_case: bool) -> bool throws never {
        if (ignore_case) {
            let needle = candidate.to_lower_case();
            self.name.to_lower_case() == needle
                || self.aliases.some((a) -> { a.to_lower_case() == needle })
        } else {
            self.name == candidate || self.aliases.includes(candidate)
        }
    }
}

/// Error thrown by a value parser when an argument value is invalid.
class ValueParseError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// Function type for validating (and optionally normalizing) an argument value.
type ValueParserFn = (string) -> string throws ValueParseError;

/// Built-in value parsers matching common `clap::builder` parsers.
class ValueParsers {
    /// Rejects empty strings (matches `clap::builder::NonEmptyStringValueParser`).
    function non_empty_string() -> ValueParserFn throws never {
        (raw: string) -> string {
            if (!raw) {
                throw ValueParseError {
                    message: "a value is required, cannot be empty",
                };
            }
            raw
        }
    }

    /// Validates a signed 64-bit base-10 integer.
    function int_parser() -> ValueParserFn throws never {
        (raw: string) -> string {
            let _ = int.parse(raw) catch (e) {
                baml.errors.ParseError => throw ValueParseError {
                    message: `invalid digit found in string '${raw}'`,
                },
            };
            raw
        }
    }

    /// Validates a base-10 integer within inclusive `[min, max]`.
    function int_range(min: int, max: int) -> ValueParserFn throws never {
        (raw: string) -> string {
            let n = int.parse(raw) catch (e) {
                baml.errors.ParseError => throw ValueParseError {
                    message: `invalid digit found in string '${raw}'`,
                },
            };
            if (n < min || n > max) {
                throw ValueParseError {
                    message: `${n} is not in ${min}..=${max}`,
                };
            }
            raw
        }
    }

    /// Validates a `u16` (`0..=65535`).
    function u16_parser() -> ValueParserFn throws never {
        ValueParsers.int_range(0, 65535)
    }

    /// Validates a non-negative integer (`>= 0`).
    function non_negative_int() -> ValueParserFn throws never {
        ValueParsers.int_range(0, int.max_value())
    }

    /// Validates a strictly positive integer (`>= 1`, matching `NonZeroUsize`).
    function non_zero_usize() -> ValueParserFn throws never {
        ValueParsers.int_range(1, int.max_value())
    }

    /// Validates a floating-point number.
    function float_parser() -> ValueParserFn throws never {
        (raw: string) -> string {
            let _ = float.parse(raw) catch (e) {
                baml.errors.ParseError => throw ValueParseError {
                    message: `invalid float literal '${raw}'`,
                },
            };
            raw
        }
    }

    /// Validates a boolean string (`true`/`false`).
    function bool_parser() -> ValueParserFn throws never {
        (raw: string) -> string {
            match (raw.to_lower_case()) {
                "true" => "true",
                "false" => "false",
                _ => throw ValueParseError {
                    message: `invalid boolean value '${raw}' (expected 'true' or 'false')`,
                },
            }
        }
    }

    /// Validates that a value matches one of `values`.
    function possible_values(values: string[], ignore_case: bool = false) -> ValueParserFn
        throws never
    {
        (raw: string) -> string {
            let matched = values.find((v) -> {
                if (ignore_case) {
                    v.to_lower_case() == raw.to_lower_case()
                } else {
                    v == raw
                }
            });
            matched
                ?? throw ValueParseError {
                    message: `invalid value '${raw}' [possible values: ${values.join(", ")}]`,
                }
        }
    }
}

/// Classification of a `ParseError`, distinguishing help/version exits from usage errors.
enum ParseErrorKind {
    DisplayHelp,
    DisplayHelpOnMissingArgumentOrSubcommand,
    DisplayVersion,
    InvalidValue,
    UnknownArgument,
    InvalidSubcommand,
    MissingRequiredArgument,
    MissingSubcommand,
    ArgumentConflict,
    TooManyValues,
    TooFewValues,
    WrongNumberOfValues,
    NoEquals,
    ValueValidation,
}

/// Typed CLI parsing error, matching `clap::Error`.
///
/// `DisplayHelp` and `DisplayVersion` have `use_stderr() == false` and `exit_code() == 0`.
/// All other error kinds have `use_stderr() == true` and `exit_code() == 2`.
class ParseError {
    kind: ParseErrorKind,
    message: string,

    function use_stderr(self) -> bool throws never {
        !(self.kind is ParseErrorKind.DisplayHelp | ParseErrorKind.DisplayVersion)
    }

    function exit_code(self) -> int throws never {
        if (self.use_stderr()) {
            2
        } else {
            0
        }
    }

    function print(self) -> void throws never {
        if (self.use_stderr()) {
            baml.io.eprint(self.message);
        } else {
            baml.io.print(self.message);
        }
    }

    function exit(self) -> never throws never {
        self.print();
        baml.sys.exit(self.exit_code())
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// Recorded state for a single matched argument.
class MatchedArg {
    values: string[],
    flag_value: bool?,
    count: int,
    source: ValueSource,
}

/// Name and parsed arguments of a matched subcommand.
class SubcommandMatch {
    name: string,
    matches: ArgMatches,
}

/// Container for parsed argument values and matched subcommand, matching `clap::ArgMatches`.
class ArgMatches {
    args: map<string, MatchedArg>,
    sub: SubcommandMatch?,

    function empty() -> ArgMatches throws never {
        ArgMatches {
            args: {},
            sub: null,
        }
    }

    function contains_id(self, id: string) -> bool throws never {
        self.args.get(id) != null
    }

    function value_source(self, id: string) -> ValueSource? throws never {
        self.args.get(id)?.source
    }

    /// Returns the last (or only) value matched for `id`, or `null` if absent.
    function get_one(self, id: string) -> string? throws never {
        let entry = self.args.get(id) ?? return null;
        if (entry.values.length() == 0) {
            return null;
        }
        entry.values.at(entry.values.length() - 1)
    }

    /// Returns the single matched value for `id`, throwing if missing.
    function get_one_required(self, id: string) -> string throws baml.errors.InvalidArgument {
        self.get_one(id)
            ?? throw baml.errors.InvalidArgument {
                message: `missing required argument '${id}'`,
            }
    }

    /// Returns all values matched for `id` (empty array if absent or 0-arg match).
    function get_many(self, id: string) -> string[] throws never {
        self.args.get(id)?.values ?? []
    }

    /// Returns the boolean flag value for `id` (`false` if absent).
    function get_flag(self, id: string) -> bool throws never {
        self.args.get(id)?.flag_value ?? false
    }

    /// Returns the occurrence count for a counted flag (`0` if absent).
    function get_count(self, id: string) -> int throws never {
        self.args.get(id)?.count ?? 0
    }

    /// Parses the matched value for `id` as an `int`, or `null` if absent.
    function get_int(self, id: string) -> int? throws baml.errors.ParseError {
        let raw = self.get_one(id) ?? return null;
        int.parse(raw)
    }

    /// Parses the matched value for `id` as a `float`, or `null` if absent.
    function get_float(self, id: string) -> float? throws baml.errors.ParseError {
        let raw = self.get_one(id) ?? return null;
        float.parse(raw)
    }

    /// Returns the matched subcommand name and its `ArgMatches`, if any.
    function subcommand(self) -> SubcommandMatch? throws never {
        self.sub
    }

    /// Returns the matched subcommand name, if any.
    function subcommand_name(self) -> string? throws never {
        self.sub?.name
    }

    /// Returns the `ArgMatches` for the named subcommand if it was matched.
    function subcommand_matches(self, name: string) -> ArgMatches? throws never {
        let sub = self.sub ?? return null;
        if (sub.name == name) {
            sub.matches
        } else {
            null
        }
    }
}
