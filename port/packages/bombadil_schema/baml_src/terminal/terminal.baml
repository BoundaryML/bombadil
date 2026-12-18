// Port of lib/bombadil-schema/src/terminal.rs.

type TerminalTraceEntry = root.schema.TraceEntry<TerminalAction, TerminalStateSummary>;

class TerminalActionTypeText {
    text: string,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "TypeText": { "text": self.text } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "TypeText"));
            TerminalActionTypeText {
                text: baml.json.to<string>(root._json_require_field(obj, "text")),
            }
        }
    }
}

class TerminalActionResize {
    size: TerminalSize,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            { "Resize": { "size": baml.json.from(self.size) } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Resize"));
            TerminalActionResize {
                size: baml.json.to<TerminalSize>(root._json_require_field(obj, "size")),
            }
        }
    }
}

class TerminalActionClick {
    row: int,
    column: int,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "Click": { "row": self.row, "column": self.column } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Click"));
            TerminalActionClick {
                row: root._json_expect_uint_range(
                    root._json_require_field(obj, "row"),
                    root._U16_MAX,
                    "u16",
                ),
                column: root._json_expect_uint_range(
                    root._json_require_field(obj, "column"),
                    root._U16_MAX,
                    "u16",
                ),
            }
        }
    }
}

class TerminalActionScrollUp {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let empty: map<string, baml.json.json> = {};
            { "ScrollUp": empty }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_empty_object_tag(j, "ScrollUp");
            TerminalActionScrollUp {}
        }
    }
}

class TerminalActionScrollDown {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            let empty: map<string, baml.json.json> = {};
            { "ScrollDown": empty }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_empty_object_tag(j, "ScrollDown");
            TerminalActionScrollDown {}
        }
    }
}

type TerminalAction = TerminalActionTypeText
    | TerminalActionResize
    | TerminalActionClick
    | TerminalActionScrollUp
    | TerminalActionScrollDown;

/// Per-state metadata in a terminal trace. The screen contents (grid,
/// scrollback, modes) are in the ghostty snapshot stored next to it.
class TerminalStateSummary {
    scroll_offset: int,
    cursor: TerminalCursor,
    exit_status: ProcessExitStatus?,
    /// Keys of the action templates available in this state, with their
    /// spec probabilities (see `bombadil::model::StepModel`).
    actions_available: (root.schema.ActionKey, float)[]?,
    /// Key of the action template that led to this state.
    action_taken: root.schema.ActionKey?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let obj: map<string, baml.json.json> = {
                "scroll_offset": self.scroll_offset,
                "cursor": baml.json.from(self.cursor),
                "exit_status": baml.json.from(self.exit_status),
            };
            if let actions: (root.schema.ActionKey, float)[] = self.actions_available {
                obj.set("actions_available", baml.json.from(actions));
            }
            if let taken: root.schema.ActionKey = self.action_taken {
                obj.set("action_taken", baml.json.from(taken));
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(j);
            let scroll_offset = root._json_expect_uint_range(
                root._json_require_field(obj, "scroll_offset"),
                root._U32_MAX,
                "u32",
            );
            let cursor = baml.json.to<TerminalCursor>(root._json_require_field(obj, "cursor"));
            let exit_status = if (obj.has("exit_status")) {
                baml.json.to<ProcessExitStatus?>(obj["exit_status"])
            } else {
                null
            };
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
            TerminalStateSummary {
                scroll_offset: scroll_offset,
                cursor: cursor,
                exit_status: exit_status,
                actions_available: actions_available,
                action_taken: action_taken,
            }
        }
    }
}

class ProcessExitStatus {
    signal: string?,
    code: int,
}

class TerminalCursor {
    position: TerminalCursorPosition,
    visible: bool,
    blinking: bool,
    visual_style: TerminalCursorVisualStyle,
    color: TerminalColor,
}

class TerminalCursorPosition {
    column: int,
    row: int,
}

enum TerminalCursorVisualStyle {
    Bar,
    Block,
    Underline,
    BlockHollow,
    Unknown,
}

class TerminalSize {
    columns: int,
    rows: int,

    function cell_count(self) -> int {
        self.columns * self.rows
    }
}

class TerminalSizeOf<T> {
    columns: T,
    rows: T,
}

class TerminalGrid {
    cells: TerminalCell[],
    size: TerminalSize,

    function with_size(size: TerminalSize) -> TerminalGrid {
        let count = size.cell_count();
        let cells: TerminalCell[] = [];
        let i = 0;
        while (i < count) {
            cells.push(TerminalCellEmpty {
                style: TerminalStyle.default(),
            });
            i += 1;
        }
        TerminalGrid {
            cells: cells,
            size: size,
        }
    }

