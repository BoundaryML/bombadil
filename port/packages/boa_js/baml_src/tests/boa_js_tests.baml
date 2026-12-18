// Comprehensive unit tests for `boa_js`.

function unwrap_js_value(result: root.JsEvalResult) -> baml.json.json throws root.JsError {
    match (result) {
        let v: root.JsValue => v.value,
        root.JsUndefined => throw root.JsError {
            kind: root.JsErrorKind.UndefinedValue,
            name: "UndefinedValue",
            message: "expected JsValue, got JsUndefined",
            stack: "",
        },
    }
}

function get_map_field(val: baml.json.json, key: string) -> baml.json.json {
    match (val) {
        let obj: map<string, baml.json.json> => obj.get(key) ?? null,
        _ => null,
    }
}

function expect_js_error(op: () -> unknown throws root.JsError) -> root.JsError {
    let _ = op() catch (e) {
        let err: root.JsError => {
            return err;
        },
    };
    baml.sys.panic("expected operation to throw JsError")
}

test "eval and repeated stateful calls on same runtime" {
    let rt = root.JsRuntime.new();

    rt.eval(
        "let counter = 0; function bump(n) { counter += n; return counter; }",
    );
    assert.equal(rt.eval_json("bump(5)"), 5);
    assert.equal(rt.eval_json("bump(7)"), 12);
    assert.equal(rt.eval_string("`count=${counter}`"), "count=12");

    // Distinguish JS undefined from JS null via eval_value
    assert.is_true(rt.eval_value("undefined") is root.JsUndefined);
    assert.equal(unwrap_js_value(rt.eval_value("null")), null);
    assert.equal(unwrap_js_value(rt.eval_value("counter * 2")), 24)
}

test "globals and dotted path calls preserve state and this binding" {
    let rt = root.JsRuntime.new();

    assert.is_true(!rt.has_global("config"));
    rt.set_global_json("config", {
        "host": "localhost",
        "port": 8080,
        "flags": ["a", "b"],
    });
    assert.is_true(rt.has_global("config"));
    assert.equal(
        rt.eval_string("config.host + ':' + config.port"),
        "localhost:8080",
    );

    let cfg = rt.get_global_json("config");
    assert.equal(get_map_field(cfg, "port"), 8080);

    // Register a global function and call it with JSON args
    rt.eval(
        "function combine(a, b, opt) { return `${a}-${b}-${opt.tag}`; }",
    );
    let combined = unwrap_js_value(rt.call_global("combine", ["x", 42, { "tag": "ok" }]));
    assert.equal(combined, "x-42-ok");

    // Dotted path call preserves `this` on parent object
    rt.eval(
        "globalThis.ns = { prefix: 'hi', greet(who) { return `${this.prefix}, ${who}!`; } };",
    );
    let greeted = unwrap_js_value(rt.call_path(["ns", "greet"], ["world"]));
    assert.equal(greeted, "hi, world!");

    // Global handles roundtrip
    let fn_handle = rt.eval_handle("(x) => x * x");
    rt.set_global_handle("square", fn_handle);
    let looked_up = rt.get_global_handle("square");
    assert.equal(rt.handle_type_of(looked_up), "function");
    assert.equal(unwrap_js_value(rt.call_global("square", [9])), 81);

    // Delete global
    assert.is_true(rt.delete_global("config"));
    assert.is_true(!rt.has_global("config"));
    assert.is_true(rt.get_global_value("config") is root.JsUndefined)
}

