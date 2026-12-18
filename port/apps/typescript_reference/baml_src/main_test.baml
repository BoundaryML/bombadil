/// Helper to locate the Bombadil repository's `lib/` directory regardless of working directory.
function find_repo_lib_dir() -> string throws baml.errors.Io {
    let dir = baml.sys.current_dir();
    while (true) {
        let candidate = baml.path.join([dir, "lib"]);
        let marker = baml.path.join([candidate, "typescript-reference", "test", "modules"]);
        if (baml.fs.exists(marker)) {
            return baml.fs.canonicalize(candidate);
        }
        let parent = baml.path.parent(dir) ?? break;
        if (parent == dir) {
            break;
        }
        dir = parent;
    }
    throw baml.errors.Io {
        message: "could not locate bombadil lib/ directory",
    };
}

/// Strip insta's YAML frontmatter (`---\n...\n---\n`) from a `.snap` file.
function strip_insta_header(snap_contents: string) -> string throws baml.errors.InvalidArgument {
    let marker = "\n---\n";
    let idx = snap_contents.index_of(marker)
        ?? throw baml.errors.InvalidArgument {
            message: "missing insta frontmatter separator",
        };
    snap_contents.slice(idx + marker.length(), snap_contents.length())
}

/// Build a temporary `@antithesishq/bombadil` package.json pointing to the real
/// specification `.ts` files in `lib/bombadil/src/specification/`.
function write_real_bombadil_package_json(dir: string, lib_dir: string) -> void
    throws baml.errors.Io | baml.json.SerializationError
{
    let spec_dir = baml.path.join([lib_dir, "bombadil", "src", "specification"]);
    let exports_map: map<string, map<string, string>> = {
        ".": { "types": baml.path.join([spec_dir, "index.ts"]) },
        "./internal": { "types": baml.path.join([spec_dir, "internal.ts"]) },
        "./actions": { "types": baml.path.join([spec_dir, "actions.ts"]) },
        "./browser": { "types": baml.path.join([spec_dir, "browser", "index.ts"]) },
        "./browser/defaults": {
            "types": baml.path.join([spec_dir, "browser", "defaults.ts"]),
        },
        "./browser/defaults/properties": {
            "types": baml.path.join([spec_dir, "browser", "defaults", "properties.ts"]),
        },
        "./terminal": { "types": baml.path.join([spec_dir, "terminal", "index.ts"]) },
        "./terminal/defaults": {
            "types": baml.path.join([spec_dir, "terminal", "defaults.ts"]),
        },
        "./terminal/defaults/actions": {
            "types": baml.path.join([spec_dir, "terminal", "defaults", "actions.ts"]),
        },
        "./terminal/defaults/properties": {
            "types": baml.path.join([spec_dir, "terminal", "defaults", "properties.ts"]),
        },
    };
    let pkg_json = baml.json.stringify(
        {
            "name": "@antithesishq/bombadil",
            "version": "0.8.1",
            "exports": exports_map,
        },
        indent = 2,
    );
    baml.fs.write(baml.path.join([dir, "package.json"]), pkg_json);
}

