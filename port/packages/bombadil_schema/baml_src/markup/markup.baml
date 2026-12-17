// Port of lib/bombadil-schema/src/markup.rs (with arena Tree matching stdx::tree).

class NodeId {
    index: int,
}

class TreeNode<T> {
    _value: T,
    _parent: NodeId?,
    _children: NodeId[],

    function value(self) -> T {
        self._value
    }

    function parent(self) -> NodeId? {
        self._parent
    }

    function children(self) -> NodeId[] {
        self._children
    }
}

class Tree<T> {
    nodes: TreeNode<T>[],

    function new(value: T) -> Tree<T> {
        Tree.with_capacity(64, value)
    }

    function with_capacity(capacity: int, value: T) -> Tree<T> {
        let root_node = TreeNode<T> {
            _value: value,
            _parent: null,
            _children: [],
        };
        Tree<T> { nodes: [root_node] }
    }

    function root_id(self) -> NodeId {
        NodeId { index: 0 }
    }

    function root(self) -> TreeNode<T> {
        self.nodes[0]
    }

    function insert(self, value: T, parent: NodeId) -> NodeId {
        if (parent.index < 0 || parent.index >= self.nodes.length()) {
            baml.sys.panic(`parent node ${parent.index} is not in the tree`);
        }
        let id = NodeId {
            index: self.nodes.length(),
        };
        self.nodes.push(TreeNode<T> {
            _value: value,
            _parent: parent,
            _children: [],
        });
        self.nodes[parent.index]._children.push(id);
        id
    }

    function get(self, id: NodeId) -> TreeNode<T> {
        if (id.index < 0 || id.index >= self.nodes.length()) {
            baml.sys.panic(`node ${id.index} is not in the tree`);
        }
        self.nodes[id.index]
    }

    implements baml.ops.Index<NodeId> {
        type Output = TreeNode<T>;

        function index(self, idx: NodeId) -> TreeNode<T> {
            self.get(idx)
        }
    }
}

// Leaf nodes
class NodeText {
    text: string,
}

class NodeCode {
    code: string,
}

class NodeTime {
    time: root.schema.Time,
}

class NodeKeyword {
    keyword: string,
}

class NodeCodeBlock {
    code: string,
}

class NodeSnapshotMarkup {
    name: string,
    value: baml.json.json,
}

class NodeComma {}

// Branch nodes
class NodeSnapshots {}

class NodeJoin {}

type Node = NodeText
    | NodeCode
    | NodeTime
    | NodeKeyword
    | NodeCodeBlock
    | NodeSnapshotMarkup
    | NodeComma
    | NodeSnapshots
    | NodeJoin;

type Markup = Tree<Node>;

class _ViolationWorkItem {
    violation: root.schema.Violation,
    time: root.schema.Time,
    parent_id: NodeId,
}

class _NodeWorkItem {
    node: Node,
    parent_id: NodeId,
}

type _ViolationWork = _ViolationWorkItem | _NodeWorkItem;

class _FormulaWorkItem {
    formula: root.schema.Formula,
    parent_id: NodeId,
}

type _FormulaWork = _FormulaWorkItem | _NodeWorkItem;

function render_violation(violation: root.schema.PropertyViolation) -> Markup {
    let tree = Tree.new<Node>(NodeJoin {});
    let stack: _ViolationWork[] = [
        _ViolationWorkItem {
            violation: violation.violation,
            time: _get_violation_time(violation.violation),
            parent_id: tree.root_id(),
        },
    ];

    while let work: _ViolationWork = stack.pop() {
        match (work) {
            let item: _ViolationWorkItem => {
                _render_violation_item(tree, stack, item.violation, item.time, item.parent_id);
            },
            let item: _NodeWorkItem => {
                tree.insert(item.node, item.parent_id);
            },
        }
    }

    tree
}

