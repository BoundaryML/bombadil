/// Serialize a non-negative integer as a JSON string (matching `ser::serialize_usize`).
function serialize_usize(n: int) -> string {
    `${n}`
}

/// Serialize enum variants as a JSON array of variant names.
function serialize_enum(variants: Variant[]) -> baml.json.json {
    let names: baml.json.json[] = variants.map((v) -> { v.name });
    names
}

/// Serialize an optional `Redirect` as its target method name (or `null`).
function serialize_redirect(redirect: Redirect?) -> baml.json.json {
    if let r: Redirect = redirect {
        if let name: string = r.name {
            return name;
        }
    }
    null
}

/// Returns `true` when `v` is `false` (used as `skip_serializing_if` predicate).
function is_false(v: bool) -> bool {
    !v
}

/// Insert the flattened JSON entries of a PDL `Type` into `out`.
function _insert_type_entries(ty: Type, out: map<string, baml.json.json>) -> void {
    match (ty) {
        TypeInteger => {
            out.set("type", "integer");
        },
        TypeNumber => {
            out.set("type", "number");
        },
        TypeBoolean => {
            out.set("type", "boolean");
        },
        TypeString => {
            out.set("type", "string");
        },
        TypeObject => {
            out.set("type", "object");
        },
        TypeAny => {
            out.set("type", "any");
        },
        TypeBinary => {
            out.set("type", "binary");
        },
        let e: TypeEnum => {
            out.set("type", "string");
            out.set("enum", serialize_enum(e.variants));
        },
        let a: TypeArrayOf => {
            out.set("type", "array");
            out.set("items", type_to_json(a.inner));
        },
        let r: TypeRef => {
            out.set("$ref", r.name);
        },
    }
}

/// Serialize a PDL `Type` into its JSON protocol representation.
function type_to_json(ty: Type) -> baml.json.json {
    let out: map<string, baml.json.json> = {};
    _insert_type_entries(ty, out);
    out
}

function _insert_common_meta(
    out: map<string, baml.json.json>,
    description: string?,
    experimental: bool,
    deprecated: bool,
) -> void {
    if let desc: string = description {
        out.set("description", desc);
    }
    if (experimental) {
        out.set("experimental", true);
    }
    if (deprecated) {
        out.set("deprecated", true);
    }
}

/// Serialize a PDL `Param` to JSON (matching `#[derive(Serialize)]` + serde attributes).
function param_to_json(p: Param) -> baml.json.json {
    let out: map<string, baml.json.json> = {};
    _insert_common_meta(out, p.description, p.experimental, p.deprecated);
    if (p.optional) {
        out.set("optional", true);
    }
    _insert_type_entries(p.ty, out);
    out.set("name", p.name);
    out.set("raw_name", p.raw_name);
    out.set("is_circular_dep", p.is_circular_dep);
    out
}

/// Serialize a PDL `TypeDef` to JSON (matching `#[derive(Serialize)]` + serde attributes).
function typedef_to_json(td: TypeDef) -> baml.json.json {
    let out: map<string, baml.json.json> = {};
    _insert_common_meta(out, td.description, td.experimental, td.deprecated);
    out.set("name", td.name);
    _insert_type_entries(td.extends_type, out);
    if let item: Item = td.item {
        match (item) {
            let e: ItemEnum => {
                out.set("enum", serialize_enum(e.variants));
            },
            let props: ItemProperties => {
                let ps: baml.json.json[] = props.properties.map((p) -> { param_to_json(p) });
                out.set("properties", ps);
            },
        };
    }
    out.set("raw_name", td.raw_name);
    out.set("is_circular_dep", td.is_circular_dep);
    out
}

/// Serialize a PDL `Command` to JSON (matching `#[derive(Serialize)]` + serde attributes).
function command_to_json(cmd: Command) -> baml.json.json {
    let out: map<string, baml.json.json> = {};
    _insert_common_meta(out, cmd.description, cmd.experimental, cmd.deprecated);
    out.set("name", cmd.name);
    if let redir: Redirect = cmd.redirect {
        out.set("redirect", serialize_redirect(redir));
    }
    if (cmd.parameters) {
        let ps: baml.json.json[] = cmd.parameters.map((p) -> { param_to_json(p) });
        out.set("parameters", ps);
    }
    if (cmd.returns) {
        let rs: baml.json.json[] = cmd.returns.map((p) -> { param_to_json(p) });
        out.set("returns", rs);
    }
    out.set("raw_name", cmd.raw_name);
    out.set("is_circular_dep", cmd.is_circular_dep);
    out
}

/// Serialize a PDL `Event` to JSON (matching `#[derive(Serialize)]` + serde attributes).
function event_to_json(ev: Event) -> baml.json.json {
    let out: map<string, baml.json.json> = {};
    _insert_common_meta(out, ev.description, ev.experimental, ev.deprecated);
    out.set("name", ev.name);
    if (ev.parameters) {
        let ps: baml.json.json[] = ev.parameters.map((p) -> { param_to_json(p) });
        out.set("parameters", ps);
    }
    out.set("raw_name", ev.raw_name);
    out.set("is_circular_dep", ev.is_circular_dep);
    out
}

/// Serialize a PDL `Domain` to JSON (matching `#[derive(Serialize)]` + serde attributes).
function domain_to_json(d: Domain) -> baml.json.json {
    let out: map<string, baml.json.json> = {};
    _insert_common_meta(out, d.description, d.experimental, d.deprecated);
    out.set("domain", d.name);
    if (d.dependencies) {
        let deps: baml.json.json[] = d.dependencies.map((dep) -> { dep });
        out.set("dependencies", deps);
    }
    if (d.types) {
        let tys: baml.json.json[] = d.types.map((t) -> { typedef_to_json(t) });
        out.set("types", tys);
    }
    if (d.commands) {
        let cmds: baml.json.json[] = d.commands.map((c) -> { command_to_json(c) });
        out.set("commands", cmds);
    }
    if (d.events) {
        let evs: baml.json.json[] = d.events.map((e) -> { event_to_json(e) });
        out.set("events", evs);
    }
    out
}

/// Serialize a `Protocol` to a `baml.json.json` object (note: `description` is skipped per Rust `serde(skip_serializing)`).
function protocol_to_json(p: Protocol) -> baml.json.json {
    let out: map<string, baml.json.json> = {
        "version": {
            "major": serialize_usize(p.version.major),
            "minor": serialize_usize(p.version.minor),
        },
    };
    if (p.domains) {
        let ds: baml.json.json[] = p.domains.map((d) -> { domain_to_json(d) });
        out.set("domains", ds);
    }
    out
}
