// Coverage instrumentation registry, block IDs, and JSONL block writer.
// Wraps `oxc_instrument` with `baml.sync.Channel<Block>.unbounded()`.
// Port of `lib/bombadil-browser/src/instrumentation/mod.rs`.

const NAMESPACE: string = oxc_instrument.NAMESPACE;
const EDGES_PREVIOUS: string = oxc_instrument.EDGES_PREVIOUS;
const EDGES_CURRENT: string = oxc_instrument.EDGES_CURRENT;
const EDGE_MAP_SIZE: int = oxc_instrument.EDGE_MAP_SIZE;
const HITS: string = oxc_instrument.HITS;
const HITS_CACHE: string = oxc_instrument.HITS_CACHE;
const HITS_CACHE_SIZE: int = oxc_instrument.HITS_CACHE_SIZE;
const BLOCK_ID_BITS: int = oxc_instrument.BLOCK_ID_BITS;

type Block = oxc_instrument.Block;

type Instrumented = oxc_instrument.Instrumented;

type SourceType = oxc_instrument.SourceType;

type ParseError = oxc_instrument.ParseError;

type SemanticError = oxc_instrument.SemanticError;

type InstrumentationError = oxc_instrument.InstrumentationError;

/// Configuration for which types of JavaScript to instrument.
class InstrumentationConfig {
    instrument_files: bool,
    instrument_inline: bool,

    function all() -> InstrumentationConfig throws never {
        InstrumentationConfig {
            instrument_files: true,
            instrument_inline: true,
        }
    }

    function none() -> InstrumentationConfig throws never {
        InstrumentationConfig {
            instrument_files: false,
            instrument_inline: false,
        }
    }

    function default() -> InstrumentationConfig throws never {
        InstrumentationConfig.all()
    }
}

/// Structural 31-bit block ID for the `ordinal`-th block of `function_name` in `script`.
function block_id(script: string, function_name: string, ordinal: int) -> int throws never {
    oxc_instrument.block_id(script, function_name, ordinal)
}

/// Structural 31-bit block ID with collision-resolution `attempt` counter.
function block_id_attempt(script: string, function_name: string, ordinal: int, attempt: int) -> int
    throws never
{
    oxc_instrument.block_id_attempt(script, function_name, ordinal, attempt)
}

/// Instrument JavaScript source code with Bombadil basic-block coverage hooks.
function instrument_source_code(
    source_id: string,
    source_text: string,
    source_type: SourceType,
    source_map: SourceMap?,
) -> Instrumented throws ParseError | SemanticError {
    oxc_instrument.instrument_source_code(source_id, source_text, source_type, source_map)
}

/// Instrument all inline JavaScript `<script>` elements in an HTML document.
function instrument_inline_scripts(source_id: string, html_input: string) -> Instrumented
    throws ParseError | SemanticError
{
    oxc_instrument.instrument_inline_scripts(source_id, html_input)
}

/// The script and function part of a block ID, pre-hashed once.
class BlockIdPrefix {
    script: string,
    function_name: string,

    function new(script: string, function_name: string) -> BlockIdPrefix throws never {
        BlockIdPrefix {
            script: script,
            function_name: function_name,
        }
    }

    function id(self, ordinal: int) -> int throws never {
        oxc_instrument.block_id(self.script, self.function_name, ordinal)
    }

    function id_attempt(self, ordinal: int, attempt: int) -> int throws never {
        oxc_instrument.block_id_attempt(self.script, self.function_name, ordinal, attempt)
    }
}

class CoverageComponentsAllScripts {}

class CoverageComponentsScriptPrefixes {
    prefixes: string[],
}

type CoverageComponents = CoverageComponentsAllScripts | CoverageComponentsScriptPrefixes;

function _coverage_components_includes(components: CoverageComponents, script: string) -> bool
    throws never
{
    match (components) {
        CoverageComponentsAllScripts => true,
        let sp: CoverageComponentsScriptPrefixes =>
            sp.prefixes.some((p) -> { script.starts_with(p) }),
    }
}

class _Components {
    scripts: CoverageComponents,
    names: string[],
    functions: map<string, int?>,
    functions_of_blocks: int?[],
    hashers: bombadil.model.FeatureHasher?[],
    functions_ran: int[],

