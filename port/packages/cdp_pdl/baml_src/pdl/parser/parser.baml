function _compile_regex(pattern: string) -> baml.regex.Regex {
    baml.regex.new(pattern) catch (e) {
        baml.regex.Error => baml.sys.panic(`invalid PDL regex '${pattern}': ${e.message}`),
    }
}

// Matches a domain header like "experimental domain Page" or "deprecated domain Console".
const _RE_DOMAIN: baml.regex.Regex = _compile_regex(`^(experimental )?(deprecated )?domain (.*)`);
// Matches a domain dependency line like "  depends on DOM".
const _RE_DEPENDS: baml.regex.Regex = _compile_regex(`^  depends on ([^\\s]+)`);
// Matches a type definition like "  type NodeId extends string" or "  experimental type Quad extends array of number".
const _RE_TYPE: baml.regex.Regex = _compile_regex(
    `^  (experimental )?(deprecated )?type (.*) extends (array of )?([^\\s]+)`,
);
// Matches a command or event header like "  command navigate" or "  experimental event loadEventFired".
const _RE_CMD_OR_EVENT: baml.regex.Regex =
    _compile_regex(`^  (experimental )?(deprecated )?(command|event) (.*)`);
// Matches a parameter/return/property field like "      optional array of string urls".
const _RE_PARAM: baml.regex.Regex = _compile_regex(
    `^      (experimental )?(deprecated )?(optional )?(array of )?([^\\s]+) ([^\\s]+)`,
);
// Matches a member section header: "    parameters", "    returns", or "    properties".
const _RE_MEMBER_SECTION: baml.regex.Regex = _compile_regex(`^    (parameters|returns|properties)`);
// Matches a protocol major version line like "  major 1".
const _RE_MAJOR: baml.regex.Regex = _compile_regex(`^  major (\\d+)`);
// Matches a protocol minor version line like "  minor 3".
const _RE_MINOR: baml.regex.Regex = _compile_regex(`^  minor (\\d+)`);
// Matches a command redirect line like "    redirect Emulation".
const _RE_REDIRECT: baml.regex.Regex = _compile_regex(`^    redirect ([^\\s]+)`);
// Matches a redirect doc comment like "Use 'Emulation.setGeolocationOverride' instead".
const _RE_REDIRECT_DESC: baml.regex.Regex = _compile_regex(`^Use '([^']+)' instead$`);
// Matches an indented enum literal line (6 or 8 spaces) like "      boolean" or "        xml".
const _RE_ENUM_LITERAL: baml.regex.Regex = _compile_regex(`^      (  )?[^\\n\\t]+$`);

class _MemberParameters {
    params: root.pdl.Param[],
}

class _MemberReturns {
    params: root.pdl.Param[],
}

class _MemberProperties {
    params: root.pdl.Param[],
}

type _Member = _MemberParameters | _MemberReturns | _MemberProperties;

class _ElemType {
    td: root.pdl.TypeDef,
}

class _ElemCommand {
    cmd: root.pdl.Command,
}

class _ElemEvent {
    ev: root.pdl.Event,
}

type _Element = _ElemType | _ElemCommand | _ElemEvent;

function _add_member_to_element(elem: _Element, member: _Member, line_num: int) -> void
    throws root.pdl.PdlError
{
    match (member) {
        let mp: _MemberParameters => match (elem) {
            let ec: _ElemCommand => {
                ec.cmd.parameters = mp.params;
            },
            let ee: _ElemEvent => {
                ee.ev.parameters = mp.params;
            },
            _ => throw root.pdl.PdlError.new("Invalid member", line = line_num),
        },
        let mr: _MemberReturns => match (elem) {
            let ec: _ElemCommand => {
                ec.cmd.returns = mr.params;
            },
            _ => throw root.pdl.PdlError.new("Invalid member", line = line_num),
        },
        let mpr: _MemberProperties => match (elem) {
            let et: _ElemType => {
                if (et.td.item != null) {
                    throw root.pdl.PdlError.new(
                        `Type ${et.td.name} can't have additional properties section`,
                        line = line_num,
                    );
                }
                et.td.item = root.pdl.ItemProperties {
                    properties: mpr.params,
                };
            },
            _ => throw root.pdl.PdlError.new("Invalid member", line = line_num),
        },
    }
}

