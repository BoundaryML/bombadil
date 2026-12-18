// Port of lib/bombadil-inspect/src/time.rs.

class DurationProps {
    value: baml.time.Duration,
    include_millis: bool,

    function new(value: baml.time.Duration, include_millis: bool = false) -> DurationProps {
        DurationProps {
            value: value,
            include_millis: include_millis,
        }
    }
}

/// Renders a `<time>` element matching Yew's `time::Duration` component.
function render_duration(props: DurationProps) -> string throws never {
    let options = root.duration.FormatDurationOptions {
        include_millis: props.include_millis,
    };
    let title = root.html.escape_html(root.html.format_rust_duration_debug(props.value));
    let formatted = root.duration.format_duration(props.value, options);
    `<time title="${title}">${formatted}</time>`
}
