// JavaScript bridge for terminal state serialization and generated action decoding.
// Port of `lib/bombadil-terminal/src/js.rs`.

function _decode_error(message: string) -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: "",
    }
}

function _expect_object(j: baml.json.json, context: string) -> map<string, baml.json.json>
    throws baml.json.DecodeError
{
    match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw _decode_error(`expected JSON object for ${context}`),
    }
}

function _require_field(
    obj: map<string, baml.json.json>,
    field: string,
    context: string,
) -> baml.json.json throws baml.json.DecodeError {
    obj.get(field) ?? throw _decode_error(`missing field \`${field}\` in ${context}`)
}

// ============================================================================
// JsTerminalSize & JsTerminalAction
// ============================================================================

/// JavaScript representation of a terminal size range (`{ rows, columns }`).
class JsTerminalSize {
    rows: bombadil.specification.js.JsRange,
    columns: bombadil.specification.js.JsRange,

    function from_terminal_size_range(
        size: bombadil_schema.terminal.TerminalSizeOf<bombadil.render.RangeInclusive<int>>,
    ) -> JsTerminalSize throws never {
        JsTerminalSize {
            rows: bombadil.specification.js.JsRange.from_int_range(size.rows),
            columns: bombadil.specification.js.JsRange.from_int_range(size.columns),
        }
    }

    function to_terminal_size_range(
        self,
    ) -> bombadil_schema.terminal.TerminalSizeOf<bombadil.render.RangeInclusive<int>>
        throws bombadil.specification.js.JsConversionError
    {
        bombadil_schema.terminal.TerminalSizeOf {
            rows: self.rows.to_u16_range(),
            columns: self.columns.to_u16_range(),
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "rows": baml.json.from(self.rows),
                "columns": baml.json.from(self.columns),
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "JsTerminalSize");
            JsTerminalSize {
                rows: baml.json.to<bombadil.specification.js.JsRange>(
                    _require_field(obj, "rows", "JsTerminalSize"),
                ),
                columns: baml.json.to<bombadil.specification.js.JsRange>(
                    _require_field(obj, "columns", "JsTerminalSize"),
                ),
            }
        }
    }
}

class JsTerminalActionTypeText {
    text: bombadil.specification.js.JsStringGenerator,
}

class JsTerminalActionResize {
    size: JsTerminalSize,
}

class JsTerminalActionClick {
    row: bombadil.specification.js.JsRange,
    column: bombadil.specification.js.JsRange,
}

class JsTerminalActionScrollUp {}

class JsTerminalActionScrollDown {}

type JsTerminalActionKind = JsTerminalActionTypeText
    | JsTerminalActionResize
    | JsTerminalActionClick
    | JsTerminalActionScrollUp
    | JsTerminalActionScrollDown;

/// Externally tagged JS action specification emitted by `@antithesishq/bombadil/terminal`.
class JsTerminalAction {
    kind: JsTerminalActionKind,

    function type_text(text: bombadil.specification.js.JsStringGenerator) -> JsTerminalAction
        throws never
    {
        JsTerminalAction {
            kind: JsTerminalActionTypeText { text: text },
        }
    }

    function resize(size: JsTerminalSize) -> JsTerminalAction throws never {
        JsTerminalAction {
            kind: JsTerminalActionResize { size: size },
        }
    }

    function click(
        row: bombadil.specification.js.JsRange,
        column: bombadil.specification.js.JsRange,
    ) -> JsTerminalAction throws never {
        JsTerminalAction {
            kind: JsTerminalActionClick {
                row: row,
                column: column,
            },
        }
    }

    function scroll_up() -> JsTerminalAction throws never {
        JsTerminalAction {
            kind: JsTerminalActionScrollUp {},
        }
    }

    function scroll_down() -> JsTerminalAction throws never {
        JsTerminalAction {
            kind: JsTerminalActionScrollDown {},
        }
    }