test "json roundtrip and to_json_lossy edge cases" {
    let rt = root.JsRuntime.new();

    // Complex nested structure
    let input: baml.json.json = {
        "int": 42,
        "float": 3.5,
        "bool": true,
        "nil": null,
        "str": "hello 🌍",
        "arr": [1, "two", false, null, { "nested": "ok" }],
    };
    rt.set_global_json("payload", input);
    assert.equal(rt.get_global_json("payload"), input);

    // Sparse arrays fill holes with null; undefined object properties are omitted
    let sparse = rt.eval_json("[1, , 3]");
    assert.equal(sparse, [1, null, 3]);
    let obj_with_undef = rt.eval_json("({ a: 1, b: undefined, c: null })");
    assert.equal(obj_with_undef, { "a": 1, "c": null });

    // Non-finite floats become null, matching JSON.stringify / Boa to_json
    assert.equal(rt.eval_json("[NaN, Infinity, -Infinity]"), [
        null,
        null,
        null,
    ]);

    // Accessor getter without own value property becomes null (matching boa to_json)
    assert.equal(rt.eval_json("({ get g() { return 1; }, a: 2 })"), {
        "g": null,
        "a": 2,
    });

    // BigInt fails with TypeError
    let bigint_err = expect_js_error(() -> { rt.eval_json("1n") });
    assert.equal(bigint_err.message, "cannot convert bigint to JSON");

    // Symbol fails with TypeError
    let sym_err = expect_js_error(() -> { rt.eval_json("Symbol('s')") });
    assert.equal(sym_err.message, "cannot convert Symbol to JSON");

    // Cyclic object fails with TypeError
    let cyc_err = expect_js_error(() -> {
        rt.eval_json("(() => { const a = { b: [] }; a.b.push(a); return a; })()")
    });
    assert.equal(cyc_err.message, "cyclic object value")
}

test "replace_lone_surrogates matches oracle in every position" {
    let cases: (string, string)[] = [
        (`"\\ud83d"`, `"\\ufffd"`),
        (`"\\ud83dx"`, `"\\ufffdx"`),
        (`"x\\ude00"`, `"x\\ufffd"`),
        (`"\\ud83d\\n"`, `"\\ufffd\\n"`),
        (`"\\ud83d\\\\ude00"`, `"\\ufffd\\\\ude00"`),
        (`"\\ud83d\\u0041"`, `"\\ufffd\\u0041"`),
        (`"\\ud83d\\ud83d\\ude00"`, `"\\ufffd\\ud83d\\ude00"`),
        (`"\\ude00\\ud83d"`, `"\\ufffd\\ufffd"`),
        (`"\\ud83d\\ude00"`, `"\\ud83d\\ude00"`),
        (`"\\ud800\\udc00"`, `"\\ud800\\udc00"`),
        (`"\\udbff\\udfff"`, `"\\udbff\\udfff"`),
        (`"\\udc00\\udc00"`, `"\\ufffd\\ufffd"`),
        (`"\\udbff\\ue000"`, `"\\ufffd\\ue000"`),
        (`"\\ud7ff\\udc00"`, `"\\ud7ff\\ufffd"`),
        (`"\\ud800\\udbff"`, `"\\ufffd\\ufffd"`),
        (`"\\\\u\\ud800"`, `"\\\\u\\ufffd"`),
        (`"\\uD83D\\uDE00\\uDE00"`, `"\\uD83D\\uDE00\\ufffd"`),
        (`"\\\\ud83d"`, `"\\\\ud83d"`),
        (`"\\\\\\ud83d"`, `"\\\\\\ufffd"`),
        (`"\\ud83d\\ude0"`, `"\\ufffd\\ude0"`),
        (`"\\ud83d\\`, `"\\ufffd\\`),
    ];

    for (let pair in cases) {
        let actual = root.replace_lone_surrogates(pair.0) ?? pair.0;
        assert.equal(actual, pair.1);
    }

    // Valid surrogate pair returns null (no replacement needed)
    assert.equal(root.replace_lone_surrogates(`"\\ud83d\\ude00"`), null);
    assert.equal(root.replace_lone_surrogates(`{"plain": "ascii"}`), null)
}

