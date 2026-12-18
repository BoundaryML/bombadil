// Port of lib/bombadil-inspect/src/render.rs.
// Iterative violation markup and JSON HTML renderer.

/// Renders a `PropertyViolation` into a structured `Markup` tree.
function render_violation(
    violation: bombadil_schema.PropertyViolation,
) -> bombadil_schema.markup.Markup throws never {
    bombadil_schema.markup.render_violation(violation)
}

class _FrameSnapshots {
    remaining_ids: bombadil_schema.markup.NodeId[],
    child_results: (string, bombadil_schema.markup.Layout)[],
}

class _FrameJoin {
    remaining_ids: bombadil_schema.markup.NodeId[],
    html_result: string[],
    html_pending_inline: string[],
    comma_pending: bool,
    layout_previous: bombadil_schema.markup.Layout?,
    layout_all: bombadil_schema.markup.Layout,
}

type _MarkupFrame = _FrameSnapshots | _FrameJoin;

function _make_snapshots_frame(ids: bombadil_schema.markup.NodeId[]) -> _FrameSnapshots {
    _FrameSnapshots {
        remaining_ids: [...ids],
        child_results: [],
    }
}

function _make_join_frame(ids: bombadil_schema.markup.NodeId[]) -> _FrameJoin {
    _FrameJoin {
        remaining_ids: [...ids],
        html_result: [],
        html_pending_inline: [],
        comma_pending: false,
        layout_previous: null,
        layout_all: bombadil_schema.markup.Layout.Inline,
    }
}

/// Converts a `Markup` tree to HTML, formatting timestamps relative to `test_start`.
function markup_to_html(
    tree: bombadil_schema.markup.Markup,
    test_start: bombadil_schema.Time,
) -> string throws never {
    let stack: _MarkupFrame[] = [];
    let root_node = tree.root();
    match (root_node.value()) {
        bombadil_schema.markup.NodeSnapshots => {
            stack.push(_make_snapshots_frame(root_node.children()));
        },
        bombadil_schema.markup.NodeJoin => {
            stack.push(_make_join_frame(root_node.children()));
        },
        bombadil_schema.markup.NodeComma => baml.sys.panic("root node cannot be a Comma"),
        let leaf => {
            let (let rendered, _) = _build_leaf(leaf, test_start);
            return rendered;
        },
    }

    while (true) {
        let frame = stack[stack.length() - 1];
        let next_id = _pop_next_id(frame);
        if let id: bombadil_schema.markup.NodeId = next_id {
            _step_markup_node(tree, stack, frame, id, test_start);
        } else {
            let finished = stack.pop() ?? baml.sys.panic("expected a frame on the stack");
            let (let rendered, let layout) = _finalize(finished);
            if (!stack) {
                return rendered;
            }
            _feed(stack[stack.length() - 1], rendered, layout);
        }
    }
}

function _pop_next_id(frame: _MarkupFrame) -> bombadil_schema.markup.NodeId? {
    match (frame) {
        let f: _FrameSnapshots => f.remaining_ids.shift(),
        let f: _FrameJoin => f.remaining_ids.shift(),
    }
}

function _step_markup_node(
    tree: bombadil_schema.markup.Markup,
    stack: _MarkupFrame[],
    frame: _MarkupFrame,
    id: bombadil_schema.markup.NodeId,
    test_start: bombadil_schema.Time,
) -> void {
    let node = tree.get(id);
    match (node.value()) {
        bombadil_schema.markup.NodeComma => {
            if let f: _FrameJoin = frame {
                f.comma_pending = true;
            }
        },
        bombadil_schema.markup.NodeJoin => {
            if let f: _FrameJoin = frame {
                f.remaining_ids = [...node.children(), ...f.remaining_ids];
            } else {
                baml.sys.panic("unexpected Join node under Snapshots frame");
            }
        },
        bombadil_schema.markup.NodeSnapshots => {
            stack.push(_make_snapshots_frame(node.children()));
        },
        let leaf => {
            let (let rendered, let layout) = _build_leaf(leaf, test_start);
            _feed(frame, rendered, layout);
        },
    }
}