    function to_action_template(self) -> root.state.TerminalActionTemplate
        throws bombadil.specification.js.JsConversionError
    {
        match (self.kind) {
            let tt: JsTerminalActionTypeText =>
                root.state.TerminalActionTemplate.type_text(tt.text.to_string_generator()),
            let r: JsTerminalActionResize =>
                root.state.TerminalActionTemplate.resize(r.size.to_terminal_size_range()),
            JsTerminalActionScrollUp => root.state.TerminalActionTemplate.scroll_up(),
            JsTerminalActionScrollDown => root.state.TerminalActionTemplate.scroll_down(),
            let c: JsTerminalActionClick => root.state.TerminalActionTemplate.click(
                c.row.to_u16_range(),
                c.column.to_u16_range(),
            ),
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            match (self.kind) {
                let tt: JsTerminalActionTypeText => ({ "TypeText": baml.json.from(tt.text) }),
                let r: JsTerminalActionResize => ({ "Resize": baml.json.from(r.size) }),
                let c: JsTerminalActionClick => ({
                    "Click": {
                        "row": baml.json.from(c.row),
                        "column": baml.json.from(c.column),
                    },
                }),
                JsTerminalActionScrollUp => {
                    let empty: map<string, baml.json.json> = {};
                    { "ScrollUp": empty }
                },
                JsTerminalActionScrollDown => {
                    let empty: map<string, baml.json.json> = {};
                    { "ScrollDown": empty }
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = _expect_object(j, "JsTerminalAction");
            if (obj.has("TypeText")) {
                return JsTerminalAction.type_text(
                    baml.json.to<bombadil.specification.js.JsStringGenerator>(obj["TypeText"]),
                );
            }
            if (obj.has("Resize")) {
                return JsTerminalAction.resize(baml.json.to<JsTerminalSize>(obj["Resize"]));
            }
            if (obj.has("Click")) {
                let payload = _expect_object(obj["Click"], "JsTerminalAction.Click");
                return JsTerminalAction.click(
                    baml.json.to<bombadil.specification.js.JsRange>(
                        _require_field(payload, "row", "JsTerminalAction.Click"),
                    ),
                    baml.json.to<bombadil.specification.js.JsRange>(
                        _require_field(payload, "column", "JsTerminalAction.Click"),
                    ),
                );
            }
            if (obj.has("ScrollUp")) {
                _expect_object(obj["ScrollUp"], "JsTerminalAction.ScrollUp");
                return JsTerminalAction.scroll_up();
            }
            if (obj.has("ScrollDown")) {
                _expect_object(obj["ScrollDown"], "JsTerminalAction.ScrollDown");
                return JsTerminalAction.scroll_down();
            }
            throw _decode_error(
                "expected JsTerminalAction variant (`TypeText`, `Resize`, `Click`, `ScrollUp`, or `ScrollDown`)",
            );
        }
    }
}

/// Decodes a JSON action produced by a specification's action generator into a
/// validated `TerminalActionTemplate`. Suitable as `Verifier`'s `ActionConverter`.
function decode_generated_action(value: baml.json.json) -> root.state.TerminalActionTemplate
    throws bombadil.driver.DriverError
{
    let js_action = baml.json.to<JsTerminalAction>(value) catch (e) {
        baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
    };
    js_action.to_action_template() catch (e) {
        let ce: bombadil.specification.js.JsConversionError =>
            throw bombadil.driver.DriverError.new(ce.to_string()),
    }
}

// ============================================================================
// TerminalState -> JS JSON payload (for `boa_js.JsRuntime.run_terminal_extractors`)
// ============================================================================

/// The text of row `row_index` of `grid`, as JS `rowText` gives it: a space per
/// empty cell and nothing for wide-character continuation cells.
function row_text(grid: bombadil_schema.terminal.TerminalGrid, row_index: int) -> string
    throws never
{
    let parts: string[] = [];
    let col = 0;
    while (col < grid.size.columns) {
        let cell = grid.get(row_index, col);
        let text = match (cell) {
            let occ: bombadil_schema.terminal.TerminalCellOccupied => occ.contents,
            bombadil_schema.terminal.TerminalCellEmpty => " ",
            bombadil_schema.terminal.TerminalCellContinuation => "",
        };
        parts.push(text);
        col += 1;
    }
    parts.join("")
}

function _color_to_js_json(color: bombadil_schema.terminal.TerminalColor) -> baml.json.json
    throws never
{
    match (color) {
        bombadil_schema.terminal.TerminalColorNone => "None",
        let p: bombadil_schema.terminal.TerminalColorPalette => ({ "Palette": p.index }),
        let rgb: bombadil_schema.terminal.TerminalColorRgb =>
            ({ "RGB": { "r": rgb.r, "g": rgb.g, "b": rgb.b } }),
    }
}

function _underline_name(underline: bombadil_schema.terminal.TerminalUnderline) -> string
    throws never
{
    match (underline) {
        bombadil_schema.terminal.TerminalUnderline.None => "None",
        bombadil_schema.terminal.TerminalUnderline.Single => "Single",
        bombadil_schema.terminal.TerminalUnderline.Double => "Double",
        bombadil_schema.terminal.TerminalUnderline.Curly => "Curly",
        bombadil_schema.terminal.TerminalUnderline.Dotted => "Dotted",
        bombadil_schema.terminal.TerminalUnderline.Dashed => "Dashed",
    }
}

function _cursor_visual_style_name(
    visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle,
) -> string throws never {
    match (visual_style) {
        bombadil_schema.terminal.TerminalCursorVisualStyle.Bar => "Bar",
        bombadil_schema.terminal.TerminalCursorVisualStyle.Block => "Block",
        bombadil_schema.terminal.TerminalCursorVisualStyle.Underline => "Underline",
        bombadil_schema.terminal.TerminalCursorVisualStyle.BlockHollow => "BlockHollow",
        bombadil_schema.terminal.TerminalCursorVisualStyle.Unknown => "Unknown",
    }
}

function _style_to_js_json(style: bombadil_schema.terminal.TerminalStyle) -> baml.json.json
    throws never
{
    {
        "foregroundColor": _color_to_js_json(style.foreground_color),
        "backgroundColor": _color_to_js_json(style.background_color),
        "underlineColor": _color_to_js_json(style.underline_color),
        "underline": _underline_name(style.underline),
        "attributes": style.attributes.bits(),
    }
}

function _cell_to_js_json(cell: bombadil_schema.terminal.TerminalCell) -> baml.json.json
    throws never
{
    match (cell) {
        let empty: bombadil_schema.terminal.TerminalCellEmpty => ({
            "contents": " ",
            "wide": false,
            "style": _style_to_js_json(empty.style),
        }),
        let cont: bombadil_schema.terminal.TerminalCellContinuation => ({
            "contents": "",
            "wide": false,
            "style": _style_to_js_json(cont.style),
        }),
        let occ: bombadil_schema.terminal.TerminalCellOccupied => ({
            "contents": occ.contents,
            "wide": occ.wide,
            "style": _style_to_js_json(occ.style),
        }),
    }
}

function _size_to_js_json(size: bombadil_schema.terminal.TerminalSize) -> baml.json.json
    throws never
{
    { "columns": size.columns, "rows": size.rows }
}

function _grid_to_js_json(grid: bombadil_schema.terminal.TerminalGrid) -> baml.json.json
    throws never
{
    let rows: baml.json.json[] = [];
    let row_texts: baml.json.json[] = [];
    let r = 0;
    while (r < grid.size.rows) {
        let row_cells: baml.json.json[] = [];
        let c = 0;
        while (c < grid.size.columns) {
            row_cells.push(_cell_to_js_json(grid.get(r, c)));
            c += 1;
        }
        rows.push(row_cells);
        row_texts.push(row_text(grid, r));
        r += 1;
    }
    {
        "size": _size_to_js_json(grid.size),
        "rows": rows,
        "rowTexts": row_texts,
    }
}

function _cursor_to_js_json(cursor: bombadil_schema.terminal.TerminalCursor) -> baml.json.json
    throws never
{
    {
        "position": { "column": cursor.position.column, "row": cursor.position.row },
        "visible": cursor.visible,
        "blinking": cursor.blinking,
        "visualStyle": _cursor_visual_style_name(cursor.visual_style),
        "color": _color_to_js_json(cursor.color),
    }
}

function _action_to_js_json(action: root.state.TerminalAction) -> baml.json.json throws never {
    match (action.kind) {
        let tt: root.state.TerminalActionTypeText => ({ "TypeText": tt.text }),
        let r: root.state.TerminalActionResize =>
            ({ "Resize": { "size": _size_to_js_json(r.size) } }),
        root.state.TerminalActionScrollUp => {
            let empty: map<string, baml.json.json> = {};
            { "ScrollUp": empty }
        },
        root.state.TerminalActionScrollDown => {
            let empty: map<string, baml.json.json> = {};
            { "ScrollDown": empty }
        },
        let c: root.state.TerminalActionClick =>
            ({ "Click": { "row": c.row, "column": c.column } }),
    }
}

function _exit_status_to_js_json(
    status: bombadil_schema.terminal.ProcessExitStatus?,
) -> baml.json.json throws never {
    let s = status ?? return null;
    { "code": s.code, "signal": s.signal }
}

/// Encodes an optional `ProcessExitStatus` for Boa terminal extractors.
function exit_status_to_js_json(
    status: bombadil_schema.terminal.ProcessExitStatus?,
) -> baml.json.json throws never {
    _exit_status_to_js_json(status)
}

/// Encodes an optional `TerminalAction` for Boa terminal extractors.
function last_action_to_js_json(action: root.state.TerminalAction?) -> baml.json.json throws never {
    if let act: root.state.TerminalAction = action {
        _action_to_js_json(act)
    } else {
        null
    }
}

/// Encodes a `TerminalState` into the JSON structure matching `lib/bombadil-terminal/src/js.rs`.
function terminal_state_to_json(state: root.state.TerminalState) -> baml.json.json throws never {
    {
        "grid": _grid_to_js_json(state.grid()),
        "scrollback": _grid_to_js_json(state.scrollback()),
        "scrollOffset": state.scroll_offset,
        "cursor": _cursor_to_js_json(state.cursor),
        "exitStatus": exit_status_to_js_json(state.exit_status),
        "lastAction": last_action_to_js_json(state.last_action),
    }
}

/// Runs a specification's extractors over `state` using `extractor`, passing
/// `state.frame` zero-copy into `boa_js` (`RustObject::get::<GridSnapshot>()`).
function extract_terminal_snapshots(
    extractor: bombadil.specification.extract.SnapshotExtractor,
    state: root.state.TerminalState,
) -> bombadil_schema.Snapshot[] throws bombadil.driver.DriverError {
    let time = bombadil_schema.Time.from_system_time(state.timestamp);
    let runtime = extractor.runtime();
    let result_json = runtime.run_terminal_extractors(
        state.frame,
        exit_status_to_js_json(state.exit_status),
        last_action_to_js_json(state.last_action),
    ) catch (e) {
        let je: boa_js.JsError => {
            for (let entry in runtime.drain_console_logs()) {
                match (entry.level) {
                    boa_js.ConsoleLevel.Log => log.info(entry.message),
                    boa_js.ConsoleLevel.Warn => log.warn(entry.message),
                    boa_js.ConsoleLevel.Error => log.error(entry.message),
                }
            }
            throw bombadil.driver.DriverError.new(je.to_string());
        },
    };
    extractor.decode_results(result_json, time)
}

testset "js" {
    test "decode_all_js_terminal_action_variants" {
        let tt = decode_generated_action({ "TypeText": { "Text": [1, 8] } });
        assert.equal(
            tt,
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.text(
                    bombadil.render.RangeInclusive.new(1, 8),
                ),
            ),
        );

        let cs = decode_generated_action({ "TypeText": { "CharSet": [{ "Literal": "" }] } });
        assert.equal(
            cs,
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.charset([
                    bombadil.specification.generators.CharSetEntry.literal(""),
                ]),
            ),
        );

        let rz = decode_generated_action({ "Resize": { "rows": [10, 50], "columns": [40, 120] } });
        assert.equal(
            rz,
            root.state.TerminalActionTemplate.resize(bombadil_schema.terminal.TerminalSizeOf {
                columns: bombadil.render.RangeInclusive.new(40, 120),
                rows: bombadil.render.RangeInclusive.new(10, 50),
            }),
        );

        let clk = decode_generated_action({ "Click": { "row": [0, 23], "column": 5 } });
        assert.equal(
            clk,
            root.state.TerminalActionTemplate.click(
                bombadil.render.RangeInclusive.new(0, 23),
                bombadil.render.RangeInclusive.new(5, 5),
            ),
        );

        let empty: map<string, baml.json.json> = {};
        assert.equal(
            decode_generated_action({ "ScrollUp": empty }),
            root.state.TerminalActionTemplate.scroll_up(),
        );
        assert.equal(
            decode_generated_action({ "ScrollDown": empty }),
            root.state.TerminalActionTemplate.scroll_down(),
        )
    }

