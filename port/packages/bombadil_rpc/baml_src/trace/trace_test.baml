// Unit tests for `trace.baml`.

testset "trace" {
    test "check_output_rejects_protected_paths_and_output_writer_numbers_runs" {
        let dir = baml.fs.make_temp_dir("bombadil-rpc-trace-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let spec_file = baml.path.join([dir, "spec.ts"]);
        baml.fs.write(spec_file, "// spec");

        let same_err = {
            check_output(spec_file, [spec_file]);
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(same_err, "must differ from");

        // Relative / dot spelling of the same location is also rejected.
        let dot_err = {
            check_output(baml.path.join([dir, "./spec.ts"]), [spec_file]);
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(dot_err, "must differ from");

        // ExternalOutputWriter creates numbered traces and rejects colliding run paths.
        let run0_path = baml.path.join([dir, "run-0.bin"]);
        let out_writer = ExternalOutputWriter {
            root_path: baml.path.join([dir, "run.bin"]),
            overwrite: false,
            protected: [run0_path],
        };
        let blocked = {
            out_writer.trace_writer(bombadil.driver.RunId.new(0));
            false
        } catch (e) {
            bombadil.driver.DriverError => true,
        };
        assert.is_true(blocked);

        let w1 = out_writer.trace_writer(bombadil.driver.RunId.new(1));
        w1.finish();
        assert.is_true(baml.fs.exists(baml.path.join([dir, "run-1.bin"])))
    }

    test "load_trace_actions_preserves_null_actions_and_pending_null_error" {
        let dir = baml.fs.make_temp_dir("bombadil-rpc-null-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let path = baml.path.join([dir, "trace.bin"]);
        let null_tmpl = root.action.ExternalActionTemplate.literal(null);
        let null_key = bombadil.model
            .action_key<root.action.ExternalAction, root.action.ExternalActionTemplate>(null_tmpl);
        let leaves = bombadil.tree.Tree.leaf(null_tmpl).leaves();
        let picked_null = bombadil.model.Picked {
            action: root.action.ExternalAction.new(null),
            template: null_key,
        };

        let make_state = (n: int) -> root.driver.ExternalState {
            root.driver.ExternalState {
                timestamp: baml.time.Instant.from_timestamp_microseconds(n * 1000n),
                value: { "n": n },
                screenshot_png: null,
                settled: true,
                not_applied: null,
            }
        };

        let writer = ExternalTraceWriter.initialize(path, false);
        // State 0: initial state (no action).
        writer.write(make_state(0), [], [], leaves, null);
        // State 1: followed concrete JSON `null` action.
        writer.write(make_state(1), [], [], leaves, picked_null);
        // Trailing error with pending concrete JSON `null` action.
        writer.write_error(bombadil.model.StepErrorStalled {}, picked_null);
        writer.finish();

        let loaded = load_trace_actions(path);
        assert.equal(loaded.actions.length(), 2);
        assert.equal(
            loaded.actions[0].action,
            root.action.ExternalAction.new(null),
        );
        assert.equal(loaded.actions[0].template, null_key);
        assert.equal(
            loaded.actions[1].action,
            root.action.ExternalAction.new(null),
        );
        assert.equal(loaded.actions[1].template, null_key)
    }
}
