// Tests for root.schema (including ports of all Rust hegel tests in schema.rs).

function _next_u64(rng: baml.random.Xoshiro256PlusPlus) -> bigint {
    let raw = rng.random_int();
    if (raw < 0) {
        raw + 0n + 18_446_744_073_709_551_616n
    } else {
        raw + 0n
    }
}

test "time constructors conversions and ordering" {
    let t0 = Time.epoch();
    assert.equal(t0.as_micros(), 0n);
    assert.equal(t0.to_system_time(), baml.time.Instant.epoch());

    let t1 = Time.from_micros(1_500_000);
    assert.equal(t1.as_micros(), 1_500_000n);
    assert.equal(Time.from_system_time(t1.to_system_time()), t1);

    let before_epoch = baml.time.Instant.from_timestamp_microseconds(-500n);
    assert.equal(Time.from_system_time(before_epoch), Time.epoch());

    assert.is_true(t0 < t1);
    assert.is_true(t1 > t0);
    assert.equal(t0.cmp(t0), baml.ops.Ordering.Equal)
}

test "time arithmetic add checked_add and duration_since" {
    let t1 = Time.from_micros(1000);
    let d = baml.time.Duration.from_microseconds(500);
    let t2 = t1 + d;
    assert.equal(t2.as_micros(), 1500n);
    assert.equal(t1.checked_add(d), t2);

    // Wrapping add and checked_add overflow at u64::MAX
    let max_t = Time.from_micros(root._U64_MAX);
    let one_us = baml.time.Duration.from_microseconds(1);
    assert.equal((max_t + one_us).as_micros(), 0n);
    assert.equal(max_t.checked_add(one_us), null);

    // duration_since positive and reversed
    assert.equal(t2.duration_since(t1), d);
    let err_dur = t1.duration_since(t2) catch (e) {
        TimeOrderError => e.duration,
    };
    assert.equal(err_dur, d)
}

test "time json roundtrip and validation" {
    let values = [
        0n,
        42n,
        1_700_000_000_000_000n,
        root._I64_MAX,
        root._U64_MAX,
    ];
    for (let v in values) {
        let t = Time.from_micros(v);
        let j = baml.json.from(t);
        let decoded = baml.json.to<Time>(j);
        assert.equal(decoded, t);
        let s = baml.json.stringify(t);
        assert.equal(s, v.to_string());
        assert.equal(baml.json.decode<Time>(s), t);
    }

    let neg_rejected = baml.json.decode<Time>("-1") catch (e) {
        baml.json.DecodeError => null,
    };
    assert.equal(neg_rejected, null);

    let str_rejected = baml.json.decode<Time>(`"123"`) catch (e) {
        baml.json.DecodeError => null,
    };
    assert.equal(str_rejected, null)
}

test "action_key_round_trips_as_16_hex_digits" {
    let rng = baml.random.Xoshiro256PlusPlus.new();
    let edge_cases = [
        0n,
        1n,
        0x0123456789abcdefn,
        root._I64_MAX,
        root._I64_MAX + 1n,
        root._U64_MAX,
    ];
    for (let v in edge_cases) {
        let key = ActionKey.new(v);
        let written = baml.json.from(key);
        assert.equal(written, key.to_string());
        assert.equal(key.to_string().length(), 16);
        assert.equal(baml.json.to<ActionKey>(written), key);
    }
    let i = 0;
    while (i < 100) {
        let key = ActionKey.new(_next_u64(rng));
        let written = baml.json.from(key);
        assert.equal(written, key.to_string());
        assert.equal(baml.json.to<ActionKey>(written), key);
        assert.equal(ActionKey.parse(key.to_string()), key);
        i += 1;
    }
    assert.equal(ActionKey.new(0xa1).to_string(), "00000000000000a1");
    assert.equal(ActionKey.new(root._U64_MAX).to_string(), "ffffffffffffffff")
}

