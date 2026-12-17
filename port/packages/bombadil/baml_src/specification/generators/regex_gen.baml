// Pure-BAML regular expression parser and string sampler.
// Used by `StringGenerator.Email`, `StringGenerator.Regexp`, and property tests.

/// Raised when a regex pattern cannot be compiled for string generation.
class RegexGenError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

class _ReEmpty {}

class _ReLiteral {
    cp: int,
}

class _ReClass {
    ranges: (int, int)[],
    negated: bool,
}

class _ReSeq {
    items: _ReNode[],
}

class _ReAlt {
    branches: _ReNode[],
}

class _ReRepeat {
    inner: _ReNode,
    min: int,
    max: int?,
}

type _ReNode = _ReEmpty | _ReLiteral | _ReClass | _ReSeq | _ReAlt | _ReRepeat;

/// Compiled regular expression ready to sample matching strings.
class RegexGen {
    pattern: string,
    _root: _ReNode,
    _max_repeat: int,

    /// Compiles `pattern` for sampling with unbounded repetition cap `max_repeat`.
    /// Validates `pattern` against `baml.regex.new` so semantics stay consistent.
    function compile(pattern: string, max_repeat: int = 100) -> RegexGen throws RegexGenError {
        baml.regex.new(pattern) catch (e) {
            let re: baml.regex.Error => throw RegexGenError {
                message: `invalid regex "${pattern}": ${re.to_string()}`,
            },
        };
        let parser = _RegexParser.new(pattern);
        let root_node = parser.parse_alt();
        if (parser.pos < parser.cps.length()) {
            throw RegexGenError {
                message: `unexpected token at index ${parser.pos} in regex "${pattern}"`,
            };
        }
        RegexGen {
            pattern: pattern,
            _root: root_node,
            _max_repeat: max_repeat,
        }
    }

    /// Generates a random string matching this regex using `rng`.
    function sample(self, rng: baml.random.Rng) -> string throws never {
        let cps: int[] = [];
        _emit_node(self._root, self._max_repeat, cps, (lo, hi) -> {
            _rng_inclusive(rng, lo, hi)
        });
        string.from_code_points(cps) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(`invalid code point: ${e.message}`),
        }
    }

    /// Generates a string matching this regex using a Hegel `TestCase` (shrinkable).
    function sample_hegel(self, tc: hegel_test.TestCase) -> string throws never {
        let cps: int[] = [];
        _emit_node(self._root, self._max_repeat, cps, (lo, hi) -> {
            tc.draw_int_choice(lo, hi)
        });
        string.from_code_points(cps) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(`invalid code point: ${e.message}`),
        }
    }
}

/// Convenience helper: compiles `pattern` and returns a Hegel `Generator<string>`.
function from_regex(pattern: string, max_repeat: int = 16) -> hegel_test.Generator<string>
    throws RegexGenError
{
    let compiled = RegexGen.compile(pattern, max_repeat = max_repeat);
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        compiled.sample_hegel(tc)
    })
}

function _rng_inclusive(rng: baml.random.Rng, lo: int, hi: int) -> int throws never {
    if (lo >= hi) {
        return lo;
    }
    int.random(lo, hi + 1, rng = rng) catch (e) {
        baml.errors.InvalidArgument => lo,
    }
}

// ============================================================================
// Recursive-descent regex parser
// ============================================================================

const _CP_PIPE: int = 0x7C;
const _CP_LPAREN: int = 0x28;
const _CP_RPAREN: int = 0x29;
const _CP_LBRACKET: int = 0x5B;
const _CP_RBRACKET: int = 0x5D;
const _CP_LBRACE: int = 0x7B;
const _CP_RBRACE: int = 0x7D;
const _CP_STAR: int = 0x2A;
const _CP_PLUS: int = 0x2B;
const _CP_QMARK: int = 0x3F;
const _CP_DOT: int = 0x2E;
const _CP_CARET: int = 0x5E;
const _CP_DOLLAR: int = 0x24;
const _CP_BSLASH: int = 0x5C;
const _CP_DASH: int = 0x2D;
const _CP_COLON: int = 0x3A;
const _CP_COMMA: int = 0x2C;

