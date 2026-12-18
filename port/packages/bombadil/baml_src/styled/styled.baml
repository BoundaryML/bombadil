// ANSI terminal styling and violation markup rendering.
// Port of `lib/bombadil/src/styled.rs`.

enum Style {
    Blue,
    Bold,
    Italic,
    Red,
}

function _env_get(name: string) -> string? throws never {
    baml.env.get(name) catch (e) {
        baml.errors.Io | baml.errors.ParseError => null,
    }
}

/// Returns `true` when stdout should emit ANSI color escape codes.
function supports_color() -> bool throws never {
    if let no_color: string = _env_get("NO_COLOR") {
        if (no_color) {
            return false;
        }
    }
    if let force: string = _env_get("FORCE_COLOR") {
        return force != "0";
    }
    if let force: string = _env_get("CLICOLOR_FORCE") {
        return force != "0";
    }
    false
}

/// A value that renders in an ANSI style when stdout supports colors.
class Styled<T> {
    value: T,
    style: Style?,

    function new(value: T, style: Style) -> Styled<T> throws never {
        Styled {
            value: value,
            style: if (supports_color()) { style } else { null },
        }
    }

    function with_style(value: T, style: Style?) -> Styled<T> throws never {
        Styled {
            value: value,
            style: style,
        }
    }

    /// Drops the style unless `condition` holds.
    function when(self, condition: bool) -> Styled<T> throws never {
        if (condition) {
            self
        } else {
            Styled {
                value: self.value,
                style: null,
            }
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            let text = string.from(self.value);
            match (self.style) {
                null => text,
                Style.Blue => `\u{001b}[34m${text}\u{001b}[39m`,
                Style.Bold => `\u{001b}[1m${text}\u{001b}[22m`,
                Style.Italic => `\u{001b}[3m${text}\u{001b}[23m`,
                Style.Red => `\u{001b}[31m${text}\u{001b}[39m`,
            }
        }
    }
}

function blue<T>(value: T) -> Styled<T> throws never {
    Styled.new(value, Style.Blue)
}

function bold<T>(value: T) -> Styled<T> throws never {
    Styled.new(value, Style.Bold)
}

function italic<T>(value: T) -> Styled<T> throws never {
    Styled.new(value, Style.Italic)
}

function red<T>(value: T) -> Styled<T> throws never {
    Styled.new(value, Style.Red)
}

class _FrameSnapshots {
    remaining_ids: bombadil_schema.markup.NodeId[],
    cursor: int,
    child_results: (string, bombadil_schema.markup.Layout)[],
}

class _FrameJoin {
    remaining_ids: bombadil_schema.markup.NodeId[],
    cursor: int,
    output: string[],
    layout_previous: bombadil_schema.markup.Layout?,
    comma_pending: bool,
    layout_all: bombadil_schema.markup.Layout,
}

type _Frame = _FrameSnapshots | _FrameJoin;

/// Renders a violation `Markup` tree into a styled human-readable string
/// with timestamps relative to `test_start`.
function markup_to_styled(
    tree: bombadil_schema.markup.Markup,
    test_start: bombadil_schema.Time,
) -> string throws never {
    let root_node = tree.root();
    let initial_frame: _Frame = match (root_node.value()) {
        bombadil_schema.markup.NodeSnapshots => _FrameSnapshots {
            remaining_ids: [...root_node.children()],
            cursor: 0,
            child_results: [],
        },
        bombadil_schema.markup.NodeJoin => _FrameJoin {
            remaining_ids: [...root_node.children()],
            cursor: 0,
            output: [],
            layout_previous: null,
            comma_pending: false,
            layout_all: bombadil_schema.markup.Layout.Inline,
        },
        bombadil_schema.markup.NodeComma => baml.sys.panic("root node cannot be a Comma"),
        let leaf => {
            let (let text, _) = _build_leaf(leaf, test_start);
            return text;
        },
    };

    let stack: _Frame[] = [initial_frame];
    while (true) {
        let frame = stack[stack.length() - 1];
        let next_id = _pop_front_id(frame);
        if let id: bombadil_schema.markup.NodeId = next_id {
            _process_child(tree, stack, frame, id, test_start);
        } else {
            let finished = stack.pop() ?? baml.sys.panic("no finished frame on stack");
            let (let result, let layout) = _finalize(finished);
            if (stack.length() == 0) {
                return result;
            }
            _feed(stack[stack.length() - 1], result, layout);
        }
    }
}

