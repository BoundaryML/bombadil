/// Markdown reference generator for Bombadil's TypeScript package modules.
///
/// Faithfully ports `lib/typescript-reference`: resolves `package.json` exports
/// filtered by driver, parses `.d.ts` declarations via OXC (`parse_dts`), emits
/// undocumented-export and internal-reference diagnostics to stderr, and renders
/// Markdown sections.

const CODE_FENCE_OPEN: string = "```{.typescript .no-copy}";
const CODE_FENCE_CLOSE: string = "```";

/// Failed to read or parse `package.json`.
class PackageJsonError {
    path: string,
    reason: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `read "${self.path}" failed: ${self.reason}`
        }
    }
}

/// Failed to resolve an exported `.d.ts` path from `package.json`.
class ExportResolutionError {
    types_path: string,
    reason: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `resolving "${self.types_path}": ${self.reason}`
        }
    }
}

/// Failed to read a resolved `.d.ts` module file from disk.
class ModuleReadError {
    path: string,
    reason: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `read "${self.path}" failed: ${self.reason}`
        }
    }
}

type ReferenceError = PackageJsonError | ExportResolutionError | ModuleReadError | DtsError;

/// Single entry inside `package.json`'s `exports` map.
class JsExport {
    types: string,
}

/// Subset of `package.json` needed to discover exported TypeScript declaration modules.
class JsPackage {
    name: string,
    exports: map<string, JsExport>,
}

/// A resolved TypeScript module selected for reference generation.
class ExportedModule {
    specifier: string,
    path: string,
}

/// Collection of exported TypeScript modules ordered lexicographically by specifier.
class ExportedModules {
    by_specifier: map<string, ExportedModule>,
    excluded: string[],

    /// Load `package.json` under `package_root`, resolve export target paths, and
    /// filter subpaths to `.`, `./actions`, and `./<driver>` (or subpaths under it).
    function build(package_root: string, driver: string) -> ExportedModules
        throws PackageJsonError | ExportResolutionError
    {
        let package_json_path = baml.path.join([package_root, "package.json"]);
        let raw_json = baml.fs.read(package_json_path) catch (e) {
            baml.errors.Io | baml.errors.ParseError => throw PackageJsonError {
                path: package_json_path,
                reason: e.to_string(),
            },
        };
        let pkg = baml.json.decode<JsPackage>(raw_json) catch (e) {
            baml.json.ParseError | baml.json.DecodeError => throw PackageJsonError {
                path: package_json_path,
                reason: e.to_string(),
            },
        };

        let driver_prefix = `./${driver}`;
        let sorted_subpaths = pkg.exports.keys().collect().sort_by_key((s) -> { s });
        let selected: ExportedModule[] = [];
        let excluded: string[] = [];

        for (let subpath in sorted_subpaths) {
            let target = pkg.exports[subpath];
            let candidate = baml.path.join([package_root, target.types]);
            let resolved = baml.fs.canonicalize(candidate) catch (e) {
                baml.errors.Io => throw ExportResolutionError {
                    types_path: target.types,
                    reason: e.to_string(),
                },
            };

            let specifier = resolve_specifier(pkg.name, subpath, driver_prefix);
            if let spec: string = specifier {
                selected.push(ExportedModule {
                    specifier: spec,
                    path: resolved,
                });
            } else {
                baml.io.eprintln(`exlucing module based on driver filter: ${subpath}`);
                excluded.push(subpath);
            }
        }

        selected.sort_by_key((m) -> { m.specifier });
        let by_specifier: map<string, ExportedModule> = {};
        for (let module in selected) {
            by_specifier.set(module.specifier, module);
        }

        ExportedModules {
            by_specifier: by_specifier,
            excluded: excluded,
        }
    }
}

/// Extracted declarations, reexports, imports, and references for a single TypeScript module.
class Module {
    by_name: map<string, ParsedDeclaration[]>,
    defaults: ParsedDeclaration[],
    reexports: Reexport[],
    imported_names: string[],
    referenced_names: string[],
    warnings: string[],

