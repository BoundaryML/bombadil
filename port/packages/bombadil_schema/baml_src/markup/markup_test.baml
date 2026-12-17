// Tests for root.markup (including Tree tests, format_bound, Layout, and render_violation).

function _collect_leaves(tree: Markup, id: NodeId, out: Node[]) -> void {
    let node = tree[id];
    let val = node.value();
    match (val) {
        NodeJoin | NodeSnapshots => {
            for (let child in node.children()) {
                _collect_leaves(tree, child, out);
            }
        },
        _ => {
            out.push(val);
        },
    }
}

function _leaves(tree: Markup) -> Node[] {
    let out: Node[] = [];
    _collect_leaves(tree, tree.root_id(), out);
    out
}

test "tree inserts_into_parents property test" {
    let rng = baml.random.Xoshiro256PlusPlus.new();
    let trial = 0;
    while (trial < 25) {
        let count = int.random(1, 30, rng = rng) catch (e) {
            baml.errors.InvalidArgument => 1,
        };
        let tree = Tree.new<int>(0);
        let ids: NodeId[] = [tree.root_id()];
        let pairs: (int, int)[] = [];
        let id = 1;
        while (id < count) {
            let parent = int.random(0, id, rng = rng) catch (e) {
                baml.errors.InvalidArgument => 0,
            };
            pairs.push((parent, id));
            let child_id = tree.insert(id, ids[parent]);
            ids.push(child_id);
            id += 1;
        }
        assert.equal(tree.root().value(), 0);
        assert.equal(tree.root().parent(), null);
        for (let pair in pairs) {
            let child_id = ids[pair.1];
            let child_node = tree[child_id];
            assert.equal(child_node.value(), pair.1);
            let parent_id = child_node.parent() ?? tree.root_id();
            let parent_node = tree[parent_id];
            assert.equal(parent_node.value(), pair.0);
            assert.is_true(parent_node.children().includes(child_id));
        }
        trial += 1;
    }
}

test "format_bound milliseconds seconds and minutes" {
    assert.equal(
        format_bound(baml.time.Duration.from_milliseconds(0)),
        "0 milliseconds",
    );
    assert.equal(
        format_bound(baml.time.Duration.from_milliseconds(1)),
        "1 millisecond",
    );
    assert.equal(
        format_bound(baml.time.Duration.from_milliseconds(500)),
        "500 milliseconds",
    );
    assert.equal(
        format_bound(baml.time.Duration.from_milliseconds(1500)),
        "1500 milliseconds",
    );
    assert.equal(format_bound(baml.time.Duration.from_seconds(1)), "1 second");
    assert.equal(
        format_bound(baml.time.Duration.from_seconds(5)),
        "5 seconds",
    );
    assert.equal(
        format_bound(baml.time.Duration.from_seconds(90)),
        "90 seconds",
    );
    assert.equal(format_bound(baml.time.Duration.from_minutes(1)), "1 minute");
    assert.equal(
        format_bound(baml.time.Duration.from_minutes(2)),
        "2 minutes",
    )
}

test "layout join and layout_for_json" {
    assert.equal(layout_join(Layout.Inline, Layout.Inline), Layout.Inline);
    assert.equal(layout_join(Layout.Inline, Layout.Block), Layout.Block);
    assert.equal(layout_join(Layout.Block, Layout.Inline), Layout.Block);
    assert.equal(layout_join(Layout.Block, Layout.Block), Layout.Block);

    let empty_arr: baml.json.json[] = [];
    let empty_obj: map<string, baml.json.json> = {};
    assert.equal(layout_for_json(null), Layout.Inline);
    assert.equal(layout_for_json(true), Layout.Inline);
    assert.equal(layout_for_json(42), Layout.Inline);
    assert.equal(layout_for_json("hi"), Layout.Inline);
    assert.equal(layout_for_json(empty_arr), Layout.Inline);
    assert.equal(layout_for_json(empty_obj), Layout.Inline);
    assert.equal(layout_for_json([1]), Layout.Block);
    assert.equal(layout_for_json({ "a": 1 }), Layout.Block)
}

test "render_violation false without snapshots renders code and code_block" {
    let t = root.schema.Time.from_micros(1000);
    let pv_inline = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationFalse {
            time: t,
            condition: "x > 0",
            snapshots: [],
        },
    };
    assert.equal(_leaves(render_violation(pv_inline)), [
        NodeCode { code: "!(x > 0)" },
    ]);

    let pv_multiline = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationFalse {
            time: t,
            condition: "a &&\nb",
            snapshots: [],
        },
    };
    assert.equal(_leaves(render_violation(pv_multiline)), [
        NodeCodeBlock { code: "!(a &&\nb)" },
    ])
}

