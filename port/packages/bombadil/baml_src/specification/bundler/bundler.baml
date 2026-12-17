// Module bundler and resolver wrappers over `oxc_bundler`.
// Re-exports `oxc_bundler` types and provides `SpecificationError`-typed helpers.

type BundleError = oxc_bundler.BundleError;

type BundleErrorKind = oxc_bundler.BundleErrorKind;

type BundledSpecification = oxc_bundler.BundledSpecification;

type ModuleKind = oxc_bundler.ModuleKind;

type ResolvedModule = oxc_bundler.ResolvedModule;

/// Bundles `specifier` resolved from `base_dir` into a standalone IIFE script string.
function bundle(base_dir: string, specifier: string) -> string
    throws root.specification.result.SpecificationError
{
    oxc_bundler.bundle(base_dir, specifier) catch (e) {
        let be: oxc_bundler.BundleError =>
            throw root.specification.result.SpecificationError.from_bundle_error(be),
    }
}

/// Bundles `specifier` resolved from `base_dir`, returning code along with entry and module keys.
function bundle_specification(base_dir: string, specifier: string) -> BundledSpecification
    throws root.specification.result.SpecificationError
{
    oxc_bundler.bundle_specification(base_dir, specifier) catch (e) {
        let be: oxc_bundler.BundleError =>
            throw root.specification.result.SpecificationError.from_bundle_error(be),
    }
}

/// Bundles a TypeScript/JavaScript specification given a direct path to its entry file.
function bundle_entry_file(entry_path: string) -> BundledSpecification
    throws root.specification.result.SpecificationError
{
    oxc_bundler.bundle_entry_file(entry_path) catch (e) {
        let be: oxc_bundler.BundleError =>
            throw root.specification.result.SpecificationError.from_bundle_error(be),
    }
}

/// Writes inline TypeScript/JavaScript `source` to a temporary `.ts` file, bundles it,
/// and cleans up the temporary directory.
function bundle_source(source: string) -> string
    throws root.specification.result.SpecificationError
{
    let temp_dir = baml.fs.make_temp_dir("bombadil-spec-") catch (e) {
        let io: baml.errors.Io =>
            throw root.specification.result.SpecificationError.from_io_error(io),
        let ia: baml.errors.InvalidArgument =>
            throw root.specification.result.SpecificationError.other(ia.message),
    };
    defer {
        baml.fs.remove_dir_all(temp_dir) catch (e) {
            baml.errors.Io => null,
        };
    }

    let entry_path = `${temp_dir}/spec.ts`;
    baml.fs.write(entry_path, source) catch (e) {
        let io: baml.errors.Io =>
            throw root.specification.result.SpecificationError.from_io_error(io),
    };
    bundle(".", entry_path)
}

/// Resolves a module specifier relative to `base_dir`.
function resolve_specifier(base_dir: string, specifier: string) -> ResolvedModule
    throws root.specification.result.SpecificationError
{
    oxc_bundler.resolve_specifier(base_dir, specifier) catch (e) {
        let be: oxc_bundler.BundleError =>
            throw root.specification.result.SpecificationError.from_bundle_error(be),
    }
}

/// Reads the embedded TypeScript source of an `@antithesishq/bombadil` stdlib module.
function read_embedded_stdlib(specifier: string) -> string
    throws root.specification.result.SpecificationError
{
    oxc_bundler.read_embedded_stdlib(specifier) catch (e) {
        let be: oxc_bundler.BundleError =>
            throw root.specification.result.SpecificationError.from_bundle_error(be),
    }
}

/// Lists all relative `.ts` paths embedded in the `@antithesishq/bombadil` specification stdlib.
function list_embedded_stdlib() -> string[] throws never {
    oxc_bundler.list_embedded_stdlib()
}

testset "bundler" {
    test "embedded_stdlib_and_bundle_source" {
        let files = list_embedded_stdlib();
        assert.is_true(files.length() > 0);
        let index_src = read_embedded_stdlib("@antithesishq/bombadil");
        assert.is_true(index_src.length() > 0);

        let resolved = resolve_specifier(".", "@antithesishq/bombadil");
        assert.equal(resolved.kind, oxc_bundler.ModuleKind.Embedded);

        let bundled = bundle_source(`
            import { always, actions } from "@antithesishq/bombadil";
            export const _actions = actions(() => []);
            export const ok = always(() => true);
        `);
        assert.is_true(bundled.includes("__bombadilRequire"));

        let err_kind: root.specification.result.SpecificationErrorKind? = {
            bundle_source(`export const broken = (`);
            null
        } catch (e) {
            let se: root.specification.result.SpecificationError => se.kind,
        };
        assert.equal(
            err_kind,
            root.specification.result.SpecificationErrorKind.TranspilationError,
        )
    }
}
