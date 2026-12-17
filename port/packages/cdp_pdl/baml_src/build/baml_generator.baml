/// Default CDP domains used by Bombadil (matches `lib/cdp/protocol/src/bin.rs`).
const BOMBADIL_DOMAINS: string[] = [
    "Browser",
    "CSS",
    "DOM",
    "Emulation",
    "Fetch",
    "HeadlessExperimental",
    "Input",
    "Network",
    "Page",
    "Performance",
    "Target",
];

/// BAML reserved keywords and builtin identifiers that must be escaped as field or folder names.
const _BAML_KEYWORDS: map<string, bool> = {
    "as": true,
    "assert": true,
    "audio": true,
    "await": true,
    "baml": true,
    "bigint": true,
    "bool": true,
    "break": true,
    "case": true,
    "catch": true,
    "catch_all": true,
    "class": true,
    "client": true,
    "const": true,
    "continue": true,
    "default": true,
    "defer": true,
    "dynamic": true,
    "else": true,
    "enum": true,
    "env": true,
    "export": true,
    "extends": true,
    "false": true,
    "finally": true,
    "float": true,
    "for": true,
    "from": true,
    "function": true,
    "generator": true,
    "if": true,
    "image": true,
    "implement": true,
    "implements": true,
    "import": true,
    "in": true,
    "int": true,
    "interface": true,
    "is": true,
    "let": true,
    "log": true,
    "map": true,
    "match": true,
    "mod": true,
    "mut": true,
    "never": true,
    "null": true,
    "override": true,
    "pdf": true,
    "prompt": true,
    "requires": true,
    "retry_policy": true,
    "return": true,
    "root": true,
    "rust": true,
    "self": true,
    "Self": true,
    "spawn": true,
    "string": true,
    "switch": true,
    "template_string": true,
    "test": true,
    "testset": true,
    "throw": true,
    "throws": true,
    "true": true,
    "try": true,
    "type": true,
    "uint8array": true,
    "unknown": true,
    "video": true,
    "void": true,
    "while": true,
    "with": true,
};

/// Escape a BAML field or namespace identifier so it never collides with a BAML keyword.
function generate_baml_field_name(name: string) -> string {
    let sn = to_snake_case(name);
    if (!sn) {
        return "_field";
    }
    let first = sn.slice(0, 1);
    let safe = if (first.is_ascii_numeric()) {
        `_${sn}`
    } else {
        sn
    };
    if (_BAML_KEYWORDS.has(safe)) {
        `${safe}_`
    } else {
        safe
    }
}

function _baml_doc_comment(desc: string?, indent: string = "") -> string {
    if let d: string = desc {
        let lines = d.lines().map((line) -> {
            let trimmed = line.trim();
            if (trimmed) {
                `${indent}/// ${trimmed}`
            } else {
                `${indent}///`
            }
        });
        `${lines.join("\n")}\n`
    } else {
        ""
    }
}

function _baml_string_union(variants: root.pdl.Variant[]) -> string {
    let seen: map<string, bool> = {};
    let quoted: string[] = [];
    for (let v in variants) {
        if (!seen.has(v.name)) {
            seen.set(v.name, true);
            quoted.push(quote_string_literal(v.name));
        }
    }
    if (!quoted) {
        return "string";
    }
    quoted.join(" | ")
}

class _BamlEventEntry {
    method_id: string,
    qualified_type: string,
}

/// Idiomatic BAML code generator for Chrome DevTools Protocol `.pdl` files.
///
/// Generates valid BAML `cdp_protocol` definitions using modern folder-as-namespace
/// layout (`js_protocol/<domain>/`, `browser_protocol/<domain>/`), string literal
/// union enums, `@json.rename` / `@@json.omit_nulls` annotations, `cdp_types.Method` /
/// `cdp_types.MethodType` / `cdp_types.Command` implementations, and a root
/// `CdpEvent` / `CdpEventMessage` decoder in `lib.baml`.
class BamlGenerator {
    with_experimental: bool,
    with_deprecated: bool,
    allowed_deprecated_types: map<string, bool>,
    allowed_domains: map<string, bool>?,
    protocol_mods: string[],
    domains: map<string, int>,

