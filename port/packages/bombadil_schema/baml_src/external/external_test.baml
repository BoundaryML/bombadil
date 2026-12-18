// Tests for root.external (port of Rust hegel test in external.rs).

function _u64_gen() -> hegel_test.Generator<bigint> throws baml.errors.InvalidArgument {
    hegel_test
        .integers(int.min_value(), int.max_value())
        .map((raw: int) -> bigint {
            if (raw < 0) {
                raw + 0n + 18_446_744_073_709_551_616n
            } else {
                raw + 0n
            }
        })
}

test "external_trace_entry_round_trips" {
    let u64_gen = _u64_gen();
    let i64_gen = hegel_test.integers(int.min_value(), int.max_value());
    let action_pair_gen = hegel_test.tuples2(
        u64_gen.map((v: bigint) -> root.schema.ActionKey {
            root.schema.ActionKey.new(v)
        }),
        hegel_test.floats(0.0, 1.0),
    );
    let actions_available_gen = hegel_test.optional(hegel_test.lists(action_pair_gen, 0, 8));
    let action_gen = hegel_test.optional(hegel_test.text(min_len = 0, max_len = 16));
    let not_applied_gen = hegel_test.optional(hegel_test.text(min_len = 0, max_len = 32));
    let action_taken_gen = hegel_test.optional(u64_gen.map((v: bigint) -> root.schema.ActionKey {
        root.schema.ActionKey.new(v)
    }));
    let bool_gen = hegel_test.booleans();

    hegel_test.hegel((tc) -> {
        let timestamp = root.schema.Time.from_micros(tc.draw_silent(u64_gen));
        let action: baml.json.json = tc.draw_silent(action_gen);
        let count = tc.draw_silent(i64_gen);
        let state: baml.json.json = { "count": count };
        let settled: bool? = if (tc.draw_silent(bool_gen)) {
            false
        } else {
            null
        };
        let not_applied = tc.draw_silent(not_applied_gen);
        let actions_available = tc.draw_silent(actions_available_gen);
        let action_taken = tc.draw_silent(action_taken_gen);

        let entry = ExternalTraceEntry {
            entry: root.schema.TraceEntry<baml.json.json, baml.json.json> {
                timestamp: timestamp,
                action: action,
                state: state,
                snapshots: [],
                violations: [],
            },
            settled: settled,
            not_applied: not_applied,
            actions_available: actions_available,
            action_taken: action_taken,
        };

        let written = baml.json.from(entry);
        let parsed = baml.json.to<ExternalTraceEntry>(written);
        assert.equal(parsed, entry);

        let written_obj = root._json_expect_object(written);
        assert.equal(written_obj.has("entry"), false);
        assert.equal(written_obj.has("timestamp"), true);
        assert.equal(written_obj.has("action"), true);
        assert.equal(written_obj.has("state"), true);
        assert.equal(written_obj.has("snapshots"), true);
        assert.equal(written_obj.has("violations"), true);

        let optional_fields: (string, bool)[] = [
            ("settled", entry.settled != null),
            ("not_applied", entry.not_applied != null),
            ("actions_available", entry.actions_available != null),
            ("action_taken", entry.action_taken != null),
        ];
        for (let pair in optional_fields) {
            assert.equal(written_obj.has(pair.0), pair.1);
        }
    })
}

test "external_trace_entry golden rust serde wire compatibility" {
    let rust_json = `
        {
            "timestamp": 1700000000123456,
            "action": {"tap": "submit"},
            "state": {"count": 42, "items": ["a", "b"]},
            "snapshots": [
                {"index": 0, "name": "count", "value": 42, "time": 1700000000123456}
            ],
            "violations": [],
            "settled": false,
            "not_applied": "button disabled",
            "actions_available": [["00000000000000a1", 0.75], ["ffffffffffffffff", 0.25]],
            "action_taken": "00000000000000a1"
        }
    `;
    let decoded = baml.json.decode<ExternalTraceEntry>(rust_json);
    assert.equal(decoded.entry.timestamp.as_micros(), 1_700_000_000_123_456n);
    assert.equal(decoded.settled, false);
    assert.equal(decoded.not_applied, "button disabled");
    assert.equal(decoded.action_taken, root.schema.ActionKey.new(0xa1));
    assert.equal(baml.json.from(decoded), baml.json.parse(rust_json));

    let minimal_json = `{"timestamp":0,"action":null,"state":null,"snapshots":[],"violations":[]}`;
    let minimal = baml.json.decode<ExternalTraceEntry>(minimal_json);
    assert.equal(minimal.entry.action, null);
    assert.equal(minimal.entry.state, null);
    assert.equal(minimal.settled, null);
    assert.equal(minimal.not_applied, null);
    assert.equal(minimal.actions_available, null);
    assert.equal(minimal.action_taken, null);
    assert.equal(baml.json.from(minimal), baml.json.parse(minimal_json));

    let missing_state = baml.json.decode<ExternalTraceEntry>(
        `{"timestamp":0,"action":null,"snapshots":[],"violations":[]}`,
    ) catch (e) {
        baml.json.DecodeError => null,
    };
    assert.equal(missing_state, null)
}