    function new(scripts: CoverageComponents) -> _Components throws never {
        _Components {
            scripts: scripts,
            names: [],
            functions: {},
            functions_of_blocks: [],
            hashers: [],
            functions_ran: [],
        }
    }

    function register(self, block: Block) -> void throws never {
        let is_node_modules = match (block.source) {
            let src: string => src.starts_with("node_modules/") || src.includes("/node_modules/"),
            null => false,
        };
        let fn_idx: int? = if (block.vendor || is_node_modules) {
            null
        } else {
            let key = `${block.script}\u{0000}${block.function_name}`;
            if (self.functions.has(key)) {
                self.functions.get(key) ?? null
            } else {
                let assigned: int? = if (
                    _coverage_components_includes(self.scripts, block.script)
                ) {
                    let idx = self.names.length();
                    self.names.push(`coverage.${block.script}#${block.function_name}`);
                    self.hashers.push(null);
                    idx
                } else {
                    null
                };
                self.functions.set(key, assigned);
                assigned
            }
        };
        self.functions_of_blocks.push(fn_idx);
    }
}

/// Every block instrumented so far, in registration order, safe to share across
/// concurrent tasks. Outlives a run, since browsers serve cached scripts without
/// instrumenting them again.
class BlockRegistry {
    _blocks: Block[],
    _ids: map<int, int>,
    _ids_shared: map<int, bool>,
    _source_ids: SourceIds,
    _new_blocks: baml.sync.Channel<Block>?,
    _components: _Components?,

    function default() -> BlockRegistry throws never {
        BlockRegistry {
            _blocks: [],
            _ids: {},
            _ids_shared: {},
            _source_ids: SourceIds.new(),
            _new_blocks: null,
            _components: null,
        }
    }

    function with_coverage_components(scripts: CoverageComponents) -> BlockRegistry throws never {
        BlockRegistry {
            _blocks: [],
            _ids: {},
            _ids_shared: {},
            _source_ids: SourceIds.new(),
            _new_blocks: null,
            _components: _Components.new(scripts),
        }
    }

    /// A registry that sends each new block on the returned channel, in
    /// registration order, until `BlockRegistry.close`.
    function with_channel(
        components: CoverageComponents?,
    ) -> (BlockRegistry, baml.sync.Channel<Block>) throws never {
        let ch: baml.sync.Channel<Block> = baml.sync.Channel.unbounded();
        let registry = match (components) {
            let c: CoverageComponents => BlockRegistry.with_coverage_components(c),
            null => BlockRegistry.default(),
        };
        registry._new_blocks = ch;
        (registry, ch)
    }

    /// Closes the channel of `BlockRegistry.with_channel`.
    function close(self) -> void throws never {
        baml.sync.atomic(self, () -> void {
            if let ch: baml.sync.Channel<Block> = self._new_blocks {
                ch.close();
                self._new_blocks = null;
            }
        });
    }

    /// Registers the blocks we haven't seen before.
    function register(self, blocks: Block[]) -> void throws never {
        let shared_new: (Block, Block)[] = baml.sync.atomic(self, () -> (Block, Block)[] {
            let collisions: (Block, Block)[] = [];
            for (let block in blocks) {
                if let index: int = self._ids.get(block.id) {
                    let registered = self._blocks[index];
                    if (registered.id_key() != block.id_key() && !self._ids_shared.has(block.id)) {
                        self._ids_shared.set(block.id, true);
                        collisions.push((block, registered));
                    }
                } else {
                    let index = self._blocks.length();
                    self._ids.set(block.id, index);
                    if let ch: baml.sync.Channel<Block> = self._new_blocks {
                        ch.send(block) catch (_) {
                            baml.sync.ChannelClosed => null,
                        };
                    }
                    if let comps: _Components = self._components {
                        comps.register(block);
                    }
                    self._blocks.push(block);
                }
            }
            collisions
        });

        for (let pair in shared_new) {
            let block = pair.0;
            let registered = pair.1;
            log.debug(
                `block ID ${block.id} of ${block.function_name} in ${block.id_key().0} is taken by ${registered.function_name} in ${registered.id_key().0}, which gets its coverage`,
            );
        }
    }