function _consume_element(elem: _Element, domain: root.pdl.Domain) -> void {
    match (elem) {
        let et: _ElemType => {
            domain.types.push(et.td);
        },
        let ec: _ElemCommand => {
            domain.commands.push(ec.cmd);
        },
        let ee: _ElemEvent => {
            domain.events.push(ee.ev);
        },
    }
}

function _group_text(m: baml.regex.Match, idx: int) -> string? {
    let g = m.groups.at(idx);
    if let grp: baml.regex.Group = g {
        grp.text
    } else {
        null
    }
}

class _ParserState {
    protocol: root.pdl.Protocol,
    description: string?,
    version: root.pdl.Version?,
    element: _Element?,
    member: _Member?,
    member_enum: bool,

    function new() -> Self {
        _ParserState {
            protocol: root.pdl.Protocol.default(),
            description: null,
            version: null,
            element: null,
            member: null,
            member_enum: false,
        }
    }

    function take_description(self) -> string? {
        let d = self.description;
        self.description = null;
        d
    }

    function last_domain(self, line_num: int) -> root.pdl.Domain throws root.pdl.PdlError {
        self.protocol.domains.at(-1)
            ?? throw root.pdl.PdlError.new("missing domain declaration", line = line_num)
    }

    function flush_element(self, line_num: int) -> void throws root.pdl.PdlError {
        let domain = self.protocol.domains.at(-1);
        let elem = self.element;
        if (domain != null && elem != null) {
            self.element = null;
            let mem = self.member;
            if (mem != null) {
                self.member = null;
                _add_member_to_element(elem, mem, line_num);
            }
            _consume_element(elem, domain);
        }
    }

    function push_comment(self, trim_line: string) -> void {
        let text = trim_line.slice(1, trim_line.length()).trim();
        let existing = self.description;
        self.description = if let prev: string = existing {
            `${prev}\n${text}`
        } else {
            text
        };
    }

    function handle_domain(self, m: baml.regex.Match, line_num: int) -> void
        throws root.pdl.PdlError
    {
        self.flush_element(line_num);
        let name =
            _group_text(m, 3) ?? throw root.pdl.PdlError.new("No name for domain", line = line_num);
        self.protocol.domains.push(root.pdl.Domain {
            description: self.take_description(),
            experimental: _group_text(m, 1) != null,
            deprecated: _group_text(m, 2) != null,
            name: name,
            dependencies: [],
            types: [],
            commands: [],
            events: [],
        });
    }

    function handle_type(self, m: baml.regex.Match, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let domain = self.last_domain(line_num);
        self.flush_element(line_num);
        let name = _group_text(m, 3) ?? "";
        let extends_ty = _group_text(m, 5) ?? "";
        let td = root.pdl.TypeDef {
            description: self.take_description(),
            experimental: _group_text(m, 1) != null,
            deprecated: _group_text(m, 2) != null,
            raw_name: `${domain.name}.${name}`,
            is_circular_dep: root.pdl.is_circular_dep(domain.name, name),
            name: name,
            extends_type: root.pdl.type_from_pdl(extends_ty, _group_text(m, 4) != null),
            item: null,
        };
        self.element = _ElemType { td: td };
    }

    function handle_cmd_or_event(self, m: baml.regex.Match, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let domain = self.last_domain(line_num);
        self.flush_element(line_num);
        let name = _group_text(m, 4) ?? "";
        let kind = _group_text(m, 3) ?? "";
        if (kind == "command") {
            let cmd = root.pdl.Command {
                description: self.take_description(),
                experimental: _group_text(m, 1) != null,
                deprecated: _group_text(m, 2) != null,
                parameters: [],
                returns: [],
                redirect: null,
                raw_name: `${domain.name}.${name}`,
                is_circular_dep: root.pdl.is_circular_dep(domain.name, name),
                name: name,
            };
            self.element = _ElemCommand { cmd: cmd };
        } else {
            let ev = root.pdl.Event {
                description: self.take_description(),
                experimental: _group_text(m, 1) != null,
                deprecated: _group_text(m, 2) != null,
                parameters: [],
                raw_name: `${domain.name}.${name}`,
                is_circular_dep: root.pdl.is_circular_dep(domain.name, name),
                name: name,
            };
            self.element = _ElemEvent { ev: ev };
        }
    }

