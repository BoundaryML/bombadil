// ---------------------------------------------------------------------------
// SerdeSupport (mirrors Rust `pub enum SerdeSupport`)
// ---------------------------------------------------------------------------

class SerdeNone {}

class SerdeDefault {}

class SerdeFeature {
    feature: string,
}

type SerdeSupport = SerdeNone | SerdeDefault | SerdeFeature;

function serde_with_feature(feature: string) -> SerdeSupport {
    SerdeFeature { feature: feature }
}

function serde_import_deserialize(s: SerdeSupport) -> string {
    match (s) {
        SerdeNone => "",
        SerdeDefault => "use serde::Deserialize;\n",
        let f: SerdeFeature => `#[cfg(feature = ${root.build.quote_string_literal(f.feature)})]\nuse serde::Deserialize;\n`,
    }
}

function serde_imports(s: SerdeSupport) -> string {
    match (s) {
        SerdeNone => "",
        SerdeDefault => "use serde::{Serialize, Deserialize};\n",
        let f: SerdeFeature => `#[cfg(feature = ${root.build.quote_string_literal(f.feature)})]\nuse serde::{Serialize, Deserialize};\n`,
    }
}

function serde_derives(s: SerdeSupport) -> string {
    match (s) {
        SerdeNone => "",
        SerdeDefault => "#[derive(Serialize, Deserialize)]\n",
        let f: SerdeFeature => `#[cfg_attr(feature = ${root.build.quote_string_literal(f.feature)}, derive(Serialize, Deserialize))]\n`,
    }
}

function serde_opt_field_attr(s: SerdeSupport) -> string {
    match (s) {
        SerdeNone => "",
        SerdeDefault => `#[serde(skip_serializing_if = "Option::is_none")]`,
        let f: SerdeFeature => `#[cfg_attr(feature = ${root.build.quote_string_literal(f.feature)}, serde(skip_serializing_if = "Option::is_none"))]`,
    }
}

function serde_vec_field_attr(s: SerdeSupport) -> string {
    match (s) {
        SerdeNone => "",
        SerdeDefault => `#[serde(skip_serializing_if = "Vec::is_empty")]`,
        let f: SerdeFeature => `#[cfg_attr(feature = ${root.build.quote_string_literal(f.feature)}, serde(skip_serializing_if = "Vec::is_empty"))]`,
    }
}

function serde_enum_de_with(is_option: bool) -> string {
    if (is_option) {
        `#[serde(default)]\n#[serde(deserialize_with = "super::super::de::deserialize_from_str_optional")]`
    } else {
        `#[serde(deserialize_with = "super::super::de::deserialize_from_str")]`
    }
}

function serde_rename(s: SerdeSupport, rename: string) -> string {
    let q = root.build.quote_string_literal(rename);
    match (s) {
        SerdeNone => "",
        SerdeDefault => `#[serde(rename = ${q})]`,
        let f: SerdeFeature => `#[cfg_attr(feature = ${root.build.quote_string_literal(f.feature)}, serde(rename = ${q}))]`,
    }
}

function serde_variant(s: SerdeSupport, variant: root.pdl.Variant) -> string {
    let v = generate_enum_field_name(variant.name);
    let rename = serde_rename(s, variant.name);
    let parts: string[] = [];
    if let d: string = variant.description {
        parts.push(`#[doc = ${root.build.quote_string_literal(d)}]`);
    }
    if (rename) {
        parts.push(rename);
    }
    parts.push(v);
    parts.join("\n")
}

// ---------------------------------------------------------------------------
// Identifier helpers & transitive domain closure
// ---------------------------------------------------------------------------

/// Escapes reserved Rust keywords (ports `cdp_pdl::build::generator::generate_field_name`).
function generate_field_name(name: string) -> string {
    let sn = root.build.to_snake_case(name);
    match (sn) {
        "type" => "r#type",
        "mod" => "r#mod",
        "override" => "r#override",
        _ => sn,
    }
}

/// Converts a PDL enum variant name into a Rust `UpperCamelCase` identifier.
function generate_enum_field_name(name: string) -> string {
    if (name == "Self") {
        "KSelf"
    } else {
        root.build.to_upper_camel_case(name)
    }
}