    /// Group a `ParsedModule` into default exports and lexicographically sorted named exports.
    function from_parsed(parsed: ParsedModule) -> Module throws never {
        let defaults: ParsedDeclaration[] = [];
        let named: ParsedDeclaration[] = [];
        for (let decl in parsed.declarations) {
            if (decl.name == null) {
                defaults.push(decl);
            } else {
                named.push(decl);
            }
        }
        named.sort_by_key((d) -> { d.name ?? "" });

        let by_name: map<string, ParsedDeclaration[]> = {};
        for (let decl in named) {
            if let name: string = decl.name {
                by_name.get_or_insert(name, []).push(decl);
            }
        }

        Module {
            by_name: by_name,
            defaults: defaults,
            reexports: parsed.reexports,
            imported_names: parsed.imported_names,
            referenced_names: parsed.referenced_names,
            warnings: parsed.warnings,
        }
    }

    /// Parse a `.d.ts` source string via OXC and construct a `Module`.
    function extract(source_text: string) -> Module throws DtsError {
        Module.from_parsed(parse_dts(source_text))
    }

    /// Exported declarations that have no leading doc comment (defaults first, then sorted named exports).
    function undocumented_declarations(self) -> ParsedDeclaration[] throws never {
        let named_undoc = self.by_name.values().collect().flat_map((decls) -> {
            decls.filter((d) -> { d.raw_comment == null })
        });
        [
            ...self.defaults.filter((d) -> { d.raw_comment == null }),
            ...named_undoc,
        ]
    }

    /// Root-scope identifiers referenced by exported declarations that are neither exported,
    /// imported, nor reexported by this module.
    function internal_references(self) -> string[] throws never {
        self.referenced_names.filter((ident) -> {
            !self.by_name.has(ident)
                && !self.imported_names.includes(ident)
                && !self.reexports.some((r) -> { r.identifiers.includes(ident) })
        })
    }

    /// Render this module's Markdown reference section under `specifier`.
    function render(self, specifier: string) -> string throws never {
        let parts: string[] = [`### ${specifier}\n\n`];
        if (self.defaults.length() > 0) {
            parts.push(
                `### Default export\n\n${self.defaults.map(render_declaration).join("")}`,
            );
        }
        if (self.by_name.length() > 0) {
            parts.push("#### Exports\n\n");
            for (let entry in self.by_name.entries()) {
                let body = entry.1.map(render_declaration).join("");
                parts.push(`##### ${entry.0}\n\n${body}`);
            }
        }
        if (self.reexports.length() > 0) {
            let body = self.reexports
                .map((reexport) -> {
                    let names = reexport.identifiers.join(", ");
                    let quoted = quote_string(reexport.specifier);
                    `${CODE_FENCE_OPEN}\nexport { ${names} } from ${quoted};\n${CODE_FENCE_CLOSE}\n`
                })
                .join("");
            parts.push(`#### Reexports\n\n${body}`);
        }
        parts.join("")
    }
}

/// Build the `clap.Command` definition for `typescript-reference`.
function cli_command() -> clap.Command throws never {
    clap.Command.new("typescript-reference")
        .arg(
            clap.Arg.new("package-root")
                .long("package-root")
                .required(true),
        )
        .arg(clap.Arg.new("driver").long("driver").required(true))
}

/// Parsed CLI options for `typescript-reference`.
class Cli {
    package_root: string,
    driver: string,

    function from_matches(matches: clap.ArgMatches) -> Cli throws baml.errors.InvalidArgument {
        Cli {
            package_root: matches.get_one_required("package-root"),
            driver: matches.get_one_required("driver"),
        }
    }

    function try_parse_from(args: string[]) -> Cli
        throws clap.ParseError | baml.errors.InvalidArgument
    {
        Cli.from_matches(cli_command().try_get_matches_from(args))
    }

    function parse() -> Cli throws baml.errors.InvalidArgument {
        Cli.from_matches(cli_command().get_matches())
    }
}

/// Split a POSIX path into normalized components matching Rust's `std::path::Path::components`.
function path_components(path: string) -> string[] throws never {
    let components: string[] = [];
    if (path.starts_with("/")) {
        components.push("/");
    } else if (path == "." || path.starts_with("./")) {
        components.push(".");
    }
    for (let segment in path.split("/")) {
        if (segment != "" && segment != ".") {
            components.push(segment);
        }
    }
    components
}

/// Component-wise path prefix check matching Rust's `std::path::Path::starts_with`.
function path_starts_with(path: string, prefix: string) -> bool throws never {
    let path_parts = path_components(path);
    let prefix_parts = path_components(prefix);
    if (prefix_parts.length() > path_parts.length()) {
        return false;
    }
    let idx = 0;
    while (idx < prefix_parts.length()) {
        if (path_parts.at(idx) != prefix_parts.at(idx)) {
            return false;
        }
        idx += 1;
    }
    true
}

