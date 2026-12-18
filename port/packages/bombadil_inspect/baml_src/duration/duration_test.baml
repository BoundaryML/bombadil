testset "duration" {
    test "format_duration default includes millis" {
        let d = baml.time.Duration.from_milliseconds(65_123);
        assert.equal(
            format_duration(d, FormatDurationOptions.default()),
            "01:05.123",
        )
    }

    test "format_duration omits millis when disabled" {
        let d = baml.time.Duration.from_milliseconds(65_999);
        assert.equal(
            format_duration(d, FormatDurationOptions {
                include_millis: false,
            }),
            "01:05",
        )
    }

    test "format_duration formats zero" {
        let zero = baml.time.Duration.from_microseconds(0);
        assert.equal(
            format_duration(zero, FormatDurationOptions.default()),
            "00:00.000",
        );
        assert.equal(
            format_duration(zero, FormatDurationOptions {
                include_millis: false,
            }),
            "00:00",
        )
    }

    test "format_duration includes hours when >= 1h" {
        let d = baml.time.Duration.from_milliseconds(3_661_045);
        assert.equal(
            format_duration(d, FormatDurationOptions.default()),
            "01:01:01.045",
        );
        assert.equal(
            format_duration(d, FormatDurationOptions {
                include_millis: false,
            }),
            "01:01:01",
        )
    }
}
