// Tests for root.browser (including ports of all Rust hegel tests in browser.rs).

const _TEST_TAGS: string[] = ["a", "button", "input", "textarea", "select", "div"];
const _TEST_HREFS: string[] = ["/", "/a", "https://example.com/"];
const _TEST_INPUT_TYPES: string[] = ["button", "submit", "number"];

function _rand_index(rng: baml.random.Xoshiro256PlusPlus, upper: int) -> int {
    int.random(0, upper, rng = rng) catch (e) {
        baml.errors.InvalidArgument => 0,
    }
}

function _rand_string(
    rng: baml.random.Xoshiro256PlusPlus,
    alphabet: string[],
    min_len: int,
    max_len: int,
) -> string {
    let len = min_len + _rand_index(rng, max_len - min_len + 1);
    let parts: string[] = [];
    let i = 0;
    while (i < len) {
        parts.push(alphabet[_rand_index(rng, alphabet.length())]);
        i += 1;
    }
    parts.join("")
}

function _rand_opt_string(
    rng: baml.random.Xoshiro256PlusPlus,
    alphabet: string[],
    min_len: int,
    max_len: int,
) -> string? {
    if (_rand_index(rng, 3) == 0) {
        let s = _rand_string(rng, alphabet, min_len, max_len);
        if (s.trim().is_empty()) {
            null
        } else {
            s
        }
    } else {
        null
    }
}

function _rand_opt_choice(rng: baml.random.Xoshiro256PlusPlus, choices: string[]) -> string? {
    if (_rand_index(rng, 3) == 0) {
        choices[_rand_index(rng, choices.length())]
    } else {
        null
    }
}

function _gen_fingerprint(rng: baml.random.Xoshiro256PlusPlus) -> Fingerprint {
    if (_rand_index(rng, 4) == 0) {
        let seg_count = 1 + _rand_index(rng, 3);
        let segs: string[] = [];
        let i = 0;
        while (i < seg_count) {
            let t = _rand_string(rng, ["a", "b"], 1, 2);
            let idx = _rand_index(rng, 6);
            segs.push(`${t}[${idx}]`);
            i += 1;
        }
        return Fingerprint {
            tag: _TEST_TAGS[_rand_index(rng, _TEST_TAGS.length())],
            structural_path: segs.join(" > "),
        };
    }

    let fp = Fingerprint {
        test_id: _rand_opt_string(rng, ["a", "b", "-"], 1, 3),
        id: _rand_opt_string(rng, ["a", "b", "-"], 1, 3),
        role: _rand_opt_string(rng, ["a", "b"], 1, 3),
        accessible_name: _rand_opt_string(rng, ["a", "b", "-"], 1, 3),
        tag: _TEST_TAGS[_rand_index(rng, _TEST_TAGS.length())],
        href: _rand_opt_choice(rng, _TEST_HREFS),
        name_attr: _rand_opt_string(rng, ["a", "b", "-"], 1, 3),
        placeholder: _rand_opt_string(rng, ["a", "b", " "], 1, 3),
        input_type: _rand_opt_choice(rng, _TEST_INPUT_TYPES),
        text_content: _rand_opt_string(rng, ["a", "b", " "], 1, 3),
        structural_path: null,
    };
    let ok = true;
    fp.validate() catch (e) {
        FingerprintValidationError => {
            ok = false;
        },
    };
    if (ok) {
        fp
    } else {
        Fingerprint {
            tag: fp.tag,
            text_content: "a",
        }
    }
}

function _base_state_summary_json() -> map<string, baml.json.json> {
    {
        "url": "http://localhost/",
        "screenshot": "jpeg",
        "resources": {
            "js_heap_used": 0,
            "js_heap_total": 0,
            "dom_nodes": 0,
            "documents": 0,
            "js_event_listeners": 0,
            "layout_objects": 0,
            "timestamp": 0.0,
            "thread_time": 0.0,
            "task_duration": 0.0,
            "script_duration": 0.0,
        },
    }
}

