function with_temp_project<T>(prefix: string, files: map<string, string>, run: (string) -> T) -> T {
    let dir = baml.fs.make_temp_dir(prefix);
    defer {
        baml.fs.remove_dir_all(dir);
    }
    for (let entry in files.entries()) {
        let rel_path = entry.0;
        let parts = rel_path.split("/");
        if (parts.length() > 1) {
            let parent = parts.slice(0, parts.length() - 1).join("/");
            baml.fs.mkdir(`${dir}/${parent}`, baml.fs.MkdirOptions { recursive: true });
        }
        baml.fs.write(`${dir}/${rel_path}`, entry.1);
    }
    run(dir)
}

function expect_bundle_error<T>(
    action: () -> T throws BundleError,
    expected: BundleErrorKind,
) -> BundleError {
    let err: BundleError? = null;
    action() catch (e) {
        BundleError => {
            err = e;
            null
        },
    };
    let captured = err ?? baml.sys.panic("expected BundleError to be thrown");
    assert.equal(captured.kind, expected);
    captured
}

testset "resolver" {
    test "resolves all embedded @antithesishq/bombadil stdlib paths" {
        let cases: (string, string)[] = [
            ("@antithesishq/bombadil", "index.ts"),
            ("@antithesishq/bombadil/actions", "actions.ts"),
            ("@antithesishq/bombadil/internal", "internal.ts"),
            ("@antithesishq/bombadil/browser", "browser/index.ts"),
            ("@antithesishq/bombadil/browser/dom", "browser/dom.ts"),
            (
                "@antithesishq/bombadil/browser/defaults",
                "browser/defaults.ts",
            ),
            (
                "@antithesishq/bombadil/browser/defaults/actions",
                "browser/defaults/actions.ts",
            ),
            (
                "@antithesishq/bombadil/browser/defaults/properties",
                "browser/defaults/properties.ts",
            ),
            (
                "@antithesishq/bombadil/browser/extras/resources",
                "browser/extras/resources.ts",
            ),
            ("@antithesishq/bombadil/terminal", "terminal/index.ts"),
            (
                "@antithesishq/bombadil/terminal/defaults",
                "terminal/defaults.ts",
            ),
            (
                "@antithesishq/bombadil/terminal/defaults/actions",
                "terminal/defaults/actions.ts",
            ),
            (
                "@antithesishq/bombadil/terminal/defaults/properties",
                "terminal/defaults/properties.ts",
            ),
            ("@antithesishq/bombadil/external", "external/index.ts"),
        ];
        for (let pair in cases) {
            let resolved = resolve_specifier(".", pair.0);
            assert.equal(resolved.kind, ModuleKind.Embedded);
            assert.equal(resolved.specifier, pair.0);
            assert.equal(resolved.path, pair.1);
        }
        assert.is_true(cases.length() == 14)
    }

    test "lists and reads embedded stdlib files" {
        let files = list_embedded_stdlib();
        assert.equal(files.length(), 15);
        assert.is_true(files.includes("index.ts"));
        assert.is_true(files.includes("browser/defaults/actions.ts"));
        assert.is_true(files.includes("terminal/index.ts"));
        assert.is_true(files.includes("external/index.ts"));

        let root_src = read_embedded_stdlib("@antithesishq/bombadil");
        assert.contains(root_src, "export function extract");
        let term_src = read_embedded_stdlib("@antithesishq/bombadil/terminal");
        assert.contains(term_src, "export enum Attributes");
        let ext_src = read_embedded_stdlib("@antithesishq/bombadil/external");
        assert.contains(ext_src, "export function integer");

        let err = expect_bundle_error(
            () -> { read_embedded_stdlib("not-bombadil") },
            BundleErrorKind.ResolutionError,
        );
        assert.contains(err.message, "not-bombadil")
    }

    test "fails on missing embedded stdlib subpath" {
        let err = expect_bundle_error(
            () -> { resolve_specifier(".", "@antithesishq/bombadil/does-not-exist") },
            BundleErrorKind.ResolutionError,
        );
        assert.contains(err.message, "embedded file not found")
    }

    test "resolves on-disk relative files and node_modules packages" {
        let files: map<string, string> = {
            "entry.ts": "export const x = 1;\n",
            "node_modules/my-pkg/package.json": `{"name":"my-pkg","main":"lib.js"}`,
            "node_modules/my-pkg/lib.js": "module.exports = { ok: true };\n",
        };
        with_temp_project("oxc-resolve-disk-", files, (dir) -> {
            let local = resolve_specifier(dir, "./entry.ts");
            assert.equal(local.kind, ModuleKind.OnDisk);
            assert.contains(local.path ?? "", "entry.ts");

            let pkg = resolve_specifier(dir, "my-pkg");
            assert.equal(pkg.kind, ModuleKind.OnDisk);
            assert.contains(pkg.path ?? "", "node_modules/my-pkg/lib.js");
        })
    }

    test "resolves package.json browser false alias as BrowserStub" {
        let files: map<string, string> = {
            "package.json": `{"name":"stub-test","browser":{"fs":false}}`,
            "index.ts": `import fs from "fs"; export const f = fs;`,
        };
        with_temp_project("oxc-resolve-stub-", files, (dir) -> {
            let resolved = resolve_specifier(dir, "fs");
            assert.equal(resolved.kind, ModuleKind.BrowserStub);
            assert.equal(resolved.specifier, "fs");
            assert.equal(resolved.path, null);

            let bundled = bundle_specification(dir, "./index.ts");
            assert.is_true(bundled.modules.includes("fs"));
            assert.contains(
                bundled.code,
                `modules["fs"] = function(module, exports, require)`,
            );
            assert.contains(bundled.code, "module.exports = {};");
        })
    }

    test "throws ResolutionError on missing on-disk module" {
        with_temp_project("oxc-resolve-missing-", {}, (dir) -> {
            let err = expect_bundle_error(
                () -> { resolve_specifier(dir, "./missing-file.ts") },
                BundleErrorKind.ResolutionError,
            );
            assert.is_true(err.message.length() > 0);
        })
    }
}

