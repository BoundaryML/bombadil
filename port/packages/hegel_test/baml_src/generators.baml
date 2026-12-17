// Built-in generators and combinators for `hegel_test`.

// Printable ASCII characters (0x20..=0x7E).
const DEFAULT_ASCII_CHARSET: string = " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~";

// Rich ASCII + Unicode alphabet for `text()` covering ASCII, whitespace, quotes,
// Latin accents, Greek, Cyrillic, CJK, and emoji.
const DEFAULT_TEXT_CHARSET: string = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~\t\n\r\u{00e9}\u{00f1}\u{00fc}\u{00df}\u{03b1}\u{03b2}\u{03c6}\u{03c8}\u{0416}\u{044f}\u{4e2d}\u{6587}\u{3042}\u{1f680}";

/// Generate integers in the inclusive range `[min, max]`.
function integers(min: int, max: int) -> Generator<int> throws baml.errors.InvalidArgument {
    if (min > max) {
        throw baml.errors.InvalidArgument {
            message: `integers: min (${min}) must be <= max (${max})`,
        };
    }
    Generator {
        generate: (tc: TestCase) -> int { tc.draw_int_choice(min, max) },
    }
}

/// Generate booleans (`false` or `true`), shrinking toward `false`.
function booleans() -> Generator<bool> throws never {
    Generator {
        generate: (tc: TestCase) -> bool { tc.draw_int_choice(0, 1) == 1 },
    }
}

/// Generate finite floats in the inclusive range `[min, max]`.
function floats(min: float, max: float) -> Generator<float> throws baml.errors.InvalidArgument {
    if (!min.is_finite() || !max.is_finite()) {
        throw baml.errors.InvalidArgument {
            message: `floats: bounds must be finite, got [${min}, ${max}]`,
        };
    }
    if (min > max) {
        throw baml.errors.InvalidArgument {
            message: `floats: min (${min}) must be <= max (${max})`,
        };
    }
    Generator {
        generate: (tc: TestCase) -> float { tc.draw_float_choice(min, max) },
    }
}

/// Generate strings of length in `[min_len, max_len]` drawn from `charset`.
function strings(
    min_len: int,
    max_len: int,
    charset: string = DEFAULT_ASCII_CHARSET,
) -> Generator<string> throws baml.errors.InvalidArgument {
    validate_len_bounds("strings", min_len, max_len);
    let chars = split_chars(charset);
    if (!chars) {
        throw baml.errors.InvalidArgument {
            message: "strings: charset must not be empty",
        };
    }
    let last_idx = chars.length() - 1;
    Generator {
        generate: (tc: TestCase) -> string {
            let parts = tc.draw_sequence(min_len, max_len, (t) -> {
                chars[t.draw_int_choice(0, last_idx)]
            });
            parts.join("")
        },
    }
}

/// Generate Unicode text strings (defaults to length `0..=32` over ASCII + Unicode).
function text(min_len: int = 0, max_len: int = 32, charset: string? = null) -> Generator<string>
    throws baml.errors.InvalidArgument
{
    let alphabet = charset ?? DEFAULT_TEXT_CHARSET;
    strings(min_len, max_len, charset = alphabet)
}

/// Generate raw byte arrays (`uint8array`) of length in `[min_len, max_len]`.
function bytes(min_len: int, max_len: int) -> Generator<uint8array>
    throws baml.errors.InvalidArgument
{
    validate_len_bounds("bytes", min_len, max_len);
    Generator {
        generate: (tc: TestCase) -> uint8array {
            let raw = tc.draw_sequence(min_len, max_len, (t) -> { t.draw_int_choice(0, 255) });
            uint8array.from_array(raw) catch (e) {
                baml.errors.InvalidArgument => baml.sys.panic(e.message),
            }
        },
    }
}

/// Generate lists of length in `[min_len, max_len]` with elements from `gen`.
function lists<T>(gen: Generator<T>, min_len: int, max_len: int) -> Generator<T[]>
    throws baml.errors.InvalidArgument
{
    validate_len_bounds("lists", min_len, max_len);
    Generator {
        generate: (tc: TestCase) -> T[] { tc.draw_sequence(min_len, max_len, gen.generate) },
    }
}