test "action_key_of_another_length_is_rejected" {
    let sample = "0123456789abcdef0123456789abcdef";
    let len = 0;
    while (len <= 32) {
        if (len != 16) {
            let sliced = sample.slice(0, len);
            let parsed = ActionKey.parse(sliced) catch (e) {
                InvalidActionKey => null,
            };
            assert.equal(parsed, null);
        }
        len += 1;
    }
}

test "action_key_with_another_character_is_rejected" {
    let base = "0123456789abcdef";
    let bad_chars = [
        "A",
        "F",
        "g",
        "z",
        " ",
        "-",
        "/",
        ":",
        "@",
        "G",
        "_",
        "~",
        "\n",
        "é",
    ];
    for (let ch in bad_chars) {
        let pos = 0;
        while (pos < 16) {
            let candidate = `${base.slice(0, pos)}${ch}${base.slice(pos + 1, 16)}`;
            let parsed = ActionKey.parse(candidate) catch (e) {
                InvalidActionKey => null,
            };
            assert.equal(parsed, null);
            pos += 1;
        }
    }
    let non_string = baml.json.decode<ActionKey>("12345") catch (e) {
        baml.json.DecodeError => null,
    };
    assert.equal(non_string, null)
}

test "point and rect json roundtrip" {
    let p = Point { x: 12.5, y: -3.25 };
    assert.equal(baml.json.decode<Point>(baml.json.stringify(p)), p);

    let r = Rect {
        x: 1.0,
        y: 2.0,
        width: 100.5,
        height: 200.25,
    };
    assert.equal(baml.json.decode<Rect>(baml.json.stringify(r)), r)
}

test "snapshot json omits excluded when false and preserves when true" {
    let s_default = Snapshot {
        index: 0,
        name: "count",
        value: 42,
        time: Time.from_micros(1000),
        excluded: false,
    };
    let j_default = baml.json.from(s_default);
    let obj_default = root._json_expect_object(j_default);
    assert.equal(obj_default.has("excluded"), false);
    assert.equal(obj_default["name"], "count");
    assert.equal(baml.json.to<Snapshot>(j_default), s_default);

    let s_excl = Snapshot {
        index: 2,
        name: null,
        value: { "k": [1, true] },
        time: Time.from_micros(2000),
        excluded: true,
    };
    let j_excl = baml.json.from(s_excl);
    let obj_excl = root._json_expect_object(j_excl);
    assert.equal(obj_excl.has("excluded"), true);
    assert.equal(obj_excl["excluded"], true);
    assert.equal(obj_excl.has("name"), true);
    assert.equal(obj_excl["name"], null);
    assert.equal(baml.json.to<Snapshot>(j_excl), s_excl);

    let neg_idx = baml.json
        .decode<Snapshot>(`{"index":-1,"name":null,"value":null,"time":0}`) catch (e) {
            baml.json.DecodeError => null,
        };
    assert.equal(neg_idx, null)
}

test "eventually_violation serde json wire format" {
    let timed_out: EventuallyViolation = EventuallyTimedOut {
        time: Time.from_micros(555),
    };
    assert.equal(baml.json.stringify(timed_out), `{"TimedOut":555}`);
    assert.equal(
        baml.json.decode<EventuallyViolation>(`{"TimedOut":555}`),
        timed_out,
    );

    let ended: EventuallyViolation = EventuallyTestEnded {};
    assert.equal(baml.json.stringify(ended), `"TestEnded"`);
    assert.equal(baml.json.decode<EventuallyViolation>(`"TestEnded"`), ended)
}