    function from_cells(size: TerminalSize, cells: TerminalCell[]) -> TerminalGrid {
        let expected = size.cell_count();
        if (cells.length() != expected) {
            baml.sys.panic(
                `cannot create grid of size (${size.rows}, ${size.columns}) from ${cells.length()} cells`,
            );
        }
        TerminalGrid {
            cells: cells,
            size: size,
        }
    }

    function _cell_index(self, row: int, column: int, op: string) -> int {
        if (row < 0 || row >= self.size.rows || column < 0 || column >= self.size.columns) {
            baml.sys.panic(
                `cannot ${op} into (${row}, ${column}) in grid of size (${self.size.rows}, ${self.size.columns})`,
            );
        }
        row * self.size.columns + column
    }

    function get(self, row: int, column: int) -> TerminalCell {
        self.cells[self._cell_index(row, column, "index")]
    }

    function set(self, row: int, column: int, cell: TerminalCell) -> void {
        let idx = self._cell_index(row, column, "index_mut");
        self.cells[idx] = cell;
    }

    function iter(self) -> TerminalCell[] {
        self.cells
    }

    implements baml.ops.Index<(int, int)> {
        type Output = TerminalCell;

        function index(self, idx: (int, int)) -> TerminalCell {
            self.get(idx.0, idx.1)
        }
    }
}

class TerminalCellOccupied {
    contents: string,
    wide: bool,
    style: TerminalStyle,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Occupied": {
                    "contents": self.contents,
                    "wide": self.wide,
                    "style": baml.json.from(self.style),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Occupied"));
            TerminalCellOccupied {
                contents: baml.json.to<string>(root._json_require_field(obj, "contents")),
                wide: baml.json.to<bool>(root._json_require_field(obj, "wide")),
                style: baml.json.to<TerminalStyle>(root._json_require_field(obj, "style")),
            }
        }
    }
}

class TerminalCellEmpty {
    style: TerminalStyle,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            { "Empty": { "style": baml.json.from(self.style) } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Empty"));
            TerminalCellEmpty {
                style: baml.json.to<TerminalStyle>(root._json_require_field(obj, "style")),
            }
        }
    }
}

class TerminalCellContinuation {
    style: TerminalStyle,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            { "Continuation": { "style": baml.json.from(self.style) } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Continuation"));
            TerminalCellContinuation {
                style: baml.json.to<TerminalStyle>(root._json_require_field(obj, "style")),
            }
        }
    }
}

type TerminalCell = TerminalCellOccupied | TerminalCellEmpty | TerminalCellContinuation;

class TerminalStyle {
    foreground_color: TerminalColor,
    background_color: TerminalColor,
    underline_color: TerminalColor,
    underline: TerminalUnderline,
    attributes: TerminalAttributes,

    function default() -> TerminalStyle {
        TerminalStyle {
            foreground_color: TerminalColorNone {},
            background_color: TerminalColorNone {},
            underline_color: TerminalColorNone {},
            underline: TerminalUnderline.None,
            attributes: TerminalAttributes.empty(),
        }
    }
}

class TerminalColorNone {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            "None"
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_unit_tag(j, "None");
            TerminalColorNone {}
        }
    }
}

class TerminalColorPalette {
    index: int,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "Palette": self.index }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            TerminalColorPalette {
                index: root._json_expect_uint_range(
                    root._json_expect_tag(j, "Palette"),
                    root._U8_MAX,
                    "u8",
                ),
            }
        }
    }
}

class TerminalColorRgb {
    r: int,
    g: int,
    b: int,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "RGB": { "r": self.r, "g": self.g, "b": self.b } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "RGB"));
            TerminalColorRgb {
                r: root._json_expect_uint_range(
                    root._json_require_field(obj, "r"),
                    root._U8_MAX,
                    "u8",
                ),
                g: root._json_expect_uint_range(
                    root._json_require_field(obj, "g"),
                    root._U8_MAX,
                    "u8",
                ),
                b: root._json_expect_uint_range(
                    root._json_require_field(obj, "b"),
                    root._U8_MAX,
                    "u8",
                ),
            }
        }
    }
}

type TerminalColor = TerminalColorNone | TerminalColorPalette | TerminalColorRgb;

enum ANSIColor {
    Black,
    Red,
    Green,
    Yellow,
    Blue,
    Magenta,
    Cyan,
    White,
    Default,
    BrightBlack,
    BrightRed,
    BrightGreen,
    BrightYellow,
    BrightBlue,
    BrightMagenta,
    BrightCyan,
    BrightWhite,
}

