// Port of lib/bombadil-schema/src/schema.rs.

/// Raised by `Time.duration_since` when `earlier` is later than `self`.
class TimeOrderError {
    /// Positive duration by which `earlier` exceeds `self`.
    duration: baml.time.Duration,

    implements baml.ToString {
        function to_string(self) -> string {
            `earlier time is ${self.duration.to_microseconds()}us ahead`
        }
    }
}

/// Time represented as microseconds since UNIX_EPOCH (unsigned 64-bit).
class Time {
    micros: bigint,

    function from_system_time(time: baml.time.Instant) -> Time {
        let us = time.to_timestamp_microseconds();
        if (us <= 0n) {
            Time { micros: 0n }
        } else {
            Time {
                micros: us & root._U64_MAX,
            }
        }
    }

    function to_system_time(self) -> baml.time.Instant {
        baml.time.Instant.from_timestamp_microseconds(self.micros)
    }

    function epoch() -> Time {
        Time { micros: 0n }
    }

    function from_micros(micros: int | bigint) -> Time throws baml.errors.InvalidArgument {
        let value = root._int_to_bigint(micros);
        if (value < 0n || value > root._U64_MAX) {
            throw baml.errors.InvalidArgument {
                message: `Time microseconds ${value} out of u64 range`,
            };
        }
        Time { micros: value }
    }

    function as_micros(self) -> bigint {
        self.micros
    }

    function checked_add(self, duration: baml.time.Duration) -> Time? {
        let duration_micros = duration.to_microseconds();
        if (duration_micros < 0n || duration_micros > root._U64_MAX) {
            return null;
        }
        let sum = self.micros + duration_micros;
        if (sum > root._U64_MAX) {
            return null;
        }
        Time { micros: sum }
    }

    function duration_since(self, earlier: Time) -> baml.time.Duration throws TimeOrderError {
        if (self.micros >= earlier.micros) {
            baml.time.Duration.from_microseconds(self.micros - earlier.micros)
        } else {
            throw TimeOrderError {
                duration: baml.time.Duration.from_microseconds(earlier.micros - self.micros),
            };
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.micros == other.micros
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.micros.hash(state)
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.micros.cmp(other.micros)
        }
    }

    implements baml.ops.Add<baml.time.Duration> {
        type Output = Time;

        function add(self, rhs: baml.time.Duration) -> Time {
            let duration_micros = rhs.to_microseconds() & root._U64_MAX;
            Time {
                micros: (self.micros + duration_micros) & root._U64_MAX,
            }
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.micros.to_string()
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            root._u64_to_json(self.micros)
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            Time {
                micros: root._json_expect_u64(j),
            }
        }
    }
}

/// Raised when parsing a string that is not 16 lowercase hexadecimal digits.
class InvalidActionKey {
    input: string,

    implements baml.ToString {
        function to_string(self) -> string {
            "an action key is 16 hex digits"
        }
    }
}

/// Identifies an action template by a 64-bit hash, written as 16
/// lowercase hex digits (JSON numbers cannot hold 64 bits).
class ActionKey {
    value: bigint,

    function new(value: int | bigint) -> ActionKey throws baml.errors.InvalidArgument {
        let v = root._int_to_bigint(value);
        if (v < 0n || v > root._U64_MAX) {
            throw baml.errors.InvalidArgument {
                message: `ActionKey value ${v} out of u64 range`,
            };
        }
        ActionKey { value: v }
    }

    function parse(digits: string) -> ActionKey throws InvalidActionKey {
        if (digits.length() != 16 || digits.byte_length() != 16) {
            throw InvalidActionKey { input: digits };
        }
        let acc = 0n;
        let i = 0;
        while (i < 16) {
            let cp = digits.code_point_at(i) ?? throw InvalidActionKey { input: digits };
            let nibble = if (cp >= 48 && cp <= 57) {
                cp - 48
            } else if (cp >= 97 && cp <= 102) {
                cp - 97 + 10
            } else {
                throw InvalidActionKey { input: digits };
            };
            acc = (acc << 4n) | (nibble + 0n);
            i += 1;
        }
        ActionKey { value: acc }
    }

    function as_u64(self) -> bigint {
        self.value
    }

    implements baml.ToString {
        function to_string(self) -> string {
            let parts: string[] = [];
            let shift = 60n;
            while (shift >= 0n) {
                let nibble = ((self.value >> shift) & 15n).to_int() catch (e) {
                    baml.errors.InvalidArgument => 0,
                };
                parts.push(root._HEX_DIGITS[nibble]);
                shift = shift - 4n;
            }
            parts.join("")
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.value == other.value
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.value.hash(state)
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.value.cmp(other.value)
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            self.to_string()
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let digits = match (j) {
                let s: string => s,
                _ => throw root._decode_error("expected 16 hex digits"),
            };
            ActionKey.parse(digits) catch (e) {
                InvalidActionKey => throw root._decode_error(e.to_string()),
            }
        }
    }
}

