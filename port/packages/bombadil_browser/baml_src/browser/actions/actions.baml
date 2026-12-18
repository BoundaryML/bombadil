// Browser action execution via CDP, `ActionTemplate` / `FromGeneratedAction`
// implementations for `BrowserActionTemplate`, and unit/property tests.
// Port of `lib/bombadil-browser/src/browser/actions.rs`.

/// Number of `BrowserAction` / `BrowserActionTemplate` variants.
const BROWSER_ACTION_VARIANT_COUNT: int = 14;

/// Error raised when applying a `BrowserAction` over CDP fails.
class ActionError {
    message: string,

    function new(message: string) -> ActionError throws never {
        ActionError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Options controlling how a `BrowserAction` is dispatched.
class ActionOptions {
    device_scale_factor: float,
    frame_control: root.browser.screenshots.FrameControl?,
}

function _mouse_wheel(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    options: ActionOptions,
    origin: root.geometry.Point<float>,
    delta: root.geometry.Point<float>,
) -> void throws cdp.CdpError | root.browser.state.StateError {
    _mouse_event(
        connection,
        session_id,
        options,
        cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
            type_: "mouseWheel",
            x: origin.x,
            y: origin.y,
            delta_x: delta.x,
            delta_y: delta.y,
        },
    );
}

function _mouse_event(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    options: ActionOptions,
    params: cdp_protocol.browser_protocol.input.DispatchMouseEventParams,
) -> void throws cdp.CdpError | root.browser.state.StateError {
    let pending = connection.request(params, session_id = session_id);
    _mouse_event_wait(pending, options);
}

/// When we do explicit frame control we request new frames until the event
/// request is finished, or its deadline passes.
function _mouse_event_wait(
    pending: cdp.PendingResponse<cdp_protocol.browser_protocol.input.DispatchMouseEventParams>,
    options: ActionOptions,
) -> void throws cdp.CdpError | root.browser.state.StateError {
    if let fc: root.browser.screenshots.FrameControl = options.frame_control {
        while ((pending.deadline() - baml.time.Instant.now()).to_nanoseconds() > 0n) {
            fc.frame();
            let got = pending.wait_deadline(
                baml.time.Instant.now() + baml.time.Duration.from_milliseconds(1n),
            ) catch (e) {
                cdp.CdpError => throw e.with_context("mouse event response failed"),
            };
            if (got != null) {
                return;
            }
        }
    }
    // Reports a timeout, unless the response arrived in time.
    pending.wait();
}

function _mouse_click(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    options: ActionOptions,
    point: root.geometry.Point<float>,
    click_count: int,
) -> void throws cdp.CdpError {
    // Requests are written to the socket in call order, so all three events
    // can be sent before the first response is awaited.
    let moved = connection.request(
        cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
            type_: "mouseMoved",
            x: point.x,
            y: point.y,
        },
        session_id = session_id,
    );
    let pressed = connection.request(
        cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
            type_: "mousePressed",
            x: point.x,
            y: point.y,
            button: "left",
            click_count: click_count,
        },
        session_id = session_id,
    );
    let released = connection.request(
        cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
            type_: "mouseReleased",
            x: point.x,
            y: point.y,
            button: "left",
            click_count: click_count,
        },
        session_id = session_id,
    );
    let moved_err: ActionError? = {
        _mouse_event_wait(moved, options);
        null
    } catch (e) {
        cdp.CdpError | root.browser.state.StateError => ActionError.new(e.to_string()),
    };
    let pressed_err: ActionError? = {
        pressed.wait();
        null
    } catch (e) {
        cdp.CdpError => ActionError.new(e.to_string()),
    };
    let released_err: ActionError? = {
        released.wait();
        null
    } catch (e) {
        cdp.CdpError => ActionError.new(e.to_string()),
    };
    if let err: ActionError = moved_err ?? pressed_err ?? released_err {
        throw cdp.CdpError.transport(err.message);
    }
}

function _apply_back(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
) -> void throws cdp.CdpError | ActionError {
    let history = connection.send(
        cdp_protocol.browser_protocol.page.GetNavigationHistoryParams {},
        session_id = session_id,
    );
    if (history.current_index == 0) {
        throw ActionError.new("can't go back from first navigation entry");
    }
    let last = history.entries[history.current_index - 1];
    connection.send(
        cdp_protocol.browser_protocol.page.NavigateToHistoryEntryParams { entry_id: last.id },
        session_id = session_id,
    );
}

function _apply_forward(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
) -> void throws cdp.CdpError | ActionError {
    let history = connection.send(
        cdp_protocol.browser_protocol.page.GetNavigationHistoryParams {},
        session_id = session_id,
    );
    let next_index = history.current_index + 1;
    if (next_index >= history.entries.length()) {
        throw ActionError.new("can't go forward from last navigation entry");
    }
    let next = history.entries[next_index];
    connection.send(
        cdp_protocol.browser_protocol.page.NavigateToHistoryEntryParams { entry_id: next.id },
        session_id = session_id,
    );
}

function _apply_press_key(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    code: int,
) -> void throws cdp.CdpError | ActionError {
    let name = bombadil_browser_keys.key_name(code)
        ?? throw ActionError.new(`unknown key with code: ${code}`);
    let text = bombadil_browser_keys.key_text(code);
    let build_params = (
        event_type: cdp_protocol.browser_protocol.input.DispatchKeyEventType,
        key_text: string?,
    ) -> cdp_protocol.browser_protocol.input.DispatchKeyEventParams {
        cdp_protocol.browser_protocol.input.DispatchKeyEventParams {
            type_: event_type,
            windows_virtual_key_code: code,
            code: name,
            key: name,
            unmodified_text: key_text,
            text: key_text,
        }
    };
    let key_down = connection.request(build_params("rawKeyDown", null), session_id = session_id);
    let key_char = if let t: string = text {
        connection.request(build_params("char", t), session_id = session_id)
    } else {
        null
    };
    let key_up = connection.request(build_params("keyUp", null), session_id = session_id);
    key_down.wait();
    if let pending_char: cdp.PendingResponse<
        cdp_protocol.browser_protocol.input.DispatchKeyEventParams,
    > = key_char {
        pending_char.wait();
    }
    key_up.wait();
}

