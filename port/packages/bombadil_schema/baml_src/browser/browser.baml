// Port of lib/bombadil-schema/src/browser.rs.

type BrowserTraceEntry = root.schema.TraceEntry<BrowserAction, BrowserStateSummary>;

class BrowserStateSummary {
    url: string,
    /// In a `trace.bin`, the screenshot's format (file extension, e.g.
    /// `jpeg`), with the image as the state's payload.
    screenshot: string,
    resources: Resources,
    /// Keys of the action templates available in this state, with their
    /// spec probabilities (see `bombadil::model::StepModel`).
    actions_available: (root.schema.ActionKey, float)[]?,
    /// Key of the action template that led to this state.
    action_taken: root.schema.ActionKey?,
    /// Ids of the code blocks run since the previous state, sorted.
    /// Absent in traces written before block hits were recorded.
    branches: int[]?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let obj: map<string, baml.json.json> = {
                "url": self.url,
                "screenshot": self.screenshot,
                "resources": baml.json.from(self.resources),
            };
            if let actions: (root.schema.ActionKey, float)[] = self.actions_available {
                obj.set("actions_available", baml.json.from(actions));
            }
            if let taken: root.schema.ActionKey = self.action_taken {
                obj.set("action_taken", baml.json.from(taken));
            }
            if let branches: int[] = self.branches {
                obj.set("branches", baml.json.from(branches));
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(j);
            let url = baml.json.to<string>(root._json_require_field(obj, "url"));
            let screenshot = baml.json.to<string>(root._json_require_field(obj, "screenshot"));
            let resources = baml.json.to<Resources>(root._json_require_field(obj, "resources"));
            let actions_available = if (obj.has("actions_available")) {
                baml.json.to<(root.schema.ActionKey, float)[]?>(obj["actions_available"])
            } else {
                null
            };
            let action_taken = if (obj.has("action_taken")) {
                baml.json.to<root.schema.ActionKey?>(obj["action_taken"])
            } else {
                null
            };
            let branches = if (obj.has("branches")) {
                match (obj["branches"]) {
                    null => null,
                    let raw => {
                        let arr = root._json_expect_array(raw);
                        arr.map((el) -> {
                            root._json_expect_uint_range(el, root._U32_MAX, "u32")
                        })
                    },
                }
            } else {
                null
            };
            BrowserStateSummary {
                url: url,
                screenshot: screenshot,
                resources: resources,
                actions_available: actions_available,
                action_taken: action_taken,
                branches: branches,
            }
        }
    }
}

class Resources {
    js_heap_used: int,
    js_heap_total: int,
    dom_nodes: int,
    documents: int,
    js_event_listeners: int,
    layout_objects: int,
    timestamp: float,
    thread_time: float,
    task_duration: float,
    script_duration: float,
}

class FingerprintValidationError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

function _validate_non_blank_option(field_name: string, value: string?) -> void
    throws FingerprintValidationError
{
    if let v: string = value {
        if (v.trim().is_empty()) {
            throw FingerprintValidationError {
                message: `${field_name} is set but is blank`,
            };
        }
    }
}

function _cmp_optional_string(a: string?, b: string?) -> baml.ops.Ordering {
    match (a) {
        null => match (b) {
            null => baml.ops.Ordering.Equal,
            _ => baml.ops.Ordering.Less,
        },
        let sa: string => match (b) {
            null => baml.ops.Ordering.Greater,
            let sb: string => sa.cmp(sb),
        },
    }
}

function _hash_optional_string(v: string?, state: baml.hash.Hasher) -> void {
    match (v) {
        null => {
            false.hash(state);
        },
        let s: string => {
            true.hash(state);
            s.hash(state);
        },
    }
}

function _match_pair(a: string?, b: string?) -> bool? {
    match ((a, b)) {
        (let sa: string, let sb: string) => sa == sb,
        _ => null,
    }
}

function _both_equal(a: string?, b: string?) -> bool {
    _match_pair(a, b) ?? false
}

function _match_role_and_name(a: Fingerprint, b: Fingerprint) -> bool? {
    if (_both_equal(a.role, b.role)) {
        _match_pair(a.accessible_name, b.accessible_name)
    } else {
        null
    }
}

/// DOM element fingerprint. Only non-blank strings are allowed in non-null values.
class Fingerprint {
    // Universal strong identifiers
    test_id: string?,
    id: string?,
    role: string?,
    accessible_name: string?,
    tag: string,

    // Type-specific weak identifiers
    href: string?,
    name_attr: string?,
    placeholder: string?,
    input_type: string?,