function _pop_front_id(frame: _Frame) -> bombadil_schema.markup.NodeId? throws never {
    match (frame) {
        let f: _FrameSnapshots => {
            let id = f.remaining_ids.at(f.cursor) ?? return null;
            f.cursor += 1;
            id
        },
        let f: _FrameJoin => {
            let id = f.remaining_ids.at(f.cursor) ?? return null;
            f.cursor += 1;
            id
        },
    }
}

function _process_child(
    tree: bombadil_schema.markup.Markup,
    stack: _Frame[],
    frame: _Frame,
    id: bombadil_schema.markup.NodeId,
    test_start: bombadil_schema.Time,
) -> void throws never {
    let node = tree[id];
    match (node.value()) {
        bombadil_schema.markup.NodeComma => {
            if let j: _FrameJoin = frame {
                j.comma_pending = true;
            }
        },
        bombadil_schema.markup.NodeJoin => {
            if let j: _FrameJoin = frame {
                let tail = j.remaining_ids.slice(j.cursor, j.remaining_ids.length());
                j.remaining_ids = [...node.children(), ...tail];
                j.cursor = 0;
            }
        },
        bombadil_schema.markup.NodeSnapshots => {
            stack.push(_FrameSnapshots {
                remaining_ids: [...node.children()],
                cursor: 0,
                child_results: [],
            });
        },
        let leaf => {
            let (let text, let layout) = _build_leaf(leaf, test_start);
            _feed(frame, text, layout);
        },
    }
}

function _build_leaf(
    node: bombadil_schema.markup.Node,
    test_start: bombadil_schema.Time,
) -> (string, bombadil_schema.markup.Layout) throws never {
    match (node) {
        let n: bombadil_schema.markup.NodeText => (n.text, bombadil_schema.markup.Layout.Inline),
        let n: bombadil_schema.markup.NodeCode =>
            (`${italic(n.code)}`, bombadil_schema.markup.Layout.Inline),
        let n: bombadil_schema.markup.NodeTime => {
            let diff_micros = n.time.as_micros() - test_start.as_micros();
            let clamped = if (diff_micros > 0n) { diff_micros } else { 0n };
            let elapsed = baml.time.Duration.from_microseconds(clamped);
            let formatted = bombadil_schema.duration.format_duration(
                elapsed,
                bombadil_schema.duration.FormatDurationOptions {
                    include_millis: true,
                },
            );
            (`${bold(formatted)}`, bombadil_schema.markup.Layout.Inline)
        },
        let n: bombadil_schema.markup.NodeKeyword =>
            (n.keyword, bombadil_schema.markup.Layout.Inline),
        let n: bombadil_schema.markup.NodeCodeBlock =>
            (`${italic(n.code)}`, bombadil_schema.markup.Layout.Block),
        let n: bombadil_schema.markup.NodeSnapshotMarkup => {
            let parts: string[] = [n.name, " = "];
            _render_json_value(parts, n.value, 0);
            (
                parts.join(""),
                bombadil_schema.markup.layout_for_json(n.value),
            )
        },
        bombadil_schema.markup.NodeComma
        | bombadil_schema.markup.NodeJoin
        | bombadil_schema.markup.NodeSnapshots => {
            baml.sys.panic("branch/comma nodes must be handled before _build_leaf")
        },
    }
}

function _feed(frame: _Frame, result_new: string, layout: bombadil_schema.markup.Layout) -> void
    throws never
{
    match (frame) {
        let f: _FrameSnapshots => {
            f.child_results.push((result_new, layout));
        },
        let f: _FrameJoin => {
            f.layout_all = bombadil_schema.markup.layout_join(f.layout_all, layout);
            if let prev: bombadil_schema.markup.Layout = f.layout_previous {
                let sep = match (prev) {
                    bombadil_schema.markup.Layout.Block => "\n\n",
                    bombadil_schema.markup.Layout.Inline => match (layout) {
                        bombadil_schema.markup.Layout.Inline => if (f.comma_pending) {
                            ", "
                        } else {
                            " "
                        },
                        bombadil_schema.markup.Layout.Block => ":\n\n",
                    },
                };
                f.output.push(sep);
                f.comma_pending = false;
            }
            f.output.push(result_new);
            f.layout_previous = layout;
        },
    }
}

