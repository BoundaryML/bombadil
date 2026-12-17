function js_prelude_lines() -> string[] {
    [
        "globalThis.__bombadil__ = globalThis.__bombadil__ || {",
        "\tedges_previous: new globalThis.Uint8Array(65536),",
        "\tedges_current: new globalThis.Uint8Array(65536),",
        "\tprevious: 0,",
        "\thits: new globalThis.Set(),",
        "\thits_cache: new globalThis.Int32Array(65536).fill(-1)",
        "};",
    ]
}

function inline_ternary_body(export_prefix: string) -> string[] {
    [
        `${export_prefix}function example(a, b, c) {`,
        "\treturn a ? (__bombadil__.edges_current[((620589614 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 620589614 >> 1, __bombadil__.hits_cache[29230] === 620589614 || (__bombadil__.hits_cache[29230] = 620589614, __bombadil__.hits.add(620589614)), b) : (__bombadil__.edges_current[((247887533 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 247887533 >> 1, __bombadil__.hits_cache[30381] === 247887533 || (__bombadil__.hits_cache[30381] = 247887533, __bombadil__.hits.add(247887533)), c);",
        "}",
        "console.log(example(true, 1, 2));",
    ]
}

function expected_inline_ternary_snapshot(
    script_open_tag: string,
    export_prefix: string,
) -> string {
    let prelude = js_prelude_lines();
    let lines = [
        "<!DOCTYPE html><html><head></head><body>",
        `${script_open_tag}${prelude[0]}`,
        ...prelude.slice(1, prelude.length()),
        ...inline_ternary_body(export_prefix),
        "</script>",
        "",
        "",
        "</body></html>",
        "---- blocks ----",
        " 620589614  /test#inline0:3:15  example",
        " 247887533  /test#inline0:3:19  example",
        "",
    ];
    lines.join("\n")
}