testset "snapshot and real package parity" {
    test "exact snapshot parity on lib/typescript-reference/test/modules" {
        let lib_dir = find_repo_lib_dir();
        let modules_dir = baml.path.join([lib_dir, "typescript-reference", "test", "modules"]);
        let snap_path = baml.path.join([
            lib_dir,
            "typescript-reference",
            "src",
            "snapshots",
            "typescript_reference__tests__.snap",
        ]);

        let exported_modules = ExportedModules.build(modules_dir, "foo");
        assert.equal(exported_modules.by_specifier.keys().collect(), [
            "@example/test",
            "@example/test/foo",
        ]);
        assert.equal(exported_modules.excluded, []);

        let output = generate_reference(exported_modules);
        let expected_body = strip_insta_header(baml.fs.read(snap_path));
        assert.equal(output, `${expected_body}\n`)
    }

    test "exact parity on real @antithesishq/bombadil browser specification modules" {
        let lib_dir = find_repo_lib_dir();
        let tmp = baml.fs.make_temp_dir("tsref_browser_");
        defer {
            baml.fs.remove_dir_all(tmp) catch (_) {
                baml.errors.Io => {},
            };
        }
        write_real_bombadil_package_json(tmp, lib_dir);

        let exported = ExportedModules.build(tmp, "browser");
        assert.equal(exported.by_specifier.keys().collect(), [
            "@antithesishq/bombadil",
            "@antithesishq/bombadil/actions",
            "@antithesishq/bombadil/browser",
            "@antithesishq/bombadil/browser/defaults",
            "@antithesishq/bombadil/browser/defaults/properties",
        ]);
        assert.equal(exported.excluded, [
            "./internal",
            "./terminal",
            "./terminal/defaults",
            "./terminal/defaults/actions",
            "./terminal/defaults/properties",
        ]);

        let output = generate_reference(exported);
        assert.equal(output.byte_length(), 28769);
        assert.contains(output, "### @antithesishq/bombadil\n\n");
        assert.contains(output, "### @antithesishq/bombadil/actions\n\n");
        assert.contains(output, "### @antithesishq/bombadil/browser\n\n");
        assert.contains(output, "### @antithesishq/bombadil/browser/defaults\n\n");
        assert.contains(
            output,
            "### @antithesishq/bombadil/browser/defaults/properties\n\n",
        );
        assert.is_true(!output.includes("### @antithesishq/bombadil/terminal"));
        assert.is_true(!output.includes("### @antithesishq/bombadil/internal"));
        assert.contains(output, "##### CustomAction\n\n");
        assert.contains(
            output,
            "Identifies a custom action and provides it with its arguments.",
        );
        assert.contains(output, "##### registerCustomAction\n\n");
        assert.contains(output, "##### State\n\n");
        assert.contains(
            output,
            `export { Cell, JSON, StateKeyBehavior, TimeUnit } from "@antithesishq/bombadil/internal";`,
        );
        assert.contains(
            output,
            `export { ActionGenerator, Tree } from "@antithesishq/bombadil/actions";`,
        )
    }

    test "exact parity on real @antithesishq/bombadil terminal specification modules and global.d.ts" {
        let lib_dir = find_repo_lib_dir();
        let tmp = baml.fs.make_temp_dir("tsref_terminal_");
        defer {
            baml.fs.remove_dir_all(tmp) catch (_) {
                baml.errors.Io => {},
            };
        }
        write_real_bombadil_package_json(tmp, lib_dir);

        let exported = ExportedModules.build(tmp, "terminal");
        assert.equal(exported.by_specifier.keys().collect(), [
            "@antithesishq/bombadil",
            "@antithesishq/bombadil/actions",
            "@antithesishq/bombadil/terminal",
            "@antithesishq/bombadil/terminal/defaults",
            "@antithesishq/bombadil/terminal/defaults/actions",
            "@antithesishq/bombadil/terminal/defaults/properties",
        ]);
        assert.equal(exported.excluded, [
            "./browser",
            "./browser/defaults",
            "./browser/defaults/properties",
            "./internal",
        ]);

        let output = generate_reference(exported);
        assert.equal(output.byte_length(), 24911);
        assert.contains(output, "### @antithesishq/bombadil/terminal\n\n");
        assert.is_true(!output.includes("### @antithesishq/bombadil/browser"));
        // Merged `enum Attributes` + `namespace Attributes` appear under one heading in source order.
        assert.contains(output, "##### Attributes\n\n");
        assert.contains(output, "enum Attributes {");
        assert.contains(output, "namespace Attributes {");
        let enum_idx = output.index_of("enum Attributes {") ?? -1;
        let ns_idx = output.index_of("namespace Attributes {") ?? -1;
        assert.is_true(enum_idx > 0 && ns_idx > enum_idx);

        // Real ambient `global.d.ts` has no exports and imports `Runtime`.
        let global_dts = baml.fs.read(
            baml.path.join([lib_dir, "bombadil", "src", "specification", "global.d.ts"]),
        );
        let global_mod = Module.extract(global_dts);
        assert.equal(global_mod.defaults.length(), 0);
        assert.equal(global_mod.by_name.length(), 0);
        assert.equal(global_mod.reexports.length(), 0);
        assert.equal(global_mod.imported_names, ["Runtime"]);
        assert.equal(
            global_mod.render("@antithesishq/bombadil/global"),
            "### @antithesishq/bombadil/global\n\n",
        )
    }

    test "real raw .ts destructuring inside exported const throws DtsUnsupportedError" {
        let lib_dir = find_repo_lib_dir();
        let actions_src = baml.fs.read(baml.path.join([
            lib_dir,
            "bombadil",
            "src",
            "specification",
            "browser",
            "defaults",
            "actions.ts",
        ]));
        let err_msg = {
            let _ = parse_dts(actions_src);
            "unexpected success"
        } catch (e) {
            DtsUnsupportedError => e.to_string(),
            DtsParseError | DtsSemanticError => "wrong error",
        };
        assert.equal(err_msg, "variable declaration is missing name")
    }
}

