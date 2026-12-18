// Core browser action and action-template data types.
// Shared between `root.convert`, `root.render`, `root.js_action`, and `root.browser.actions`.
// Port of data definitions from `lib/bombadil-browser/src/browser/actions.rs`.

class ActionBack {}

class ActionForward {}

class ActionClick<F64> {
    fingerprint: bombadil_schema.browser.Fingerprint,
    point: root.geometry.Point<F64>,
}

class ActionDoubleClick<F64> {
    fingerprint: bombadil_schema.browser.Fingerprint,
    point: root.geometry.Point<F64>,
}

class ActionHover<F64> {
    fingerprint: bombadil_schema.browser.Fingerprint,
    point: root.geometry.Point<F64>,
}

class ActionTypeText<Text> {
    text: Text,
}

class ActionPressKey {
    code: int,
}

class ActionScroll<F64> {
    origin: root.geometry.Point<F64>,
    delta: root.geometry.Point<F64>,
}

class ActionReload {}

class ActionWait {}

class ActionSetFileInputFiles {
    selector: string,
    files: string[],
}

class ActionMouseDrag<U8, U64, F64> {
    from: root.geometry.Point<F64>,
    to: root.geometry.Point<F64>,
    steps: U8,
    delay_millis: U64,
}

class ActionSetViewport<U16> {
    width: U16,
    height: U16,
}

class ActionCustom {
    name: string,
    arguments: baml.json.json[],
}

/// Parameterized browser action union mirroring Rust's
/// `BrowserAction<U8, U16, U64, F64, Text>`.
type BrowserActionKind<U8, U16, U64, F64, Text> = ActionBack
    | ActionForward
    | ActionClick<F64>
    | ActionDoubleClick<F64>
    | ActionHover<F64>
    | ActionTypeText<Text>
    | ActionPressKey
    | ActionScroll<F64>
    | ActionReload
    | ActionWait
    | ActionSetFileInputFiles
    | ActionMouseDrag<U8, U64, F64>
    | ActionSetViewport<U16>
    | ActionCustom;

type ConcreteActionKind = BrowserActionKind<int, int, int, float, string>;

type TemplateActionKind = BrowserActionKind<
    bombadil.render.RangeInclusive<int>,
    bombadil.render.RangeInclusive<int>,
    bombadil.render.RangeInclusive<int>,
    bombadil.render.RangeInclusive<float>,
    bombadil.specification.generators.StringGenerator,
>;

/// A concrete browser action ready to execute via CDP or record in a trace.
class BrowserAction {
    kind: ConcreteActionKind,

    function back() -> BrowserAction throws never {
        BrowserAction {
            kind: ActionBack {},
        }
    }

    function forward() -> BrowserAction throws never {
        BrowserAction {
            kind: ActionForward {},
        }
    }

    function click(
        fingerprint: bombadil_schema.browser.Fingerprint,
        point: root.geometry.Point<float>,
    ) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionClick<float> {
                fingerprint: fingerprint,
                point: point,
            },
        }
    }

    function double_click(
        fingerprint: bombadil_schema.browser.Fingerprint,
        point: root.geometry.Point<float>,
    ) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionDoubleClick<float> {
                fingerprint: fingerprint,
                point: point,
            },
        }
    }

    function hover(
        fingerprint: bombadil_schema.browser.Fingerprint,
        point: root.geometry.Point<float>,
    ) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionHover<float> {
                fingerprint: fingerprint,
                point: point,
            },
        }
    }

    function type_text(text: string) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionTypeText<string> { text: text },
        }
    }

    function press_key(code: int) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionPressKey { code: code },
        }
    }

    function scroll(
        origin: root.geometry.Point<float>,
        delta: root.geometry.Point<float>,
    ) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionScroll<float> {
                origin: origin,
                delta: delta,
            },
        }
    }

    function reload() -> BrowserAction throws never {
        BrowserAction {
            kind: ActionReload {},
        }
    }

    function wait() -> BrowserAction throws never {
        BrowserAction {
            kind: ActionWait {},
        }
    }

    function set_file_input_files(selector: string, files: string[]) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionSetFileInputFiles {
                selector: selector,
                files: files,
            },
        }
    }

    function mouse_drag(
        from: root.geometry.Point<float>,
        to: root.geometry.Point<float>,
        steps: int,
        delay_millis: int,
    ) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionMouseDrag<int, int, float> {
                from: from,
                to: to,
                steps: steps,
                delay_millis: delay_millis,
            },
        }
    }

    function set_viewport(width: int, height: int) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionSetViewport<int> {
                width: width,
                height: height,
            },
        }
    }

    function custom(name: string, arguments: baml.json.json[]) -> BrowserAction throws never {
        BrowserAction {
            kind: ActionCustom {
                name: name,
                arguments: arguments,
            },
        }
    }

    /// Executes this concrete action against `session_id` over `connection`.
    function apply(
        self,
        connection: cdp.Connection,
        session_id: cdp_protocol.browser_protocol.target.SessionId,
        unique_context_id: string?,
        options: ActionOptions,
    ) -> void throws ActionError {
        apply_browser_action(self, connection, session_id, unique_context_id, options);
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            _action_kind_to_json<int, int, int, float, string>(self.kind)
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let schema_action = baml.json.to<bombadil_schema.browser.BrowserAction>(j);
            root.convert.schema_action_to_internal(schema_action)
        }
    }
}