test "formula all 8 variants serde json wire format" {
    let pure: Formula = FormulaPure {
        value: true,
        pretty: "true",
    };
    assert.equal(
        baml.json.from(pure),
        baml.json.parse(`{"Pure":{"value":true,"pretty":"true"}}`),
    );
    assert.equal(baml.json.decode<Formula>(baml.json.stringify(pure)), pure);

    let thunk: Formula = FormulaThunk {
        function_name: "() => x > 0",
        negated: true,
    };
    assert.equal(
        baml.json.from(thunk),
        baml.json.parse(`{"Thunk":{"function":"() => x > 0","negated":true}}`),
    );
    assert.equal(baml.json.decode<Formula>(baml.json.stringify(thunk)), thunk);

    let f_and: Formula = FormulaAnd {
        left: pure,
        right: thunk,
    };
    let f_or: Formula = FormulaOr {
        left: pure,
        right: thunk,
    };
    let f_imp: Formula = FormulaImplies {
        left: pure,
        right: thunk,
    };
    let f_next: Formula = FormulaNext { formula: thunk };
    let f_always_none: Formula = FormulaAlways {
        formula: thunk,
        bound: null,
    };
    let f_always_bound: Formula = FormulaAlways {
        formula: f_imp,
        bound: baml.time.Duration.from_milliseconds(1500),
    };
    let f_ev_none: Formula = FormulaEventually {
        formula: f_or,
        bound: null,
    };
    let f_ev_bound: Formula = FormulaEventually {
        formula: f_next,
        bound: baml.time.Duration.from_seconds(30),
    };

    assert.equal(
        baml.json.from(f_always_bound),
        baml.json.parse(
            `{"Always":[{"Implies":[{"Pure":{"value":true,"pretty":"true"}},{"Thunk":{"function":"() => x > 0","negated":true}}]},{"secs":1,"nanos":500000000}]}`,
        ),
    );
    assert.equal(
        baml.json.from(f_always_none),
        baml.json.parse(
            `{"Always":[{"Thunk":{"function":"() => x > 0","negated":true}},null]}`,
        ),
    );

    let all: Formula[] = [
        pure,
        thunk,
        f_and,
        f_or,
        f_imp,
        f_next,
        f_always_none,
        f_always_bound,
        f_ev_none,
        f_ev_bound,
    ];
    for (let f in all) {
        assert.equal(baml.json.decode<Formula>(baml.json.stringify(f)), f);
    }
}

test "violation and property_violation all 6 variants serde json wire format" {
    let t1 = Time.from_micros(100);
    let t2 = Time.from_micros(200);
    let snap = Snapshot {
        index: 0,
        name: "x",
        value: 0,
        time: t1,
        excluded: false,
    };
    let f: Formula = FormulaThunk {
        function_name: "check",
        negated: false,
    };

    let v_false: Violation = ViolationFalse {
        time: t1,
        condition: "x > 0",
        snapshots: [snap],
    };
    let v_ev: Violation = ViolationEventually {
        subformula: f,
        reason: EventuallyTimedOut { time: t2 },
    };
    let v_always_open: Violation = ViolationAlways {
        violation: v_false,
        subformula: f,
        start: t1,
        end: null,
        time: t2,
    };
    let v_always_closed: Violation = ViolationAlways {
        violation: v_ev,
        subformula: f,
        start: t1,
        end: t2,
        time: t2,
    };
    let v_and: Violation = ViolationAnd {
        left: v_false,
        right: v_ev,
    };
    let v_or: Violation = ViolationOr {
        left: v_false,
        right: v_ev,
    };
    let v_implies: Violation = ViolationImplies {
        left: f,
        right: v_false,
        antecedent_snapshots: [snap],
    };

    let all: Violation[] = [
        v_false,
        v_ev,
        v_always_open,
        v_always_closed,
        v_and,
        v_or,
        v_implies,
    ];
    for (let v in all) {
        let pv = PropertyViolation {
            name: "prop",
            violation: v,
        };
        assert.equal(
            baml.json.decode<PropertyViolation>(baml.json.stringify(pv)),
            pv,
        );
    }

    // Verify exact wire tag for ViolationFalse
    let parsed_false = root._json_expect_object(baml.json.from(v_false));
    assert.equal(parsed_false.has("False"), true)
}

test "trace_entry generic roundtrip and root re-exports" {
    let entry = TraceEntry<string, int> {
        timestamp: Time.from_micros(999),
        action: null,
        state: 7,
        snapshots: [],
        violations: [],
    };
    let raw = baml.json.stringify(entry);
    assert.equal(baml.json.decode<TraceEntry<string, int>>(raw), entry);

    let p: root.Point = root.schema.Point { x: 1.0, y: 2.0 };
    assert.equal(p.x, 1.0)
}
