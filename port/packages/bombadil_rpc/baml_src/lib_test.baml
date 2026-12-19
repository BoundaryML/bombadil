// Unit tests for `lib.baml` (`ExternalStrategy`, `ExternalTestMode`, `ExitReason`).
// Port of `lib/bombadil-rpc/src/lib.rs` `mod tests`.

testset "lib" {
    // The recorded key wins over an earlier template that also accepts
    // the action.
    test "reproduced_action_keeps_its_recorded_template" {
        let text = ExternalActionTemplate.string_gen(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 100),
            ),
        );
        let email = ExternalActionTemplate.string_gen(
            bombadil.specification.generators.StringGenerator.email(),
        );
        let picked = bombadil.model.Picked {
            action: ExternalAction.new("tom@example.com"),
            template: bombadil.model.action_key<ExternalAction, ExternalActionTemplate>(email),
        };
        let tree = bombadil.tree.Tree.branch([
            (1, bombadil.tree.Tree.leaf(text)),
            (1, bombadil.tree.Tree.leaf(email)),
        ]);
        let recorded = bombadil.model.Recorded {
            action: picked.action,
            template: picked.template,
        };
        let strategy = ExternalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
            mode: ExternalTestModeReproduce {
                actions: [recorded],
            },
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            quiet: true,
        };
        assert.equal(strategy.pick_action(tree.leaves()), picked)
    }

    test "strategy_stop_callbacks_require_evaluated_state_for_time_limit_and_interrupt" {
        let strategy = ExternalStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(1)),
            mode: ExternalTestModeRandomWalk {},
            test_start: null,
            violations_count: 0,
            exit_on_violation: false,
            deadline: null,
            quiet: true,
        };
        let tl_err = {
            strategy.on_time_limit();
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(tl_err, "time limit reached before evaluating any state");

        let int_err = {
            strategy.on_interrupted();
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(int_err, "interrupted before evaluating any state");

        assert.equal(strategy.on_stalled(), ExitReason.Stalled);

        strategy.test_start = bombadil_schema.Time.epoch();
        assert.equal(strategy.on_time_limit(), ExitReason.TimeLimit);
        assert.equal(strategy.on_interrupted(), ExitReason.Interrupted)
    }
}