/// An action template parameterized by inclusive ranges and `StringGenerator`.
class BrowserActionTemplate {
    kind: TemplateActionKind,

    function back() -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionBack {},
        }
    }

    function forward() -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionForward {},
        }
    }

    function click(
        fingerprint: bombadil_schema.browser.Fingerprint,
        point: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionClick<bombadil.render.RangeInclusive<float>> {
                fingerprint: fingerprint,
                point: point,
            },
        }
    }

    function double_click(
        fingerprint: bombadil_schema.browser.Fingerprint,
        point: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionDoubleClick<bombadil.render.RangeInclusive<float>> {
                fingerprint: fingerprint,
                point: point,
            },
        }
    }

    function hover(
        fingerprint: bombadil_schema.browser.Fingerprint,
        point: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionHover<bombadil.render.RangeInclusive<float>> {
                fingerprint: fingerprint,
                point: point,
            },
        }
    }

    function type_text(
        text: bombadil.specification.generators.StringGenerator,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionTypeText<bombadil.specification.generators.StringGenerator> { text: text },
        }
    }

    function press_key(code: int) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionPressKey { code: code },
        }
    }

    function scroll(
        origin: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
        delta: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionScroll<bombadil.render.RangeInclusive<float>> {
                origin: origin,
                delta: delta,
            },
        }
    }

    function reload() -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionReload {},
        }
    }

    function wait() -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionWait {},
        }
    }

    function set_file_input_files(selector: string, files: string[]) -> BrowserActionTemplate
        throws never
    {
        BrowserActionTemplate {
            kind: ActionSetFileInputFiles {
                selector: selector,
                files: files,
            },
        }
    }

    function mouse_drag(
        from: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
        to: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
        steps: bombadil.render.RangeInclusive<int>,
        delay_millis: bombadil.render.RangeInclusive<int>,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionMouseDrag<
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<float>,
            > {
                from: from,
                to: to,
                steps: steps,
                delay_millis: delay_millis,
            },
        }
    }

    function set_viewport(
        width: bombadil.render.RangeInclusive<int>,
        height: bombadil.render.RangeInclusive<int>,
    ) -> BrowserActionTemplate throws never {
        BrowserActionTemplate {
            kind: ActionSetViewport<bombadil.render.RangeInclusive<int>> {
                width: width,
                height: height,
            },
        }
    }

    function custom(name: string, arguments: baml.json.json[]) -> BrowserActionTemplate
        throws never
    {
        BrowserActionTemplate {
            kind: ActionCustom {
                name: name,
                arguments: arguments,
            },
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            _action_kind_to_json<
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<float>,
                bombadil.specification.generators.StringGenerator,
            >(self.kind)
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            _template_from_json(j)
        }
    }
}

function _action_kind_to_json<U8, U16, U64, F64, Text>(
    kind: BrowserActionKind<U8, U16, U64, F64, Text>,
) -> baml.json.json throws baml.json.SerializationError {
    match (kind) {
        ActionBack => "Back",
        ActionForward => "Forward",
        let c: ActionClick<F64> => ({
            "Click": {
                "fingerprint": baml.json.from(c.fingerprint),
                "point": baml.json.from(c.point),
            },
        }),
        let c: ActionDoubleClick<F64> => ({
            "DoubleClick": {
                "fingerprint": baml.json.from(c.fingerprint),
                "point": baml.json.from(c.point),
            },
        }),
        let c: ActionHover<F64> => ({
            "Hover": {
                "fingerprint": baml.json.from(c.fingerprint),
                "point": baml.json.from(c.point),
            },
        }),
        let t: ActionTypeText<Text> => ({ "TypeText": { "text": baml.json.from(t.text) } }),
        let k: ActionPressKey => ({ "PressKey": { "code": k.code } }),
        let s: ActionScroll<F64> => ({
            "Scroll": {
                "origin": baml.json.from(s.origin),
                "delta": baml.json.from(s.delta),
            },
        }),
        ActionReload => "Reload",
        ActionWait => "Wait",
        let f: ActionSetFileInputFiles => ({
            "SetFileInputFiles": { "selector": f.selector, "files": baml.json.from(f.files) },
        }),
        let d: ActionMouseDrag<U8, U64, F64> => ({
            "MouseDrag": {
                "from": baml.json.from(d.from),
                "to": baml.json.from(d.to),
                "steps": baml.json.from(d.steps),
                "delay_millis": baml.json.from(d.delay_millis),
            },
        }),
        let v: ActionSetViewport<U16> => ({
            "SetViewport": {
                "width": baml.json.from(v.width),
                "height": baml.json.from(v.height),
            },
        }),
        let c: ActionCustom => ({ "Custom": { "name": c.name, "arguments": c.arguments } }),
    }
}