testset "path resolution and driver filtering" {
    test "path_components, path_starts_with, and normalize_lexically" {
        assert.equal(path_components("."), ["."]);
        assert.equal(path_components("./"), ["."]);
        assert.equal(path_components("./actions"), [".", "actions"]);
        assert.equal(path_components("./browser/defaults/"), [
            ".",
            "browser",
            "defaults",
        ]);
        assert.equal(path_components("./a/./b"), [".", "a", "b"]);
        assert.equal(path_components("/a/b"), ["/", "a", "b"]);

        assert.is_true(path_starts_with("./browser", "./browser"));
        assert.is_true(path_starts_with("./browser/defaults", "./browser"));
        assert.is_true(!path_starts_with("./browser-extra", "./browser"));
        assert.is_true(!path_starts_with("./terminal", "./browser"));

        assert.equal(
            normalize_lexically("@example/test/./foo"),
            "@example/test/foo",
        );
        assert.equal(
            normalize_lexically("@antithesishq/bombadil/./browser/defaults"),
            "@antithesishq/bombadil/browser/defaults",
        );
        assert.equal(
            normalize_lexically("@example/test/a/../b"),
            "@example/test/b",
        );
        assert.equal(normalize_lexically("/a/b/../c/./d"), "/a/c/d");

        assert.equal(resolve_specifier("@pkg/x", ".", "./foo"), "@pkg/x");
        assert.equal(
            resolve_specifier("@pkg/x", "./actions", "./foo"),
            "@pkg/x/actions",
        );
        assert.equal(resolve_specifier("@pkg/x", "./foo", "./foo"), "@pkg/x/foo");
        assert.equal(
            resolve_specifier("@pkg/x", "./foo/sub", "./foo"),
            "@pkg/x/foo/sub",
        );
        assert.equal(resolve_specifier("@pkg/x", "./foobar", "./foo"), null);
        assert.equal(resolve_specifier("@pkg/x", "./internal", "./foo"), null)
    }
}