    test "decode_generated_action_rejects_invalid_inputs" {
        let bad_cases: baml.json.json[] = [
            { "Unknown": {} },
            { "Resize": { "rows": [-1, 10], "columns": [10, 20] } },
            { "Click": { "row": [10, 5], "column": 0 } },
            "not-an-object",
        ];
        for (let bad in bad_cases) {
            let failed = {
                decode_generated_action(bad);
                false
            } catch (e) {
                bombadil.driver.DriverError => true,
            };
            assert.is_true(failed);
        }
        assert.equal(bad_cases.length(), 4)
    }

    test "js_terminal_size_roundtrip" {
        let range = bombadil_schema.terminal.TerminalSizeOf {
            columns: bombadil.render.RangeInclusive.new(40, 120),
            rows: bombadil.render.RangeInclusive.new(10, 50),
        };
        let js_size = JsTerminalSize.from_terminal_size_range(range);
        let decoded = baml.json.decode<JsTerminalSize>(baml.json.stringify(js_size));
        assert.equal(decoded.to_terminal_size_range(), range)
    }

    test "row_text_handles_occupied_empty_and_continuation_cells" {
        let style = bombadil_schema.terminal.TerminalStyle.default();
        let grid = bombadil_schema.terminal.TerminalGrid.from_cells(
            bombadil_schema.terminal.TerminalSize {
                columns: 4,
                rows: 1,
            },
            [
                bombadil_schema.terminal.TerminalCellOccupied {
                    contents: "A",
                    wide: false,
                    style: style,
                },
                bombadil_schema.terminal.TerminalCellOccupied {
                    contents: "😎",
                    wide: true,
                    style: style,
                },
                bombadil_schema.terminal.TerminalCellContinuation { style: style },
                bombadil_schema.terminal.TerminalCellEmpty { style: style },
            ],
        );
        assert.equal(row_text(grid, 0), "A😎 ")
    }