test "JSON.parse accepts lone surrogates matching bombadil oracle" {
    let rt = root.JsRuntime.new();
    let script = `
        const half = String.fromCharCode(0xd83d);
        const attempt = (run) => {
          try { return run(); } catch (error) { return error.name; }
        };
        let revived = 0;
        let thrown = 0;
        const coerced = {
          toString() { revived += 10; return JSON.stringify(half); },
        };
        JSON.stringify([
          JSON.parse(JSON.stringify(half)),
          JSON.parse(JSON.stringify({ [half]: [half + "x"] })),
          JSON.parse('"' + half + '"'),
          JSON.parse(JSON.stringify([half]), (_key, value) => {
            revived += 1;
            return value;
          }),
          revived,
          JSON.parse('{"a": [1, "b"]}'),
          attempt(() => JSON.parse('{"a": ')),
          attempt(() => JSON.parse("[1]", () => {
            thrown += 1;
            throw new RangeError();
          })),
          thrown,
          JSON.parse(new String(JSON.stringify(half))),
          JSON.parse(coerced),
          revived,
          JSON.parse.name,
          JSON.parse.length,
        ]).replaceAll(String.fromCharCode(0xfffd), "<U+FFFD>")
    `;
    let actual = rt.eval_string(script);
    let expected = `["<U+FFFD>",{"<U+FFFD>":["<U+FFFD>x"]},"<U+FFFD>",["<U+FFFD>"],2,{"a":[1,"b"]},"SyntaxError","RangeError",1,"<U+FFFD>","<U+FFFD>",12,"parse",2]`;
    assert.equal(actual, expected)
}

test "to_json_lossy replaces lone surrogates in strings and object keys" {
    let rt = root.JsRuntime.new();

    // Lone high surrogate, lone low surrogate, valid surrogate pair (U+1F600 = 😀)
    let result = rt.eval_json(`
        (() => {
            const hi = String.fromCharCode(0xd83d);
            const lo = String.fromCharCode(0xde00);
            const obj = Object.create(null);
            obj[hi] = "first";
            obj[lo] = "second";
            return [hi, lo, hi + lo, obj];
        })()
    `);

    let expected: baml.json.json = [
        "\u{fffd}",
        "\u{fffd}",
        "\u{1f600}",
        { "\u{fffd}": "second" },
    ];
    assert.equal(result, expected)
}

test "error reporting captures kind name message and stack traces" {
    let rt = root.JsRuntime.new();

    // SyntaxError
    let syntax_err = expect_js_error(() -> { rt.eval("function (") });
    assert.equal(syntax_err.kind, root.JsErrorKind.Syntax);
    assert.equal(syntax_err.name, "SyntaxError");
    assert.is_true(syntax_err.message.length() > 0);

    // ReferenceError
    let ref_err = expect_js_error(() -> { rt.eval("nonExistentIdentifier + 1") });
    assert.equal(ref_err.kind, root.JsErrorKind.Runtime);
    assert.equal(ref_err.name, "ReferenceError");
    assert.contains(ref_err.message, "nonExistentIdentifier");

    // TypeError
    let type_err = expect_js_error(() -> { rt.eval("null.foo()") });
    assert.equal(type_err.kind, root.JsErrorKind.Type);
    assert.equal(type_err.name, "TypeError");

    // Nested stack trace
    rt.eval(`
        function innerBoom() { throw new Error("deep failure"); }
        function outerCaller() { return innerBoom(); }
    `);
    let stack_err = expect_js_error(() -> { rt.eval("outerCaller()") });
    assert.equal(stack_err.name, "Error");
    assert.equal(stack_err.message, "deep failure");
    assert.contains(stack_err.to_string(), "Error: deep failure");
    assert.contains(stack_err.stack, "innerBoom");
    assert.contains(stack_err.stack, "outerCaller");

    // Non-Error string throw
    let raw_err = expect_js_error(() -> { rt.eval(`throw "plain string boom"`) });
    assert.equal(raw_err.name, "Uncaught");
    assert.equal(raw_err.message, "plain string boom");

    // eval_json on undefined throws UndefinedValue
    let undef_err = expect_js_error(() -> { rt.eval_json("undefined") });
    assert.equal(undef_err.kind, root.JsErrorKind.UndefinedValue)
}

test "console log warn error capture and drain" {
    let rt = root.JsRuntime.new();

    rt.eval(`
        console.log("hello", 123, true);
        console.warn("careful", String.fromCharCode(0xd83d));
        console.error("failed");
    `);

    let peeked = rt.console_logs();
    assert.equal(peeked.length(), 3);
    assert.equal(peeked[0], root.ConsoleEntry {
        level: root.ConsoleLevel.Log,
        message: "hello 123 true",
    });
    assert.equal(peeked[1], root.ConsoleEntry {
        level: root.ConsoleLevel.Warn,
        message: "careful \u{fffd}",
    });
    assert.equal(peeked[2], root.ConsoleEntry {
        level: root.ConsoleLevel.Error,
        message: "failed",
    });

    let drained = rt.drain_console_logs();
    assert.equal(drained.length(), 3);
    assert.equal(rt.console_logs().length(), 0)
}