class TraceEntry<A, S> {
    timestamp: Time,
    action: A?,
    state: S,
    snapshots: Snapshot[],
    violations: PropertyViolation[],
}

class Point {
    x: float,
    y: float,
}

class Rect {
    x: float,
    y: float,
    width: float,
    height: float,
}

class Snapshot {
    index: int,
    name: string?,
    value: baml.json.json,
    time: Time,
    /// The cell is kept out of the state key (its `StateKeyBehavior` is
    /// `excluded`). The snapshot is still recorded.
    excluded: bool,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let obj: map<string, baml.json.json> = {
                "index": self.index,
                "name": self.name,
                "value": self.value,
                "time": baml.json.from(self.time),
            };
            if (self.excluded) {
                obj.set("excluded", true);
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(j);
            let index = baml.json.to<int>(root._json_require_field(obj, "index"));
            if (index < 0) {
                throw root._decode_error(`negative snapshot index ${index}`, path = ".index");
            }
            let name = if (obj.has("name")) {
                baml.json.to<string?>(obj["name"])
            } else {
                null
            };
            let value = root._json_require_field(obj, "value");
            let time = baml.json.to<Time>(root._json_require_field(obj, "time"));
            let excluded = if (obj.has("excluded")) {
                baml.json.to<bool>(obj["excluded"])
            } else {
                false
            };
            Snapshot {
                index: index,
                name: name,
                value: value,
                time: time,
                excluded: excluded,
            }
        }
    }
}

class PropertyViolation {
    name: string,
    violation: Violation,
}

class ViolationFalse {
    time: Time,
    condition: string,
    snapshots: Snapshot[],

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "False": {
                    "time": baml.json.from(self.time),
                    "condition": self.condition,
                    "snapshots": baml.json.from(self.snapshots),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "False"));
            ViolationFalse {
                time: baml.json.to<Time>(root._json_require_field(obj, "time")),
                condition: baml.json.to<string>(root._json_require_field(obj, "condition")),
                snapshots: baml.json.to<Snapshot[]>(root._json_require_field(obj, "snapshots")),
            }
        }
    }
}

class ViolationEventually {
    subformula: Formula,
    reason: EventuallyViolation,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Eventually": {
                    "subformula": baml.json.from(self.subformula),
                    "reason": baml.json.from(self.reason),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Eventually"));
            ViolationEventually {
                subformula: baml.json.to<Formula>(root._json_require_field(obj, "subformula")),
                reason: baml.json.to<EventuallyViolation>(root._json_require_field(obj, "reason")),
            }
        }
    }
}

class ViolationAlways {
    violation: Violation,
    subformula: Formula,
    start: Time,
    end: Time?,
    time: Time,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Always": {
                    "violation": baml.json.from(self.violation),
                    "subformula": baml.json.from(self.subformula),
                    "start": baml.json.from(self.start),
                    "end": baml.json.from(self.end),
                    "time": baml.json.from(self.time),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Always"));
            let end_val = if (obj.has("end")) {
                baml.json.to<Time?>(obj["end"])
            } else {
                null
            };
            ViolationAlways {
                violation: baml.json.to<Violation>(root._json_require_field(obj, "violation")),
                subformula: baml.json.to<Formula>(root._json_require_field(obj, "subformula")),
                start: baml.json.to<Time>(root._json_require_field(obj, "start")),
                end: end_val,
                time: baml.json.to<Time>(root._json_require_field(obj, "time")),
            }
        }
    }
}

class ViolationAnd {
    left: Violation,
    right: Violation,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "And": {
                    "left": baml.json.from(self.left),
                    "right": baml.json.from(self.right),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "And"));
            ViolationAnd {
                left: baml.json.to<Violation>(root._json_require_field(obj, "left")),
                right: baml.json.to<Violation>(root._json_require_field(obj, "right")),
            }
        }
    }
}

class ViolationOr {
    left: Violation,
    right: Violation,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Or": {
                    "left": baml.json.from(self.left),
                    "right": baml.json.from(self.right),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Or"));
            ViolationOr {
                left: baml.json.to<Violation>(root._json_require_field(obj, "left")),
                right: baml.json.to<Violation>(root._json_require_field(obj, "right")),
            }
        }
    }
}

