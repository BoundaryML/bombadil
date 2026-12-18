/// Coverage instrumentation runtime global namespace on `globalThis`.
const NAMESPACE: string = "__bombadil__";
const EDGES_PREVIOUS: string = "edges_previous";
const EDGES_CURRENT: string = "edges_current";
const EDGE_MAP_SIZE: int = 65536;
const HITS: string = "hits";
const HITS_CACHE: string = "hits_cache";
const HITS_CACHE_SIZE: int = 65536;
const BLOCK_ID_BITS: int = 31;

/// JavaScript source parsing mode.
enum SourceType {
    Cjs,
    Mjs,
    Unambiguous,
}

/// JavaScript syntax parsing failed.
class ParseError {
    diagnostics: string[],

    implements baml.ToString {
        function to_string(self) -> string {
            `Parse errors: ${self.diagnostics.join("; ")}`
        }
    }
}

/// JavaScript semantic / early syntax validation failed.
class SemanticError {
    diagnostics: string[],

    implements baml.ToString {
        function to_string(self) -> string {
            `Semantic errors: ${self.diagnostics.join("; ")}`
        }
    }
}

type InstrumentationError = ParseError | SemanticError;

/// Source map parsing or data-URL decoding failed.
class SourceMapError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// A coverage point (a branch, switch case, or loop body) in an instrumented script.
class Block {
    id: int,
    script: string,
    function_name: string @alias("function"),
    line: int,
    column: int,
    source: string?,
    source_line: int?,
    vendor: bool,

    function id_key(self) -> (string, string) {
        (self.source ?? self.script, self.function_name)
    }

    function snapshot_line(self) -> string {
        let id_str = self.id.to_string();
        let pad = " ".repeat(10 - id_str.length());
        let base =
            `${pad}${id_str}  ${self.script}:${self.line}:${self.column}  ${self.function_name}`;
        let src = self.source;
        let src_line = self.source_line;
        if (src != null && src_line != null) {
            let vendor_suffix = if (self.vendor) { " (vendor)" } else { "" };
            return `${base}  ${src}:${src_line}${vendor_suffix}`;
        }
        base
    }
}

/// Instrumented JS or HTML text together with the recorded basic blocks.
class Instrumented {
    text: string,
    blocks: Block[],

    function snapshot(self) -> string {
        let lines = [
            self.text,
            "---- blocks ----",
            ...self.blocks.map((b) -> { b.snapshot_line() }),
        ];
        `${lines.join("\n")}\n`
    }
}

/// A 1-based line and 0-based UTF-16 column position in source text.
class SourcePosition {
    line: int,
    column: int,
}

/// An original source location resolved through a source map.
class OriginalLocation {
    source: string,
    source_index: int,
    line: int,
    vendor: bool,
}

/// An inline source map decoded from a `data:...;base64,...` URL.
class InlineSourceMap {
    json: string,
}

/// A remote source map URL resolved relative to the script URL.
class RemoteSourceMap {
    url: baml.url.Url,
}

type SourceMapLocation = InlineSourceMap | RemoteSourceMap;

/// A single token entry for constructing a Source Map v3 JSON payload.
class SourceMapToken {
    dst_line: int,
    dst_col: int,
    src_line: int,
    src_col: int,
    source_id: int?,
    name_id: int?,
}

/// Parsed Source Map v3 with binary-search line/column lookup and original name mapping.
rust class SourceMap {
    rust function parse(json: string) -> SourceMap throws SourceMapError
    rust function lookup(self, line: int, column: int) -> OriginalLocation?
    rust function name(self, line: int, column: int) -> string?
    rust function sources_count(self) -> int
    rust function has_names(self) -> bool
}

/// Structural 31-bit block ID for the `ordinal`-th block of `function_name` in `script`.
rust function block_id(script: string, function_name: string, ordinal: int) -> int

/// Structural 31-bit block ID with collision-resolution `attempt` counter.
rust function block_id_attempt(
    script: string,
    function_name: string,
    ordinal: int,
    attempt: int,
) -> int

/// Normalize a source map source entry by stripping scheme, authority, and leading `./`, `../`, `/`.
rust function source_key(source: string) -> string

/// Extract the last `//# sourceMappingURL=` directive from trailing comment lines of a script.
rust function source_mapping_url(source_text: string) -> string?

/// Decode a `data:...;base64,...` source map URL into its UTF-8 JSON text.
rust function decode_base64_data_url(data_url: string) -> string throws SourceMapError

/// Build a Source Map v3 JSON string from sources, names, and mapping tokens.
rust function build_source_map_json(
    sources: string[],
    names: string[],
    tokens: SourceMapToken[],
) -> string

/// Compute the byte offset of each ECMAScript line start in `source_text`.
rust function line_starts(source_text: string) -> int[]

/// Compute the 1-based line and 0-based UTF-16 column for a byte offset in `source_text`.
rust function line_column(source_text: string, byte_offset: int) -> SourcePosition

/// Instrument JavaScript source code with Bombadil basic-block coverage hooks.
rust function instrument_source_code(
    source_id: string,
    source_text: string,
    source_type: SourceType,
    source_map: SourceMap?,
) -> Instrumented throws ParseError | SemanticError

/// Instrument all inline JavaScript `<script>` elements in an HTML document.
rust function instrument_inline_scripts(source_id: string, html_input: string) -> Instrumented
    throws ParseError | SemanticError

/// Resolve a `sourceMappingURL` against its script URL into an inline JSON payload or remote URL.
function locate_source_map(script_url: baml.url.Url, map_url: string) -> SourceMapLocation
    throws SourceMapError | baml.url.Error
{
    if (map_url.starts_with("data:")) {
        return InlineSourceMap {
            json: decode_base64_data_url(map_url),
        };
    }
    RemoteSourceMap {
        url: script_url.join(map_url),
    }
}