function _build_leaf(
    node: bombadil_schema.markup.Node,
    test_start: bombadil_schema.Time,
) -> (string, bombadil_schema.markup.Layout) {
    match (node) {
        let n: bombadil_schema.markup.NodeText => (
            root.html.escape_html(n.text),
            bombadil_schema.markup.Layout.Inline,
        ),
        let n: bombadil_schema.markup.NodeCode => (
            `<code>${root.html.escape_html(n.code)}</code>`,
            bombadil_schema.markup.Layout.Inline,
        ),
        let n: bombadil_schema.markup.NodeTime => (
            `<time>${_format_time(n.time, test_start)}</time>`,
            bombadil_schema.markup.Layout.Inline,
        ),
        let n: bombadil_schema.markup.NodeKeyword => (
            `<span class="keyword">${root.html.escape_html(n.keyword)}</span>`,
            bombadil_schema.markup.Layout.Inline,
        ),
        let n: bombadil_schema.markup.NodeCodeBlock => (
            `<pre><code>${root.html.escape_html(n.code)}</code></pre>`,
            bombadil_schema.markup.Layout.Block,
        ),
        let n: bombadil_schema.markup.NodeSnapshotMarkup => {
            let layout = bombadil_schema.markup.layout_for_json(n.value);
            let cls = _class_for_layout(layout);
            let rendered = `<div class="${cls}"><dt>${root.html.escape_html(n.name)}</dt><dd>${render_json(n.value)}</dd></div>`;
            (rendered, layout)
        },
        bombadil_schema.markup.NodeComma
        | bombadil_schema.markup.NodeJoin
        | bombadil_schema.markup.NodeSnapshots =>
            baml.sys.panic("branch/comma nodes must be handled before _build_leaf"),
    }
}

function _feed(
    frame: _MarkupFrame,
    rendered: string,
    layout: bombadil_schema.markup.Layout,
) -> void {
    match (frame) {
        let f: _FrameSnapshots => {
            f.child_results.push((rendered, layout));
        },
        let f: _FrameJoin => {
            f.layout_all = bombadil_schema.markup.layout_join(f.layout_all, layout);
            if let prev: bombadil_schema.markup.Layout = f.layout_previous {
                _apply_layout_separator(f, prev, layout);
                f.comma_pending = false;
            }
            f.layout_previous = layout;
            if (layout == bombadil_schema.markup.Layout.Inline) {
                f.html_pending_inline.push(rendered);
            } else {
                f.html_result.push(rendered);
            }
        },
    }
}

function _apply_layout_separator(
    frame: _FrameJoin,
    prev: bombadil_schema.markup.Layout,
    curr: bombadil_schema.markup.Layout,
) -> void {
    match (prev) {
        bombadil_schema.markup.Layout.Inline => match (curr) {
            bombadil_schema.markup.Layout.Inline => {
                let separator = if (frame.comma_pending) { ", " } else { " " };
                frame.html_pending_inline.push(separator);
            },
            bombadil_schema.markup.Layout.Block => {
                frame.html_pending_inline.push(":");
                _flush_pending(frame);
            },
        },
        bombadil_schema.markup.Layout.Block => match (curr) {
            bombadil_schema.markup.Layout.Block => {
                if (frame.html_result) {
                    frame.html_result.push("\n\n");
                }
            },
            bombadil_schema.markup.Layout.Inline => {},
        },
    }
}

function _finalize(frame: _MarkupFrame) -> (string, bombadil_schema.markup.Layout) {
    match (frame) {
        let f: _FrameSnapshots => {
            let layout_all = f.child_results.reduce(
                (acc, item) -> { bombadil_schema.markup.layout_join(acc, item.1) },
                bombadil_schema.markup.Layout.Inline,
            );
            let inner = f.child_results.map((item) -> { item.0 }).join("");
            let rendered = match (layout_all) {
                bombadil_schema.markup.Layout.Inline => `<span class="snapshot-inline"><dl class="snapshot-values inline">${inner}</dl></span>`,
                bombadil_schema.markup.Layout.Block => `<dl class="snapshot-values">${inner}</dl>`,
            };
            (rendered, layout_all)
        },
        let f: _FrameJoin => {
            _flush_pending(f);
            (f.html_result.join(""), f.layout_all)
        },
    }
}

function _flush_pending(frame: _FrameJoin) -> void {
    if (!frame.html_pending_inline) {
        return;
    }
    if (frame.html_result) {
        frame.html_result.push("\n\n");
    }
    frame.html_result.push(`<p>${frame.html_pending_inline.join("")}</p>`);
    frame.html_pending_inline = [];
}

function _format_time(time: bombadil_schema.Time, test_start: bombadil_schema.Time) -> string {
    let duration = time.duration_since(test_start) catch (e) {
        bombadil_schema.TimeOrderError =>
            baml.sys.panic(`timestamp microsecond conversion failed: ${e}`),
    };
    root.duration.format_duration(duration, root.duration.FormatDurationOptions.default())
}

function _class_for_layout(layout: bombadil_schema.markup.Layout) -> string {
    match (layout) {
        bombadil_schema.markup.Layout.Inline => "json-entry inline",
        bombadil_schema.markup.Layout.Block => "json-entry",
    }
}

// Iterative JSON-to-HTML renderer matching `render.rs::render_json`.

class _JsonWrapNone {}

class _JsonWrapArrayItem {}

class _JsonWrapObjectEntry {
    key: string,
    cls: string,
}

type _JsonWrap = _JsonWrapNone | _JsonWrapArrayItem | _JsonWrapObjectEntry;

