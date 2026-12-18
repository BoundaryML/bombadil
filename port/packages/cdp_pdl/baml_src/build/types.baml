/// Wrapper for a `TypeDef` inside a `DomainDatatype` union.
class DomainDatatypeType {
    inner: root.pdl.TypeDef,

    implements root.pdl.DataType {
        function is_circular_dep(self) -> bool {
            self.inner.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.inner.experimental
        }

        function description(self) -> string? {
            self.inner.description
        }

        function name(self) -> string {
            self.inner.name
        }

        function is_deprecated(self) -> bool {
            self.inner.deprecated
        }
    }
}

/// Wrapper for a `Command` inside a `DomainDatatype` union.
class DomainDatatypeCommand {
    inner: root.pdl.Command,

    implements root.pdl.DataType {
        function is_circular_dep(self) -> bool {
            self.inner.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.inner.experimental
        }

        function description(self) -> string? {
            self.inner.description
        }

        function name(self) -> string {
            self.inner.name
        }

        function is_deprecated(self) -> bool {
            self.inner.deprecated
        }
    }
}

/// Wrapper for an `Event` inside a `DomainDatatype` union.
class DomainDatatypeEvent {
    inner: root.pdl.Event,

    implements root.pdl.DataType {
        function is_circular_dep(self) -> bool {
            self.inner.is_circular_dep
        }

        function is_experimental(self) -> bool {
            self.inner.experimental
        }

        function description(self) -> string? {
            self.inner.description
        }

        function name(self) -> string {
            self.inner.name
        }

        function is_deprecated(self) -> bool {
            self.inner.deprecated
        }
    }
}

/// A domain item: either a `TypeDef`, a `Command`, or an `Event`.
type DomainDatatype = DomainDatatypeType | DomainDatatypeCommand | DomainDatatypeEvent;

/// Return all datatypes in a domain in canonical order: types, commands, events.
function domain_datatypes(domain: root.pdl.Domain) -> DomainDatatype[] {
    let items: DomainDatatype[] = [];
    for (let ty in domain.types) {
        items.push(DomainDatatypeType { inner: ty });
    }
    for (let cmd in domain.commands) {
        items.push(DomainDatatypeCommand { inner: cmd });
    }
    for (let ev in domain.events) {
        items.push(DomainDatatypeEvent { inner: ev });
    }
    items
}

function datatype_is_type(dt: DomainDatatype) -> bool {
    dt is DomainDatatypeType
}

function datatype_is_command(dt: DomainDatatype) -> bool {
    dt is DomainDatatypeCommand
}

function datatype_is_event(dt: DomainDatatype) -> bool {
    dt is DomainDatatypeEvent
}

function datatype_name(dt: DomainDatatype) -> string {
    match (dt) {
        let t: DomainDatatypeType => t.inner.name,
        let c: DomainDatatypeCommand => c.inner.name,
        let e: DomainDatatypeEvent => e.inner.name,
    }
}

function datatype_description(dt: DomainDatatype) -> string? {
    match (dt) {
        let t: DomainDatatypeType => t.inner.description,
        let c: DomainDatatypeCommand => c.inner.description,
        let e: DomainDatatypeEvent => e.inner.description,
    }
}

function datatype_is_deprecated(dt: DomainDatatype) -> bool {
    match (dt) {
        let t: DomainDatatypeType => t.inner.deprecated,
        let c: DomainDatatypeCommand => c.inner.deprecated,
        let e: DomainDatatypeEvent => e.inner.deprecated,
    }
}

function datatype_is_experimental(dt: DomainDatatype) -> bool {
    match (dt) {
        let t: DomainDatatypeType => t.inner.experimental,
        let c: DomainDatatypeCommand => c.inner.experimental,
        let e: DomainDatatypeEvent => e.inner.experimental,
    }
}

function datatype_is_circular_dep(dt: DomainDatatype) -> bool {
    match (dt) {
        let t: DomainDatatypeType => t.inner.is_circular_dep,
        let c: DomainDatatypeCommand => c.inner.is_circular_dep,
        let e: DomainDatatypeEvent => e.inner.is_circular_dep,
    }
}

function datatype_raw_name(dt: DomainDatatype) -> string {
    match (dt) {
        let t: DomainDatatypeType => t.inner.raw_name,
        let c: DomainDatatypeCommand => c.inner.raw_name,
        let e: DomainDatatypeEvent => e.inner.raw_name,
    }
}