testset "declaration extraction and rendering" {
    test "all supported declaration kinds strip declare and preserve overload order" {
        let source = `
            // Default class doc.
            export default class DefaultBox {
              value: number;
            }
            // A class.
            export declare class Widget {
              id: string;
            }
            // An enum.
            export declare enum Mode {
              Fast = 0,
              Slow = 1,
            }
            // Overload 1.
            export declare function parse(input: string): number;
            // Overload 2.
            export declare function parse(input: number): string;
            // A type alias.
            export type Alias = Widget | Mode;
            // A namespace.
            export declare namespace Utils {
              export function helper(): void;
            }
        `;
        let mod = Module.extract(source);
        assert.equal(mod.defaults.length(), 1);
        assert.equal(mod.by_name.keys().collect(), [
            "Alias",
            "Mode",
            "Utils",
            "Widget",
            "parse",
        ]);
        assert.equal(mod.by_name["parse"].length(), 2);
        assert.equal(mod.undocumented_declarations().length(), 0);
        assert.equal(mod.internal_references(), []);

        let rendered = mod.render("@test/kinds");
        assert.is_true(!rendered.includes("declare "));
        assert.contains(rendered, "### Default export\n\nDefault class doc.\n\n");
        assert.contains(rendered, "class DefaultBox {");
        assert.contains(rendered, "class Widget {");
        assert.contains(rendered, "enum Mode {");
        assert.contains(rendered, "type Alias = Widget | Mode");
        assert.contains(rendered, "namespace Utils {");
        let ov1 = rendered.index_of("function parse(input: string): number;") ?? -1;
        let ov2 = rendered.index_of("function parse(input: number): string;") ?? -1;
        assert.is_true(ov1 > 0 && ov2 > ov1)
    }

    test "default interface export" {
        let source = `
            /**
             * Main contract.
             */
            export default interface Runner {
              run(): void;
            }
        `;
        let mod = Module.extract(source);
        assert.equal(mod.defaults.length(), 1);
        assert.equal(mod.by_name.length(), 0);
        let rendered = mod.render("@test/iface");
        assert.contains(rendered, "### Default export\n\nMain contract.\n\n");
        assert.contains(rendered, "interface Runner {\n  run(): void;\n}")
    }

    test "doc comment formatting and multi-declarator fallback comments" {
        assert.equal(format_doc_comment(" * Hello\n * World\n "), "Hello\nWorld");
        assert.equal(format_doc_comment(" Single line "), "Single line");
        assert.equal(
            format_doc_comment("\n  * First paragraph.\n  *\n  * Second paragraph.\n  "),
            "First paragraph.\n\nSecond paragraph.",
        );

        let source = `
            // Shared comment.
            export declare const /* first */ a: number, b: string;
        `;
        let mod = Module.extract(source);
        assert.equal(mod.by_name.keys().collect(), ["a", "b"]);
        let rendered = mod.render("@test/vars");
        assert.contains(rendered, "##### a\n\nfirst\n\n");
        assert.contains(rendered, "##### b\n\nShared comment.\n\n")
    }

    test "undocumented declarations and internal references tracking" {
        let source = `
            import { ImportedType } from "./dep";
            import DefaultDep from "./def";
            export { ReexportedType } from "./re";

            type Secret = number;
            type Hidden = string;
            export type Public = boolean;

            export default function entry(x: Secret): ImportedType;
            // Documented export.
            export declare function ok<T>(a: T, b: DefaultDep, c: ReexportedType, d: Public): void;
            export declare function undoc(h: Hidden): void;
        `;
        let mod = Module.extract(source);
        let undocumented = mod.undocumented_declarations();
        assert.equal(undocumented.map((d) -> { d.name ?? "default export" }), [
            "default export",
            "Public",
            "undoc",
        ]);
        assert.equal(mod.internal_references(), ["Hidden", "Secret"])
    }

    test "traversal warnings for renamed reexports" {
        let source = `
            export { foo as bar } from "./other";
        `;
        let mod = Module.extract(source);
        assert.equal(mod.reexports.length(), 1);
        assert.equal(mod.reexports[0].specifier, "./other");
        assert.equal(mod.reexports[0].identifiers, ["foo"]);
        assert.is_true(
            mod.warnings.some((w) -> { w.includes("ignoring renamed reexport") }),
        );
        assert.is_true(
            mod.warnings.some((w) -> { w.includes("ignoring renamed export") }),
        )
    }
}

