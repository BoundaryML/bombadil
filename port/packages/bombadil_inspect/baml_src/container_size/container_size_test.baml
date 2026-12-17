testset "container_size" {
    test "Size.is_positive checks both dimensions" {
        assert.is_true(Size.new(100.0, 50.0).is_positive());
        assert.is_true(!Size.new(0.0, 50.0).is_positive());
        assert.is_true(!Size.new(100.0, -1.0).is_positive())
    }

    test "ContainerSize tracks resize and reset transitions" {
        let cs = ContainerSize.empty();
        assert.equal(cs.size, null);
        cs.on_resize(640.0, 480.0);
        assert.equal(cs.size, Size.new(640.0, 480.0));
        cs.reset();
        assert.equal(cs.size, null)
    }

    test "ContainerSize.of starts initialized" {
        let cs = ContainerSize.of(320.0, 240.0);
        assert.equal(cs.size, Size.new(320.0, 240.0))
    }

    test "ViewportMetrics updates every named container independently" {
        let m = ViewportMetrics.default()
            .with_container("timeline", Size.new(800.0, 200.0))
            .with_container("screenshot-before", Size.new(400.0, 300.0))
            .with_container("screenshot-after", Size.new(410.0, 310.0))
            .with_container("details-before", Size.new(350.0, 120.0))
            .with_container("details-after", Size.new(360.0, 130.0))
            .with_container("unknown-pane", Size.new(1.0, 1.0));
        assert.equal(m.timeline, Size.new(800.0, 200.0));
        assert.equal(m.screenshot_before, Size.new(400.0, 300.0));
        assert.equal(m.screenshot_after, Size.new(410.0, 310.0));
        assert.equal(m.details_before, Size.new(350.0, 120.0));
        assert.equal(m.details_after, Size.new(360.0, 130.0))
    }

    test "ViewportMetrics tracks natural screenshot sizes" {
        let m = ViewportMetrics.default()
            .with_natural_size("before", Size.new(1280.0, 720.0))
            .with_natural_size("after", Size.new(1024.0, 768.0));
        assert.equal(m.screenshot_before_natural, Size.new(1280.0, 720.0));
        assert.equal(m.screenshot_after_natural, Size.new(1024.0, 768.0))
    }

    test "ViewportMetrics with_action_item does not mutate original map" {
        let m0 = ViewportMetrics.default();
        let m1 = m0.with_action_item(2, Size.new(260.0, 48.0));
        assert.equal(m0.action_item(2), null);
        assert.equal(m1.action_item(2), Size.new(260.0, 48.0));
        assert.equal(m1.action_item(3), null)
    }
}