function _render_violation_item(
    tree: Markup,
    stack: _ViolationWork[],
    violation: root.schema.Violation,
    time: root.schema.Time,
    parent_id: NodeId,
) -> void {
    match (violation) {
        let v: root.schema.ViolationFalse => {
            if (!v.snapshots) {
                _render_code(tree, parent_id, `!(${v.condition})`);
            } else {
                _render_snapshots(tree, parent_id, v.snapshots, time);
            }
        },
        let v: root.schema.ViolationEventually => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            _render_formula(tree, join_id, v.subformula);
            match (v.reason) {
                let r: root.schema.EventuallyTimedOut => {
                    tree.insert(
                        NodeText {
                            text: "was never true before",
                        },
                        join_id,
                    );
                    tree.insert(NodeTime { time: r.time }, join_id);
                },
                root.schema.EventuallyTestEnded => {
                    tree.insert(
                        NodeKeyword {
                            keyword: "was never true",
                        },
                        join_id,
                    );
                },
            };
        },
        let v: root.schema.ViolationAlways => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            tree.insert(NodeText { text: "as of" }, join_id);
            tree.insert(NodeTime { time: v.start }, join_id);
            if let end_time: root.schema.Time = v.end {
                tree.insert(NodeText { text: "and until" }, join_id);
                tree.insert(NodeTime { time: end_time }, join_id);
            }
            tree.insert(NodeComma {}, join_id);
            tree.insert(
                NodeText {
                    text: "it should always be the case that",
                },
                join_id,
            );
            _render_formula(tree, join_id, v.subformula);
            tree.insert(NodeComma {}, join_id);
            tree.insert(NodeText { text: "however" }, join_id);
            stack.push(_ViolationWorkItem {
                violation: v.violation,
                time: v.time,
                parent_id: join_id,
            });
        },
        let v: root.schema.ViolationAnd => {
            _push_binary_violation(tree, stack, parent_id, v.left, v.right, time);
        },
        let v: root.schema.ViolationOr => {
            _push_binary_violation(tree, stack, parent_id, v.left, v.right, time);
        },
        let v: root.schema.ViolationImplies => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            let implies_time = _get_violation_time(v.right);
            if (v.antecedent_snapshots) {
                _render_snapshots(tree, join_id, v.antecedent_snapshots, implies_time);
                tree.insert(NodeComma {}, join_id);
                tree.insert(
                    NodeText {
                        text: "failing the implication because",
                    },
                    join_id,
                );
            } else {
                _render_formula(tree, join_id, v.left);
                tree.insert(NodeKeyword { keyword: "implies" }, join_id);
            }
            stack.push(_ViolationWorkItem {
                violation: v.right,
                time: implies_time,
                parent_id: join_id,
            });
        },
    }
}

function _push_binary_violation(
    tree: Markup,
    stack: _ViolationWork[],
    parent_id: NodeId,
    left: root.schema.Violation,
    right: root.schema.Violation,
    time: root.schema.Time,
) -> void {
    let join_id = tree.insert(NodeJoin {}, parent_id);
    stack.push(_ViolationWorkItem {
        violation: right,
        time: time,
        parent_id: join_id,
    });
    stack.push(_NodeWorkItem {
        node: NodeKeyword { keyword: "and" },
        parent_id: join_id,
    });
    stack.push(_ViolationWorkItem {
        violation: left,
        time: time,
        parent_id: join_id,
    });
}

function _get_violation_time(violation: root.schema.Violation) -> root.schema.Time {
    let current = violation;
    while (true) {
        match (current) {
            let v: root.schema.ViolationFalse => return v.time,
            let v: root.schema.ViolationAlways => return v.time,
            let v: root.schema.ViolationEventually => {
                return match (v.reason) {
                    let r: root.schema.EventuallyTimedOut => r.time,
                    root.schema.EventuallyTestEnded => root.schema.Time.epoch(),
                };
            },
            let v: root.schema.ViolationImplies => {
                current = v.right;
            },
            let v: root.schema.ViolationAnd => {
                current = v.left;
            },
            let v: root.schema.ViolationOr => {
                current = v.left;
            },
        }
    }
}

function _render_code(tree: Markup, parent_id: NodeId, code: string) -> void {
    let node: Node = if (code.includes("\n")) {
        NodeCodeBlock { code: code }
    } else {
        NodeCode { code: code }
    };
    tree.insert(node, parent_id);
}

class _SnapshotGroup {
    time: root.schema.Time,
    snapshots: root.schema.Snapshot[],
}

function _insert_snapshot_group(
    tree: Markup,
    join_id: NodeId,
    snapshots: root.schema.Snapshot[],
) -> void {
    let snapshots_id = tree.insert(NodeSnapshots {}, join_id);
    for (let snapshot in snapshots) {
        tree.insert(
            NodeSnapshotMarkup {
                name: _snapshot_name(snapshot),
                value: snapshot.value,
            },
            snapshots_id,
        );
    }
}

function _render_snapshots(
    tree: Markup,
    parent_id: NodeId,
    snapshots: root.schema.Snapshot[],
    current_time: root.schema.Time,
) -> void {
    let current = snapshots.filter((s) -> { s.time == current_time });
    let other = snapshots.filter((s) -> { s.time != current_time });

    let groups: _SnapshotGroup[] = [];
    for (let snapshot in other) {
        let existing = groups.find((g) -> { g.time == snapshot.time });
        if let g: _SnapshotGroup = existing {
            g.snapshots.push(snapshot);
        } else {
            groups.push(_SnapshotGroup {
                time: snapshot.time,
                snapshots: [snapshot],
            });
        }
    }
    // Descending order by time (matches Rust BTreeMap::iter().rev()).
    groups.sort_by((a, b) -> { b.time.cmp(a.time) });

    let join_id = tree.insert(NodeJoin {}, parent_id);
    let has_snapshots = false;

    if (current) {
        tree.insert(NodeText { text: "at" }, join_id);
        tree.insert(NodeTime { time: current_time }, join_id);
        tree.insert(NodeComma {}, join_id);
        _insert_snapshot_group(tree, join_id, current);
        has_snapshots = true;
    }

    for (let group in groups) {
        if (has_snapshots) {
            tree.insert(NodeComma {}, join_id);
            tree.insert(NodeText { text: "and" }, join_id);
        }
        tree.insert(
            NodeText {
                text: "from the prior state at",
            },
            join_id,
        );
        tree.insert(NodeTime { time: group.time }, join_id);
        tree.insert(NodeComma {}, join_id);
        _insert_snapshot_group(tree, join_id, group.snapshots);
        has_snapshots = true;
    }
}

