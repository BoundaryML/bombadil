// Port of lib/bombadil-inspect/src/state_details.rs.

class JsonRenderOptions {
    literal_strings: bool,

    function literal() -> JsonRenderOptions {
        JsonRenderOptions {
            literal_strings: true,
        }
    }

    function printable() -> JsonRenderOptions {
        JsonRenderOptions {
            literal_strings: false,
        }
    }
}

class StateDetailsProps {
    entry: bombadil_schema.browser.BrowserTraceEntry,
    test_start: bombadil_schema.Time,
    container_size: root.container_size.Size?,
    violations_open: bool,
    snapshots_open: bool,
    collapsed_paths: map<string, bool>,
    role: "before" | "after",

    function new(
        entry: bombadil_schema.browser.BrowserTraceEntry,
        test_start: bombadil_schema.Time,
        role: "before" | "after" = "after",
        container_size: root.container_size.Size? = null,
        violations_open: bool = true,
        snapshots_open: bool = false,
        collapsed_paths: map<string, bool> = {},
    ) -> StateDetailsProps {
        StateDetailsProps {
            entry: entry,
            test_start: test_start,
            container_size: container_size,
            violations_open: violations_open,
            snapshots_open: snapshots_open,
            collapsed_paths: collapsed_paths,
            role: role,
        }
    }
}

/// Returns true if `value` renders inline (scalars, empty arrays, and empty objects).
function is_json_inline(value: baml.json.json) -> bool throws never {
    match (value) {
        let items: baml.json.json[] => !items,
        let obj: map<string, baml.json.json> => !obj,
        _ => true,
    }
}

function _is_collapsed(collapsed_paths: map<string, bool>?, path: string) -> bool {
    if let paths: map<string, bool> = collapsed_paths {
        paths.get(path) ?? false
    } else {
        false
    }
}

function _render_json_array(
    items: baml.json.json[],
    options: JsonRenderOptions,
    collapsed_paths: map<string, bool>?,
    path: string,
) -> string {
    if (!items) {
        return `<code class="json-literal">[]</code>`;
    }
    if (path && _is_collapsed(collapsed_paths, path)) {
        return `<code class="json-literal json-collapsed" data-json-path="${root.html.escape_html(path)}">[… ${items.length()} items]</code>`;
    }
    let rendered: string[] = [];
    let i = 0;
    while (i < items.length()) {
        let child_path = if (path) { `${path}[${i}]` } else { "" };
        let inner = render_json(
            items[i],
            options,
            collapsed_paths = collapsed_paths,
            path = child_path,
        );
        rendered.push(`<li>${inner}</li>`);
        i += 1;
    }
    `<ul class="json-array">${rendered.join("")}</ul>`
}

function _render_json_object(
    obj: map<string, baml.json.json>,
    options: JsonRenderOptions,
    collapsed_paths: map<string, bool>?,
    path: string,
) -> string {
    if (!obj) {
        return `<code class="json-literal">{}</code>`;
    }
    if (path && _is_collapsed(collapsed_paths, path)) {
        return `<code class="json-literal json-collapsed" data-json-path="${root.html.escape_html(path)}">{… ${obj.length()} keys}</code>`;
    }
    let entries: (string, baml.json.json)[] = [];
    for (let entry in obj) {
        entries.push(entry);
    }
    entries.sort_by((a, b) -> { a.0.cmp(b.0) });
    let rows = entries
        .map((entry) -> {
            let child_path = if (path) { `${path}.${entry.0}` } else { "" };
            let collapsed = child_path && _is_collapsed(collapsed_paths, child_path);
            let cls = if (collapsed || is_json_inline(entry.1)) {
                "json-entry inline"
            } else {
                "json-entry"
            };
            let path_attr = if (child_path && !is_json_inline(entry.1)) {
                ` data-json-path="${root.html.escape_html(child_path)}"`
            } else {
                ""
            };
            let val_html = render_json(
                entry.1,
                options,
                collapsed_paths = collapsed_paths,
                path = child_path,
            );
            `<div class="${cls}"><dt${path_attr}>${root.html.escape_html(entry.0)}</dt><dd>${val_html}</dd></div>`
        })
        .join("");
    `<dl class="json-object">${rows}</dl>`
}