/// Creates the name for an inline enum defined inside a type/command/event (`ParentType`).
function subenum_name(parent: string, inner: string) -> string {
    `${root.build.to_upper_camel_case(parent)}${generate_enum_field_name(inner)}`
}

function _collect_type_refs(ty: root.pdl.Type, out: string[]) -> void {
    match (ty) {
        let r: root.pdl.TypeRef => {
            if let dot: int = r.name.index_of(".") {
                out.push(r.name.slice(0, dot));
            }
        },
        let a: root.pdl.TypeArrayOf => {
            _collect_type_refs(a.inner, out);
        },
        _ => {},
    }
}

function _collect_domain_refs(domain: root.pdl.Domain, out: string[]) -> void {
    for (let ty in domain.types) {
        _collect_type_refs(ty.extends_type, out);
        let item = ty.item;
        if let props: root.pdl.ItemProperties = item {
            for (let p in props.properties) {
                _collect_type_refs(p.ty, out);
            }
        }
    }
    for (let cmd in domain.commands) {
        for (let p in cmd.parameters) {
            _collect_type_refs(p.ty, out);
        }
        for (let p in cmd.returns) {
            _collect_type_refs(p.ty, out);
        }
    }
    for (let ev in domain.events) {
        for (let p in ev.parameters) {
            _collect_type_refs(p.ty, out);
        }
    }
}

/// Computes the transitive closure of domains required to satisfy `seed`:
/// follows `depends on` declarations and any cross-domain `Ref` types until fixed point.
function transitive_domain_closure(
    protocols: root.pdl.Protocol[],
    seed: map<string, bool>,
) -> map<string, bool> {
    let by_name: map<string, root.pdl.Domain> = {};
    for (let p in protocols) {
        for (let d in p.domains) {
            by_name.set(d.name, d);
        }
    }

    let result: map<string, bool> = {};
    let queue: string[] = [];
    for (let entry in seed) {
        result.set(entry.0, true);
        queue.push(entry.0);
    }

    while let name: string = queue.pop() {
        let domain = by_name.get(name);
        if (domain == null) {
            continue;
        }
        let refs: string[] = [...domain.dependencies];
        _collect_domain_refs(domain, refs);
        for (let dep in refs) {
            if (!result.has(dep)) {
                result.set(dep, true);
                queue.push(dep);
            }
        }
    }
    result
}

function _file_stem(path: string) -> string throws root.pdl.PdlError {
    let normalized = path.replace_all("\\", "/");
    let parts = normalized.split("/");
    let filename = parts.at(-1) ?? "";
    if (!filename) {
        throw root.pdl.PdlError.new(`Failed to read file name for ${path}`);
    }
    if let dot: int = filename.last_index_of(".") {
        if (dot > 0) {
            return filename.slice(0, dot);
        }
    }
    filename
}

// ---------------------------------------------------------------------------
// TypeSize & Rust enum helper functions
// ---------------------------------------------------------------------------

class _SizeKnown {
    bytes: int,
}

class _SizeRef {
    target: string,
}

type _TypeSize = _SizeKnown | _SizeRef;

function _generate_enum_str_fns(name: string, vars: string[], str_vals: string[][]) -> string {
    let from_str_arms: string[] = [];
    let as_str_arms: string[] = [];
    let i = 0;
    while (i < vars.length()) {
        let v = vars[i];
        let strs = str_vals[i];
        let pats = strs
            .map((s) -> { root.build.quote_string_literal(s) })
            .join(" | ");
        from_str_arms.push(`${pats} => Ok(${name}::${v}),`);
        let first = strs.at(0) ?? "";
        as_str_arms.push(`${name}::${v} => ${root.build.quote_string_literal(first)}`);
        i += 1;
    }

    `
        impl AsRef<str> for ${name} {
            fn as_ref(&self) -> &str {
                match self {
                    ${as_str_arms.join(",\n            ")}
                }
            }
        }

        impl ::std::str::FromStr for ${name} {
            type Err = String;
            fn from_str(s: &str) -> Result<Self, Self::Err> {
                match s {
                    ${from_str_arms.join("\n            ")}
                    _ => Err(s.to_string())
                }
            }
        }
    `
}

// ---------------------------------------------------------------------------
// Generator (mirrors Rust `cdp_pdl::build::generator::Generator`)
// ---------------------------------------------------------------------------