testset "bundler" {
    test "bundles multi-module ESM, CJS, node_modules, JSON, binary, and destructured exports" {
        let files: map<string, string> = {
            "index.ts": `
                import z, { x, foo as bar } from "./other.ts";
                import { incr } from "./subdirectory/shared.ts";
                import addFn, { multiply, MAGIC_NUMBER } from "test-lib";
                import file from "./file.txt";
                import data from "./data.json";
                import nspell from "nspell";

                export const y = incr(x + z + bar.bar);
                export const computed = multiply(addFn(1, 2), MAGIC_NUMBER);
                export * from "./other.ts";
                export const text = file;
                export const jsonx = data.x;
                export const spell = nspell;
            `,
            "other.ts": `
                import { incr } from "./subdirectory/shared.ts";
                import "@antithesishq/bombadil";

                export const x = 10;
                export default incr(20);
                export const foo = { bar: 30 };
                export const { x: y } = { x: 123 };
                export const [z = 0] = [1];
                export const [{ a: b = 1 }] = [{}];
            `,
            "subdirectory/shared.ts": `
                import { x } from "../other.ts";
                export function incr(n: number): number { return n + 1; }
                export const cyclic = x + 10;
            `,
            "file.txt": "this is a file\n",
            "data.json": `{"x": 123}`,
            "node_modules/test-lib/package.json": `{"name":"test-lib","main":"index.js"}`,
            "node_modules/test-lib/index.js": `
                import { double, PI } from "utils-lib";
                export default function add(a, b) { return a + b; }
                export function multiply(a, b) { return a * b; }
                export const MAGIC_NUMBER = double(21);
                export function getPi() { return PI; }
            `,
            "node_modules/utils-lib/package.json": `{"name":"utils-lib","main":"index.js"}`,
            "node_modules/utils-lib/index.js": `
                export function double(n) { return n * 2; }
                export const PI = 3.14159;
            `,
            "node_modules/nspell/package.json": `{"name":"nspell","main":"index.js"}`,
            "node_modules/nspell/index.js": `
                var isBuffer = require("is-buffer");
                module.exports = function nspell(v) { return isBuffer(v); };
            `,
            "node_modules/is-buffer/package.json": `{"name":"is-buffer","main":"index.js"}`,
            "node_modules/is-buffer/index.js": `
                module.exports = function isBuffer(o) { return o != null; };
            `,
        };
        with_temp_project("oxc-bundle-multi-", files, (dir) -> {
            let bundled = bundle_specification(dir, "./index.ts");
            assert.equal(bundled.entry_key, "./index.ts");
            assert.equal(bundled.code, bundle(dir, "./index.ts"));
            assert.is_true(bundled.modules.includes("./index.ts"));
            assert.is_true(bundled.modules.includes("./other.ts"));
            assert.is_true(bundled.modules.includes("./subdirectory/shared.ts"));
            assert.is_true(bundled.modules.includes("./data.json"));
            assert.is_true(bundled.modules.includes("./file.txt"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/actions"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/internal"));
            assert.contains(
                bundled.code,
                `Object.assign(module.exports, __bombadilRequire("./other.ts"))`,
            );
            assert.contains(bundled.code, `module.exports.default={"x":123};`);
            assert.contains(bundled.code, `new Uint8Array([116,104,105,115,`);
            assert.contains(
                bundled.code,
                `__bombadilRequire("./node_modules/is-buffer/index.js")`,
            );
            assert.contains(bundled.code, `module.exports.b = b;`);
            assert.contains(bundled.code, `return require("./index.ts");`);
        })
    }

    test "bundles CommonJS namespace and default imports with ESM interop" {
        let files: map<string, string> = {
            "cjs-test.ts": `
                import * as spell from "cjs-lib";
                import MyClass from "commonjs-pattern";

                export const result = spell.spell("hello");
                export const greeter = new MyClass("World");
                export const greeting = greeter.greet();
            `,
            "node_modules/cjs-lib/package.json": `{"name":"cjs-lib","main":"index.js"}`,
            "node_modules/cjs-lib/index.js": `
                module.exports = { spell: function(word) { return word.toUpperCase(); } };
                module.exports.default = module.exports;
            `,
            "node_modules/commonjs-pattern/package.json": `{"name":"commonjs-pattern","main":"index.js"}`,
            "node_modules/commonjs-pattern/index.js": `
                function MyClass(name) { this.name = name; }
                MyClass.prototype.greet = function() { return "Hello, " + this.name; };
                module.exports = MyClass;
            `,
        };
        with_temp_project("oxc-bundle-cjs-", files, (dir) -> {
            let code = bundle(dir, "./cjs-test.ts");
            assert.contains(
                code,
                `const spell = __bombadilRequire("./node_modules/cjs-lib/index.js");`,
            );
            assert.contains(
                code,
                `const { default: MyClass } = __bombadilRequire("./node_modules/commonjs-pattern/index.js");`,
            );
            assert.contains(
                code,
                `const result = __bombadilNamed("result", spell.spell("hello"));`,
            );
            assert.contains(
                code,
                `const greeting = __bombadilNamed("greeting", greeter.greet());`,
            );
            assert.contains(
                code,
                "if (!module.exports.__esModule && typeof module.exports.default === 'undefined')",
            );
        })
    }

    test "names only top-level const call bindings with __bombadilNamed" {
        let files: map<string, string> = { "naming-test.ts": `
            function make(value: number): number { return value; }
            const constCall = make(1);
            let letCall = make(2);
            var varCall = make(3);
            export const exportedCall = make(4);
            const notCall = 5;
            const { length } = String(make(6));
            function nested() {
              const inner = make(7);
              return inner;
            }
            export { constCall, letCall, varCall, notCall, length, nested };
        ` };
        with_temp_project("oxc-bundle-naming-", files, (dir) -> {
            let code = bundle(dir, "./naming-test.ts");
            assert.contains(
                code,
                `const constCall = __bombadilNamed("constCall", make(1));`,
            );
            assert.contains(
                code,
                `const exportedCall = __bombadilNamed("exportedCall", make(4));`,
            );
            assert.contains(code, "let letCall = make(2);");
            assert.contains(code, "var varCall = make(3);");
            assert.contains(code, "const notCall = 5;");
            assert.contains(code, "const { length } = String(make(6));");
            assert.contains(code, "const inner = make(7);");
            assert.is_true(!code.includes(`__bombadilNamed("inner"`));
            assert.is_true(!code.includes(`__bombadilNamed("letCall"`));
            assert.is_true(!code.includes(`__bombadilNamed("varCall"`));
        })
    }

    test "handles import attributes with text, json, and binary types" {
        let files: map<string, string> = {
            "import-attributes-test.ts": `
                import textData from "./file.txt" with { type: "text" };
                import jsonData from "./data.json" with { type: "json" };
                import binaryData from "./binary.dat" with { type: "binary" };

                export const textContent = textData;
                export const jsonContent = jsonData;
                export const binaryContent = binaryData;
            `,
            "file.txt": "this is a file\n",
            "data.json": `{"x":123}`,
            "binary.dat": "ABC",
        };
        with_temp_project("oxc-bundle-attrs-", files, (dir) -> {
            let code = bundle(dir, "./import-attributes-test.ts");
            assert.contains(code, `module.exports.default="this is a file\\n";`);
            assert.contains(code, `module.exports.default={"x":123};`);
            assert.contains(code, `new Uint8Array([65,66,67,])).buffer;`);
        })
    }

    test "rejects conflicting import types for the same asset" {
        let files: map<string, string> = {
            "same-file.ts": `
                import a from "./file.txt" with { type: "text" };
                import b from "./file.txt" with { type: "binary" };
                export { a, b };
            `,
            "cross-a.ts": `
                import a from "./file.txt" with { type: "text" };
                import { b } from "./cross-b.ts";
                export { a, b };
            `,
            "cross-b.ts": `
                import b from "./file.txt" with { type: "binary" };
                export { b };
            `,
            "file.txt": "hello\n",
        };
        with_temp_project("oxc-bundle-conflict-", files, (dir) -> {
            let err1 = expect_bundle_error(
                () -> { bundle(dir, "./same-file.ts") },
                BundleErrorKind.ConflictingImportTypes,
            );
            assert.contains(err1.message, "conflicting types");

            let err2 = expect_bundle_error(
                () -> { bundle(dir, "./cross-a.ts") },
                BundleErrorKind.ConflictingImportTypes,
            );
            assert.contains(err2.message, "conflicting types");
        })
    }

    test "bundles real TS spec importing @antithesishq/bombadil via bundle_entry_file" {
        let files: map<string, string> = { "spec.ts": `
            import { always, actions, extract, now } from "@antithesishq/bombadil";

            export const _actions = actions(() => []);
            const plain = extract((state: { count: number }) => state.count);
            const custom = extract((state: { count: number }) => state.count).named("custom_name");
            const doubled = plain.map((count) => count * 2);

            export const count_non_negative = always(() => now(() => doubled.current >= 0));
            export const custom_ok = always(() => custom.current >= 0);
        ` };
        with_temp_project("oxc-spec-core-", files, (dir) -> {
            let bundled = bundle_entry_file(`${dir}/spec.ts`);
            assert.equal(bundled.entry_key, "./spec.ts");
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/internal"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/actions"));
            assert.contains(
                bundled.code,
                `const plain = __bombadilNamed("plain", extract(`,
            );
            assert.contains(
                bundled.code,
                `const doubled = __bombadilNamed("doubled", plain.map(`,
            );
            assert.is_true(!bundled.code.includes(": { count: number }"));
        })
    }

    test "bundles real TS spec importing @antithesishq/bombadil/browser/defaults and actions" {
        let files: map<string, string> = { "browser_spec.ts": `
            export * from "@antithesishq/bombadil/browser/defaults";
            import { clicks, inputs } from "@antithesishq/bombadil/browser/defaults/actions";
            import { weighted } from "@antithesishq/bombadil/browser";

            export const customActions = weighted([
                [10, clicks],
                [5, inputs],
            ]);
        ` };
        with_temp_project("oxc-spec-browser-", files, (dir) -> {
            let bundled = bundle_entry_file(`${dir}/browser_spec.ts`);
            assert.equal(bundled.entry_key, "./browser_spec.ts");
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/browser/defaults"),
            );
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/browser/defaults/actions"),
            );
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/browser/defaults/properties"),
            );
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/browser"));
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/browser/dom"),
            );
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil"));
            assert.contains(
                bundled.code,
                `module.exports.customActions = customActions;`,
            );
        })
    }

    test "bundles real TS spec importing @antithesishq/bombadil/terminal and defaults" {
        let files: map<string, string> = { "terminal_spec.ts": `
            export * from "@antithesishq/bombadil/terminal/defaults";
            import { Attributes, extract, actions } from "@antithesishq/bombadil/terminal";
            import { always } from "@antithesishq/bombadil";

            const firstRow = extract((state) => state.grid.rowText(0));
            const boldCount = extract((state) =>
                state.grid.row(0).filter((cell) => Attributes.has(cell.style, Attributes.Bold)).length
            );

            export const nonEmpty = always(() => firstRow.current.length >= 0 && boldCount.current >= 0);
            export const extra = actions(() => [{ ScrollUp: {} }]);
        ` };
        with_temp_project("oxc-spec-terminal-", files, (dir) -> {
            let bundled = bundle_entry_file(`${dir}/terminal_spec.ts`);
            assert.equal(bundled.entry_key, "./terminal_spec.ts");
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/terminal"));
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/terminal/defaults"),
            );
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/terminal/defaults/actions"),
            );
            assert.is_true(
                bundled.modules.includes("@antithesishq/bombadil/terminal/defaults/properties"),
            );
            assert.contains(bundled.code, `module.exports.Attributes = Attributes;`);
            assert.contains(
                bundled.code,
                `const firstRow = __bombadilNamed("firstRow", extract(`,
            );
        })
    }

    test "bundles real TS spec importing @antithesishq/bombadil/external" {
        let files: map<string, string> = { "external_spec.ts": `
            import { always } from "@antithesishq/bombadil";
            import {
                actions,
                extract,
                float,
                integer,
                string,
                weighted,
            } from "@antithesishq/bombadil/external";

            type AppState = { count: number };
            const count = extract((state: AppState) => state.count);
            export const nonNegative = always(() => count.current >= 0);

            const edits = actions(() => [
                { setCount: integer({ min: 0, max: 10 }) },
                { setRatio: float({ min: 0, max: 1 }) },
                { setLabel: string({ charset: "abc", minLength: 1, maxLength: 4 }) },
            ]);
            export const allActions = weighted([[1, edits]]);
        ` };
        with_temp_project("oxc-spec-external-", files, (dir) -> {
            let resolved = resolve_specifier(dir, "@antithesishq/bombadil/external");
            assert.equal(resolved.kind, ModuleKind.Embedded);
            assert.equal(resolved.path, "external/index.ts");

            let bundled = bundle_entry_file(`${dir}/external_spec.ts`);
            assert.equal(bundled.entry_key, "./external_spec.ts");
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/external"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/actions"));
            assert.is_true(bundled.modules.includes("@antithesishq/bombadil/internal"));
            assert.contains(bundled.code, `module.exports.integer = integer;`);
            assert.contains(bundled.code, `module.exports.float = float;`);
            assert.contains(bundled.code, `module.exports.string = string;`);
            assert.contains(
                bundled.code,
                `const count = __bombadilNamed("count", extract(`,
            );
            assert.is_true(!bundled.code.includes("type AppState"));
        })
    }

    test "handles circular imports without infinite recursion" {
        let files: map<string, string> = {
            "a.ts": `
                import { b } from "./b.ts";
                export const a = 1;
                export function sum() { return a + b; }
            `,
            "b.ts": `
                import { a } from "./a.ts";
                export const b = a + 2;
            `,
        };
        with_temp_project("oxc-bundle-cycle-", files, (dir) -> {
            let bundled = bundle_specification(dir, "./a.ts");
            assert.equal(bundled.modules, ["./a.ts", "./b.ts"]);
            assert.contains(bundled.code, `__bombadilRequire("./b.ts")`);
            assert.contains(bundled.code, `__bombadilRequire("./a.ts")`);
        })
    }

    test "handles default, named, aliased, type-only, side-effect, and re-exports" {
        let files: map<string, string> = {
            "entry.ts": `
                import "./side-effect.ts";
                import type { Foo } from "./dep.ts";
                import { value as renamed, type Bar } from "./dep.ts";
                export { c, default as depDefault } from "./dep.ts";
                export type { Foo, Bar };

                export function helper(n: number): number { return n + renamed; }
                export class Box { value: number; constructor(v: number) { this.value = v; } }
                const localX = 42;
                export { localX as x };
                export default class MainBox {}
            `,
            "dep.ts": `
                export interface Foo { a: number; }
                export type Bar = string;
                export const value = 10;
                export const c = 100;
                export default function greet(): string { return "hi"; }
            `,
            "side-effect.ts": `
                globalThis.__sideEffectRan = true;
            `,
        };
        with_temp_project("oxc-bundle-exports-", files, (dir) -> {
            let bundled = bundle_specification(dir, "./entry.ts");
            assert.equal(bundled.modules.length(), 3);
            assert.contains(bundled.code, `__bombadilRequire("./side-effect.ts");`);
            assert.contains(
                bundled.code,
                `const { value: renamed } = __bombadilRequire("./dep.ts");`,
            );
            assert.contains(
                bundled.code,
                `const { c, default: depDefault } = __bombadilRequire("./dep.ts");`,
            );
            assert.contains(bundled.code, `module.exports.depDefault = depDefault;`);
            assert.contains(bundled.code, `module.exports.c = c;`);
            assert.contains(bundled.code, `module.exports.helper = helper;`);
            assert.contains(bundled.code, `module.exports.Box = Box;`);
            assert.contains(bundled.code, `module.exports.x = localX;`);
            assert.contains(bundled.code, `module.exports.default = class MainBox`);
            assert.is_true(!bundled.code.includes("interface Foo"));
        })
    }

    test "throws ResolutionError on missing imported module" {
        let files: map<string, string> = {
            "entry.ts": `import { nope } from "./nonexistent.ts"; export const x = nope;`,
        };
        with_temp_project("oxc-bundle-missing-", files, (dir) -> {
            let err = expect_bundle_error(
                () -> { bundle(dir, "./entry.ts") },
                BundleErrorKind.ResolutionError,
            );
            assert.contains(err.message, "./nonexistent.ts");
        })
    }

    test "throws ParseError on syntax errors" {
        let files: map<string, string> = { "broken.ts": "export const x = (;\n" };
        with_temp_project("oxc-bundle-syntax-", files, (dir) -> {
            let err = expect_bundle_error(
                () -> { bundle(dir, "./broken.ts") },
                BundleErrorKind.ParseError,
            );
            assert.contains(err.message, "Parse errors");
        })
    }

    test "throws SemanticError on duplicate const redeclaration" {
        let files: map<string, string> =
            { "dup.ts": "const x = 1;\nconst x = 2;\nexport { x };\n" };
        with_temp_project("oxc-bundle-semantic-", files, (dir) -> {
            let err = expect_bundle_error(
                () -> { bundle(dir, "./dup.ts") },
                BundleErrorKind.SemanticError,
            );
            assert.contains(err.message, "Semantic errors");
        })
    }

    test "throws InvalidImport on mixed default and namespace import instead of panicking" {
        let files: map<string, string> = {
            "entry.ts": `import def, * as ns from "./dep.ts"; export { def, ns };`,
            "dep.ts": "export default 1; export const a = 2;",
        };
        with_temp_project("oxc-bundle-mixed-ns-", files, (dir) -> {
            let err = expect_bundle_error(
                () -> { bundle(dir, "./entry.ts") },
                BundleErrorKind.InvalidImport,
            );
            assert.contains(err.message, "Cannot mix namespace import");
        })
    }

    test "bundle_entry_file throws IoError on missing file or directory" {
        with_temp_project("oxc-bundle-entry-err-", {}, (dir) -> {
            let err_missing = expect_bundle_error(
                () -> { bundle_entry_file(`${dir}/no-such-spec.ts`) },
                BundleErrorKind.IoError,
            );
            assert.is_true(err_missing.message.length() > 0);

            let err_dir =
                expect_bundle_error(() -> { bundle_entry_file(dir) }, BundleErrorKind.IoError);
            assert.contains(err_dir.message, "directory");
        })
    }
}