test "fingerprint validate accepts valid and rejects invalid combinations" {
    let valid_id = Fingerprint {
        tag: "button",
        id: "submit",
    };
    valid_id.validate();

    let valid_path = Fingerprint {
        tag: "div",
        structural_path: "body[0] > div[1]",
    };
    valid_path.validate();

    let blank_tag = Fingerprint {
        tag: "   ",
        id: "x",
    };
    let msg1 = blank_tag.validate() catch (e) {
        FingerprintValidationError => e.message,
    };
    assert.equal(msg1, "tag is blank");

    let blank_opt = Fingerprint {
        tag: "div",
        test_id: "  ",
    };
    let msg2 = blank_opt.validate() catch (e) {
        FingerprintValidationError => e.message,
    };
    assert.equal(msg2, "test_id is set but is blank");

    let both = Fingerprint {
        tag: "div",
        id: "x",
        structural_path: "div[0]",
    };
    let msg3 = both.validate() catch (e) {
        FingerprintValidationError => e.message,
    };
    assert.equal(
        msg3,
        "structural_path is set together with other identifiers",
    );

    let neither = Fingerprint { tag: "div" };
    let msg4 = neither.validate() catch (e) {
        FingerprintValidationError => e.message,
    };
    assert.equal(
        msg4,
        "neither structural_path nor any other identifier is set",
    )
}

test "fingerprint matches rules and precedence" {
    // test_id takes precedence over id
    let a1 = Fingerprint {
        tag: "button",
        test_id: "tid-1",
        id: "id-a",
    };
    let a2 = Fingerprint {
        tag: "div",
        test_id: "tid-1",
        id: "id-b",
    };
    let a3 = Fingerprint {
        tag: "button",
        test_id: "tid-2",
        id: "id-a",
    };
    assert.equal(a1.matches(a2), true);
    assert.equal(a1.matches(a3), false);

    // (role, accessible_name): same role + different name returns false even if same tag
    let r1 = Fingerprint {
        tag: "button",
        role: "button",
        accessible_name: "Save",
    };
    let r2 = Fingerprint {
        tag: "button",
        role: "button",
        accessible_name: "Cancel",
    };
    let r3 = Fingerprint {
        tag: "div",
        role: "button",
        accessible_name: "Save",
    };
    assert.equal(r1.matches(r2), false);
    assert.equal(r1.matches(r3), true);

    // anchor href matching with and without accessible_name
    let link1 = Fingerprint {
        tag: "a",
        href: "/home",
        accessible_name: "Home",
    };
    let link2 = Fingerprint {
        tag: "a",
        href: "/home",
        accessible_name: "Start",
    };
    let link3 = Fingerprint {
        tag: "a",
        href: "/home",
    };
    assert.equal(link1.matches(link2), false);
    assert.equal(link1.matches(link3), true);

    // button matching by input_type + text_content
    let b1 = Fingerprint {
        tag: "button",
        input_type: "submit",
        text_content: "Go",
    };
    let b2 = Fingerprint {
        tag: "button",
        input_type: "submit",
        text_content: "Go",
        name_attr: "btn",
    };
    assert.equal(b1.matches(b2), true);

    // input matching by name_attr/placeholder requires matching input_type
    let i1 = Fingerprint {
        tag: "input",
        name_attr: "email",
        input_type: "text",
    };
    let i2 = Fingerprint {
        tag: "input",
        name_attr: "email",
        input_type: "email",
    };
    let i3 = Fingerprint {
        tag: "input",
        name_attr: "email",
        input_type: "text",
        placeholder: "you@example.com",
    };
    assert.equal(i1.matches(i2), false);
    assert.equal(i1.matches(i3), true)
}

test "test_fingerprint_match_identity" {
    let rng = baml.random.Xoshiro256PlusPlus.new();
    let i = 0;
    while (i < 100) {
        let fp = _gen_fingerprint(rng);
        assert.is_true(fp.matches(fp));
        i += 1;
    }
}

test "test_fingerprint_match_commutative" {
    let rng = baml.random.Xoshiro256PlusPlus.new();
    let i = 0;
    while (i < 100) {
        let left = _gen_fingerprint(rng);
        let right = _gen_fingerprint(rng);
        assert.equal(left.matches(right), right.matches(left));
        i += 1;
    }
}

