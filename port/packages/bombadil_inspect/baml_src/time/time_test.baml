testset "time" {
    test "render_duration omits millis by default" {
        let props = DurationProps.new(baml.time.Duration.from_milliseconds(12_345));
        assert.equal(render_duration(props), `<time title="12.345s">00:12</time>`)
    }

    test "render_duration includes millis when requested" {
        let props = DurationProps.new(
            baml.time.Duration.from_milliseconds(12_345),
            include_millis = true,
        );
        assert.equal(
            render_duration(props),
            `<time title="12.345s">00:12.345</time>`,
        )
    }

    test "render_duration handles zero duration" {
        let props = DurationProps.new(
            baml.time.Duration.from_microseconds(0),
            include_millis = true,
        );
        assert.equal(render_duration(props), `<time title="0ns">00:00.000</time>`)
    }

    test "render_duration formats sub-second milliseconds in title" {
        let props = DurationProps.new(
            baml.time.Duration.from_milliseconds(250),
            include_millis = true,
        );
        assert.equal(
            render_duration(props),
            `<time title="250ms">00:00.250</time>`,
        )
    }

    test "render_duration formats multi-hour durations" {
        let props = DurationProps.new(
            baml.time.Duration.from_seconds(7325),
            include_millis = false,
        );
        assert.equal(
            render_duration(props),
            `<time title="7325s">02:02:05</time>`,
        )
    }
}