function _apply_set_file_input_files(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    selector: string,
    files: string[],
) -> void throws cdp.CdpError | ActionError {
    let document = connection.send(
        cdp_protocol.browser_protocol.dom.GetDocumentParams {},
        session_id = session_id,
    );
    let node = connection.send(
        cdp_protocol.browser_protocol.dom.QuerySelectorParams {
            node_id: document.root_.node_id,
            selector: selector,
        },
        session_id = session_id,
    );
    if (node.node_id == 0) {
        throw ActionError.new(
            `element not found for selector: ${bombadil.render.format_debug_string(selector)}`,
        );
    }
    connection.send(
        cdp_protocol.browser_protocol.dom.SetFileInputFilesParams {
            files: [...files],
            node_id: node.node_id,
        },
        session_id = session_id,
    );
}

function _apply_mouse_drag(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    options: ActionOptions,
    drag: ActionMouseDrag<int, int, float>,
) -> void throws cdp.CdpError | root.browser.state.StateError {
    let dispatch = (
        event_type: cdp_protocol.browser_protocol.input.DispatchMouseEventType,
        point: root.geometry.Point<float>,
        buttons: int,
    ) -> cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
        cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
            type_: event_type,
            x: point.x,
            y: point.y,
            button: "left",
            buttons: buttons,
            click_count: 1,
        }
    };
    connection.send(
        dispatch("mousePressed", drag.from, 1),
        session_id = session_id,
    );
    let delay_ms = drag.delay_millis;
    let steps = if (drag.steps < 1) { 1 } else { drag.steps };
    let step = 1;
    while (step <= steps) {
        let progress = step * 1.0 / (steps * 1.0);
        let pt = root.geometry.Point.new(
            drag.from.x + (drag.to.x - drag.from.x) * progress,
            drag.from.y + (drag.to.y - drag.from.y) * progress,
        );
        if (delay_ms > 0) {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(delay_ms + 0n));
        }
        _mouse_event(
            connection,
            session_id,
            options,
            dispatch("mouseMoved", pt, 1),
        );
        step += 1;
    }
    connection.send(
        dispatch("mouseReleased", drag.to, 0),
        session_id = session_id,
    );
}

function _apply_custom(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    unique_context_id: string?,
    name: string,
    arguments: baml.json.json[],
) -> void throws cdp.CdpError | ActionError {
    let ctx_id = unique_context_id
        ?? throw ActionError.new("no unique_context_id available, can't apply custom action");
    let fn_decl = `
        async (name, args) => {
            try {
                await __bombadilRequire('@antithesishq/bombadil').runtime.runCustomAction(name, args);
            } catch (err) {
                throw new Error(\`Error executing custom action \${JSON.stringify(name)}(\${args.join(", ")}): \${err}\`);
            }
        }
    `;
    let params = cdp_protocol.js_protocol.runtime.CallFunctionOnParams {
        function_declaration: fn_decl,
        arguments: [
            cdp_protocol.js_protocol.runtime.CallArgument { value: name },
            cdp_protocol.js_protocol.runtime.CallArgument { value: arguments },
        ],
        await_promise: true,
        return_by_value: true,
        unique_context_id: ctx_id,
    };
    let result = connection.send(params, session_id = session_id);
    if let exception: cdp_protocol.js_protocol.runtime.ExceptionDetails = result.exception_details {
        throw ActionError.new(root.browser.evaluation.format_exception_details(exception));
    }
}

/// Applies `action` over `connection` on `session_id`.
function apply_browser_action(
    action: BrowserAction,
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    unique_context_id: string?,
    options: ActionOptions,
) -> void throws ActionError {
    _apply_browser_action_inner(
        action,
        connection,
        session_id,
        unique_context_id,
        options,
    ) catch (e) {
        cdp.CdpError | root.browser.state.StateError => throw ActionError.new(e.to_string()),
    };
}

function _apply_browser_action_inner(
    action: BrowserAction,
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    unique_context_id: string?,
    options: ActionOptions,
) -> void throws cdp.CdpError | root.browser.state.StateError | ActionError {
    match (action.kind) {
        ActionBack => _apply_back(connection, session_id),
        ActionForward => _apply_forward(connection, session_id),
        ActionReload => {
            connection.post(
                cdp_protocol.browser_protocol.page.ReloadParams {},
                session_id = session_id,
            );
        },
        ActionWait => {},
        let s: ActionScroll<float> =>
            _mouse_wheel(connection, session_id, options, s.origin, s.delta),
        let c: ActionClick<float> => _mouse_click(connection, session_id, options, c.point, 1),
        let dc: ActionDoubleClick<float> =>
            _mouse_click(connection, session_id, options, dc.point, 2),
        let h: ActionHover<float> => _mouse_event(
            connection,
            session_id,
            options,
            cdp_protocol.browser_protocol.input.DispatchMouseEventParams {
                type_: "mouseMoved",
                x: h.point.x,
                y: h.point.y,
            },
        ),
        let tt: ActionTypeText<string> => {
            connection.send(
                cdp_protocol.browser_protocol.input.InsertTextParams { text: tt.text },
                session_id = session_id,
            );
        },
        let pk: ActionPressKey => _apply_press_key(connection, session_id, pk.code),
        let sf: ActionSetFileInputFiles =>
            _apply_set_file_input_files(connection, session_id, sf.selector, sf.files),
        let md: ActionMouseDrag<int, int, float> =>
            _apply_mouse_drag(connection, session_id, options, md),
        let sv: ActionSetViewport<int> => {
            connection.send(
                cdp_protocol.browser_protocol.emulation.SetDeviceMetricsOverrideParams {
                    width: sv.width,
                    height: sv.height,
                    device_scale_factor: options.device_scale_factor,
                    mobile: false,
                    scale: 1.0,
                },
                session_id = session_id,
            );
        },
        let cu: ActionCustom => _apply_custom(
            connection,
            session_id,
            unique_context_id,
            cu.name,
            cu.arguments,
        ),
    }
}

/// Which way the deltas in a range scroll along one axis.
function _direction(delta: bombadil.render.RangeInclusive<float>) -> string throws never {
    let backward = delta.start < 0.0;
    let forward = delta.end > 0.0;
    if (backward && forward) {
        "both"
    } else if (backward) {
        "backward"
    } else if (forward) {
        "forward"
    } else {
        "none"
    }
}

