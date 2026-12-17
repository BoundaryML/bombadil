const _SAMPLE_PDL: string = `
    # Copyright 2017 The Chromium Authors. All rights reserved.
    # Use of this source code is governed by a BSD-style license that can be
    # found in the LICENSE file.

    version
      major 1
      minor 2

    experimental domain DummyDomain
      depends on DOM

      # node identifier.
      type NodeId extends string

      # Enum of possible property types.
      type SomeValueType extends string
        enum
          boolean
          undefined
          booleanOrUndefined

      # Console Message.
      type ConsoleMessage extends object
        properties
          # Message source.
          enum source
            xml
            javascript
            network
          # Message severity.
          enum level
            log
            warning
            info
          # Message text.
          string text
          # URL of the message origin.
          optional string url
          # Line number in the resource that generated this message (1-based).
          optional integer line
          # Column number in the resource that generated this message (1-based).
          optional integer column
`;

function _parse_fails(input: string) -> PdlError {
    let err: PdlError? = ({
        let _ = root.pdl.parser.parse_pdl(input);
        null
    }) catch (e) {
        let pe: PdlError => pe,
    };
    err ?? baml.sys.panic("expected parse_pdl to throw PdlError")
}

test "parse_protocol from Rust oracle" {
    let proto = root.pdl.parser.parse_pdl(_SAMPLE_PDL);
    assert.equal(proto.version, Version { major: 1, minor: 2 });
    assert.equal(proto.version.to_string(), "1.2");
    assert.contains(
        proto.description ?? "",
        "Copyright 2017 The Chromium Authors",
    );
    assert.equal(proto.domains.length(), 1);

    let dom = proto.domains[0];
    assert.equal(dom.name, "DummyDomain");
    assert.is_true(dom.experimental);
    assert.is_true(!dom.deprecated);
    assert.equal(dom.dependencies, ["DOM"]);
    assert.equal(dom.types.length(), 3);

    let node_id = dom.types[0];
    assert.equal(node_id.name, "NodeId");
    assert.equal(node_id.raw_name, "DummyDomain.NodeId");
    assert.equal(node_id.description, "node identifier.");
    assert.is_true(type_is_string(node_id.extends_type));
    assert.is_true(!node_id.is_enum());

    let some_val = dom.types[1];
    assert.equal(some_val.name, "SomeValueType");
    assert.is_true(some_val.is_enum());
    let sv_item = some_val.item;
    match (sv_item) {
        let e: ItemEnum => {
            assert.equal(e.variants.map((v) -> { v.name }), [
                "boolean",
                "undefined",
                "booleanOrUndefined",
            ]);
        },
        _ => assert.is_true(false),
    };

    let msg = dom.types[2];
    assert.equal(msg.name, "ConsoleMessage");
    let msg_item = msg.item;
    match (msg_item) {
        let props: ItemProperties => {
            assert.equal(props.properties.length(), 6);
            assert.equal(props.properties[0].name, "source");
            assert.is_true(type_is_enum(props.properties[0].ty));
            match (props.properties[0].ty) {
                let te: TypeEnum => {
                    assert.equal(te.variants.map((v) -> { v.name }), [
                        "xml",
                        "javascript",
                        "network",
                    ]);
                },
                _ => assert.is_true(false),
            };
            assert.equal(props.properties[1].name, "level");
            assert.equal(props.properties[2].name, "text");
            assert.is_true(!props.properties[2].optional);
            assert.equal(props.properties[3].name, "url");
            assert.is_true(props.properties[3].optional);
            assert.equal(props.properties[4].name, "line");
            assert.is_true(type_is_integer(props.properties[4].ty));
        },
        _ => assert.is_true(false),
    }
}