test "render_violation false with snapshots orders current first then prior descending" {
    let t1 = root.schema.Time.from_micros(100);
    let t2 = root.schema.Time.from_micros(200);
    let t3 = root.schema.Time.from_micros(300);

    let pv = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationFalse {
            time: t3,
            condition: "cond",
            snapshots: [
                root.schema.Snapshot {
                    index: 0,
                    name: "oldest",
                    value: 1,
                    time: t1,
                    excluded: false,
                },
                root.schema.Snapshot {
                    index: 1,
                    name: null,
                    value: 3,
                    time: t3,
                    excluded: false,
                },
                root.schema.Snapshot {
                    index: 2,
                    name: "middle",
                    value: 2,
                    time: t2,
                    excluded: false,
                },
            ],
        },
    };

    let leaves = _leaves(render_violation(pv));
    assert.equal(leaves, [
        NodeText { text: "at" },
        NodeTime { time: t3 },
        NodeComma {},
        NodeSnapshotMarkup {
            name: "extractors[1]",
            value: 3,
        },
        NodeComma {},
        NodeText { text: "and" },
        NodeText {
            text: "from the prior state at",
        },
        NodeTime { time: t2 },
        NodeComma {},
        NodeSnapshotMarkup {
            name: "middle",
            value: 2,
        },
        NodeComma {},
        NodeText { text: "and" },
        NodeText {
            text: "from the prior state at",
        },
        NodeTime { time: t1 },
        NodeComma {},
        NodeSnapshotMarkup {
            name: "oldest",
            value: 1,
        },
    ])
}

test "render_violation eventually timed_out and test_ended" {
    let t = root.schema.Time.from_micros(500);
    let f: root.schema.Formula = root.schema.FormulaThunk {
        function_name: "ready",
        negated: false,
    };

    let pv_to = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationEventually {
            subformula: f,
            reason: root.schema.EventuallyTimedOut { time: t },
        },
    };
    assert.equal(_leaves(render_violation(pv_to)), [
        NodeCode { code: "ready" },
        NodeText {
            text: "was never true before",
        },
        NodeTime { time: t },
    ]);

    let pv_end = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationEventually {
            subformula: f,
            reason: root.schema.EventuallyTestEnded {},
        },
    };
    assert.equal(_leaves(render_violation(pv_end)), [
        NodeCode { code: "ready" },
        NodeKeyword {
            keyword: "was never true",
        },
    ])
}

test "render_violation always with and without end time" {
    let t1 = root.schema.Time.from_micros(100);
    let t2 = root.schema.Time.from_micros(200);
    let t3 = root.schema.Time.from_micros(300);
    let inner: root.schema.Violation = root.schema.ViolationFalse {
        time: t2,
        condition: "ok",
        snapshots: [],
    };
    let f: root.schema.Formula = root.schema.FormulaPure {
        value: false,
        pretty: "ok",
    };

    let pv_open = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationAlways {
            violation: inner,
            subformula: f,
            start: t1,
            end: null,
            time: t2,
        },
    };
    assert.equal(_leaves(render_violation(pv_open)), [
        NodeText { text: "as of" },
        NodeTime { time: t1 },
        NodeComma {},
        NodeText {
            text: "it should always be the case that",
        },
        NodeCode { code: "ok" },
        NodeComma {},
        NodeText { text: "however" },
        NodeCode { code: "!(ok)" },
    ]);

    let pv_closed = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationAlways {
            violation: inner,
            subformula: f,
            start: t1,
            end: t3,
            time: t2,
        },
    };
    assert.equal(_leaves(render_violation(pv_closed)), [
        NodeText { text: "as of" },
        NodeTime { time: t1 },
        NodeText { text: "and until" },
        NodeTime { time: t3 },
        NodeComma {},
        NodeText {
            text: "it should always be the case that",
        },
        NodeCode { code: "ok" },
        NodeComma {},
        NodeText { text: "however" },
        NodeCode { code: "!(ok)" },
    ])
}