enum TerminalUnderline {
    None,
    Single,
    Double,
    Curly,
    Dotted,
    Dashed,
}

const ATTR_BOLD: int = 0b00000001;
const ATTR_ITALIC: int = 0b00000010;
const ATTR_BLINK: int = 0b00000100;
const ATTR_INVERSE: int = 0b00001000;
const ATTR_STRIKETHROUGH: int = 0b00010000;
const ATTR_DIM: int = 0b00100000;
const ATTR_INVISIBLE: int = 0b01000000;
const ATTR_OVERLINE: int = 0b10000000;
const ATTR_ALL: int = 0b11111111;

class TerminalAttributes {
    bits_value: int,

    function empty() -> TerminalAttributes {
        TerminalAttributes { bits_value: 0 }
    }

    function all() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_ALL,
        }
    }

    function bold() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_BOLD,
        }
    }

    function italic() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_ITALIC,
        }
    }

    function blink() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_BLINK,
        }
    }

    function inverse() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_INVERSE,
        }
    }

    function strikethrough() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_STRIKETHROUGH,
        }
    }

    function dim() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_DIM,
        }
    }

    function invisible() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_INVISIBLE,
        }
    }

    function overline() -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_OVERLINE,
        }
    }

    function from_bits(bits: int) -> TerminalAttributes? {
        if (bits < 0 || bits > ATTR_ALL) {
            return null;
        }
        TerminalAttributes { bits_value: bits }
    }

    function from_bits_truncate(bits: int) -> TerminalAttributes {
        TerminalAttributes {
            bits_value: bits & ATTR_ALL,
        }
    }

    function bits(self) -> int {
        self.bits_value
    }

    function is_empty(self) -> bool {
        self.bits_value == 0
    }

    function is_all(self) -> bool {
        self.bits_value == ATTR_ALL
    }

    function contains(self, other: TerminalAttributes) -> bool {
        (self.bits_value & other.bits_value) == other.bits_value
    }

    function intersects(self, other: TerminalAttributes) -> bool {
        (self.bits_value & other.bits_value) != 0
    }

    function insert(self, other: TerminalAttributes) -> void {
        self.bits_value = (self.bits_value | other.bits_value) & ATTR_ALL;
    }

    function remove(self, other: TerminalAttributes) -> void {
        self.bits_value = self.bits_value & (ATTR_ALL ^ other.bits_value);
    }

    function toggle(self, other: TerminalAttributes) -> void {
        self.bits_value = (self.bits_value ^ other.bits_value) & ATTR_ALL;
    }

    function set(self, other: TerminalAttributes, value: bool) -> void {
        if (value) {
            self.insert(other);
        } else {
            self.remove(other);
        }
    }

    function union(self, other: TerminalAttributes) -> TerminalAttributes {
        TerminalAttributes {
            bits_value: (self.bits_value | other.bits_value) & ATTR_ALL,
        }
    }

    function intersection(self, other: TerminalAttributes) -> TerminalAttributes {
        TerminalAttributes {
            bits_value: self.bits_value & other.bits_value,
        }
    }

    function difference(self, other: TerminalAttributes) -> TerminalAttributes {
        TerminalAttributes {
            bits_value: self.bits_value & (ATTR_ALL ^ other.bits_value),
        }
    }

    function symmetric_difference(self, other: TerminalAttributes) -> TerminalAttributes {
        TerminalAttributes {
            bits_value: (self.bits_value ^ other.bits_value) & ATTR_ALL,
        }
    }

    function complement(self) -> TerminalAttributes {
        TerminalAttributes {
            bits_value: ATTR_ALL ^ (self.bits_value & ATTR_ALL),
        }
    }

    implements baml.ops.BitOr<TerminalAttributes> {
        type Output = TerminalAttributes;

        function bit_or(self, rhs: TerminalAttributes) -> TerminalAttributes {
            self.union(rhs)
        }
    }

    implements baml.ops.BitAnd<TerminalAttributes> {
        type Output = TerminalAttributes;

        function bit_and(self, rhs: TerminalAttributes) -> TerminalAttributes {
            self.intersection(rhs)
        }
    }

    implements baml.ops.BitXor<TerminalAttributes> {
        type Output = TerminalAttributes;

        function bit_xor(self, rhs: TerminalAttributes) -> TerminalAttributes {
            self.symmetric_difference(rhs)
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.bits_value
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            TerminalAttributes {
                bits_value: root._json_expect_uint_range(j, root._U8_MAX, "u8"),
            }
        }
    }
}
