// Snapshot access tracking and extractor state synchronization over `boa_js.JsRuntime`.
// Port of `lib/bombadil/src/specification/snapshots.rs` and `Extractors` from `js.rs`.

/// Result of running a computation while tracking accessed extractor indices.
class TrackedEval<R> {
    accessed_indices: int[],
    value: R,
}

/// Runs `f` with Bombadil's JS runtime snapshot access tracking active, returning
/// both the accessed extractor indices and the callback's result.
function with_snapshot_tracking<R, E>(
    runtime: boa_js.JsRuntime,
    f: (boa_js.JsRuntime) -> R throws E,
) -> TrackedEval<R> throws root.specification.result.SpecificationError | E {
    runtime.eval(
        `__bombadilRequire("@antithesishq/bombadil").runtime.startTracking()`,
    ) catch (e) {
        let je: boa_js.JsError =>
            throw root.specification.result.SpecificationError.from_js_error(je),
    };
    let result = f(runtime);
    let indices_json = runtime.eval_json(
        `__bombadilRequire("@antithesishq/bombadil").runtime.stopTracking()`,
    ) catch (e) {
        let je: boa_js.JsError =>
            throw root.specification.result.SpecificationError.from_js_error(je),
    };
    let indices = baml.json.to<int[]>(indices_json) catch (e) {
        let de: baml.json.DecodeError => throw root.specification.result.SpecificationError.other(
            `stopTracking returned invalid indices: ${de.message}`,
        ),
    };
    TrackedEval {
        accessed_indices: indices,
        value: result,
    }
}

/// Builds a `UniqueSnapshots` from `snapshots` containing only entries referenced by `indices`.
function collect_accessed_snapshots(
    indices: int[],
    snapshots: root.specification.domain.Snapshot[],
) -> root.specification.domain.UniqueSnapshots throws never {
    let accessed = indices.filter_map((idx) -> { snapshots.at(idx) });
    root.specification.domain.UniqueSnapshots.from_snapshots(accessed)
}

/// Synchronizes observed snapshot values into the JS runtime's registered extractors,
/// and decodes raw extractor execution results into `Snapshot[]`.
class Extractors {
    count: int,

    function new(count: int) -> Extractors throws never {
        Extractors { count: count }
    }

    function update_from_snapshots(
        self,
        runtime: boa_js.JsRuntime,
        snapshots: root.specification.domain.Snapshot[],
    ) -> void throws root.specification.result.SpecificationError {
        let values = snapshots.map((s) -> { s.value });
        runtime.update_extractors(values) catch (e) {
            let je: boa_js.JsError =>
                throw root.specification.result.SpecificationError.from_js_error(je),
        };
    }

    /// Runs the loaded runtime's extractors on JSON `state` and constructs `Snapshot[]` stamped at `time`.
    function run_on_json(
        self,
        runtime: boa_js.JsRuntime,
        state: baml.json.json,
        time: bombadil_schema.Time,
    ) -> root.specification.domain.Snapshot[] throws root.specification.result.SpecificationError {
        let raw = runtime.run_extractors(state) catch (e) {
            let je: boa_js.JsError =>
                throw root.specification.result.SpecificationError.from_js_error(je),
        };
        decode_extractor_results(raw, time)
    }
}

/// Decodes the JSON array returned by `runtime.runExtractors(state)` into `Snapshot[]`.
function decode_extractor_results(
    raw: baml.json.json,
    time: bombadil_schema.Time,
) -> root.specification.domain.Snapshot[] throws root.specification.result.SpecificationError {
    let items = match (raw) {
        let arr: baml.json.json[] => arr,
        _ => throw root.specification.result.SpecificationError.other(
            "runExtractors did not return an array",
        ),
    };
    items.map((item) -> { _decode_single_extractor_result(item, time) })
}

function _decode_single_extractor_result(
    item: baml.json.json,
    time: bombadil_schema.Time,
) -> root.specification.domain.Snapshot throws root.specification.result.SpecificationError {
    let obj = match (item) {
        let m: map<string, baml.json.json> => m,
        _ => throw root.specification.result.SpecificationError.other(
            "extractor result is not an object",
        ),
    };
    let index_val = obj.get("index")
        ?? throw root.specification.result.SpecificationError.other(
            "extractor result missing `index`",
        );
    let index = baml.json.to<int>(index_val) catch (e) {
        let de: baml.json.DecodeError =>
            throw root.specification.result.SpecificationError.other(de.message),
    };
    let name: string? = if (obj.has("name")) {
        baml.json.to<string?>(obj["name"]) catch (e) {
            let de: baml.json.DecodeError =>
                throw root.specification.result.SpecificationError.other(de.message),
        }
    } else {
        null
    };
    let value: baml.json.json = obj.get("value") ?? null;
    let excluded = if (obj.has("excluded")) {
        baml.json.to<bool>(obj["excluded"]) catch (e) {
            let de: baml.json.DecodeError =>
                throw root.specification.result.SpecificationError.other(de.message),
        }
    } else {
        false
    };
    bombadil_schema.Snapshot {
        index: index,
        name: name,
        value: value,
        time: time,
        excluded: excluded,
    }
}

testset "snapshots" {
    test "collect_accessed_snapshots_and_tracking" {
        let code = root.specification.bundler.bundle_source(`
            import { now, actions, extract } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            const first = extract((state) => state.first);
            const second = extract((state) => state.second);
            export const check = now(() => second.current > 0);
        `);
        let rt = boa_js.JsRuntime.new();
        let loaded = rt.load_bombadil_spec(code);
        assert.equal(loaded.extractor_count, 2);

        let t0 = bombadil_schema.Time.from_micros(0);
        let extractors = Extractors.new(loaded.extractor_count);
        let extracted = extractors.run_on_json(rt, { "first": 10, "second": 20 }, t0);
        assert.equal(extracted.length(), 2);
        assert.equal(extracted[0].name, "first");
        assert.equal(extracted[0].value, 10);
        assert.equal(extracted[1].name, "second");
        assert.equal(extracted[1].value, 20);

        let tracked = with_snapshot_tracking(rt, (r) -> {
            r.eval_json(
                `__bombadilRequire("@antithesishq/bombadil").runtime.extractors[1].current`,
            )
        });
        assert.equal(tracked.value, 20);
        assert.equal(tracked.accessed_indices, [1]);

        let unique = collect_accessed_snapshots(tracked.accessed_indices, extracted);
        assert.equal(unique.len(), 1);
        assert.equal(unique.values()[0].name, "second")
    }
}
