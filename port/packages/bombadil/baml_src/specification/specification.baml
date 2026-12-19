// Bombadil specification subsystem: bundling, JS runtime bridge, LTL domain,
// string generators, snapshot tracking, and online property/action verifier.
//
// Sub-namespaces:
// - `root.specification.bundler`    — TS/JS module bundler & resolver over `oxc_bundler`
// - `root.specification.convert`    — LTL formula/violation conversion to `bombadil_schema`
// - `root.specification.domain`     — `Snapshot`, `UniqueSnapshots`, `BombadilDomain<F>`
// - `root.specification.extract`    — `SnapshotExtractor` for evaluating extractors in a JS runtime
// - `root.specification.generators` — `StringGenerator`, `CharRange`, `CharSetEntry`, `Regexp`, regex sampling
// - `root.specification.js`         — `RuntimeFunction`, `JsRange`, `JsStringGenerator`, surrogate & formula helpers
// - `root.specification.result`     — `SpecificationError`
// - `root.specification.snapshots`  — snapshot access tracking & extractor helpers
// - `root.specification.verifier`   — `Verifier<T>`, `Specification`, `VerifierStepResult<A>`
