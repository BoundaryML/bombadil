function expect_error(op: () -> void throws AntithesisError) -> string {
    let message = "";
    op() catch (e) {
        AntithesisError => {
            message = e.to_string();
        },
    };
    message
}

test "libvoidstar fallback no-ops cleanly outside Antithesis" {
    let loaded = is_libvoidstar_loaded();
    let offset = init_coverage_module(65536, "bombadil.tsv");
    assert.is_true(offset >= 0);
    if (!loaded) {
        assert.equal(offset, 0);
        assert.equal(fuzz_getchar(), 0);
    }

    notify_coverage(offset);
    notify_coverage(offset + 42);
    mark_state_boundary();
    fuzz_json_data(`{"kind":"probe","ok":true}`);

    let expected_env = is_in_guest() || loaded;
    assert.equal(is_antithesis_environment(), expected_env)
}

test "coverage and json helpers validate inputs and format AntithesisError" {
    let neg_count = expect_error(() -> {
        let _ = init_coverage_module(-1, "bombadil.tsv");
    });
    assert.contains(neg_count, "edge_count");

    let nul_name = baml.Uint8Array.from_array([97, 0, 98]).to_string();
    let nul_err = expect_error(() -> {
        let _ = init_coverage_module(16, nul_name);
    });
    assert.contains(nul_err, "NUL");

    let neg_edge = expect_error(() -> {
        notify_coverage(-5);
    });
    assert.contains(neg_edge, "edge_index");

    let bad_json = expect_error(() -> {
        fuzz_json_data("{not valid json");
    });
    assert.is_true(bad_json.length() > 0);

    let err = AntithesisError { message: "boom" };
    assert.equal(`${err}`, "boom")
}

test "sdk init and lifecycle events succeed with default and custom details" {
    antithesis_init();
    antithesis_init();

    setup_complete();
    setup_complete(details_json = `{"nodes":3,"ready":true}`);

    send_event("worker_started");
    send_event("step_completed", details_json = `{"step":1,"ok":true}`);
    send_event("   ", details_json = `{}`);

    let bad_setup = expect_error(() -> {
        setup_complete(details_json = "not-json");
    });
    assert.is_true(bad_setup.length() > 0);

    let bad_event = expect_error(() -> {
        send_event("bad", details_json = "[1,");
    });
    assert.is_true(bad_event.length() > 0)
}

test "raw and convenience assertions cover all AssertType variants" {
    assert_raw(RawAssertion {
        condition: false,
        message: "property_catalog_entry",
        details_json: `{}`,
        class_name: "",
        function_name: "",
        file: "",
        begin_line: 0,
        begin_column: 0,
        hit: false,
        must_hit: true,
        assert_type: AssertType.Always,
        display_type: "Bombadil property",
        id: "property_catalog_entry",
    });

    assert_raw(RawAssertion {
        condition: true,
        message: "property_catalog_entry",
        details_json: `{"step":1}`,
        class_name: "bombadil::runner",
        function_name: "run_test",
        file: "runner.baml",
        begin_line: 42,
        begin_column: 4,
        hit: true,
        must_hit: true,
        assert_type: AssertType.Always,
        display_type: "Bombadil property",
        id: "property_catalog_entry",
    });

    assert_always(true, "invariant holds");
    assert_always(true, "invariant with details", details_json = `{"count":1}`);
    assert_always_or_unreachable(true, "guarded invariant");
    assert_sometimes(true, "branch taken", details_json = `{"branch":"a"}`);
    assert_reachable("checkpoint reached");
    assert_unreachable("impossible path", details_json = `{"note":"test"}`);

    let bad_line = expect_error(() -> {
        assert_raw(RawAssertion {
            condition: true,
            message: "bad_line",
            details_json: `{}`,
            class_name: "",
            function_name: "",
            file: "",
            begin_line: -1,
            begin_column: 0,
            hit: true,
            must_hit: true,
            assert_type: AssertType.Reachability,
            display_type: "Reachable",
            id: "bad_line",
        });
    });
    assert.contains(bad_line, "begin_line");

    let bad_col = expect_error(() -> {
        assert_raw(RawAssertion {
            condition: true,
            message: "bad_col",
            details_json: `{}`,
            class_name: "",
            function_name: "",
            file: "",
            begin_line: 0,
            begin_column: -1,
            hit: true,
            must_hit: true,
            assert_type: AssertType.Reachability,
            display_type: "Reachable",
            id: "bad_col",
        });
    });
    assert.contains(bad_col, "begin_column");

    let bad_details = expect_error(() -> {
        assert_always(true, "bad_json", details_json = "{bad");
    });
    assert.is_true(bad_details.length() > 0)
}

test "random entropy and byte buffers match requested lengths" {
    let first = get_random();
    let saw_different = false;
    let i = 0;
    while (i < 32) {
        if (get_random() != first) {
            saw_different = true;
        }
        i += 1;
    }
    assert.is_true(saw_different);

    assert.equal(random_bytes(0).length(), 0);
    assert.equal(random_bytes(1).length(), 1);
    assert.equal(random_bytes(7).length(), 7);
    assert.equal(random_bytes(8).length(), 8);
    assert.equal(random_bytes(16).length(), 16);
    assert.equal(random_bytes(37).length(), 37);

    let neg_len = expect_error(() -> {
        let _ = random_bytes(-1);
    });
    assert.contains(neg_len, "length")
}

test "random_int_below and random_choice_index respect bounds" {
    assert.equal(random_int_below(1), 0);

    let i = 0;
    while (i < 50) {
        let v = random_int_below(10);
        assert.is_true(v >= 0 && v < 10);
        i += 1;
    }

    let zero_bound = expect_error(() -> {
        let _ = random_int_below(0);
    });
    assert.contains(zero_bound, "bound");

    let neg_bound = expect_error(() -> {
        let _ = random_int_below(-7);
    });
    assert.contains(neg_bound, "bound");

    assert.equal(random_choice_index(0), null);
    assert.equal(random_choice_index(-3), null);
    assert.equal(random_choice_index(1), 0);

    let j = 0;
    while (j < 50) {
        let idx = random_choice_index(5);
        assert.not_null(idx);
        if (idx != null) {
            assert.is_true(idx >= 0 && idx < 5);
        }
        j += 1;
    }
}
