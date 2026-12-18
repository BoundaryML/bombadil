function _configured_baml_generator(
    only_domains: string[]?,
    experimental: bool,
    deprecated: bool,
) -> root.build.BamlGenerator {
    let gen = root.build.BamlGenerator.default()
        .experimental(experimental)
        .deprecated(deprecated)
        .allowed_deprecated_type("emulateNetworkConditions");
    if let domains: string[] = only_domains {
        if (domains) {
            gen.only_domains(domains);
        }
    } else {
        gen.only_domains(root.build.BOMBADIL_DOMAINS);
    }
    gen
}

/// Generate a multi-file BAML `cdp_protocol` package (`map<relative_path, baml_source>`)
/// from `browser_protocol.pdl` and `js_protocol.pdl`.
///
/// By default uses Bombadil's standard domain subset (`root.build.BOMBADIL_DOMAINS`) and
/// `emulateNetworkConditions` deprecation allowlist; pass `only_domains = []` to emit all domains
/// or pass a custom list of domain names.
function generate_baml_protocol(
    browser_pdl_path: string,
    js_pdl_path: string,
    only_domains: string[]? = null,
    experimental: bool = true,
    deprecated: bool = false,
) -> map<string, string> throws root.pdl.PdlError | baml.errors.Io {
    let gen = _configured_baml_generator(only_domains, experimental, deprecated);
    gen.generate_files([js_pdl_path, browser_pdl_path])
}

/// Generate a single self-contained BAML source string from `browser_protocol.pdl`
/// and `js_protocol.pdl` (types domain-prefixed in the `root` namespace).
function generate_baml_protocol_single_file(
    browser_pdl_path: string,
    js_pdl_path: string,
    only_domains: string[]? = null,
    experimental: bool = true,
    deprecated: bool = false,
) -> string throws root.pdl.PdlError | baml.errors.Io {
    let gen = _configured_baml_generator(only_domains, experimental, deprecated);
    gen.generate_single_file([js_pdl_path, browser_pdl_path])
}

/// Generate a multi-file BAML `cdp_protocol` package directly from raw `.pdl` text.
function generate_baml_from_pdl(
    pdl_source: string,
    protocol_name: string = "protocol",
    experimental: bool = true,
    deprecated: bool = false,
) -> map<string, string> throws root.pdl.PdlError {
    let proto = root.pdl.parser.parse_pdl(pdl_source);
    let gen = root.build.BamlGenerator.default()
        .experimental(experimental)
        .deprecated(deprecated);
    gen.generate_files_from_protocols([proto], [protocol_name])
}

/// Generate and write all `cdp_protocol` `.baml` files into `out_dir` (e.g. `packages/cdp_protocol/baml_src`).
function write_baml_protocol(
    browser_pdl_path: string,
    js_pdl_path: string,
    out_dir: string,
    only_domains: string[]? = null,
    experimental: bool = true,
    deprecated: bool = false,
) -> string[] throws root.pdl.PdlError | baml.errors.Io {
    let gen = _configured_baml_generator(only_domains, experimental, deprecated);
    gen.write_to_dir([js_pdl_path, browser_pdl_path], out_dir)
}