function _random_int_inclusive(
    range: bombadil.render.RangeInclusive<int>,
    rng: baml.random.Rng,
) -> int throws never {
    if (range.start == range.end) {
        return range.start;
    }
    int.random(range.start, range.end + 1, rng = rng) catch (_) {
        baml.errors.InvalidArgument => range.start,
    }
}

function _range_contains_int(range: bombadil.render.RangeInclusive<int>, value: int) -> bool
    throws never
{
    range.start <= value && value <= range.end
}

/// Writes a string to `StableHasher` identically to Rust's `str::hash`.
function _write_rust_str(hasher: stdx.hash.StableHasher, text: string) -> void throws never {
    hasher.write(text.to_utf8());
    hasher.write_u8(0xFF);
}

/// Writes an `Option<String>` to `StableHasher` identically to Rust's `#[derive(Hash)]`.
function _hash_opt_string_rust(value: string?, hasher: stdx.hash.StableHasher) -> void
    throws never
{
    match (value) {
        null => {
            hasher.write_isize(0);
        },
        let s: string => {
            hasher.write_isize(1);
            _write_rust_str(hasher, s);
        },
    }
}

/// Hashes `Fingerprint` identically to Rust's `#[derive(Hash)]`.
function _hash_fingerprint_rust(
    fp: bombadil_schema.browser.Fingerprint,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    _hash_opt_string_rust(fp.test_id, hasher);
    _hash_opt_string_rust(fp.id, hasher);
    _hash_opt_string_rust(fp.role, hasher);
    _hash_opt_string_rust(fp.accessible_name, hasher);
    _write_rust_str(hasher, fp.tag);
    _hash_opt_string_rust(fp.href, hasher);
    _hash_opt_string_rust(fp.name_attr, hasher);
    _hash_opt_string_rust(fp.placeholder, hasher);
    _hash_opt_string_rust(fp.input_type, hasher);
    _hash_opt_string_rust(fp.text_content, hasher);
    _hash_opt_string_rust(fp.structural_path, hasher);
}

function _hash_charset_entry_rust(
    entry: bombadil.specification.generators.CharSetEntry,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    match (entry.kind) {
        let r: bombadil.specification.generators.CharSetEntryRange => {
            hasher.write_isize(0);
            r.range.hash_stable(hasher);
        },
        let lit: bombadil.specification.generators.CharSetEntryLiteral => {
            hasher.write_isize(1);
            _write_rust_str(hasher, lit.value);
        },
    }
}

function _hash_string_generator_rust(
    gen: bombadil.specification.generators.StringGenerator,
    hasher: stdx.hash.StableHasher,
) -> void throws never {
    match (gen.kind) {
        let t: bombadil.specification.generators.StringGeneratorText => {
            hasher.write_isize(0);
            bombadil.specification.generators.hash_u16_range(t.length, hasher);
        },
        bombadil.specification.generators.StringGeneratorEmail => {
            hasher.write_isize(1);
        },
        let re: bombadil.specification.generators.StringGeneratorRegexp => {
            hasher.write_isize(2);
            _write_rust_str(hasher, re.regexp.pattern);
        },
        let cs: bombadil.specification.generators.StringGeneratorCharSet => {
            hasher.write_isize(3);
            hasher.write_usize(cs.entries.length());
            for (let entry in cs.entries) {
                _hash_charset_entry_rust(entry, hasher);
            }
        },
    }
}

implement bombadil.driver.FromGeneratedAction for BrowserActionTemplate {
    function from_generated(value: baml.json.json) -> BrowserActionTemplate
        throws bombadil.driver.DriverError
    {
        let js_action = baml.json.to<root.js_action.JsAction>(value) catch (e) {
            baml.json.DecodeError => throw bombadil.driver.DriverError.new(e.message),
        };
        js_action.to_template() catch (e) {
            root.js_action.JsActionError => throw bombadil.driver.DriverError.new(e.message),
        }
    }
}