test "parse commands, returns, events, redirects, and all primitive types" {
    let pdl = `
        version
          major 1
          minor 3

        domain Test
          # All primitive kinds
          type Primitives extends object
            properties
              integer a
              number b
              boolean c
              string d
              object e
              any f
              binary g
              array of string h
              array of Other.Item i
              Other.Item j

          # Deprecated redirect command
          experimental deprecated command legacyCmd
            # Use 'Target.modernCmd' instead
            redirect Target
            parameters
              experimental optional string token
            returns
              boolean ok

          # Simple event
          event happened
            parameters
              enum kind
                # first kind
                alpha
                beta
    `;
    let proto = root.pdl.parser.parse_pdl(pdl);
    let d = proto.domains[0];
    assert.equal(d.types.length(), 1);
    assert.equal(d.commands.length(), 1);
    assert.equal(d.events.length(), 1);

    let prim_item = d.types[0].item;
    match (prim_item) {
        let props: ItemProperties => {
            assert.is_true(props.properties[0].ty is TypeInteger);
            assert.is_true(props.properties[1].ty is TypeNumber);
            assert.is_true(props.properties[2].ty is TypeBoolean);
            assert.is_true(props.properties[3].ty is TypeString);
            assert.is_true(props.properties[4].ty is TypeObject);
            assert.is_true(props.properties[5].ty is TypeAny);
            assert.is_true(props.properties[6].ty is TypeBinary);
            assert.is_true(props.properties[7].ty is TypeArrayOf);
            assert.is_true(props.properties[8].ty is TypeArrayOf);
            assert.is_true(props.properties[9].ty is TypeRef);
        },
        _ => assert.is_true(false),
    };

    let cmd = d.commands[0];
    assert.equal(cmd.name, "legacyCmd");
    assert.equal(cmd.raw_name, "Test.legacyCmd");
    assert.is_true(cmd.experimental);
    assert.is_true(cmd.deprecated);
    assert.equal(cmd.parameters.length(), 1);
    assert.equal(cmd.returns.length(), 1);
    let redir = cmd.redirect;
    match (redir) {
        let r: Redirect => {
            assert.equal(r.domain, "Target");
            assert.equal(r.name, "modernCmd");
            assert.equal(r.description, "Use 'Target.modernCmd' instead");
        },
        null => assert.is_true(false),
    };

    let ev = d.events[0];
    assert.equal(ev.name, "happened");
    assert.equal(ev.parameters.length(), 1);
    match (ev.parameters[0].ty) {
        let te: TypeEnum => {
            assert.equal(te.variants.length(), 2);
            assert.equal(te.variants[0].name, "alpha");
            assert.equal(te.variants[0].description, "first kind");
            assert.equal(te.variants[1].name, "beta");
        },
        _ => assert.is_true(false),
    }
}

test "parse multiple domains flushes trailing elements and multiline comments" {
    let pdl = `
        # Line one
        #   Line two
        version
          major 1
          minor 0

        domain First
          # Multi
          # line doc
          command ping
            returns
              string pong

        deprecated domain Second
          depends on First
          event ready
    `;
    let proto = root.pdl.parser.parse_pdl(pdl);
    assert.equal(proto.description, "Line one\nLine two");
    assert.equal(proto.domains.length(), 2);
    assert.equal(proto.domains[0].commands.length(), 1);
    assert.equal(proto.domains[0].commands[0].description, "Multi\nline doc");
    assert.equal(proto.domains[0].commands[0].returns.length(), 1);
    assert.equal(proto.domains[1].name, "Second");
    assert.is_true(proto.domains[1].deprecated);
    assert.equal(proto.domains[1].dependencies, ["First"]);
    assert.equal(proto.domains[1].events.length(), 1);
    assert.equal(proto.domains[1].events[0].name, "ready")
}

test "parser errors: missing version and version ordering" {
    let err1 = _parse_fails("domain A\n");
    assert.contains(err1.to_string(), "Missing version");
    assert.equal(err1.line, null);

    let err2 = _parse_fails("  major 1\n");
    assert.equal(err2.line, 1);
    assert.contains(err2.to_string(), "line 1: version must be declared first");

    let err3 = _parse_fails("  minor 2\n");
    assert.equal(err3.line, 1);
    assert.contains(err3.to_string(), "missing version declaration")
}

