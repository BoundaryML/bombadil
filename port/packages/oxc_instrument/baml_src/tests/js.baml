function snapshot_cjs(source: string) -> string throws root.ParseError | root.SemanticError {
    root
        .instrument_source_code("/test.js", source, root.SourceType.Cjs, null)
        .snapshot()
}

function extract_hook_ids(code: string) -> int[] throws baml.errors.ParseError {
    let prefix = `${root.NAMESPACE}.${root.EDGES_CURRENT}[((`;
    let parts = code.split(prefix);
    let ids: int[] = [];
    for (let i = 1; i < parts.length(); i += 1) {
        let token = parts[i].split(" ")[0];
        ids.push(int.parse(token));
    }
    ids
}

function ids_by_function(blocks: root.Block[]) -> map<string, int[]> {
    let grouped: map<string, int[]> = {};
    for (let block in blocks) {
        let existing = grouped.get(block.function_name) ?? [];
        existing.push(block.id);
        grouped.set(block.function_name, existing);
    }
    grouped
}

function naive_utf16_position(prefix: string) -> root.SourcePosition {
    let line = 1;
    let column = 0;
    let cps = prefix.to_code_points();
    let i = 0;
    while (i < cps.length()) {
        let cp = cps[i];
        match (cp) {
            13 => {
                if (cps.at(i + 1) == 10) {
                    i += 1;
                }
                line += 1;
                column = 0;
            },
            10 | 8232 | 8233 => {
                line += 1;
                column = 0;
            },
            _ => {
                column += if (cp > 65535) { 2 } else { 1 };
            },
        }
        i += 1;
    }
    root.SourcePosition {
        line: line,
        column: column,
    }
}

function pad_left(text: string, width: int) -> string {
    `${" ".repeat(width - text.length())}${text}`
}

function pad_right(text: string, width: int) -> string {
    `${text}${" ".repeat(width - text.length())}`
}