test "object handles properties reflection instanceof and method calls" {
    let rt = root.JsRuntime.new();

    rt.eval(`
        class Base {}
        class Child extends Base {
            constructor(v) { super(); this.v = v; }
            add(n) { this.v += n; return this.v; }
        }
        const sym = Symbol("custom");
        const instance = new Child(10);
        instance[sym] = 99;
        instance[Symbol.toStringTag] = "ChildTag";
    `);

    let base_ctor = rt.eval_handle("Base");
    let child_ctor = rt.eval_handle("Child");
    let inst = rt.eval_handle("instance");

    assert.equal(rt.handle_type_of(inst), "object");
    assert.is_true(rt.handle_display(inst).length() > 0);
    assert.is_true(rt.instance_of(inst, child_ctor));
    assert.is_true(rt.instance_of(inst, base_ctor));
    assert.is_true(rt.has_prototype_of(inst, child_ctor));
    assert.is_true(!rt.has_prototype_of(inst, base_ctor));

    // Property read/write (JSON and handle) and own_property_keys (string + symbol keys)
    assert.equal(unwrap_js_value(rt.get_property_value(inst, "v")), 10);
    rt.set_property_json(inst, "extra", { "ok": true });
    assert.equal(unwrap_js_value(rt.get_property_value(inst, "extra")), {
        "ok": true,
    });
    let fn_prop = rt.eval_handle("(function() { return this.v * 2; })");
    rt.set_property_handle(inst, "doubled", fn_prop);
    assert.equal(unwrap_js_value(rt.call_method(inst, "doubled", [])), 20);

    let keys = rt.own_property_keys(inst);
    assert.is_true(keys.some((k) -> { k == root.StringKey { name: "v" } }));
    assert.is_true(keys.some((k) -> { k == root.StringKey { name: "extra" } }));
    assert.is_true(keys.some((k) -> {
        k
            == root.SymbolKey {
                description: "custom",
            }
    }));
    assert.is_true(keys.some((k) -> {
        k
            == root.SymbolKey {
                description: "Symbol.toStringTag",
            }
    }));

    // Method call & handle call
    assert.equal(unwrap_js_value(rt.call_method(inst, "add", [5])), 15);
    let add_fn = rt.get_property_handle(inst, "add");
    assert.equal(unwrap_js_value(rt.call_handle(add_fn, inst, [7])), 22);

    // Raw handle call returning handle
    let arg_h = rt.eval_handle("3");
    let ret_h = rt.call_handle_raw(add_fn, inst, [arg_h]);
    assert.equal(unwrap_js_value(rt.handle_to_value(ret_h)), 25);

    // Handle release & count
    let count_before = rt.handle_count();
    assert.is_true(rt.release_handle(arg_h));
    assert.is_true(!rt.release_handle(arg_h));
    assert.equal(rt.handle_count(), count_before - 1);

    // Using a released handle throws InvalidArgument
    let invalid_err = expect_js_error(() -> { rt.handle_type_of(arg_h) });
    assert.equal(invalid_err.kind, root.JsErrorKind.InvalidArgument)
}

test "ES module evaluation exposes exports via namespace handle" {
    let rt = root.JsRuntime.new();

    let ns = rt.eval_module(`
        export const answer = 42;
        export const label = "bombadil";
        export function multiply(a, b) { return a * b; }
    `);

    assert.equal(unwrap_js_value(rt.get_property_value(ns, "answer")), 42);
    assert.equal(
        unwrap_js_value(rt.get_property_value(ns, "label")),
        "bombadil",
    );
    assert.equal(unwrap_js_value(rt.call_method(ns, "multiply", [6, 7])), 42);

    let keys = rt.own_property_keys(ns);
    assert.is_true(keys.some((k) -> { k == root.StringKey { name: "answer" } }));
    assert.is_true(
        keys.some((k) -> { k == root.StringKey { name: "multiply" } }),
    );

    // Module syntax error and runtime throw
    let syn_err = expect_js_error(() -> { rt.eval_module("export const = ;") });
    assert.equal(syn_err.kind, root.JsErrorKind.Syntax);
    let throw_err = expect_js_error(() -> {
        rt.eval_module(`throw new Error("module init failed");`)
    });
    assert.equal(throw_err.name, "Error");
    assert.equal(throw_err.message, "module init failed")
}

