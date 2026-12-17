// Port of lib/bombadil-schema/src/duration.rs.

class FormatDurationOptions {
    include_millis: bool,

    function default() -> FormatDurationOptions {
        FormatDurationOptions {
            include_millis: true,
        }
    }
}

function format_duration(duration: baml.time.Duration, options: FormatDurationOptions) -> string {
    let total_secs = duration.to_seconds();
    let subsec_millis = duration.to_milliseconds() % 1000n;
    let millis_part = if (options.include_millis) {
        `.${root._zero_pad(subsec_millis, 3)}`
    } else {
        ""
    };
    let hours = total_secs / 3600n;
    let minutes = total_secs % 3600n / 60n;
    let seconds = total_secs % 60n;
    let mm = root._zero_pad(minutes, 2);
    let ss = root._zero_pad(seconds, 2);
    if (hours > 0n) {
        let hh = root._zero_pad(hours, 2);
        `${hh}:${mm}:${ss}${millis_part}`
    } else {
        `${mm}:${ss}${millis_part}`
    }
}