test "fingerprint json omits null fields and orders consistently" {
    let fp = Fingerprint {
        tag: "a",
        href: "/docs",
    };
    assert.equal(
        baml.json.from(fp),
        baml.json.parse(`{"tag":"a","href":"/docs"}`),
    );
    assert.equal(
        baml.json.decode<Fingerprint>(`{"tag":"a","href":"/docs"}`),
        fp,
    );

    let fp2 = Fingerprint {
        tag: "b",
        href: "/docs",
    };
    assert.is_true(fp < fp2)
}

test "state_summary_branches_are_optional" {
    let cases: int[]?[] = [null, [], [0, 1, 42, 4_294_967_295]];
    for (let branches in cases) {
        let written = _base_state_summary_json();
        if let bs: int[] = branches {
            written.set("branches", baml.json.from(bs));
        }
        let summary = baml.json.to<BrowserStateSummary>(written);
        assert.equal(summary.branches, branches);
        let rewritten = root._json_expect_object(baml.json.from(summary));
        assert.equal(rewritten.get("branches"), written.get("branches"));
    }
}

test "state_summary_step_model_is_optional" {
    let k1 = root.schema.ActionKey.new(0x123456789abcdef0n);
    let k2 = root.schema.ActionKey.new(root._U64_MAX);
    let action_cases: (root.schema.ActionKey, float)[]?[] = [null, [], [(k1, 0.25), (k2, 0.75)]];
    let taken_cases: root.schema.ActionKey?[] = [null, k1];

    for (let actions in action_cases) {
        for (let taken in taken_cases) {
            let written = _base_state_summary_json();
            if let acts: (root.schema.ActionKey, float)[] = actions {
                written.set("actions_available", baml.json.from(acts));
            }
            if let tk: root.schema.ActionKey = taken {
                written.set("action_taken", baml.json.from(tk));
            }
            let summary = baml.json.to<BrowserStateSummary>(written);
            assert.equal(summary.actions_available, actions);
            assert.equal(summary.action_taken, taken);
            let rewritten = root._json_expect_object(baml.json.from(summary));
            assert.equal(
                rewritten.get("actions_available"),
                written.get("actions_available"),
            );
            assert.equal(rewritten.get("action_taken"), written.get("action_taken"));
        }
    }
}

test "browser_action all 16 variants serde json wire format" {
    let fp = Fingerprint {
        tag: "button",
        id: "ok",
    };
    let p1 = root.schema.Point { x: 10.0, y: 20.0 };
    let p2 = root.schema.Point { x: 30.5, y: 40.5 };

    let all: BrowserAction[] = [
        BrowserActionBack {},
        BrowserActionForward {},
        BrowserActionClick {
            fingerprint: fp,
            point: p1,
        },
        BrowserActionDoubleClick {
            fingerprint: fp,
            point: p1,
            delay_millis: 50,
        },
        BrowserActionDoubleClick {
            fingerprint: fp,
            point: p1,
            delay_millis: null,
        },
        BrowserActionHover {
            fingerprint: fp,
            point: p1,
        },
        BrowserActionTypeText {
            text: "hello",
            delay_millis: null,
        },
        BrowserActionTypeText {
            text: "world",
            delay_millis: 10,
        },
        BrowserActionPressKey { code: 13 },
        BrowserActionScroll {
            origin: p1,
            delta: p2,
        },
        BrowserActionScrollUp {
            origin: p1,
            distance: 120.0,
        },
        BrowserActionScrollDown {
            origin: p1,
            distance: 240.0,
        },
        BrowserActionReload {},
        BrowserActionWait {},
        BrowserActionSetFileInputFiles {
            selector: "#upload",
            files: ["a.png", "b.pdf"],
        },
        BrowserActionMouseDrag {
            from: p1,
            to: p2,
            steps: 5,
            delay_millis: 20,
        },
        BrowserActionSetViewport {
            width: 1280,
            height: 720,
        },
        BrowserActionCustom {
            name: "login",
            arguments: ["alice", 42, { "admin": true }],
        },
    ];

    assert.equal(baml.json.stringify(BrowserActionBack {}), `"Back"`);
    assert.equal(baml.json.stringify(BrowserActionForward {}), `"Forward"`);
    assert.equal(baml.json.stringify(BrowserActionReload {}), `"Reload"`);
    assert.equal(baml.json.stringify(BrowserActionWait {}), `"Wait"`);
    assert.equal(
        baml.json.stringify(BrowserActionPressKey { code: 13 }),
        `{"PressKey":{"code":13}}`,
    );

    for (let action in all) {
        let encoded = baml.json.stringify(action);
        assert.equal(baml.json.decode<BrowserAction>(encoded), action);
    }
}