    /// Call this when the run ends.
    function log_ids_shared(self) -> void throws never {
        let counts = baml.sync.atomic(self, () -> (int, int) {
            (self._ids_shared.length(), self._ids.length())
        });
        let shared = counts.0;
        let registered = counts.1;
        if (shared > 0) {
            let verb = if (shared == 1) { "is" } else { "are" };
            log.info(
                `${shared} of ${registered} block IDs ${verb} shared by blocks of different functions, which share coverage; rerun with debug logging to list them`,
            );
        }
    }

    /// `SourceId.from_url`, or the unmasked path and query if another URL
    /// already has that ID.
    function source_id(self, url: baml.url.Url, origin: baml.url.Url) -> SourceId throws never {
        let masked = SourceId.from_url(url, origin);
        let exact = SourceId.exact(url, origin);
        if (masked == exact) {
            return masked;
        }
        baml.sync.atomic(self, () -> SourceId {
            self._source_ids.claim(masked, exact)
        })
    }

    function contains(self, id: int) -> bool throws never {
        baml.sync.atomic(self, () -> bool { self._ids.has(id) })
    }

    function blocks(self) -> Block[] throws never {
        baml.sync.atomic(self, () -> Block[] { [...self._blocks] })
    }

    /// Computes per-function coverage feature hashes from sorted executed block IDs.
    function function_hashes(self, ids: int[]) -> map<string, bigint> throws never {
        baml.sync.atomic(self, () -> map<string, bigint> {
            let comps = self._components ?? return {};
            for (let id in ids) {
                let index = self._ids.get(id) ?? continue;
                let fn_idx = comps.functions_of_blocks[index] ?? continue;
                let digits = id.to_string().to_utf8();
                if let hasher: bombadil.model.FeatureHasher = comps.hashers[fn_idx] {
                    hasher.feature(digits);
                } else {
                    comps.hashers[fn_idx] = bombadil.model.FeatureHasher.new(digits);
                    comps.functions_ran.push(fn_idx);
                }
            }

            let out: map<string, bigint> = {};
            for (let fn_idx in comps.functions_ran) {
                if let hasher: bombadil.model.FeatureHasher = comps.hashers[fn_idx] {
                    out.set(comps.names[fn_idx], hasher.finish());
                    comps.hashers[fn_idx] = null;
                }
            }
            comps.functions_ran = [];
            out
        })
    }
}

/// Converts a `Block` into its JSON-lines representation, omitting null `source`/
/// `source_line` and `vendor: false` to match Rust serde serialization.
function block_to_json(block: Block) -> baml.json.json throws never {
    let obj: map<string, baml.json.json> = {
        "id": block.id,
        "script": block.script,
        "function": block.function_name,
        "line": block.line,
        "column": block.column,
    };
    if let src: string = block.source {
        obj.set("source", src);
    }
    if let src_line: int = block.source_line {
        obj.set("source_line", src_line);
    }
    if (block.vendor) {
        obj.set("vendor", true);
    }
    obj
}

/// Writes the blocks of `new_blocks` as JSON lines until the channel closes,
/// flushing whenever it runs empty.
function write_blocks(new_blocks: baml.sync.Channel<Block>, writer: baml.io.Write) -> void
    throws baml.errors.Io
{
    let buffered = bombadil_trace.BufferedWriter.new(writer);
    while (true) {
        let first = new_blocks.recv() catch (_) {
            baml.sync.ChannelClosed => break,
        };
        _write_block_line(buffered, first);
        while (true) {
            let next: Block? = new_blocks.try_recv() catch (_) {
                baml.sync.ChannelEmpty | baml.sync.ChannelClosed => null,
            };
            let block = next ?? break;
            _write_block_line(buffered, block);
        }
        buffered.flush();
    }
}

function _write_block_line(buffered: bombadil_trace.BufferedWriter, block: Block) -> void
    throws baml.errors.Io
{
    let encoded = baml.json.stringify(block_to_json(block)) catch (e) {
        baml.json.SerializationError => baml.sys.panic(e.message),
    };
    buffered.write(`${encoded}\n`.to_utf8());
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/instrumentation/mod.rs)
// ============================================================================

class _MemoryWriter {
    chunks: uint8array[],

    function new() -> _MemoryWriter throws never {
        _MemoryWriter { chunks: [] }
    }

    function to_string_utf8(self) -> string throws baml.errors.InvalidArgument {
        let total = self.chunks.reduce((acc, c) -> { acc + c.length() }, 0);
        let out = uint8array.zeroes(total);
        let pos = 0;
        for (let c in self.chunks) {
            let i = 0;
            while (i < c.length()) {
                out[pos + i] = c[i];
                i += 1;
            }
            pos += c.length();
        }
        string.from_utf8(out)
    }

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int {
            self.chunks.push(data);
            data.length()
        }