function mock_bombadil_prelude() -> string {
    `
        class Formula {}
        class Pure extends Formula {
            constructor(value, pretty) { super(); this.value = value; this.pretty = pretty; }
        }
        class Thunk extends Formula {
            constructor(apply, pretty) { super(); this.apply = apply; this.pretty = pretty; }
        }
        class Not extends Formula {
            constructor(subformula) { super(); this.subformula = subformula; }
        }
        class And extends Formula {
            constructor(left, right) { super(); this.left = left; this.right = right; }
        }
        class Or extends Formula {
            constructor(left, right) { super(); this.left = left; this.right = right; }
        }
        class Implies extends Formula {
            constructor(left, right) { super(); this.left = left; this.right = right; }
        }
        class Next extends Formula {
            constructor(subformula) { super(); this.subformula = subformula; }
        }
        class Always extends Formula {
            constructor(subformula, boundMillis = null) {
                super(); this.subformula = subformula; this.boundMillis = boundMillis;
            }
        }
        class Eventually extends Formula {
            constructor(subformula, boundMillis = null) {
                super(); this.subformula = subformula; this.boundMillis = boundMillis;
            }
        }
        class ActionGenerator {
            constructor(fn) { this._fn = fn; }
            generate() { return this._fn(); }
        }
        const runtime = {
            extractors: [],
            _tracking: false,
            _accessed: [],
            startTracking() { this._tracking = true; this._accessed = []; },
            stopTracking() { this._tracking = false; return this._accessed; },
            runExtractors(state) {
                return this.extractors.map((ext, index) => ({
                    index,
                    name: ext.name ?? null,
                    value: ext.fn(state),
                    excluded: false,
                }));
            },
        };
        function makeExtractor(name, fn) {
            const index = runtime.extractors.length;
            const ext = {
                name,
                fn,
                _value: undefined,
                update(v) { this._value = v; },
                get current() {
                    if (runtime._tracking) { runtime._accessed.push(index); }
                    return this._value;
                },
            };
            runtime.extractors.push(ext);
            return ext;
        }
        const bombadilModule = {
            Formula, Pure, Thunk, Not, And, Or, Implies, Next, Always, Eventually,
            ActionGenerator, runtime,
        };
        globalThis.__bombadilRequire = (id) => {
            if (id === "@antithesishq/bombadil") { return bombadilModule; }
            throw new Error("unknown module: " + id);
        };
    `
}

test "bombadil spec loading parses all formula AST nodes thunks extractors and actions" {
    let rt = root.JsRuntime.new();
    let bundle = `
        (() => {
            ${mock_bombadil_prelude()}
            const x = makeExtractor("x", (s) => s.x);
            const y = makeExtractor("y", (s) => s.y);

            const exports = {
                __esModule: true,
                [Symbol.toStringTag]: "Module",
                all_ops: new Always(
                    new Implies(
                        new Or(
                            new Pure(true, "true"),
                            new Not(new Thunk(() => new Pure(x.current < 10 && y.current === "ok", "cond"), "() => cond"))
                        ),
                        new Next(new And(new Pure(false, "false"), new Eventually(new Pure(true, "done"), 500)))
                    ),
                    1000
                ),
                check_x: new Thunk(() => new Pure(x.current > 0, "x > 0"), "() => x.current > 0"),
                click_gen: new ActionGenerator(() => ({ Branch: [[1, { Leaf: { Click: { x: x.current } } }]] })),
            };
            return exports;
        })()
    `;

    let spec = rt.load_bombadil_spec(bundle);
    assert.equal(spec.extractor_count, 2);
    assert.equal(spec.action_generators.length(), 1);
    assert.equal(spec.action_generators[0].name, "click_gen");
    assert.equal(spec.properties.length(), 2);

    // Inspect the complex formula tree
    let all_ops = spec.properties.find((p) -> { p.name == "all_ops" });
    assert.not_null(all_ops);
    if let prop: root.NamedFormula = all_ops {
        if let alw: root.FormulaAlways = prop.formula {
            assert.equal(alw.bound_millis, 1000);
            assert.is_true(alw.subformula is root.FormulaImplies);
        } else {
            assert.is_true(false);
        }
    }

    // Update extractors and evaluate thunk with snapshot tracking
    rt.update_extractors([42, "ok"]);
    let check_x = spec.properties.find((p) -> { p.name == "check_x" });
    assert.not_null(check_x);
    if let prop: root.NamedFormula = check_x {
        if let thunk: root.FormulaThunk = prop.formula {
            assert.equal(thunk.pretty, "() => x.current > 0");
            let eval_res = rt.eval_thunk_tracked(thunk.func_id);
            assert.equal(eval_res.accessed_indices, [0]);
            assert.equal(eval_res.formula, root.FormulaPure {
                value: true,
                pretty: "x > 0",
            });

            // Update extractor again -> thunk re-evaluates to false
            rt.update_extractors([-5, "ok"]);
            let eval_res2 = rt.eval_thunk_tracked(thunk.func_id);
            assert.equal(eval_res2.accessed_indices, [0]);
            assert.equal(eval_res2.formula, root.FormulaPure {
                value: false,
                pretty: "x > 0",
            });
        } else {
            assert.is_true(false);
        }
    }

    // Generate actions after updating extractor
    rt.update_extractors([77, "ok"]);
    let actions = rt.generate_actions(spec.action_generators[0].id);
    assert.equal(actions, {
        "Branch": [[1, { "Leaf": { "Click": { "x": 77 } } }]],
    })
}