function _finalize(frame: _Frame) -> (string, bombadil_schema.markup.Layout) throws never {
    match (frame) {
        let f: _FrameSnapshots => {
            let layout_all = f.child_results.reduce(
                (acc, pair) -> { bombadil_schema.markup.layout_join(acc, pair.1) },
                bombadil_schema.markup.Layout.Inline,
            );
            let sep = if (layout_all == bombadil_schema.markup.Layout.Inline) {
                ", "
            } else {
                "\n"
            };
            let result = f.child_results.map((pair) -> { pair.0 }).join(sep);
            (result, layout_all)
        },
        let f: _FrameJoin => (f.output.join(""), f.layout_all),
    }
}

class _JsonWorkValue {
    value: baml.json.json,
    indent: int,
}

class _JsonWorkLiteral {
    text: string,
}

type _JsonWork = _JsonWorkValue | _JsonWorkLiteral;

function _push_blue(output: string[], text: string) -> void throws never {
    output.push(`${blue(text)}`);
}

function _render_json_value(output: string[], value: baml.json.json, indent: int) -> void
    throws never
{
    let stack: _JsonWork[] = [
        _JsonWorkValue {
            value: value,
            indent: indent,
        },
    ];

    while let work: _JsonWork = stack.pop() {
        match (work) {
            let lit: _JsonWorkLiteral => output.push(lit.text),
            let item: _JsonWorkValue => _render_json_item(output, stack, item.value, item.indent),
        }
    }
}

function _render_json_item(
    output: string[],
    stack: _JsonWork[],
    value: baml.json.json,
    indent: int,
) -> void throws never {
    match (value) {
        null => _push_blue(output, "null"),
        let b: bool => _push_blue(output, `${b}`),
        let n: int => _push_blue(output, `${n}`),
        let bi: bigint => _push_blue(output, `${bi}`),
        let f: float => _push_blue(output, `${f}`),
        let s: string => {
            if (_is_simple_string(s)) {
                _push_blue(output, s);
            } else {
                let quoted = baml.json.stringify(s) catch (e) {
                    baml.json.SerializationError =>
                        baml.sys.panic("couldn't serialize JSON string as string"),
                };
                _push_blue(output, quoted);
            }
        },
        let items: baml.json.json[] => {
            if (!items) {
                _push_blue(output, "[]");
                return;
            }
            let indent_str = "  ".repeat(indent + 1);
            let i = items.length() - 1;
            while (i >= 0) {
                stack.push(_JsonWorkValue {
                    value: items[i],
                    indent: indent + 1,
                });
                stack.push(_JsonWorkLiteral {
                    text: `\n${indent_str}- `,
                });
                i -= 1;
            }
        },
        let obj: map<string, baml.json.json> => {
            let keys: string[] = obj.keys().collect();
            if (!keys) {
                _push_blue(output, "{}");
                return;
            }
            keys.sort_by((a, b) -> { a.cmp(b) });
            let indent_str = "  ".repeat(indent + 1);
            let i = keys.length() - 1;
            while (i >= 0) {
                let key = keys[i];
                stack.push(_JsonWorkValue {
                    value: obj[key],
                    indent: indent + 1,
                });
                stack.push(_JsonWorkLiteral {
                    text: `\n${indent_str}${key}: `,
                });
                i -= 1;
            }
        },
    }
}

function _is_simple_string(s: string) -> bool throws never {
    if (!s) {
        return false;
    }
    let i = 0;
    let n = s.length();
    while (i < n) {
        let cp = s.code_point_at(i) ?? 0;
        if (cp < 0x20 || (cp >= 0x7f && cp <= 0x9f)) {
            return false;
        }
        i += 1;
    }
    if (
        s is "true"
            | "false"
            | "True"
            | "False"
            | "TRUE"
            | "FALSE"
            | "yes"
            | "no"
            | "Yes"
            | "No"
            | "YES"
            | "NO"
            | "null"
            | "Null"
            | "NULL"
            | "~"
    ) {
        return false;
    }
    let first = s.at(0) ?? "";
    if (
        first is "["
            | "]"
            | "{"
            | "}"
            | ","
            | "&"
            | "*"
            | "#"
            | "?"
            | "|"
            | "-"
            | "<"
            | ">"
            | "="
            | "!"
            | "%"
            | "@"
            | "`"
            | "'"
            | "\""
            | ":"
    ) {
        return false;
    }
    if (s.includes(": ") || s.includes(" #")) {
        return false;
    }
    true
}