test "render_violation and or implies" {
    let t = root.schema.Time.from_micros(400);
    let left_v: root.schema.Violation = root.schema.ViolationFalse {
        time: t,
        condition: "a",
        snapshots: [],
    };
    let right_v: root.schema.Violation = root.schema.ViolationFalse {
        time: t,
        condition: "b",
        snapshots: [],
    };

    let expected_bin: Node[] = [
        NodeCode { code: "!(a)" },
        NodeKeyword { keyword: "and" },
        NodeCode { code: "!(b)" },
    ];
    assert.equal(
        _leaves(render_violation(root.schema.PropertyViolation {
            name: "p",
            violation: root.schema.ViolationAnd {
                left: left_v,
                right: right_v,
            },
        })),
        expected_bin,
    );
    assert.equal(
        _leaves(render_violation(root.schema.PropertyViolation {
            name: "p",
            violation: root.schema.ViolationOr {
                left: left_v,
                right: right_v,
            },
        })),
        expected_bin,
    );

    let ant: root.schema.Formula = root.schema.FormulaThunk {
        function_name: "p",
        negated: true,
    };
    let pv_imp_no_snaps = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationImplies {
            left: ant,
            right: right_v,
            antecedent_snapshots: [],
        },
    };
    assert.equal(_leaves(render_violation(pv_imp_no_snaps)), [
        NodeCode { code: "not(p)" },
        NodeKeyword { keyword: "implies" },
        NodeCode { code: "!(b)" },
    ]);

    let pv_imp_snaps = root.schema.PropertyViolation {
        name: "p",
        violation: root.schema.ViolationImplies {
            left: ant,
            right: right_v,
            antecedent_snapshots: [
                root.schema.Snapshot {
                    index: 0,
                    name: "flag",
                    value: true,
                    time: t,
                    excluded: false,
                },
            ],
        },
    };
    assert.equal(_leaves(render_violation(pv_imp_snaps)), [
        NodeText { text: "at" },
        NodeTime { time: t },
        NodeComma {},
        NodeSnapshotMarkup {
            name: "flag",
            value: true,
        },
        NodeComma {},
        NodeText {
            text: "failing the implication because",
        },
        NodeCode { code: "!(b)" },
    ])
}

test "render_formula covers all formula variants" {
    let p: root.schema.Formula = root.schema.FormulaPure {
        value: true,
        pretty: "P",
    };
    let q: root.schema.Formula = root.schema.FormulaThunk {
        function_name: "Q",
        negated: true,
    };
    let complex: root.schema.Formula = root.schema.FormulaImplies {
        left: root.schema.FormulaAnd {
            left: root.schema.FormulaAlways {
                formula: p,
                bound: null,
            },
            right: root.schema.FormulaAlways {
                formula: q,
                bound: baml.time.Duration.from_seconds(5),
            },
        },
        right: root.schema.FormulaOr {
            left: root.schema.FormulaNext {
                formula: root.schema.FormulaEventually {
                    formula: p,
                    bound: null,
                },
            },
            right: root.schema.FormulaEventually {
                formula: q,
                bound: baml.time.Duration.from_minutes(2),
            },
        },
    };

    let pv = root.schema.PropertyViolation {
        name: "complex",
        violation: root.schema.ViolationEventually {
            subformula: complex,
            reason: root.schema.EventuallyTestEnded {},
        },
    };
    assert.equal(_leaves(render_violation(pv)), [
        NodeKeyword { keyword: "if" },
        NodeKeyword { keyword: "always" },
        NodeCode { code: "P" },
        NodeKeyword { keyword: "and" },
        NodeText {
            text: "for 5 seconds",
        },
        NodeCode { code: "not(Q)" },
        NodeKeyword { keyword: "then" },
        NodeKeyword { keyword: "next" },
        NodeKeyword {
            keyword: "eventually",
        },
        NodeCode { code: "P" },
        NodeKeyword { keyword: "or" },
        NodeText { text: "within" },
        NodeText { text: "2 minutes" },
        NodeCode { code: "not(Q)" },
        NodeKeyword {
            keyword: "was never true",
        },
    ])
}

test "tree panics on invalid node id" {
    let tree = Tree.new<int>(0);
    let bad_get = false;
    tree[NodeId { index: 99 }] catch (p) {
        baml.panics.Panic => {
            bad_get = true;
            tree.root()
        },
    };
    assert.is_true(bad_get);

    let bad_insert = false;
    tree.insert(1, NodeId { index: 99 }) catch (p) {
        baml.panics.Panic => {
            bad_insert = true;
            tree.root_id()
        },
    };
    assert.is_true(bad_insert)
}
