// Matches one or more ASCII whitespace characters (used to split `include <name>` lines).
const _RE_WHITESPACE: baml.regex.Regex = baml.regex.new(`\\s+`) catch (e) {
    baml.regex.Error => baml.sys.panic(`invalid whitespace regex: ${e.message}`),
};

function _strip_license_header(content: string, name: string) -> string throws root.pdl.PdlError {
    let normalized = content.replace_all("\r\n", "\n");
    let sep_idx = normalized.index_of("\n\n")
        ?? throw root.pdl.PdlError.new(`Failed to split license header from file ${name}`);
    normalized.slice(sep_idx + 2, normalized.length())
}

/// PDL files can contain `include` statements referencing other PDL files.
/// Resolves all `include` directives relative to `path`'s parent directory,
/// stripping each included file's license header before concatenating.
function resolve_pdl(path: string, input: string) -> string throws root.pdl.PdlError {
    let dir =
        baml.path.parent(path) ?? throw root.pdl.PdlError.new("Failed to get parent directory");

    let parts: string[] = [];
    for (let line in input.lines()) {
        if (line.starts_with("include")) {
            let tokens = _RE_WHITESPACE.split(line.trim());
            let name = tokens.at(1)
                ?? throw root.pdl.PdlError.new("Failed to get file name from include statement");
            let full_path = baml.path.join([dir, name]);
            let content = baml.fs.read(full_path) catch (e) {
                baml.errors.Io | baml.errors.ParseError =>
                    throw root.pdl.PdlError.new(`Failed to read file ${name}: ${e.to_string()}`),
            };
            parts.push(_strip_license_header(content, name));
        } else {
            parts.push(line);
        }
    }
    `${parts.join("\n")}\n`
}