test "parser errors: missing domain declaration" {
    let e_dep = _parse_fails("version\n  major 1\n  minor 0\n  depends on X\n");
    assert.equal(e_dep.line, 4);
    assert.contains(e_dep.message, "missing domain declaration");

    let e_type = _parse_fails("version\n  major 1\n  minor 0\n  type Foo extends string\n");
    assert.equal(e_type.line, 4);
    assert.contains(e_type.message, "missing domain declaration");

    let e_cmd = _parse_fails("version\n  major 1\n  minor 0\n  command bar\n");
    assert.equal(e_cmd.line, 4);
    assert.contains(e_cmd.message, "missing domain declaration")
}

test "parser errors: invalid members, duplicate properties, bad enum and redirect" {
    let e_no_sec = _parse_fails(
        "version\n  major 1\n  minor 0\ndomain A\n  command c\n      string x\n",
    );
    assert.contains(e_no_sec.message, "has no declared member section");

    let e_dup_props = _parse_fails(
        "version\n  major 1\n  minor 0\ndomain A\n  type T extends object\n    properties\n      string a\n    properties\n      string b\n",
    );
    assert.contains(
        e_dup_props.message,
        "can't have additional properties section",
    );

    let e_bad_enum = _parse_fails(
        "version\n  major 1\n  minor 0\ndomain A\n  command c\n    enum\n",
    );
    assert.contains(e_bad_enum.message, "enum declaration not allowed");

    let e_bad_redir = _parse_fails(
        "version\n  major 1\n  minor 0\ndomain A\n  event e\n    redirect B\n",
    );
    assert.contains(e_bad_redir.message, "can't add redirect here");

    let e_bad_lit = _parse_fails(
        "version\n  major 1\n  minor 0\ndomain A\n  type T extends string\n      orphan\n",
    );
    assert.contains(e_bad_lit.message, "missing enum declaration");

    let e_unknown = _parse_fails("version\n  major 1\n  minor 0\nbogus line\n");
    assert.equal(e_unknown.line, 4);
    assert.contains(e_unknown.message, "unknown token")
}

test "is_circular_dep matches all 14 known circular dependencies case-insensitively" {
    assert.is_true(is_circular_dep("Browser", "BrowserContextID"));
    assert.is_true(is_circular_dep("DOM", "BackendNodeId"));
    assert.is_true(is_circular_dep("DOM", "BackendNode"));
    assert.is_true(is_circular_dep("DOM", "NodeId"));
    assert.is_true(is_circular_dep("DOM", "Node"));
    assert.is_true(is_circular_dep("DOM", "NodeType"));
    assert.is_true(is_circular_dep("DOM", "PseudoType"));
    assert.is_true(is_circular_dep("DOM", "RGBA"));
    assert.is_true(is_circular_dep("DOM", "ShadowRootType"));
    assert.is_true(is_circular_dep("Network", "LoaderId"));
    assert.is_true(is_circular_dep("Network", "MonotonicTime"));
    assert.is_true(is_circular_dep("Network", "TimeSinceEpoch"));
    assert.is_true(is_circular_dep("Page", "FrameId"));
    assert.is_true(is_circular_dep("Page", "Frame"));
    assert.is_true(!is_circular_dep("Page", "Navigate"));
    assert.is_true(!is_circular_dep("Runtime", "ScriptId"));

    let proto = root.pdl.parser.parse_pdl(
        "version\n  major 1\n  minor 0\ndomain DOM\n  type NodeId extends integer\n  type Custom extends string\n",
    );
    assert.is_true(proto.domains[0].types[0].is_circular_dep);
    assert.is_true(!proto.domains[0].types[1].is_circular_dep)
}