    function handle_param(self, m: baml.regex.Match, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let domain = self.last_domain(line_num);
        let name = _group_text(m, 6) ?? "";
        let type_tok = _group_text(m, 5) ?? "";
        let param = root.pdl.Param {
            description: self.take_description(),
            experimental: _group_text(m, 1) != null,
            deprecated: _group_text(m, 2) != null,
            optional: _group_text(m, 3) != null,
            raw_name: `${domain.name}.${name}`,
            is_circular_dep: root.pdl.is_circular_dep(domain.name, name),
            name: name,
            ty: root.pdl.type_from_pdl(type_tok, _group_text(m, 4) != null),
        };
        let mem = self.member
            ?? throw root.pdl.PdlError.new(
                `parameter ${param.name} has no declared member section`,
                line = line_num,
            );
        match (mem) {
            let mp: _MemberParameters => {
                mp.params.push(param);
            },
            let mr: _MemberReturns => {
                mr.params.push(param);
            },
            let mpr: _MemberProperties => {
                mpr.params.push(param);
            },
        };
        if (type_tok == "enum") {
            self.member_enum = true;
        }
    }

    function handle_member_section(self, m: baml.regex.Match, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let existing = self.member;
        if (existing != null) {
            self.member = null;
            let elem = self.element
                ?? throw root.pdl.PdlError.new("member has no parent item", line = line_num);
            _add_member_to_element(elem, existing, line_num);
        }
        let sec = _group_text(m, 1) ?? "";
        self.member = match (sec) {
            "parameters" => _MemberParameters { params: [] },
            "returns" => _MemberReturns { params: [] },
            "properties" => _MemberProperties { params: [] },
            _ => throw root.pdl.PdlError.new(`unknown member section ${sec}`, line = line_num),
        };
    }

    function handle_enum_section(self, line_num: int) -> void throws root.pdl.PdlError {
        self.member_enum = false;
        let elem = self.element;
        match (elem) {
            let et: _ElemType => {
                if (et.td.item != null) {
                    throw root.pdl.PdlError.new("enum declaration not allowed", line = line_num);
                }
                et.td.item = root.pdl.ItemEnum { variants: [] };
            },
            _ => throw root.pdl.PdlError.new("enum declaration not allowed", line = line_num),
        }
    }

    function handle_redirect(self, m: baml.regex.Match, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let desc = self.take_description();
        let target_name: string? = if let d: string = desc {
            if let rm: baml.regex.Match = _RE_REDIRECT_DESC.match_once(d) {
                let full = _group_text(rm, 1) ?? "";
                full.split(".").at(-1)
            } else {
                null
            }
        } else {
            null
        };
        let redirect = root.pdl.Redirect {
            description: desc,
            domain: _group_text(m, 1) ?? "",
            name: target_name,
        };
        let elem = self.element
            ?? throw root.pdl.PdlError.new("missing item declaration", line = line_num);
        match (elem) {
            let ec: _ElemCommand => {
                ec.cmd.redirect = redirect;
            },
            _ => throw root.pdl.PdlError.new("can't add redirect here", line = line_num),
        }
    }

    function handle_enum_literal(self, trim_line: string, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let variant = root.pdl.Variant {
            description: self.take_description(),
            name: trim_line,
        };
        if (self.member_enum) {
            let mem = self.member
                ?? throw root.pdl.PdlError.new("missing member declaration", line = line_num);
            let params = match (mem) {
                let mp: _MemberParameters => mp.params,
                let mr: _MemberReturns => mr.params,
                let mpr: _MemberProperties => mpr.params,
            };
            let param = params.at(-1)
                ?? throw root.pdl.PdlError.new("missing parameter declaration", line = line_num);
            let ty = param.ty;
            match (ty) {
                let te: root.pdl.TypeEnum => {
                    te.variants.push(variant);
                },
                _ => throw root.pdl.PdlError.new("missing enum declaration", line = line_num),
            };
            return;
        }
        let elem = self.element
            ?? throw root.pdl.PdlError.new("missing item declaration", line = line_num);
        match (elem) {
            let et: _ElemType => {
                let item = et.td.item;
                match (item) {
                    let ie: root.pdl.ItemEnum => {
                        ie.variants.push(variant);
                    },
                    _ => throw root.pdl.PdlError.new("missing enum declaration", line = line_num),
                };
            },
            _ => throw root.pdl.PdlError.new("missing enum declaration", line = line_num),
        }
    }