class ViolationImplies {
    left: Formula,
    right: Violation,
    antecedent_snapshots: Snapshot[],

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Implies": {
                    "left": baml.json.from(self.left),
                    "right": baml.json.from(self.right),
                    "antecedent_snapshots": baml.json.from(self.antecedent_snapshots),
                },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Implies"));
            ViolationImplies {
                left: baml.json.to<Formula>(root._json_require_field(obj, "left")),
                right: baml.json.to<Violation>(root._json_require_field(obj, "right")),
                antecedent_snapshots: baml.json.to<Snapshot[]>(
                    root._json_require_field(obj, "antecedent_snapshots"),
                ),
            }
        }
    }
}

type Violation = ViolationFalse
    | ViolationEventually
    | ViolationAlways
    | ViolationAnd
    | ViolationOr
    | ViolationImplies;

class EventuallyTimedOut {
    time: Time,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            { "TimedOut": baml.json.from(self.time) }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            EventuallyTimedOut {
                time: baml.json.to<Time>(root._json_expect_tag(j, "TimedOut")),
            }
        }
    }
}

class EventuallyTestEnded {
    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            "TestEnded"
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            root._json_expect_unit_tag(j, "TestEnded");
            EventuallyTestEnded {}
        }
    }
}

type EventuallyViolation = EventuallyTimedOut | EventuallyTestEnded;

class FormulaPure {
    value: bool,
    pretty: string,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            { "Pure": { "value": self.value, "pretty": self.pretty } }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Pure"));
            FormulaPure {
                value: baml.json.to<bool>(root._json_require_field(obj, "value")),
                pretty: baml.json.to<string>(root._json_require_field(obj, "pretty")),
            }
        }
    }
}

class FormulaThunk {
    function_name: string,
    negated: bool,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            {
                "Thunk": { "function": self.function_name, "negated": self.negated },
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = root._json_expect_object(root._json_expect_tag(j, "Thunk"));
            FormulaThunk {
                function_name: baml.json.to<string>(root._json_require_field(obj, "function")),
                negated: baml.json.to<bool>(root._json_require_field(obj, "negated")),
            }
        }
    }
}

class FormulaAnd {
    left: Formula,
    right: Formula,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "And": [baml.json.from(self.left), baml.json.from(self.right)],
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let (let l, let r) = root._json_expect_pair(root._json_expect_tag(j, "And"));
            FormulaAnd {
                left: baml.json.to<Formula>(l),
                right: baml.json.to<Formula>(r),
            }
        }
    }
}

class FormulaOr {
    left: Formula,
    right: Formula,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Or": [baml.json.from(self.left), baml.json.from(self.right)],
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let (let l, let r) = root._json_expect_pair(root._json_expect_tag(j, "Or"));
            FormulaOr {
                left: baml.json.to<Formula>(l),
                right: baml.json.to<Formula>(r),
            }
        }
    }
}

class FormulaImplies {
    left: Formula,
    right: Formula,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Implies": [baml.json.from(self.left), baml.json.from(self.right)],
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let (let l, let r) = root._json_expect_pair(root._json_expect_tag(j, "Implies"));
            FormulaImplies {
                left: baml.json.to<Formula>(l),
                right: baml.json.to<Formula>(r),
            }
        }
    }
}

class FormulaNext {
    formula: Formula,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            { "Next": baml.json.from(self.formula) }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            FormulaNext {
                formula: baml.json.to<Formula>(root._json_expect_tag(j, "Next")),
            }
        }
    }
}

class FormulaAlways {
    formula: Formula,
    bound: baml.time.Duration?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Always": [
                    baml.json.from(self.formula),
                    root._optional_duration_to_json(self.bound),
                ],
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let (let f, let b) = root._json_expect_pair(root._json_expect_tag(j, "Always"));
            FormulaAlways {
                formula: baml.json.to<Formula>(f),
                bound: root._optional_duration_from_json(b),
            }
        }
    }
}

class FormulaEventually {
    formula: Formula,
    bound: baml.time.Duration?,

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            {
                "Eventually": [
                    baml.json.from(self.formula),
                    root._optional_duration_to_json(self.bound),
                ],
            }
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let (let f, let b) = root._json_expect_pair(root._json_expect_tag(j, "Eventually"));
            FormulaEventually {
                formula: baml.json.to<Formula>(f),
                bound: root._optional_duration_from_json(b),
            }
        }
    }
}

type Formula = FormulaPure
    | FormulaThunk
    | FormulaAnd
    | FormulaOr
    | FormulaImplies
    | FormulaNext
    | FormulaAlways
    | FormulaEventually;