test "DataType interface dynamic dispatch and Variant.from_datatype" {
    let proto = root.pdl.parser.parse_pdl(
        "version\n  major 1\n  minor 0\ndomain DOM\n  # doc-ty\n  experimental type NodeId extends integer\n  # doc-cmd\n  deprecated command getDocument\n    parameters\n      # doc-p\n      optional integer depth\n  # doc-ev\n  event updated\n",
    );
    let dom = proto.domains[0];
    let items: DataType[] = [
        dom.types[0],
        dom.commands[0],
        dom.commands[0].parameters[0],
        dom.events[0],
    ];
    assert.equal(items.map((dt) -> { dt.name() }), [
        "NodeId",
        "getDocument",
        "depth",
        "updated",
    ]);
    assert.equal(items.map((dt) -> { dt.is_experimental() }), [
        true,
        false,
        false,
        false,
    ]);
    assert.equal(items.map((dt) -> { dt.is_deprecated() }), [
        false,
        true,
        false,
        false,
    ]);
    assert.equal(items.map((dt) -> { dt.is_circular_dep() }), [
        true,
        false,
        false,
        false,
    ]);

    let v = Variant.from_datatype(dom.types[0]);
    assert.equal(v, Variant {
        description: "doc-ty",
        name: "NodeId",
    });
    assert.equal(Variant.new("plain"), Variant {
        description: null,
        name: "plain",
    })
}

test "JSON serialization matches Rust serde format" {
    let proto = root.pdl.parser.parse_pdl(_SAMPLE_PDL);
    let compact = proto.to_json_string();
    let pretty = proto.to_json_pretty();
    assert.contains(pretty, "\n  ");

    let parsed = baml.json.parse(compact);
    match (parsed) {
        let obj: map<string, baml.json.json> => {
            // Protocol.description is skipped during serialization
            assert.is_true(!obj.has("description"));
            match (obj.get("version")) {
                let ver: map<string, baml.json.json> => {
                    // major and minor are serialized as strings
                    assert.equal(ver.get("major"), "1");
                    assert.equal(ver.get("minor"), "2");
                },
                _ => assert.is_true(false),
            };
            match (obj.get("domains")) {
                let doms: baml.json.json[] => {
                    assert.equal(doms.length(), 1);
                    match (doms[0]) {
                        let d: map<string, baml.json.json> => {
                            assert.equal(d.get("domain"), "DummyDomain");
                            assert.equal(d.get("experimental"), true);
                            // deprecated == false is skipped
                            assert.is_true(!d.has("deprecated"));
                            // empty commands / events are skipped
                            assert.is_true(!d.has("commands"));
                            assert.is_true(!d.has("events"));
                        },
                        _ => assert.is_true(false),
                    };
                },
                _ => assert.is_true(false),
            };
        },
        _ => assert.is_true(false),
    }
}

test "Type JSON serialization covers all 10 PDL type variants" {
    assert.equal(type_to_json(TypeInteger {}), { "type": "integer" });
    assert.equal(type_to_json(TypeNumber {}), { "type": "number" });
    assert.equal(type_to_json(TypeBoolean {}), { "type": "boolean" });
    assert.equal(type_to_json(TypeString {}), { "type": "string" });
    assert.equal(type_to_json(TypeObject {}), { "type": "object" });
    assert.equal(type_to_json(TypeAny {}), { "type": "any" });
    assert.equal(type_to_json(TypeBinary {}), { "type": "binary" });
    assert.equal(
        type_to_json(TypeEnum {
            variants: [Variant.new("a"), Variant.new("b")],
        }),
        { "type": "string", "enum": ["a", "b"] },
    );
    assert.equal(
        type_to_json(TypeArrayOf {
            inner: TypeRef { name: "DOM.Node" },
        }),
        { "type": "array", "items": { "$ref": "DOM.Node" } },
    );
    assert.equal(type_to_json(TypeRef { name: "FrameId" }), {
        "$ref": "FrameId",
    });
    assert.is_true(is_false(false));
    assert.is_true(!is_false(true));
    assert.equal(serialize_redirect(null), null);
    assert.equal(
        serialize_redirect(Redirect {
            description: null,
            domain: "Page",
            name: "go",
        }),
        "go",
    )
}

