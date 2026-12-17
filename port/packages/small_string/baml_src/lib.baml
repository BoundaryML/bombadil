/// Maximum number of Unicode scalar values (`char`s) stored inline before
/// spilling to heap storage.
const STRING_INLINE_CHARS_COUNT_MAX: int = 4;

const NUL_CHAR: string = "\0";

/// Raised when a negative size is passed to `SmallString.null_with_size`.
class InvalidSize {
    size: int,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `invalid SmallString size: ${self.size} (must be non-negative)`
        }
    }
}

/// Raised when a character array or mutation receives a string whose character
/// length is not 1.
class InvalidChar {
    value: string,
    index: int,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `expected single Unicode character at index ${self.index}, got length ${self.value.length()}`
        }
    }
}

/// Raised when an integer is not a valid Unicode scalar value.
class InvalidCodePoint {
    code_point: int,
    index: int,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `invalid Unicode scalar value ${self.code_point} at index ${self.index}`
        }
    }
}

/// Raised when a mutating index is outside `[0, len)`.
class IndexOutOfBounds {
    index: int,
    len: int,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `SmallString index ${self.index} out of bounds for length ${self.len}`
        }
    }
}

/// Raised when writing a buffer whose length does not match `SmallString.len()`.
class LengthMismatch {
    expected: int,
    actual: int,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `SmallString buffer length mismatch: expected ${self.expected}, got ${self.actual}`
        }
    }
}

/// Errors produced by `SmallString` constructors and in-place mutators.
type SmallStringError = InvalidSize
    | InvalidChar
    | InvalidCodePoint
    | IndexOutOfBounds
    | LengthMismatch;

/// Inline storage holding up to `STRING_INLINE_CHARS_COUNT_MAX` characters in a
/// NUL-padded fixed-size buffer of length `STRING_INLINE_CHARS_COUNT_MAX`.
class InlineStorage {
    buffer: string[],
    size: int,
}

/// Heap storage holding more than `STRING_INLINE_CHARS_COUNT_MAX` characters.
class HeapStorage {
    chars: string[],
}

/// Backing representation of a `SmallString`.
type SmallStringStorage = InlineStorage | HeapStorage;

/// A string stored inline for small grapheme clusters (up to
/// `STRING_INLINE_CHARS_COUNT_MAX` Unicode scalar values), and on the heap for
/// larger clusters.
class SmallString {
    storage: SmallStringStorage,

    /// Constructs an empty inline `SmallString`.
    function empty() -> Self throws never {
        SmallString {
            storage: InlineStorage {
                buffer: NUL_CHAR.repeat(STRING_INLINE_CHARS_COUNT_MAX).chars(),
                size: 0,
            },
        }
    }

    /// Constructs a `SmallString` filled with `size` NUL characters (`'\0'`),
    /// stored inline when `size <= STRING_INLINE_CHARS_COUNT_MAX` and on the
    /// heap otherwise.
    function null_with_size(size: int) -> Self throws InvalidSize {
        if (size < 0) {
            throw InvalidSize { size: size };
        }
        if (size <= STRING_INLINE_CHARS_COUNT_MAX) {
            SmallString {
                storage: InlineStorage {
                    buffer: NUL_CHAR.repeat(STRING_INLINE_CHARS_COUNT_MAX).chars(),
                    size: size,
                },
            }
        } else {
            SmallString {
                storage: HeapStorage {
                    chars: NUL_CHAR.repeat(size).chars(),
                },
            }
        }
    }

    /// Constructs a `SmallString` from a slice of single-character strings.
    function from_chars(chars: string[]) -> Self throws InvalidChar {
        _validate_chars(chars);
        _from_validated_chars(chars)
    }

    /// Constructs a `SmallString` from a slice of Unicode scalar values.
    function from_code_points(code_points: int[]) -> Self throws InvalidCodePoint {
        let text = _decode_code_points(code_points);
        _from_validated_chars(text.chars())
    }

    /// Constructs a `SmallString` from a UTF-8 `string`.
    function from_str(input: string) -> Self throws never {
        _from_validated_chars(input.chars())
    }

    /// Returns the number of Unicode scalar values in this string.
    function len(self) -> int throws never {
        match (self.storage) {
            let inline: InlineStorage => inline.size,
            let heap: HeapStorage => heap.chars.length(),
        }
    }

    /// Returns true if this string contains no characters.
    function is_empty(self) -> bool throws never {
        self.len() == 0
    }

    /// Returns true if this string uses inline storage.
    function is_inline(self) -> bool throws never {
        self.storage is InlineStorage
    }

    /// Returns true if this string uses heap storage.
    function is_heap(self) -> bool throws never {
        self.storage is HeapStorage
    }

    /// Returns a copy of the active character slice.
    function chars(self) -> string[] throws never {
        match (self.storage) {
            let inline: InlineStorage => inline.buffer.slice(0, inline.size),
            let heap: HeapStorage => [...heap.chars],
        }
    }