// ============================================================================
// Tests (matching every insta snapshot from lib/bombadil/src/styled.rs)
// ============================================================================

function _test_thunk(s: string) -> bombadil_schema.Formula {
    bombadil_schema.FormulaThunk {
        function_name: s,
        negated: false,
    }
}

function _test_start() -> bombadil_schema.Time {
    bombadil_schema.Time.epoch()
}

function _test_time_at(seconds: int) -> bombadil_schema.Time {
    bombadil_schema.Time.epoch() + baml.time.Duration.from_seconds(seconds + 0n)
}

function _test_snapshot(
    index: int,
    name: string,
    value: baml.json.json,
    time: bombadil_schema.Time,
) -> bombadil_schema.Snapshot {
    bombadil_schema.Snapshot {
        index: index,
        name: name,
        value: value,
        time: time,
        excluded: false,
    }
}

function _render_test_violation(violation: bombadil_schema.PropertyViolation) -> string {
    let markup = bombadil_schema.markup.render_violation(violation);
    markup_to_styled(markup, _test_start())
}

testset "styled" {
    test "styled_ansi_and_when" {
        assert.equal(
            `${Styled.with_style("hi", Style.Blue)}`,
            "\u{001b}[34mhi\u{001b}[39m",
        );
        assert.equal(
            `${Styled.with_style("hi", Style.Bold)}`,
            "\u{001b}[1mhi\u{001b}[22m",
        );
        assert.equal(
            `${Styled.with_style("hi", Style.Italic)}`,
            "\u{001b}[3mhi\u{001b}[23m",
        );
        assert.equal(
            `${Styled.with_style("hi", Style.Red)}`,
            "\u{001b}[31mhi\u{001b}[39m",
        );
        assert.equal(`${Styled.with_style("hi", Style.Red).when(false)}`, "hi");
        assert.equal(
            `${Styled.with_style("hi", Style.Red).when(true)}`,
            "\u{001b}[31mhi\u{001b}[39m",
        )
    }

    test "test_invariant_violation" {
        let violation = bombadil_schema.PropertyViolation {
            name: "maxCount",
            violation: bombadil_schema.ViolationAlways {
                subformula: _test_thunk("count.current <= 5"),
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(305),
                violation: bombadil_schema.ViolationFalse {
                    time: _test_time_at(305),
                    condition: "count.current <= 5",
                    snapshots: [_test_snapshot(0, "count", 6, _test_time_at(305))],
                },
            },
        };
        assert.equal(
            _render_test_violation(violation),
            "as of 00:00.000, it should always be the case that count.current <= 5, however at 05:05.000, count = 6",
        )
    }

    test "test_always_implies_eventually" {
        let violation = bombadil_schema.PropertyViolation {
            name: "implicationProperty",
            violation: bombadil_schema.ViolationAlways {
                subformula: bombadil_schema.FormulaImplies {
                    left: _test_thunk("x > 10"),
                    right: bombadil_schema.FormulaEventually {
                        formula: _test_thunk("y == 20"),
                        bound: null,
                    },
                },
                start: _test_time_at(60),
                end: null,
                time: _test_time_at(120),
                violation: bombadil_schema.ViolationImplies {
                    left: _test_thunk("x > 10"),
                    right: bombadil_schema.ViolationEventually {
                        subformula: _test_thunk("y == 20"),
                        reason: bombadil_schema.EventuallyTestEnded {},
                    },
                    antecedent_snapshots: [_test_snapshot(0, "x", 11, _test_time_at(120))],
                },
            },
        };
        assert.equal(
            _render_test_violation(violation),
            "as of 01:00.000, it should always be the case that if x > 10 then eventually y == 20, however from the prior state at 02:00.000, x = 11, failing the implication because y == 20 was never true",
        )
    }

    test "test_bounded_eventually" {
        let violation = bombadil_schema.PropertyViolation {
            name: "errorDisappears",
            violation: bombadil_schema.ViolationAlways {
                subformula: bombadil_schema.FormulaImplies {
                    left: _test_thunk("errorMessage !== null"),
                    right: bombadil_schema.FormulaEventually {
                        formula: _test_thunk("errorMessage === null"),
                        bound: baml.time.Duration.from_seconds(5n),
                    },
                },
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(60),
                violation: bombadil_schema.ViolationImplies {
                    left: _test_thunk("errorMessage !== null"),
                    right: bombadil_schema.ViolationEventually {
                        subformula: _test_thunk("errorMessage === null"),
                        reason: bombadil_schema.EventuallyTimedOut {
                            time: _test_time_at(65),
                        },
                    },
                    antecedent_snapshots: [
                        _test_snapshot(
                            0,
                            "errorMessage",
                            "Error: Failed to load",
                            _test_time_at(60),
                        ),
                    ],
                },
            },
        };
        assert.equal(
            _render_test_violation(violation),
            "as of 00:00.000, it should always be the case that if errorMessage !== null then within 5 seconds errorMessage === null, however from the prior state at 01:00.000, errorMessage = \"Error: Failed to load\", failing the implication because errorMessage === null was never true before 01:05.000",
        )
    }

    test "test_next_violation" {
        let violation = bombadil_schema.PropertyViolation {
            name: "counterStateMachine",
            violation: bombadil_schema.ViolationAlways {
                subformula: bombadil_schema.FormulaOr {
                    left: bombadil_schema.FormulaOr {
                        left: bombadil_schema.FormulaNext {
                            formula: _test_thunk("counterValue.current === 5"),
                        },
                        right: bombadil_schema.FormulaNext {
                            formula: _test_thunk("counterValue.current === 6"),
                        },
                    },
                    right: bombadil_schema.FormulaNext {
                        formula: _test_thunk("counterValue.current === 4"),
                    },
                },
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(30),
                violation: bombadil_schema.ViolationOr {
                    left: bombadil_schema.ViolationOr {
                        left: bombadil_schema.ViolationFalse {
                            time: _test_time_at(31),
                            condition: "counterValue.current === 5",
                            snapshots: [_test_snapshot(0, "counterValue", 10, _test_time_at(31))],
                        },
                        right: bombadil_schema.ViolationFalse {
                            time: _test_time_at(31),
                            condition: "counterValue.current === 6",
                            snapshots: [],
                        },
                    },
                    right: bombadil_schema.ViolationFalse {
                        time: _test_time_at(31),
                        condition: "counterValue.current === 4",
                        snapshots: [],
                    },
                },
            },
        };
        assert.equal(
            _render_test_violation(violation),
            "as of 00:00.000, it should always be the case that next counterValue.current === 5 or next counterValue.current === 6 or next counterValue.current === 4, however from the prior state at 00:31.000, counterValue = 10 and !(counterValue.current === 6) and !(counterValue.current === 4)",
        )
    }

    test "test_bounded_always" {
        let violation = bombadil_schema.PropertyViolation {
            name: "constantNotificationCount",
            violation: bombadil_schema.ViolationAlways {
                subformula: bombadil_schema.FormulaAlways {
                    formula: _test_thunk("notificationCount.current === initial"),
                    bound: baml.time.Duration.from_seconds(10n),
                },
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(120),
                violation: bombadil_schema.ViolationAlways {
                    subformula: _test_thunk("notificationCount.current === initial"),
                    start: _test_time_at(120),
                    end: _test_time_at(130),
                    time: _test_time_at(125),
                    violation: bombadil_schema.ViolationFalse {
                        time: _test_time_at(125),
                        condition: "notificationCount.current === initial",
                        snapshots: [
                            _test_snapshot(0, "notificationCount", 3, _test_time_at(125)),
                        ],
                    },
                },
            },
        };
        assert.equal(
            _render_test_violation(violation),
            "as of 00:00.000, it should always be the case that for 10 seconds notificationCount.current === initial, however as of 02:00.000 and until 02:10.000, it should always be the case that notificationCount.current === initial, however at 02:05.000, notificationCount = 3",
        )
    }

    test "test_complex_snapshots" {
        let user_json: baml.json.json = {
            "name": "Alice",
            "age": 30,
            "tags": ["premium", "verified"],
            "address": { "city": "San Francisco", "zip": "94102" },
        };
        let violation = bombadil_schema.PropertyViolation {
            name: "userDataValid",
            violation: bombadil_schema.ViolationAlways {
                subformula: _test_thunk("user.isValid()"),
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(60),
                violation: bombadil_schema.ViolationFalse {
                    time: _test_time_at(60),
                    condition: "user.isValid()",
                    snapshots: [_test_snapshot(0, "user", user_json, _test_time_at(60))],
                },
            },
        };
        let expected = `
            as of 00:00.000, it should always be the case that user.isValid(), however at 01:00.000:

            user = 
              address: 
                city: San Francisco
                zip: 94102
              age: 30
              name: Alice
              tags: 
                - premium
                - verified
        `;
        assert.equal(_render_test_violation(violation), expected)
    }

    test "test_or_with_temporal_operators" {
        let violation = bombadil_schema.PropertyViolation {
            name: "stateMachine",
            violation: bombadil_schema.ViolationAlways {
                subformula: bombadil_schema.FormulaOr {
                    left: bombadil_schema.FormulaEventually {
                        formula: _test_thunk("state === 'ready'"),
                        bound: baml.time.Duration.from_seconds(30n),
                    },
                    right: bombadil_schema.FormulaAlways {
                        formula: _test_thunk("state === 'disabled'"),
                        bound: null,
                    },
                },
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(10),
                violation: bombadil_schema.ViolationOr {
                    left: bombadil_schema.ViolationEventually {
                        subformula: _test_thunk("state === 'ready'"),
                        reason: bombadil_schema.EventuallyTimedOut {
                            time: _test_time_at(40),
                        },
                    },
                    right: bombadil_schema.ViolationAlways {
                        subformula: _test_thunk("state === 'disabled'"),
                        start: _test_time_at(10),
                        end: null,
                        time: _test_time_at(15),
                        violation: bombadil_schema.ViolationFalse {
                            time: _test_time_at(15),
                            condition: "state === 'disabled'",
                            snapshots: [_test_snapshot(0, "state", "pending", _test_time_at(15))],
                        },
                    },
                },
            },
        };
        assert.equal(
            _render_test_violation(violation),
            "as of 00:00.000, it should always be the case that within 30 seconds state === 'ready' or always state === 'disabled', however state === 'ready' was never true before 00:40.000 and as of 00:10.000, it should always be the case that state === 'disabled', however at 00:15.000, state = pending",
        )
    }

    test "test_snapshot_separator_logic" {
        let all_inline = bombadil_schema.PropertyViolation {
            name: "allInlineSnapshots",
            violation: bombadil_schema.ViolationAlways {
                subformula: _test_thunk("condition"),
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(10),
                violation: bombadil_schema.ViolationFalse {
                    time: _test_time_at(10),
                    condition: "condition",
                    snapshots: [
                        _test_snapshot(0, "foo", 1, _test_time_at(10)),
                        _test_snapshot(1, "bar", 2, _test_time_at(10)),
                        _test_snapshot(2, "baz", "test", _test_time_at(10)),
                    ],
                },
            },
        };

        let empty_obj: map<string, baml.json.json> = {};
        let input_json: baml.json.json = { "active": false, "pendingText": "b", "rect": empty_obj };
        let filters_json: baml.json.json = ["All", "Active", "Completed"];
        let mixed = bombadil_schema.PropertyViolation {
            name: "mixedSnapshots",
            violation: bombadil_schema.ViolationAlways {
                subformula: _test_thunk("condition"),
                start: _test_time_at(0),
                end: null,
                time: _test_time_at(20),
                violation: bombadil_schema.ViolationFalse {
                    time: _test_time_at(20),
                    condition: "condition",
                    snapshots: [
                        _test_snapshot(0, "selectedFilter", "Active", _test_time_at(20)),
                        _test_snapshot(1, "newTodoInput", input_json, _test_time_at(20)),
                        _test_snapshot(2, "availableFilters", filters_json, _test_time_at(20)),
                    ],
                },
            },
        };

        assert.equal(
            _render_test_violation(all_inline),
            "as of 00:00.000, it should always be the case that condition, however at 00:10.000, foo = 1, bar = 2, baz = test",
        );
        let expected_mixed = `
            as of 00:00.000, it should always be the case that condition, however at 00:20.000:

            selectedFilter = Active
            newTodoInput = 
              active: false
              pendingText: b
              rect: {}
            availableFilters = 
              - All
              - Active
              - Completed
        `;
        assert.equal(_render_test_violation(mixed), expected_mixed)
    }
}
