// Port of lib/bombadil-inspect/src/screenshot.rs.

const ANNOTATION_RADIUS = 20.0;

class ContainTransform {
    scale: float,

    function new(
        container_width: float,
        container_height: float,
        natural_width: float,
        natural_height: float,
    ) -> ContainTransform {
        let scale = root.html.min_float(
            container_width / natural_width,
            container_height / natural_height,
        );
        ContainTransform { scale: scale }
    }
}

class ScreenshotProps {
    entry: bombadil_schema.browser.BrowserTraceEntry,
    action: bombadil_schema.browser.BrowserAction?,
    container_size: root.container_size.Size?,
    natural_size: root.container_size.Size?,
    role: "before" | "after",

    function new(
        entry: bombadil_schema.browser.BrowserTraceEntry,
        role: "before" | "after" = "after",
        action: bombadil_schema.browser.BrowserAction? = null,
        container_size: root.container_size.Size? = null,
        natural_size: root.container_size.Size? = null,
    ) -> ScreenshotProps {
        ScreenshotProps {
            entry: entry,
            action: action,
            container_size: container_size,
            natural_size: natural_size,
            role: role,
        }
    }
}

/// Extracts the viewport coordinate associated with a pointer or scroll action.
function action_point(action: bombadil_schema.browser.BrowserAction) -> bombadil_schema.Point?
    throws never
{
    match (action) {
        let a: bombadil_schema.browser.BrowserActionClick => a.point,
        let a: bombadil_schema.browser.BrowserActionDoubleClick => a.point,
        let a: bombadil_schema.browser.BrowserActionHover => a.point,
        let a: bombadil_schema.browser.BrowserActionScroll => a.origin,
        let a: bombadil_schema.browser.BrowserActionScrollUp => a.origin,
        let a: bombadil_schema.browser.BrowserActionScrollDown => a.origin,
        _ => null,
    }
}

/// Renders the SVG spotlight overlay highlighting `point` on a screenshot.
function render_annotation_svg(
    width: float,
    height: float,
    point: bombadil_schema.Point,
    scale: float,
) -> string throws never {
    let x = point.x * scale;
    let y = point.y * scale;
    let radius = ANNOTATION_RADIUS;
    let diameter = 2.0 * radius;
    let w = root.html.format_svg_number(width);
    let h = root.html.format_svg_number(height);
    let rx = root.html.format_svg_number(x - radius);
    let cy = root.html.format_svg_number(y);
    let cx = root.html.format_svg_number(x);
    let r = root.html.format_svg_number(radius);
    let d = root.html.format_svg_number(diameter);
    let path_d = `M0,0H${w}V${h}H0Z M${rx},${cy} a${r},${r} 0 1,0 ${d},0 a${r},${r} 0 1,0 -${d},0Z`;
    `<svg class="annotation"><path fill-rule="evenodd" d="${path_d}" fill="var(--color-overlay)" opacity="0.5" /><circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="var(--color-selected)" stroke-width="3" /></svg>`
}

/// Renders the screenshot container, image, and optional pointer/scroll annotation overlay.
function render_screenshot(props: ScreenshotProps) -> string throws never {
    let style_and_overlay = match ((props.container_size, props.natural_size)) {
        (
            let c: root.container_size.Size,
            let n: root.container_size.Size,
        ) => {
            let transform = ContainTransform.new(c.width, c.height, n.width, n.height);
            let width = n.width * transform.scale;
            let height = n.height * transform.scale;
            let style = `width: ${root.html.format_svg_number(width)}px; height: ${root.html.format_svg_number(height)}px;`;
            let overlay = if let action: bombadil_schema.browser.BrowserAction = props.action {
                if let point: bombadil_schema.Point = action_point(action) {
                    render_annotation_svg(width, height, point, transform.scale)
                } else {
                    ""
                }
            } else {
                ""
            };
            (style, overlay)
        },
        _ => ("", ""),
    };
    let style_attr = if (style_and_overlay.0) {
        ` style="${root.html.escape_html(style_and_overlay.0)}"`
    } else {
        ""
    };
    let src = root.html.escape_html(props.entry.state.screenshot);
    `<div class="screenshot" data-observe-size="screenshot-${props.role}"><div class="img-container"${style_attr}><img src="${src}" data-screenshot-role="${props.role}" alt="Screenshot" />${style_and_overlay.1}</div></div>`
}