function _apply_json_wrap(wrap: _JsonWrap, rendered: string) -> string {
    match (wrap) {
        _JsonWrapNone => rendered,
        _JsonWrapArrayItem => `<li>${rendered}</li>`,
        let w: _JsonWrapObjectEntry => `<div class="${w.cls}"><dt>${root.html.escape_html(w.key)}</dt><dd>${rendered}</dd></div>`,
    }
}

class _JsonFrameArray {
    items: baml.json.json[],
    cursor: int,
    html_result: string[],
    wrap: _JsonWrap,
}

class _JsonFrameObject {
    entries: (string, baml.json.json)[],
    cursor: int,
    html_result: string[],
    wrap: _JsonWrap,
}

type _JsonFrame = _JsonFrameArray | _JsonFrameObject;

function _build_json_scalar(value: baml.json.json) -> string {
    match (value) {
        let items: baml.json.json[] => {
            if (!items) {
                `<code class="json-literal">[]</code>`
            } else {
                baml.sys.panic("can't build a scalar from non-empty array")
            }
        },
        let obj: map<string, baml.json.json> => {
            if (!obj) {
                `<code class="json-literal">{}</code>`
            } else {
                baml.sys.panic("can't build a scalar from non-empty object")
            }
        },
        let s: string => {
            if (root.html.is_printable(s)) {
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

function _enter_json(value: baml.json.json, wrap: _JsonWrap, stack: _JsonFrame[]) -> string? {
    match (value) {
        let items: baml.json.json[] => {
            if (!items) {
                return _apply_json_wrap(wrap, `<code class="json-literal">[]</code>`);
            }
            stack.push(_JsonFrameArray {
                items: items,
                cursor: 0,
                html_result: [],
                wrap: wrap,
            });
            null
        },
        let obj: map<string, baml.json.json> => {
            if (!obj) {
                return _apply_json_wrap(wrap, `<code class="json-literal">{}</code>`);
            }
            let entries: (string, baml.json.json)[] = [];
            for (let entry in obj) {
                entries.push(entry);
            }
            entries.sort_by((a, b) -> { a.0.cmp(b.0) });
            stack.push(_JsonFrameObject {
                entries: entries,
                cursor: 0,
                html_result: [],
                wrap: wrap,
            });
            null
        },
        let scalar => _apply_json_wrap(wrap, _build_json_scalar(scalar)),
    }
}

function _push_json_result(frame: _JsonFrame, rendered: string) -> void {
    match (frame) {
        let f: _JsonFrameArray => {
            f.html_result.push(rendered);
        },
        let f: _JsonFrameObject => {
            f.html_result.push(rendered);
        },
    }
}

function _finalize_json_frame(frame: _JsonFrame) -> string {
    match (frame) {
        let f: _JsonFrameArray => _apply_json_wrap(
            f.wrap,
            `<ul class="json-array">${f.html_result.join("")}</ul>`,
        ),
        let f: _JsonFrameObject => _apply_json_wrap(
            f.wrap,
            `<dl class="json-object">${f.html_result.join("")}</dl>`,
        ),
    }
}

/// Iteratively renders a JSON value to HTML (used for violation snapshot markup).
/// Printable strings render as `<span class="json-string">`, non-printable strings
/// and other literals as `<code class="json-literal">`, objects with sorted keys.
function render_json(value: baml.json.json) -> string throws never {
    let stack: _JsonFrame[] = [];
    if let direct: string = _enter_json(value, _JsonWrapNone {}, stack) {
        return direct;
    }

    while (true) {
        let top = stack[stack.length() - 1];
        let done = _step_json_frame(top, stack);
        if (done) {
            let finished = stack.pop() ?? baml.sys.panic("no finished frame on stack");
            let wrapped = _finalize_json_frame(finished);
            if (!stack) {
                return wrapped;
            }
            _push_json_result(stack[stack.length() - 1], wrapped);
        }
    }
}

function _step_json_frame(frame: _JsonFrame, stack: _JsonFrame[]) -> bool {
    match (frame) {
        let f: _JsonFrameArray => {
            if (f.cursor >= f.items.length()) {
                return true;
            }
            let item = f.items[f.cursor];
            f.cursor += 1;
            if let rendered: string = _enter_json(item, _JsonWrapArrayItem {}, stack) {
                f.html_result.push(rendered);
            }
            false
        },
        let f: _JsonFrameObject => {
            if (f.cursor >= f.entries.length()) {
                return true;
            }
            let entry = f.entries[f.cursor];
            f.cursor += 1;
            let wrap = _JsonWrapObjectEntry {
                key: entry.0,
                cls: _class_for_layout(bombadil_schema.markup.layout_for_json(entry.1)),
            };
            if let rendered: string = _enter_json(entry.1, wrap, stack) {
                f.html_result.push(rendered);
            }
            false
        },
    }
}