    function parse_version_part(self, raw: string, is_major: bool, line_num: int) -> void
        throws root.pdl.PdlError
    {
        let msg = if (is_major) {
            "version must be declared first"
        } else {
            "missing version declaration"
        };
        let v = self.version ?? throw root.pdl.PdlError.new(msg, line = line_num);
        let parsed = int.parse(raw) catch (e) {
            baml.errors.ParseError => throw root.pdl.PdlError.new(
                `invalid version integer '${raw}': ${e.message}`,
                line = line_num,
            ),
        };
        if (is_major) {
            v.major = parsed;
        } else {
            v.minor = parsed;
        }
    }

    function parse_line(self, line: string, line_num: int) -> void throws root.pdl.PdlError {
        let trim_line = line.trim();
        if (trim_line.starts_with("#")) {
            self.push_comment(trim_line);
            return;
        }
        if (!trim_line) {
            return;
        }
        if let m: baml.regex.Match = _RE_DOMAIN.match_once(line) {
            self.handle_domain(m, line_num);
            return;
        }
        if let m: baml.regex.Match = _RE_DEPENDS.match_once(line) {
            let domain = self.last_domain(line_num);
            domain.dependencies.push(_group_text(m, 1) ?? "");
            return;
        }
        if let m: baml.regex.Match = _RE_TYPE.match_once(line) {
            self.handle_type(m, line_num);
            return;
        }
        if let m: baml.regex.Match = _RE_CMD_OR_EVENT.match_once(line) {
            self.handle_cmd_or_event(m, line_num);
            return;
        }
        if let m: baml.regex.Match = _RE_PARAM.match_once(line) {
            self.handle_param(m, line_num);
            return;
        }
        if let m: baml.regex.Match = _RE_MEMBER_SECTION.match_once(line) {
            self.handle_member_section(m, line_num);
            return;
        }
        if (line.starts_with("    enum")) {
            self.handle_enum_section(line_num);
            return;
        }
        if (line.starts_with("version")) {
            self.protocol.description = self.take_description();
            self.version = root.pdl.Version.default();
            return;
        }
        if let m: baml.regex.Match = _RE_MAJOR.match_once(line) {
            self.parse_version_part(_group_text(m, 1) ?? "", true, line_num);
            return;
        }
        if let m: baml.regex.Match = _RE_MINOR.match_once(line) {
            self.parse_version_part(_group_text(m, 1) ?? "", false, line_num);
            return;
        }
        if let m: baml.regex.Match = _RE_REDIRECT.match_once(line) {
            self.handle_redirect(m, line_num);
            return;
        }
        if (_RE_ENUM_LITERAL.has_match(line)) {
            self.handle_enum_literal(trim_line, line_num);
            return;
        }
        throw root.pdl.PdlError.new(`unknown token \`${line}\``, line = line_num);
    }
}

/// Parse a Chromium DevTools Protocol `.pdl` string into a `root.pdl.Protocol`.
///
/// Faithful port of `cdp_pdl::pdl::parser::parse_pdl` (originally ported from
/// Chromium's `inspector_protocol/pdl.py`).
function parse_pdl(input: string) -> root.pdl.Protocol throws root.pdl.PdlError {
    let state = _ParserState.new();
    let lines = input.lines();
    let idx = 0;
    for (let line in lines) {
        idx += 1;
        state.parse_line(line, idx);
    }
    state.flush_element(idx);
    state.protocol.version = state.version ?? throw root.pdl.PdlError.new("Missing version");
    state.protocol
}
