// TypeScript/JavaScript specification action decoding and validation into `BrowserActionTemplate`.
// Port of `lib/bombadil-browser/src/js_action.rs`.

/// Error raised when validating or converting a `JsAction` / `JsFingerprint` / `JsPoint` / `JsRect`.
class JsActionError {
    message: string,

    function new(message: string) -> JsActionError throws never {
        JsActionError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// TypeScript-friendly DOM element fingerprint (camelCase JSON keys).
class JsFingerprint {
    test_id: string? @alias("testId"),
    id: string?,
    role: string?,
    accessible_name: string? @alias("accessibleName"),
    tag: string,
    href: string?,
    name_attr: string? @alias("nameAttr"),
    placeholder: string?,
    input_type: string? @alias("inputType"),
    text_content: string? @alias("textContent"),
    structural_path: string? @alias("structuralPath"),

    function to_fingerprint(self) -> bombadil_schema.browser.Fingerprint throws JsActionError {
        if (self.structural_path != null) {
            let has_other = self.test_id != null
                || self.id != null
                || self.role != null
                || self.accessible_name != null
                || self.href != null
                || self.name_attr != null
                || self.placeholder != null
                || self.input_type != null
                || self.text_content != null;
            if (has_other) {
                throw JsActionError.new(
                    "structural_path must not be included when other fingerprint values are present",
                );
            }
        }
        bombadil_schema.browser.Fingerprint {
            test_id: self.test_id,
            id: self.id,
            role: self.role,
            accessible_name: self.accessible_name,
            tag: self.tag,
            href: self.href,
            name_attr: self.name_attr,
            placeholder: self.placeholder,
            input_type: self.input_type,
            text_content: self.text_content,
            structural_path: self.structural_path,
        }
    }
}

/// TypeScript-friendly 2D point range.
class JsPoint {
    x: bombadil.specification.js.JsRange,
    y: bombadil.specification.js.JsRange,

    function to_point_range(self) -> root.geometry.Point<bombadil.render.RangeInclusive<float>>
        throws JsActionError
    {
        let x = self.x.to_f64_range() catch (e) {
            let ce: bombadil.specification.js.JsConversionError =>
                throw JsActionError.new(ce.message),
        };
        let y = self.y.to_f64_range() catch (e) {
            let ce: bombadil.specification.js.JsConversionError =>
                throw JsActionError.new(ce.message),
        };
        root.geometry.Point.new(x, y)
    }
}

/// Like the other ranges, except that a delta can be negative.
function _delta_range(
    range: bombadil.specification.js.JsRange,
) -> bombadil.render.RangeInclusive<float> throws JsActionError {
    let (let start, let end) = match (range.kind) {
        let f: bombadil.specification.js.JsRangeFixed => (f.value, f.value),
        let p: bombadil.specification.js.JsRangePair => (p.start, p.end),
    };
    if (!start.is_finite() || !end.is_finite()) {
        throw JsActionError.new("delta has to be a finite number");
    }
    if (start > end) {
        throw JsActionError.new("low part must be less than or equal to high part of delta");
    }
    bombadil.render.RangeInclusive.new(start, end)
}

class JsActionBack {}

class JsActionForward {}

class JsActionClick {
    fingerprint: JsFingerprint,
    point: JsPoint,
}

class JsActionDoubleClick {
    fingerprint: JsFingerprint,
    point: JsPoint,
    delay_millis: bombadil.specification.js.JsRange?,
}

class JsActionHover {
    fingerprint: JsFingerprint,
    point: JsPoint,
}

class JsActionTypeText {
    text: bombadil.specification.js.JsStringGenerator,
    delay_millis: bombadil.specification.js.JsRange?,
}

class JsActionPressKey {
    code: float,
}

class JsActionScroll {
    origin: JsPoint,
    delta: JsPoint,
}

class JsActionScrollUp {
    origin: JsPoint,
    distance: bombadil.specification.js.JsRange,
}

class JsActionScrollDown {
    origin: JsPoint,
    distance: bombadil.specification.js.JsRange,
}

class JsActionReload {}

class JsActionWait {}

class JsActionSetFileInputFiles {
    selector: string,
    files: string[],
}

class JsActionMouseDrag {
    from: JsPoint,
    to: JsPoint,
    steps: bombadil.specification.js.JsRange,
    delay_millis: bombadil.specification.js.JsRange,
}

class JsActionSetViewport {
    width: bombadil.specification.js.JsRange,
    height: bombadil.specification.js.JsRange,
}

class JsActionCustom {
    name: string,
    args: baml.json.json[],
}

type JsActionKind = JsActionBack
    | JsActionForward
    | JsActionClick
    | JsActionDoubleClick
    | JsActionHover
    | JsActionTypeText
    | JsActionPressKey
    | JsActionScroll
    | JsActionScrollUp
    | JsActionScrollDown
    | JsActionReload
    | JsActionWait
    | JsActionSetFileInputFiles
    | JsActionMouseDrag
    | JsActionSetViewport
    | JsActionCustom;

/// TypeScript-friendly action representation matching JSON produced by the JS specification layer.
class JsAction {
    kind: JsActionKind,

    function to_template(self) -> root.browser.actions.BrowserActionTemplate throws JsActionError {
        match (self.kind) {
            JsActionBack => root.browser.actions.BrowserActionTemplate.back(),
            JsActionForward => root.browser.actions.BrowserActionTemplate.forward(),
            JsActionReload => root.browser.actions.BrowserActionTemplate.reload(),
            JsActionWait => root.browser.actions.BrowserActionTemplate.wait(),
            let c: JsActionClick => root.browser.actions.BrowserActionTemplate.click(
                c.fingerprint.to_fingerprint(),
                c.point.to_point_range(),
            ),
            let dc: JsActionDoubleClick => {
                if (dc.delay_millis != null) {
                    log.warn(
                        "`delay_millis` on a `DoubleClick` action is deprecated and has no effect, and will be removed in a future version",
                    );
                }
                root.browser.actions.BrowserActionTemplate.double_click(
                    dc.fingerprint.to_fingerprint(),
                    dc.point.to_point_range(),
                )
            },
            let h: JsActionHover => root.browser.actions.BrowserActionTemplate.hover(
                h.fingerprint.to_fingerprint(),
                h.point.to_point_range(),
            ),
            let tt: JsActionTypeText => {
                if (tt.delay_millis != null) {
                    log.warn(
                        "`delay_millis` on a `TypeText` action is deprecated and has no effect, and will be removed in a future version",
                    );
                }
                let gen = tt.text.to_string_generator() catch (e) {
                    let ce: bombadil.specification.js.JsConversionError =>
                        throw JsActionError.new(ce.message),
                };
                root.browser.actions.BrowserActionTemplate.type_text(gen)
            },
            let pk: JsActionPressKey => _convert_press_key(pk.code),
            let s: JsActionScroll => root.browser.actions.BrowserActionTemplate.scroll(
                s.origin.to_point_range(),
                root.geometry.Point.new(_delta_range(s.delta.x), _delta_range(s.delta.y)),
            ),
            let su: JsActionScrollUp => _convert_scroll_up(su),
            let sd: JsActionScrollDown => _convert_scroll_down(sd),
            let sf: JsActionSetFileInputFiles => root.browser.actions.BrowserActionTemplate.set_file_input_files(
                sf.selector,
                sf.files,
            ),
            let md: JsActionMouseDrag => _convert_mouse_drag(md),
            let sv: JsActionSetViewport => _convert_set_viewport(sv),
            let cu: JsActionCustom =>
                root.browser.actions.BrowserActionTemplate.custom(cu.name, cu.args),
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            _js_action_from_json(j)
        }
    }
}

function _convert_press_key(code: float) -> root.browser.actions.BrowserActionTemplate
    throws JsActionError
{
    if (!code.is_finite() || code < 0.0 || code > 255.0 || code.fract() != 0.0) {
        throw JsActionError.new(`code must be an integer between 0 and 255, got ${code}`);
    }
    let iv = code.itrunc() catch (_) {
        baml.errors.InvalidArgument =>
            throw JsActionError.new(`code must be an integer between 0 and 255, got ${code}`),
    };
    root.browser.actions.BrowserActionTemplate.press_key(iv)
}

function _convert_scroll_up(su: JsActionScrollUp) -> root.browser.actions.BrowserActionTemplate
    throws JsActionError
{
    log.warn(
        "the `ScrollUp` action is deprecated and will be removed in a future version, use `Scroll` with a negative `delta.y`",
    );
    let dist = su.distance.to_f64_range() catch (e) {
        let ce: bombadil.specification.js.JsConversionError => throw JsActionError.new(ce.message),
    };
    root.browser.actions.BrowserActionTemplate.scroll(
        su.origin.to_point_range(),
        root.geometry.Point.new(
            bombadil.render.RangeInclusive.new(0.0, 0.0),
            bombadil.render.RangeInclusive.new(-dist.end, -dist.start),
        ),
    )
}

function _convert_scroll_down(sd: JsActionScrollDown) -> root.browser.actions.BrowserActionTemplate
    throws JsActionError
{
    log.warn(
        "the `ScrollDown` action is deprecated and will be removed in a future version, use `Scroll` with a positive `delta.y`",
    );
    let dist = sd.distance.to_f64_range() catch (e) {
        let ce: bombadil.specification.js.JsConversionError => throw JsActionError.new(ce.message),
    };
    root.browser.actions.BrowserActionTemplate.scroll(
        sd.origin.to_point_range(),
        root.geometry.Point.new(bombadil.render.RangeInclusive.new(0.0, 0.0), dist),
    )
}

function _convert_mouse_drag(md: JsActionMouseDrag) -> root.browser.actions.BrowserActionTemplate
    throws JsActionError
{
    let steps = md.steps.to_u8_range() catch (e) {
        let ce: bombadil.specification.js.JsConversionError => throw JsActionError.new(ce.message),
    };
    if (steps.start <= 0) {
        throw JsActionError.new(
            `steps start must be greater than 0, got ${steps.start}..=${steps.end}`,
        );
    }
    let delay_u64 = md.delay_millis.to_u64_range() catch (e) {
        let ce: bombadil.specification.js.JsConversionError => throw JsActionError.new(ce.message),
    };
    if (delay_u64.end > 1000n) {
        throw JsActionError.new(
            `delayMillis end must be at most 1000, got ${delay_u64.start}..=${delay_u64.end}`,
        );
    }
    let d_start = delay_u64.start.to_int() catch (_) {
        baml.errors.InvalidArgument => 0,
    };
    let d_end = delay_u64.end.to_int() catch (_) {
        baml.errors.InvalidArgument => 1000,
    };
    root.browser.actions.BrowserActionTemplate.mouse_drag(
        md.from.to_point_range(),
        md.to.to_point_range(),
        steps,
        bombadil.render.RangeInclusive.new(d_start, d_end),
    )
}

function _convert_set_viewport(
    sv: JsActionSetViewport,
) -> root.browser.actions.BrowserActionTemplate throws JsActionError {
    let width = sv.width.to_u16_range() catch (e) {
        let ce: bombadil.specification.js.JsConversionError => throw JsActionError.new(ce.message),
    };
    let height = sv.height.to_u16_range() catch (e) {
        let ce: bombadil.specification.js.JsConversionError => throw JsActionError.new(ce.message),
    };
    for (let pair in [("width", width), ("height", height)]) {
        let r = pair.1;
        if (r.start == 0 || r.end > 10000) {
            throw JsActionError.new(
                `${pair.0} must be an integer range within 1..=10000, got ${r.start}..=${r.end}`,
            );
        }
    }
    root.browser.actions.BrowserActionTemplate.set_viewport(width, height)
}

function _decode_error(message: string) -> baml.json.DecodeError throws never {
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
        _ => throw _decode_error(`expected object for ${label}`),
    }
}

function _req(obj: map<string, baml.json.json>, key: string) -> baml.json.json
    throws baml.json.DecodeError
{
    obj.get(key) ?? throw _decode_error(`missing required field '${key}'`)
}

function _opt_range(
    obj: map<string, baml.json.json>,
    key: string,
) -> bombadil.specification.js.JsRange? throws baml.json.DecodeError {
    if (!obj.has(key) || obj[key] == null) {
        return null;
    }
    baml.json.to<bombadil.specification.js.JsRange>(obj[key])
}

function _json_to_float(j: baml.json.json) -> float throws baml.json.DecodeError {
    match (j) {
        let f: float => f,
        let i: int => i * 1.0,
        let bi: bigint => float.parse(bi.to_string()) catch (_) {
            baml.errors.ParseError => throw _decode_error(`expected float, got ${bi}`),
        },
        _ => throw _decode_error(`expected number, got ${string.from(j)}`),
    }
}

function _decode_js_fingerprint(j: baml.json.json) -> JsFingerprint throws baml.json.DecodeError {
    let obj = _expect_obj(j, "JsFingerprint");
    let opt = (key: string) -> string? {
        if (!obj.has(key) || obj[key] == null) {
            null
        } else {
            baml.json.to<string>(obj[key])
        }
    };
    JsFingerprint {
        test_id: opt("testId"),
        id: opt("id"),
        role: opt("role"),
        accessible_name: opt("accessibleName"),
        tag: baml.json.to<string>(_req(obj, "tag")),
        href: opt("href"),
        name_attr: opt("nameAttr"),
        placeholder: opt("placeholder"),
        input_type: opt("inputType"),
        text_content: opt("textContent"),
        structural_path: opt("structuralPath"),
    }
}

function _decode_js_point(j: baml.json.json) -> JsPoint throws baml.json.DecodeError {
    let obj = _expect_obj(j, "JsPoint");
    JsPoint {
        x: baml.json.to<bombadil.specification.js.JsRange>(_req(obj, "x")),
        y: baml.json.to<bombadil.specification.js.JsRange>(_req(obj, "y")),
    }
}

function _js_action_from_json(j: baml.json.json) -> JsAction throws baml.json.DecodeError {
    match (j) {
        "Back" => return JsAction {
            kind: JsActionBack {},
        },
        "Forward" => return JsAction {
            kind: JsActionForward {},
        },
        "Reload" => return JsAction {
            kind: JsActionReload {},
        },
        "Wait" => return JsAction {
            kind: JsActionWait {},
        },
        _ => {},
    }
    let outer = _expect_obj(j, "JsAction");
    let keys: string[] = outer.keys().collect();
    if (keys.length() != 1) {
        throw _decode_error("expected single-key tagged object for JsAction");
    }
    let tag = keys[0];
    let inner = _expect_obj(outer[tag], tag);
    let kind: JsActionKind = match (tag) {
        "Click" => JsActionClick {
            fingerprint: _decode_js_fingerprint(_req(inner, "fingerprint")),
            point: _decode_js_point(_req(inner, "point")),
        },
        "DoubleClick" => JsActionDoubleClick {
            fingerprint: _decode_js_fingerprint(_req(inner, "fingerprint")),
            point: _decode_js_point(_req(inner, "point")),
            delay_millis: _opt_range(inner, "delayMillis"),
        },
        "Hover" => JsActionHover {
            fingerprint: _decode_js_fingerprint(_req(inner, "fingerprint")),
            point: _decode_js_point(_req(inner, "point")),
        },
        "TypeText" => JsActionTypeText {
            text: baml.json.to<bombadil.specification.js.JsStringGenerator>(_req(inner, "text")),
            delay_millis: _opt_range(inner, "delayMillis"),
        },
        "PressKey" => JsActionPressKey {
            code: _json_to_float(_req(inner, "code")),
        },
        "Scroll" => JsActionScroll {
            origin: _decode_js_point(_req(inner, "origin")),
            delta: _decode_js_point(_req(inner, "delta")),
        },
        "ScrollUp" => JsActionScrollUp {
            origin: _decode_js_point(_req(inner, "origin")),
            distance: baml.json.to<bombadil.specification.js.JsRange>(_req(inner, "distance")),
        },
        "ScrollDown" => JsActionScrollDown {
            origin: _decode_js_point(_req(inner, "origin")),
            distance: baml.json.to<bombadil.specification.js.JsRange>(_req(inner, "distance")),
        },
        "SetFileInputFiles" => JsActionSetFileInputFiles {
            selector: baml.json.to<string>(_req(inner, "selector")),
            files: baml.json.to<string[]>(_req(inner, "files")),
        },
        "MouseDrag" => JsActionMouseDrag {
            from: _decode_js_point(_req(inner, "from")),
            to: _decode_js_point(_req(inner, "to")),
            steps: baml.json.to<bombadil.specification.js.JsRange>(_req(inner, "steps")),
            delay_millis: baml.json.to<bombadil.specification.js.JsRange>(
                _req(inner, "delayMillis"),
            ),
        },
        "SetViewport" => JsActionSetViewport {
            width: baml.json.to<bombadil.specification.js.JsRange>(_req(inner, "width")),
            height: baml.json.to<bombadil.specification.js.JsRange>(_req(inner, "height")),
        },
        "Custom" => {
            let args = match (_req(inner, "args")) {
                let arr: baml.json.json[] => arr,
                _ => throw _decode_error("expected array for Custom.args"),
            };
            JsActionCustom {
                name: baml.json.to<string>(_req(inner, "name")),
                args: args,
            }
        },
        _ => throw _decode_error(`unknown JsAction variant '${tag}'`),
    };
    JsAction { kind: kind }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/js_action.rs)
// ============================================================================

function _make_js_fingerprint(
    tag: string,
    ids: string?[],
    structural_path: string?,
) -> JsFingerprint throws never {
    JsFingerprint {
        test_id: ids[0],
        id: ids[1],
        role: ids[2],
        accessible_name: ids[3],
        tag: tag,
        href: ids[4],
        name_attr: ids[5],
        placeholder: ids[6],
        input_type: ids[7],
        text_content: ids[8],
        structural_path: structural_path,
    }
}

function _js_fingerprints_gen() -> hegel_test.Generator<JsFingerprint> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> JsFingerprint {
        let tag = tc.draw(hegel_test.text(max_len = 8));
        if (tc.draw(hegel_test.booleans())) {
            let empty_ids: string?[] = [null, null, null, null, null, null, null, null, null];
            _make_js_fingerprint(tag, empty_ids, tc.draw(hegel_test.text(max_len = 8)))
        } else {
            let ids: string?[] = [];
            let i = 0;
            while (i < 9) {
                ids.push(tc.draw(hegel_test.optional(hegel_test.text(max_len = 8))));
                i += 1;
            }
            _make_js_fingerprint(tag, ids, null)
        }
    })
}