class _RegexParser {
    cps: int[],
    pos: int,

    function new(pattern: string) -> _RegexParser throws never {
        let cps: int[] = [];
        let i = 0;
        let n = pattern.length();
        while (i < n) {
            cps.push(pattern.code_point_at(i) ?? 0);
            i += 1;
        }
        _RegexParser { cps: cps, pos: 0 }
    }

    function peek(self) -> int? throws never {
        self.cps.at(self.pos)
    }

    function next(self) -> int? throws never {
        let cp = self.cps.at(self.pos) ?? return null;
        self.pos += 1;
        cp
    }

    function parse_alt(self) -> _ReNode throws RegexGenError {
        let branches: _ReNode[] = [self.parse_seq()];
        while (self.peek() == _CP_PIPE) {
            self.pos += 1;
            branches.push(self.parse_seq());
        }
        if (branches.length() == 1) {
            branches[0]
        } else {
            _ReAlt { branches: branches }
        }
    }

    function parse_seq(self) -> _ReNode throws RegexGenError {
        let items: _ReNode[] = [];
        while let cp: int = self.peek() {
            if (cp == _CP_PIPE || cp == _CP_RPAREN) {
                break;
            }
            let atom = self.parse_atom();
            let quantified = self.parse_quantifier(atom);
            items.push(quantified);
        }
        if (items.length() == 0) {
            _ReEmpty {}
        } else if (items.length() == 1) {
            items[0]
        } else {
            _ReSeq { items: items }
        }
    }

    function parse_atom(self) -> _ReNode throws RegexGenError {
        let cp = self.next()
            ?? throw RegexGenError {
                message: "unexpected end of regex",
            };
        match (cp) {
            0x28 => self.parse_group(), // '('
            0x5B => self.parse_class(), // '['
            0x2E => _ReClass {
                // '.'
                ranges: [(0x20, 0x7E)],
                negated: false,
            },
            0x5E | 0x24 => _ReEmpty {}, // '^' | '$'
            0x5C => self.parse_escape_atom(), // '\\'
            _ => _ReLiteral { cp: cp },
        }
    }

    function parse_group(self) -> _ReNode throws RegexGenError {
        // Handle non-capturing `(?:...)` or flag groups `(?i:...)` / `(?i)`.
        if (self.peek() == _CP_QMARK) {
            self.pos += 1;
            while let ch: int = self.peek() {
                if (ch == _CP_COLON) {
                    self.pos += 1;
                    break;
                }
                if (ch == _CP_RPAREN) {
                    self.pos += 1;
                    return _ReEmpty {};
                }
                self.pos += 1;
            }
        }
        let inner = self.parse_alt();
        let close = self.next();
        if (close != _CP_RPAREN) {
            throw RegexGenError {
                message: "unclosed group in regex",
            };
        }
        inner
    }

    function parse_quantifier(self, atom: _ReNode) -> _ReNode throws never {
        let cp = self.peek() ?? return atom;
        let node: _ReNode = match (cp) {
            0x2A => {
                // '*'
                self.pos += 1;
                _ReRepeat {
                    inner: atom,
                    min: 0,
                    max: null,
                }
            },
            0x2B => {
                // '+'
                self.pos += 1;
                _ReRepeat {
                    inner: atom,
                    min: 1,
                    max: null,
                }
            },
            0x3F => {
                // '?'
                self.pos += 1;
                _ReRepeat {
                    inner: atom,
                    min: 0,
                    max: 1,
                }
            },
            0x7B => self.parse_brace_quantifier(atom), // '{'
            _ => return atom,
        };
        // Consume optional lazy modifier (`?`).
        if (self.peek() == _CP_QMARK) {
            self.pos += 1;
        }
        node
    }