/// Pick one element uniformly from a non-empty list `items`.
function sampled_from<T>(items: T[]) -> Generator<T> throws baml.errors.InvalidArgument {
    if (!items) {
        throw baml.errors.InvalidArgument {
            message: "sampled_from: items must not be empty",
        };
    }
    let last_idx = items.length() - 1;
    let copy = [...items];
    Generator {
        generate: (tc: TestCase) -> T { copy[tc.draw_int_choice(0, last_idx)] },
    }
}

/// Pick one generator from `gens` and draw a value from it.
function one_of<T>(gens: Generator<T>[]) -> Generator<T> throws baml.errors.InvalidArgument {
    if (!gens) {
        throw baml.errors.InvalidArgument {
            message: "one_of: gens must not be empty",
        };
    }
    let last_idx = gens.length() - 1;
    let copy = [...gens];
    Generator {
        generate: (tc: TestCase) -> T {
            let chosen = copy[tc.draw_int_choice(0, last_idx)];
            (chosen.generate)(tc)
        },
    }
}

/// Generate either `null` or a value drawn from `gen` (shrinking toward `null`).
function optional<T>(gen: Generator<T>) -> Generator<T?> throws never {
    Generator {
        generate: (tc: TestCase) -> T? {
            if (tc.draw_int_choice(0, 1) == 0) {
                null
            } else {
                (gen.generate)(tc)
            }
        },
    }
}

/// Always yield the constant `value` without consuming random choices.
function just<T>(value: T) -> Generator<T> throws never {
    Generator {
        generate: (tc: TestCase) -> T { value },
    }
}

/// Generate a random permutation of `items` (shrinking toward the input order).
function permutations<T>(items: T[]) -> Generator<T[]> throws never {
    let source = [...items];
    Generator {
        generate: (tc: TestCase) -> T[] {
            let result = [...source];
            let n = result.length();
            let i = 0;
            while (i + 1 < n) {
                let offset = tc.draw_int_choice(0, n - 1 - i);
                if (offset > 0) {
                    let j = i + offset;
                    let tmp = result[i];
                    result[i] = result[j];
                    result[j] = tmp;
                }
                i += 1;
            }
            result
        },
    }
}

/// Build a composite generator from a custom draw function.
function from_fn<T>(
    f: (TestCase) -> T throws Rejected | baml.errors.InvalidArgument,
) -> Generator<T> throws never {
    Generator { generate: f }
}

/// Lazily construct a generator on each draw (useful for recursive data structures).
function lazy<T>(
    make: () -> Generator<T> throws Rejected | baml.errors.InvalidArgument,
) -> Generator<T> throws never {
    Generator {
        generate: (tc: TestCase) -> T {
            let gen = make();
            (gen.generate)(tc)
        },
    }
}

/// Combine two generators into a 2-tuple generator.
function tuples2<A, B>(a: Generator<A>, b: Generator<B>) -> Generator<(A, B)> throws never {
    Generator {
        generate: (tc: TestCase) -> (A, B) { ((a.generate)(tc), (b.generate)(tc)) },
    }
}

/// Combine three generators into a 3-tuple generator.
function tuples3<A, B, C>(a: Generator<A>, b: Generator<B>, c: Generator<C>) -> Generator<(A, B, C)>
    throws never
{
    Generator {
        generate: (tc: TestCase) -> (A, B, C) {
            ((a.generate)(tc), (b.generate)(tc), (c.generate)(tc))
        },
    }
}

// --- Internal helpers ---

function validate_len_bounds(name: string, min_len: int, max_len: int) -> void
    throws baml.errors.InvalidArgument
{
    if (min_len < 0) {
        throw baml.errors.InvalidArgument {
            message: `${name}: min_len (${min_len}) must be >= 0`,
        };
    }
    if (min_len > max_len) {
        throw baml.errors.InvalidArgument {
            message: `${name}: min_len (${min_len}) must be <= max_len (${max_len})`,
        };
    }
}

function split_chars(s: string) -> string[] throws never {
    let chars: string[] = [];
    let i = 0;
    let n = s.length();
    while (i < n) {
        if let ch: string = s.at(i) {
            chars.push(ch);
        }
        i += 1;
    }
    chars
}
