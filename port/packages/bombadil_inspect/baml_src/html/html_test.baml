testset "html" {
    test "escape_html escapes all special characters" {
        assert.equal(
            escape_html(`<div class="a" data-x='b'>1 & 2</div>`),
            `&lt;div class=&quot;a&quot; data-x=&#39;b&#39;&gt;1 &amp; 2&lt;/div&gt;`,
        );
        assert.equal(escape_html(""), "");
        assert.equal(escape_html("plain text 123"), "plain text 123")
    }

    test "is_printable allows printable text, newline, and tab" {
        assert.is_true(is_printable(""));
        assert.is_true(is_printable("hello world"));
        assert.is_true(is_printable("line1\n\tline2"));
        assert.is_true(is_printable("café 🚀"))
    }

    test "is_printable rejects carriage return and control characters" {
        assert.is_true(!is_printable("a\rb"));
        assert.is_true(!is_printable("bell\u{0007}"));
        assert.is_true(!is_printable("esc\u{001b}[31m"));
        assert.is_true(!is_printable("nul\u{0000}"))
    }

    test "format_debug_string matches Rust str Debug" {
        assert.equal(format_debug_string("hello"), `"hello"`);
        assert.equal(format_debug_string("it's ok"), `"it's ok"`);
        assert.equal(format_debug_string("a\"b\\c"), `"a\\"b\\\\c"`);
        assert.equal(format_debug_string("a\nb\rc\td"), `"a\\nb\\rc\\td"`);
        assert.equal(
            format_debug_string("\u{0000}\u{0007}\u{001b}"),
            `"\\0\\u{7}\\u{1b}"`,
        )
    }

    test "format_fixed_1 formats one decimal place" {
        assert.equal(format_fixed_1(0.0), "0.0");
        assert.equal(format_fixed_1(12.34), "12.3");
        assert.equal(format_fixed_1(12.36), "12.4");
        assert.equal(format_fixed_1(1.96), "2.0");
        assert.equal(format_fixed_1(-3.25), "-3.3");
        assert.equal(format_fixed_1(100.0), "100.0")
    }

    test "format_fixed_0 rounds to integer" {
        assert.equal(format_fixed_0(0.0), "0");
        assert.equal(format_fixed_0(45.4), "45");
        assert.equal(format_fixed_0(45.6), "46");
        assert.equal(format_fixed_0(100.0), "100")
    }

    test "format_svg_number strips trailing .0 on integers" {
        assert.equal(format_svg_number(0.0), "0");
        assert.equal(format_svg_number(-0.0), "0");
        assert.equal(format_svg_number(100.0), "100");
        assert.equal(format_svg_number(-7.0), "-7");
        assert.equal(format_svg_number(12.5), "12.5")
    }

    test "bigint_to_float converts small and large microsecond counts" {
        assert.equal(bigint_to_float(0n), 0.0);
        assert.equal(bigint_to_float(1_500_000n), 1500000.0);
        assert.approx_equal(bigint_to_float(1_700_000_000_000_000n), 1.7e15, 1.0)
    }

    test "clamp_float, min_float, and max_float" {
        assert.equal(clamp_float(-5.0, 0.0, 1.0), 0.0);
        assert.equal(clamp_float(0.5, 0.0, 1.0), 0.5);
        assert.equal(clamp_float(3.0, 0.0, 1.0), 1.0);
        assert.equal(min_float(3.0, 2.0), 2.0);
        assert.equal(max_float(3.0, 2.0), 3.0)
    }

    test "format_rust_duration_debug formats ns, us, ms, and s" {
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_nanoseconds(0)),
            "0ns",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_nanoseconds(500)),
            "500ns",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_microseconds(1)),
            "1µs",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_nanoseconds(1250)),
            "1.25µs",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_milliseconds(12)),
            "12ms",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_microseconds(12500)),
            "12.5ms",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_seconds(2)),
            "2s",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_milliseconds(1500)),
            "1.5s",
        );
        assert.equal(
            format_rust_duration_debug(baml.time.Duration.from_microseconds(1_000_001)),
            "1.000001s",
        )
    }
}