/// Lexically normalize `.` and `..` segments from a path without touching the filesystem.
function normalize_lexically(path: string) -> string throws never {
    let is_abs = path.starts_with("/");
    let out: string[] = [];
    for (let segment in path.split("/")) {
        if (segment == "" || segment == ".") {
            continue;
        }
        if (segment == "..") {
            let _ = out.pop();
        } else {
            out.push(segment);
        }
    }
    let joined = out.join("/");
    if (is_abs) {
        `/${joined}`
    } else {
        joined
    }
}

/// Compute the public module specifier for an export subpath, or `null` if excluded by `driver_prefix`.
function resolve_specifier(package_name: string, subpath: string, driver_prefix: string) -> string?
    throws never
{
    let comps = path_components(subpath);
    if (comps == ["."]) {
        return package_name;
    }
    if (comps == [".", "actions"] || path_starts_with(subpath, driver_prefix)) {
        return normalize_lexically(baml.path.join([package_name, subpath]));
    }
    null
}

/// Strip leading JSDoc `*` prefixes and surrounding whitespace from a raw comment body.
function format_doc_comment(raw_comment: string) -> string throws never {
    raw_comment
        .lines()
        .map((line) -> {
            let trimmed = line.trim_start();
            let stripped = if (trimmed.starts_with("*")) {
                trimmed.slice(1, trimmed.length())
            } else {
                trimmed
            };
            stripped.trim_start()
        })
        .join("\n")
        .trim()
}

/// Render a single declaration (optional doc comment + fenced TypeScript code block).
function render_declaration(declaration: ParsedDeclaration) -> string throws never {
    let doc = if let raw: string = declaration.raw_comment {
        `${format_doc_comment(raw)}\n\n`
    } else {
        ""
    };
    `${doc}${CODE_FENCE_OPEN}\n${declaration.code}\n${CODE_FENCE_CLOSE}\n\n`
}

/// Format a string as a double-quoted literal (matching Rust's `{:?}` for module specifiers).
function quote_string(s: string) -> string throws never {
    let escaped = s
        .replace_all("\\", "\\\\")
        .replace_all("\"", "\\\"")
        .replace_all("\n", "\\n")
        .replace_all("\r", "\\r")
        .replace_all("\t", "\\t");
    `"${escaped}"`
}

/// Emit stderr diagnostics for warnings, undocumented declarations, and internal references.
function report_module_diagnostics(specifier: string, module: Module) -> void throws never {
    for (let warning in module.warnings) {
        baml.io.eprintln(warning);
    }

    let undocumented = module.undocumented_declarations();
    if (undocumented.length() > 0) {
        let items = undocumented
            .map((decl) -> { `- ${decl.name ?? "default export"}` })
            .join("\n");
        baml.io.eprintln(
            `some exported declarations in ${specifier} are not documented:\n\n${items}\n`,
        );
    }

    let references = module.internal_references();
    if (references.length() > 0) {
        let items = references.map((ident) -> { `- ${ident}` }).join("\n");
        baml.io.eprintln(
            `some internal names in ${specifier} are referred to by exported declarations:\n\n${items}\n`,
        );
    }
}

/// Generate the full Markdown reference across all selected exported modules.
function generate_reference(exported_modules: ExportedModules) -> string
    throws ModuleReadError | DtsError
{
    let sections: string[] = [];
    for (let entry in exported_modules.by_specifier.entries()) {
        let specifier = entry.0;
        let exported = entry.1;
        let source_text = baml.fs.read(exported.path) catch (e) {
            baml.errors.Io | baml.errors.ParseError => throw ModuleReadError {
                path: exported.path,
                reason: e.to_string(),
            },
        };
        let module = Module.extract(source_text);
        report_module_diagnostics(specifier, module);
        sections.push(module.render(specifier));
    }
    sections.join("")
}

/// CLI entry point for `typescript-reference`.
function main() -> void throws ReferenceError | baml.errors.InvalidArgument {
    let cli = Cli.parse();
    let exported_modules = ExportedModules.build(cli.package_root, cli.driver);
    baml.io.print(generate_reference(exported_modules));
}
