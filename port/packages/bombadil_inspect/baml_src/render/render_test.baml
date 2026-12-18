function _t_micros(us: int) -> bombadil_schema.Time {
    bombadil_schema.Time.from_micros(us) catch (e) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

testset "render" {
    test "render_json renders empty array and empty object as literals" {
        assert.equal(render_json([]), `<code class="json-literal">[]</code>`);
        assert.equal(render_json({}), `<code class="json-literal">{}</code>`)
    }

    test "render_json renders scalars and printable vs non-printable strings" {
        assert.equal(render_json(null), `<code class="json-literal">null</code>`);
        assert.equal(render_json(true), `<code class="json-literal">true</code>`);
        assert.equal(render_json(42), `<code class="json-literal">42</code>`);
        assert.equal(
            render_json("hello\n\tworld"),
            `<span class="json-string">hello\n\tworld</span>`,
        );
        assert.equal(
            render_json("<script>&\"'"),
            `<span class="json-string">&lt;script&gt;&amp;&quot;&#39;</span>`,
        );
        let ctrl = "line\rbreak";
        assert.equal(
            render_json(ctrl),
            `<code class="json-literal" title="line\rbreak">&quot;line\\rbreak&quot;</code>`,
        )
    }

    test "render_json renders nested arrays including null items" {
        let val: baml.json.json = [1, null, "ok", []];
        assert.equal(
            render_json(val),
            `<ul class="json-array"><li><code class="json-literal">1</code></li><li><code class="json-literal">null</code></li><li><span class="json-string">ok</span></li><li><code class="json-literal">[]</code></li></ul>`,
        )
    }

    test "render_json sorts object keys and sets inline vs block classes" {
        let val: baml.json.json = { "z": 1, "a": [10], "m": "hi" };
        assert.equal(
            render_json(val),
            `<dl class="json-object"><div class="json-entry"><dt>a</dt><dd><ul class="json-array"><li><code class="json-literal">10</code></li></ul></dd></div><div class="json-entry inline"><dt>m</dt><dd><span class="json-string">hi</span></dd></div><div class="json-entry inline"><dt>z</dt><dd><code class="json-literal">1</code></dd></div></dl>`,
        )
    }

    test "markup_to_html renders leaf root nodes directly" {
        let t0 = _t_micros(0);
        let text_tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeText { text: "a < b" },
        );
        assert.equal(markup_to_html(text_tree, t0), "a &lt; b");

        let code_tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeCode { code: "x && y" },
        );
        assert.equal(markup_to_html(code_tree, t0), "<code>x &amp;&amp; y</code>");

        let block_tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeCodeBlock { code: "a\nb" },
        );
        assert.equal(
            markup_to_html(block_tree, t0),
            "<pre><code>a\nb</code></pre>",
        )
    }

    test "markup_to_html handles inline spaces, commas, and nested Join splicing" {
        let t0 = _t_micros(1_000_000);
        let t1 = _t_micros(2_500_000);
        let tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeJoin {},
        );
        let r = tree.root_id();
        tree.insert(bombadil_schema.markup.NodeText { text: "at" }, r);
        let nested = tree.insert(bombadil_schema.markup.NodeJoin {}, r);
        tree.insert(bombadil_schema.markup.NodeTime { time: t1 }, nested);
        tree.insert(bombadil_schema.markup.NodeComma {}, nested);
        tree.insert(bombadil_schema.markup.NodeKeyword { keyword: "always" }, r);
        assert.equal(
            markup_to_html(tree, t0),
            `<p>at <time>00:01.500</time>, <span class="keyword">always</span></p>`,
        )
    }

    test "markup_to_html transitions inline to block with colon and separates blocks" {
        let t0 = _t_micros(0);
        let tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeJoin {},
        );
        let r = tree.root_id();
        tree.insert(bombadil_schema.markup.NodeText { text: "failed" }, r);
        tree.insert(
            bombadil_schema.markup.NodeCodeBlock {
                code: "line1\nline2",
            },
            r,
        );
        tree.insert(
            bombadil_schema.markup.NodeCodeBlock {
                code: "line3\nline4",
            },
            r,
        );
        tree.insert(bombadil_schema.markup.NodeText { text: "after" }, r);
        assert.equal(
            markup_to_html(tree, t0),
            "<p>failed:</p><pre><code>line1\nline2</code></pre>\n\n<pre><code>line3\nline4</code></pre>\n\n<p>after</p>",
        )
    }

    test "markup_to_html renders ViolationFalse without snapshots" {
        let t0 = _t_micros(0);
        let pv = bombadil_schema.PropertyViolation {
            name: "no_errors",
            violation: bombadil_schema.ViolationFalse {
                time: _t_micros(1_000_000),
                condition: "count == 0",
                snapshots: [],
            },
        };
        assert.equal(
            markup_to_html(render_violation(pv), t0),
            "<p><code>!(count == 0)</code></p>",
        )
    }

    test "markup_to_html renders ViolationFalse with inline snapshots" {
        let t0 = _t_micros(0);
        let t1 = _t_micros(2_000_000);
        let pv = bombadil_schema.PropertyViolation {
            name: "positive",
            violation: bombadil_schema.ViolationFalse {
                time: t1,
                condition: "x > 0",
                snapshots: [
                    bombadil_schema.Snapshot {
                        index: 0,
                        name: "x",
                        value: -1,
                        time: t1,
                        excluded: false,
                    },
                ],
            },
        };
        assert.equal(
            markup_to_html(render_violation(pv), t0),
            `<p>at <time>00:02.000</time>, <span class="snapshot-inline"><dl class="snapshot-values inline"><div class="json-entry inline"><dt>x</dt><dd><code class="json-literal">-1</code></dd></div></dl></span></p>`,
        )
    }

    test "markup_to_html renders ViolationFalse with block snapshot" {
        let t0 = _t_micros(0);
        let t1 = _t_micros(3_000_000);
        let pv = bombadil_schema.PropertyViolation {
            name: "items_ok",
            violation: bombadil_schema.ViolationFalse {
                time: t1,
                condition: "items.length == 0",
                snapshots: [
                    bombadil_schema.Snapshot {
                        index: 0,
                        name: "items",
                        value: ["bad"],
                        time: t1,
                        excluded: false,
                    },
                ],
            },
        };
        assert.equal(
            markup_to_html(render_violation(pv), t0),
            `<p>at <time>00:03.000</time>:</p><dl class="snapshot-values"><div class="json-entry"><dt>items</dt><dd><ul class="json-array"><li><span class="json-string">bad</span></li></ul></dd></div></dl>`,
        )
    }

    test "markup_to_html renders ViolationEventually TimedOut and TestEnded" {
        let t0 = _t_micros(0);
        let f = bombadil_schema.FormulaPure {
            value: false,
            pretty: "ready",
        };
        let timed_out = bombadil_schema.PropertyViolation {
            name: "loads",
            violation: bombadil_schema.ViolationEventually {
                subformula: f,
                reason: bombadil_schema.EventuallyTimedOut {
                    time: _t_micros(5_000_000),
                },
            },
        };
        assert.equal(
            markup_to_html(render_violation(timed_out), t0),
            `<p><code>ready</code> was never true before <time>00:05.000</time></p>`,
        );

        let ended = bombadil_schema.PropertyViolation {
            name: "loads",
            violation: bombadil_schema.ViolationEventually {
                subformula: f,
                reason: bombadil_schema.EventuallyTestEnded {},
            },
        };
        assert.equal(
            markup_to_html(render_violation(ended), t0),
            `<p><code>ready</code> <span class="keyword">was never true</span></p>`,
        )
    }

    test "markup_to_html renders ViolationAlways with start and end" {
        let t0 = _t_micros(0);
        let pv = bombadil_schema.PropertyViolation {
            name: "inv",
            violation: bombadil_schema.ViolationAlways {
                start: _t_micros(1_000_000),
                end: _t_micros(4_000_000),
                time: _t_micros(2_000_000),
                subformula: bombadil_schema.FormulaPure {
                    value: false,
                    pretty: "ok",
                },
                violation: bombadil_schema.ViolationFalse {
                    time: _t_micros(2_000_000),
                    condition: "ok",
                    snapshots: [],
                },
            },
        };
        assert.equal(
            markup_to_html(render_violation(pv), t0),
            `<p>as of <time>00:01.000</time> and until <time>00:04.000</time>, it should always be the case that <code>ok</code>, however <code>!(ok)</code></p>`,
        )
    }

    test "markup_to_html renders ViolationImplies with and without antecedent snapshots" {
        let t0 = _t_micros(0);
        let t1 = _t_micros(2_000_000);
        let with_snaps = bombadil_schema.PropertyViolation {
            name: "imp",
            violation: bombadil_schema.ViolationImplies {
                left: bombadil_schema.FormulaPure {
                    value: true,
                    pretty: "a",
                },
                right: bombadil_schema.ViolationFalse {
                    time: t1,
                    condition: "b",
                    snapshots: [],
                },
                antecedent_snapshots: [
                    bombadil_schema.Snapshot {
                        index: 0,
                        name: "a",
                        value: true,
                        time: t1,
                        excluded: false,
                    },
                ],
            },
        };
        let html_snaps = markup_to_html(render_violation(with_snaps), t0);
        assert.contains(html_snaps, "failing the implication because");
        assert.contains(html_snaps, "<code>!(b)</code>");

        let no_snaps = bombadil_schema.PropertyViolation {
            name: "imp2",
            violation: bombadil_schema.ViolationImplies {
                left: bombadil_schema.FormulaPure {
                    value: true,
                    pretty: "a",
                },
                right: bombadil_schema.ViolationFalse {
                    time: t1,
                    condition: "b",
                    snapshots: [],
                },
                antecedent_snapshots: [],
            },
        };
        assert.equal(
            markup_to_html(render_violation(no_snaps), t0),
            `<p><code>a</code> <span class="keyword">implies</span> <code>!(b)</code></p>`,
        )
    }

    test "markup_to_html panics when root is Comma" {
        let tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeComma {},
        );
        let panicked = false;
        markup_to_html(tree, _t_micros(0)) catch (e) {
            baml.panics.Panic => {
                panicked = true;
                ""
            },
        };
        assert.is_true(panicked)
    }

    test "markup_to_html panics on Join under Snapshots" {
        let tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeSnapshots {},
        );
        tree.insert(bombadil_schema.markup.NodeJoin {}, tree.root_id());
        let panicked = false;
        markup_to_html(tree, _t_micros(0)) catch (e) {
            baml.panics.Panic => {
                panicked = true;
                ""
            },
        };
        assert.is_true(panicked)
    }

    test "markup_to_html renders ViolationAnd and ViolationOr with keyword and" {
        let t0 = _t_micros(0);
        let t1 = _t_micros(1_000_000);
        let left = bombadil_schema.ViolationFalse {
            time: t1,
            condition: "a",
            snapshots: [],
        };
        let right = bombadil_schema.ViolationFalse {
            time: t1,
            condition: "b",
            snapshots: [],
        };
        let and_v = bombadil_schema.PropertyViolation {
            name: "both",
            violation: bombadil_schema.ViolationAnd {
                left: left,
                right: right,
            },
        };
        assert.equal(
            markup_to_html(render_violation(and_v), t0),
            `<p><code>!(a)</code> <span class="keyword">and</span> <code>!(b)</code></p>`,
        );
        let or_v = bombadil_schema.PropertyViolation {
            name: "either",
            violation: bombadil_schema.ViolationOr {
                left: left,
                right: right,
            },
        };
        assert.equal(
            markup_to_html(render_violation(or_v), t0),
            `<p><code>!(a)</code> <span class="keyword">and</span> <code>!(b)</code></p>`,
        )
    }

    test "markup_to_html renders ViolationAlways without end time" {
        let t0 = _t_micros(0);
        let pv = bombadil_schema.PropertyViolation {
            name: "forever",
            violation: bombadil_schema.ViolationAlways {
                start: _t_micros(500_000),
                end: null,
                time: _t_micros(1_500_000),
                subformula: bombadil_schema.FormulaPure {
                    value: false,
                    pretty: "safe",
                },
                violation: bombadil_schema.ViolationFalse {
                    time: _t_micros(1_500_000),
                    condition: "safe",
                    snapshots: [],
                },
            },
        };
        let html = markup_to_html(render_violation(pv), t0);
        assert.contains(
            html,
            `as of <time>00:00.500</time>, it should always be the case that`,
        );
        assert.is_true(!html.includes("and until"))
    }

    test "markup_to_html renders prior-state snapshots in descending timestamp order" {
        let t0 = _t_micros(0);
        let t1 = _t_micros(1_000_000);
        let t2 = _t_micros(2_000_000);
        let t3 = _t_micros(3_000_000);
        let pv = bombadil_schema.PropertyViolation {
            name: "history",
            violation: bombadil_schema.ViolationFalse {
                time: t3,
                condition: "curr == prev",
                snapshots: [
                    bombadil_schema.Snapshot {
                        index: 0,
                        name: "curr",
                        value: 3,
                        time: t3,
                        excluded: false,
                    },
                    bombadil_schema.Snapshot {
                        index: 1,
                        name: "old1",
                        value: 1,
                        time: t1,
                        excluded: false,
                    },
                    bombadil_schema.Snapshot {
                        index: 2,
                        name: "old2",
                        value: 2,
                        time: t2,
                        excluded: false,
                    },
                ],
            },
        };
        let html = markup_to_html(render_violation(pv), t0);
        assert.contains(html, `at <time>00:03.000</time>`);
        assert.contains(html, `from the prior state at <time>00:02.000</time>`);
        assert.contains(html, `from the prior state at <time>00:01.000</time>`);
        let pos2 = html.index_of("00:02.000") ?? -1;
        let pos1 = html.index_of("00:01.000") ?? -1;
        assert.is_true(pos2 >= 0 && pos1 > pos2)
    }

    test "markup_to_html ignores Comma under Snapshots and promotes mixed layout to block" {
        let t0 = _t_micros(0);
        let tree = bombadil_schema.markup.Tree.new<bombadil_schema.markup.Node>(
            bombadil_schema.markup.NodeSnapshots {},
        );
        let r = tree.root_id();
        tree.insert(
            bombadil_schema.markup.NodeSnapshotMarkup {
                name: "a",
                value: 1,
            },
            r,
        );
        tree.insert(bombadil_schema.markup.NodeComma {}, r);
        tree.insert(
            bombadil_schema.markup.NodeSnapshotMarkup {
                name: "b",
                value: [2],
            },
            r,
        );
        let html = markup_to_html(tree, t0);
        assert.is_true(html.starts_with(`<dl class="snapshot-values">`));
        assert.is_true(!html.includes(`snapshot-inline`))
    }

    test "render_json handles deeply nested object and array structures iteratively" {
        let nested: baml.json.json = { "lvl1": [{ "lvl2": [1, { "lvl3": "leaf" }] }] };
        let html = render_json(nested);
        assert.contains(html, `<dt>lvl1</dt>`);
        assert.contains(html, `<dt>lvl2</dt>`);
        assert.contains(html, `<dt>lvl3</dt>`);
        assert.contains(html, `<span class="json-string">leaf</span>`)
    }
}
