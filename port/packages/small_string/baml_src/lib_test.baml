// Deterministic LCG-based Unicode text corpus generator mirroring Hegel's
// `text()` generator for property-style tests (`test_string_roundtrip` and
// `test_inline_vs_heap` from `lib/small-string/src/lib.rs`).
function _generated_text_cases() -> string[] {
    let cases: string[] = [
        "",
        "a",
        "ab",
        "abc",
        "abcd",
        "abcde",
        "abcdef",
        "\0",
        "\0\0\0\0",
        "\0\0\0\0\0",
        "é",
        "éééé",
        "ééééé",
        "日本語",
        "日本語文",
        "日本語文字",
        "😀",
        "😀😀😀😀",
        "😀😀😀😀😀",
        "👨‍👩‍👧‍👦",
        "e\u{0301}",
        "a\0b\0c",
    ];
    let state = 0x5EED1234;
    let sample_idx = 0;
    while (sample_idx < 64) {
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
        let len = state % 12;
        let code_points: int[] = [];
        let j = 0;
        while (j < len) {
            state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
            let bucket = state % 5;
            state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
            let cp = match (bucket) {
                0 => state % 128,
                1 => 0x00C0 + (state % 0x0040),
                2 => 0x0300 + (state % 0x006F),
                3 => 0x4E00 + (state % 0x0200),
                _ => 0x1F600 + (state % 0x004F),
            };
            code_points.push(cp);
            j += 1;
        }
        cases.push(string.from_code_points(code_points));
        sample_idx += 1;
    }
    cases
}

function _hash_of(s: SmallString) -> int {
    let hasher = baml.hash.DefaultHasher.new();
    s.hash(hasher);
    hasher.finish()
}

class CellWrapper {
    contents: SmallString,
    wide: bool,
}

test "string_roundtrip" {
    for (let input in _generated_text_cases()) {
        let chars = input.chars();
        let small = SmallString.from_chars(chars);
        assert.equal(small.chars(), chars);
        assert.equal(small.to_string(), input);
        assert.equal(small.len(), chars.length());
        assert.equal(small.is_empty(), chars.length() == 0);
        assert.equal(small.byte_length(), input.byte_length());
        assert.equal(small.to_code_points(), input.to_code_points());
        assert.equal(SmallString.from_str(input), small);
        assert.equal(SmallString.from_code_points(input.to_code_points()), small);
    }
}

test "inline_vs_heap" {
    for (let input in _generated_text_cases()) {
        let chars = input.chars();
        let small = SmallString.from_chars(chars);
        match (small.storage) {
            let inline: InlineStorage => {
                assert.is_true(chars.length() <= STRING_INLINE_CHARS_COUNT_MAX);
                assert.is_true(small.is_inline());
                assert.is_true(!small.is_heap());
                assert.equal(inline.size, chars.length());
                assert.equal(inline.buffer.length(), STRING_INLINE_CHARS_COUNT_MAX);
                let pad_idx = inline.size;
                while (pad_idx < STRING_INLINE_CHARS_COUNT_MAX) {
                    assert.equal(inline.buffer.at(pad_idx), "\0");
                    pad_idx += 1;
                }
            },
            let heap: HeapStorage => {
                assert.is_true(chars.length() > STRING_INLINE_CHARS_COUNT_MAX);
                assert.is_true(input.byte_length() > STRING_INLINE_CHARS_COUNT_MAX);
                assert.is_true(small.is_heap());
                assert.is_true(!small.is_inline());
                assert.equal(heap.chars.length(), chars.length());
            },
        }
    }
    // 4 multi-byte emojis (16 UTF-8 bytes) fit inline; 5 ASCII chars (5 bytes) spill to heap.
    let four_emoji = SmallString.from_str("😀😀😀😀");
    assert.equal(four_emoji.len(), 4);
    assert.equal(four_emoji.byte_length(), 16);
    assert.is_true(four_emoji.is_inline());

    let five_ascii = SmallString.from_str("abcde");
    assert.equal(five_ascii.len(), 5);
    assert.equal(five_ascii.byte_length(), 5);
    assert.is_true(five_ascii.is_heap())
}