function _decode_err(message: string) -> baml.json.DecodeError throws never {
    baml.json.DecodeError {
        message: message,
        path: "",
    }
}

function _expect_obj(j: baml.json.json, label: string) -> map<string, baml.json.json>
    throws baml.json.DecodeError
{
    match (j) {
        let m: map<string, baml.json.json> => m,
        _ => throw _decode_err(`expected JSON object for ${label}`),
    }
}

function _req_field(obj: map<string, baml.json.json>, key: string) -> baml.json.json
    throws baml.json.DecodeError
{
    obj.get(key) ?? throw _decode_err(`missing required field '${key}'`)
}

function _decode_point_range_f64(
    j: baml.json.json,
) -> root.geometry.Point<bombadil.render.RangeInclusive<float>> throws baml.json.DecodeError {
    let obj = _expect_obj(j, "Point");
    let x = baml.json.to<bombadil.render.RangeInclusive<float>>(_req_field(obj, "x"));
    let y = baml.json.to<bombadil.render.RangeInclusive<float>>(_req_field(obj, "y"));
    root.geometry.Point.new(x, y)
}

function _template_from_json(j: baml.json.json) -> BrowserActionTemplate
    throws baml.json.DecodeError
{
    match (j) {
        "Back" => return BrowserActionTemplate.back(),
        "Forward" => return BrowserActionTemplate.forward(),
        "Reload" => return BrowserActionTemplate.reload(),
        "Wait" => return BrowserActionTemplate.wait(),
        _ => {},
    }
    let outer = _expect_obj(j, "BrowserActionTemplate");
    let keys: string[] = outer.keys().collect();
    if (keys.length() != 1) {
        throw _decode_err(
            "expected single-key tagged object for BrowserActionTemplate",
        );
    }
    let tag = keys[0];
    let inner = _expect_obj(outer[tag], tag);
    match (tag) {
        "Click" => BrowserActionTemplate.click(
            baml.json.to<bombadil_schema.browser.Fingerprint>(_req_field(inner, "fingerprint")),
            _decode_point_range_f64(_req_field(inner, "point")),
        ),
        "DoubleClick" => BrowserActionTemplate.double_click(
            baml.json.to<bombadil_schema.browser.Fingerprint>(_req_field(inner, "fingerprint")),
            _decode_point_range_f64(_req_field(inner, "point")),
        ),
        "Hover" => BrowserActionTemplate.hover(
            baml.json.to<bombadil_schema.browser.Fingerprint>(_req_field(inner, "fingerprint")),
            _decode_point_range_f64(_req_field(inner, "point")),
        ),
        "TypeText" => BrowserActionTemplate.type_text(
            baml.json.to<bombadil.specification.generators.StringGenerator>(
                _req_field(inner, "text"),
            ),
        ),
        "PressKey" => BrowserActionTemplate.press_key(baml.json.to<int>(_req_field(inner, "code"))),
        "Scroll" => BrowserActionTemplate.scroll(
            _decode_point_range_f64(_req_field(inner, "origin")),
            _decode_point_range_f64(_req_field(inner, "delta")),
        ),
        "SetFileInputFiles" => BrowserActionTemplate.set_file_input_files(
            baml.json.to<string>(_req_field(inner, "selector")),
            baml.json.to<string[]>(_req_field(inner, "files")),
        ),
        "MouseDrag" => BrowserActionTemplate.mouse_drag(
            _decode_point_range_f64(_req_field(inner, "from")),
            _decode_point_range_f64(_req_field(inner, "to")),
            baml.json.to<bombadil.render.RangeInclusive<int>>(_req_field(inner, "steps")),
            baml.json.to<bombadil.render.RangeInclusive<int>>(_req_field(inner, "delay_millis")),
        ),
        "SetViewport" => BrowserActionTemplate.set_viewport(
            baml.json.to<bombadil.render.RangeInclusive<int>>(_req_field(inner, "width")),
            baml.json.to<bombadil.render.RangeInclusive<int>>(_req_field(inner, "height")),
        ),
        "Custom" => {
            let args = match (_req_field(inner, "arguments")) {
                let arr: baml.json.json[] => arr,
                _ => throw _decode_err("expected array for Custom.arguments"),
            };
            BrowserActionTemplate.custom(baml.json.to<string>(_req_field(inner, "name")), args)
        },
        _ => throw _decode_err(`unknown BrowserActionTemplate variant '${tag}'`),
    }
}