    /// Returns the character at `index`, or `null` if out of bounds.
    function at(self, index: int) -> string? throws never {
        if (index < 0 || index >= self.len()) {
            return null;
        }
        match (self.storage) {
            let inline: InlineStorage => inline.buffer.at(index),
            let heap: HeapStorage => heap.chars.at(index),
        }
    }

    /// Replaces the character at `index` in place.
    function set_char(self, index: int, ch: string) -> void throws InvalidChar | IndexOutOfBounds {
        if (ch.length() != 1) {
            throw InvalidChar {
                value: ch,
                index: index,
            };
        }
        _set_validated_char(self.storage, self.len(), index, ch);
    }

    /// Replaces the character at `index` with the given Unicode scalar value.
    function set_code_point(self, index: int, code_point: int) -> void
        throws InvalidCodePoint | IndexOutOfBounds
    {
        let ch = string.from_code_points([code_point]) catch (_) {
            baml.errors.InvalidArgument => throw InvalidCodePoint {
                code_point: code_point,
                index: index,
            },
        };
        _set_validated_char(self.storage, self.len(), index, ch);
    }

    /// Overwrites all active characters in place from `chars`.
    function write_chars(self, chars: string[]) -> void throws InvalidChar | LengthMismatch {
        let expected = self.len();
        if (chars.length() != expected) {
            throw LengthMismatch {
                expected: expected,
                actual: chars.length(),
            };
        }
        _validate_chars(chars);
        _write_validated_chars(self.storage, chars);
    }

    /// Overwrites all active characters in place from `code_points`.
    function write_code_points(self, code_points: int[]) -> void
        throws InvalidCodePoint | LengthMismatch
    {
        let expected = self.len();
        if (code_points.length() != expected) {
            throw LengthMismatch {
                expected: expected,
                actual: code_points.length(),
            };
        }
        let text = _decode_code_points(code_points);
        _write_validated_chars(self.storage, text.chars());
    }

    /// Returns the Unicode scalar values of the active characters.
    function to_code_points(self) -> int[] throws never {
        self.to_string().to_code_points()
    }

    /// Returns the UTF-8 byte length of the active string.
    function byte_length(self) -> int throws never {
        self.to_string().byte_length()
    }

    /// Returns an independent deep copy of this `SmallString`.
    function clone(self) -> Self throws never {
        match (self.storage) {
            let inline: InlineStorage => SmallString {
                storage: InlineStorage {
                    buffer: [...inline.buffer],
                    size: inline.size,
                },
            },
            let heap: HeapStorage => SmallString {
                storage: HeapStorage {
                    chars: [...heap.chars],
                },
            },
        }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.chars().join("")
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool throws never {
            self.to_string() == other.to_string()
        }

        function hash(self, state: baml.hash.Hasher) -> void throws never {
            self.to_string().hash(state);
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering throws never {
            self.to_string().cmp(other.to_string())
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws never {
            self.to_string()
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            match (j) {
                let s: string => SmallString.from_str(s),
                _ => throw baml.json.DecodeError {
                    message: "Expected string for SmallString",
                    path: "",
                },
            }
        }
    }
}

function _from_validated_chars(chars: string[]) -> SmallString {
    let count = chars.length();
    if (count <= STRING_INLINE_CHARS_COUNT_MAX) {
        let padding = NUL_CHAR.repeat(STRING_INLINE_CHARS_COUNT_MAX - count).chars();
        SmallString {
            storage: InlineStorage {
                buffer: [...chars, ...padding],
                size: count,
            },
        }
    } else {
        SmallString {
            storage: HeapStorage { chars: [...chars] },
        }
    }
}

function _validate_chars(chars: string[]) -> void throws InvalidChar {
    let i = 0;
    for (let ch in chars) {
        if (ch.length() != 1) {
            throw InvalidChar {
                value: ch,
                index: i,
            };
        }
        i += 1;
    }
}

function _decode_code_points(code_points: int[]) -> string throws InvalidCodePoint {
    string.from_code_points(code_points) catch (_) {
        baml.errors.InvalidArgument => {
            let i = 0;
            for (let cp in code_points) {
                string.from_code_points([cp]) catch (_) {
                    baml.errors.InvalidArgument => throw InvalidCodePoint {
                        code_point: cp,
                        index: i,
                    },
                };
                i += 1;
            }
            throw InvalidCodePoint {
                code_point: -1,
                index: 0,
            };
        },
    }
}

function _set_validated_char(
    storage: SmallStringStorage,
    current_len: int,
    index: int,
    ch: string,
) -> void throws IndexOutOfBounds {
    if (index < 0 || index >= current_len) {
        throw IndexOutOfBounds {
            index: index,
            len: current_len,
        };
    }
    let target = match (storage) {
        let inline: InlineStorage => inline.buffer,
        let heap: HeapStorage => heap.chars,
    };
    target[index] = ch;
}

function _write_validated_chars(storage: SmallStringStorage, chars: string[]) -> void {
    let target = match (storage) {
        let inline: InlineStorage => inline.buffer,
        let heap: HeapStorage => heap.chars,
    };
    let i = 0;
    for (let ch in chars) {
        target[i] = ch;
        i += 1;
    }
}