    // Fallbacks
    text_content: string?,
    structural_path: string?,

    function default() -> Fingerprint {
        Fingerprint { tag: "" }
    }

    function validate(self) -> void throws FingerprintValidationError {
        _validate_non_blank_option("test_id", self.test_id);
        _validate_non_blank_option("id", self.id);
        _validate_non_blank_option("role", self.role);
        _validate_non_blank_option("accessible_name", self.accessible_name);
        if (self.tag.trim().is_empty()) {
            throw FingerprintValidationError {
                message: "tag is blank",
            };
        }
        _validate_non_blank_option("href", self.href);
        _validate_non_blank_option("name_attr", self.name_attr);
        _validate_non_blank_option("placeholder", self.placeholder);
        _validate_non_blank_option("input_type", self.input_type);
        _validate_non_blank_option("text_content", self.text_content);
        _validate_non_blank_option("structural_path", self.structural_path);

        let has_identifier = self.test_id != null
            || self.id != null
            || self.role != null
            || self.accessible_name != null
            || self.href != null
            || self.name_attr != null
            || self.placeholder != null
            || self.input_type != null
            || self.text_content != null;
        let has_structural = self.structural_path != null;
        if (has_identifier && has_structural) {
            throw FingerprintValidationError {
                message: "structural_path is set together with other identifiers",
            };
        }
        if (!has_identifier && !has_structural) {
            throw FingerprintValidationError {
                message: "neither structural_path nor any other identifier is set",
            };
        }
    }

    function matches(self, other: Fingerprint) -> bool {
        self.validate() catch (e) {
            FingerprintValidationError => baml.sys.panic(`invalid self fingerprint: ${e.message}`),
        };
        other.validate() catch (e) {
            FingerprintValidationError => baml.sys.panic(`invalid other fingerprint: ${e.message}`),
        };

        // Universal strong identifiers in priority order
        if let m: bool = _match_pair(self.test_id, other.test_id) {
            return m;
        }
        if let m: bool = _match_pair(self.id, other.id) {
            return m;
        }
        if let m: bool = _match_role_and_name(self, other) {
            return m;
        }

        // Tag-specific rules, only between elements of the same tag
        if (self.tag == other.tag) {
            if let m: bool = self._matches_same_tag(other) {
                return m;
            }
        }

        // Weak identifiers require full equality; structural_path is last resort
        self == other || (_match_pair(self.structural_path, other.structural_path) ?? false)
    }

    function _matches_same_tag(self, other: Fingerprint) -> bool? {
        match (self.tag) {
            "a" => {
                if (_both_equal(self.href, other.href)) {
                    _match_pair(self.accessible_name, other.accessible_name) ?? true
                } else {
                    null
                }
            },
            "button" => {
                let by_name = _both_equal(self.accessible_name, other.accessible_name);
                let by_type_text = _both_equal(self.input_type, other.input_type)
                    && _both_equal(self.text_content, other.text_content);
                if (by_name || by_type_text) {
                    true
                } else {
                    null
                }
            },
            "input" | "textarea" | "select" => {
                let by_name_or_placeholder = _both_equal(self.name_attr, other.name_attr)
                    || _both_equal(self.placeholder, other.placeholder);
                if (self.input_type == other.input_type && by_name_or_placeholder) {
                    true
                } else {
                    null
                }
            },
            _ => null,
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let obj: map<string, baml.json.json> = {};
            let entries: (string, string?)[] = [
                ("test_id", self.test_id),
                ("id", self.id),
                ("role", self.role),
                ("accessible_name", self.accessible_name),
                ("tag", self.tag),
                ("href", self.href),
                ("name_attr", self.name_attr),
                ("placeholder", self.placeholder),
                ("input_type", self.input_type),
                ("text_content", self.text_content),
                ("structural_path", self.structural_path),
            ];
            for (let entry in entries) {
                if let v: string = entry.1 {
                    obj.set(entry.0, v);
                }
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(j);
            let opt = (key: string) -> string? {
                if (obj.has(key)) {
                    baml.json.to<string?>(obj[key])
                } else {
                    null
                }
            };
            Fingerprint {
                test_id: opt("test_id"),
                id: opt("id"),
                role: opt("role"),
                accessible_name: opt("accessible_name"),
                tag: baml.json.to<string>(root._json_require_field(obj, "tag")),
                href: opt("href"),
                name_attr: opt("name_attr"),
                placeholder: opt("placeholder"),
                input_type: opt("input_type"),
                text_content: opt("text_content"),
                structural_path: opt("structural_path"),
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.test_id == other.test_id
                && self.id == other.id
                && self.role == other.role
                && self.accessible_name == other.accessible_name
                && self.tag == other.tag
                && self.href == other.href
                && self.name_attr == other.name_attr
                && self.placeholder == other.placeholder
                && self.input_type == other.input_type
                && self.text_content == other.text_content
                && self.structural_path == other.structural_path
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            _hash_optional_string(self.test_id, state);
            _hash_optional_string(self.id, state);
            _hash_optional_string(self.role, state);
            _hash_optional_string(self.accessible_name, state);
            self.tag.hash(state);
            _hash_optional_string(self.href, state);
            _hash_optional_string(self.name_attr, state);
            _hash_optional_string(self.placeholder, state);
            _hash_optional_string(self.input_type, state);
            _hash_optional_string(self.text_content, state);
            _hash_optional_string(self.structural_path, state);
            null
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            let checks = [
                _cmp_optional_string(self.test_id, other.test_id),
                _cmp_optional_string(self.id, other.id),
                _cmp_optional_string(self.role, other.role),
                _cmp_optional_string(self.accessible_name, other.accessible_name),
                self.tag.cmp(other.tag),
                _cmp_optional_string(self.href, other.href),
                _cmp_optional_string(self.name_attr, other.name_attr),
                _cmp_optional_string(self.placeholder, other.placeholder),
                _cmp_optional_string(self.input_type, other.input_type),
                _cmp_optional_string(self.text_content, other.text_content),
                _cmp_optional_string(self.structural_path, other.structural_path),
            ];
            for (let ord in checks) {
                if (ord != baml.ops.Ordering.Equal) {
                    return ord;
                }
            }
            baml.ops.Ordering.Equal
        }
    }
}

class BrowserActionBack {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            "Back"
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_unit_tag(j, "Back");
            BrowserActionBack {}
        }
    }
}