/// Generates Rust code for the Chrome DevTools Protocol from `.pdl` specifications.
class Generator {
    serde_support: SerdeSupport,
    with_experimental: bool,
    with_deprecated: bool,
    allowed_deprecated_types: map<string, bool>,
    allowed_domains: map<string, bool>?,
    out_dir_path: string?,
    protocol_mods: string[],
    domains: map<string, int>,
    target_mod_name: string?,
    type_size: map<string, int>,
    ref_sizes: (string, string)[],
    enums: map<string, bool>,

    function default() -> Self {
        Generator {
            serde_support: SerdeDefault {},
            with_experimental: true,
            with_deprecated: false,
            allowed_deprecated_types: {},
            allowed_domains: null,
            out_dir_path: null,
            protocol_mods: [],
            domains: {},
            target_mod_name: null,
            type_size: {},
            ref_sizes: [],
            enums: {},
        }
    }

    function out_dir(self, path: string) -> Self {
        self.out_dir_path = path;
        self
    }

    function serde(self, s: SerdeSupport) -> Self {
        self.serde_support = s;
        self
    }

    function experimental(self, experimental: bool) -> Self {
        self.with_experimental = experimental;
        self
    }

    function deprecated(self, deprecated: bool) -> Self {
        self.with_deprecated = deprecated;
        self
    }

    function allowed_deprecated_type(self, type_name: string) -> Self {
        self.allowed_deprecated_types.set(type_name, true);
        self
    }

    function only_domains(self, names: string[]) -> Self {
        let allowed: map<string, bool> = {};
        for (let n in names) {
            allowed.set(n, true);
        }
        self.allowed_domains = allowed;
        self
    }

    function target_mod(self, mod_name: string) -> Self {
        self.target_mod_name = mod_name;
        self
    }

    function _load_protocols(self, pdls: string[]) -> root.pdl.Protocol[]
        throws root.pdl.PdlError | baml.errors.Io
    {
        let protocols: root.pdl.Protocol[] = [];
        for (let path in pdls) {
            let mod_name = _file_stem(path);
            self.protocol_mods.push(mod_name);
            let input = baml.fs.read(path) catch (e) {
                baml.errors.ParseError =>
                    throw root.pdl.PdlError.new(`read file failed: ${path}: ${e.message}`),
            };
            let resolved = root.pdl.resolver.resolve_pdl(path, input);
            protocols.push(root.pdl.parser.parse_pdl(resolved));
        }

        if let allowed: map<string, bool> = self.allowed_domains {
            let full = transitive_domain_closure(protocols, allowed);
            for (let p in protocols) {
                p.domains = p.domains.filter((d) -> { full.has(d.name) });
            }
        }

        let idx = 0;
        for (let p in protocols) {
            for (let d in p.domains) {
                self.domains.set(d.name, idx);
                for (let t in d.types) {
                    if (t.is_enum()) {
                        self.enums.set(t.raw_name, true);
                    }
                }
            }
            idx += 1;
        }
        protocols
    }

    function _resolve_ref_sizes(self) -> void throws root.pdl.PdlError {
        let refs = self.ref_sizes;
        self.ref_sizes = [];
        let sequential_retries = 0;
        while (refs.length() > 0) {
            let pair = refs.remove_at(0);
            if (pair == null) {
                break;
            }
            let name = pair.0;
            let reff = pair.1;
            if let ref_size: int = self.type_size.get(reff) {
                sequential_retries = 0;
                self.store_size(name, _SizeKnown { bytes: ref_size });
            } else {
                sequential_retries += 1;
                if (sequential_retries > refs.length()) {
                    throw root.pdl.PdlError.new(`No type found for ref ${reff}`);
                }
                refs.push((name, reff));
            }
        }
    }

