// File-backed browser trace writer implementing `bombadil.driver.TraceWriter`
// and `bombadil.driver.OutputWriter`.
// Port of `lib/bombadil-browser/src/trace/writer.rs`.

/// Creates a numbered `FileTraceWriter` for each fuzz run under `root_path`.
class FileOutputWriter {
    root_path: string,
    overwrite: bool,

    implements bombadil.driver.OutputWriter<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    > {
        type Writer = FileTraceWriter;

        function trace_writer(self, run_id: bombadil.driver.RunId) -> FileTraceWriter
            throws bombadil.driver.DriverError
        {
            let run_path = bombadil_trace.numbered_trace_path(self.root_path, run_id.value);
            FileTraceWriter.initialize(run_path, self.overwrite)
        }
    }
}

/// Writes a browser trace file: each state's metadata is a `BrowserTraceEntry`,
/// with the screenshot's format in its `screenshot` field and the screenshot
/// bytes themselves as the state's payload.
class FileTraceWriter {
    trace: bombadil_trace.TraceFileWriter<bombadil_schema.browser.BrowserTraceEntry>,

    /// Creates the trace file at `run_path`, refusing an existing trace unless
    /// `overwrite` is set. Other files are left alone.
    function initialize(run_path: string, overwrite: bool) -> FileTraceWriter
        throws bombadil.driver.DriverError
    {
        let trace = bombadil_trace.writer.TraceFileWriter.create<
            bombadil_schema.browser.BrowserTraceEntry,
        >(run_path, bombadil_trace.TraceDriverBrowser {}, overwrite) catch (e) {
            bombadil_trace.TraceError => throw bombadil.driver.DriverError.new(e.to_string()),
        };
        FileTraceWriter { trace: trace }
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.trace.close();
        }
    }

    implements bombadil.driver.TraceWriter<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    > {
        function write(
            self,
            state: root.browser.state.BrowserState,
            snapshots: bombadil_schema.Snapshot[],
            violations: PropertyViolation[],
            actions_available: bombadil.tree.Leaves<root.browser.actions.BrowserActionTemplate>,
            action_previous: bombadil.model.Picked<root.browser.actions.BrowserAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let screenshot = state.screenshot.get() catch (e) {
                root.browser.state.StateError =>
                    throw bombadil.driver.DriverError.new(e.to_string()),
            };
            let last_action: root.browser.actions.BrowserAction? = match (action_previous) {
                let picked: bombadil.model.Picked<root.browser.actions.BrowserAction> =>
                    picked.action,
                null => null,
            };
            let prev_key: bombadil_schema.ActionKey? = match (action_previous) {
                let picked: bombadil.model.Picked<root.browser.actions.BrowserAction> =>
                    picked.template,
                null => null,
            };
            let model = bombadil.model.StepModel.new<
                root.browser.actions.BrowserAction,
                root.browser.actions.BrowserActionTemplate,
            >(actions_available, prev_key);
            let entry = TraceEntry {
                timestamp: state.timestamp,
                url: state.url,
                action: last_action,
                screenshot: root.browser.state.screenshot_format_extension(screenshot.format),
                snapshots: snapshots,
                violations: violations,
                resources: state.resources,
                actions_available: model.actions_available,
                action_taken: model.action_taken,
                branches: state.coverage.branches,
            };
            self.trace.write_state(entry.to_schema(), screenshot.data) catch (e) {
                bombadil_trace.TraceError => throw bombadil.driver.DriverError.new(e.to_string()),
            };
        }

        function write_error(
            self,
            error: bombadil.model.StepError,
            action: bombadil.model.Picked<root.browser.actions.BrowserAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let schema_action: bombadil_schema.browser.BrowserAction? = match (action) {
                let picked: bombadil.model.Picked<root.browser.actions.BrowserAction> =>
                    picked.action.to_schema(),
                null => null,
            };
            let template_key: bombadil_schema.ActionKey? = match (action) {
                let picked: bombadil.model.Picked<root.browser.actions.BrowserAction> =>
                    picked.template,
                null => null,
            };
            let trace_error = bombadil.model.TraceError<bombadil_schema.browser.BrowserAction> {
                action: schema_action,
                action_template_key: template_key,
                error: error,
            };
            self.trace.write_error(trace_error) catch (e) {
                bombadil_trace.TraceError => throw bombadil.driver.DriverError.new(e.to_string()),
            };
        }

        function finish(self) -> void throws bombadil.driver.DriverError {
            self.trace.finish() catch (e) {
                bombadil_trace.TraceError => throw bombadil.driver.DriverError.new(e.to_string()),
            };
        }
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/trace/writer.rs)
// ============================================================================

testset "trace_writer" {
    test "refuses_an_existing_trace" {
        let directory = baml.fs.make_temp_dir("bombadil-browser-trace-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write(path, "previous");
        let err = {
            let w = FileTraceWriter.initialize(path, false);
            w.finish();
            ""
        } catch (e) {
            bombadil.driver.DriverError => e.to_string(),
        };
        assert.equal(
            err,
            `trace already exists at ${path}. Use --output-path-overwrite to overwrite, or choose a different --output-path.`,
        );
        assert.equal(baml.fs.read(path), "previous")
    }

    test "overwriting_replaces_binary_trace_and_keeps_other_files" {
        let directory = baml.fs.make_temp_dir("bombadil-browser-overwrite-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let trace_path = baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write(trace_path, "previous");
        let screenshots = baml.path.join([directory, "screenshots"]);
        baml.fs.mkdir(screenshots, baml.fs.MkdirOptions { recursive: true });
        let img_path = baml.path.join([screenshots, "0.jpeg"]);
        baml.fs.write(img_path, "image");

        let writer = FileTraceWriter.initialize(trace_path, true);
        writer.finish();

        assert.equal(
            bombadil_trace.trace_driver(trace_path),
            bombadil_trace.TraceDriverBrowser {},
        );
        assert.equal(baml.fs.read(img_path), "image")
    }

    test "file_output_writer_and_trace_entry_roundtrip" {
        let directory = baml.fs.make_temp_dir("bombadil-browser-roundtrip-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let output = FileOutputWriter {
            root_path: baml.path.join([directory, bombadil_trace.TRACE_FILE_NAME]),
            overwrite: true,
        };
        let writer = output.trace_writer(bombadil.driver.RunId.new(3));
        let entry = TraceEntry {
            timestamp: baml.time.Instant.now(),
            url: baml.url.parse("https://app.test/page"),
            action: root.browser.actions.BrowserAction.back(),
            screenshot: "jpeg",
            snapshots: [],
            violations: [],
            resources: root.browser.state.Resources.from_metrics([]),
            actions_available: [],
            action_taken: null,
            branches: [10, 20],
        };
        writer.trace.write_state(entry.to_schema(), b"jpegbytes");
        writer.write_error(bombadil.model.StepErrorTimeLimit {}, null);
        writer.finish();

        let run_path = baml.path.join([directory, "trace-3.bin"]);
        let reader = bombadil_trace.open_trace<bombadil_schema.browser.BrowserTraceEntry>(run_path);
        defer {
            reader.close();
        }
        let states = reader.collect_states();
        assert.equal(states.length(), 1);
        assert.equal(states[0].metadata.state.url, "https://app.test/page");
        assert.equal(states[0].metadata.state.screenshot, "jpeg");
        assert.equal(states[0].metadata.state.branches, [10, 20]);
        assert.equal(
            states[0].metadata.action,
            bombadil_schema.browser.BrowserActionBack {},
        );
        assert.equal(states[0].payload, b"jpegbytes");
        assert.is_true(reader.finished())
    }
}