    function parse_brace_quantifier(self, atom: _ReNode) -> _ReNode throws never {
        let saved = self.pos;
        self.pos += 1;
        let min_val = self.parse_uint();
        let min_n = min_val ?? {
            self.pos = saved;
            return atom;
        };
        let next_cp = self.peek();
        if (next_cp == _CP_RBRACE) {
            self.pos += 1;
            return _ReRepeat {
                inner: atom,
                min: min_n,
                max: min_n,
            };
        }
        if (next_cp != _CP_COMMA) {
            self.pos = saved;
            return atom;
        }
        self.pos += 1;
        if (self.peek() == _CP_RBRACE) {
            self.pos += 1;
            return _ReRepeat {
                inner: atom,
                min: min_n,
                max: null,
            };
        }
        let max_n = self.parse_uint();
        if (max_n != null && self.peek() == _CP_RBRACE) {
            self.pos += 1;
            return _ReRepeat {
                inner: atom,
                min: min_n,
                max: max_n,
            };
        }
        self.pos = saved;
        atom
    }

    function parse_uint(self) -> int? throws never {
        let start = self.pos;
        let acc = 0;
        while let cp: int = self.peek() {
            if (cp < 0x30 || cp > 0x39) {
                break;
            }
            acc = acc * 10 + (cp - 0x30);
            self.pos += 1;
        }
        if (self.pos == start) {
            null
        } else {
            acc
        }
    }

    function parse_class(self) -> _ReNode throws RegexGenError {
        let negated = self.peek() == _CP_CARET;
        if (negated) {
            self.pos += 1;
        }
        let ranges: (int, int)[] = [];
        let first = true;
        while let cp: int = self.peek() {
            if (cp == _CP_RBRACKET && !first) {
                self.pos += 1;
                return _ReClass {
                    ranges: ranges,
                    negated: negated,
                };
            }
            first = false;
            self.parse_class_item(ranges);
        }
        throw RegexGenError {
            message: "unclosed character class in regex",
        };
    }

    function parse_class_item(self, out: (int, int)[]) -> void throws RegexGenError {
        let cp = self.next()
            ?? throw RegexGenError {
                message: "unexpected end in character class",
            };
        if (cp == _CP_BSLASH) {
            let escaped = self.parse_class_escape();
            for (let r in escaped) {
                out.push(r);
            }
            // Support single-char escape as range start, e.g. `\x20-\x7e`.
            if (
                escaped.length() == 1
                    && escaped[0].0 == escaped[0].1
                    && self.peek() == _CP_DASH
                    && self.cps.at(self.pos + 1) != _CP_RBRACKET
            ) {
                self.pos += 1;
                let hi = self.parse_class_single_cp();
                out[out.length() - 1] = (escaped[0].0, hi);
            }
            return;
        }
        if (self.peek() == _CP_DASH && self.cps.at(self.pos + 1) != _CP_RBRACKET) {
            self.pos += 1;
            let hi = self.parse_class_single_cp();
            out.push((cp, hi));
        } else {
            out.push((cp, cp));
        }
    }

    function parse_class_single_cp(self) -> int throws RegexGenError {
        let cp = self.next()
            ?? throw RegexGenError {
                message: "unexpected end in character class range",
            };
        if (cp != _CP_BSLASH) {
            return cp;
        }
        let escaped = self.parse_class_escape();
        if (escaped.length() == 1 && escaped[0].0 == escaped[0].1) {
            escaped[0].0
        } else {
            throw RegexGenError {
                message: "invalid range endpoint in character class",
            };
        }
    }

