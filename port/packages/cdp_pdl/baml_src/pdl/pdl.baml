/// Error raised while parsing or resolving a Chrome DevTools Protocol PDL file.
class PdlError {
    line: int?,
    message: string,

    function new(message: string, line: int? = null) -> Self {
        PdlError {
            line: line,
            message: message,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            if let line_num: int = self.line {
                `line ${line_num}: ${self.message}`
            } else {
                self.message
            }
        }
    }
}

/// Shared metadata interface implemented by PDL `Command`, `Event`, `Param`,
/// `TypeDef`, and `DomainDatatype`.
interface DataType {
    function is_circular_dep(self) -> bool throws never;
    function is_experimental(self) -> bool throws never;
    function description(self) -> string? throws never;
    function name(self) -> string throws never;
    function is_deprecated(self) -> bool throws never;
}

/// Protocol version (`major.minor`).
class Version {
    major: int,
    minor: int,

    function default() -> Self {
        Version { major: 0, minor: 0 }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `${self.major}.${self.minor}`
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            {
                "major": serialize_usize(self.major),
                "minor": serialize_usize(self.minor),
            }
        }
    }
}

/// An enum variant inside a PDL enum type or inline parameter enum.
class Variant {
    description: string?,
    name: string,

    function new(name: string) -> Self {
        Variant {
            description: null,
            name: name,
        }
    }

    function from_datatype(dt: DataType) -> Self {
        Variant {
            description: dt.description(),
            name: dt.name(),
        }
    }
}

// ---------------------------------------------------------------------------
// PDL Type union (mirrors Rust `pub enum Type<'a>`)
// ---------------------------------------------------------------------------

class TypeInteger {}

class TypeNumber {}

class TypeBoolean {}

class TypeString {}

class TypeObject {}

class TypeAny {}

class TypeBinary {}

class TypeEnum {
    variants: Variant[],
}

class TypeArrayOf {
    inner: Type,
}

class TypeRef {
    name: string,
}

/// A PDL type expression (`integer`, `number`, `boolean`, `string`, `object`,
/// `any`, `binary`, inline `enum`, `array of T`, or a type reference).
type Type = TypeInteger
    | TypeNumber
    | TypeBoolean
    | TypeString
    | TypeObject
    | TypeAny
    | TypeBinary
    | TypeEnum
    | TypeArrayOf
    | TypeRef;

/// Construct a PDL `Type` from its raw PDL token and whether it was prefixed with `array of`.
function type_from_pdl(ty: string, is_array: bool) -> Type {
    if (is_array) {
        return TypeArrayOf {
            inner: type_from_pdl(ty, false),
        };
    }
    match (ty) {
        "enum" => TypeEnum { variants: [] },
        "integer" => TypeInteger {},
        "number" => TypeNumber {},
        "boolean" => TypeBoolean {},
        "string" => TypeString {},
        "object" => TypeObject {},
        "any" => TypeAny {},
        "binary" => TypeBinary {},
        _ => TypeRef { name: ty },
    }
}

function type_is_enum(ty: Type) -> bool {
    ty is TypeEnum
}

function type_is_string(ty: Type) -> bool {
    ty is TypeString
}

function type_is_integer(ty: Type) -> bool {
    ty is TypeInteger
}

// ---------------------------------------------------------------------------
// PDL Item union (mirrors Rust `pub enum Item<'a>`)
// ---------------------------------------------------------------------------

class ItemEnum {
    variants: Variant[],
}

class ItemProperties {
    properties: Param[],
}

/// The body of a PDL `type` definition: either enum variants or object properties.
type Item = ItemEnum | ItemProperties;

// ---------------------------------------------------------------------------
// PDL Redirect, Param, TypeDef, Command, Event, Domain, Protocol
// ---------------------------------------------------------------------------

/// A command redirect to another domain.
class Redirect {
    description: string?,
    domain: string,
    name: string?,
}

/// A parameter, return value, or object property in a PDL specification.
class Param {
    description: string?,
    experimental: bool,
    deprecated: bool,
    optional: bool,
    ty: Type,
    name: string,
    raw_name: string,
    is_circular_dep: bool,

    implements DataType {
        function is_circular_dep(self) -> bool {
            self.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.experimental
        }

        function description(self) -> string? {
            self.description
        }

        function name(self) -> string {
            self.name
        }

        function is_deprecated(self) -> bool {
            self.deprecated
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            param_to_json(self)
        }
    }
}

/// A PDL `type` definition inside a domain.
class TypeDef {
    description: string?,
    experimental: bool,
    deprecated: bool,
    name: string,
    extends_type: Type,
    item: Item?,
    raw_name: string,
    is_circular_dep: bool,

    function is_enum(self) -> bool {
        let item = self.item;
        item is ItemEnum
    }

    implements DataType {
        function is_circular_dep(self) -> bool {
            self.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.experimental
        }

        function description(self) -> string? {
            self.description
        }

        function name(self) -> string {
            self.name
        }

        function is_deprecated(self) -> bool {
            self.deprecated
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            typedef_to_json(self)
        }
    }
}

/// A PDL `command` definition inside a domain.
class Command {
    description: string?,
    experimental: bool,
    deprecated: bool,
    name: string,
    redirect: Redirect?,
    parameters: Param[],
    returns: Param[],
    raw_name: string,
    is_circular_dep: bool,

    implements DataType {
        function is_circular_dep(self) -> bool {
            self.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.experimental
        }

        function description(self) -> string? {
            self.description
        }

        function name(self) -> string {
            self.name
        }

        function is_deprecated(self) -> bool {
            self.deprecated
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            command_to_json(self)
        }
    }
}

/// A PDL `event` definition inside a domain.
class Event {
    description: string?,
    experimental: bool,
    deprecated: bool,
    name: string,
    parameters: Param[],
    raw_name: string,
    is_circular_dep: bool,

    implements DataType {
        function is_circular_dep(self) -> bool {
            self.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.experimental
        }

        function description(self) -> string? {
            self.description
        }

        function name(self) -> string {
            self.name
        }

        function is_deprecated(self) -> bool {
            self.deprecated
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            event_to_json(self)
        }
    }
}

/// A PDL `domain` block containing types, commands, and events.
class Domain {
    description: string?,
    experimental: bool,
    deprecated: bool,
    name: string,
    dependencies: string[],
    types: TypeDef[],
    commands: Command[],
    events: Event[],

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            domain_to_json(self)
        }
    }
}

/// Top-level parsed Chrome DevTools Protocol specification.
class Protocol {
    description: string?,
    version: Version,
    domains: Domain[],

    function default() -> Self {
        Protocol {
            description: null,
            version: Version.default(),
            domains: [],
        }
    }

    /// Serialize the `Protocol` data structure as a compact JSON string.
    function to_json_string(self) -> string throws baml.json.SerializationError {
        baml.json.stringify(protocol_to_json(self))
    }

    /// Serialize the `Protocol` data structure as a pretty-printed JSON string.
    function to_json_pretty(self) -> string throws baml.json.SerializationError {
        baml.json.stringify(protocol_to_json(self), indent = 2)
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json {
            protocol_to_json(self)
        }
    }
}
