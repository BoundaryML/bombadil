/// Syntax error(s) encountered while parsing a TypeScript declaration file.
class DtsParseError {
    diagnostics: string[],

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `parse error(s):\n\n${self.diagnostics.join("\n")}`
        }
    }
}

/// Semantic error(s) encountered while validating a TypeScript declaration file.
class DtsSemanticError {
    diagnostics: string[],

    implements baml.ToString {
        function to_string(self) -> string throws never {
            `semantic error(s):\n\n${self.diagnostics.join("\n")}`
        }
    }
}

/// Unsupported TypeScript export construct encountered in a declaration file.
class DtsUnsupportedError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

type DtsError = DtsParseError | DtsSemanticError | DtsUnsupportedError;

/// A single extracted exported declaration from a `.d.ts` module.
class ParsedDeclaration {
    /// Exported symbol name, or `null` for a default export.
    name: string?,
    /// Raw leading comment body text (without outer `//` or `/* */`), or `null` if undocumented.
    raw_comment: string?,
    /// TypeScript declaration code rendered via OXC codegen (with `declare` stripped).
    code: string,
}

/// A `export { ... } from "specifier"` re-export clause.
class Reexport {
    specifier: string,
    identifiers: string[],
}

/// Extracted exports, reexports, imports, type references, and traversal warnings from a `.d.ts` file.
class ParsedModule {
    declarations: ParsedDeclaration[],
    reexports: Reexport[],
    imported_names: string[],
    referenced_names: string[],
    warnings: string[],
}

/// Parse a TypeScript declaration (`.d.ts`) source string using OXC, run semantic analysis,
/// traverse top-level exports and type references, and render each exported declaration.
rust function parse_dts(source_text: string) -> ParsedModule
    throws DtsParseError | DtsSemanticError | DtsUnsupportedError
