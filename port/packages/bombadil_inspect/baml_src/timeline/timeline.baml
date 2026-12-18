// Port of lib/bombadil-inspect/src/timeline.rs.

const SPACING_LEFT = 24.0;
const SPACING_RIGHT = 32.0;
const SPACING_Y = 6.0;
const TIMESCALE_VIOLATIONS_HEIGHT = 22.0;
const TIMESCALE_TICK_HEIGHT = 4.0;
const TIMESCALE_TEXT_HEIGHT = 9.0;
const TIMESCALE_AXIS_HEIGHT = TIMESCALE_TICK_HEIGHT * 2.0 + TIMESCALE_TEXT_HEIGHT;
const TIMESCALE_HEIGHT = TIMESCALE_VIOLATIONS_HEIGHT + TIMESCALE_AXIS_HEIGHT;

const K = 1024.0;
const M = K * K;
const G = K * K * K;
const T = K * K * K * K;

const TIMESCALE_TICKS: float[] = [0.0, 0.25, 0.5, 0.75, 1.0];

class FloatPoint {
    x: float,
    y: float,
}

class ViolationPoint {
    x: float,
    violations: bombadil_schema.PropertyViolation[],
}

class IndexTime {
    index: int,
    time: float,
}

class TimelineData {
    series_heap: FloatPoint[],
    series_cpu: FloatPoint[],
    series_violations: ViolationPoint[],
    series_index_and_time: IndexTime[],
    x_max: float?,
}

class TimelineProps {
    entries: bombadil_schema.browser.BrowserTraceEntry[],
    test_start: bombadil_schema.Time,
    selected_index: int,
    container_size: root.container_size.Size?,

    function new(
        entries: bombadil_schema.browser.BrowserTraceEntry[],
        test_start: bombadil_schema.Time,
        selected_index: int,
        container_size: root.container_size.Size? = null,
    ) -> TimelineProps {
        TimelineProps {
            entries: entries,
            test_start: test_start,
            selected_index: selected_index,
            container_size: container_size,
        }
    }
}

class LineChartProps {
    name: string,
    series: FloatPoint[],
    width: float,
    height: float,
    print_y: (float) -> string throws never,
    x_max: float,
    y_max: float?,
}

class TimescaleProps {
    series: ViolationPoint[],
    width: float,
    height: float,
    x_max: float,
    x_max_time: baml.time.Duration,
}

/// Computes all time-series data for the Heap, CPU, and Violation timeline charts.
function build_timeline_data(
    entries: bombadil_schema.browser.BrowserTraceEntry[],
    test_start: bombadil_schema.Time,
) -> TimelineData throws never {
    let series_heap: FloatPoint[] = [];
    let series_cpu: FloatPoint[] = [];
    let series_violations: ViolationPoint[] = [];
    let series_index_and_time: IndexTime[] = [];

    let max_x: float? = null;
    let i = 0;
    while (i < entries.length()) {
        let entry = entries[i];
        let offset = entry.timestamp.duration_since(test_start) catch (e) {
            bombadil_schema.TimeOrderError =>
                baml.sys.panic(`couldn't calculate offset time: ${e}`),
        };
        let x = root.html.bigint_to_float(offset.to_microseconds());
        series_heap.push(FloatPoint {
            x: x,
            y: entry.state.resources.js_heap_used * 1.0,
        });
        let cpu = _compute_cpu_utilization(entries, i);
        series_cpu.push(FloatPoint { x: x, y: cpu });
        series_violations.push(ViolationPoint {
            x: x,
            violations: entry.violations,
        });
        series_index_and_time.push(IndexTime { index: i, time: x });
        max_x = if let cur: float = max_x {
            root.html.max_float(cur, x)
        } else {
            x
        };
        i += 1;
    }

    let x_max = if let m: float = max_x {
        if (m > 0.0) {
            m
        } else {
            null
        }
    } else {
        null
    };

    TimelineData {
        series_heap: series_heap,
        series_cpu: series_cpu,
        series_violations: series_violations,
        series_index_and_time: series_index_and_time,
        x_max: x_max,
    }
}

