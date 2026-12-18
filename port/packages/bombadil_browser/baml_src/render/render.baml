// Human-readable styled formatting for concrete browser actions and templates.
// Port of `lib/bombadil-browser/src/render.rs`.

function _format_pointer_action<F64 extends bombadil.render.Format>(
    verb: string,
    fingerprint: bombadil_schema.browser.Fingerprint,
    point: root.geometry.Point<F64>,
) -> string throws never {
    let base = `${bombadil.styled.bold(verb)} <${fingerprint.tag}> (x: ${bombadil.styled.blue(
        bombadil.render.formatted(point.x),
    )}, y: ${bombadil.styled.blue(bombadil.render.formatted(point.y))}`;
    if let content: string = fingerprint.text_content {
        `${base}, content: ${bombadil.styled.blue(bombadil.render.format_debug_string(content))})`
    } else {
        `${base})`
    }
}

/// Formats any parameterized `BrowserActionKind` using `bombadil.render.Format`.
function format_browser_action<
    U8 extends bombadil.render.Format,
    U16 extends bombadil.render.Format,
    U64 extends bombadil.render.Format,
    F64 extends bombadil.render.Format,
    Text extends bombadil.render.Format,
>(kind: root.browser.actions.BrowserActionKind<U8, U16, U64, F64, Text>) -> string throws never {
    match (kind) {
        root.browser.actions.ActionBack => `${bombadil.styled.bold("Going back")}`,
        root.browser.actions.ActionForward => `${bombadil.styled.bold("Going forward")}`,
        root.browser.actions.ActionReload => `${bombadil.styled.bold("Reloading page")}`,
        root.browser.actions.ActionWait => `${bombadil.styled.bold("Waiting")}`,
        let a: root.browser.actions.ActionClick<F64> =>
            _format_pointer_action("Clicking", a.fingerprint, a.point),
        let a: root.browser.actions.ActionDoubleClick<F64> =>
            _format_pointer_action("Double-clicking", a.fingerprint, a.point),
        let a: root.browser.actions.ActionHover<F64> =>
            _format_pointer_action("Hovering", a.fingerprint, a.point),
        let a: root.browser.actions.ActionTypeText<Text> =>
            `${bombadil.styled.bold("Typing")} ${bombadil.styled.blue(
                bombadil.render.formatted(a.text),
            )}`,
        let a: root.browser.actions.ActionPressKey => {
            let key = bombadil_browser_keys.key_name(a.code) ?? "Unknown";
            `${bombadil.styled.bold("Pressing")} ${key} (code: ${bombadil.styled.blue(a.code)})`
        },
        let a: root.browser.actions.ActionScroll<F64> =>
            `${bombadil.styled.bold("Scrolling")} (x: ${bombadil.styled.blue(
                bombadil.render.formatted(a.origin.x),
            )}, y: ${bombadil.styled.blue(
                bombadil.render.formatted(a.origin.y),
            )}, delta x: ${bombadil.styled.blue(
                `${bombadil.render.formatted(a.delta.x)}px`,
            )}, delta y: ${bombadil.styled.blue(`${bombadil.render.formatted(a.delta.y)}px`)})`,
        let a: root.browser.actions.ActionSetFileInputFiles =>
            `${bombadil.styled.bold("Setting file input")} ${bombadil.styled.blue(
                bombadil.render.format_debug_string(a.selector),
            )} with ${bombadil.styled.blue(a.files.length())} file(s)`,
        let a: root.browser.actions.ActionMouseDrag<U8, U64, F64> =>
            `${bombadil.styled.bold("Dragging")} from (x: ${bombadil.styled.blue(
                bombadil.render.formatted(a.from.x),
            )}, y: ${bombadil.styled.blue(
                bombadil.render.formatted(a.from.y),
            )}) to (x: ${bombadil.styled.blue(
                bombadil.render.formatted(a.to.x),
            )}, y: ${bombadil.styled.blue(
                bombadil.render.formatted(a.to.y),
            )}) (${bombadil.styled.blue(
                bombadil.render.formatted(a.steps),
            )} steps, delay: ${bombadil.styled.blue(
                `${bombadil.render.formatted(a.delay_millis)}ms`,
            )})`,
        let a: root.browser.actions.ActionSetViewport<U16> =>
            `${bombadil.styled.bold("Setting viewport")} to ${bombadil.styled.blue(
                bombadil.render.formatted(a.width),
            )}x${bombadil.styled.blue(bombadil.render.formatted(a.height))}`,
        let a: root.browser.actions.ActionCustom => {
            let formatted_args = a.arguments
                .map((arg) -> {
                    baml.json.stringify(arg) catch (_) {
                        baml.json.SerializationError => string.from(arg),
                    }
                })
                .join(", ");
            `${bombadil.styled.bold(a.name)}(${formatted_args})`
        },
    }
}

implement bombadil.render.Format for root.browser.actions.BrowserAction {
    function format(self) -> string {
        format_browser_action<int, int, int, float, string>(self.kind)
    }
}

implement bombadil.render.Format for root.browser.actions.BrowserActionTemplate {
    function format(self) -> string {
        format_browser_action<
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<float>,
            bombadil.specification.generators.StringGenerator,
        >(self.kind)
    }
}

// ============================================================================
// Tests
// ============================================================================

testset "render" {
    test "formats_concrete_and_template_browser_actions" {
        assert.equal(
            root.browser.actions.BrowserAction.back().format(),
            "Going back",
        );
        assert.equal(
            root.browser.actions.BrowserAction.forward().format(),
            "Going forward",
        );
        assert.equal(
            root.browser.actions.BrowserAction.reload().format(),
            "Reloading page",
        );
        assert.equal(
            root.browser.actions.BrowserAction.wait().format(),
            "Waiting",
        );

        let fp = bombadil_schema.browser.Fingerprint {
            tag: "button",
            text_content: "Submit",
        };
        let click =
            root.browser.actions.BrowserAction.click(fp, root.geometry.Point.new(12.5, 34.0));
        assert.equal(
            click.format(),
            "Clicking <button> (x: 12.5, y: 34.0, content: \"Submit\")",
        );

        let press = root.browser.actions.BrowserAction.press_key(13);
        assert.equal(press.format(), "Pressing Enter (code: 13)");

        let scroll = root.browser.actions.BrowserAction.scroll(
            root.geometry.Point.new(10.0, 20.0),
            root.geometry.Point.new(0.0, -50.0),
        );
        assert.equal(
            scroll.format(),
            "Scrolling (x: 10.0, y: 20.0, delta x: 0.0px, delta y: -50.0px)",
        );

        let drag = root.browser.actions.BrowserAction.mouse_drag(
            root.geometry.Point.new(0.0, 0.0),
            root.geometry.Point.new(10.0, 20.0),
            5,
            10,
        );
        assert.equal(
            drag.format(),
            "Dragging from (x: 0.0, y: 0.0) to (x: 10.0, y: 20.0) (5 steps, delay: 10ms)",
        );

        let vp = root.browser.actions.BrowserActionTemplate.set_viewport(
            bombadil.render.RangeInclusive.new(800, 1280),
            bombadil.render.RangeInclusive.new(600, 720),
        );
        assert.equal(vp.format(), "Setting viewport to 800..=1280x600..=720");

        let custom = root.browser.actions.BrowserAction.custom("doThing", [1, "ok"]);
        assert.equal(custom.format(), "doThing(1, \"ok\")")
    }
}