test "null_with_size" {
    let s0 = SmallString.null_with_size(0);
    assert.is_true(s0.is_inline());
    assert.is_true(s0.is_empty());
    assert.equal(s0.chars(), []);
    assert.equal(s0, SmallString.empty());

    let s4 = SmallString.null_with_size(4);
    assert.is_true(s4.is_inline());
    assert.equal(s4.len(), 4);
    assert.equal(s4.chars(), ["\0", "\0", "\0", "\0"]);
    assert.equal(s4.to_string(), "\0\0\0\0");

    let s5 = SmallString.null_with_size(5);
    assert.is_true(s5.is_heap());
    assert.equal(s5.len(), 5);
    assert.equal(s5.chars(), ["\0", "\0", "\0", "\0", "\0"]);
    assert.equal(s5.to_string(), "\0\0\0\0\0")
}

test "mutators_and_terminal_grapheme_pattern" {
    // Mirrors bombadil-terminal's `SmallString::null_with_size(len)` + buffer fill.
    let inline_buf = SmallString.null_with_size(2);
    inline_buf.write_chars(["e", "\u{0301}"]);
    assert.is_true(inline_buf.is_inline());
    assert.equal(inline_buf.to_string(), "e\u{0301}");
    assert.equal(inline_buf.at(0), "e");
    assert.equal(inline_buf.at(1), "\u{0301}");
    assert.equal(inline_buf.at(2), null);
    assert.equal(inline_buf.at(-1), null);

    inline_buf.set_char(0, "a");
    assert.equal(inline_buf.to_string(), "a\u{0301}");
    inline_buf.set_code_point(0, 0x006F);
    assert.equal(inline_buf.to_string(), "o\u{0301}");

    // Heap grapheme cluster (ZWJ family emoji = 7 code points).
    let family_cps = "👨‍👩‍👧‍👦".to_code_points();
    let heap_buf = SmallString.null_with_size(family_cps.length());
    assert.is_true(heap_buf.is_heap());
    heap_buf.write_code_points(family_cps);
    assert.equal(heap_buf.to_string(), "👨‍👩‍👧‍👦");

    heap_buf.set_char(0, "👩");
    assert.equal(heap_buf.at(0), "👩");

    // Single code point cell.
    let single = SmallString.from_code_points([0x41]);
    assert.is_true(single.is_inline());
    assert.equal(single.to_string(), "A")
}

test "error_cases" {
    let neg_err = {
        SmallString.null_with_size(-1);
        ""
    } catch (e) {
        let err: InvalidSize => err.to_string(),
    };
    assert.contains(neg_err, "invalid SmallString size: -1");

    let empty_char_err = {
        SmallString.from_chars(["a", ""]);
        ""
    } catch (e) {
        let err: InvalidChar => `${err.index}:${err.value.length()}:${err.to_string()}`,
    };
    assert.contains(empty_char_err, "1:0:");

    let multi_char_err = {
        SmallString.from_chars(["ab"]);
        ""
    } catch (e) {
        let err: InvalidChar => `${err.index}:${err.value.length()}`,
    };
    assert.equal(multi_char_err, "0:2");

    let surrogate_err = {
        SmallString.from_code_points([65, 0xD800]);
        ""
    } catch (e) {
        let err: InvalidCodePoint => `${err.index}:${err.code_point}:${err.to_string()}`,
    };
    assert.contains(surrogate_err, "1:55296:");

    let target = SmallString.from_str("hi");
    let oob_err = {
        target.set_char(2, "!");
        ""
    } catch (e) {
        let err: IndexOutOfBounds => `${err.index}/${err.len}:${err.to_string()}`,
        let err: InvalidChar => `unexpected:${err}`,
    };
    assert.contains(oob_err, "2/2:");

    let bad_cp_err = {
        target.set_code_point(0, 0x110000);
        ""
    } catch (e) {
        let err: InvalidCodePoint => `${err.index}:${err.code_point}`,
        let err: IndexOutOfBounds => `unexpected:${err}`,
    };
    assert.equal(bad_cp_err, "0:1114112");

    let mismatch_err = {
        target.write_chars(["a", "b", "c"]);
        ""
    } catch (e) {
        let err: LengthMismatch => `${err.expected}:${err.actual}:${err.to_string()}`,
        let err: InvalidChar => `unexpected:${err}`,
    };
    assert.contains(mismatch_err, "2:3:");

    let cp_mismatch_err = {
        target.write_code_points([65]);
        ""
    } catch (e) {
        let err: LengthMismatch => `${err.expected}:${err.actual}`,
        let err: InvalidCodePoint => `unexpected:${err}`,
    };
    assert.equal(cp_mismatch_err, "2:1");

    // Failed write_chars must leave the SmallString untouched.
    let atomic_err = {
        target.write_chars(["x", "yy"]);
        -1
    } catch (e) {
        let err: InvalidChar => err.index,
        let err: LengthMismatch => -2,
    };
    assert.equal(atomic_err, 1);
    assert.equal(target.to_string(), "hi")
}