    function default() -> Self {
        BamlGenerator {
            with_experimental: true,
            with_deprecated: false,
            allowed_deprecated_types: {},
            allowed_domains: null,
            protocol_mods: [],
            domains: {},
        }
    }

    /// Pre-configure with Bombadil's standard domain subset and allowed deprecated types.
    function bombadil_defaults() -> Self {
        BamlGenerator.default()
            .experimental(true)
            .deprecated(false)
            .allowed_deprecated_type("emulateNetworkConditions")
            .only_domains(BOMBADIL_DOMAINS)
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

    function _register_protocols(
        self,
        protocols: root.pdl.Protocol[],
        mod_names: string[],
    ) -> void {
        self.protocol_mods = mod_names;
        self.domains = {};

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
            }
            idx += 1;
        }
    }

    function _load_pdl_files(self, pdls: string[]) -> root.pdl.Protocol[]
        throws root.pdl.PdlError | baml.errors.Io
    {
        let protocols: root.pdl.Protocol[] = [];
        let mod_names: string[] = [];
        for (let path in pdls) {
            mod_names.push(generate_baml_field_name(_file_stem(path)));
            let input = baml.fs.read(path) catch (e) {
                baml.errors.ParseError =>
                    throw root.pdl.PdlError.new(`read file failed: ${path}: ${e.message}`),
            };
            let resolved = root.pdl.resolver.resolve_pdl(path, input);
            protocols.push(root.pdl.parser.parse_pdl(resolved));
        }
        self._register_protocols(protocols, mod_names);
        protocols
    }

    function _domain_ns(self, domain_name: string) -> string {
        generate_baml_field_name(domain_name)
    }

    function _baml_ref_type(
        self,
        domain: root.pdl.Domain,
        ref_name: string,
        single_file: bool,
    ) -> string throws root.pdl.PdlError {
        if let dot: int = ref_name.last_index_of(".") {
            let target_domain = ref_name.slice(0, dot);
            let ty_name = to_upper_camel_case(ref_name.slice(dot + 1, ref_name.length()));
            if (single_file) {
                return `${to_upper_camel_case(target_domain)}${ty_name}`;
            }
            let ref_idx = self.domains.get(target_domain)
                ?? throw root.pdl.PdlError.new(`No referenced domain found for ${target_domain}`);
            let proto_mod = self.protocol_mods[ref_idx];
            let dom_ns = self._domain_ns(target_domain);
            `root.${proto_mod}.${dom_ns}.${ty_name}`
        } else {
            let ty_name = to_upper_camel_case(ref_name);
            if (single_file) {
                `${to_upper_camel_case(domain.name)}${ty_name}`
            } else {
                ty_name
            }
        }
    }

    function _baml_type(
        self,
        domain: root.pdl.Domain,
        owner_prefix: string,
        param_name: string,
        ty: root.pdl.Type,
        single_file: bool,
    ) -> string throws root.pdl.PdlError {
        match (ty) {
            root.pdl.TypeInteger => "int",
            root.pdl.TypeNumber => "float",
            root.pdl.TypeBoolean => "bool",
            root.pdl.TypeString => "string",
            root.pdl.TypeObject | root.pdl.TypeAny => "baml.json.json",
            root.pdl.TypeBinary => "cdp_types.Binary",
            root.pdl.TypeEnum => `${owner_prefix}${generate_enum_field_name(param_name)}`,
            let arr: root.pdl.TypeArrayOf => {
                let inner =
                    self._baml_type(domain, owner_prefix, param_name, arr.inner, single_file);
                `${inner}[]`
            },
            let r: root.pdl.TypeRef => self._baml_ref_type(domain, r.name, single_file),
        }
    }

    function _baml_param_field(
        self,
        domain: root.pdl.Domain,
        subenum_prefix: string,
        param: root.pdl.Param,
        single_file: bool,
    ) -> string throws root.pdl.PdlError {
        let base_ty = self._baml_type(domain, subenum_prefix, param.name, param.ty, single_file);
        let field_ty = if (param.optional && base_ty != "baml.json.json") {
            `${base_ty}?`
        } else {
            base_ty
        };
        let field_name = generate_baml_field_name(param.name);
        let rename_attr = if (field_name != param.name) {
            ` @json.rename(${quote_string_literal(param.name)})`
        } else {
            ""
        };
        let fdoc = _baml_doc_comment(param.description, indent = "    ");
        `${fdoc}    ${field_name}: ${field_ty}${rename_attr},`
    }

    function _baml_class(
        self,
        domain: root.pdl.Domain,
        class_name: string,
        subenum_prefix: string,
        desc: string?,
        params: root.pdl.Param[],
        impl_blocks: string[],
        emitted: map<string, bool>,
        single_file: bool,
    ) -> string throws root.pdl.PdlError {
        let subenums: string[] = [];
        for (let param in params) {
            if let te: root.pdl.TypeEnum = param.ty {
                let enum_name = `${subenum_prefix}${generate_enum_field_name(param.name)}`;
                if (!emitted.has(enum_name)) {
                    emitted.set(enum_name, true);
                    let edoc = _baml_doc_comment(param.description);
                    subenums.push(
                        `${edoc}type ${enum_name} = ${_baml_string_union(te.variants)};`,
                    );
                }
            }
        }

        let field_lines = params.map((p) -> {
            self._baml_param_field(domain, subenum_prefix, p, single_file)
        });
        let has_optional = params.some((p) -> { p.optional });

        let body_parts: string[] = [];
        if (field_lines) {
            body_parts.push(field_lines.join("\n"));
        }
        if (has_optional) {
            body_parts.push("    @@json.omit_nulls");
        }
        for (let blk in impl_blocks) {
            body_parts.push(blk);
        }

        let doc = _baml_doc_comment(desc);
        let class_block = if (body_parts) {
            `${doc}class ${class_name} {\n${body_parts.join("\n\n")}\n}`
        } else {
            `${doc}class ${class_name} {}`
        };

        if (subenums) {
            `${subenums.join("\n\n")}\n\n${class_block}`
        } else {
            class_block
        }
    }

    function _method_impl_blocks(self, raw_name: string, response_type: string?) -> string[] {
        let q = quote_string_literal(raw_name);
        let blocks: string[] = [
            `    implements cdp_types.Method {\n        function identifier(self) -> cdp_types.MethodId {\n            ${q}\n        }\n    }`,
            `    implements cdp_types.MethodType {\n        function method_id() -> cdp_types.MethodId {\n            ${q}\n        }\n    }`,
        ];
        if let resp: string = response_type {
            blocks.push(
                `    implements cdp_types.Command {\n        type Response = ${resp};\n    }`,
            );
        }
        blocks
    }

    function _filter_params(self, params: root.pdl.Param[]) -> root.pdl.Param[] {
        params
            .filter((p) -> { self.with_deprecated || !p.deprecated })
            .filter((p) -> { self.with_experimental || !p.experimental })
    }

    function _generate_baml_datatype(
        self,
        domain: root.pdl.Domain,
        dt: DomainDatatype,
        emitted: map<string, bool>,
        single_file: bool,
    ) -> string throws root.pdl.PdlError {
        let dom_prefix = if (single_file) {
            to_upper_camel_case(domain.name)
        } else {
            ""
        };

        match (dt) {
            let t: DomainDatatypeType => {
                let td = t.inner;
                let type_name = `${dom_prefix}${to_upper_camel_case(td.name)}`;
                emitted.set(type_name, true);
                let item = td.item;
                match (item) {
                    let e: root.pdl.ItemEnum => {
                        let doc = _baml_doc_comment(td.description);
                        `${doc}type ${type_name} = ${_baml_string_union(e.variants)};`
                    },
                    let props: root.pdl.ItemProperties => self._baml_class(
                        domain,
                        type_name,
                        type_name,
                        td.description,
                        self._filter_params(props.properties),
                        [],
                        emitted,
                        single_file,
                    ),
                    null => {
                        let doc = _baml_doc_comment(td.description);
                        let target = self
                            ._baml_type(domain, type_name, td.name, td.extends_type, single_file);
                        `${doc}type ${type_name} = ${target};`
                    },
                }
            },
            let c: DomainDatatypeCommand => {
                let cmd = c.inner;
                let base = `${dom_prefix}${to_upper_camel_case(cmd.name)}`;
                let params_name = `${base}Params`;
                let returns_name = `${base}Returns`;
                emitted.set(params_name, true);
                emitted.set(returns_name, true);

                let params_cls = self._baml_class(
                    domain,
                    params_name,
                    base,
                    cmd.description,
                    self._filter_params(cmd.parameters),
                    self._method_impl_blocks(cmd.raw_name, returns_name),
                    emitted,
                    single_file,
                );
                let returns_cls = self._baml_class(
                    domain,
                    returns_name,
                    returns_name,
                    cmd.description,
                    self._filter_params(cmd.returns),
                    [],
                    emitted,
                    single_file,
                );
                `${params_cls}\n\n${returns_cls}`
            },
            let e: DomainDatatypeEvent => {
                let ev = e.inner;
                let base = `${dom_prefix}${to_upper_camel_case(ev.name)}`;
                let ev_name = `${dom_prefix}Event${to_upper_camel_case(ev.name)}`;
                emitted.set(ev_name, true);
                self._baml_class(
                    domain,
                    ev_name,
                    base,
                    ev.description,
                    self._filter_params(ev.parameters),
                    self._method_impl_blocks(ev.raw_name, null),
                    emitted,
                    single_file,
                )
            },
        }
    }

    function _generate_baml_domain(self, domain: root.pdl.Domain, single_file: bool) -> string
        throws root.pdl.PdlError
    {
        let emitted: map<string, bool> = {};
        let header =
            `// Generated from Chrome DevTools Protocol domain \`${domain.name}\`. Do not edit.\n`;
        let items = domain_datatypes(domain)
            .filter((dt) -> {
                self.with_deprecated
                    || !datatype_is_deprecated(dt)
                    || self.allowed_deprecated_types.has(datatype_name(dt))
            })
            .filter((dt) -> {
                self.with_experimental || !datatype_is_experimental(dt)
            });

        let chunks: string[] = [header];
        for (let dt in items) {
            chunks.push(
                self._generate_baml_datatype(domain, dt, emitted, single_file),
            );
        }
        `${chunks.join("\n\n")}\n`
    }

    function _collect_events(
        self,
        protocols: root.pdl.Protocol[],
        single_file: bool,
    ) -> _BamlEventEntry[] {
        let entries: _BamlEventEntry[] = [];
        let idx = 0;
        for (let p in protocols) {
            let proto_mod = self.protocol_mods[idx];
            let domains = p.domains
                .filter((d) -> { self.with_deprecated || !d.deprecated })
                .filter((d) -> { self.with_experimental || !d.experimental });
            for (let d in domains) {
                let dom_ns = self._domain_ns(d.name);
                let dom_camel = to_upper_camel_case(d.name);
                let events = d.events
                    .filter((ev) -> {
                        self.with_deprecated
                            || !ev.deprecated
                            || self.allowed_deprecated_types.has(ev.name)
                    })
                    .filter((ev) -> { self.with_experimental || !ev.experimental });
                for (let ev in events) {
                    let ev_cls = `Event${to_upper_camel_case(ev.name)}`;
                    let qual = if (single_file) {
                        `${dom_camel}${ev_cls}`
                    } else {
                        `root.${proto_mod}.${dom_ns}.${ev_cls}`
                    };
                    entries.push(_BamlEventEntry {
                        method_id: ev.raw_name,
                        qualified_type: qual,
                    });
                }
            }
            idx += 1;
        }
        entries
    }

    function _generate_events_lib(self, entries: _BamlEventEntry[]) -> string {
        let union_members = entries.map((e) -> { `    ${e.qualified_type}` });
        union_members.push("    CdpEventOther");
        let event_union = `type CdpEvent = ${union_members.join("\n    | ")};`;

        let decode_arms = entries.map((e) -> {
            `        ${quote_string_literal(e.method_id)} => baml.json.to<${e.qualified_type}>(params),`
        });
        let decode_arms_str = if (decode_arms) {
            `${decode_arms.join("\n")}\n`
        } else {
            ""
        };

        let id_arms = entries.map((e) -> {
            `        let inner: ${e.qualified_type} => inner.identifier(),`
        });
        let id_arms_str = if (id_arms) {
            `${id_arms.join("\n")}\n`
        } else {
            ""
        };

        `
            // Generated Chrome DevTools Protocol event union and decoder. Do not edit.

            /// Fallback payload for unrecognized or custom CDP events.
            class CdpEventOther {
                raw: baml.json.json,
            }

            /// Union of all generated CDP protocol events plus \`CdpEventOther\`.
            ${event_union}

            /// Decode a raw CDP event \`params\` payload into a typed \`CdpEvent\` by its \`method\` identifier.
            function decode_cdp_event(method: cdp_types.MethodId, params: baml.json.json) -> CdpEvent
                throws baml.json.DecodeError
            {
                match (method) {
            ${decode_arms_str}        _ => CdpEventOther { raw: params },
                }
            }

            /// Serialize a \`CdpEvent\` back to its raw JSON payload.
            function cdp_event_to_json(ev: CdpEvent) -> baml.json.json throws baml.json.SerializationError {
                match (ev) {
                    let other: CdpEventOther => other.raw,
                    _ => baml.json.from(ev),
                }
            }

            function _cdp_event_identifier(ev: CdpEvent, fallback: cdp_types.MethodId) -> cdp_types.MethodId {
                match (ev) {
            ${id_arms_str}        CdpEventOther => fallback,
                }
            }

            /// A typed Chrome DevTools Protocol event message received from the browser.
            class CdpEventMessage {
                /// Name of the CDP event method (e.g. \`"Page.loadEventFired"\`).
                method: cdp_types.MethodId,
                /// Optional CDP session identifier.
                session_id: string?,
                /// Typed event payload.
                params: CdpEvent,

                /// Convert this typed event message into an untyped \`cdp_types.CdpJsonEventMessage\`.
                function to_json_event_message(self) -> cdp_types.CdpJsonEventMessage
                    throws baml.json.SerializationError
                {
                    cdp_types.CdpJsonEventMessage {
                        method: self.identifier(),
                        session_id: self.session_id,
                        params: cdp_event_to_json(self.params),
                    }
                }

                implements cdp_types.Method {
                    function identifier(self) -> cdp_types.MethodId {
                        _cdp_event_identifier(self.params, self.method)
                    }
                }

                implements cdp_types.EventMessage {
                    function session_id(self) -> string? {
                        self.session_id
                    }
                }

                implements baml.ToJson {
                    function to_json(self) -> baml.json.json throws baml.json.SerializationError {
                        let obj: map<string, baml.json.json> = {
                            "method": self.method,
                            "params": cdp_event_to_json(self.params),
                        };
                        if let sid: string = self.session_id {
                            obj.set("sessionId", sid);
                        }
                        obj
                    }
                }

                implements baml.FromJson {
                    function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
                        let obj = match (j) {
                            let m: map<string, baml.json.json> => m,
                            _ => throw baml.json.DecodeError {
                                message: "expected JSON object for CdpEventMessage",
                                path: "",
                            },
                        };
                        if (!obj.has("method")) {
                            throw baml.json.DecodeError {
                                message: "missing required field 'method' for CdpEventMessage",
                                path: ".method",
                            };
                        }
                        let method = baml.json.to<string>(obj.get("method"));
                        if (!obj.has("params")) {
                            throw baml.json.DecodeError {
                                message: "missing required field 'params' for CdpEventMessage",
                                path: ".params",
                            };
                        }
                        let raw_params = obj.get("params");
                        let raw_sid = obj.get("sessionId");
                        let session_id: string? = if (raw_sid == null) {
                            null
                        } else {
                            baml.json.to<string>(raw_sid)
                        };
                        CdpEventMessage {
                            method: method,
                            session_id: session_id,
                            params: decode_cdp_event(method, raw_params),
                        }
                    }
                }
            }
        `
    }

    /// Generate a map of `<relative_path> -> <baml_source>` from parsed `Protocol` objects.
    function generate_files_from_protocols(
        self,
        protocols: root.pdl.Protocol[],
        mod_names: string[],
    ) -> map<string, string> throws root.pdl.PdlError {
        self._register_protocols(protocols, mod_names);
        let files: map<string, string> = {};

        let idx = 0;
        for (let p in protocols) {
            let proto_mod = self.protocol_mods[idx];
            let version = `${p.version.major}.${p.version.minor}`;
            files.set(
                `${proto_mod}/${proto_mod}.baml`,
                `// Generated Chrome DevTools Protocol version file. Do not edit.\n\nconst VERSION: string = ${quote_string_literal(version)};\n`,
            );

            let domains = p.domains
                .filter((d) -> { self.with_deprecated || !d.deprecated })
                .filter((d) -> { self.with_experimental || !d.experimental });
            for (let d in domains) {
                let dom_ns = self._domain_ns(d.name);
                let code = self._generate_baml_domain(d, false);
                files.set(`${proto_mod}/${dom_ns}/${dom_ns}.baml`, code);
            }
            idx += 1;
        }

        let entries = self._collect_events(protocols, false);
        files.set("lib.baml", self._generate_events_lib(entries));
        files
    }

    /// Generate a map of `<relative_path> -> <baml_source>` from `.pdl` file paths.
    function generate_files(self, pdls: string[]) -> map<string, string>
        throws root.pdl.PdlError | baml.errors.Io
    {
        let protocols = self._load_pdl_files(pdls);
        let mod_names = [...self.protocol_mods];
        self.generate_files_from_protocols(protocols, mod_names)
    }

    /// Generate a single self-contained BAML source string (domain-prefixed types in `root`).
    function generate_single_file(self, pdls: string[]) -> string
        throws root.pdl.PdlError | baml.errors.Io
    {
        let protocols = self._load_pdl_files(pdls);
        let chunks: string[] = [];
        for (let p in protocols) {
            let domains = p.domains
                .filter((d) -> { self.with_deprecated || !d.deprecated })
                .filter((d) -> { self.with_experimental || !d.experimental });
            for (let d in domains) {
                chunks.push(self._generate_baml_domain(d, true));
            }
        }
        let entries = self._collect_events(protocols, true);
        chunks.push(self._generate_events_lib(entries));
        chunks.join("\n")
    }

    /// Write all generated BAML protocol files under `out_dir` (creating subdirectories as needed).
    /// Returns the list of written absolute/joined file paths.
    function write_to_dir(self, pdls: string[], out_dir: string) -> string[]
        throws root.pdl.PdlError | baml.errors.Io
    {
        let files = self.generate_files(pdls);
        let written: string[] = [];
        for (let entry in files) {
            let full_path = baml.path.join([out_dir, entry.0]);
            if let parent: string = baml.path.parent(full_path) {
                baml.fs.mkdir(parent, baml.fs.MkdirOptions { recursive: true });
            }
            baml.fs.write(full_path, entry.1);
            written.push(full_path);
        }
        written
    }
}