/// Renders a JSON value for the Snapshots details pane, with optional path collapse state.
function render_json(
    value: baml.json.json,
    options: JsonRenderOptions,
    collapsed_paths: map<string, bool>? = null,
    path: string = "",
) -> string throws never {
    match (value) {
        let items: baml.json.json[] => _render_json_array(items, options, collapsed_paths, path),
        let obj: map<string, baml.json.json> =>
            _render_json_object(obj, options, collapsed_paths, path),
        let s: string => {
            if (!options.literal_strings && root.html.is_printable(s)) {
                `<span class="json-string">${root.html.escape_html(s)}</span>`
            } else {
                let literal = baml.json.stringify(s) catch (e) {
                    baml.json.SerializationError => root.html.format_debug_string(s),
                };
                `<code class="json-literal" title="${root.html.escape_html(s)}">${root.html.escape_html(literal)}</code>`
            }
        },
        let other => {
            let literal = baml.json.stringify(other) catch (e) {
                baml.json.SerializationError => other.to_string(),
            };
            `<code class="json-literal">${root.html.escape_html(literal)}</code>`
        },
    }
}

function _render_violations_section(props: StateDetailsProps) -> string {
    let violations = props.entry.violations;
    let has_violations = violations.length() > 0;
    let open_attr = if (props.violations_open) { " open" } else { "" };
    let cls_attr = if (has_violations) {
        ` class="has-violations"`
    } else {
        ""
    };
    let background_svg = if (has_violations) {
        if let size: root.container_size.Size = props.container_size {
            let w = root.html.format_svg_number(size.width);
            let h = root.html.format_svg_number(size.height);
            `<svg class="background" xmlns="http://www.w3.org/2000/svg"><rect width="${w}" height="${h}" fill="url(#violation)" /></svg>`
        } else {
            ""
        }
    } else {
        ""
    };
    let items = violations
        .map((violation) -> {
            let markup = root.render.render_violation(violation);
            let body = root.render.markup_to_html(markup, props.test_start);
            `<li><div class="violation-entry"><div class="violation-name">${root.html.escape_html(violation.name)}:</div>${body}</div></li>`
        })
        .join("");
    `<details${open_attr}${cls_attr} data-observe-size="details-${props.role}" data-details-pane="${props.role}" data-details-section="violations">${background_svg}<summary>Violations (${violations.length()})</summary><ol>${items}</ol></details>`
}

function _render_snapshots_section(props: StateDetailsProps) -> string {
    let open_attr = if (props.snapshots_open) { " open" } else { "" };
    let options = JsonRenderOptions.literal();
    let entries: string[] = [];
    let i = 0;
    while (i < props.entry.snapshots.length()) {
        let snapshot = props.entry.snapshots[i];
        let path = `${props.role}:snapshot:${i}`;
        let collapsed = _is_collapsed(props.collapsed_paths, path);
        let inline = collapsed || is_json_inline(snapshot.value);
        let cls = if (inline) {
            "json-entry inline"
        } else {
            "json-entry"
        };
        let path_attr = if (!is_json_inline(snapshot.value)) {
            ` data-json-path="${root.html.escape_html(path)}"`
        } else {
            ""
        };
        let name = root.html.escape_html(snapshot.name ?? "<unnamed>");
        let rendered_val = render_json(
            snapshot.value,
            options,
            collapsed_paths = props.collapsed_paths,
            path = path,
        );
        entries.push(
            `<div class="${cls}"><dt${path_attr}>${name}</dt><dd>${rendered_val}</dd></div>`,
        );
        i += 1;
    }
    `<details${open_attr} data-details-pane="${props.role}" data-details-section="snapshots"><summary>Snapshots</summary><dl class="snapshots">${entries.join("")}</dl></details>`
}

/// Renders both the Violations and Snapshots `<details>` sections for a state pane.
function render_state_details(props: StateDetailsProps) -> string throws never {
    `${_render_violations_section(props)}${_render_snapshots_section(props)}`
}