class BrowserActionForward {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            "Forward"
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_unit_tag(j, "Forward");
            BrowserActionForward {}
        }
    }
}

class BrowserActionClick {
    fingerprint: Fingerprint,
    point: root.schema.Point,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Click": {
                    "fingerprint": baml.json.from(self.fingerprint),
                    "point": baml.json.from(self.point),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Click"));
            BrowserActionClick {
                fingerprint: baml.json.to<Fingerprint>(
                    root._json_require_field(obj, "fingerprint"),
                ),
                point: baml.json.to<root.schema.Point>(root._json_require_field(obj, "point")),
            }
        }
    }
}

class BrowserActionDoubleClick {
    fingerprint: Fingerprint,
    point: root.schema.Point,
    delay_millis: int?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "DoubleClick": {
                    "fingerprint": baml.json.from(self.fingerprint),
                    "point": baml.json.from(self.point),
                    "delay_millis": self.delay_millis,
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "DoubleClick"));
            let delay_millis = if (obj.has("delay_millis")) {
                baml.json.to<int?>(obj["delay_millis"])
            } else {
                null
            };
            BrowserActionDoubleClick {
                fingerprint: baml.json.to<Fingerprint>(
                    root._json_require_field(obj, "fingerprint"),
                ),
                point: baml.json.to<root.schema.Point>(root._json_require_field(obj, "point")),
                delay_millis: delay_millis,
            }
        }
    }
}

class BrowserActionHover {
    fingerprint: Fingerprint,
    point: root.schema.Point,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Hover": {
                    "fingerprint": baml.json.from(self.fingerprint),
                    "point": baml.json.from(self.point),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Hover"));
            BrowserActionHover {
                fingerprint: baml.json.to<Fingerprint>(
                    root._json_require_field(obj, "fingerprint"),
                ),
                point: baml.json.to<root.schema.Point>(root._json_require_field(obj, "point")),
            }
        }
    }
}

class BrowserActionTypeText {
    text: string,
    delay_millis: int?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            {
                "TypeText": { "text": self.text, "delay_millis": self.delay_millis },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "TypeText"));
            let delay_millis = if (obj.has("delay_millis")) {
                baml.json.to<int?>(obj["delay_millis"])
            } else {
                null
            };
            BrowserActionTypeText {
                text: baml.json.to<string>(root._json_require_field(obj, "text")),
                delay_millis: delay_millis,
            }
        }
    }
}

class BrowserActionPressKey {
    code: int,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "PressKey": { "code": self.code } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "PressKey"));
            BrowserActionPressKey {
                code: root._json_expect_uint_range(
                    root._json_require_field(obj, "code"),
                    root._U8_MAX,
                    "u8",
                ),
            }
        }
    }
}