    test "js_terminal_action_roundtrip_all_variants" {
        let variants: JsTerminalAction[] = [
            JsTerminalAction.type_text(bombadil.specification.js.JsStringGenerator.email()),
            JsTerminalAction.resize(JsTerminalSize {
                rows: bombadil.specification.js.JsRange.pair(10.0, 40.0),
                columns: bombadil.specification.js.JsRange.fixed(80.0),
            }),
            JsTerminalAction.click(
                bombadil.specification.js.JsRange.pair(0.0, 23.0),
                bombadil.specification.js.JsRange.pair(0.0, 79.0),
            ),
            JsTerminalAction.scroll_up(),
            JsTerminalAction.scroll_down(),
        ];
        for (let action in variants) {
            let encoded = baml.json.stringify(action);
            let decoded = baml.json.decode<JsTerminalAction>(encoded);
            assert.equal(decoded, action);
        }
        assert.equal(variants.length(), 5)
    }

    test "decode_generated_action_email_and_regexp_generators" {
        assert.equal(
            decode_generated_action({ "TypeText": "Email" }),
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.email(),
            ),
        );
        assert.equal(
            decode_generated_action({ "TypeText": { "Regexp": "[0-9]+" } }),
            root.state.TerminalActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.regexp("[0-9]+"),
            ),
        )
    }

    test "decode_generated_action_rejects_invalid_scroll_and_missing_fields" {
        let bad_cases: baml.json.json[] = [
            { "ScrollUp": 123 },
            { "ScrollDown": "bad" },
            { "Click": { "row": 0 } },
            { "Resize": { "rows": 10 } },
            { "Click": { "row": 0, "column": 70000 } },
        ];
        for (let bad in bad_cases) {
            let failed = {
                decode_generated_action(bad);
                false
            } catch (e) {
                bombadil.driver.DriverError => true,
            };
            assert.is_true(failed);
        }
        assert.equal(bad_cases.length(), 5)
    }

    test "terminal_state_to_json_cursor_styles_and_colors" {
        let styles: (bombadil_schema.terminal.TerminalCursorVisualStyle, string)[] = [
            (
                bombadil_schema.terminal.TerminalCursorVisualStyle.Bar,
                "Bar",
            ),
            (
                bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                "Block",
            ),
            (
                bombadil_schema.terminal.TerminalCursorVisualStyle.Underline,
                "Underline",
            ),
            (
                bombadil_schema.terminal.TerminalCursorVisualStyle.BlockHollow,
                "BlockHollow",
            ),
            (
                bombadil_schema.terminal.TerminalCursorVisualStyle.Unknown,
                "Unknown",
            ),
        ];
        for (let pair in styles) {
            assert.equal(_cursor_visual_style_name(pair.0), pair.1);
        }
        assert.equal(
            _color_to_js_json(bombadil_schema.terminal.TerminalColorNone {}),
            "None",
        );
        assert.equal(
            _color_to_js_json(bombadil_schema.terminal.TerminalColorPalette { index: 42 }),
            { "Palette": 42 },
        );
        assert.equal(
            _color_to_js_json(bombadil_schema.terminal.TerminalColorRgb {
                r: 1,
                g: 2,
                b: 3,
            }),
            { "RGB": { "r": 1, "g": 2, "b": 3 } },
        )
    }

    test "terminal_state_to_json_all_last_action_variants" {
        // TypeText payload in JS state is a bare string, matching Rust `js.rs`.
        assert.equal(
            _action_to_js_json(root.state.TerminalAction.type_text("abc")),
            { "TypeText": "abc" },
        );
        assert.equal(
            _action_to_js_json(root.state.TerminalAction.resize(
                bombadil_schema.terminal.TerminalSize {
                    columns: 80,
                    rows: 24,
                },
            )),
            { "Resize": { "size": { "columns": 80, "rows": 24 } } },
        );
        assert.equal(_action_to_js_json(root.state.TerminalAction.click(3, 5)), {
            "Click": { "row": 3, "column": 5 },
        });
        let empty: map<string, baml.json.json> = {};
        assert.equal(_action_to_js_json(root.state.TerminalAction.scroll_up()), {
            "ScrollUp": empty,
        });
        assert.equal(
            _action_to_js_json(root.state.TerminalAction.scroll_down()),
            { "ScrollDown": empty },
        )
    }

    test "terminal_state_to_json_exit_status_with_signal" {
        assert.equal(_exit_status_to_js_json(null), null);
        assert.equal(
            _exit_status_to_js_json(bombadil_schema.terminal.ProcessExitStatus {
                code: 137,
                signal: "SIGKILL",
            }),
            { "code": 137, "signal": "SIGKILL" },
        )
    }

    test "terminal_state_to_json_cell_styles_and_attributes" {
        let style = bombadil_schema.terminal.TerminalStyle {
            foreground_color: bombadil_schema.terminal.TerminalColorPalette { index: 2 },
            background_color: bombadil_schema.terminal.TerminalColorNone {},
            underline_color: bombadil_schema.terminal.TerminalColorRgb { r: 9, g: 8, b: 7 },
            underline: bombadil_schema.terminal.TerminalUnderline.Curly,
            attributes: bombadil_schema.terminal.TerminalAttributes.bold()
                | bombadil_schema.terminal.TerminalAttributes.italic(),
        };
        let cell_json = _cell_to_js_json(bombadil_schema.terminal.TerminalCellOccupied {
            contents: "Z",
            wide: false,
            style: style,
        });
        assert.equal(cell_json, {
            "contents": "Z",
            "wide": false,
            "style": {
                "foregroundColor": { "Palette": 2 },
                "backgroundColor": "None",
                "underlineColor": { "RGB": { "r": 9, "g": 8, "b": 7 } },
                "underline": "Curly",
                "attributes": 3,
            },
        })
    }

    test "runs_terminal_extractors_against_state" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const row0 = extract((state) => state.grid.rowText(0).trimEnd());
            export const cellCount = extract((state) => state.grid.row(0).length);
            export const cursorPos = extract((state) => ({
                row: state.cursor.position.row,
                col: state.cursor.position.column,
                style: state.cursor.visualStyle,
            }));
            export const exited = extract((state) => state.exitStatus);
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);

        let extractor = bombadil.specification.extract.SnapshotExtractor.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 5,
            rows: 1,
        };
        let style = bombadil_schema.terminal.TerminalStyle.default();
        let grid = bombadil_schema.terminal.TerminalGrid.from_cells(size, [
            bombadil_schema.terminal.TerminalCellOccupied {
                contents: "h",
                wide: false,
                style: style,
            },
            bombadil_schema.terminal.TerminalCellOccupied {
                contents: "i",
                wide: false,
                style: style,
            },
            bombadil_schema.terminal.TerminalCellEmpty { style: style },
            bombadil_schema.terminal.TerminalCellEmpty { style: style },
            bombadil_schema.terminal.TerminalCellEmpty { style: style },
        ]);
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            grid,
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 5,
                rows: 0,
            }),
            0,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 2, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Underline,
                color: bombadil_schema.terminal.TerminalColorRgb { r: 1, g: 2, b: 3 },
            },
            bombadil_schema.terminal.ProcessExitStatus {
                signal: null,
                code: 0,
            },
            root.state.TerminalAction.type_text("hi"),
            null,
        );

        let snapshots = extract_terminal_snapshots(extractor, state);
        assert.equal(snapshots.length(), 4);
        assert.equal(snapshots[0].value, "hi");
        assert.equal(snapshots[1].value, 5);
        assert.equal(snapshots[2].value, {
            "row": 0,
            "col": 2,
            "style": "Underline",
        });
        assert.equal(snapshots[3].value, { "code": 0, "signal": null })
    }

    test "extractor_receives_scroll_offset_and_last_action" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const offset = extract((state) => state.scrollOffset);
            export const lastAct = extract((state) => state.lastAction);
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);
        let extractor = bombadil.specification.extract.SnapshotExtractor.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 4,
            rows: 1,
        };
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 4,
                rows: 0,
            }),
            12,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 0, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            root.state.TerminalAction.click(1, 2),
            null,
        );
        let snapshots = extract_terminal_snapshots(extractor, state);
        assert.equal(snapshots.length(), 2);
        assert.equal(snapshots[0].value, 12);
        assert.equal(snapshots[1].value, { "Click": { "row": 1, "column": 2 } })
    }

    test "extractor_out_of_bounds_row_returns_undefined" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const oobText = extract((state) => state.grid.rowText(99) === undefined);
            export const oobRow = extract((state) => state.grid.row(99) === undefined);
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);
        let extractor = bombadil.specification.extract.SnapshotExtractor.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 4,
            rows: 1,
        };
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 4,
                rows: 0,
            }),
            0,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 0, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            null,
            null,
        );
        let snapshots = extract_terminal_snapshots(extractor, state);
        assert.equal(snapshots[0].value, true);
        assert.equal(snapshots[1].value, true)
    }

    test "extractor_console_logging_does_not_fail" {
        let bundle_code = bombadil.specification.bundler.bundle_source(`
            import { actions, extract } from "@antithesishq/bombadil/terminal";

            export const ping = extract((state) => {
                console.log("extractor info");
                console.warn("extractor warn");
                return state.grid.size.columns;
            });
            export const noop = actions(() => [{ TypeText: { CharSet: [{ Literal: "" }] } }]);
        `);
        let extractor = bombadil.specification.extract.SnapshotExtractor.initialize(bundle_code);
        let size = bombadil_schema.terminal.TerminalSize {
            columns: 8,
            rows: 1,
        };
        let state = root.state.TerminalState.from_grids(
            baml.time.Instant.now(),
            bombadil_schema.terminal.TerminalGrid.with_size(size),
            bombadil_schema.terminal.TerminalGrid.with_size(bombadil_schema.terminal.TerminalSize {
                columns: 8,
                rows: 0,
            }),
            0,
            bombadil_schema.terminal.TerminalCursor {
                position: bombadil_schema.terminal.TerminalCursorPosition { column: 0, row: 0 },
                visible: true,
                blinking: false,
                visual_style: bombadil_schema.terminal.TerminalCursorVisualStyle.Block,
                color: bombadil_schema.terminal.TerminalColorNone {},
            },
            null,
            null,
            null,
        );
        let snapshots = extract_terminal_snapshots(extractor, state);
        assert.equal(snapshots.length(), 1);
        assert.equal(snapshots[0].value, 8)
    }
}
