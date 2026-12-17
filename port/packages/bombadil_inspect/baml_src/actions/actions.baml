// Port of lib/bombadil-inspect/src/actions.rs.

class ActionDetail {
    name: string,
    value: string,
}

class ActionDisplay {
    header_html: string,
    details: ActionDetail[]?,
}

class ActionsListProps {
    trace: bombadil_schema.browser.BrowserTraceEntry[],
    selected_index: int,
    item_sizes: map<int, root.container_size.Size>,

    function new(
        trace: bombadil_schema.browser.BrowserTraceEntry[],
        selected_index: int,
        item_sizes: map<int, root.container_size.Size> = {},
    ) -> ActionsListProps {
        ActionsListProps {
            trace: trace,
            selected_index: selected_index,
            item_sizes: item_sizes,
        }
    }
}

/// Formats a `Point` with one decimal place (`"x.x, y.y"`).
function format_point(point: bombadil_schema.Point) -> string throws never {
    `${root.html.format_fixed_1(point.x)}, ${root.html.format_fixed_1(point.y)}`
}

function _pointer_action(
    label: string,
    fingerprint: bombadil_schema.browser.Fingerprint,
    point: bombadil_schema.Point,
) -> ActionDisplay {
    let tag = root.html.escape_html(fingerprint.tag);
    let content = root.html.format_debug_string(fingerprint.text_content ?? "");
    ActionDisplay {
        header_html: `<span class="action-name">${root.html.escape_html(label)}</span><span class="element-tag">&lt;<span class="element-name">${tag}</span> /&gt;</span>`,
        details: [
            ActionDetail {
                name: "Position",
                value: format_point(point),
            },
            ActionDetail {
                name: "Content",
                value: content,
            },
        ],
    }
}

function _json_arg_display(arg: baml.json.json) -> string {
    baml.json.stringify(arg) catch (e) {
        baml.json.SerializationError => arg.to_string(),
    }
}

/// Computes the header HTML and optional details table rows for any `BrowserAction`.
function format_action_display(action: bombadil_schema.browser.BrowserAction) -> ActionDisplay
    throws never
{
    match (action) {
        bombadil_schema.browser.BrowserActionBack => ActionDisplay {
            header_html: `<span class="action-name">Back</span>`,
            details: null,
        },
        bombadil_schema.browser.BrowserActionForward => ActionDisplay {
            header_html: `<span class="action-name">Forward</span>`,
            details: null,
        },
        let a: bombadil_schema.browser.BrowserActionClick =>
            _pointer_action("Click", a.fingerprint, a.point),
        let a: bombadil_schema.browser.BrowserActionDoubleClick =>
            _pointer_action("Double-click", a.fingerprint, a.point),
        let a: bombadil_schema.browser.BrowserActionHover =>
            _pointer_action("Hover", a.fingerprint, a.point),
        let a: bombadil_schema.browser.BrowserActionTypeText => {
            let formatted = root.html.format_debug_string(a.text);
            ActionDisplay {
                header_html: `<span class="action-name">Type</span><span class="text">${root.html.escape_html(formatted)}</span>`,
                details: [
                    ActionDetail {
                        name: "Text",
                        value: formatted,
                    },
                ],
            }
        },
        let a: bombadil_schema.browser.BrowserActionPressKey => {
            let key = bombadil_browser_keys.key_name(a.code) ?? "Unknown";
            ActionDisplay {
                header_html: `<span class="action-name">Press</span><span>${root.html.escape_html(key)}</span>`,
                details: [
                    ActionDetail {
                        name: "Code",
                        value: `${a.code}`,
                    },
                ],
            }
        },
        let a: bombadil_schema.browser.BrowserActionScroll => ActionDisplay {
            header_html: `<span class="action-name">Scroll</span>`,
            details: [
                ActionDetail {
                    name: "Origin",
                    value: format_point(a.origin),
                },
                ActionDetail {
                    name: "Delta",
                    value: format_point(a.delta),
                },
            ],
        },
        let a: bombadil_schema.browser.BrowserActionScrollUp => ActionDisplay {
            header_html: `<span class="action-name">Scroll up</span>`,
            details: [
                ActionDetail {
                    name: "Origin",
                    value: format_point(a.origin),
                },
                ActionDetail {
                    name: "Distance",
                    value: `${root.html.format_svg_number(a.distance)}px`,
                },
            ],
        },
        let a: bombadil_schema.browser.BrowserActionScrollDown => ActionDisplay {
            header_html: `<span class="action-name">Scroll down</span>`,
            details: [
                ActionDetail {
                    name: "Origin",
                    value: format_point(a.origin),
                },
                ActionDetail {
                    name: "Distance",
                    value: `${root.html.format_svg_number(a.distance)}px`,
                },
            ],
        },
        bombadil_schema.browser.BrowserActionReload => ActionDisplay {
            header_html: `<span class="action-name">Reload</span>`,
            details: null,
        },
        bombadil_schema.browser.BrowserActionWait => ActionDisplay {
            header_html: `<span class="action-name">Wait</span>`,
            details: null,
        },
        let a: bombadil_schema.browser.BrowserActionSetFileInputFiles => ActionDisplay {
            header_html: `<span class="action-name">Set file input</span>`,
            details: [
                ActionDetail {
                    name: "Selector",
                    value: a.selector,
                },
                ActionDetail {
                    name: "Files",
                    value: `${a.files.length()} file(s)`,
                },
            ],
        },
        let a: bombadil_schema.browser.BrowserActionMouseDrag => ActionDisplay {
            header_html: `<span class="action-name">Mouse drag</span>`,
            details: [
                ActionDetail {
                    name: "From",
                    value: format_point(a.from),
                },
                ActionDetail {
                    name: "To",
                    value: format_point(a.to),
                },
                ActionDetail {
                    name: "Steps",
                    value: `${a.steps}`,
                },
                ActionDetail {
                    name: "Delay",
                    value: `${a.delay_millis}ms`,
                },
            ],
        },
        let a: bombadil_schema.browser.BrowserActionSetViewport => ActionDisplay {
            header_html: `<span class="action-name">Set viewport</span>`,
            details: [
                ActionDetail {
                    name: "Size",
                    value: `${a.width}x${a.height}`,
                },
            ],
        },
        let a: bombadil_schema.browser.BrowserActionCustom => {
            let args = a.arguments
                .map((arg) -> { _json_arg_display(arg) })
                .join(", ");
            ActionDisplay {
                header_html: `<span class="action-name">${root.html.escape_html(a.name)}</span>`,
                details: [
                    ActionDetail {
                        name: "Arguments",
                        value: `[${args}]`,
                    },
                ],
            }
        },
    }
}