test "bombadil spec rejects unknown exports negative bounds and undefined actions" {
    let rt = root.JsRuntime.new();

    // Unknown export type
    let bad_export = `
        (() => {
            ${mock_bombadil_prelude()}
            return { unexpected: 123 };
        })()
    `;
    let bad_export_err = expect_js_error(() -> { rt.load_bombadil_spec(bad_export) });
    assert.equal(bad_export_err.kind, root.JsErrorKind.Specification);
    assert.contains(bad_export_err.message, "unexpected");

    // Negative boundMillis
    let neg_bound = `
        (() => {
            ${mock_bombadil_prelude()}
            return { bad_bound: new Always(new Pure(true, "t"), -5) };
        })()
    `;
    let neg_err = expect_js_error(() -> { rt.load_bombadil_spec(neg_bound) });
    assert.contains(neg_err.message, "negative");

    // Undefined action generator return
    let undef_gen = `
        (() => {
            ${mock_bombadil_prelude()}
            return { broken: new ActionGenerator(() => undefined) };
        })()
    `;
    let spec = rt.load_bombadil_spec(undef_gen);
    let undef_err = expect_js_error(() -> { rt.generate_actions(spec.action_generators[0].id) });
    assert.contains(undef_err.message, "returned undefined");

    // Thunk throwing stops snapshot tracking cleanly
    let throwing_thunk_spec = rt.load_bombadil_spec(`
        (() => {
            ${mock_bombadil_prelude()}
            return {
                boom: new Thunk(() => { throw new Error("thunk boom"); }, "boom"),
                _actions: new ActionGenerator(() => []),
            };
        })()
    `);
    if let thunk: root.FormulaThunk = throwing_thunk_spec.properties[0].formula {
        let err = expect_js_error(() -> { rt.eval_thunk_tracked(thunk.func_id) });
        assert.equal(err.message, "thunk boom");
        assert.equal(
            rt.eval_json(
                "__bombadilRequire('@antithesishq/bombadil').runtime._tracking",
            ),
            false,
        );
    } else {
        assert.is_true(false);
    }
}