implement bombadil.driver.ActionTemplate<BrowserAction> for BrowserActionTemplate {
    function generate(self, rng: baml.random.Rng) -> BrowserAction {
        match (self.kind) {
            ActionBack => BrowserAction.back(),
            ActionForward => BrowserAction.forward(),
            let c: ActionClick<bombadil.render.RangeInclusive<float>> =>
                BrowserAction.click(c.fingerprint, root.geometry.generate_float(c.point, rng)),
            let dc: ActionDoubleClick<bombadil.render.RangeInclusive<float>> => BrowserAction.double_click(
                dc.fingerprint,
                root.geometry.generate_float(dc.point, rng),
            ),
            let h: ActionHover<bombadil.render.RangeInclusive<float>> =>
                BrowserAction.hover(h.fingerprint, root.geometry.generate_float(h.point, rng)),
            let tt: ActionTypeText<bombadil.specification.generators.StringGenerator> =>
                BrowserAction.type_text(tt.text.generate(rng)),
            let pk: ActionPressKey => BrowserAction.press_key(pk.code),
            let s: ActionScroll<bombadil.render.RangeInclusive<float>> => BrowserAction.scroll(
                root.geometry.generate_float(s.origin, rng),
                root.geometry.generate_float(s.delta, rng),
            ),
            ActionReload => BrowserAction.reload(),
            ActionWait => BrowserAction.wait(),
            let sf: ActionSetFileInputFiles =>
                BrowserAction.set_file_input_files(sf.selector, [...sf.files]),
            let md: ActionMouseDrag<
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<float>,
            > => BrowserAction.mouse_drag(
                root.geometry.generate_float(md.from, rng),
                root.geometry.generate_float(md.to, rng),
                _random_int_inclusive(md.steps, rng),
                _random_int_inclusive(md.delay_millis, rng),
            ),
            let sv: ActionSetViewport<bombadil.render.RangeInclusive<int>> => BrowserAction.set_viewport(
                _random_int_inclusive(sv.width, rng),
                _random_int_inclusive(sv.height, rng),
            ),
            let cu: ActionCustom => BrowserAction.custom(cu.name, [...cu.arguments]),
        }
    }

    function accepts(self, original: BrowserAction) -> bool {
        match ((self.kind, original.kind)) {
            (let _a: ActionBack, let _b: ActionBack) => true,
            (let _a: ActionForward, let _b: ActionForward) => true,
            (
                let a: ActionClick<bombadil.render.RangeInclusive<float>>,
                let b: ActionClick<float>,
            ) => a.fingerprint.matches(b.fingerprint),
            (
                let a: ActionDoubleClick<bombadil.render.RangeInclusive<float>>,
                let b: ActionDoubleClick<float>,
            ) => a.fingerprint.matches(b.fingerprint),
            (
                let a: ActionHover<bombadil.render.RangeInclusive<float>>,
                let b: ActionHover<float>,
            ) => a.fingerprint.matches(b.fingerprint),
            (
                let a: ActionTypeText<bombadil.specification.generators.StringGenerator>,
                let b: ActionTypeText<string>,
            ) => a.text.accepts(b.text),
            (let a: ActionPressKey, let b: ActionPressKey) => a.code == b.code,
            (
                let a: ActionScroll<bombadil.render.RangeInclusive<float>>,
                let b: ActionScroll<float>,
            ) => root.geometry.accepts(a.origin, b.origin)
                && root.geometry.accepts(a.delta, b.delta),
            (let _a: ActionReload, let _b: ActionReload) => true,
            (let _a: ActionWait, let _b: ActionWait) => true,
            (
                let a: ActionSetFileInputFiles,
                let b: ActionSetFileInputFiles,
            ) => a.selector == b.selector,
            (
                let a: ActionMouseDrag<
                    bombadil.render.RangeInclusive<int>,
                    bombadil.render.RangeInclusive<int>,
                    bombadil.render.RangeInclusive<float>,
                >,
                let b: ActionMouseDrag<int, int, float>,
            ) => root.geometry.accepts(a.from, b.from)
                && root.geometry.accepts(a.to, b.to)
                && _range_contains_int(a.steps, b.steps)
                && _range_contains_int(a.delay_millis, b.delay_millis),
            (
                let a: ActionSetViewport<bombadil.render.RangeInclusive<int>>,
                let b: ActionSetViewport<int>,
            ) => _range_contains_int(a.width, b.width) && _range_contains_int(a.height, b.height),
            (let a: ActionCustom, let b: ActionCustom) =>
                a.name == b.name && a.arguments == b.arguments,
            _ => false,
        }
    }

    function category_hash(self, hasher: stdx.hash.StableHasher) -> void {
        match (self.kind) {
            ActionBack => _write_rust_str(hasher, "Back"),
            ActionForward => _write_rust_str(hasher, "Forward"),
            let c: ActionClick<bombadil.render.RangeInclusive<float>> => {
                _write_rust_str(hasher, "Click");
                _hash_fingerprint_rust(c.fingerprint, hasher);
            },
            let dc: ActionDoubleClick<bombadil.render.RangeInclusive<float>> => {
                _write_rust_str(hasher, "DoubleClick");
                _hash_fingerprint_rust(dc.fingerprint, hasher);
            },
            let h: ActionHover<bombadil.render.RangeInclusive<float>> => {
                _write_rust_str(hasher, "Hover");
                _hash_fingerprint_rust(h.fingerprint, hasher);
            },
            let tt: ActionTypeText<bombadil.specification.generators.StringGenerator> => {
                _write_rust_str(hasher, "TypeText");
                _hash_string_generator_rust(tt.text, hasher);
            },
            let pk: ActionPressKey => {
                _write_rust_str(hasher, "PressKey");
                hasher.write_u8(pk.code);
            },
            let s: ActionScroll<bombadil.render.RangeInclusive<float>> => {
                // Scrolls in different directions are different actions.
                _write_rust_str(hasher, "Scroll");
                _write_rust_str(hasher, _direction(s.delta.x));
                _write_rust_str(hasher, _direction(s.delta.y));
            },
            ActionReload => _write_rust_str(hasher, "Reload"),
            ActionWait => _write_rust_str(hasher, "Wait"),
            let sf: ActionSetFileInputFiles => {
                _write_rust_str(hasher, "SetFileInputFiles");
                _write_rust_str(hasher, sf.selector);
            },
            ActionMouseDrag<
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<int>,
                bombadil.render.RangeInclusive<float>,
            > => _write_rust_str(hasher, "MouseDrag"),
            let sv: ActionSetViewport<bombadil.render.RangeInclusive<int>> => {
                _write_rust_str(hasher, "SetViewport");
                bombadil.specification.generators.hash_u16_range(sv.width, hasher);
                bombadil.specification.generators.hash_u16_range(sv.height, hasher);
            },
            let cu: ActionCustom => {
                _write_rust_str(hasher, "Custom");
                _write_rust_str(hasher, cu.name);
            },
        }
    }

    function contains(self, other: Self) -> bool {
        match ((self.kind, other.kind)) {
            (let _a: ActionBack, let _b: ActionBack) => true,
            (let _a: ActionForward, let _b: ActionForward) => true,
            (let _a: ActionReload, let _b: ActionReload) => true,
            (let _a: ActionWait, let _b: ActionWait) => true,
            (
                let a: ActionClick<bombadil.render.RangeInclusive<float>>,
                let b: ActionClick<bombadil.render.RangeInclusive<float>>,
            ) => a.fingerprint == b.fingerprint && root.geometry.contains(a.point, b.point),
            (
                let a: ActionDoubleClick<bombadil.render.RangeInclusive<float>>,
                let b: ActionDoubleClick<bombadil.render.RangeInclusive<float>>,
            ) => a.fingerprint == b.fingerprint && root.geometry.contains(a.point, b.point),
            (
                let a: ActionHover<bombadil.render.RangeInclusive<float>>,
                let b: ActionHover<bombadil.render.RangeInclusive<float>>,
            ) => a.fingerprint == b.fingerprint && root.geometry.contains(a.point, b.point),
            (
                let a: ActionTypeText<bombadil.specification.generators.StringGenerator>,
                let b: ActionTypeText<bombadil.specification.generators.StringGenerator>,
            ) => a.text.contains(b.text),
            (let a: ActionPressKey, let b: ActionPressKey) => a.code == b.code,
            (
                let a: ActionScroll<bombadil.render.RangeInclusive<float>>,
                let b: ActionScroll<bombadil.render.RangeInclusive<float>>,
            ) => root.geometry.contains(a.origin, b.origin)
                && root.geometry.contains(a.delta, b.delta),
            (
                let a: ActionSetFileInputFiles,
                let b: ActionSetFileInputFiles,
            ) => a.selector == b.selector && a.files == b.files,
            (
                let a: ActionMouseDrag<
                    bombadil.render.RangeInclusive<int>,
                    bombadil.render.RangeInclusive<int>,
                    bombadil.render.RangeInclusive<float>,
                >,
                let b: ActionMouseDrag<
                    bombadil.render.RangeInclusive<int>,
                    bombadil.render.RangeInclusive<int>,
                    bombadil.render.RangeInclusive<float>,
                >,
            ) => root.geometry.contains(a.from, b.from)
                && root.geometry.contains(a.to, b.to)
                && bombadil.specification.generators.range_contains(a.steps, b.steps)
                && bombadil.specification.generators.range_contains(a.delay_millis, b.delay_millis),
            (
                let a: ActionSetViewport<bombadil.render.RangeInclusive<int>>,
                let b: ActionSetViewport<bombadil.render.RangeInclusive<int>>,
            ) => bombadil.specification.generators.range_contains(a.width, b.width)
                && bombadil.specification.generators.range_contains(a.height, b.height),
            (let a: ActionCustom, let b: ActionCustom) =>
                a.name == b.name && a.arguments == b.arguments,
            _ => false,
        }
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/browser/actions.rs)
// ============================================================================

function _template_variant_name(t: BrowserActionTemplate) -> string throws never {
    match (t.kind) {
        ActionBack => "Back",
        ActionForward => "Forward",
        ActionClick<bombadil.render.RangeInclusive<float>> => "Click",
        ActionDoubleClick<bombadil.render.RangeInclusive<float>> => "DoubleClick",
        ActionHover<bombadil.render.RangeInclusive<float>> => "Hover",
        ActionTypeText<bombadil.specification.generators.StringGenerator> => "TypeText",
        ActionPressKey => "PressKey",
        ActionScroll<bombadil.render.RangeInclusive<float>> => "Scroll",
        ActionReload => "Reload",
        ActionWait => "Wait",
        ActionSetFileInputFiles => "SetFileInputFiles",
        ActionMouseDrag<
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<float>,
        > => "MouseDrag",
        ActionSetViewport<bombadil.render.RangeInclusive<int>> => "SetViewport",
        ActionCustom => "Custom",
    }
}

function _small_range(tc: hegel_test.TestCase, minimum: int) -> bombadil.render.RangeInclusive<int>
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let start = tc.draw(hegel_test.integers(minimum, 100));
    let end = tc.draw(hegel_test.integers(start, 100));
    bombadil.render.RangeInclusive.new(start, end)
}

