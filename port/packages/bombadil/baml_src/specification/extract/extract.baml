// Snapshot extraction over driver states in an isolated JS runtime.
// Port of `lib/bombadil/src/specification/extract.rs`.

function _flush_console_logs(runtime: boa_js.JsRuntime) -> void throws never {
    for (let entry in runtime.drain_console_logs()) {
        match (entry.level) {
            boa_js.ConsoleLevel.Log => log.info(entry.message),
            boa_js.ConsoleLevel.Warn => log.warn(entry.message),
            boa_js.ConsoleLevel.Error => log.error(entry.message),
        }
    }
}

function _decode_index(raw: baml.json.json) -> int throws root.driver.DriverError {
    match (raw) {
        let i: int => {
            if (i < 0) {
                throw root.driver.DriverError.new(
                    "extractor result `index` is not a non-negative integer",
                );
            }
            i
        },
        let f: float => {
            if (!f.is_finite() || f < 0.0 || f.fract() != 0.0) {
                throw root.driver.DriverError.new(
                    "extractor result `index` is not a non-negative integer",
                );
            }
            f.itrunc() catch (e) {
                baml.errors.InvalidArgument => throw root.driver.DriverError.new(
                    "extractor result `index` is not a non-negative integer",
                ),
            }
        },
        _ => throw root.driver.DriverError.new(
            "extractor result `index` is not a non-negative integer",
        ),
    }
}

function _decode_snapshot_item(
    item: baml.json.json,
    time: bombadil_schema.Time,
) -> root.specification.domain.Snapshot throws root.driver.DriverError {
    let obj = match (item) {
        let m: map<string, baml.json.json> => m,
        _ => throw root.driver.DriverError.new("extractor result is not an object"),
    };
    let index_val = obj.get("index")
        ?? throw root.driver.DriverError.new(
            "extractor result `index` is not a non-negative integer",
        );
    let index = _decode_index(index_val);

    let name: string? = if (obj.has("name")) {
        match (obj["name"]) {
            null => null,
            let s: string => s,
            _ => throw root.driver.DriverError.new("extractor result `name` is not a string"),
        }
    } else {
        null
    };

    let excluded_val = obj.get("excluded")
        ?? throw root.driver.DriverError.new("extractor result `excluded` is not a boolean");
    let excluded = match (excluded_val) {
        let b: bool => b,
        _ => throw root.driver.DriverError.new("extractor result `excluded` is not a boolean"),
    };

    let value: baml.json.json = obj.get("value") ?? null;

    bombadil_schema.Snapshot {
        index: index,
        name: name,
        value: value,
        time: time,
        excluded: excluded,
    }
}

function _decode_snapshots(
    raw: baml.json.json,
    time: bombadil_schema.Time,
) -> root.specification.domain.Snapshot[] throws root.driver.DriverError {
    let items = match (raw) {
        let arr: baml.json.json[] => arr,
        _ => throw root.driver.DriverError.new("runExtractors did not return an array"),
    };
    items.map((item) -> { _decode_snapshot_item(item, time) })
}

/// Runs a specification's extractors over driver states, in a JS
/// context of its own, to produce the snapshots its properties read.
class SnapshotExtractor {
    _runtime: boa_js.JsRuntime,

    /// Loads `bundle_code` into a fresh Boa JS runtime and verifies that
    /// `@antithesishq/bombadil`'s `runtime.runExtractors` is callable.
    function initialize(bundle_code: string) -> SnapshotExtractor throws root.driver.DriverError {
        let runtime = boa_js.JsRuntime.new() catch (e) {
            let je: boa_js.JsError => throw root.driver.DriverError.new(je.to_string()),
        };
        runtime.load_bombadil_runtime(bundle_code) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(runtime);
                throw root.driver.DriverError.new(je.to_string());
            },
        };
        let typeof_run = runtime.eval_string(
            `typeof __bombadilRequire("@antithesishq/bombadil").runtime.runExtractors`,
        ) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(runtime);
                throw root.driver.DriverError.new(je.to_string());
            },
        };
        _flush_console_logs(runtime);
        if (typeof_run != "function") {
            throw root.driver.DriverError.new("runExtractors is not callable");
        }
        SnapshotExtractor { _runtime: runtime }
    }

    /// Exposes the underlying `boa_js.JsRuntime` for drivers that build custom
    /// JS state objects (for example, terminal grid snapshots).
    function runtime(self) -> boa_js.JsRuntime throws never {
        self._runtime
    }

    /// Extracts snapshots at `time` from a JSON `state` value.
    function run_json(
        self,
        time: bombadil_schema.Time,
        state: baml.json.json,
    ) -> root.specification.domain.Snapshot[] throws root.driver.DriverError {
        let raw = self._runtime.run_extractors(state) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(self._runtime);
                throw root.driver.DriverError.new(je.to_string());
            },
        };
        _flush_console_logs(self._runtime);
        _decode_snapshots(raw, time)
    }

    /// Extracts snapshots at `time` from the JS handle that `to_js` builds
    /// in this extractor's JS runtime. The handle is released automatically
    /// after extraction completes.
    function run(
        self,
        time: bombadil_schema.Time,
        to_js: (boa_js.JsRuntime) -> int throws root.driver.DriverError,
    ) -> root.specification.domain.Snapshot[] throws root.driver.DriverError {
        let state_handle = to_js(self._runtime);
        defer {
            self._runtime.release_handle(state_handle);
        }
        let raw = self._runtime.run_extractors_with_handle(state_handle) catch (e) {
            let je: boa_js.JsError => {
                _flush_console_logs(self._runtime);
                throw root.driver.DriverError.new(je.to_string());
            },
        };
        _flush_console_logs(self._runtime);
        _decode_snapshots(raw, time)
    }

    /// Decodes a raw JSON array returned by a specialized extractor runner
    /// (such as `runtime.run_terminal_extractors`) into timestamped `Snapshot[]`.
    function decode_results(
        self,
        raw: baml.json.json,
        time: bombadil_schema.Time,
    ) -> root.specification.domain.Snapshot[] throws root.driver.DriverError {
        _flush_console_logs(self._runtime);
        _decode_snapshots(raw, time)
    }
}