test "bombadil runtime and terminal extractors with lazy row and rowText" {
    let rt = root.JsRuntime.new();
    let bundle = `
        (() => {
            ${mock_bombadil_prelude()}
            makeExtractor("screenLine0", (state) => state.grid.rowText(0));
            makeExtractor("screenLineOob", (state) => state.grid.rowText(99) === undefined);
            makeExtractor("row0Cell0", (state) => state.grid.row(0)[0].contents);
            makeExtractor("rowNoArg", (state) => state.grid.row() === undefined);
            makeExtractor("scrollLine0", (state) => state.scrollback.rowText(0));
            makeExtractor("cursorCol", (state) => state.cursor.position.column);
            makeExtractor("exitCode", (state) => state.exitStatus?.code ?? null);
            makeExtractor("gridCols", (state) => state.grid.size.columns);
        })()
    `;

    let count = rt.load_bombadil_runtime(bundle);
    assert.equal(count, 8);

    let default_style = pty_ghostty.CellStyle {
        foreground: pty_ghostty.ColorNone {},
        background: pty_ghostty.ColorNone {},
        underline_color: pty_ghostty.ColorNone {},
        underline: pty_ghostty.UnderlineStyle.None,
        attributes: pty_ghostty.CellAttributes {
            bold: false,
            italic: false,
            blink: false,
            inverse: false,
            strikethrough: false,
            dim: false,
            invisible: false,
            overline: false,
        },
    };
    let occ = (t: string) -> pty_ghostty.TerminalCell {
        pty_ghostty.OccupiedCell {
            text: t,
            wide: false,
            style: default_style,
        }
    };
    let empty: pty_ghostty.TerminalCell = pty_ghostty.EmptyCell {
        style: default_style,
    };

    let screen = pty_ghostty.TerminalGrid {
        size: pty_ghostty.TerminalSize { rows: 2, cols: 5 },
        cells: [
            occ("H"),
            occ("i"),
            empty,
            occ("!"),
            empty,
            empty,
            empty,
            empty,
            empty,
            empty,
        ],
    };
    let scrollback = pty_ghostty.TerminalGrid {
        size: pty_ghostty.TerminalSize { rows: 1, cols: 5 },
        cells: [occ("p"), occ("r"), occ("e"), occ("v"), empty],
    };
    let cursor = pty_ghostty.TerminalCursor {
        row: 0,
        col: 3,
        visible: true,
        blinking: false,
        visual_style: pty_ghostty.CursorVisualStyle.Block,
        color: pty_ghostty.ColorNone {},
    };
    let frame = pty_ghostty.GridSnapshot.from_grids(screen, scrollback, 0, cursor);

    let snapshots =
        rt.run_terminal_extractors(frame, { "code": 0, "signal": null }, { "TypeText": "Hi" });
    assert.equal(snapshots, [
        {
            "index": 0,
            "name": "screenLine0",
            "value": "Hi ! ",
            "excluded": false,
        },
        {
            "index": 1,
            "name": "screenLineOob",
            "value": true,
            "excluded": false,
        },
        {
            "index": 2,
            "name": "row0Cell0",
            "value": "H",
            "excluded": false,
        },
        {
            "index": 3,
            "name": "rowNoArg",
            "value": true,
            "excluded": false,
        },
        {
            "index": 4,
            "name": "scrollLine0",
            "value": "prev ",
            "excluded": false,
        },
        {
            "index": 5,
            "name": "cursorCol",
            "value": 3,
            "excluded": false,
        },
        {
            "index": 6,
            "name": "exitCode",
            "value": 0,
            "excluded": false,
        },
        {
            "index": 7,
            "name": "gridCols",
            "value": 5,
            "excluded": false,
        },
    ]);

    // Also test run_extractors with plain JSON state and run_extractors_with_handle
    let rt2 = root.JsRuntime.new();
    let count2 = rt2.load_bombadil_runtime(`
        (() => {
            ${mock_bombadil_prelude()}
            makeExtractor("greeting", (state) => typeof state.greet === "function" ? state.greet() : state.msg);
        })()
    `);
    assert.equal(count2, 1);
    let json_snaps = rt2.run_extractors({ "msg": "from-json" });
    assert.equal(json_snaps, [
        {
            "index": 0,
            "name": "greeting",
            "value": "from-json",
            "excluded": false,
        },
    ]);
    let state_h = rt2.eval_handle("({ greet() { return 'from-handle'; } })");
    let handle_snaps = rt2.run_extractors_with_handle(state_h);
    assert.equal(handle_snaps, [
        {
            "index": 0,
            "name": "greeting",
            "value": "from-handle",
            "excluded": false,
        },
    ])
}

