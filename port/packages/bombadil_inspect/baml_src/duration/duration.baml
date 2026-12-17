// Port of lib/bombadil-inspect/src/duration.rs.
// Re-exports `FormatDurationOptions` and `format_duration` from `bombadil_schema.duration`.

type FormatDurationOptions = bombadil_schema.duration.FormatDurationOptions;

/// Formats a duration as `MM:SS` or `HH:MM:SS`, optionally with `.mmm` milliseconds.
function format_duration(duration: baml.time.Duration, options: FormatDurationOptions) -> string
    throws never
{
    bombadil_schema.duration.format_duration(duration, options)
}