function _compute_cpu_utilization(
    entries: bombadil_schema.browser.BrowserTraceEntry[],
    index: int,
) -> float {
    if (index <= 0) {
        return 0.0;
    }
    let prev = entries[index - 1];
    let curr = entries[index];
    let wall = curr.state.resources.timestamp - prev.state.resources.timestamp;
    if (wall <= 0.0) {
        return 0.0;
    }
    let cpu = curr.state.resources.thread_time - prev.state.resources.thread_time;
    root.html.clamp_float(cpu / wall, 0.0, 1.0)
}

function _max_series_y(series: FloatPoint[]) -> float? {
    let best: float? = null;
    for (let pt in series) {
        best = if let cur: float = best {
            root.html.max_float(cur, pt.y)
        } else {
            pt.y
        };
    }
    best
}

/// Computes the rounded upper Y bound for the Heap chart (minimum `1M`).
function compute_heap_y_max(series_heap: FloatPoint[]) -> float? throws never {
    let y = _max_series_y(series_heap) ?? return null;
    if (y <= 0.0) {
        return null;
    }
    let unit = if (y >= T) {
        T
    } else if (y >= G) {
        G
    } else if (y >= M) {
        M
    } else if (y >= K) {
        K
    } else {
        1.0
    };
    let value_in_unit = y / unit;
    let order = root.html.max_float((10.0).pow(value_in_unit.log10().floor()), 10.0);
    let normalized = value_in_unit / order;
    let rounded = if (normalized <= 1.0) {
        order
    } else if (normalized <= 5.0) {
        5.0 * order
    } else {
        10.0 * order
    };
    root.html.max_float(rounded * unit, M)
}

/// Maps a pointer X coordinate within the timeline SVG to the selected transition's
/// after-state index using binary search over adjacent timestamp windows.
function select_index_at_x(data: TimelineData, width: float, client_x: float) -> int? throws never {
    let x_max = data.x_max ?? return null;
    let len = data.series_index_and_time.length();
    if (len < 2) {
        return null;
    }
    let axis_x_width = width - SPACING_LEFT - SPACING_RIGHT;
    if (axis_x_width <= 0.0) {
        return len - 1;
    }
    let clamped_x = root.html.clamp_float(client_x, SPACING_LEFT, width - SPACING_RIGHT);
    let click_x_axis = (clamped_x - SPACING_LEFT) / axis_x_width * x_max;

    let low = 0;
    let high = len - 1;
    while (low < high) {
        let mid = low + (high - low) / 2;
        let start = data.series_index_and_time[mid].time;
        let end = data.series_index_and_time[mid + 1].time;
        if (end <= click_x_axis) {
            low = mid + 1;
        } else if (start > click_x_axis) {
            high = mid;
        } else {
            return mid + 1;
        }
    }
    len - 1
}

/// Formats a byte count matching `timeline.rs::format_bytes`.
function format_bytes(size: int) -> string throws never {
    let size_float = size * 1.0;
    let (let val, let suffix) = if (size_float >= T) {
        (size_float / T, "T")
    } else if (size_float >= G) {
        (size_float / G, "G")
    } else if (size_float >= M) {
        (size_float / M, "M")
    } else if (size_float >= K) {
        (size_float / K, "K")
    } else {
        return `${size}B`;
    };
    if (val >= 10.0) {
        let whole = val.itrunc() catch (e) {
            baml.errors.InvalidArgument => 0,
        };
        `${whole}${suffix}`
    } else {
        let tenth = (val * 10.0).itrunc() catch (e) {
            baml.errors.InvalidArgument => 0,
        };
        `${tenth / 10}.${tenth % 10}${suffix}`
    }
}

/// Formats a `[0.0, 1.0]` ratio as an integer percentage (`"0%"`..`"100%"`).
function format_percent(y: float) -> string throws never {
    `${root.html.format_fixed_0(y * 100.0)}%`
}

function _format_y_bytes(y: float) -> string throws never {
    let as_int = y.itrunc() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    format_bytes(as_int)
}