testset "js snapshot instrumentation" {
    test "ternary expression" {
        let source_text = "\n            function example(a, b, c) {\n                return a ? b : c;\n            }\n            console.log(example(true, 1, 2));\n        ";
        let expected = [
            ...js_prelude_lines(),
            "function example(a, b, c) {",
            "\treturn a ? (__bombadil__.edges_current[((1447678055 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1447678055 >> 1, __bombadil__.hits_cache[53351] === 1447678055 || (__bombadil__.hits_cache[53351] = 1447678055, __bombadil__.hits.add(1447678055)), b) : (__bombadil__.edges_current[((1015584228 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1015584228 >> 1, __bombadil__.hits_cache[38372] === 1015584228 || (__bombadil__.hits_cache[38372] = 1015584228, __bombadil__.hits.add(1015584228)), c);",
            "}",
            "console.log(example(true, 1, 2));",
            "",
            "---- blocks ----",
            "1447678055  /test.js:3:27  example",
            "1015584228  /test.js:3:31  example",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "if statement without else synthesizes else branch" {
        let source_text = "\n            let x;\n            function example(a, b) {\n                if (a) {\n                    x = b;\n                }\n            }\n            console.log(example(true, 1));\n        ";
        let expected = [
            ...js_prelude_lines(),
            "let x;",
            "function example(a, b) {",
            "\tif (a) {",
            "\t\t__bombadil__.edges_current[((1447678055 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 1447678055 >> 1;",
            "\t\t__bombadil__.hits_cache[53351] === 1447678055 || (__bombadil__.hits_cache[53351] = 1447678055, __bombadil__.hits.add(1447678055));",
            "\t\tx = b;",
            "\t} else {",
            "\t\t__bombadil__.edges_current[((1015584228 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 1015584228 >> 1;",
            "\t\t__bombadil__.hits_cache[38372] === 1015584228 || (__bombadil__.hits_cache[38372] = 1015584228, __bombadil__.hits.add(1015584228));",
            "\t}",
            "}",
            "console.log(example(true, 1));",
            "",
            "---- blocks ----",
            "1447678055  /test.js:4:23  example",
            "1015584228  /test.js:4:16  example",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "if-else statement" {
        let source_text = "\n            function example(a, b, c) {\n                if (a) {\n                    return b;\n                } else {\n                    return c;\n                }\n            }\n            console.log(example(true, 1, 2));\n        ";
        let expected = [
            ...js_prelude_lines(),
            "function example(a, b, c) {",
            "\tif (a) {",
            "\t\t__bombadil__.edges_current[((1447678055 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 1447678055 >> 1;",
            "\t\t__bombadil__.hits_cache[53351] === 1447678055 || (__bombadil__.hits_cache[53351] = 1447678055, __bombadil__.hits.add(1447678055));",
            "\t\treturn b;",
            "\t} else {",
            "\t\t__bombadil__.edges_current[((1015584228 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 1015584228 >> 1;",
            "\t\t__bombadil__.hits_cache[38372] === 1015584228 || (__bombadil__.hits_cache[38372] = 1015584228, __bombadil__.hits.add(1015584228));",
            "\t\treturn c;",
            "\t}",
            "}",
            "console.log(example(true, 1, 2));",
            "",
            "---- blocks ----",
            "1447678055  /test.js:3:23  example",
            "1015584228  /test.js:5:23  example",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "ternary with assignment sequences" {
        let source_text = "\n            let x;\n            function example(a, b, c) {\n                return a ? (console.log(x), x = b) : (console.log(x), x = c);\n            }\n            console.log(example(true, 1, 2), x);\n        ";
        let expected = [
            ...js_prelude_lines(),
            "let x;",
            "function example(a, b, c) {",
            "\treturn a ? (__bombadil__.edges_current[((1447678055 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1447678055 >> 1, __bombadil__.hits_cache[53351] === 1447678055 || (__bombadil__.hits_cache[53351] = 1447678055, __bombadil__.hits.add(1447678055)), console.log(x), x = b) : (__bombadil__.edges_current[((1015584228 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1015584228 >> 1, __bombadil__.hits_cache[38372] === 1015584228 || (__bombadil__.hits_cache[38372] = 1015584228, __bombadil__.hits.add(1015584228)), console.log(x), x = c);",
            "}",
            "console.log(example(true, 1, 2), x);",
            "",
            "---- blocks ----",
            "1447678055  /test.js:4:27  example",
            "1015584228  /test.js:4:53  example",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "ternary with comma operator" {
        let source_text = "\n            let x = 1;\n            let y = 2;\n            let z = 3;\n            function example(a, b, c) {\n                return a ? (x = y, b) : (y = z, c);\n            }\n            console.log(example(true, 1, 2), x, y, z);\n        ";
        let expected = [
            ...js_prelude_lines(),
            "let x = 1;",
            "let y = 2;",
            "let z = 3;",
            "function example(a, b, c) {",
            "\treturn a ? (__bombadil__.edges_current[((1447678055 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1447678055 >> 1, __bombadil__.hits_cache[53351] === 1447678055 || (__bombadil__.hits_cache[53351] = 1447678055, __bombadil__.hits.add(1447678055)), x = y, b) : (__bombadil__.edges_current[((1015584228 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1015584228 >> 1, __bombadil__.hits_cache[38372] === 1015584228 || (__bombadil__.hits_cache[38372] = 1015584228, __bombadil__.hits.add(1015584228)), y = z, c);",
            "}",
            "console.log(example(true, 1, 2), x, y, z);",
            "",
            "---- blocks ----",
            "1447678055  /test.js:6:27  example",
            "1015584228  /test.js:6:40  example",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "ternary with await expressions" {
        let source_text = "\n            async function example(a) {\n                return a ? await bar() : await baz();\n            }\n        ";
        let expected = [
            ...js_prelude_lines(),
            "async function example(a) {",
            "\treturn a ? (__bombadil__.edges_current[((1447678055 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1447678055 >> 1, __bombadil__.hits_cache[53351] === 1447678055 || (__bombadil__.hits_cache[53351] = 1447678055, __bombadil__.hits.add(1447678055)), await bar()) : (__bombadil__.edges_current[((1015584228 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1015584228 >> 1, __bombadil__.hits_cache[38372] === 1015584228 || (__bombadil__.hits_cache[38372] = 1015584228, __bombadil__.hits.add(1015584228)), await baz());",
            "}",
            "",
            "---- blocks ----",
            "1447678055  /test.js:3:27  example",
            "1015584228  /test.js:3:41  example",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "ternary with assignment and await" {
        let source_text = "\n            async function test() {\n                return f(x) ? y = await z.instantiator(t) : f(y);\n            }\n        ";
        let expected = [
            ...js_prelude_lines(),
            "async function test() {",
            "\treturn f(x) ? (__bombadil__.edges_current[((596484520 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 596484520 >> 1, __bombadil__.hits_cache[41384] === 596484520 || (__bombadil__.hits_cache[41384] = 596484520, __bombadil__.hits.add(596484520)), y = await z.instantiator(t)) : (__bombadil__.edges_current[((962333803 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 962333803 >> 1, __bombadil__.hits_cache[3179] === 962333803 || (__bombadil__.hits_cache[3179] = 962333803, __bombadil__.hits.add(962333803)), f(y));",
            "}",
            "",
            "---- blocks ----",
            " 596484520  /test.js:3:30  test",
            " 962333803  /test.js:3:60  test",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "switch statement with fallthrough cases and default" {
        let source_text = "\n            function foo() {\n                let bar = get();\n                while (true) {\n                    switch (bar) {\n                        case 1:\n                            return bar;\n                        case 2:\n                            break;\n                        case \"foo\":\n                        case \"bar\":\n                        case \"baz\":\n                            continue;\n                        default:\n                            return no;\n                    }\n                }\n            }\n            ";
        let expected = [
            ...js_prelude_lines(),
            "function foo() {",
            "\tlet bar = get();",
            "\twhile (true) {",
            "\t\tswitch (bar) {",
            "\t\t\tcase 1:",
            "\t\t\t\t__bombadil__.edges_current[((1188814430 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t\t__bombadil__.previous = 1188814430 >> 1;",
            "\t\t\t\t__bombadil__.hits_cache[56926] === 1188814430 || (__bombadil__.hits_cache[56926] = 1188814430, __bombadil__.hits.add(1188814430));",
            "\t\t\t\treturn bar;",
            "\t\t\tcase 2:",
            "\t\t\t\t__bombadil__.edges_current[((1056359107 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t\t__bombadil__.previous = 1056359107 >> 1;",
            "\t\t\t\t__bombadil__.hits_cache[49859] === 1056359107 || (__bombadil__.hits_cache[49859] = 1056359107, __bombadil__.hits.add(1056359107));",
            "\t\t\t\tbreak;",
            "\t\t\tcase \"foo\":",
            "\t\t\t\t__bombadil__.edges_current[((1920218846 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t\t__bombadil__.previous = 1920218846 >> 1;",
            "\t\t\t\t__bombadil__.hits_cache[14046] === 1920218846 || (__bombadil__.hits_cache[14046] = 1920218846, __bombadil__.hits.add(1920218846));",
            "\t\t\tcase \"bar\":",
            "\t\t\t\t__bombadil__.edges_current[((1823246910 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t\t__bombadil__.previous = 1823246910 >> 1;",
            "\t\t\t\t__bombadil__.hits_cache[35390] === 1823246910 || (__bombadil__.hits_cache[35390] = 1823246910, __bombadil__.hits.add(1823246910));",
            "\t\t\tcase \"baz\":",
            "\t\t\t\t__bombadil__.edges_current[((2088218821 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t\t__bombadil__.previous = 2088218821 >> 1;",
            "\t\t\t\t__bombadil__.hits_cache[45253] === 2088218821 || (__bombadil__.hits_cache[45253] = 2088218821, __bombadil__.hits.add(2088218821));",
            "\t\t\t\tcontinue;",
            "\t\t\tdefault:",
            "\t\t\t\t__bombadil__.edges_current[((1445672775 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t\t__bombadil__.previous = 1445672775 >> 1;",
            "\t\t\t\t__bombadil__.hits_cache[14151] === 1445672775 || (__bombadil__.hits_cache[14151] = 1445672775, __bombadil__.hits.add(1445672775));",
            "\t\t\t\treturn no;",
            "\t\t}",
            "\t}",
            "}",
            "",
            "---- blocks ----",
            "1188814430  /test.js:6:24  foo",
            "1056359107  /test.js:8:24  foo",
            "1920218846  /test.js:10:24  foo",
            "1823246910  /test.js:11:24  foo",
            "2088218821  /test.js:12:24  foo",
            "1445672775  /test.js:14:24  foo",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source_text), expected)
    }

    test "source map maps original names, files, lines, and vendor flag" {
        let bundle = "(()=>{var x=self.x?1:0;function t(n){return n>1?\"clicks\":\"click\"}var e={o:function(n){if(n){t(n)}}};e.o(x)})();";
        let map_json = `
            {
                "version": 3,
                "file": "bundle.js",
                "sources": [
                    "webpack://app/./node_modules/label/index.js",
                    "webpack://app/./src/app.ts"
                ],
                "names": ["label", "count", "handlers", "onClick"],
                "mappings": "uBAAA,SAASA,EAAMC,GACb,4BCCF,IAAMC,GACJC,cACE,MACEH,QAGNE,M",
                "ignoreList": [0]
            }
        `;
        let source_map = root.SourceMap.parse(map_json);
        let instrumented = root
            .instrument_source_code("/test.js", bundle, root.SourceType.Unambiguous, source_map);
        let expected = [
            ...js_prelude_lines(),
            "(() => {",
            "\tvar x = self.x ? (__bombadil__.edges_current[((225366393 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 225366393 >> 1, __bombadil__.hits_cache[53625] === 225366393 || (__bombadil__.hits_cache[53625] = 225366393, __bombadil__.hits.add(225366393)), 1) : (__bombadil__.edges_current[((459648410 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 459648410 >> 1, __bombadil__.hits_cache[44442] === 459648410 || (__bombadil__.hits_cache[44442] = 459648410, __bombadil__.hits.add(459648410)), 0);",
            "\tfunction t(n) {",
            "\t\treturn n > 1 ? (__bombadil__.edges_current[((807008327 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 807008327 >> 1, __bombadil__.hits_cache[63559] === 807008327 || (__bombadil__.hits_cache[63559] = 807008327, __bombadil__.hits.add(807008327)), \"clicks\") : (__bombadil__.edges_current[((447268292 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 447268292 >> 1, __bombadil__.hits_cache[50628] === 447268292 || (__bombadil__.hits_cache[50628] = 447268292, __bombadil__.hits.add(447268292)), \"click\");",
            "\t}",
            "\tvar e = { o: function(n) {",
            "\t\tif (n) {",
            "\t\t\t__bombadil__.edges_current[((289890571 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t__bombadil__.previous = 289890571 >> 1;",
            "\t\t\t__bombadil__.hits_cache[24843] === 289890571 || (__bombadil__.hits_cache[24843] = 289890571, __bombadil__.hits.add(289890571));",
            "\t\t\tt(n);",
            "\t\t} else {",
            "\t\t\t__bombadil__.edges_current[((721510024 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t\t__bombadil__.previous = 721510024 >> 1;",
            "\t\t\t__bombadil__.hits_cache[24200] === 721510024 || (__bombadil__.hits_cache[24200] = 721510024, __bombadil__.hits.add(721510024));",
            "\t\t}",
            "\t} };",
            "\te.o(x);",
            "})();",
            "",
            "---- blocks ----",
            " 225366393  /test.js:1:19  <top>",
            " 459648410  /test.js:1:21  <top>",
            " 807008327  /test.js:1:48  label  node_modules/label/index.js:2 (vendor)",
            " 447268292  /test.js:1:57  label  node_modules/label/index.js:2 (vendor)",
            " 289890571  /test.js:1:91  handlers.onClick  src/app.ts:5",
            " 721510024  /test.js:1:86  handlers.onClick  src/app.ts:5",
            "",
        ]
        .join("\n");
        assert.equal(instrumented.snapshot(), expected)
    }

    test "blocks hashing to one id take ids in source order" {
        assert.equal(
            root.block_id("/test.js", "f30245", 0),
            root.block_id("/test.js", "g1155", 0),
        );
        let source = "function f30245(x) { if (x) {} }\nfunction g1155(x) { for (;;) {} }\n";
        let expected = [
            ...js_prelude_lines(),
            "function f30245(x) {",
            "\tif (x) {",
            "\t\t__bombadil__.edges_current[((263401120 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 263401120 >> 1;",
            "\t\t__bombadil__.hits_cache[11936] === 263401120 || (__bombadil__.hits_cache[11936] = 263401120, __bombadil__.hits.add(263401120));",
            "\t} else {",
            "\t\t__bombadil__.edges_current[((1637176797 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 1637176797 >> 1;",
            "\t\t__bombadil__.hits_cache[21981] === 1637176797 || (__bombadil__.hits_cache[21981] = 1637176797, __bombadil__.hits.add(1637176797));",
            "\t}",
            "}",
            "function g1155(x) {",
            "\tfor (;;) {",
            "\t\t__bombadil__.edges_current[((1297366624 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t\t__bombadil__.previous = 1297366624 >> 1;",
            "\t\t__bombadil__.hits_cache[15968] === 1297366624 || (__bombadil__.hits_cache[15968] = 1297366624, __bombadil__.hits.add(1297366624));",
            "\t}",
            "}",
            "",
            "---- blocks ----",
            " 263401120  /test.js:1:28  f30245",
            "1637176797  /test.js:1:21  f30245",
            "1297366624  /test.js:2:29  g1155",
            "",
        ]
        .join("\n");
        assert.equal(snapshot_cjs(source), expected);
        // Verify collision attempt 1 matches g1155's resolved ID.
        assert.equal(root.block_id_attempt("/test.js", "g1155", 0, 1), 1297366624)
    }
}

testset "js function naming and scopes" {
    test "block function names across all JS syntax forms" {
        let source = `
            if (a) {}
            function declared(x) { return x ? 1 : 2; }
            function outer() {
                if (a) {}
                function inner() { if (b) {} }
                const local = () => { if (c) {} };
                return () => { if (d) {} };
            }
            const arrow = (x) => { if (x) {} };
            const expression = function () { if (x) {} };
            const renamed = function original() { if (x) {} };
            let later; later = () => { if (x) {} };
            async function waits() { if (await x) {} }
            function* yields() { for (const y of ys) {} }
            function defaults(callback = () => { if (x) {} }) {}
            class Store {
                constructor() { if (x) {} }
                add(item) { for (const i of item) {} }
                static create() { if (x) {} }
                get size() { return x ? 1 : 2; }
                set size(value) { if (value) {} }
                #secret() { if (x) {} }
                [computed]() { if (x) {} }
                "quoted name"() { if (x) {} }
                remove = () => { [].forEach(function () { if (y) {} }); };
                static { if (x) {} }
            }
            const Widget = class { render() { if (x) {} } };
            const Outer = class Inner { render() { if (x) {} } };
            const handlers = {
                onClick: function () { if (z) {} },
                onKey: () => { if (z) {} },
                onDrag() { if (z) {} },
                get value() { return z ? 1 : 2; },
                [computed]: function () { if (z) {} },
                nested: { deep() { if (z) {} } },
            };
            const first = { render() { if (x) {} } };
            const second = { render() { if (x) {} } };
            app.render = function () { while (false) {} if (w) {} };
            exports.handler = () => { if (w) {} };
            a.b.c = function () { if (w) {} };
            [].forEach(function () { if (x) {} });
            [].forEach((x) => { if (x) {} });
            (function () { if (x) {} })();
            (() => { if (x) {} })();
            switch (x) { case 1: break; default: break; }
            export default function () { if (x) {} }
        `;
        let lines = source.lines();
        let blocks =
            root.instrument_source_code("/test.js", source, root.SourceType.Mjs, null).blocks;
        blocks.sort_by_key((b) -> { b.line });
        let rows = blocks.map((b) -> {
            `${pad_left(b.line.to_string(), 3)}  ${pad_right(b.function_name, 22)}  ${lines[b.line - 1].trim()}`
        });
        let expected = [
            "  1  <top>                   if (a) {}",
            "  1  <top>                   if (a) {}",
            "  2  declared                function declared(x) { return x ? 1 : 2; }",
            "  2  declared                function declared(x) { return x ? 1 : 2; }",
            "  4  outer                   if (a) {}",
            "  4  outer                   if (a) {}",
            "  5  outer.inner             function inner() { if (b) {} }",
            "  5  outer.inner             function inner() { if (b) {} }",
            "  6  outer.local             const local = () => { if (c) {} };",
            "  6  outer.local             const local = () => { if (c) {} };",
            "  7  outer                   return () => { if (d) {} };",
            "  7  outer                   return () => { if (d) {} };",
            "  9  arrow                   const arrow = (x) => { if (x) {} };",
            "  9  arrow                   const arrow = (x) => { if (x) {} };",
            " 10  expression              const expression = function () { if (x) {} };",
            " 10  expression              const expression = function () { if (x) {} };",
            " 11  original                const renamed = function original() { if (x) {} };",
            " 11  original                const renamed = function original() { if (x) {} };",
            " 12  later                   let later; later = () => { if (x) {} };",
            " 12  later                   let later; later = () => { if (x) {} };",
            " 13  waits                   async function waits() { if (await x) {} }",
            " 13  waits                   async function waits() { if (await x) {} }",
            " 14  yields                  function* yields() { for (const y of ys) {} }",
            " 15  defaults                function defaults(callback = () => { if (x) {} }) {}",
            " 15  defaults                function defaults(callback = () => { if (x) {} }) {}",
            " 17  Store.constructor       constructor() { if (x) {} }",
            " 17  Store.constructor       constructor() { if (x) {} }",
            " 18  Store.add               add(item) { for (const i of item) {} }",
            " 19  Store.create            static create() { if (x) {} }",
            " 19  Store.create            static create() { if (x) {} }",
            " 20  Store.get size          get size() { return x ? 1 : 2; }",
            " 20  Store.get size          get size() { return x ? 1 : 2; }",
            " 21  Store.set size          set size(value) { if (value) {} }",
            " 21  Store.set size          set size(value) { if (value) {} }",
            " 22  Store.#secret           #secret() { if (x) {} }",
            " 22  Store.#secret           #secret() { if (x) {} }",
            " 23  Store                   [computed]() { if (x) {} }",
            " 23  Store                   [computed]() { if (x) {} }",
            " 24  Store.quoted name       \"quoted name\"() { if (x) {} }",
            " 24  Store.quoted name       \"quoted name\"() { if (x) {} }",
            " 25  Store.remove            remove = () => { [].forEach(function () { if (y) {} }); };",
            " 25  Store.remove            remove = () => { [].forEach(function () { if (y) {} }); };",
            " 26  Store                   static { if (x) {} }",
            " 26  Store                   static { if (x) {} }",
            " 28  Widget.render           const Widget = class { render() { if (x) {} } };",
            " 28  Widget.render           const Widget = class { render() { if (x) {} } };",
            " 29  Inner.render            const Outer = class Inner { render() { if (x) {} } };",
            " 29  Inner.render            const Outer = class Inner { render() { if (x) {} } };",
            " 31  handlers.onClick        onClick: function () { if (z) {} },",
            " 31  handlers.onClick        onClick: function () { if (z) {} },",
            " 32  handlers.onKey          onKey: () => { if (z) {} },",
            " 32  handlers.onKey          onKey: () => { if (z) {} },",
            " 33  handlers.onDrag         onDrag() { if (z) {} },",
            " 33  handlers.onDrag         onDrag() { if (z) {} },",
            " 34  handlers.get value      get value() { return z ? 1 : 2; },",
            " 34  handlers.get value      get value() { return z ? 1 : 2; },",
            " 35  <top>                   [computed]: function () { if (z) {} },",
            " 35  <top>                   [computed]: function () { if (z) {} },",
            " 36  handlers.nested.deep    nested: { deep() { if (z) {} } },",
            " 36  handlers.nested.deep    nested: { deep() { if (z) {} } },",
            " 38  first.render            const first = { render() { if (x) {} } };",
            " 38  first.render            const first = { render() { if (x) {} } };",
            " 39  second.render           const second = { render() { if (x) {} } };",
            " 39  second.render           const second = { render() { if (x) {} } };",
            " 40  app.render              app.render = function () { while (false) {} if (w) {} };",
            " 40  app.render              app.render = function () { while (false) {} if (w) {} };",
            " 41  exports.handler         exports.handler = () => { if (w) {} };",
            " 41  exports.handler         exports.handler = () => { if (w) {} };",
            " 42  a.b.c                   a.b.c = function () { if (w) {} };",
            " 42  a.b.c                   a.b.c = function () { if (w) {} };",
            " 43  <top>                   [].forEach(function () { if (x) {} });",
            " 43  <top>                   [].forEach(function () { if (x) {} });",
            " 44  <top>                   [].forEach((x) => { if (x) {} });",
            " 44  <top>                   [].forEach((x) => { if (x) {} });",
            " 45  <top>                   (function () { if (x) {} })();",
            " 45  <top>                   (function () { if (x) {} })();",
            " 46  <top>                   (() => { if (x) {} })();",
            " 46  <top>                   (() => { if (x) {} })();",
            " 47  <top>                   switch (x) { case 1: break; default: break; }",
            " 47  <top>                   switch (x) { case 1: break; default: break; }",
            " 48  <top>                   export default function () { if (x) {} }",
            " 48  <top>                   export default function () { if (x) {} }",
        ];
        assert.equal(rows, expected)
    }
}

testset "js structural invariants and edge cases" {
    test "preserves directive prologue before prelude" {
        let source = "'custom'; 'use strict'; 0;";
        let instrumented =
            root.instrument_source_code("/test.js", source, root.SourceType.Cjs, null);
        let prelude_idx = instrumented.text.index_of("globalThis.__bombadil__") ?? -1;
        let strict_idx = instrumented.text.index_of("use strict") ?? -1;
        let custom_idx = instrumented.text.index_of("custom") ?? -1;
        assert.is_true(custom_idx >= 0);
        assert.is_true(strict_idx > custom_idx);
        assert.is_true(prelude_idx > strict_idx);
        assert.equal(instrumented.blocks.length(), 0)
    }

    test "top-level window binding does not break prelude" {
        let source = "function window() {}\nif (true) {} else {}\nif (false) {} else {}";
        let instrumented = root.instrument_source_code("window", source, root.SourceType.Cjs, null);
        assert.is_true(instrumented.text.starts_with("globalThis.__bombadil__"));
        assert.equal(instrumented.blocks.length(), 4)
    }

    test "block table ids match the hook ids emitted in code" {
        let source = `
            function f(x, xs) {
                for (let i = 0; i < 3; i++) {
                    if (x) {
                        x ? 1 : 2;
                    }
                }
                for (const k in xs) {}
                for (const v of xs) {}
                switch (x) {
                    case 1:
                        break;
                    default:
                        break;
                }
            }
        `;
        let instrumented =
            root.instrument_source_code("/test.js", source, root.SourceType.Unambiguous, null);
        let table_ids = instrumented.blocks.map((b) -> { b.id });
        let hook_ids = extract_hook_ids(instrumented.text);
        assert.equal(hook_ids.length(), table_ids.length());
        let sorted_table = [...table_ids].sort_by_key((id) -> { id });
        let sorted_hooks = [...hook_ids].sort_by_key((id) -> { id });
        assert.equal(sorted_hooks, sorted_table);
        // Every ID must be distinct.
        for (let i = 1; i < sorted_table.length(); i += 1) {
            assert.is_true(sorted_table[i] != sorted_table[i - 1]);
        }
    }

    test "block ids survive edits in other functions" {
        let before = `
            function alpha(x) { if (x) {} }
            function beta(x) { for (const v of x) { x ? 1 : 2; } }
            function gamma(x) { switch (x) { case 0: break; } }
        `;
        let after = `
            function alpha(x) { if (x) {} }
            function beta(x) { if (x) { if (x) {} } for (const v of x) { x ? 1 : 2; } }
            function gamma(x) { switch (x) { case 0: break; } }
        `;
        let ids_before = ids_by_function(
            root
                .instrument_source_code("/test.js", before, root.SourceType.Unambiguous, null)
                .blocks,
        );
        let ids_after = ids_by_function(
            root
                .instrument_source_code("/test.js", after, root.SourceType.Unambiguous, null)
                .blocks,
        );
        assert.equal(ids_before.get("alpha"), ids_after.get("alpha"));
        assert.equal(ids_before.get("gamma"), ids_after.get("gamma"));
        assert.is_true(
            (ids_after.get("beta")?.length() ?? 0) > (ids_before.get("beta")?.length() ?? 0),
        )
    }

    test "block ids survive reordering functions" {
        let before = `
            function alpha(x) { if (x) {} }
            class Store { run(x) { for (;;) { if (x) {} } } }
            const handler = (x) => { return x ? 1 : 2; };
        `;
        let after = `
            const handler = (x) => { return x ? 1 : 2; };
            function alpha(x) { if (x) {} }
            class Store { run(x) { for (;;) { if (x) {} } } }
        `;
        let ids_before = ids_by_function(
            root
                .instrument_source_code("/test.js", before, root.SourceType.Unambiguous, null)
                .blocks,
        );
        let ids_after = ids_by_function(
            root
                .instrument_source_code("/test.js", after, root.SourceType.Unambiguous, null)
                .blocks,
        );
        assert.equal(ids_before, ids_after)
    }

    test "block ids differ between scripts" {
        let source = "function f(x) { if (x) { for (const v of x) {} } }";
        let a_ids = root
            .instrument_source_code("/a.js", source, root.SourceType.Unambiguous, null)
            .blocks.map((b) -> { b.id });
        let b_ids = root
            .instrument_source_code("/b.js", source, root.SourceType.Unambiguous, null)
            .blocks.map((b) -> { b.id });
        assert.equal(a_ids.length(), 3);
        for (let id in a_ids) {
            assert.is_true(!b_ids.includes(id));
        }
    }

    test "block ids without a map match script and function ordinals" {
        let source = `
            if (a) {}
            function f(x) {
                if (x) {
                    x ? 1 : 2;
                }
            }
        `;
        let blocks = root
            .instrument_source_code("/test.js", source, root.SourceType.Unambiguous, null)
            .blocks;
        let ordinals: map<string, int> = {};
        for (let block in blocks) {
            let ord = ordinals.get(block.function_name) ?? 0;
            assert.equal(
                block.id,
                root.block_id("/test.js", block.function_name, ord),
            );
            ordinals.set(block.function_name, ord + 1);
        }
        assert.equal(blocks.length(), 6)
    }

    test "blocks in a wrapper map to their own original source" {
        let module_lines = [
            "if (x) {",
            "}",
            "function f() {",
            "for (const v of x) {}",
            "}",
        ];
        let text = `function wrapper() {\n${module_lines.join("\n")}\n}`;
        let tokens = [
            root.SourceMapToken {
                dst_line: 0,
                dst_col: 0,
                src_line: 0,
                src_col: 0,
                source_id: 0,
                name_id: null,
            },
        ];
        for (let line = 0; line < module_lines.length(); line += 1) {
            tokens.push(root.SourceMapToken {
                dst_line: line + 1,
                dst_col: 0,
                src_line: line,
                src_col: 0,
                source_id: 1,
                name_id: null,
            });
        }
        tokens.push(root.SourceMapToken {
            dst_line: module_lines.length() + 1,
            dst_col: 0,
            src_line: 0,
            src_col: 0,
            source_id: 0,
            name_id: null,
        });
        let map_json = root.build_source_map_json(["src/wrapper.js", "src/app.js"], [], tokens);
        let source_map = root.SourceMap.parse(map_json);
        let instrumented =
            root.instrument_source_code("/test.js", text, root.SourceType.Unambiguous, source_map);
        assert.equal(instrumented.blocks.length(), 3);
        assert.equal(instrumented.blocks[0].function_name, "<top>");
        assert.equal(instrumented.blocks[0].source, "src/app.js");
        assert.equal(instrumented.blocks[0].source_line, 1);
        assert.equal(
            instrumented.blocks[0].id,
            root.block_id("src/app.js", "<top>", 0),
        );
        assert.equal(instrumented.blocks[1].function_name, "<top>");
        assert.equal(instrumented.blocks[1].source, "src/app.js");
        assert.equal(instrumented.blocks[1].source_line, 1);
        assert.equal(
            instrumented.blocks[1].id,
            root.block_id("src/app.js", "<top>", 1),
        );
        assert.equal(instrumented.blocks[2].function_name, "f");
        assert.equal(instrumented.blocks[2].source, "src/app.js");
        assert.equal(instrumented.blocks[2].source_line, 4);
        assert.equal(
            instrumented.blocks[2].id,
            root.block_id("src/app.js", "f", 0),
        )
    }

    test "loops, while, and try-catch-finally instrumentation" {
        let source = `
            function flow(xs) {
                let total = 0;
                for (let i = 0; i < xs.length; i++) total += i;
                for (const k in xs) total += 1;
                for (const v of xs) total += v;
                while (false) {
                    if (total > 0) {
                        break;
                    }
                }
                try {
                    if (total > 10) {
                        throw new Error("big");
                    }
                } catch (e) {
                    total = e ? -1 : -2;
                } finally {
                    if (total < 0) {
                        total = 0;
                    }
                }
                return total;
            }
        `;
        let instrumented =
            root.instrument_source_code("/flow.js", source, root.SourceType.Cjs, null);
        // 3 for-loops + 2 (if in while) + 2 (if in try) + 2 (ternary in catch) + 2 (if in finally) = 11 blocks
        assert.equal(instrumented.blocks.length(), 11);
        assert.is_true(
            instrumented.blocks.every((b) -> { b.function_name == "flow" }),
        );
        let hook_ids = extract_hook_ids(instrumented.text);
        assert.equal(hook_ids.length(), 11)
    }

    test "line terminators and UTF-16 columns across long non-ASCII lines" {
        // Test all 5 ECMAScript line terminators: LF, CR, CRLF, U+2028, U+2029.
        let ls = string.from_code_points([8232]);
        let ps = string.from_code_points([8233]);
        let multi = `if (a) {}\rif (b) {}\r\nif (c) {}${ls}if (d) {}${ps}if (e) {}`;
        let blocks =
            root.instrument_source_code("/lines.js", multi, root.SourceType.Cjs, null).blocks;
        assert.equal(blocks.map((b) -> { b.line }), [
            1,
            1,
            2,
            2,
            3,
            3,
            4,
            4,
            5,
            5,
        ]);

        // Verify line_starts byte offsets: "ab\rcd\r\nef<LS>gh<PS>ij"
        let text = `ab\rcd\r\nef${ls}gh${ps}ij`;
        // byte offsets: 0, 3 (after \r), 7 (after \r\n), 12 (after 3-byte LS), 17 (after 3-byte PS)
        assert.equal(root.line_starts(text), [0, 3, 7, 12, 17]);

        // Verify UTF-16 columns with 1-byte, 2-byte, 3-byte, and 4-byte (surrogate pair) characters
        // exceeding SURPLUS_INTERVAL (64 bytes).
        let emoji = string.from_code_points([119070]); // U+1D11E (4 UTF-8 bytes, 2 UTF-16 units)
        let prefix = `${"a".repeat(30)}${"é".repeat(25)}${"日".repeat(25)}${emoji.repeat(20)}`;
        let full = `${prefix}if (x) {}`;
        let byte_off = prefix.byte_length();
        assert.equal(
            root.line_column(full, byte_off),
            naive_utf16_position(prefix),
        );
        // Second line after CRLF and long non-ASCII prefix
        let two_lines = `${full}\r\n${prefix}ok`;
        let second_prefix = `${full}\r\n${prefix}`;
        assert.equal(
            root.line_column(two_lines, second_prefix.byte_length()),
            naive_utf16_position(second_prefix),
        )
    }

    test "ES module syntax succeeds in Mjs and Unambiguous, fails in Cjs" {
        let esm = "import { x } from './x.js';\nexport const y = x ? 1 : 2;\n";
        let mjs_out = root.instrument_source_code("/mod.mjs", esm, root.SourceType.Mjs, null);
        assert.equal(mjs_out.blocks.length(), 2);

        let unambig_out =
            root.instrument_source_code("/mod.js", esm, root.SourceType.Unambiguous, null);
        assert.equal(unambig_out.blocks.length(), 2);

        let cjs_threw = false;
        let _ = root.instrument_source_code("/mod.cjs", esm, root.SourceType.Cjs, null) catch (e) {
            root.ParseError | root.SemanticError => {
                cjs_threw = true;
                root.Instrumented {
                    text: "",
                    blocks: [],
                }
            },
        };
        assert.is_true(cjs_threw)
    }

    test "parse errors and semantic errors are typed" {
        let parse_err: root.ParseError? = null;
        let _ = root.instrument_source_code(
            "/bad_syntax.js",
            "function ( { [ } ;;;",
            root.SourceType.Cjs,
            null,
        ) catch (e) {
            let err: root.ParseError => {
                parse_err = err;
                root.Instrumented {
                    text: "",
                    blocks: [],
                }
            },
            root.SemanticError => {
                root.Instrumented {
                    text: "",
                    blocks: [],
                }
            },
        };
        assert.not_null(parse_err);
        assert.is_true((parse_err?.diagnostics.length() ?? 0) > 0);
        assert.is_true((parse_err?.to_string() ?? "").starts_with("Parse errors:"));

        let semantic_err: root.SemanticError? = null;
        let _ = root.instrument_source_code(
            "/bad_sem.js",
            "let a = 1; let a = 2;",
            root.SourceType.Cjs,
            null,
        ) catch (e) {
            let err: root.SemanticError => {
                semantic_err = err;
                root.Instrumented {
                    text: "",
                    blocks: [],
                }
            },
            root.ParseError => {
                root.Instrumented {
                    text: "",
                    blocks: [],
                }
            },
        };
        assert.not_null(semantic_err);
        assert.is_true((semantic_err?.diagnostics.length() ?? 0) > 0);
        assert.is_true(
            (semantic_err?.to_string() ?? "").starts_with("Semantic errors:"),
        )
    }
}
