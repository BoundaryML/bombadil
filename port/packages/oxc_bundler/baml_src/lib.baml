/// Category of failure during module resolution or TypeScript/JavaScript bundling.
enum BundleErrorKind {
    ParseError,
    SemanticError,
    ResolutionError,
    ConflictingImportTypes,
    IoError,
    InvalidUtf8,
    InvalidJson,
    InvalidImport,
}

/// Typed error thrown by the OXC module resolver and bundler.
class BundleError {
    kind: BundleErrorKind,
    message: string,
}

/// Origin of a resolved module specifier.
enum ModuleKind {
    Embedded,
    OnDisk,
    BrowserStub,
}

/// Result of resolving a module specifier relative to a base directory.
class ResolvedModule {
    kind: ModuleKind,
    specifier: string,
    path: string?,
}

/// Result of bundling a TypeScript or JavaScript specification into a single IIFE script.
class BundledSpecification {
    code: string,
    entry_key: string,
    modules: string[],
}

/// Bundles `specifier` resolved from `base_dir` into a standalone CommonJS-style IIFE string.
rust function bundle(base_dir: string, specifier: string) -> string throws BundleError

/// Bundles `specifier` resolved from `base_dir`, returning code along with entry and module keys.
rust function bundle_specification(base_dir: string, specifier: string) -> BundledSpecification
    throws BundleError

/// Bundles a TypeScript/JavaScript specification given a direct path to its entry file.
rust function bundle_entry_file(entry_path: string) -> BundledSpecification throws BundleError

/// Resolves a module specifier relative to `base_dir` (supporting `@antithesishq/bombadil` stdlib,
/// on-disk files, `node_modules`, and `browser` field stubs).
rust function resolve_specifier(base_dir: string, specifier: string) -> ResolvedModule
    throws BundleError

/// Reads the embedded TypeScript source of an `@antithesishq/bombadil` stdlib module.
rust function read_embedded_stdlib(specifier: string) -> string throws BundleError

/// Lists all relative `.ts` paths embedded in the `@antithesishq/bombadil` specification stdlib.
rust function list_embedded_stdlib() -> string[]