testset "extract" {
    test "snapshot_extractor_runs_external_json_spec_and_verifier" {
        let bundle = root.specification.bundler.bundle_source(`
            import { always } from "@antithesishq/bombadil";
            import { actions, extract } from "@antithesishq/bombadil/external";

            type State = { count: number, label: string };
            const count = extract((s: State) => s.count);
            const missing = extract((_s: State) => undefined);

            export const nonNegative = always(() => count.current >= 0);
            export const step = actions(() => [{ op: "inc" }, null]);
        `);
        let extractor = SnapshotExtractor.initialize(bundle);
        let verifier = root.specification.verifier.new_json_verifier(bundle);

        let t0 = bombadil_schema.Time.from_micros(1000);
        let snaps0 = extractor.run_json(t0, { "count": 3, "label": "ok" });
        assert.equal(snaps0.length(), 2);
        assert.equal(snaps0[0].index, 0);
        assert.equal(snaps0[0].name, "count");
        assert.equal(snaps0[0].value, 3);
        assert.equal(snaps0[0].time, t0);
        assert.equal(snaps0[0].excluded, false);
        assert.equal(snaps0[1].index, 1);
        assert.equal(snaps0[1].name, "missing");
        assert.equal(snaps0[1].value, null);

        let step0 = verifier.step_eval(snaps0, t0);
        assert.equal(step0.to_driver_step_result().properties[0].violation, null);
        // Includes both `{ op: "inc" }` and `null` leaf from `actions(() => [{ op: "inc" }, null])`
        assert.equal(step0.actions.values().length(), 2);

        let t1 = bombadil_schema.Time.from_micros(2000);
        let snaps1 = extractor.run_json(t1, { "count": -1, "label": "bad" });
        let step1 = verifier.step_eval(snaps1, t1);
        assert.not_null(step1.to_driver_step_result().properties[0].violation)
    }

    test "snapshot_extractor_run_with_handle_releases_handle" {
        let bundle = root.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const val = extract((s) => s.x + 1);
        `);
        let extractor = SnapshotExtractor.initialize(bundle);
        let before = extractor.runtime().handle_count();
        let t0 = bombadil_schema.Time.from_micros(0);
        let snaps = extractor.run(t0, (rt) -> {
            rt.eval_handle("({ x: 41 })") catch (e) {
                let je: boa_js.JsError => throw root.driver.DriverError.new(je.to_string()),
            }
        });
        assert.equal(snaps.length(), 1);
        assert.equal(snaps[0].value, 42);
        assert.equal(extractor.runtime().handle_count(), before)
    }

    test "snapshot_extractor_rejects_invalid_bundle_and_bad_items" {
        let bad_init = {
            SnapshotExtractor.initialize("function broken(");
            false
        } catch (e) {
            root.driver.DriverError => true,
        };
        assert.is_true(bad_init);

        let t0 = bombadil_schema.Time.epoch();
        let bad_index = {
            _decode_snapshots(
                [{ "index": -1, "name": null, "excluded": false, "value": 1 }],
                t0,
            );
            false
        } catch (e) {
            root.driver.DriverError => true,
        };
        assert.is_true(bad_index);

        let bad_excluded = {
            _decode_snapshots([{ "index": 0, "name": "a", "value": 1 }], t0);
            false
        } catch (e) {
            root.driver.DriverError => true,
        };
        assert.is_true(bad_excluded);

        let bad_name = {
            _decode_snapshots(
                [{ "index": 0, "name": 123, "excluded": false, "value": 1 }],
                t0,
            );
            false
        } catch (e) {
            root.driver.DriverError => true,
        };
        assert.is_true(bad_name)
    }
}