        function flush(self) -> null {
            null
        }
    }
}

function _blocks_gen() -> hegel_test.Generator<Block> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> Block {
        oxc_instrument.Block {
            id: tc.draw_silent(hegel_test.integers(0, 15)),
            script: tc.draw_silent(hegel_test.text(max_len = 12)),
            function_name: tc.draw_silent(hegel_test.text(max_len = 12)),
            line: tc.draw_silent(hegel_test.integers(1, 9)),
            column: tc.draw_silent(hegel_test.integers(0, 9)),
            source: tc.draw_silent(hegel_test.optional(hegel_test.text(max_len = 12))),
            source_line: tc.draw_silent(hegel_test.optional(hegel_test.integers(0, 1000))),
            vendor: tc.draw_silent(hegel_test.booleans()),
        }
    })
}

function _blocks_of_few_functions_gen() -> hegel_test.Generator<Block> {
    let script_gen = hegel_test.one_of([
        hegel_test.sampled_from(["/app.js", "/assets/chunk.js", "/assets/app.js"]),
        hegel_test.text(max_len = 12),
    ]);
    let source_gen = hegel_test.one_of([
        hegel_test.sampled_from([
            "src/app.ts",
            "node_modules/react/index.js",
            "packages/node_modules/lodash/map.js",
            "src/node_modules",
            "src/my_node_modules/x.js",
        ]),
        hegel_test.text(max_len = 12),
    ]);
    let fn_gen = hegel_test.one_of([
        hegel_test.sampled_from(["<top>", "render", "Store.add"]),
        hegel_test.text(max_len = 12),
    ]);
    hegel_test.from_fn((tc: hegel_test.TestCase) -> Block {
        oxc_instrument.Block {
            id: tc.draw_silent(hegel_test.integers(0, 31)),
            script: tc.draw_silent(script_gen),
            function_name: tc.draw_silent(fn_gen),
            line: tc.draw_silent(hegel_test.integers(1, 100)),
            column: tc.draw_silent(hegel_test.integers(0, 100)),
            source: tc.draw_silent(hegel_test.optional(source_gen)),
            source_line: tc.draw_silent(hegel_test.optional(hegel_test.integers(0, 100))),
            vendor: tc.draw_silent(hegel_test.booleans()),
        }
    })
}

function _coverage_components_gen() -> hegel_test.Generator<CoverageComponents> {
    let prefix_gen = hegel_test.one_of([
        hegel_test.sampled_from(["/a", "/app.js", "/assets/", "/assets/app.js?"]),
        hegel_test.text(max_len = 10),
    ]);
    hegel_test.from_fn((tc: hegel_test.TestCase) -> CoverageComponents {
        if (tc.draw_silent(hegel_test.booleans())) {
            CoverageComponentsAllScripts {}
        } else {
            CoverageComponentsScriptPrefixes {
                prefixes: tc.draw_silent(hegel_test.lists(prefix_gen, 0, 4)),
            }
        }
    })
}

function _ids_ran_gen() -> hegel_test.Generator<int[]> {
    let id_gen = hegel_test.one_of([hegel_test.integers(0, 31), hegel_test.integers(0, 100000)]);
    hegel_test.from_fn((tc: hegel_test.TestCase) -> int[] {
        let raw = tc.draw_silent(hegel_test.lists(id_gen, 0, 16));
        raw.sort_by((a, b) -> { a.cmp(b) });
        let unique: int[] = [];
        for (let id in raw) {
            if (unique.at(unique.length() - 1) != id) {
                unique.push(id);
            }
        }
        unique
    })
}