function _coord_range(tc: hegel_test.TestCase) -> bombadil.render.RangeInclusive<float>
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let r = _small_range(tc, 0);
    bombadil.render.RangeInclusive.new(r.start * 1.0, r.end * 1.0)
}

function _point_range(
    tc: hegel_test.TestCase,
) -> root.geometry.Point<bombadil.render.RangeInclusive<float>>
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    root.geometry.Point.new(_coord_range(tc), _coord_range(tc))
}

function _viewport_range(tc: hegel_test.TestCase) -> bombadil.render.RangeInclusive<int>
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let start = tc.draw(hegel_test.integers(1, 10000));
    let end = tc.draw(hegel_test.integers(start, 10000));
    bombadil.render.RangeInclusive.new(start, end)
}

function _range_within_int(
    tc: hegel_test.TestCase,
    outer: bombadil.render.RangeInclusive<int>,
) -> bombadil.render.RangeInclusive<int> throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let start = tc.draw_silent(hegel_test.integers(outer.start, outer.end));
    let end = tc.draw_silent(hegel_test.integers(start, outer.end));
    bombadil.render.RangeInclusive.new(start, end)
}

function _point_within(
    tc: hegel_test.TestCase,
    outer: root.geometry.Point<bombadil.render.RangeInclusive<float>>,
) -> root.geometry.Point<bombadil.render.RangeInclusive<float>>
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let within = (
        r: bombadil.render.RangeInclusive<float>,
    ) -> bombadil.render.RangeInclusive<float> {
        let s = r.start.itrunc() catch (_) {
            baml.errors.InvalidArgument => 0,
        };
        let e = r.end.itrunc() catch (_) {
            baml.errors.InvalidArgument => s,
        };
        let ir = _range_within_int(tc, bombadil.render.RangeInclusive.new(s, e));
        bombadil.render.RangeInclusive.new(ir.start * 1.0, ir.end * 1.0)
    };
    root.geometry.Point.new(within(outer.x), within(outer.y))
}

function _narrowed(
    tc: hegel_test.TestCase,
    template: BrowserActionTemplate,
) -> BrowserActionTemplate throws hegel_test.Rejected | baml.errors.InvalidArgument {
    match (template.kind) {
        let c: ActionClick<bombadil.render.RangeInclusive<float>> =>
            BrowserActionTemplate.click(c.fingerprint, _point_within(tc, c.point)),
        let dc: ActionDoubleClick<bombadil.render.RangeInclusive<float>> =>
            BrowserActionTemplate.double_click(dc.fingerprint, _point_within(tc, dc.point)),
        let h: ActionHover<bombadil.render.RangeInclusive<float>> =>
            BrowserActionTemplate.hover(h.fingerprint, _point_within(tc, h.point)),
        let tt: ActionTypeText<bombadil.specification.generators.StringGenerator> => match (
            tt.text.kind
        ) {
            let txt: bombadil.specification.generators.StringGeneratorText => BrowserActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.text(
                    _range_within_int(tc, txt.length),
                ),
            ),
            _ => template,
        },
        let s: ActionScroll<bombadil.render.RangeInclusive<float>> =>
            BrowserActionTemplate.scroll(_point_within(tc, s.origin), _point_within(tc, s.delta)),
        let md: ActionMouseDrag<
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<int>,
            bombadil.render.RangeInclusive<float>,
        > => BrowserActionTemplate.mouse_drag(
            _point_within(tc, md.from),
            _point_within(tc, md.to),
            _range_within_int(tc, md.steps),
            _range_within_int(tc, md.delay_millis),
        ),
        let sv: ActionSetViewport<bombadil.render.RangeInclusive<int>> => BrowserActionTemplate.set_viewport(
            _range_within_int(tc, sv.width),
            _range_within_int(tc, sv.height),
        ),
        _ => template,
    }
}