    /// Compile `.pdl` files and return the generated Rust source code as a string.
    function compile_pdls_to_string(self, pdls: string[]) -> string
        throws root.pdl.PdlError | baml.errors.Io
    {
        let protocols = self._load_protocols(pdls);
        let module_chunks: string[] = [];
        let idx = 0;
        for (let p in protocols) {
            let types = self.generate_types(p.domains);
            let version = `${p.version.major}.${p.version.minor}`;
            let module_name = self.protocol_mods[idx];
            module_chunks.push(
                `#[allow(clippy::wrong_self_convention)]\npub mod ${module_name} {\n    /// The version of this protocol definition\n    pub const VERSION: &str = ${root.build.quote_string_literal(version)};\n${types}\n}\n`,
            );
            idx += 1;
        }

        self._resolve_ref_sizes();
        let events = self.generate_event_enums(protocols);
        let imports = serde_import_deserialize(self.serde_support);

        `
            ${_RUST_PREAMBLE}
            pub mod events {
            ${imports}
            ${events}
            }
            ${module_chunks.join("\n")}
            ${_RUST_DE_MOD}
        `
    }

    /// Compile `.pdl` files into `<out_dir>/<target_mod>.rs`.
    function compile_pdls(self, pdls: string[]) -> void throws root.pdl.PdlError | baml.errors.Io {
        let env_out: string? = baml.env.get("OUT_DIR") catch (e) {
            baml.errors.Io | baml.errors.ParseError => null,
        };
        let target = self.out_dir_path
            ?? env_out
            ?? throw root.pdl.PdlError.new("OUT_DIR environment variable is not set");
        let code = self.compile_pdls_to_string(pdls);
        let mod_name = self.target_mod_name ?? "cdp";
        let output = baml.path.join([target, `${mod_name}.rs`]);
        baml.fs.write(output, code);
    }

    function generate_types(self, domains: root.pdl.Domain[]) -> string throws root.pdl.PdlError {
        let modules: string[] = [];
        let filtered = domains
            .filter((d) -> { self.with_deprecated || !d.deprecated })
            .filter((d) -> { self.with_experimental || !d.experimental });
        for (let domain in filtered) {
            let domain_mod = self.generate_domain(domain);
            let mod_name = root.build.to_snake_case(domain.name);
            let header: string[] = [];
            if let desc: string = domain.description {
                header.push(`#[doc = ${root.build.quote_string_literal(desc)}]`);
            }
            if (domain.deprecated) {
                header.push("#[deprecated]");
            }
            let prefix = if (header) {
                `${header.join("\n")}\n`
            } else {
                ""
            };
            modules.push(`${prefix}pub mod ${mod_name} {\n${domain_mod}\n}`);
        }
        modules.join("\n")
    }

    function generate_domain(self, domain: root.pdl.Domain) -> string throws root.pdl.PdlError {
        let chunks: string[] = [serde_imports(self.serde_support)];
        let items = root.build
            .domain_datatypes(domain)
            .filter((dt) -> {
                self.with_deprecated
                    || !root.build.datatype_is_deprecated(dt)
                    || self.allowed_deprecated_types.has(root.build.datatype_name(dt))
            })
            .filter((dt) -> {
                self.with_experimental || !root.build.datatype_is_experimental(dt)
            });
        for (let dt in items) {
            chunks.push(self.generate_type(domain, dt));
        }
        chunks.join("\n")
    }

    function generate_type(self, domain: root.pdl.Domain, dt: root.build.DomainDatatype) -> string
        throws root.pdl.PdlError
    {
        let body = if let vars: root.pdl.Variant[] = root.build.datatype_as_enum(dt) {
            let ident = root.pdl.Variant {
                description: root.build.datatype_description(dt),
                name: root.build.datatype_name(dt),
            };
            self.generate_enum(ident, vars)
        } else {
            self._generate_struct_type(domain, dt)
        };
        if (root.build.datatype_is_deprecated(dt)) {
            `#[deprecated]\n${body}`
        } else {
            body
        }
    }

