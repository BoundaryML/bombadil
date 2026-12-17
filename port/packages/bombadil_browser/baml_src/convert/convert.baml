// Conversions between internal browser types and `bombadil_schema` wire types.
// Port of `lib/bombadil-browser/src/convert.rs`.

// Re-export core conversion types and helpers from `bombadil.specification.convert`.
type PrettyFunction = bombadil.specification.convert.PrettyFunction;

type ToSchema<Output> = bombadil.specification.convert.ToSchema<Output>;

type ToInternal<Output> = bombadil.specification.convert.ToInternal<Output>;

/// Replaces each `RuntimeFunction` in `formula` with its `PrettyFunction` label.
function formula_with_pretty_functions(
    formula: bombadil.specification.convert.RuntimeFormula,
) -> bombadil.specification.convert.PrettyFormula throws never {
    bombadil.specification.convert.formula_with_pretty_functions(formula)
}

/// Replaces each `RuntimeFunction` in `violation` with its `PrettyFunction` label.
function violation_with_pretty_functions(
    violation: bombadil.specification.convert.RuntimeViolation,
) -> bombadil.specification.convert.PrettyViolation throws never {
    bombadil.specification.convert.violation_with_pretty_functions(violation)
}

/// Converts an internal `Point<float>` to `bombadil_schema.Point`.
function point_to_schema(point: root.geometry.Point<float>) -> bombadil_schema.Point throws never {
    bombadil_schema.Point {
        x: point.x,
        y: point.y,
    }
}

/// Converts a `bombadil_schema.Point` to internal `Point<float>`.
function schema_point_to_internal(point: bombadil_schema.Point) -> root.geometry.Point<float>
    throws never
{
    root.geometry.Point {
        x: point.x,
        y: point.y,
    }
}

/// Converts internal `Resources` to `bombadil_schema.browser.Resources`.
function resources_to_schema(
    resources: root.browser.state.Resources,
) -> bombadil_schema.browser.Resources throws never {
    bombadil_schema.browser.Resources {
        js_heap_used: resources.js_heap_used,
        js_heap_total: resources.js_heap_total,
        dom_nodes: resources.dom_nodes,
        documents: resources.documents,
        js_event_listeners: resources.js_event_listeners,
        layout_objects: resources.layout_objects,
        timestamp: resources.timestamp,
        thread_time: resources.thread_time,
        task_duration: resources.task_duration,
        script_duration: resources.script_duration,
    }
}

/// Converts an internal `BrowserAction` to `bombadil_schema.browser.BrowserAction`.
function action_to_schema(
    action: root.browser.actions.BrowserAction,
) -> bombadil_schema.browser.BrowserAction throws never {
    match (action.kind) {
        root.browser.actions.ActionBack => bombadil_schema.browser.BrowserActionBack {},
        root.browser.actions.ActionForward => bombadil_schema.browser.BrowserActionForward {},
        let c: root.browser.actions.ActionClick<float> => bombadil_schema.browser.BrowserActionClick {
            fingerprint: c.fingerprint,
            point: point_to_schema(c.point),
        },
        let dc: root.browser.actions.ActionDoubleClick<float> => bombadil_schema.browser.BrowserActionDoubleClick {
            fingerprint: dc.fingerprint,
            point: point_to_schema(dc.point),
            delay_millis: null,
        },
        let h: root.browser.actions.ActionHover<float> => bombadil_schema.browser.BrowserActionHover {
            fingerprint: h.fingerprint,
            point: point_to_schema(h.point),
        },
        let t: root.browser.actions.ActionTypeText<string> => bombadil_schema.browser.BrowserActionTypeText {
            text: t.text,
            delay_millis: null,
        },
        let k: root.browser.actions.ActionPressKey =>
            bombadil_schema.browser.BrowserActionPressKey { code: k.code },
        let s: root.browser.actions.ActionScroll<float> => bombadil_schema.browser.BrowserActionScroll {
            origin: point_to_schema(s.origin),
            delta: point_to_schema(s.delta),
        },
        root.browser.actions.ActionReload => bombadil_schema.browser.BrowserActionReload {},
        root.browser.actions.ActionWait => bombadil_schema.browser.BrowserActionWait {},
        let f: root.browser.actions.ActionSetFileInputFiles => bombadil_schema.browser.BrowserActionSetFileInputFiles {
            selector: f.selector,
            files: f.files,
        },
        let d: root.browser.actions.ActionMouseDrag<int, int, float> => bombadil_schema.browser.BrowserActionMouseDrag {
            from: point_to_schema(d.from),
            to: point_to_schema(d.to),
            steps: d.steps,
            delay_millis: d.delay_millis,
        },
        let v: root.browser.actions.ActionSetViewport<int> => bombadil_schema.browser.BrowserActionSetViewport {
            width: v.width,
            height: v.height,
        },
        let cu: root.browser.actions.ActionCustom => bombadil_schema.browser.BrowserActionCustom {
            name: cu.name,
            arguments: cu.arguments,
        },
    }
}