    function parse_escape_atom(self) -> _ReNode throws RegexGenError {
        let ch = self.next()
            ?? throw RegexGenError {
                message: "trailing backslash in regex",
            };
        match (ch) {
            0x64 => _ReClass {
                ranges: _DIGIT_RANGES,
                negated: false,
            }, // \d
            0x44 => _ReClass {
                ranges: _DIGIT_RANGES,
                negated: true,
            }, // \D
            0x77 => _ReClass {
                ranges: _WORD_RANGES,
                negated: false,
            }, // \w
            0x57 => _ReClass {
                ranges: _WORD_RANGES,
                negated: true,
            }, // \W
            0x73 => _ReClass {
                ranges: _SPACE_RANGES,
                negated: false,
            }, // \s
            0x53 => _ReClass {
                ranges: _SPACE_RANGES,
                negated: true,
            }, // \S
            0x62 | 0x42 | 0x41 | 0x7A | 0x5A => _ReEmpty {}, // \b \B \A \z \Z
            _ => _ReLiteral {
                cp: self.decode_char_escape(ch),
            },
        }
    }

    function parse_class_escape(self) -> (int, int)[] throws RegexGenError {
        let ch = self.next()
            ?? throw RegexGenError {
                message: "trailing backslash in character class",
            };
        match (ch) {
            0x64 => _DIGIT_RANGES,
            0x44 => _complement_ascii(_DIGIT_RANGES),
            0x77 => _WORD_RANGES,
            0x57 => _complement_ascii(_WORD_RANGES),
            0x73 => _SPACE_RANGES,
            0x53 => _complement_ascii(_SPACE_RANGES),
            _ => {
                let cp = self.decode_char_escape(ch);
                [(cp, cp)]
            },
        }
    }

    function decode_char_escape(self, ch: int) -> int throws RegexGenError {
        match (ch) {
            0x6E => 0x0A, // \n
            0x72 => 0x0D, // \r
            0x74 => 0x09, // \t
            0x66 => 0x0C, // \f
            0x76 => 0x0B, // \v
            0x30 => 0x00, // \0
            0x78 => self.parse_hex_fixed(2), // \xHH
            0x75 => self.parse_unicode_escape(), // \uHHHH or \u{...}
            _ => ch,
        }
    }

    function parse_hex_fixed(self, digits: int) -> int throws RegexGenError {
        let acc = 0;
        let i = 0;
        while (i < digits) {
            let cp = self.next()
                ?? throw RegexGenError {
                    message: "incomplete hex escape in regex",
                };
            let nib = _hex_digit(cp)
                ?? throw RegexGenError {
                    message: "invalid hex escape in regex",
                };
            acc = (acc << 4) | nib;
            i += 1;
        }
        acc
    }

    function parse_unicode_escape(self) -> int throws RegexGenError {
        if (self.peek() != _CP_LBRACE) {
            return self.parse_hex_fixed(4);
        }
        self.pos += 1;
        let acc = 0;
        let count = 0;
        while let cp: int = self.next() {
            if (cp == _CP_RBRACE) {
                if (count == 0) {
                    throw RegexGenError {
                        message: "empty unicode escape in regex",
                    };
                }
                return acc;
            }
            let nib = _hex_digit(cp)
                ?? throw RegexGenError {
                    message: "invalid unicode escape in regex",
                };
            acc = (acc << 4) | nib;
            count += 1;
        }
        throw RegexGenError {
            message: "unclosed unicode escape in regex",
        };
    }
}

const _DIGIT_RANGES: (int, int)[] = [(0x30, 0x39)];
const _WORD_RANGES: (int, int)[] = [(0x30, 0x39), (0x41, 0x5A), (0x5F, 0x5F), (0x61, 0x7A)];
const _SPACE_RANGES: (int, int)[] = [(0x09, 0x0D), (0x20, 0x20)];

function _hex_digit(cp: int) -> int? throws never {
    if (cp >= 0x30 && cp <= 0x39) {
        cp - 0x30
    } else if (cp >= 0x41 && cp <= 0x46) {
        cp - 0x41 + 10
    } else if (cp >= 0x61 && cp <= 0x66) {
        cp - 0x61 + 10
    } else {
        null
    }
}