    function _generate_struct_type(
        self,
        domain: root.pdl.Domain,
        dt: root.build.DomainDatatype,
    ) -> string throws root.pdl.PdlError {
        let params = root.build
            .datatype_params(dt)
            .filter((p) -> { self.with_deprecated || !p.deprecated })
            .filter((p) -> { self.with_experimental || !p.experimental });
        let name = root.build.datatype_ident_name(dt);
        let identifier = root.build.quote_string_literal(root.build.datatype_raw_name(dt));
        let chunks: string[] = [
            self.generate_struct(domain, dt, name, params),
            `impl ${name} {\n    pub const IDENTIFIER: &'static str = ${identifier};\n}\n`,
        ];

        if (!root.build.datatype_is_type(dt)) {
            chunks.push(
                `impl cdp_types::Method for ${name} {\n    fn identifier(&self) -> cdp_types::MethodId { Self::IDENTIFIER.into() }\n}\nimpl cdp_types::MethodType for ${name} {\n    fn method_id() -> cdp_types::MethodId where Self: Sized { Self::IDENTIFIER.into() }\n}\n`,
            );
        }

        if let cmd_dt: root.build.DomainDatatypeCommand = dt {
            let returns_name = `${root.build.to_upper_camel_case(cmd_dt.inner.name)}Returns`;
            let ret_params = cmd_dt.inner.returns
                .filter((p) -> { self.with_deprecated || !p.deprecated })
                .filter((p) -> { self.with_experimental || !p.experimental });
            chunks.push(self.generate_struct(domain, dt, returns_name, ret_params));
            chunks.push(
                `impl cdp_types::Command for ${name} {\n    type Response = ${returns_name};\n}\n`,
            );
        }
        chunks.join("\n")
    }

    function store_size(self, ty: string, size: _TypeSize) -> void {
        match (size) {
            let k: _SizeKnown => {
                let prev = self.type_size.get(ty) ?? 0;
                self.type_size.set(ty, prev + k.bytes);
            },
            let r: _SizeRef => {
                self.ref_sizes.push((ty, r.target));
            },
        }
    }

    function _apply_struct_fixup(
        self,
        builder: root.build.Builder,
        dt: root.build.DomainDatatype,
    ) -> void {
        if (root.build.datatype_raw_name(dt) == "Runtime.evaluate") {
            let field = root.build.FieldDefinition {
                name: "eval_as_function_fallback",
                name_ident: "eval_as_function_fallback",
                ty: root.build.FieldType.new("bool"),
                optional: true,
                deprecated: false,
                is_enum: false,
                serde_skip: true,
            };
            let meta = `/// This is a manually added field that is not part of the protocol definition, hence ignored during serde operations.\n///\n/// If set to true, this field indicates, that if the command resulted in a response value of type \`function\` this, \`EvaluateParams\` command should be executed as a \`CallFunctionOnParams\` instead.\n#[serde(skip)]\n${field.field_definition()}`;
            builder.fields.push(root.build.BuilderField {
                meta_tokens: meta,
                def: field,
            });
        }
    }

    function generate_struct(
        self,
        domain: root.pdl.Domain,
        dt: root.build.DomainDatatype,
        struct_ident: string,
        params: root.pdl.Param[],
    ) -> string throws root.pdl.PdlError {
        let enum_defs: string[] = [];
        let builder = root.build.Builder.new(struct_ident);
        let dt_name = root.build.datatype_name(dt);

        for (let param in params) {
            if let te: root.pdl.TypeEnum = param.ty {
                let enum_ident = root.pdl.Variant {
                    description: param.description,
                    name: subenum_name(dt_name, param.name),
                };
                if (param.deprecated) {
                    enum_defs.push("#[deprecated]");
                }
                enum_defs.push(self.generate_enum(enum_ident, te.variants));
            }
            let field_name = generate_field_name(param.name);
            let pair = self.generate_field_type(domain, dt_name, param.name, param.ty);
            self.store_size(struct_ident, pair.1);

            let is_enum = match (param.ty) {
                let r: root.pdl.TypeRef =>
                    self.enums.has(r.name) || self.enums.has(`${domain.name}.${r.name}`),
                _ => root.pdl.type_is_enum(param.ty),
            };

            let field = root.build.FieldDefinition {
                name: param.name,
                name_ident: field_name,
                ty: pair.0,
                optional: param.optional,
                deprecated: param.deprecated,
                is_enum: is_enum,
                serde_skip: false,
            };
            let meta = field.generate_meta(self.serde_support, param);
            builder.fields.push(root.build.BuilderField {
                meta_tokens: meta,
                def: field,
            });
        }

        self._apply_struct_fixup(builder, dt);

        let derives = if (!builder.has_mandatory_types()) {
            "#[derive(Debug, Clone, PartialEq, Default)]\n"
        } else {
            "#[derive(Debug, Clone, PartialEq)]\n"
        };
        let header = `${root.build.datatype_description_tokens(dt, domain.name)}${derives}${serde_derives(self.serde_support)}`;

        if (!builder.fields) {
            return self._generate_empty_or_wrapper_struct(domain, dt, struct_ident, header);
        }

        let chunks: string[] = [header, builder.generate_struct_def()];
        if (enum_defs) {
            chunks.push(enum_defs.join("\n"));
        }
        if (root.build.datatype_is_command(dt) || root.build.datatype_is_type(dt)) {
            chunks.push(builder.generate_impl());
        }
        chunks.join("")
    }