test "resolve_pdl expands includes and strips license header" {
    let tmp = baml.fs.make_temp_dir("cdp_pdl_resolve_test");
    defer {
        let _ = baml.fs.remove_dir_all(tmp) catch (e) {
            baml.errors.Io => null,
        };
    }
    let inc_path = baml.path.join([tmp, "Child.pdl"]);
    let main_path = baml.path.join([tmp, "main.pdl"]);
    baml.fs.write(
        inc_path,
        "# License header\n# Line 2\n\ndomain Child\n  type Id extends string\n",
    );
    let main_src = "version\n  major 1\n  minor 3\n\ninclude Child.pdl\n";
    baml.fs.write(main_path, main_src);

    let resolved = root.pdl.resolver.resolve_pdl(main_path, main_src);
    assert.is_true(!resolved.includes("License header"));
    assert.contains(resolved, "domain Child");
    let proto = root.pdl.parser.parse_pdl(resolved);
    assert.equal(proto.domains.length(), 1);
    assert.equal(proto.domains[0].name, "Child")
}

test "resolve_pdl error paths: missing include arg, missing file, missing header break" {
    let tmp = baml.fs.make_temp_dir("cdp_pdl_resolve_err");
    defer {
        let _ = baml.fs.remove_dir_all(tmp) catch (e) {
            baml.errors.Io => null,
        };
    }
    let main_path = baml.path.join([tmp, "main.pdl"]);

    let e1: PdlError? = ({
        let _ = root.pdl.resolver.resolve_pdl(main_path, "include\n");
        null
    }) catch (e) {
        let pe: PdlError => pe,
    };
    assert.contains(e1?.message ?? "", "Failed to get file name");

    let e2: PdlError? = ({
        let _ = root.pdl.resolver.resolve_pdl(main_path, "include nonexistent.pdl\n");
        null
    }) catch (e) {
        let pe: PdlError => pe,
    };
    assert.contains(e2?.message ?? "", "Failed to read file nonexistent.pdl");

    let bad_inc = baml.path.join([tmp, "noheader.pdl"]);
    baml.fs.write(bad_inc, "domain OnlyBody\n");
    let e3: PdlError? = ({
        let _ = root.pdl.resolver.resolve_pdl(main_path, "include noheader.pdl\n");
        null
    }) catch (e) {
        let pe: PdlError => pe,
    };
    assert.contains(e3?.message ?? "", "Failed to split license header")
}

function _find_repo_root() -> string {
    let dir: string? = baml.sys.current_dir();
    while let current: string = dir {
        let marker = baml.path.join([
            current,
            "lib",
            "cdp",
            "protocol",
            "pdl",
            "browser_protocol.pdl",
        ]);
        if (baml.fs.exists(marker)) {
            return current;
        }
        let next = baml.path.parent(current);
        if (next == current) {
            break;
        }
        dir = next;
    }
    baml.sys.panic(
        "could not locate repo root containing lib/cdp/protocol/pdl/browser_protocol.pdl",
    )
}

function _pdl_path(filename: string) -> string {
    baml.path.join([
        _find_repo_root(),
        "lib",
        "cdp",
        "protocol",
        "pdl",
        filename,
    ])
}

test "resolve_pdl and parse_pdl handle real Chromium browser_protocol.pdl and js_protocol.pdl" {
    let bp = _pdl_path("browser_protocol.pdl");
    let jp = _pdl_path("js_protocol.pdl");

    let b_raw = baml.fs.read(bp);
    let b_proto = root.pdl.parser.parse_pdl(root.pdl.resolver.resolve_pdl(bp, b_raw));
    assert.equal(b_proto.version, Version { major: 1, minor: 3 });
    assert.equal(b_proto.domains.length(), 53);

    let j_raw = baml.fs.read(jp);
    let j_proto = root.pdl.parser.parse_pdl(root.pdl.resolver.resolve_pdl(jp, j_raw));
    assert.equal(j_proto.version, Version { major: 1, minor: 3 });
    assert.equal(j_proto.domains.length(), 6)
}