function _coordinates_gen() -> hegel_test.Generator<float> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> float {
        tc.draw(hegel_test.floats(0.0, 1e6))
    })
}

function _coordinate_ranges_gen() -> hegel_test.Generator<bombadil.render.RangeInclusive<float>>
    throws never
{
    hegel_test.from_fn(
        (tc: hegel_test.TestCase) -> bombadil.render.RangeInclusive<float> {
            let start = tc.draw(_coordinates_gen());
            let end = tc.draw(hegel_test.floats(start, 1e6));
            bombadil.render.RangeInclusive.new(start, end)
        },
    )
}

function _make_js_range(
    tc: hegel_test.TestCase,
    range: bombadil.render.RangeInclusive<float>,
) -> bombadil.specification.js.JsRange throws hegel_test.Rejected | baml.errors.InvalidArgument {
    if (range.start == range.end && tc.draw(hegel_test.booleans())) {
        bombadil.specification.js.JsRange.fixed(range.start)
    } else {
        bombadil.specification.js.JsRange.pair(range.start, range.end)
    }
}

function _js_ranges_invalid_gen() -> hegel_test.Generator<bombadil.specification.js.JsRange>
    throws never
{
    hegel_test.from_fn(
        (tc: hegel_test.TestCase) -> bombadil.specification.js.JsRange {
            let valid = tc.draw(_coordinates_gen());
            let invalid = if (tc.draw(hegel_test.booleans())) {
                tc.draw(hegel_test.sampled_from([0.0 / 0.0, 1.0 / 0.0, -1.0 / 0.0]))
            } else {
                tc.draw(hegel_test.floats(-1e6, -1e-9))
            };
            match (tc.draw(hegel_test.integers(0, 3))) {
                0 => bombadil.specification.js.JsRange.fixed(invalid),
                1 => bombadil.specification.js.JsRange.pair(invalid, valid),
                2 => bombadil.specification.js.JsRange.pair(valid, invalid),
                _ => {
                    let low = tc.draw(hegel_test.floats(0.0, 1e6));
                    let gap = tc.draw(hegel_test.floats(1.0, 1e6));
                    bombadil.specification.js.JsRange.pair(low + gap, low)
                },
            }
        },
    )
}