/// Renders an SVG `<g class="line-chart">` matching Yew's `LineChart`.
function render_line_chart(props: LineChartProps) -> string throws never {
    let data_max = _max_series_y(props.series) ?? return "";
    if (data_max <= 0.0) {
        return "";
    }
    let y_max = props.y_max ?? data_max;

    let spacing_ticks = 4.0;
    let line_width = props.width - SPACING_LEFT - SPACING_RIGHT;
    let points = props.series
        .map((pt) -> {
            let px = pt.x / props.x_max * line_width;
            let py = props.height - pt.y / y_max * props.height;
            `${root.html.format_svg_number(px)},${root.html.format_svg_number(py)}`
        })
        .join(" ");

    let left = root.html.format_svg_number(SPACING_LEFT);
    let lw = root.html.format_svg_number(line_width);
    let h = root.html.format_svg_number(props.height);
    let right = root.html.format_svg_number(line_width + SPACING_LEFT);
    let label_x = root.html.format_svg_number(SPACING_LEFT / 2.0);
    let label_y = root.html.format_svg_number(props.height / 2.0);
    let tick_x = root.html.format_svg_number(line_width + SPACING_LEFT + spacing_ticks);
    let max_label = root.html.escape_html((props.print_y)(y_max));
    let min_label = root.html.escape_html((props.print_y)(0.0));
    let chart_name = root.html.escape_html(props.name);

    `<g class="line-chart"><rect x="${left}" y="0" width="${lw}" height="${h}" class="background" /><polyline class="border" points="${left},0 ${left},${h} ${right},${h} ${right},0 ${left},0" /><g transform="translate(${label_x}, ${label_y})"><g transform="rotate(270 0 0)"><text class="label">${chart_name}</text></g></g><g transform="translate(${tick_x}, 0)"><text class="tick-label max">${max_label}</text></g><g transform="translate(${tick_x}, ${h})"><text class="tick-label min">${min_label}</text></g><g transform="translate(${left}, 0)"><polyline fill="none" stroke-width="1" points="${points}" /></g></g>`
}

function _scale_duration(duration: baml.time.Duration, factor: float) -> baml.time.Duration {
    let total_ns = root.html.bigint_to_float(duration.to_nanoseconds());
    let scaled_ns = (total_ns * factor).iround() catch (e) {
        baml.errors.InvalidArgument => 0,
    };
    baml.time.Duration.from_nanoseconds(scaled_ns)
}

/// Renders the SVG `<g class="timescale">` axis, tick labels, and violation badges.
function render_timescale(props: TimescaleProps) -> string throws never {
    let scale_width = props.width - SPACING_LEFT - SPACING_RIGHT;
    let top = root.html.format_svg_number(TIMESCALE_VIOLATIONS_HEIGHT);
    let bottom = root.html.format_svg_number(TIMESCALE_VIOLATIONS_HEIGHT + TIMESCALE_TICK_HEIGHT);
    let label_y = root.html.format_svg_number(
        TIMESCALE_VIOLATIONS_HEIGHT + TIMESCALE_TICK_HEIGHT * 2.0 + TIMESCALE_TEXT_HEIGHT / 2.0,
    );
    let right = root.html.format_svg_number(scale_width);
    let left = root.html.format_svg_number(SPACING_LEFT);

    let tick_options = root.duration.FormatDurationOptions {
        include_millis: false,
    };
    let ticks_html = TIMESCALE_TICKS.map((tick) -> {
        let x = root.html.format_svg_number(tick * scale_width);
        let label =
            root.duration.format_duration(_scale_duration(props.x_max_time, tick), tick_options);
        `<polyline class="border" points=" ${x},${top} ${x},${bottom} " /><text class="time-label" x="${x}" y="${label_y}">${label}</text>`
    })
    .join("");

    let violation_y = root.html.format_svg_number(TIMESCALE_VIOLATIONS_HEIGHT / 2.0);
    let violations_html = props.series
        .filter_map((pt) -> {
            if (!pt.violations) {
                return null;
            }
            let vx = root.html.format_svg_number(pt.x / props.x_max * scale_width);
            `<g class="violation" transform="translate(${vx}, ${violation_y})"><title>${pt.violations.length()} violations in state</title><rect x="-7" y="-7" width="14" height="14" class="background" /><rect x="-7" y="-7" width="14" height="14" fill="url(#violation)" class="pattern" /><text x="0" y="0" class="icon">!</text></g>`
        })
        .join("");

    `<g class="timescale" transform="translate(${left}, 0)"><g><polyline class="border" points=" 0,${top} ${right},${top} " />${ticks_html}</g><g>${violations_html}</g></g>`
}