testset "html inline script instrumentation" {
    test "inline script with no type attribute" {
        let input = `
            <!DOCTYPE html>
            <html>
            <body>
            <script>
            function example(a, b, c) {
                return a ? b : c;
            }
            console.log(example(true, 1, 2));
            </script>
            </body>
            </html>
        `;
        let output = root.instrument_inline_scripts("/test", `${input}\n`);
        assert.equal(
            output.snapshot(),
            expected_inline_ternary_snapshot("<script>", ""),
        )
    }

    test "inline script with text/javascript type" {
        let input = `
            <!DOCTYPE html>
            <html>
            <body>
            <script type="text/javascript">
            function example(a, b, c) {
                return a ? b : c;
            }
            console.log(example(true, 1, 2));
            </script>
            </body>
            </html>
        `;
        let output = root.instrument_inline_scripts("/test", `${input}\n`);
        assert.equal(
            output.snapshot(),
            expected_inline_ternary_snapshot(`<script type="text/javascript">`, ""),
        )
    }

    test "inline script with non-javascript type is untouched" {
        let input = `
            <!DOCTYPE html>
            <html>
            <body>
            <script type="text/other">
            if (foo) {
                this_is_not_a_script();
            }
            </script>
            </body>
            </html>
        `;
        let output = root.instrument_inline_scripts("/test", `${input}\n`);
        let expected = [
            "<!DOCTYPE html><html><head></head><body>",
            `<script type="text/other">`,
            "if (foo) {",
            "    this_is_not_a_script();",
            "}",
            "</script>",
            "",
            "",
            "</body></html>",
            "---- blocks ----",
            "",
        ]
        .join("\n");
        assert.equal(output.blocks.length(), 0);
        assert.equal(output.snapshot(), expected)
    }

    test "inline script with module type" {
        let input = `
            <!DOCTYPE html>
            <html>
            <body>
            <script type="module">
            export function example(a, b, c) {
                return a ? b : c;
            }
            console.log(example(true, 1, 2));
            </script>
            </body>
            </html>
        `;
        let output = root.instrument_inline_scripts("/test", `${input}\n`);
        assert.equal(
            output.snapshot(),
            expected_inline_ternary_snapshot(`<script type="module">`, "export "),
        )
    }

    test "html template element is left alone" {
        let input = `
            <!DOCTYPE html>
            <html>
            <body>
            <template>
            <p>Leave template alone!</p>
            </template>
            </body>
            </html>
        `;
        let output = root.instrument_inline_scripts("/test", `${input}\n`);
        let expected = [
            "<!DOCTYPE html><html><head></head><body>",
            "<template>",
            "<p>Leave template alone!</p>",
            "</template>",
            "",
            "",
            "</body></html>",
            "---- blocks ----",
            "",
        ]
        .join("\n");
        assert.equal(output.blocks.length(), 0);
        assert.equal(output.snapshot(), expected)
    }

    test "multiple inline scripts are numbered in document order" {
        let input = `
            <!DOCTYPE html>
            <html>
            <head>
            <script>
            if (a) {}
            </script>
            <script src="/app.js"></script>
            <script type="application/json">{"if": true}</script>
            </head>
            <body>
            <script type="module">
            export function example(a) {
                return a ? 1 : 2;
            }
            </script>
            </body>
            </html>
        `;
        let output = root.instrument_inline_scripts("/page", `${input}\n`);
        let prelude = js_prelude_lines();
        let expected = [
            "<!DOCTYPE html><html><head>",
            `<script>${prelude[0]}`,
            ...prelude.slice(1, prelude.length()),
            "if (a) {",
            "\t__bombadil__.edges_current[((488063581 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t__bombadil__.previous = 488063581 >> 1;",
            "\t__bombadil__.hits_cache[16989] === 488063581 || (__bombadil__.hits_cache[16989] = 488063581, __bombadil__.hits.add(488063581));",
            "} else {",
            "\t__bombadil__.edges_current[((114450366 ^ __bombadil__.previous) >>> 0) % 65536] += 1;",
            "\t__bombadil__.previous = 114450366 >> 1;",
            "\t__bombadil__.hits_cache[24510] === 114450366 || (__bombadil__.hits_cache[24510] = 114450366, __bombadil__.hits.add(114450366));",
            "}",
            "</script>",
            `<script src="/app.js"></script>`,
            `<script type="application/json">{"if": true}</script>`,
            "</head>",
            "<body>",
            `<script type="module">${prelude[0]}`,
            ...prelude.slice(1, prelude.length()),
            "export function example(a) {",
            "\treturn a ? (__bombadil__.edges_current[((1391230168 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1391230168 >> 1, __bombadil__.hits_cache[31960] === 1391230168 || (__bombadil__.hits_cache[31960] = 1391230168, __bombadil__.hits.add(1391230168)), 1) : (__bombadil__.edges_current[((1228362170 ^ __bombadil__.previous) >>> 0) % 65536] += 1, __bombadil__.previous = 1228362170 >> 1, __bombadil__.hits_cache[20922] === 1228362170 || (__bombadil__.hits_cache[20922] = 1228362170, __bombadil__.hits.add(1228362170)), 2);",
            "}",
            "</script>",
            "",
            "",
            "</body></html>",
            "---- blocks ----",
            " 488063581  /page#inline0:2:7  <top>",
            " 114450366  /page#inline0:2:0  <top>",
            "1391230168  /page#inline1:3:15  example",
            "1228362170  /page#inline1:3:19  example",
            "",
        ]
        .join("\n");
        assert.equal(output.snapshot(), expected)
    }

    test "inline script with invalid javascript throws instrumentation error" {
        let html =
            "<!DOCTYPE html><html><body><script>let x = 1; let x = 2;</script></body></html>";
        let threw_semantic = false;
        let _ = root.instrument_inline_scripts("/bad", html) catch (e) {
            let err: root.SemanticError => {
                threw_semantic = err.diagnostics.length() > 0;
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
        assert.is_true(threw_semantic)
    }
}