function _mouse_drag_with_delay(delay_millis: bombadil.specification.js.JsRange) -> JsAction
    throws never
{
    JsAction {
        kind: JsActionMouseDrag {
            from: JsPoint {
                x: bombadil.specification.js.JsRange.fixed(0.0),
                y: bombadil.specification.js.JsRange.fixed(0.0),
            },
            to: JsPoint {
                x: bombadil.specification.js.JsRange.fixed(1.0),
                y: bombadil.specification.js.JsRange.fixed(1.0),
            },
            steps: bombadil.specification.js.JsRange.fixed(1.0),
            delay_millis: delay_millis,
        },
    }
}

testset "js_action" {
    test "pointer_actions_keep_their_fingerprint_and_point" {
        hegel_test.hegel<baml.errors.InvalidArgument | JsActionError>(
            (tc) -> {
                let js_fp = tc.draw(_js_fingerprints_gen());
                let fp = bombadil_schema.browser.Fingerprint {
                    test_id: js_fp.test_id,
                    id: js_fp.id,
                    role: js_fp.role,
                    accessible_name: js_fp.accessible_name,
                    tag: js_fp.tag,
                    href: js_fp.href,
                    name_attr: js_fp.name_attr,
                    placeholder: js_fp.placeholder,
                    input_type: js_fp.input_type,
                    text_content: js_fp.text_content,
                    structural_path: js_fp.structural_path,
                };
                let pt = root.geometry.Point.new(
                    tc.draw(_coordinate_ranges_gen()),
                    tc.draw(_coordinate_ranges_gen()),
                );
                let js_pt = JsPoint {
                    x: _make_js_range(tc, pt.x),
                    y: _make_js_range(tc, pt.y),
                };
                let click = JsAction {
                    kind: JsActionClick {
                        fingerprint: js_fp,
                        point: js_pt,
                    },
                }
                .to_template();
                assert.equal(
                    click,
                    root.browser.actions.BrowserActionTemplate.click(fp, pt),
                );
                let dc = JsAction {
                    kind: JsActionDoubleClick {
                        fingerprint: js_fp,
                        point: js_pt,
                        delay_millis: null,
                    },
                }
                .to_template();
                assert.equal(
                    dc,
                    root.browser.actions.BrowserActionTemplate.double_click(fp, pt),
                );
                let hv = JsAction {
                    kind: JsActionHover {
                        fingerprint: js_fp,
                        point: js_pt,
                    },
                }
                .to_template();
                assert.equal(hv, root.browser.actions.BrowserActionTemplate.hover(fp, pt));
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "pointer_actions_reject_a_structural_path_beside_an_identifier" {
        hegel_test.hegel(
            (tc) -> {
                let ids: string?[] = [];
                let i = 0;
                while (i < 9) {
                    ids.push(tc.draw(hegel_test.optional(hegel_test.text(max_len = 8))));
                    i += 1;
                }
                let req_idx = tc.draw(hegel_test.integers(0, 8));
                if (ids[req_idx] == null) {
                    ids[req_idx] = tc.draw(hegel_test.text(max_len = 8));
                }
                let fp = _make_js_fingerprint(
                    tc.draw(hegel_test.text(max_len = 8)),
                    ids,
                    tc.draw(hegel_test.text(max_len = 8)),
                );
                let pt = JsPoint {
                    x: bombadil.specification.js.JsRange.fixed(tc.draw(_coordinates_gen())),
                    y: bombadil.specification.js.JsRange.fixed(tc.draw(_coordinates_gen())),
                };
                let actions = [
                    JsAction {
                        kind: JsActionClick {
                            fingerprint: fp,
                            point: pt,
                        },
                    },
                    JsAction {
                        kind: JsActionDoubleClick {
                            fingerprint: fp,
                            point: pt,
                            delay_millis: null,
                        },
                    },
                    JsAction {
                        kind: JsActionHover {
                            fingerprint: fp,
                            point: pt,
                        },
                    },
                ];
                for (let act in actions) {
                    let err = {
                        act.to_template();
                        ""
                    } catch (e) {
                        let je: JsActionError => je.message,
                    };
                    assert.contains(err, "structural_path");
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "pointer_actions_reject_an_invalid_point" {
        hegel_test.hegel(
            (tc) -> {
                let fp = tc.draw(_js_fingerprints_gen());
                let valid = bombadil.specification.js.JsRange.fixed(tc.draw(_coordinates_gen()));
                let invalid = tc.draw(_js_ranges_invalid_gen());
                let pt = if (tc.draw(hegel_test.booleans())) {
                    JsPoint {
                        x: invalid,
                        y: valid,
                    }
                } else {
                    JsPoint {
                        x: valid,
                        y: invalid,
                    }
                };
                let actions = [
                    JsAction {
                        kind: JsActionClick {
                            fingerprint: fp,
                            point: pt,
                        },
                    },
                    JsAction {
                        kind: JsActionDoubleClick {
                            fingerprint: fp,
                            point: pt,
                            delay_millis: null,
                        },
                    },
                    JsAction {
                        kind: JsActionHover {
                            fingerprint: fp,
                            point: pt,
                        },
                    },
                ];
                for (let act in actions) {
                    let failed = {
                        act.to_template();
                        false
                    } catch (_) {
                        JsActionError => true,
                    };
                    assert.is_true(failed);
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_deserialize_js_action_with_float_integers" {
        let a1 = baml.json.decode<JsAction>(`{"TypeText": {"text": "Email", "delayMillis": 43.0}}`);
        match (a1.kind) {
            let tt: JsActionTypeText => {
                assert.equal(
                    tt.delay_millis,
                    bombadil.specification.js.JsRange.fixed(43.0),
                );
                assert.is_true(
                    tt.text.kind is bombadil.specification.js.JsStringGeneratorEmail,
                );
            },
            _ => baml.sys.panic("expected TypeText with Email"),
        }

        let a2 = baml.json.decode<JsAction>(`{"PressKey": {"code": 13.0}}`);
        match (a2.kind) {
            let pk: JsActionPressKey => assert.equal(pk.code, 13.0),
            _ => baml.sys.panic("expected PressKey"),
        }
        assert.is_true(true)
    }

    test "test_to_browser_action_does_not_silently_truncate_floats" {
        let act = _mouse_drag_with_delay(bombadil.specification.js.JsRange.fixed(43.9));
        let err = {
            act.to_template();
            ""
        } catch (e) {
            let je: JsActionError => je.message,
        };
        assert.contains(err, "fractional")
    }

    test "test_type_text_ignores_deprecated_delay_millis" {
        let a1 = baml.json
            .decode<JsAction>(`{"TypeText": {"text": "Email", "delayMillis": 43.9}}`)
            .to_template();
        assert.is_true(
            a1.kind is root.browser.actions.ActionTypeText<
                bombadil.specification.generators.StringGenerator,
            >,
        );
        let a2 = baml.json
            .decode<JsAction>(`{"TypeText": {"text": "Email"}}`)
            .to_template();
        assert.is_true(
            a2.kind is root.browser.actions.ActionTypeText<
                bombadil.specification.generators.StringGenerator,
            >,
        )
    }

    test "test_deprecated_scrolls_become_scroll" {
        let deprecated = baml.json
            .decode<JsAction>(
                `{"ScrollUp": {"origin": {"x": 1, "y": 2}, "distance": [10, 20]}}`,
            )
            .to_template();
        let current = baml.json
            .decode<JsAction>(
                `{"Scroll": {"origin": {"x": 1, "y": 2}, "delta": {"x": 0, "y": [-20, -10]}}}`,
            )
            .to_template();
        assert.equal(deprecated, current)
    }

    test "test_to_browser_action_validates_code_range" {
        let e1 = {
            JsAction {
                kind: JsActionPressKey { code: 256.0 },
            }
            .to_template();
            ""
        } catch (e) {
            let je: JsActionError => je.message,
        };
        assert.contains(e1, "between 0 and 255");

        let e2 = {
            JsAction {
                kind: JsActionPressKey { code: 13.5 },
            }
            .to_template();
            ""
        } catch (e) {
            let je: JsActionError => je.message,
        };
        assert.contains(e2, "integer")
    }

    test "test_to_browser_action_validates_delay_millis" {
        let e1 = {
            _mouse_drag_with_delay(bombadil.specification.js.JsRange.fixed(-10.0)).to_template();
            ""
        } catch (e) {
            let je: JsActionError => je.message,
        };
        assert.contains(e1, "negative");

        let e2 = {
            _mouse_drag_with_delay(bombadil.specification.js.JsRange.fixed(0.0 / 0.0))
                .to_template();
            ""
        } catch (e) {
            let je: JsActionError => je.message,
        };
        assert.contains(e2, "finite")
    }

    test "test_mouse_drag_round_trip" {
        let raw = `{"MouseDrag": {"from": {"x": 1.0, "y": [1.0, 2.0]}, "to": {"x": 100.0, "y": [200.0, 300.0]}, "steps": 10.0, "delayMillis": 5.0}}`;
        let tpl = baml.json.decode<JsAction>(raw).to_template();
        assert.equal(
            tpl,
            root.browser.actions.BrowserActionTemplate.mouse_drag(
                root.geometry.Point.new(
                    bombadil.render.RangeInclusive.new(1.0, 1.0),
                    bombadil.render.RangeInclusive.new(1.0, 2.0),
                ),
                root.geometry.Point.new(
                    bombadil.render.RangeInclusive.new(100.0, 100.0),
                    bombadil.render.RangeInclusive.new(200.0, 300.0),
                ),
                bombadil.render.RangeInclusive.new(10, 10),
                bombadil.render.RangeInclusive.new(5, 5),
            ),
        )
    }

    test "test_mouse_drag_validates_steps" {
        for (let bad in [0.0, 256.0, 1.5, 0.0 / 0.0]) {
            let act = JsAction {
                kind: JsActionMouseDrag {
                    from: JsPoint {
                        x: bombadil.specification.js.JsRange.fixed(0.0),
                        y: bombadil.specification.js.JsRange.fixed(0.0),
                    },
                    to: JsPoint {
                        x: bombadil.specification.js.JsRange.fixed(1.0),
                        y: bombadil.specification.js.JsRange.fixed(1.0),
                    },
                    steps: bombadil.specification.js.JsRange.fixed(bad),
                    delay_millis: bombadil.specification.js.JsRange.fixed(0.0),
                },
            };
            let failed = {
                act.to_template();
                false
            } catch (_) {
                JsActionError => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }

    test "test_set_viewport_round_trip" {
        let tpl = baml.json
            .decode<JsAction>(`{"SetViewport": {"width": 1024.0, "height": 768.0}}`)
            .to_template();
        assert.equal(
            tpl,
            root.browser.actions.BrowserActionTemplate.set_viewport(
                bombadil.render.RangeInclusive.new(1024, 1024),
                bombadil.render.RangeInclusive.new(768, 768),
            ),
        )
    }

    test "test_set_viewport_validates_dimensions" {
        let cases: (float, float)[] = [
            (0.0, 600.0),
            (800.0, 0.0),
            (-1.0, 600.0),
            (10001.0, 600.0),
            (800.5, 600.0),
            (0.0 / 0.0, 600.0),
        ];
        for (let pair in cases) {
            let act = JsAction {
                kind: JsActionSetViewport {
                    width: bombadil.specification.js.JsRange.fixed(pair.0),
                    height: bombadil.specification.js.JsRange.fixed(pair.1),
                },
            };
            let failed = {
                act.to_template();
                false
            } catch (_) {
                JsActionError => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }
}