function _action_templates_gen() -> hegel_test.Generator<BrowserActionTemplate[]> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> BrowserActionTemplate[] {
        let fp = bombadil_schema.browser.Fingerprint {
            id: `id-${tc.draw(hegel_test.strings(0, 8, charset = "abc"))}`,
            tag: "button",
        };
        let length = _small_range(tc, 0);
        let drag_delay = _small_range(tc, 0);
        [
            BrowserActionTemplate.back(),
            BrowserActionTemplate.forward(),
            BrowserActionTemplate.click(fp, _point_range(tc)),
            BrowserActionTemplate.double_click(fp, _point_range(tc)),
            BrowserActionTemplate.hover(fp, _point_range(tc)),
            BrowserActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.text(length),
            ),
            BrowserActionTemplate.press_key(tc.draw(hegel_test.integers(65, 90))),
            BrowserActionTemplate.scroll(_point_range(tc), _point_range(tc)),
            BrowserActionTemplate.reload(),
            BrowserActionTemplate.wait(),
            BrowserActionTemplate.set_file_input_files(
                `input#${tc.draw(hegel_test.strings(1, 8, charset = "abc"))}`,
                ["/tmp/example.txt"],
            ),
            BrowserActionTemplate.mouse_drag(
                _point_range(tc),
                _point_range(tc),
                _small_range(tc, 1),
                drag_delay,
            ),
            BrowserActionTemplate.set_viewport(_viewport_range(tc), _viewport_range(tc)),
            BrowserActionTemplate.custom(
                `action-${tc.draw(hegel_test.strings(0, 8, charset = "abc"))}`,
                [tc.draw(hegel_test.text(max_len = 16))],
            ),
        ]
    })
}

class _TestMemoryWriter {
    chunks: uint8array[],

    function new() -> _TestMemoryWriter throws never {
        _TestMemoryWriter { chunks: [] }
    }

    function to_string_utf8(self) -> string throws baml.errors.InvalidArgument {
        let total = self.chunks.reduce((acc, c) -> { acc + c.length() }, 0);
        let out = uint8array.zeroes(total);
        let pos = 0;
        for (let c in self.chunks) {
            let i = 0;
            while (i < c.length()) {
                out[pos + i] = c[i];
                i += 1;
            }
            pos += c.length();
        }
        string.from_utf8(out)
    }

    implements baml.io.Write {
        function write_some(self, data: uint8array) -> int {
            self.chunks.push(data);
            data.length()
        }

        function flush(self) -> null {
            null
        }
    }
}

function _template_table(templates: BrowserActionTemplate[]) -> string
    throws bombadil.model.ModelError | baml.errors.Io | baml.errors.InvalidArgument
{
    let branches = templates.map((t) -> { (1, bombadil.tree.Tree.leaf(t)) });
    let tree = bombadil.tree.Tree.branch(branches);
    let (let registry, let rows_new) = bombadil.model.TemplateRegistry.with_channel();
    registry.record<BrowserAction, BrowserActionTemplate>(tree.leaves());
    registry.close();
    let writer = _TestMemoryWriter.new();
    bombadil.model.write_template_rows(rows_new, writer);
    writer.to_string_utf8()
}

class _TemplateTableRow {
    key: bombadil_schema.ActionKey,
    template: BrowserActionTemplate,
}

function _action_templates_with_overlaps_gen() -> hegel_test.Generator<BrowserActionTemplate[]>
    throws never
{
    hegel_test.from_fn((tc: hegel_test.TestCase) -> BrowserActionTemplate[] {
        let templates = tc.draw_silent(_action_templates_gen());
        let twin = (
            fp: bombadil_schema.browser.Fingerprint,
        ) -> bombadil_schema.browser.Fingerprint {
            bombadil_schema.browser.Fingerprint {
                ...fp,
                text_content: "twin",
            }
        };
        let widened = (
            r: bombadil.render.RangeInclusive<int>,
        ) -> bombadil.render.RangeInclusive<int> {
            let s = if (r.start > 0) { r.start - 1 } else { 0 };
            let e = if (r.end < 65535) { r.end + 1 } else { 65535 };
            bombadil.render.RangeInclusive.new(s, e)
        };
        let letters = (last_cp: int) -> bombadil.specification.generators.CharSetEntry {
            let cr = bombadil.specification.generators.CharRange.try_from_range(
                97,
                last_cp,
            ) catch (e) {
                bombadil.specification.generators.CharRangeError => baml.sys.panic(e.message),
            };
            bombadil.specification.generators.CharSetEntry.range(cr)
        };

        let overlapping: BrowserActionTemplate[] = [];
        for (let t in templates) {
            match (t.kind) {
                let c: ActionClick<bombadil.render.RangeInclusive<float>> => {
                    overlapping.push(BrowserActionTemplate.click(twin(c.fingerprint), c.point));
                },
                let dc: ActionDoubleClick<bombadil.render.RangeInclusive<float>> => {
                    overlapping.push(
                        BrowserActionTemplate.double_click(twin(dc.fingerprint), dc.point),
                    );
                },
                let h: ActionHover<bombadil.render.RangeInclusive<float>> => {
                    overlapping.push(BrowserActionTemplate.hover(twin(h.fingerprint), h.point));
                },
                ActionTypeText<bombadil.specification.generators.StringGenerator> => {
                    let extras = [
                        bombadil.specification.generators.StringGenerator.text(
                            bombadil.render.RangeInclusive.new(0, 1000),
                        ),
                        bombadil.specification.generators.StringGenerator.email(),
                        bombadil.specification.generators.StringGenerator.regexp("[a-c]{1,3}"),
                        bombadil.specification.generators.StringGenerator.charset([letters(99)]),
                        bombadil.specification.generators.StringGenerator.charset([
                            letters(122),
                            bombadil.specification.generators.CharSetEntry.literal("ab"),
                        ]),
                    ];
                    for (let gen in extras) {
                        overlapping.push(BrowserActionTemplate.type_text(gen));
                    }
                },
                let sv: ActionSetViewport<bombadil.render.RangeInclusive<int>> => {
                    overlapping.push(
                        BrowserActionTemplate.set_viewport(widened(sv.width), widened(sv.height)),
                    );
                },
                _ => {},
            }
        }
        let all = [...templates, ...overlapping];
        let last = all.length() - 1;
        while (last >= 1) {
            let other = tc.draw_silent(hegel_test.integers(0, last));
            let tmp = all[last];
            all[last] = all[other];
            all[other] = tmp;
            last -= 1;
        }
        all
    })
}

