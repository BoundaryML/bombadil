// Tests for root.duration.

test "format_duration zero with and without millis" {
    let zero = baml.time.Duration.from_milliseconds(0);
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

test "format_duration minutes and seconds" {
    let d = baml.time.Duration.from_milliseconds(65_123);
    assert.equal(
        format_duration(d, FormatDurationOptions.default()),
        "01:05.123",
    );
    assert.equal(
        format_duration(d, FormatDurationOptions {
            include_millis: false,
        }),
        "01:05",
    )
}

test "format_duration hours and multi-digit hours" {
    let d1 = baml.time.Duration.from_milliseconds(3_661_005);
    assert.equal(
        format_duration(d1, FormatDurationOptions.default()),
        "01:01:01.005",
    );

    let d100 = baml.time.Duration.from_hours(100) + baml.time.Duration.from_seconds(9);
    assert.equal(
        format_duration(d100, FormatDurationOptions {
            include_millis: false,
        }),
        "100:00:09",
    )
}

test "format_duration truncates sub-millisecond nanoseconds" {
    let d = baml.time.Duration.from_nanoseconds(1_999_999);
    assert.equal(
        format_duration(d, FormatDurationOptions.default()),
        "00:00.001",
    )
}