    function _generate_empty_or_wrapper_struct(
        self,
        domain: root.pdl.Domain,
        dt: root.build.DomainDatatype,
        struct_ident: string,
        header: string,
    ) -> string throws root.pdl.PdlError {
        if let ty_dt: root.build.DomainDatatypeType = dt {
            let tydef = ty_dt.inner;
            let pair = self.generate_field_type(domain, tydef.name, tydef.name, tydef.extends_type);
            self.store_size(struct_ident, pair.1);
            let wrapped_ty = pair.0.to_rust_type();
            let struct_def = `
                pub struct ${struct_ident}(${wrapped_ty});

                impl ${struct_ident} {
                    pub fn new(val: impl Into<${wrapped_ty}>) -> Self {
                        ${struct_ident}(val.into())
                    }
                    pub fn inner(&self) -> &${wrapped_ty} {
                        &self.0
                    }
                }
            `;
            if (root.pdl.type_is_integer(tydef.extends_type)) {
                return `${header}#[derive(Eq, Copy, Hash)]\n${struct_def}`;
            }
            if (root.pdl.type_is_string(tydef.extends_type)) {
                let borrow = if (struct_ident.ends_with("Id")) {
                    `impl std::borrow::Borrow<str> for ${struct_ident} {\n    fn borrow(&self) -> &str { &self.0 }\n}\n`
                } else {
                    ""
                };
                return `
                    ${header}#[derive(Eq, Hash)]\n${struct_def}
                    impl AsRef<str> for ${struct_ident} {
                        fn as_ref(&self) -> &str { self.0.as_str() }
                    }
                    impl From<${struct_ident}> for String {
                        fn from(el: ${struct_ident}) -> String { el.0 }
                    }
                    impl From<String> for ${struct_ident} {
                        fn from(expr: String) -> Self { ${struct_ident}(expr) }
                    }
                    ${borrow}
                `;
            }
            return `${header}${struct_def}`;
        }
        self.type_size.set(struct_ident, 0);
        `${header}pub struct ${struct_ident} {}\n`
    }

    function generate_enum(self, ident: root.pdl.Variant, variants: root.pdl.Variant[]) -> string {
        let last_seg = ident.name.split(".").at(-1) ?? ident.name;
        let enum_name = root.build.to_upper_camel_case(last_seg);
        self.type_size.set(enum_name, 16);

        let var_defs = variants
            .map((v) -> { serde_variant(self.serde_support, v) })
            .join(",\n    ");
        let desc = if let d: string = ident.description {
            `#[doc = ${root.build.quote_string_literal(d)}]\n`
        } else {
            ""
        };
        let ty_def = `${desc}#[derive(Debug, Clone, PartialEq, Eq, Hash)]\n${serde_derives(self.serde_support)}pub enum ${enum_name} {\n    ${var_defs}\n}\n`;

        let var_idents = variants.map((s) -> { generate_enum_field_name(s.name) });
        let str_values = variants.map((s) -> {
            let vals: string[] = [s.name];
            let lc = s.name.to_lower_case();
            let cc = generate_enum_field_name(s.name);
            if (cc != lc && vals[0] != cc) {
                vals.push(cc);
            }
            if (vals[0] != lc) {
                vals.push(lc);
            }
            vals
        });
        `${ty_def}${_generate_enum_str_fns(enum_name, var_idents, str_values)}`
    }