/// Converts a `bombadil_schema.browser.BrowserAction` to internal `BrowserAction`.
function schema_action_to_internal(
    action: bombadil_schema.browser.BrowserAction,
) -> root.browser.actions.BrowserAction throws never {
    match (action) {
        bombadil_schema.browser.BrowserActionBack => root.browser.actions.BrowserAction.back(),
        bombadil_schema.browser.BrowserActionForward =>
            root.browser.actions.BrowserAction.forward(),
        let c: bombadil_schema.browser.BrowserActionClick => root.browser.actions.BrowserAction.click(
            c.fingerprint,
            schema_point_to_internal(c.point),
        ),
        let dc: bombadil_schema.browser.BrowserActionDoubleClick => root.browser.actions.BrowserAction.double_click(
            dc.fingerprint,
            schema_point_to_internal(dc.point),
        ),
        let h: bombadil_schema.browser.BrowserActionHover => root.browser.actions.BrowserAction.hover(
            h.fingerprint,
            schema_point_to_internal(h.point),
        ),
        let t: bombadil_schema.browser.BrowserActionTypeText =>
            root.browser.actions.BrowserAction.type_text(t.text),
        let k: bombadil_schema.browser.BrowserActionPressKey =>
            root.browser.actions.BrowserAction.press_key(k.code),
        let s: bombadil_schema.browser.BrowserActionScroll => root.browser.actions.BrowserAction.scroll(
            schema_point_to_internal(s.origin),
            schema_point_to_internal(s.delta),
        ),
        let su: bombadil_schema.browser.BrowserActionScrollUp => root.browser.actions.BrowserAction.scroll(
            schema_point_to_internal(su.origin),
            root.geometry.Point.new(0.0, -su.distance),
        ),
        let sd: bombadil_schema.browser.BrowserActionScrollDown => root.browser.actions.BrowserAction.scroll(
            schema_point_to_internal(sd.origin),
            root.geometry.Point.new(0.0, sd.distance),
        ),
        bombadil_schema.browser.BrowserActionReload => root.browser.actions.BrowserAction.reload(),
        bombadil_schema.browser.BrowserActionWait => root.browser.actions.BrowserAction.wait(),
        let f: bombadil_schema.browser.BrowserActionSetFileInputFiles =>
            root.browser.actions.BrowserAction.set_file_input_files(f.selector, f.files),
        let d: bombadil_schema.browser.BrowserActionMouseDrag => root.browser.actions.BrowserAction.mouse_drag(
            schema_point_to_internal(d.from),
            schema_point_to_internal(d.to),
            d.steps,
            d.delay_millis,
        ),
        let v: bombadil_schema.browser.BrowserActionSetViewport =>
            root.browser.actions.BrowserAction.set_viewport(v.width, v.height),
        let cu: bombadil_schema.browser.BrowserActionCustom =>
            root.browser.actions.BrowserAction.custom(cu.name, cu.arguments),
    }
}

implement bombadil.specification.convert.ToSchema<bombadil_schema.browser.Resources>
    for root.browser.state.Resources
{
    function to_schema(self) -> bombadil_schema.browser.Resources {
        resources_to_schema(self)
    }
}

implement bombadil.specification.convert.ToSchema<bombadil_schema.browser.BrowserAction>
    for root.browser.actions.BrowserAction
{
    function to_schema(self) -> bombadil_schema.browser.BrowserAction {
        action_to_schema(self)
    }
}

implement bombadil.specification.convert.ToInternal<root.geometry.Point<float>>
    for bombadil_schema.Point
{
    function to_internal(self) -> root.geometry.Point<float> {
        schema_point_to_internal(self)
    }
}

// ============================================================================
// Tests
// ============================================================================

testset "convert" {
    test "roundtrip_browser_actions_and_legacy_scroll" {
        let fp = bombadil_schema.browser.Fingerprint {
            tag: "a",
            href: "/home",
        };
        let actions = [
            root.browser.actions.BrowserAction.back(),
            root.browser.actions.BrowserAction.forward(),
            root.browser.actions.BrowserAction.click(fp, root.geometry.Point.new(10.0, 20.0)),
            root.browser.actions.BrowserAction.double_click(fp, root.geometry.Point.new(1.0, 2.0)),
            root.browser.actions.BrowserAction.hover(fp, root.geometry.Point.new(3.0, 4.0)),
            root.browser.actions.BrowserAction.type_text("hello"),
            root.browser.actions.BrowserAction.press_key(13),
            root.browser.actions.BrowserAction.scroll(
                root.geometry.Point.new(5.0, 6.0),
                root.geometry.Point.new(0.0, 120.0),
            ),
            root.browser.actions.BrowserAction.reload(),
            root.browser.actions.BrowserAction.wait(),
            root.browser.actions.BrowserAction.set_file_input_files("input[type=file]", ["a.txt"]),
            root.browser.actions.BrowserAction.mouse_drag(
                root.geometry.Point.new(0.0, 0.0),
                root.geometry.Point.new(50.0, 60.0),
                10,
                5,
            ),
            root.browser.actions.BrowserAction.set_viewport(1280, 720),
            root.browser.actions.BrowserAction.custom("myOp", [1, "x"]),
        ];

        for (let act in actions) {
            let schema_act = act.to_schema();
            assert.equal(schema_action_to_internal(schema_act), act);
        }

        let legacy_up = bombadil_schema.browser.BrowserActionScrollUp {
            origin: bombadil_schema.Point { x: 1.0, y: 2.0 },
            distance: 40.0,
        };
        assert.equal(
            schema_action_to_internal(legacy_up),
            root.browser.actions.BrowserAction.scroll(
                root.geometry.Point.new(1.0, 2.0),
                root.geometry.Point.new(0.0, -40.0),
            ),
        );

        let legacy_down = bombadil_schema.browser.BrowserActionScrollDown {
            origin: bombadil_schema.Point { x: 1.0, y: 2.0 },
            distance: 40.0,
        };
        assert.equal(
            schema_action_to_internal(legacy_down),
            root.browser.actions.BrowserAction.scroll(
                root.geometry.Point.new(1.0, 2.0),
                root.geometry.Point.new(0.0, 40.0),
            ),
        )
    }
}