class BrowserActionScroll {
    origin: root.schema.Point,
    delta: root.schema.Point,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Scroll": {
                    "origin": baml.json.from(self.origin),
                    "delta": baml.json.from(self.delta),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Scroll"));
            BrowserActionScroll {
                origin: baml.json.to<root.schema.Point>(root._json_require_field(obj, "origin")),
                delta: baml.json.to<root.schema.Point>(root._json_require_field(obj, "delta")),
            }
        }
    }
}

/// Only in traces written before `Scroll`.
class BrowserActionScrollUp {
    origin: root.schema.Point,
    distance: float,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "ScrollUp": {
                    "origin": baml.json.from(self.origin),
                    "distance": self.distance,
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "ScrollUp"));
            BrowserActionScrollUp {
                origin: baml.json.to<root.schema.Point>(root._json_require_field(obj, "origin")),
                distance: baml.json.to<float>(root._json_require_field(obj, "distance")),
            }
        }
    }
}

/// Only in traces written before `Scroll`.
class BrowserActionScrollDown {
    origin: root.schema.Point,
    distance: float,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "ScrollDown": {
                    "origin": baml.json.from(self.origin),
                    "distance": self.distance,
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "ScrollDown"));
            BrowserActionScrollDown {
                origin: baml.json.to<root.schema.Point>(root._json_require_field(obj, "origin")),
                distance: baml.json.to<float>(root._json_require_field(obj, "distance")),
            }
        }
    }
}

class BrowserActionReload {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            "Reload"
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_unit_tag(j, "Reload");
            BrowserActionReload {}
        }
    }
}

class BrowserActionWait {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            "Wait"
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_unit_tag(j, "Wait");
            BrowserActionWait {}
        }
    }
}

class BrowserActionSetFileInputFiles {
    selector: string,
    files: string[],

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "SetFileInputFiles": {
                    "selector": self.selector,
                    "files": baml.json.from(self.files),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "SetFileInputFiles"));
            BrowserActionSetFileInputFiles {
                selector: baml.json.to<string>(root._json_require_field(obj, "selector")),
                files: baml.json.to<string[]>(root._json_require_field(obj, "files")),
            }
        }
    }
}

class BrowserActionMouseDrag {
    from: root.schema.Point,
    to: root.schema.Point,
    steps: int,
    delay_millis: int,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "MouseDrag": {
                    "from": baml.json.from(self.from),
                    "to": baml.json.from(self.to),
                    "steps": self.steps,
                    "delay_millis": self.delay_millis,
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "MouseDrag"));
            BrowserActionMouseDrag {
                from: baml.json.to<root.schema.Point>(root._json_require_field(obj, "from")),
                to: baml.json.to<root.schema.Point>(root._json_require_field(obj, "to")),
                steps: root._json_expect_uint_range(
                    root._json_require_field(obj, "steps"),
                    root._U8_MAX,
                    "u8",
                ),
                delay_millis: baml.json.to<int>(root._json_require_field(obj, "delay_millis")),
            }
        }
    }
}

class BrowserActionSetViewport {
    width: int,
    height: int,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            {
                "SetViewport": { "width": self.width, "height": self.height },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "SetViewport"));
            BrowserActionSetViewport {
                width: root._json_expect_uint_range(
                    root._json_require_field(obj, "width"),
                    root._U16_MAX,
                    "u16",
                ),
                height: root._json_expect_uint_range(
                    root._json_require_field(obj, "height"),
                    root._U16_MAX,
                    "u16",
                ),
            }
        }
    }
}

class BrowserActionCustom {
    name: string,
    arguments: baml.json.json[],

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "Custom": { "name": self.name, "arguments": self.arguments } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Custom"));
            BrowserActionCustom {
                name: baml.json.to<string>(root._json_require_field(obj, "name")),
                arguments: root._json_expect_array(root._json_require_field(obj, "arguments")),
            }
        }
    }
}

type BrowserAction = BrowserActionBack
    | BrowserActionForward
    | BrowserActionClick
    | BrowserActionDoubleClick
    | BrowserActionHover
    | BrowserActionTypeText
    | BrowserActionPressKey
    | BrowserActionScroll
    | BrowserActionScrollUp
    | BrowserActionScrollDown
    | BrowserActionReload
    | BrowserActionWait
    | BrowserActionSetFileInputFiles
    | BrowserActionMouseDrag
    | BrowserActionSetViewport
    | BrowserActionCustom;