test "browser_trace_entry full json roundtrip" {
    let entry: BrowserTraceEntry = root.schema.TraceEntry<BrowserAction, BrowserStateSummary> {
        timestamp: root.schema.Time.from_micros(1_700_000_000_000_000),
        action: BrowserActionReload {},
        state: baml.json.to<BrowserStateSummary>(_base_state_summary_json()),
        snapshots: [],
        violations: [],
    };
    let s = baml.json.stringify(entry);
    assert.equal(baml.json.decode<BrowserTraceEntry>(s), entry)
}

test "browser_trace_entry golden rust serde wire compatibility" {
    let rust_json = `
        {
                "timestamp": 1700000000123456,
                "action": {
                    "Click": {
                        "fingerprint": {"test_id": "submit-btn", "tag": "button"},
                        "point": {"x": 42.5, "y": 18.0}
                    }
                },
                "state": {
                    "url": "https://example.com/checkout",
                    "screenshot": "jpeg",
                    "resources": {
                        "js_heap_used": 1024,
                        "js_heap_total": 4096,
                        "dom_nodes": 55,
                        "documents": 1,
                        "js_event_listeners": 8,
                        "layout_objects": 32,
                        "timestamp": 12.5,
                        "thread_time": 0.25,
                        "task_duration": 0.5,
                        "script_duration": 0.125
                    },
                    "actions_available": [["00000000000000a1", 0.6], ["ffffffffffffffff", 0.4]],
                    "action_taken": "00000000000000a1",
                    "branches": [1, 4, 9]
                },
                "snapshots": [
                    {"index": 0, "name": "total", "value": 99, "time": 1700000000123456},
                    {"index": 1, "name": null, "value": "ignored", "time": 1700000000123456, "excluded": true}
                ],
                "violations": [
                    {
                        "name": "positive_total",
                        "violation": {
                            "Always": {
                                "violation": {
                                    "False": {
                                        "time": 1700000000123456,
                                        "condition": "total > 0",
                                        "snapshots": []
                                    }
                                },
                                "subformula": {
                                    "Always": [
                                        {"Thunk": {"function": "() => total > 0", "negated": false}},
                                        {"secs": 5, "nanos": 0}
                                    ]
                                },
                                "start": 1700000000000000,
                                "end": null,
                                "time": 1700000000123456
                            }
                        }
                    }
                ]
            }
    `;
    let decoded = baml.json.decode<BrowserTraceEntry>(rust_json);
    assert.equal(decoded.timestamp.as_micros(), 1_700_000_000_123_456n);
    assert.equal(decoded.snapshots[0].excluded, false);
    assert.equal(decoded.snapshots[1].excluded, true);
    assert.equal(decoded.state.branches, [1, 4, 9]);
    assert.equal(decoded.violations.length(), 1);
    let reencoded = baml.json.from(decoded);
    assert.equal(reencoded, baml.json.parse(rust_json))
}

test "fingerprint matches panics on invalid fingerprint" {
    let invalid = Fingerprint { tag: "div" };
    let valid = Fingerprint {
        tag: "div",
        id: "ok",
    };
    let panicked = false;
    invalid.matches(valid) catch (p) {
        baml.panics.Panic => {
            panicked = true;
            false
        },
    };
    assert.is_true(panicked)
}