testset "error handling" {
    test "parse, semantic, and unsupported construct errors" {
        let parse_err = {
            let _ = parse_dts("export function ((((");
            "unexpected success"
        } catch (e) {
            DtsParseError => e.to_string(),
            DtsSemanticError | DtsUnsupportedError => "wrong error",
        };
        assert.is_true(parse_err.starts_with("parse error(s):\n\n"));

        let sem_err = {
            let _ = parse_dts("export const x: number; export const x: string;");
            "unexpected success"
        } catch (e) {
            DtsSemanticError => e.to_string(),
            DtsParseError | DtsUnsupportedError => "wrong error",
        };
        assert.is_true(sem_err.starts_with("semantic error(s):\n\n"));

        let bare_err = {
            let _ = parse_dts("const a: number; export { a };");
            "unexpected success"
        } catch (e) {
            DtsUnsupportedError => e.to_string(),
            DtsParseError | DtsSemanticError => "wrong error",
        };
        assert.equal(bare_err, "bare exports not supported yet");

        let default_expr_err = {
            let _ = parse_dts("export default 42;");
            "unexpected success"
        } catch (e) {
            DtsUnsupportedError => e.to_string(),
            DtsParseError | DtsSemanticError => "wrong error",
        };
        assert.is_true(
            default_expr_err.starts_with("no support for default-exported expressions:"),
        )
    }

    test "package.json, export resolution, and module read errors" {
        let tmp = baml.fs.make_temp_dir("tsref_err_");
        defer {
            baml.fs.remove_dir_all(tmp) catch (_) {
                baml.errors.Io => {},
            };
        }

        // Missing package.json -> PackageJsonError
        let missing_pkg = {
            let _ = ExportedModules.build(tmp, "browser");
            "unexpected success"
        } catch (e) {
            PackageJsonError => e.to_string(),
            ExportResolutionError => "wrong",
        };
        assert.is_true(missing_pkg.includes("package.json"));

        // Invalid JSON -> PackageJsonError
        baml.fs.write(baml.path.join([tmp, "package.json"]), "{not json");
        let bad_json = {
            let _ = ExportedModules.build(tmp, "browser");
            "unexpected success"
        } catch (e) {
            PackageJsonError => e.to_string(),
            ExportResolutionError => "wrong",
        };
        assert.is_true(bad_json.includes("package.json"));

        // Missing target .d.ts -> ExportResolutionError (even if excluded by driver filter)
        baml.fs.write(
            baml.path.join([tmp, "package.json"]),
            `{"name":"@test/pkg","exports":{"./other":{"types":"./missing.d.ts"}}}`,
        );
        let missing_dts = {
            let _ = ExportedModules.build(tmp, "browser");
            "unexpected success"
        } catch (e) {
            ExportResolutionError => e.to_string(),
            PackageJsonError => "wrong",
        };
        assert.is_true(missing_dts.includes("missing.d.ts"));

        // Unreadable module path in generate_reference -> ModuleReadError
        let fake_modules = ExportedModules {
            by_specifier: {
                "@test/pkg": ExportedModule {
                    specifier: "@test/pkg",
                    path: baml.path.join([tmp, "does_not_exist.d.ts"]),
                },
            },
            excluded: [],
        };
        let read_err = generate_reference(fake_modules) catch (e) {
            ModuleReadError => e.to_string(),
            DtsParseError | DtsSemanticError | DtsUnsupportedError => "wrong",
        };
        assert.is_true(read_err.includes("does_not_exist.d.ts"))
    }
}

testset "CLI argument parsing" {
    test "parses --package-root and --driver options and handles help and missing args" {
        let cli = Cli.try_parse_from([
            "typescript-reference",
            "--package-root",
            "/tmp/pkg",
            "--driver",
            "browser",
        ]);
        assert.equal(cli.package_root, "/tmp/pkg");
        assert.equal(cli.driver, "browser");

        let cli_eq = Cli.try_parse_from([
            "typescript-reference",
            "--package-root=/tmp/pkg2",
            "--driver=terminal",
        ]);
        assert.equal(cli_eq.package_root, "/tmp/pkg2");
        assert.equal(cli_eq.driver, "terminal");

        let missing_err = {
            let _ = Cli.try_parse_from(["typescript-reference", "--package-root", "/tmp/pkg"]);
            null
        } catch (e) {
            clap.ParseError => e,
            baml.errors.InvalidArgument => null,
        };
        assert.not_null(missing_err);
        if let err: clap.ParseError = missing_err {
            assert.equal(err.kind, clap.ParseErrorKind.MissingRequiredArgument);
            assert.equal(err.exit_code(), 2);
            assert.is_true(err.use_stderr());
        }

        let help_err = {
            let _ = Cli.try_parse_from(["typescript-reference", "--help"]);
            null
        } catch (e) {
            clap.ParseError => e,
            baml.errors.InvalidArgument => null,
        };
        assert.not_null(help_err);
        if let err: clap.ParseError = help_err {
            assert.equal(err.kind, clap.ParseErrorKind.DisplayHelp);
            assert.equal(err.exit_code(), 0);
            assert.is_true(!err.use_stderr());
            assert.contains(err.message, "typescript-reference");
            assert.contains(err.message, "--package-root");
            assert.contains(err.message, "--driver");
        }
    }
}