    function generate_field_type(
        self,
        domain: root.pdl.Domain,
        parent: string,
        param_name: string,
        ty: root.pdl.Type,
    ) -> (root.build.FieldType, _TypeSize) throws root.pdl.PdlError {
        match (ty) {
            root.pdl.TypeInteger => (root.build.FieldType.new("i64"), _SizeKnown { bytes: 8 }),
            root.pdl.TypeNumber => (root.build.FieldType.new("f64"), _SizeKnown { bytes: 8 }),
            root.pdl.TypeBoolean => (root.build.FieldType.new("bool"), _SizeKnown { bytes: 1 }),
            root.pdl.TypeString => (root.build.FieldType.new("String"), _SizeKnown { bytes: 24 }),
            root.pdl.TypeObject | root.pdl.TypeAny => (
                root.build.FieldType.new("serde_json::Value"),
                _SizeKnown { bytes: 32 },
            ),
            root.pdl.TypeBinary => (
                root.build.FieldType.new("cdp_types::Binary"),
                _SizeKnown { bytes: 24 },
            ),
            root.pdl.TypeEnum => (
                root.build.FieldType.new(subenum_name(parent, param_name)),
                _SizeKnown { bytes: 16 },
            ),
            let arr: root.pdl.TypeArrayOf => {
                let inner_ty = match (arr.inner) {
                    let r: root.pdl.TypeRef => self.projected_type(domain, r.name),
                    _ => self
                        .generate_field_type(domain, parent, param_name, arr.inner)
                        .0.to_rust_type(),
                };
                (
                    root.build.FieldType.new_vec(inner_ty),
                    _SizeKnown { bytes: 24 },
                )
            },
            let r: root.pdl.TypeRef => {
                if (r.name == parent) {
                    let ident = root.build.to_upper_camel_case(r.name);
                    (root.build.FieldType.new_box(ident), _SizeKnown { bytes: 8 })
                } else {
                    let last = r.name.split(".").at(-1) ?? r.name;
                    (
                        root.build.FieldType.new(self.projected_type(domain, r.name)),
                        _SizeRef {
                            target: root.build.to_upper_camel_case(last),
                        },
                    )
                }
            },
        }
    }

    function projected_type(self, domain: root.pdl.Domain, name: string) -> string
        throws root.pdl.PdlError
    {
        if let dot: int = name.last_index_of(".") {
            let path = name.slice(0, dot);
            let ty_name = name.slice(dot + 1, name.length());
            let ident = root.build.to_upper_camel_case(ty_name);
            let cur_idx = self.domains.get(domain.name)
                ?? throw root.pdl.PdlError.new(`No current domain found for ${domain.name}`);
            let ref_idx = self.domains.get(path)
                ?? throw root.pdl.PdlError.new(`No referenced domain found for ${path}`);
            let super_ident = root.build.to_snake_case(path);
            if (cur_idx == ref_idx) {
                `super::${super_ident}::${ident}`
            } else {
                let mod_name = self.protocol_mods[ref_idx];
                `super::super::${mod_name}::${super_ident}::${ident}`
            }
        } else {
            root.build.to_upper_camel_case(name)
        }
    }

    function generate_event_enums(self, pdls: root.pdl.Protocol[]) -> string
        throws root.pdl.PdlError
    {
        let events: root.build.EventType[] = [];
        for (let p in pdls) {
            let filtered_domains = p.domains
                .filter((d) -> { self.with_deprecated || !d.deprecated })
                .filter((d) -> { self.with_experimental || !d.experimental });
            for (let domain in filtered_domains) {
                let domain_idx = self.domains.get(domain.name)
                    ?? throw root.pdl.PdlError.new(
                        `No matching domain registered for ${domain.name}`,
                    );
                let protocol_mod = self.protocol_mods[domain_idx];
                let filtered_events = domain.events
                    .filter((ev) -> { self.with_deprecated || !ev.deprecated })
                    .filter((ev) -> { self.with_experimental || !ev.experimental });
                for (let ev in filtered_events) {
                    let ev_name = `Event${root.build.to_upper_camel_case(ev.name)}`;
                    let size = self.type_size.get(ev_name)
                        ?? throw root.pdl.PdlError.new(`No type found for ref ${ev_name}`);
                    events.push(root.build.EventType {
                        protocol_mod: protocol_mod,
                        domain: domain,
                        inner: ev,
                        needs_box: size > 200,
                    });
                }
            }
        }
        root.build.EventBuilder.new(events).build()
    }
}

/// Compile `.pdl` files into Rust protocol definitions using default `Generator` settings.
function compile_pdls(pdls: string[]) -> void throws root.pdl.PdlError | baml.errors.Io {
    Generator.default().compile_pdls(pdls);
}

