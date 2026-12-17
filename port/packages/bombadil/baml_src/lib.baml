// Core engine of Antithesis Bombadil ported to pure BAML.
//
// Namespaces:
// - `root.antithesis` — Antithesis guest environment detection
// - `root.driver`     — Driver, session, action template, and trace writer contracts
// - `root.fuzzer`     — Parallel swarm/random-walk fuzzing engine and live dashboard
// - `root.model`      — Step models, template registry, state keys, and learned weights
// - `root.render`     — Human-readable formatting interface and primitives
// - `root.runner`     — Core test execution loop and LTL property reporting
// - `root.shrink`        — Parallel ddmin-style trace shrinking and calibration
// - `root.specification` — Spec bundling, JS runtime bridge, LTL domain, generators, and verifier
// - `root.styled`        — ANSI styling and violation markup rendering
// - `root.tree`          — Weighted action trees and probability-normalized leaves