testset "browser_actions" {
    test "templates_accept_their_generated_actions" {
        hegel_test.hegel(
            (tc) -> {
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let templates = tc.draw(_action_templates_gen());
                let seen: map<string, bool> = {};
                for (let t in templates) {
                    seen.set(_template_variant_name(t), true);
                }
                assert.equal(seen.length(), BROWSER_ACTION_VARIANT_COUNT);
                for (let template in templates) {
                    let rng =
                        baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                    let action = template.generate(rng);
                    assert.is_true(template.accepts(action));
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "templates_accept_the_actions_of_the_templates_they_contain" {
        hegel_test.hegel(
            (tc) -> {
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let containing = tc.draw(_action_templates_gen());
                let contained = if (tc.draw(hegel_test.booleans())) {
                    containing.map((t) -> { _narrowed(tc, t) })
                } else {
                    tc.draw(_action_templates_gen())
                };
                let i = 0;
                while (i < containing.length()) {
                    let outer = containing[i];
                    let inner = contained[i];
                    if (outer.contains(inner)) {
                        let rng = baml.random.Xoshiro256PlusPlus.new(
                            seed = hegel_test.seed_to_bytes(seed),
                        );
                        let action = inner.generate(rng);
                        assert.is_true(outer.accepts(action));
                    }
                    i += 1;
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "templates_contain_their_narrowings" {
        hegel_test.hegel(
            (tc) -> {
                for (let template in tc.draw(_action_templates_gen())) {
                    assert.is_true(template.contains(template));
                    let narrowed = _narrowed(tc, template);
                    assert.is_true(template.contains(narrowed));
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "templates_parse_back_from_their_json" {
        hegel_test
            .hegel<
                baml.errors.InvalidArgument | baml.json.SerializationError | baml.json.DecodeError,
            >(
                (tc) -> {
                    for (let template in tc.draw(_action_templates_gen())) {
                        let j = baml.json.from(template);
                        let parsed = baml.json.to<BrowserActionTemplate>(j);
                        assert.equal(parsed, template);
                    }
                },
                cases = 25,
            );
        assert.is_true(true)
    }

    test "templates_reject_actions_of_other_variants" {
        hegel_test.hegel(
            (tc) -> {
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let templates = tc.draw(_action_templates_gen());
                for (let template in templates) {
                    let rng =
                        baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                    let action = template.generate(rng);
                    let t_name = _template_variant_name(template);
                    for (let other in templates) {
                        if (_template_variant_name(other) != t_name) {
                            assert.is_true(!other.accepts(action));
                        }
                    }
                }
            },
            cases = 20,
        );
        assert.is_true(true)
    }

    test "template_table_rows_parse_back_to_their_templates" {
        hegel_test
            .hegel<
                baml.errors.InvalidArgument
                    | bombadil.model.ModelError
                    | baml.errors.Io
                    | baml.json.ParseError
                    | baml.json.DecodeError,
            >(
                (tc) -> {
                    let templates = tc.draw(_action_templates_gen());
                    let table = _template_table(templates);
                    let lines = table.split("\n").filter((l) -> { l.length() > 0 });
                    let rows = lines.map((line) -> { baml.json.decode<_TemplateTableRow>(line) });
                    let expected = templates.map((t) -> {
                        _TemplateTableRow {
                            key: bombadil.model.action_key<BrowserAction, BrowserActionTemplate>(t),
                            template: t,
                        }
                    });
                    assert.equal(rows, expected);
                },
                cases = 20,
            );
        assert.is_true(true)
    }

    test "template_table_lines" {
        let pt = root.geometry.Point.new(
            bombadil.render.RangeInclusive.new(1.0, 2.0),
            bombadil.render.RangeInclusive.new(3.0, 4.0),
        );
        let table = _template_table([
            BrowserActionTemplate.back(),
            BrowserActionTemplate.click(
                bombadil_schema.browser.Fingerprint {
                    id: "save",
                    tag: "button",
                },
                pt,
            ),
            BrowserActionTemplate.type_text(bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(0, 8),
            )),
            BrowserActionTemplate.set_viewport(
                bombadil.render.RangeInclusive.new(320, 1920),
                bombadil.render.RangeInclusive.new(240, 1080),
            ),
        ]);
        let expected_lines = [
            `{"key":"60e839e3a8241847","template":"Back"}`,
            `{"key":"31d8046783c7bb7e","template":{"Click":{"fingerprint":{"id":"save","tag":"button"},"point":{"x":{"start":1.0,"end":2.0},"y":{"start":3.0,"end":4.0}}}}}`,
            `{"key":"2b79694c55667d99","template":{"TypeText":{"text":{"Text":{"length":{"start":0,"end":8}}}}}}`,
            `{"key":"f0b94cef879752ec","template":{"SetViewport":{"width":{"start":320,"end":1920},"height":{"start":240,"end":1080}}}}`,
        ];
        let actual_lines = table.split("\n").filter((l) -> { l.length() > 0 });
        assert.equal(actual_lines.length(), expected_lines.length());
        let i = 0;
        while (i < expected_lines.length()) {
            assert.equal(
                baml.json.parse(actual_lines[i]),
                baml.json.parse(expected_lines[i]),
            );
            i += 1;
        }
        assert.is_true(true)
    }

    test "replayed_action_is_credited_to_the_template_that_generated_it" {
        hegel_test.hegel(
            (tc) -> {
                let seed = tc.draw(hegel_test.integers(0, 1000000));
                let templates = tc.draw(_action_templates_with_overlaps_gen());
                let branches = templates.map((t) -> { (1, bombadil.tree.Tree.leaf(t)) });
                let leaves = bombadil.tree.Tree.branch(branches).leaves();
                for (let template in templates) {
                    let rng =
                        baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(seed));
                    let picked = bombadil.model.Picked.generate<
                        BrowserAction,
                        BrowserActionTemplate,
                    >(template, rng);
                    let recorded = bombadil.model.Recorded<BrowserAction> {
                        action: picked.action,
                        template: picked.template,
                    };
                    assert.equal(
                        bombadil.model
                            .accepting_key<BrowserAction, BrowserActionTemplate>(leaves, recorded),
                        bombadil.model.action_key<BrowserAction, BrowserActionTemplate>(template),
                    );
                }
            },
            cases = 20,
        );
        assert.is_true(true)
    }

    test "action_keys_are_pinned" {
        let fp = bombadil_schema.browser.Fingerprint {
            id: "submit",
            tag: "button",
        };
        let pt = root.geometry.Point.new(
            bombadil.render.RangeInclusive.new(0.0, 10.0),
            bombadil.render.RangeInclusive.new(0.0, 10.0),
        );
        let templates: BrowserActionTemplate[] = [
            BrowserActionTemplate.back(),
            BrowserActionTemplate.forward(),
            BrowserActionTemplate.click(fp, pt),
            BrowserActionTemplate.double_click(fp, pt),
            BrowserActionTemplate.hover(fp, pt),
            BrowserActionTemplate.type_text(bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 8),
            )),
            BrowserActionTemplate.type_text(
                bombadil.specification.generators.StringGenerator.email(),
            ),
            BrowserActionTemplate.press_key(13),
            BrowserActionTemplate.scroll(
                pt,
                root.geometry.Point.new(
                    bombadil.render.RangeInclusive.new(0.0, 0.0),
                    bombadil.render.RangeInclusive.new(-200.0, -100.0),
                ),
            ),
            BrowserActionTemplate.scroll(
                pt,
                root.geometry.Point.new(
                    bombadil.render.RangeInclusive.new(0.0, 0.0),
                    bombadil.render.RangeInclusive.new(100.0, 200.0),
                ),
            ),
            BrowserActionTemplate.scroll(
                pt,
                root.geometry.Point.new(
                    bombadil.render.RangeInclusive.new(-200.0, -100.0),
                    bombadil.render.RangeInclusive.new(0.0, 0.0),
                ),
            ),
            BrowserActionTemplate.scroll(
                pt,
                root.geometry.Point.new(
                    bombadil.render.RangeInclusive.new(100.0, 200.0),
                    bombadil.render.RangeInclusive.new(0.0, 0.0),
                ),
            ),
            BrowserActionTemplate.reload(),
            BrowserActionTemplate.wait(),
            BrowserActionTemplate.set_file_input_files("input#file", ["/tmp/example.txt"]),
            BrowserActionTemplate.mouse_drag(
                pt,
                pt,
                bombadil.render.RangeInclusive.new(1, 5),
                bombadil.render.RangeInclusive.new(0, 10),
            ),
            BrowserActionTemplate.set_viewport(
                bombadil.render.RangeInclusive.new(320, 1920),
                bombadil.render.RangeInclusive.new(240, 1080),
            ),
            BrowserActionTemplate.custom("login", []),
        ];
        let keys = templates
            .map((t) -> {
                `${_template_variant_name(t)} ${bombadil.model.action_key<
                    BrowserAction,
                    BrowserActionTemplate,
                >(t)}`
            })
            .join("\n");
        assert.equal(keys, `
            Back 60e839e3a8241847
            Forward db87399e7f8d9fdf
            Click 72474e52f53e216f
            DoubleClick d1d66493adc47ad6
            Hover e7f01d4949383311
            TypeText 9432d62189972886
            TypeText 70ea82526866c7ea
            PressKey c93bc450d62fd98b
            Scroll cdee8087f109c7d2
            Scroll 9425dc150ef7ab26
            Scroll 45059a51f4d853dc
            Scroll 570d54fe23a67ab6
            Reload 5baacf2d68f01b69
            Wait 7a8f94b3770568cd
            SetFileInputFiles 13c1eaddc053ff99
            MouseDrag f2b58b3b656817cb
            SetViewport f0b94cef879752ec
            Custom 1a6b8b2d9c57359d
        `)
    }

    test "apply_dispatches_cdp_commands" {
        let seen = baml.sync.Channel.unbounded<string>();
        let server = root._TestWsServer.start((ws) -> {
            let empty_res: map<string, baml.json.json> = {};
            while (true) {
                let raw: string? = ws.next_text() catch (_) {
                    baml.errors.Io => null,
                };
                let text = raw ?? break;
                let msg = baml.json.parse(text) catch (_) {
                    baml.json.ParseError => break,
                };
                let obj = match (msg) {
                    let m: map<string, baml.json.json> => m,
                    _ => break,
                };
                let method = match (obj.get("method")) {
                    let s: string => s,
                    _ => "",
                };
                seen.send(method) catch (_) {
                    baml.sync.ChannelClosed => {},
                };
                if (obj.get("id") != null) {
                    ws.send_json({ "id": obj["id"], "result": empty_res }) catch (_) {
                        baml.errors.Io => break,
                    };
                }
            }
        });
        defer {
            server.stop();
        }
        let conn = cdp.Connection.connect(server.url);
        defer {
            conn.close();
        }
        let opts = ActionOptions {
            device_scale_factor: 1.0,
            frame_control: null,
        };
        BrowserAction.click(
            bombadil_schema.browser.Fingerprint {
                id: "btn",
                tag: "button",
            },
            root.geometry.Point.new(10.0, 20.0),
        )
        .apply(conn, "s1", null, opts);
        BrowserAction.type_text("hi").apply(conn, "s1", null, opts);
        BrowserAction.press_key(13).apply(conn, "s1", null, opts);
        BrowserAction.set_viewport(800, 600).apply(conn, "s1", null, opts);

        let methods: string[] = [];
        let i = 0;
        while (i < 8) {
            methods.push(seen.recv_timeout(baml.time.Duration.from_seconds(2n)));
            i += 1;
        }
        assert.equal(methods, [
            "Input.dispatchMouseEvent",
            "Input.dispatchMouseEvent",
            "Input.dispatchMouseEvent",
            "Input.insertText",
            "Input.dispatchKeyEvent",
            "Input.dispatchKeyEvent",
            "Input.dispatchKeyEvent",
            "Emulation.setDeviceMetricsOverride",
        ])
    }
}