test "to_string_and_interpolation" {
    let empty = SmallString.empty();
    let small = SmallString.from_str("hi!");
    let large = SmallString.from_str("hello world 🌍");

    assert.equal(empty.to_string(), "");
    assert.equal(string.from(small), "hi!");
    assert.equal(`[${small}]`, "[hi!]");
    assert.equal(`${large}`, "hello world 🌍")
}

test "equals_hash_and_compare" {
    let a1 = SmallString.from_str("abc");
    let a2 = SmallString.from_chars(["a", "b", "c"]);
    let b = SmallString.from_str("abd");
    let long1 = SmallString.from_str("abcdef");
    let long2 = SmallString.from_str("abcdef");

    assert.is_true(a1 == a2);
    assert.is_true(a1.eq(a2));
    assert.is_true(a1 != b);
    assert.is_true(long1 == long2);
    assert.equal(_hash_of(a1), _hash_of(a2));
    assert.equal(_hash_of(long1), _hash_of(long2));

    assert.equal(a1.cmp(a2), baml.ops.Ordering.Equal);
    assert.equal(a1.cmp(b), baml.ops.Ordering.Less);
    assert.equal(b.cmp(a1), baml.ops.Ordering.Greater);
    assert.is_true(a1 < b);
    assert.is_true(a1 <= a2);
    assert.is_true(b > a1);
    assert.is_true(long1 > a1);

    let items = [
        SmallString.from_str("zeta!"),
        SmallString.from_str("a"),
        SmallString.from_str("beta"),
        SmallString.from_str(""),
    ];
    let sorted = items.sort_by((x, y) -> { x.cmp(y) });
    assert.equal(sorted.map((s) -> { s.to_string() }), [
        "",
        "a",
        "beta",
        "zeta!",
    ])
}

test "json_roundtrip_and_decode_errors" {
    let cases = ["", "a", "abcd", "abcde", "👨‍👩‍👧‍👦", "\0", "a\0b\0c"];
    for (let input in cases) {
        let small = SmallString.from_str(input);
        let serialized = baml.json.stringify(small);
        assert.equal(serialized, baml.json.stringify(input));
        let decoded = baml.json.decode<SmallString>(serialized);
        assert.equal(decoded, small);
        assert.equal(decoded.is_inline(), small.is_inline());
    }

    // Embedded inside a struct (mirrors TerminalCell.Occupied).
    let cell = CellWrapper {
        contents: SmallString.from_str("日"),
        wide: true,
    };
    let cell_json = baml.json.stringify(cell);
    assert.equal(cell_json, `{"contents":"日","wide":true}`);
    assert.equal(baml.json.decode<CellWrapper>(cell_json), cell);

    // Non-string JSON inputs must fail with baml.json.DecodeError.
    let bad_inputs = ["123", "true", "null", "[]", `{}`];
    for (let raw in bad_inputs) {
        let failed = (baml.json.decode<SmallString>(raw) catch (e) {
            baml.json.DecodeError => true,
        });
        assert.is_true(failed is bool && failed);
    }
}

test "clone_and_isolation" {
    // Mutating input array passed to from_chars does not affect SmallString.
    let src = ["a", "b", "c", "d", "e"];
    let heap = SmallString.from_chars(src);
    src[0] = "z";
    assert.equal(heap.to_string(), "abcde");

    // Mutating array returned by chars() does not affect SmallString.
    let extracted = heap.chars();
    extracted[0] = "y";
    assert.equal(heap.to_string(), "abcde");

    // Clone isolation for inline and heap variants.
    let inline = SmallString.from_str("ab");
    let inline_copy = inline.clone();
    inline.set_char(0, "x");
    assert.equal(inline.to_string(), "xb");
    assert.equal(inline_copy.to_string(), "ab");

    let heap_copy = heap.clone();
    heap.set_char(4, "!");
    assert.equal(heap.to_string(), "abcd!");
    assert.equal(heap_copy.to_string(), "abcde")
}