/// Generate the `#[doc = "..."]` attribute with Chrome DevTools Protocol doc link.
function datatype_description_tokens(dt: DomainDatatype, domain_name: string) -> string {
    let base_url = "https://chromedevtools.github.io/devtools-protocol/tot/";
    let url = match (dt) {
        let t: DomainDatatypeType => `${base_url}${domain_name}/#type-${t.inner.name}`,
        let c: DomainDatatypeCommand => `${base_url}${domain_name}/#method-${c.inner.name}`,
        let e: DomainDatatypeEvent => `${base_url}${domain_name}/#event-${e.inner.name}`,
    };
    let desc = datatype_description(dt);
    if let d: string = desc {
        let full = `${d}\n[${datatype_name(dt)}](${url})`;
        `#[doc = ${quote_string_literal(full)}]\n`
    } else {
        ""
    }
}

/// Generate the Rust identifier name for a domain datatype:
/// - `TypeDef` -> `UpperCamelCase`
/// - `Command` -> `<UpperCamelCase>Params`
/// - `Event` -> `Event<UpperCamelCase>`
function datatype_ident_name(dt: DomainDatatype) -> string {
    match (dt) {
        let t: DomainDatatypeType => to_upper_camel_case(t.inner.name),
        let c: DomainDatatypeCommand => `${to_upper_camel_case(c.inner.name)}Params`,
        let e: DomainDatatypeEvent => `Event${to_upper_camel_case(e.inner.name)}`,
    }
}

function datatype_params(dt: DomainDatatype) -> root.pdl.Param[] {
    match (dt) {
        let t: DomainDatatypeType => {
            let item = t.inner.item;
            match (item) {
                let props: root.pdl.ItemProperties => props.properties,
                _ => [],
            }
        },
        let c: DomainDatatypeCommand => c.inner.parameters,
        let e: DomainDatatypeEvent => e.inner.parameters,
    }
}

function datatype_as_enum(dt: DomainDatatype) -> root.pdl.Variant[]? {
    match (dt) {
        let t: DomainDatatypeType => {
            let item = t.inner.item;
            match (item) {
                let e: root.pdl.ItemEnum => e.variants,
                _ => null,
            }
        },
        _ => null,
    }
}

/// Rust field type metadata (handles `Box<T>` for recursive types and `Vec<T>` for arrays).
class FieldType {
    needs_box: bool,
    is_vec: bool,
    ty: string,

    function new(ty: string) -> Self {
        FieldType {
            needs_box: false,
            is_vec: false,
            ty: ty,
        }
    }

    function new_box(ty: string) -> Self {
        FieldType {
            needs_box: true,
            is_vec: false,
            ty: ty,
        }
    }

    function new_vec(ty: string) -> Self {
        FieldType {
            needs_box: false,
            is_vec: true,
            ty: ty,
        }
    }

    function param_type_def(self) -> string {
        if (self.is_vec) {
            `Vec<${self.ty}>`
        } else {
            `impl Into<${self.ty}>`
        }
    }

    function builder_type(self) -> string {
        if (self.is_vec) {
            `Vec<${self.ty}>`
        } else {
            self.ty
        }
    }

    function to_rust_type(self) -> string {
        if (self.needs_box) {
            `Box<${self.ty}>`
        } else if (self.is_vec) {
            `Vec<${self.ty}>`
        } else {
            self.ty
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.to_rust_type()
        }
    }
}

/// Rust struct field definition and serde attribute metadata.
class FieldDefinition {
    name: string,
    name_ident: string,
    ty: FieldType,
    optional: bool,
    deprecated: bool,
    is_enum: bool,
    serde_skip: bool,

    /// Generate doc, deprecation, serde attributes, and `pub field: Type`.
    function generate_meta(self, serde_support: SerdeSupport, param: root.pdl.Param) -> string {
        let lines: string[] = [];
        if let d: string = param.description {
            lines.push(`#[doc = ${quote_string_literal(d)}]`);
        }
        if (self.deprecated) {
            lines.push("#[deprecated]");
        }
        if (self.serde_skip) {
            lines.push("#[serde(skip)]");
        } else {
            lines.push(`#[serde(rename = ${quote_string_literal(self.name)})]`);
            if (self.optional) {
                let opt_attr = serde_opt_field_attr(serde_support);
                if (opt_attr) {
                    lines.push(opt_attr);
                }
            } else if (param.ty is root.pdl.TypeArrayOf) {
                let vec_attr = serde_vec_field_attr(serde_support);
                if (vec_attr) {
                    lines.push(vec_attr);
                }
            }
            if (self.is_enum) {
                lines.push(serde_enum_de_with(self.optional));
            }
        }
        lines.push(self.field_definition());
        lines.join("\n")
    }

    function field_definition(self) -> string {
        let ty_str = self.ty.to_rust_type();
        if (self.optional) {
            `pub ${self.name_ident}: Option<${ty_str}>`
        } else {
            `pub ${self.name_ident}: ${ty_str}`
        }
    }
}