const _RUST_PREAMBLE: string = `
    /// This file is generated and should not be edited directly.
    pub use events::*;

    pub trait CustomEvent: ::std::any::Any + serde::de::DeserializeOwned + cdp_types::MethodType + Send + Sync {
        fn from_json(event: serde_json::Value) -> serde_json::Result<Self> where Self: Sized + 'static {
            serde_json::from_value(event)
        }
    }

    impl<T: CustomEvent> sealed::SealedEvent for T {
        fn as_any(&self) -> &dyn ::std::any::Any { self }
    }

    pub trait Event: sealed::SealedEvent {}
    impl<T: sealed::SealedEvent> Event for T {}
    impl<T: CustomEvent + Event> sealed::SealedCustomEventConverter for T {}

    pub type EventConversion = Box<dyn Fn(serde_json::Value) -> serde_json::Result<::std::sync::Arc<dyn Event>> + Send + 'static>;

    pub enum EventKind {
        BuiltIn,
        Custom(EventConversion)
    }

    impl EventKind {
        pub fn is_custom(&self) -> bool {
            matches!(self, EventKind::Custom(_))
        }
    }

    impl ::std::fmt::Debug for EventKind {
        fn fmt(&self, f: &mut ::std::fmt::Formatter<'_>) -> ::std::fmt::Result {
            match self {
                EventKind::BuiltIn => f.debug_tuple("BuiltIn").finish(),
                EventKind::Custom(_) => f.debug_tuple("Custom").finish(),
            }
        }
    }

    pub trait IntoEventKind: Event {
        fn event_kind() -> EventKind where Self: Sized + 'static;
    }

    impl<T: sealed::SealedCustomEventConverter> IntoEventKind for T {
        fn event_kind() -> EventKind where Self: Sized + 'static {
            EventKind::Custom(Box::new(Self::event_arc))
        }
    }

    pub(crate) mod sealed {
        pub trait SealedCustomEventConverter: super::CustomEvent + super::Event {
            fn event_arc(event: serde_json::Value) -> serde_json::Result<::std::sync::Arc<dyn super::Event>> where Self: Sized + 'static {
                Ok(::std::sync::Arc::new(Self::from_json(event)?))
            }
        }
        pub trait SealedEvent: ArcAny + cdp_types::MethodType {
            fn as_any(&self) -> &dyn ::std::any::Any;
        }
        pub trait ArcAny: ::std::any::Any + Send + Sync {
            fn into_any_arc(self: ::std::sync::Arc<Self>) -> ::std::sync::Arc<dyn ::std::any::Any + Send + Sync>;
        }
        impl<T: ::std::any::Any + Send + Sync> ArcAny for T {
            fn into_any_arc(self: ::std::sync::Arc<Self>) -> ::std::sync::Arc<dyn ::std::any::Any + Send + Sync> { self }
        }
        impl dyn SealedEvent {
            #[inline]
            pub fn is<T: SealedEvent>(&self) -> bool { self.as_any().is::<T>() }
            #[inline]
            pub fn downcast_arc<T: SealedEvent>(self: ::std::sync::Arc<Self>) -> Result<::std::sync::Arc<T>, ::std::sync::Arc<Self>>
            where
                T: ::std::any::Any + Send + Sync,
            {
                if self.is::<T>() {
                    Ok(ArcAny::into_any_arc(self).downcast::<T>().unwrap())
                } else {
                    Err(self)
                }
            }
        }
    }
`;

const _RUST_DE_MOD: string = `
    pub mod de {
        use serde::{de, Deserialize, Deserializer};
        use std::str::FromStr;

        pub fn deserialize_from_str_optional<'de, D, T>(data: D) -> Result<Option<T>, D::Error>
        where
            D: Deserializer<'de>,
            T: FromStr<Err = String>,
        {
            deserialize_from_str(data).map(Some)
        }

        pub fn deserialize_from_str<'de, D, T>(data: D) -> Result<T, D::Error>
        where
            D: Deserializer<'de>,
            T: FromStr<Err = String>,
        {
            let s: String = Deserialize::deserialize(data)?;
            T::from_str(&s).map_err(de::Error::custom)
        }
    }
`;