test "multiple isolated runtimes and concurrent calls on shared runtime" {
    let rt_a = root.JsRuntime.new();
    let rt_b = root.JsRuntime.new();

    rt_a.eval("globalThis.who = 'A';");
    rt_b.eval("globalThis.who = 'B';");
    assert.equal(rt_a.eval_string("who"), "A");
    assert.equal(rt_b.eval_string("who"), "B");

    // Concurrent spawned tasks safely share the same JsRuntime
    rt_a.eval(
        "let total = 0; function add(n) { total += n; return total; }",
    );
    let f1 = spawn { rt_a.eval_json("add(10)") };
    let f2 = spawn { rt_a.eval_json("add(20)") };
    let f3 = spawn { rt_a.eval_json("add(30)") };
    let _ = await f1;
    let _ = await f2;
    let _ = await f3;
    assert.equal(rt_a.eval_json("total"), 60)
}

test "same JS closure reuses handle_id with refcounted release" {
    let rt = root.JsRuntime.new();
    rt.eval("globalThis.sharedFn = (x) => x + 1;");
    assert.equal(rt.handle_count(), 0);

    // Acquiring the same JS function twice yields the identical handle_id (refcount = 2).
    let h1 = rt.eval_handle("sharedFn");
    let h2 = rt.eval_handle("sharedFn");
    assert.equal(h1, h2);
    assert.equal(rt.handle_count(), 1);

    // Distinct closures get distinct handle_ids.
    let h_other = rt.eval_handle("(x) => x + 1");
    assert.is_true(h_other != h1);
    assert.equal(rt.handle_count(), 2);

    // Releasing h1 once decrements refcount from 2 to 1; handle remains valid and callable.
    assert.is_true(rt.release_handle(h1));
    assert.equal(rt.handle_count(), 2);
    assert.equal(unwrap_js_value(rt.call_handle(h2, null, [41])), 42);

    // Second release drops refcount to 0 and removes the handle.
    assert.is_true(rt.release_handle(h2));
    assert.equal(rt.handle_count(), 1);
    assert.is_true(!rt.release_handle(h2));
    let gone_err = expect_js_error(() -> { rt.handle_type_of(h2) });
    assert.equal(gone_err.kind, root.JsErrorKind.InvalidArgument);

    // Releasing h_other brings handle_count back to 0.
    assert.is_true(rt.release_handle(h_other));
    assert.equal(rt.handle_count(), 0);

    // Bombadil spec + eval_thunk_tracked also deduplicates identical closure handles.
    let spec = rt.load_bombadil_spec(`
        (() => {
            ${mock_bombadil_prelude()}
            const sharedCheck = () => new Pure(true, "shared");
            return {
                p1: new Thunk(sharedCheck, "shared"),
                p2: new Thunk(() => new Thunk(sharedCheck, "shared"), "outer"),
                _actions: new ActionGenerator(() => []),
            };
        })()
    `);
    let p1 = spec.properties.find((p) -> { p.name == "p1" });
    let p2 = spec.properties.find((p) -> { p.name == "p2" });
    assert.not_null(p1);
    assert.not_null(p2);
    if let prop1: root.NamedFormula = p1 {
        if let prop2: root.NamedFormula = p2 {
            if let t1: root.FormulaThunk = prop1.formula {
                if let t2: root.FormulaThunk = prop2.formula {
                    assert.equal(rt.handle_count(), 2);
                    // Evaluating p2 returns the SAME `sharedCheck` closure -> same func_id, refcount = 2.
                    let tracked = rt.eval_thunk_tracked(t2.func_id);
                    if let inner: root.FormulaThunk = tracked.formula {
                        assert.equal(inner.func_id, t1.func_id);
                        assert.equal(rt.handle_count(), 2);
                        // Release both references to sharedCheck + the outer thunk -> 0 handles left.
                        assert.is_true(rt.release_handle(inner.func_id));
                        assert.equal(rt.handle_count(), 2);
                        assert.is_true(rt.release_handle(t1.func_id));
                        assert.equal(rt.handle_count(), 1);
                        assert.is_true(rt.release_handle(t2.func_id));
                        assert.equal(rt.handle_count(), 0);
                    } else {
                        assert.is_true(false);
                    }
                } else {
                    assert.is_true(false);
                }
            } else {
                assert.is_true(false);
            }
        }
    }
}