function _complement_ascii(excluded: (int, int)[]) -> (int, int)[] throws never {
    let result: (int, int)[] = [];
    let cp = 0x20;
    while (cp <= 0x7E) {
        if (!_in_ranges(cp, excluded)) {
            if (result.length() > 0 && result[result.length() - 1].1 + 1 == cp) {
                let prev = result[result.length() - 1];
                result[result.length() - 1] = (prev.0, cp);
            } else {
                result.push((cp, cp));
            }
        }
        cp += 1;
    }
    if (result.length() > 0) {
        return result;
    }
    // Fallback if all printable ASCII was excluded: pick from Latin-1 supplement.
    let fb = 0xA0;
    while (fb <= 0xFF) {
        if (!_in_ranges(fb, excluded)) {
            result.push((fb, fb));
        }
        fb += 1;
    }
    result
}

function _in_ranges(cp: int, ranges: (int, int)[]) -> bool throws never {
    for (let r in ranges) {
        if (cp >= r.0 && cp <= r.1) {
            return true;
        }
    }
    false
}

// ============================================================================
// AST sampling
// ============================================================================

function _emit_node(
    node: _ReNode,
    max_repeat: int,
    out: int[],
    draw_inclusive: (int, int) -> int throws never,
) -> void throws never {
    match (node) {
        _ReEmpty => {},
        let lit: _ReLiteral => {
            out.push(lit.cp);
        },
        let cls: _ReClass => {
            let effective = if (cls.negated) {
                _complement_ascii(cls.ranges)
            } else {
                cls.ranges
            };
            if (effective.length() > 0) {
                out.push(_sample_ranges(effective, draw_inclusive));
            }
        },
        let seq: _ReSeq => {
            for (let item in seq.items) {
                _emit_node(item, max_repeat, out, draw_inclusive);
            }
        },
        let alt: _ReAlt => {
            if (alt.branches.length() > 0) {
                let idx = draw_inclusive(0, alt.branches.length() - 1);
                _emit_node(alt.branches[idx], max_repeat, out, draw_inclusive);
            }
        },
        let rep: _ReRepeat => {
            let hi = rep.max ?? (rep.min + max_repeat);
            let count = draw_inclusive(rep.min, hi);
            let i = 0;
            while (i < count) {
                _emit_node(rep.inner, max_repeat, out, draw_inclusive);
                i += 1;
            }
        },
    }
}

function _sample_ranges(ranges: (int, int)[], draw_inclusive: (int, int) -> int throws never) -> int
    throws never
{
    let total = 0;
    for (let r in ranges) {
        if (r.1 >= r.0) {
            total += r.1 - r.0 + 1;
        }
    }
    if (total <= 0) {
        return 0x20;
    }
    let pick = draw_inclusive(0, total - 1);
    for (let r in ranges) {
        if (r.1 >= r.0) {
            let size = r.1 - r.0 + 1;
            if (pick < size) {
                return r.0 + pick;
            }
            pick -= size;
        }
    }
    ranges[0].0
}

testset "regex_gen" {
    test "samples_matching_strings_for_diverse_patterns" {
        let seed = uint8array.from_array([
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            26,
            27,
            28,
            29,
            30,
            31,
            32,
        ]);
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = seed);
        let patterns = [
            `^[a-z]{3,5}-[0-9]{2}$`,
            `^(foo|bar|baz)(?:_\\d+)?$`,
            `^[^0-9]{4}$`,
            `^\\w{2,6}\\s\\d{1,3}$`,
            `^[\\x41-\\x46]{4}$`,
            `^\\u{0041}+\\u0042?$`,
            `^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,6}$`,
        ];
        for (let pat in patterns) {
            let gen = RegexGen.compile(pat, max_repeat = 8);
            let checker = baml.regex.new(pat);
            let i = 0;
            while (i < 15) {
                let sample = gen.sample(rng);
                assert.is_true(checker.has_match(sample));
                i += 1;
            }
        }

        let failed = {
            RegexGen.compile(`[unclosed`);
            false
        } catch (e) {
            RegexGenError => true,
        };
        assert.is_true(failed)
    }
}