function _render_details_table(details: ActionDetail[]) -> string {
    let rows = details
        .map((d) -> {
            `<tr><th>${root.html.escape_html(d.name)}</th><td>${root.html.escape_html(d.value)}</td></tr>`
        })
        .join("");
    `<table class="details">${rows}</table>`
}

/// Renders a single action list `<li>` item, or `""` when `entry.action` is `null`.
function render_action_entry(
    test_start: bombadil_schema.Time,
    entry: bombadil_schema.browser.BrowserTraceEntry,
    index: int,
    is_selected: bool,
    container_size: root.container_size.Size? = null,
) -> string throws never {
    let action = entry.action ?? return "";
    let display = format_action_display(action);
    let li_attr = if (is_selected) {
        ` class="selected"`
    } else {
        ""
    };
    let duration_since_start = entry.timestamp.duration_since(test_start) catch (e) {
        bombadil_schema.TimeOrderError => baml.time.Duration.from_microseconds(0),
    };
    let background_svg = if (is_selected) {
        if let size: root.container_size.Size = container_size {
            let w = root.html.format_svg_number(size.width);
            let h = root.html.format_svg_number(size.height);
            `<svg class="background" xmlns="http://www.w3.org/2000/svg"><rect width="${w}" height="${h}" fill="url(#dither)" /></svg>`
        } else {
            ""
        }
    } else {
        ""
    };
    let time_html = root.time.render_duration(root.time.DurationProps {
        value: duration_since_start,
        include_millis: true,
    });
    let details_html = if (is_selected) {
        if let rows: ActionDetail[] = display.details {
            _render_details_table(rows)
        } else {
            ""
        }
    } else {
        ""
    };
    `<li${li_attr}><button data-action-index="${index}">${background_svg}<header><div class="action-header">${display.header_html}</div>${time_html}</header>${details_html}</button></li>`
}

/// Renders the `<ol>` list of all trace actions matching Yew's `ActionsList`.
function render_actions_list(props: ActionsListProps) -> string throws never {
    let first = props.trace.at(0) ?? return "";
    let test_start = first.timestamp;
    let items: string[] = [];
    let i = 0;
    while (i < props.trace.length()) {
        items.push(render_action_entry(
            test_start,
            props.trace[i],
            i,
            i == props.selected_index,
            container_size = props.item_sizes.get(i),
        ));
        i += 1;
    }
    `<ol data-autoscroll-list="actions">${items.join("")}</ol>`
}
