testset "list_autoscroll" {
    test "is_fully_visible returns true inside and on exact boundaries" {
        let container = RectBounds.new(100.0, 500.0);
        assert.is_true(is_fully_visible(container, RectBounds.new(150.0, 200.0)));
        assert.is_true(is_fully_visible(container, RectBounds.new(100.0, 500.0)))
    }

    test "is_fully_visible returns false when clipped top or bottom" {
        let container = RectBounds.new(100.0, 500.0);
        assert.is_true(!is_fully_visible(container, RectBounds.new(90.0, 150.0)));
        assert.is_true(!is_fully_visible(container, RectBounds.new(460.0, 520.0)));
        assert.is_true(!is_fully_visible(container, RectBounds.new(80.0, 520.0)))
    }

    test "compute_autoscroll_top returns null when item is already visible" {
        let container = RectBounds.new(100.0, 500.0);
        let item = RectBounds.new(200.0, 240.0);
        assert.equal(compute_autoscroll_top(container, item, 120.0), null)
    }

    test "compute_autoscroll_top centers item below viewport" {
        // Container center = 100 + 400/2 = 300; item center = 560 + 40/2 = 580; offset = +280.
        let container = RectBounds.new(100.0, 500.0);
        let item = RectBounds.new(560.0, 600.0);
        let target = compute_autoscroll_top(container, item, 50.0);
        assert.equal(target, 330.0)
    }

    test "compute_autoscroll_top centers item above viewport" {
        // Container center = 300; item center = 20 + 40/2 = 40; offset = -260.
        let container = RectBounds.new(100.0, 500.0);
        let item = RectBounds.new(20.0, 60.0);
        let target = compute_autoscroll_top(container, item, 400.0);
        assert.equal(target, 140.0)
    }

    test "ListAutoscroll only marks pending when selection changes" {
        let s0 = ListAutoscroll.new();
        assert.equal(s0.pending_index, null);

        let s1 = s0.on_select(1);
        assert.equal(s1.last_selected_index, 1);
        assert.equal(s1.pending_index, 1);

        let s2 = s1.clear_pending();
        assert.equal(s2.last_selected_index, 1);
        assert.equal(s2.pending_index, null);

        // Selecting same index again does not re-trigger scroll.
        let s3 = s2.on_select(1);
        assert.equal(s3.pending_index, null);

        // Selecting a different index schedules autoscroll.
        let s4 = s3.on_select(4);
        assert.equal(s4.last_selected_index, 4);
        assert.equal(s4.pending_index, 4)
    }
}
