// Property tests for the browser defaults' console error extractor cells.
// Port of `lib/bombadil/src/specification/console_errors_tests.rs`.

class _ConsoleErrorHarness {
    rt: boa_js.JsRuntime,
    fn_handle: int,

    function new() -> _ConsoleErrorHarness
        throws root.specification.result.SpecificationError | boa_js.JsError
    {
        let bundle_code = root.specification.bundler.bundle_source(
            `export { noConsoleErrors } from "@antithesishq/bombadil/browser/defaults/properties";`,
        );
        let rt = boa_js.JsRuntime.new();
        rt.eval(bundle_code);
        let fn_handle = rt.eval_handle(
            `(console) => Object.fromEntries(__bombadilRequire("@antithesishq/bombadil").runtime.extractors.filter((extractor) => extractor.name?.startsWith("consoleError")).map((extractor) => [extractor.name, extractor.run({ console })]))`,
        );
        _ConsoleErrorHarness {
            rt: rt,
            fn_handle: fn_handle,
        }
    }

    function run(self, console: baml.json.json) -> map<string, baml.json.json> throws never {
        let res = self.rt.call_handle(self.fn_handle, null, [console]) catch (e) {
            let je: boa_js.JsError => baml.sys.panic(je.to_string()),
        };
        let val = match (res) {
            let v: boa_js.JsValue => v.value,
            boa_js.JsUndefined => baml.sys.panic("consoleError cells returned undefined"),
        };
        match (val) {
            let obj: map<string, baml.json.json> => obj,
            _ => baml.sys.panic("expected object from consoleError cells"),
        }
    }
}

function _console_entry_gen() -> hegel_test.Generator<baml.json.json> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.json.json {
        let level = if (tc.draw(hegel_test.booleans())) {
            "error"
        } else {
            "warning"
        };
        let lines = tc.draw(hegel_test.lists(hegel_test.text(max_len = 16), 0, 3));
        let lines_json: baml.json.json[] = lines.map((s) -> {
            let j: baml.json.json = s;
            j
        });
        let num = tc.draw(hegel_test.integers(-100000, 100000));
        let frame: baml.json.json = { "name": "f", "line": 1, "column": 2, "url": "a.js" };
        let stack_trace: baml.json.json = if (tc.draw(hegel_test.booleans())) {
            [frame]
        } else {
            null
        };
        {
            "timestamp": 1.0,
            "level": level,
            "args": [lines.join("\n"), num, { "lines": lines_json }],
            "stackTrace": stack_trace,
        }
    })
}

testset "console_errors" {
    test "console_error_cells_have_one_item_for_each_error" {
        let harness = _ConsoleErrorHarness.new();
        hegel_test.hegel(
            (tc) -> {
                let console = tc.draw(hegel_test.lists(_console_entry_gen(), 0, 5));
                let error_count = console
                    .filter((entry) -> {
                        match (entry) {
                            let obj: map<string, baml.json.json> => obj.get("level") == "error",
                            _ => false,
                        }
                    })
                    .length();

                let cells = harness.run(console);
                let entries = match (cells["consoleErrorEntries"]) {
                    let arr: baml.json.json[] => arr,
                    _ => baml.sys.panic("expected consoleErrorEntries array"),
                };
                let abstracted = match (cells["consoleErrors"]) {
                    let arr: baml.json.json[] => arr,
                    _ => baml.sys.panic("expected consoleErrors array"),
                };

                assert.equal(entries.length(), error_count);
                assert.is_true(entries.every((entry) -> {
                    match (entry) {
                        let obj: map<string, baml.json.json> => obj.get("level") == "error",
                        _ => false,
                    }
                }));
                assert.equal(abstracted.length(), error_count);
                assert.is_true(abstracted.every((err) -> {
                    match (err) {
                        let obj: map<string, baml.json.json> => match (obj["message"]) {
                            let msg: string => !msg.includes("\n"),
                            _ => false,
                        },
                        _ => false,
                    }
                }));
            },
            cases = 50,
        );
        assert.is_true(true)
    }
}