function _snapshot_name(snapshot: root.schema.Snapshot) -> string {
    snapshot.name ?? `extractors[${snapshot.index}]`
}

function _pluralize(count: bigint, unit: string) -> string {
    if (count == 1n) {
        `1 ${unit}`
    } else {
        `${count} ${unit}s`
    }
}

function format_bound(duration: baml.time.Duration) -> string {
    let milliseconds = duration.to_milliseconds();

    if (milliseconds == 0n) {
        "0 milliseconds"
    } else if (milliseconds % 60_000n == 0n) {
        _pluralize(milliseconds / 60_000n, "minute")
    } else if (milliseconds % 1_000n == 0n) {
        _pluralize(milliseconds / 1_000n, "second")
    } else {
        _pluralize(milliseconds, "millisecond")
    }
}

function _render_formula(tree: Markup, parent_id: NodeId, formula: root.schema.Formula) -> void {
    let stack: _FormulaWork[] = [
        _FormulaWorkItem {
            formula: formula,
            parent_id: parent_id,
        },
    ];

    while let work: _FormulaWork = stack.pop() {
        match (work) {
            let item: _FormulaWorkItem => {
                _render_formula_item(tree, stack, item.formula, item.parent_id);
            },
            let item: _NodeWorkItem => {
                tree.insert(item.node, item.parent_id);
            },
        }
    }
}

function _push_binary_formula(
    tree: Markup,
    stack: _FormulaWork[],
    join_id: NodeId,
    left: root.schema.Formula,
    keyword: string,
    right: root.schema.Formula,
) -> void {
    stack.push(_FormulaWorkItem {
        formula: right,
        parent_id: join_id,
    });
    stack.push(_NodeWorkItem {
        node: NodeKeyword { keyword: keyword },
        parent_id: join_id,
    });
    stack.push(_FormulaWorkItem {
        formula: left,
        parent_id: join_id,
    });
}

function _render_formula_item(
    tree: Markup,
    stack: _FormulaWork[],
    formula: root.schema.Formula,
    parent_id: NodeId,
) -> void {
    match (formula) {
        let f: root.schema.FormulaPure => {
            _render_code(tree, parent_id, f.pretty);
        },
        let f: root.schema.FormulaThunk => {
            let text = if (f.negated) {
                `not(${f.function_name})`
            } else {
                f.function_name
            };
            _render_code(tree, parent_id, text);
        },
        let f: root.schema.FormulaAnd => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            _push_binary_formula(tree, stack, join_id, f.left, "and", f.right);
        },
        let f: root.schema.FormulaOr => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            _push_binary_formula(tree, stack, join_id, f.left, "or", f.right);
        },
        let f: root.schema.FormulaImplies => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            tree.insert(NodeKeyword { keyword: "if" }, join_id);
            _push_binary_formula(tree, stack, join_id, f.left, "then", f.right);
        },
        let f: root.schema.FormulaNext => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            tree.insert(NodeKeyword { keyword: "next" }, join_id);
            stack.push(_FormulaWorkItem {
                formula: f.formula,
                parent_id: join_id,
            });
        },
        let f: root.schema.FormulaAlways => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            if let bound: baml.time.Duration = f.bound {
                tree.insert(
                    NodeText {
                        text: `for ${format_bound(bound)}`,
                    },
                    join_id,
                );
            } else {
                tree.insert(NodeKeyword { keyword: "always" }, join_id);
            }
            stack.push(_FormulaWorkItem {
                formula: f.formula,
                parent_id: join_id,
            });
        },
        let f: root.schema.FormulaEventually => {
            let join_id = tree.insert(NodeJoin {}, parent_id);
            if let bound: baml.time.Duration = f.bound {
                tree.insert(NodeText { text: "within" }, join_id);
                tree.insert(
                    NodeText {
                        text: format_bound(bound),
                    },
                    join_id,
                );
            } else {
                tree.insert(
                    NodeKeyword {
                        keyword: "eventually",
                    },
                    join_id,
                );
            }
            stack.push(_FormulaWorkItem {
                formula: f.formula,
                parent_id: join_id,
            });
        },
    }
}

enum Layout {
    Inline,
    Block,
}

function layout_join(a: Layout, b: Layout) -> Layout {
    if (a == Layout.Inline && b == Layout.Inline) {
        Layout.Inline
    } else {
        Layout.Block
    }
}

function layout_for_json(value: baml.json.json) -> Layout {
    match (value) {
        let items: baml.json.json[] => {
            if (items) {
                Layout.Block
            } else {
                Layout.Inline
            }
        },
        let obj: map<string, baml.json.json> => {
            if (obj) {
                Layout.Block
            } else {
                Layout.Inline
            }
        },
        _ => Layout.Inline,
    }
}