function _render_cursor(
    time_before: float,
    time_after: float,
    x_max: float,
    axis_x_width: float,
    height: float,
) -> string {
    let cursor_width = (time_after - time_before) / x_max * axis_x_width;
    let cursor_height = height - TIMESCALE_AXIS_HEIGHT - SPACING_Y;
    let tx = root.html.format_svg_number(SPACING_LEFT + time_before / x_max * axis_x_width);
    let w = root.html.format_svg_number(cursor_width);
    let h = root.html.format_svg_number(cursor_height);
    `<g transform="translate(${tx}, 0)" class="cursor"><line x1="0" y1="0" x2="0" y2="${h}" /><line x1="${w}" y1="0" x2="${w}" y2="${h}" /><rect x="0" y="0" width="${w}" height="${h}" fill="url(#dither)" /></g>`
}

/// Renders the full `<div class="timeline">` component including Heap chart, CPU chart,
/// Timescale with violation markers, and selected-interval cursor.
function render_timeline(props: TimelineProps) -> string throws never {
    let data = build_timeline_data(props.entries, props.test_start);
    if (props.selected_index <= 0) {
        return "";
    }
    let before_pt = data.series_index_and_time.at(props.selected_index - 1) ?? return "";
    let after_pt = data.series_index_and_time.at(props.selected_index) ?? return "";
    let x_max = data.x_max ?? return "";

    let inner = if let size: root.container_size.Size = props.container_size {
        let width = size.width;
        let height = size.height;
        let chart_count = 2.0;
        let spacing_y_total = SPACING_Y * (chart_count + 2.0);
        let chart_height = (height - spacing_y_total - TIMESCALE_HEIGHT) / chart_count;
        let axis_x_width = width - SPACING_LEFT - SPACING_RIGHT;
        let heap_y_max = compute_heap_y_max(data.series_heap);

        let heap_chart = render_line_chart(LineChartProps {
            name: "Heap",
            series: data.series_heap,
            width: width,
            height: chart_height,
            print_y: _format_y_bytes,
            x_max: x_max,
            y_max: heap_y_max,
        });
        let cpu_chart = render_line_chart(LineChartProps {
            name: "CPU",
            series: data.series_cpu,
            width: width,
            height: chart_height,
            print_y: format_percent,
            x_max: x_max,
            y_max: 1.0,
        });
        let x_max_micros = x_max.itrunc() catch (e) {
            baml.errors.InvalidArgument => 0,
        };
        let timescale = render_timescale(TimescaleProps {
            series: data.series_violations,
            width: width,
            height: TIMESCALE_HEIGHT,
            x_max: x_max,
            x_max_time: baml.time.Duration.from_microseconds(x_max_micros),
        });
        let cursor = _render_cursor(before_pt.time, after_pt.time, x_max, axis_x_width, height);

        let w = root.html.format_svg_number(width);
        let h = root.html.format_svg_number(height);
        let y1 = root.html.format_svg_number(SPACING_Y);
        let y2 = root.html.format_svg_number(SPACING_Y * 2.0 + chart_height);
        let y3 = root.html.format_svg_number(SPACING_Y * 3.0 + chart_height * 2.0);

        `<svg class="timeline" viewBox="0 0 ${w} ${h}" xmlns="http://www.w3.org/2000/svg"><g transform="translate(0, ${y1})">${heap_chart}</g><g transform="translate(0, ${y2})">${cpu_chart}</g><g transform="translate(0, ${y3})">${timescale}</g>${cursor}</svg>`
    } else {
        ""
    };

    `<div class="timeline" data-observe-size="timeline">${inner}</div>`
}