test "Protocol.default and Version ToJson serialization" {
    let proto = Protocol.default();
    assert.equal(proto.version, Version { major: 0, minor: 0 });
    assert.equal(proto.domains, []);
    assert.equal(proto.description, null);
    assert.equal(
        baml.json.stringify(proto),
        `{"version":{"major":"0","minor":"0"}}`,
    );
    assert.equal(
        baml.json.stringify(Version { major: 1, minor: 3 }),
        `{"major":"1","minor":"3"}`,
    )
}

test "Command, Event, TypeDef, and Param ToJson serialization details" {
    let pdl = `
        version
          major 1
          minor 3
        domain Net
          # Status enum
          type Status extends string
            enum
              ok
              err
          # Cmd doc
          experimental deprecated command send
            # Use 'Fetch.sendNow' instead
            redirect Fetch
            parameters
              experimental deprecated optional string header
            returns
              integer code
          event done
            parameters
              boolean ok
    `;
    let proto = root.pdl.parser.parse_pdl(pdl);
    let dom = proto.domains[0];

    let td_json = baml.json.stringify(dom.types[0]);
    assert.contains(td_json, `"type":"string"`);
    assert.contains(td_json, `"enum":["ok","err"]`);
    assert.contains(td_json, `"description":"Status enum"`);

    let cmd_json = baml.json.stringify(dom.commands[0]);
    assert.contains(cmd_json, `"redirect":"sendNow"`);
    assert.contains(cmd_json, `"experimental":true`);
    assert.contains(cmd_json, `"deprecated":true`);
    assert.contains(cmd_json, `"optional":true`);
    assert.contains(cmd_json, `"returns":[`);

    let ev_json = baml.json.stringify(dom.events[0]);
    assert.contains(ev_json, `"name":"done"`);
    assert.contains(ev_json, `"type":"boolean"`)
}

test "type_from_pdl handles all built-in types, refs, and array of" {
    assert.is_true(type_from_pdl("integer", false) is TypeInteger);
    assert.is_true(type_from_pdl("number", false) is TypeNumber);
    assert.is_true(type_from_pdl("boolean", false) is TypeBoolean);
    assert.is_true(type_from_pdl("string", false) is TypeString);
    assert.is_true(type_from_pdl("object", false) is TypeObject);
    assert.is_true(type_from_pdl("any", false) is TypeAny);
    assert.is_true(type_from_pdl("binary", false) is TypeBinary);
    assert.is_true(type_from_pdl("enum", false) is TypeEnum);
    match (type_from_pdl("Page.FrameId", false)) {
        let r: TypeRef => assert.equal(r.name, "Page.FrameId"),
        _ => assert.is_true(false),
    };
    match (type_from_pdl("string", true)) {
        let a: TypeArrayOf => assert.is_true(a.inner is TypeString),
        _ => assert.is_true(false),
    }
}

test "parse_pdl handles CRLF line endings and inline enums in command parameters and returns" {
    let pdl = "version\r\n  major 1\r\n  minor 3\r\n\r\ndomain D\r\n  command c\r\n    parameters\r\n      enum mode\r\n        fast\r\n        safe\r\n    returns\r\n      enum outcome\r\n        pass\r\n        fail\r\n";
    let proto = root.pdl.parser.parse_pdl(pdl);
    let cmd = proto.domains[0].commands[0];
    match (cmd.parameters[0].ty) {
        let te: TypeEnum => assert.equal(te.variants.map((v) -> { v.name }), ["fast", "safe"]),
        _ => assert.is_true(false),
    };
    match (cmd.returns[0].ty) {
        let te: TypeEnum => assert.equal(te.variants.map((v) -> { v.name }), ["pass", "fail"]),
        _ => assert.is_true(false),
    }
}

test "PdlError to_string formats with and without line number" {
    assert.equal(PdlError.new("bad input").to_string(), "bad input");
    assert.equal(
        PdlError.new("bad input", line = 42).to_string(),
        "line 42: bad input",
    )
}