testset "instrumentation" {
    test "registry_keeps_the_first_block_of_each_id_in_order" {
        hegel_test.hegel(
            (tc) -> {
                let blocks = tc.draw(hegel_test.lists(_blocks_gen(), 0, 24));
                let registry = BlockRegistry.default();
                registry.register(blocks);
                let registered = registry.blocks();

                let unique_in: map<int, bool> = {};
                for (let b in blocks) {
                    unique_in.set(b.id, true);
                }
                assert.equal(registered.length(), unique_in.length());

                let prev_pos = -1;
                for (let reg in registered) {
                    let pos = 0;
                    while (pos < blocks.length() && blocks[pos].id != reg.id) {
                        pos += 1;
                    }
                    assert.is_true(pos < blocks.length());
                    assert.equal(reg, blocks[pos]);
                    assert.is_true(pos > prev_pos);
                    prev_pos = pos;
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "new_blocks_are_written_as_json_lines" {
        hegel_test.hegel<baml.errors.InvalidArgument | baml.errors.Io | baml.json.ParseError>(
            (tc) -> {
                let batches = tc.draw(
                    hegel_test.lists(hegel_test.lists(_blocks_gen(), 0, 6), 0, 6),
                );
                let (let registry, let ch) = BlockRegistry.with_channel(null);
                for (let batch in batches) {
                    registry.register(batch);
                }
                registry.close();
                let writer = _MemoryWriter.new();
                write_blocks(ch, writer);
                let text = writer.to_string_utf8();

                let parsed_lines: baml.json.json[] = if (!text) {
                    []
                } else {
                    assert.is_true(text.ends_with("\n"));
                    let trimmed = text.slice(0, text.length() - 1);
                    trimmed.split("\n").map((line) -> { baml.json.parse(line) })
                };
                let expected = registry.blocks().map((b) -> { block_to_json(b) });
                assert.equal(parsed_lines, expected);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "block_ids_fit_in_31_bits" {
        hegel_test.hegel(
            (tc) -> {
                let script = tc.draw(hegel_test.text(max_len = 24));
                let fn_name = tc.draw(hegel_test.text(max_len = 24));
                let ordinal = tc.draw(hegel_test.integers(0, 1000000));
                assert.is_true(block_id(script, fn_name, ordinal) < (1 << BLOCK_ID_BITS));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "block_ids_are_pinned" {
        let pinned = [
            block_id("/app.js", "<top>", 0),
            block_id("/app.js", "<top>", 1),
            block_id("/app.js", "Store.add", 0),
            block_id("/index.html#inline0", "<top>", 0),
        ]
        .map((id) -> { id.to_string() })
        .join("\n");
        assert.equal(pinned, "1867318743\n1920295287\n1224737941\n1840500283")
    }

    test "function_hashes_are_of_the_included_functions_ids" {
        hegel_test.hegel(
            (tc) -> {
                let components = tc.draw(_coverage_components_gen());
                let batches = tc.draw(hegel_test.lists(
                    hegel_test.lists(_blocks_of_few_functions_gen(), 0, 16),
                    0,
                    4,
                ));
                let registry = BlockRegistry.with_coverage_components(components);
                for (let batch in batches) {
                    registry.register(batch);
                    let ids = tc.draw(_ids_ran_gen());
                    let blocks = registry.blocks();

                    let ids_of_fns: map<string, string[]> = {};
                    for (let id in ids) {
                        let block = blocks.find((b) -> { b.id == id }) ?? continue;
                        let in_nm = match (block.source) {
                            let s: string => {
                                let parts = s.split("/");
                                parts.length() > 1
                                    && parts.slice(0, parts.length() - 1).some((d) -> {
                                        d == "node_modules"
                                    })
                            },
                            null => false,
                        };
                        let included = _coverage_components_includes(components, block.script);
                        if (included && !block.vendor && !in_nm) {
                            let key = `coverage.${block.script}#${block.function_name}`;
                            let arr = ids_of_fns.get(key) ?? [];
                            arr.push(id.to_string());
                            ids_of_fns.set(key, arr);
                        }
                    }

                    let expected: map<string, bigint> = {};
                    for (let k in ids_of_fns.keys()) {
                        let vals = ids_of_fns[k];
                        if let h: bigint = bombadil.model.feature_hash(vals) {
                            expected.set(k, h);
                        }
                    }
                    assert.equal(registry.function_hashes(ids), expected);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "function_hashes_are_none_without_coverage_components" {
        hegel_test.hegel(
            (tc) -> {
                let registry = BlockRegistry.default();
                registry.register(
                    tc.draw(hegel_test.lists(_blocks_of_few_functions_gen(), 0, 16)),
                );
                assert.equal(registry.function_hashes(tc.draw(_ids_ran_gen())), {});
            },
            cases = 30,
        );
        assert.is_true(true)
    }
}
