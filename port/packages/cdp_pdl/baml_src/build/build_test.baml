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

test "case conversion: to_snake_case matches heck" {
    assert.equal(to_snake_case("DOM"), "dom");
    assert.equal(to_snake_case("CSS"), "css");
    assert.equal(to_snake_case("IO"), "io");
    assert.equal(to_snake_case("RGBA"), "rgba");
    assert.equal(to_snake_case("CSSStyleSheet"), "css_style_sheet");
    assert.equal(to_snake_case("DOMStorage"), "dom_storage");
    assert.equal(
        to_snake_case("HeadlessExperimental"),
        "headless_experimental",
    );
    assert.equal(to_snake_case("frameId"), "frame_id");
    assert.equal(to_snake_case("base64Encoded"), "base64_encoded");
    assert.equal(
        to_snake_case("strict-origin-when-cross-origin"),
        "strict_origin_when_cross_origin",
    );
    assert.equal(to_snake_case("text/html"), "text_html");
    assert.equal(to_snake_case("HTMLParser"), "html_parser");
    assert.equal(to_snake_case(""), "")
}

test "case conversion: to_upper_camel_case matches heck" {
    assert.equal(to_upper_camel_case("DOM"), "Dom");
    assert.equal(to_upper_camel_case("CSSRule"), "CssRule");
    assert.equal(
        to_upper_camel_case("headless_experimental"),
        "HeadlessExperimental",
    );
    assert.equal(to_upper_camel_case("strict-origin"), "StrictOrigin");
    assert.equal(
        to_upper_camel_case("booleanOrUndefined"),
        "BooleanOrUndefined",
    );
    assert.equal(to_upper_camel_case("base64Encoded"), "Base64Encoded");
    assert.equal(to_upper_camel_case("text/html"), "TextHtml");
    assert.equal(to_upper_camel_case(""), "")
}

test "quote_string_literal escapes special characters" {
    assert.equal(quote_string_literal(`a"b\\c`), `"a\\"b\\\\c"`);
    assert.equal(
        quote_string_literal("line1\nline2\t!"),
        `"line1\\nline2\\t!"`,
    )
}

test "Rust identifier escaping and subenum_name" {
    assert.equal(generate_field_name("type"), "r#type");
    assert.equal(generate_field_name("mod"), "r#mod");
    assert.equal(generate_field_name("override"), "r#override");
    assert.equal(generate_field_name("frameId"), "frame_id");

    assert.equal(generate_enum_field_name("Self"), "KSelf");
    assert.equal(
        generate_enum_field_name("booleanOrUndefined"),
        "BooleanOrUndefined",
    );
    assert.equal(subenum_name("ConsoleMessage", "type"), "ConsoleMessageType");
    assert.equal(subenum_name("Parent", "Self"), "ParentKSelf")
}

test "BAML identifier escaping handles keywords and leading digits" {
    assert.equal(generate_baml_field_name("type"), "type_");
    assert.equal(generate_baml_field_name("match"), "match_");
    assert.equal(generate_baml_field_name("in"), "in_");
    assert.equal(generate_baml_field_name("extends"), "extends_");
    assert.equal(generate_baml_field_name("generator"), "generator_");
    assert.equal(generate_baml_field_name("self"), "self_");
    assert.equal(generate_baml_field_name("2g"), "_2g");
    assert.equal(generate_baml_field_name("frameId"), "frame_id");
    assert.equal(generate_baml_field_name("url"), "url")
}

test "build constants CHROMIUM_BASE and V8_BASE" {
    assert.equal(
        CHROMIUM_BASE,
        "https://chromium.googlesource.com/chromium/src",
    );
    assert.equal(V8_BASE, "https://chromium.googlesource.com/v8/v8")
}

test "DomainDatatype helpers, ordering, ident names, and doc URLs" {
    let proto = root.pdl.parser.parse_pdl(`
        version
          major 1
          minor 3
        domain Page
          # A frame id
          type FrameId extends string
          # Enum kind
          type Kind extends string
            enum
              a
              b
          # Navigate page
          command navigate
            parameters
              string url
          # Load fired
          event loadEventFired
            parameters
              number timestamp
    `);
    let dom = proto.domains[0];
    let dts = domain_datatypes(dom);
    assert.equal(dts.length(), 4);
    assert.is_true(datatype_is_type(dts[0]));
    assert.is_true(datatype_is_type(dts[1]));
    assert.is_true(datatype_is_command(dts[2]));
    assert.is_true(datatype_is_event(dts[3]));

    assert.equal(datatype_ident_name(dts[0]), "FrameId");
    assert.equal(datatype_ident_name(dts[2]), "NavigateParams");
    assert.equal(datatype_ident_name(dts[3]), "EventLoadEventFired");

    assert.contains(
        datatype_description_tokens(dts[0], "Page"),
        "https://chromedevtools.github.io/devtools-protocol/tot/Page/#type-FrameId",
    );
    assert.contains(
        datatype_description_tokens(dts[2], "Page"),
        "https://chromedevtools.github.io/devtools-protocol/tot/Page/#method-navigate",
    );
    assert.contains(
        datatype_description_tokens(dts[3], "Page"),
        "https://chromedevtools.github.io/devtools-protocol/tot/Page/#event-loadEventFired",
    );
    assert.not_null(datatype_as_enum(dts[1]));
    assert.equal(datatype_as_enum(dts[0]), null);
    assert.equal(datatype_params(dts[2]).length(), 1)
}

test "FieldType and FieldDefinition metadata across SerdeSupport modes" {
    let ft_plain = FieldType.new("String");
    assert.equal(ft_plain.to_rust_type(), "String");
    assert.equal(ft_plain.param_type_def(), "impl Into<String>");
    assert.equal(ft_plain.builder_type(), "String");

    let ft_box = FieldType.new_box("Node");
    assert.equal(ft_box.to_rust_type(), "Box<Node>");

    let ft_vec = FieldType.new_vec("i64");
    assert.equal(ft_vec.to_rust_type(), "Vec<i64>");
    assert.equal(ft_vec.param_type_def(), "Vec<i64>");
    assert.equal(ft_vec.builder_type(), "Vec<i64>");

    let p = root.pdl.Param {
        description: "The kind",
        experimental: false,
        deprecated: true,
        optional: true,
        ty: root.pdl.TypeRef { name: "Kind" },
        name: "itemKind",
        raw_name: "Test.itemKind",
        is_circular_dep: false,
    };
    let fd = FieldDefinition {
        name: "itemKind",
        name_ident: "item_kind",
        ty: FieldType.new("Kind"),
        optional: true,
        deprecated: true,
        is_enum: true,
        serde_skip: false,
    };

    let meta_default = fd.generate_meta(SerdeDefault {}, p);
    assert.contains(meta_default, `#[doc = "The kind"]`);
    assert.contains(meta_default, "#[deprecated]");
    assert.contains(meta_default, `#[serde(rename = "itemKind")]`);
    assert.contains(
        meta_default,
        `#[serde(skip_serializing_if = "Option::is_none")]`,
    );
    assert.contains(meta_default, "deserialize_from_str_optional");
    assert.contains(meta_default, "pub item_kind: Option<Kind>");

    let meta_feat = fd.generate_meta(serde_with_feature("my-serde"), p);
    assert.contains(
        meta_feat,
        `#[cfg_attr(feature = "my-serde", serde(skip_serializing_if = "Option::is_none"))]`,
    );

    let meta_none = fd.generate_meta(SerdeNone {}, p);
    assert.is_true(!meta_none.includes("skip_serializing_if"));

    let fd_skip = FieldDefinition {
        ...fd,
        serde_skip: true,
    };
    assert.contains(fd_skip.generate_meta(SerdeDefault {}, p), "#[serde(skip)]")
}

test "Builder generates constructors, From<T>, vec setters, and build methods" {
    // 1 mandatory String field + 1 optional vec field
    let b = Builder.new("NavigateParams");
    let f1 = FieldDefinition {
        name: "url",
        name_ident: "url",
        ty: FieldType.new("String"),
        optional: false,
        deprecated: false,
        is_enum: false,
        serde_skip: false,
    };
    let f2 = FieldDefinition {
        name: "headers",
        name_ident: "headers",
        ty: FieldType.new_vec("String"),
        optional: true,
        deprecated: false,
        is_enum: false,
        serde_skip: false,
    };
    b.fields.push(BuilderField {
        meta_tokens: f1.field_definition(),
        def: f1,
    });
    b.fields.push(BuilderField {
        meta_tokens: f2.field_definition(),
        def: f2,
    });
    assert.is_true(b.has_mandatory_types());

    let impl_code = b.generate_impl();
    assert.contains(impl_code, "pub fn new(url: impl Into<String>) -> Self");
    assert.contains(
        impl_code,
        "impl<T: Into<String>> From<T> for NavigateParams",
    );
    assert.contains(
        impl_code,
        "pub fn header(mut self, header: impl Into<String>) -> Self",
    );
    assert.contains(
        impl_code,
        "pub fn headers<I, S>(mut self, headers: I) -> Self",
    );
    assert.contains(
        impl_code,
        "pub fn build(self) -> Result<NavigateParams, String>",
    );

    // Optional-only builder returns Self directly (not Result)
    let opt_b = Builder.new("OptOnly");
    let f_opt = FieldDefinition {
        name: "flag",
        name_ident: "flag",
        ty: FieldType.new("bool"),
        optional: true,
        deprecated: false,
        is_enum: false,
        serde_skip: false,
    };
    opt_b.fields.push(BuilderField {
        meta_tokens: f_opt.field_definition(),
        def: f_opt,
    });
    assert.is_true(!opt_b.has_mandatory_types());
    let opt_impl = opt_b.generate_impl();
    assert.is_true(!opt_impl.includes("pub fn new("));
    assert.contains(opt_impl, "pub fn build(self) -> OptOnly")
}

test "Builder omits new() when >4 mandatory fields and boxes recursive fields" {
    let b = Builder.new("BigStruct");
    for (let n in ["a", "b", "c", "d", "e"]) {
        let f = FieldDefinition {
            name: n,
            name_ident: n,
            ty: if (n == "e") {
                FieldType.new_box("BigStruct")
            } else {
                FieldType.new("i64")
            },
            optional: false,
            deprecated: false,
            is_enum: false,
            serde_skip: false,
        };
        b.fields.push(BuilderField {
            meta_tokens: f.field_definition(),
            def: f,
        });
    }
    let code = b.generate_impl();
    assert.is_true(!code.includes("pub fn new("));
    assert.contains(code, "e: Box::new(self.e.ok_or_else")
}

test "EventBuilder generates boxed and unboxed CdpEvent variants and consume_event!" {
    let proto = root.pdl.parser.parse_pdl(`
        version
          major 1
          minor 3
        domain Page
          event small
          deprecated event huge
    `);
    let dom = proto.domains[0];
    let e1 = EventType {
        protocol_mod: "browser_protocol",
        domain: dom,
        inner: dom.events[0],
        needs_box: false,
    };
    let e2 = EventType {
        protocol_mod: "browser_protocol",
        domain: dom,
        inner: dom.events[1],
        needs_box: true,
    };
    assert.equal(e1.ty_ident(), "EventSmall");
    assert.equal(e1.var_ident(), "PageSmall");
    assert.equal(
        e1.ty_qualifier(),
        "super::browser_protocol::page::EventSmall",
    );

    let code = EventBuilder.new([e1, e2]).build();
    assert.contains(code, "pub struct CdpEventMessage");
    assert.contains(code, "pub enum CdpEvent");
    assert.contains(code, "PageSmall(super::browser_protocol::page::EventSmall)");
    assert.contains(
        code,
        "PageHuge(Box<super::browser_protocol::page::EventHuge>)",
    );
    assert.contains(code, "#[deprecated]");
    assert.contains(code, "macro_rules! consume_event")
}

test "transitive_domain_closure follows depends on and cross-domain Refs" {
    let p1 = root.pdl.parser.parse_pdl(`
        version
          major 1
          minor 0
        domain A
          depends on B
          command go
            parameters
              C.Item item
        domain B
          type Helper extends string
        domain C
          type Item extends object
            properties
              array of D.Leaf leaves
        domain D
          type Leaf extends string
        domain Unrelated
          type Ignored extends string
    `);
    let closure = transitive_domain_closure([p1], { "A": true });
    assert.is_true(closure.has("A"));
    assert.is_true(closure.has("B"));
    assert.is_true(closure.has("C"));
    assert.is_true(closure.has("D"));
    assert.is_true(!closure.has("Unrelated"))
}

test "Generator produces wrapper structs, Borrow<str>, recursive Box, cross-pdl refs, and Runtime.evaluate fixup" {
    let tmp = baml.fs.make_temp_dir("cdp_pdl_rust_gen");
    defer {
        let _ = baml.fs.remove_dir_all(tmp) catch (e) {
            baml.errors.Io => null,
        };
    }
    let js_path = baml.path.join([tmp, "js_protocol.pdl"]);
    let br_path = baml.path.join([tmp, "browser_protocol.pdl"]);
    baml.fs.write(js_path, `
        version
          major 1
          minor 3
        domain Runtime
          type ScriptId extends string
          type UniqueId extends integer
          command evaluate
            parameters
              string expression
            returns
              string result
    `);
    baml.fs.write(br_path, `
        version
          major 1
          minor 3
        domain DOM
          type Node extends object
            properties
              integer nodeId
              optional Node parent
              optional array of Node children
              optional Runtime.ScriptId scriptId
          experimental command expCmd
          deprecated command oldCmd
          deprecated command allowedOldCmd
          event nodeChanged
            parameters
              Node node
    `);

    let out_dir = baml.path.join([tmp, "out"]);
    baml.fs.mkdir(out_dir, baml.fs.MkdirOptions { recursive: true });

    let gen = Generator.default()
        .out_dir(out_dir)
        .target_mod("custom_cdp")
        .experimental(false)
        .deprecated(false)
        .allowed_deprecated_type("allowedOldCmd");
    gen.compile_pdls([js_path, br_path]);

    let generated = baml.fs.read(baml.path.join([out_dir, "custom_cdp.rs"]));
    // String wrapper + Borrow<str> for *Id
    assert.contains(generated, "pub struct ScriptId(String);");
    assert.contains(generated, "impl std::borrow::Borrow<str> for ScriptId");
    // Integer wrapper with Copy
    assert.contains(generated, "#[derive(Eq, Copy, Hash)]");
    assert.contains(generated, "pub struct UniqueId(i64);");
    // Recursive Box<Node>
    assert.contains(generated, "pub parent: Option<Box<Node>>");
    // Recursive Vec<Node> is not boxed
    assert.contains(generated, "pub children: Option<Vec<Node>>");
    // Cross-pdl ref
    assert.contains(generated, "super::super::js_protocol::runtime::ScriptId");
    // Runtime.evaluate fixup
    assert.contains(generated, "pub eval_as_function_fallback: Option<bool>");
    // Filtering: expCmd & oldCmd excluded, allowedOldCmd included
    assert.is_true(!generated.includes("pub struct ExpCmdParams"));
    assert.is_true(!generated.includes("pub struct OldCmdParams"));
    assert.contains(generated, "pub struct AllowedOldCmdParams")
}

test "Generator compiles real Chromium browser_protocol.pdl + js_protocol.pdl with Bombadil domains" {
    let gen = Generator.default()
        .experimental(true)
        .deprecated(false)
        .allowed_deprecated_type("emulateNetworkConditions")
        .only_domains(BOMBADIL_DOMAINS);
    let rust_code = gen.compile_pdls_to_string([
        _pdl_path("js_protocol.pdl"),
        _pdl_path("browser_protocol.pdl"),
    ]);
    assert.equal(gen.domains.length(), 15);
    assert.contains(rust_code, "pub mod js_protocol");
    assert.contains(rust_code, "pub mod browser_protocol");
    assert.contains(rust_code, "pub mod events");
    assert.contains(rust_code, "pub struct NavigateParams");
    assert.contains(rust_code, "pub struct EvaluateParams");
    assert.contains(rust_code, "pub struct CdpEventMessage");
    assert.contains(rust_code, "pub struct EmulateNetworkConditionsParams")
}

test "BamlGenerator generates valid BAML domain files, string-union enums, and CdpEventMessage" {
    let pdl = `
        version
          major 1
          minor 3
        domain Sample
          # Status values
          type Status extends string
            enum
              ok
              not-found
              Self
          type ItemId extends string
          type Entry extends object
            properties
              ItemId itemId
              string type
              optional Status status
              enum kind
                fast
                slow
              optional binary payload
          command fetchItem
            parameters
              ItemId itemId
              optional boolean useCache
            returns
              Entry entry
          event itemUpdated
            parameters
              ItemId itemId
    `;
    let files = root.generate_baml_from_pdl(pdl, protocol_name = "demo");
    assert.equal(files.length(), 3);
    assert.is_true(files.has("lib.baml"));
    assert.is_true(files.has("demo/demo.baml"));
    assert.is_true(files.has("demo/sample/sample.baml"));

    let ver_file = files.get("demo/demo.baml") ?? "";
    assert.contains(ver_file, `const VERSION: string = "1.3";`);

    let dom_file = files.get("demo/sample/sample.baml") ?? "";
    assert.contains(dom_file, `type Status = "ok" | "not-found" | "Self";`);
    assert.contains(dom_file, "type ItemId = string;");
    assert.contains(dom_file, `type EntryKind = "fast" | "slow";`);
    assert.contains(dom_file, `item_id: ItemId @json.rename("itemId"),`);
    assert.contains(dom_file, `type_: string @json.rename("type"),`);
    assert.contains(dom_file, "payload: cdp_types.Binary?,");
    assert.contains(dom_file, "@@json.omit_nulls");
    assert.contains(dom_file, "implements cdp_types.Method");
    assert.contains(dom_file, "implements cdp_types.MethodType");
    assert.contains(dom_file, "implements cdp_types.Command");
    assert.contains(dom_file, "type Response = FetchItemReturns;");
    assert.contains(dom_file, "class EventItemUpdated");

    let lib_file = files.get("lib.baml") ?? "";
    assert.contains(lib_file, "type CdpEvent =");
    assert.contains(lib_file, "root.demo.sample.EventItemUpdated");
    assert.contains(lib_file, "class CdpEventMessage");
    assert.contains(
        lib_file,
        `"Sample.itemUpdated" => baml.json.to<root.demo.sample.EventItemUpdated>(params),`,
    )
}

test "generate_baml_protocol generates all 18 files from real Chromium PDLs" {
    let files = root.generate_baml_protocol(
        _pdl_path("browser_protocol.pdl"),
        _pdl_path("js_protocol.pdl"),
    );
    // 1 lib.baml + 2 protocol version files + 15 Bombadil transitive domains = 18 files
    assert.equal(files.length(), 18);
    assert.is_true(files.has("lib.baml"));
    assert.is_true(files.has("js_protocol/js_protocol.baml"));
    assert.is_true(files.has("js_protocol/debugger/debugger.baml"));
    assert.is_true(files.has("js_protocol/runtime/runtime.baml"));
    assert.is_true(files.has("browser_protocol/browser_protocol.baml"));
    assert.is_true(files.has("browser_protocol/page/page.baml"));
    assert.is_true(files.has("browser_protocol/network/network.baml"));
    assert.is_true(files.has("browser_protocol/dom/dom.baml"));
    assert.is_true(files.has("browser_protocol/target/target.baml"));

    let page_code = files.get("browser_protocol/page/page.baml") ?? "";
    assert.contains(page_code, "class NavigateParams");
    assert.contains(page_code, "class NavigateReturns");
    assert.contains(page_code, "class EventLifecycleEvent");
    assert.contains(page_code, "root.browser_protocol.network.LoaderId");

    let lib_code = files.get("lib.baml") ?? "";
    assert.contains(
        lib_code,
        `"Page.lifecycleEvent" => baml.json.to<root.browser_protocol.page.EventLifecycleEvent>(params),`,
    );
    assert.contains(
        lib_code,
        `"Runtime.consoleAPICalled" => baml.json.to<root.js_protocol.runtime.EventConsoleApiCalled>(params),`,
    )
}

test "generate_baml_protocol_single_file and write_baml_protocol work end-to-end" {
    let browser_pdl = _pdl_path("browser_protocol.pdl");
    let js_pdl = _pdl_path("js_protocol.pdl");
    let single = root.generate_baml_protocol_single_file(browser_pdl, js_pdl, only_domains = [
        "Performance",
    ]);
    assert.contains(single, "class PerformanceEnableParams");
    assert.contains(single, "class PerformanceGetMetricsReturns");
    assert.contains(single, "class PerformanceEventMetrics");
    assert.contains(single, "class CdpEventMessage");

    let tmp = baml.fs.make_temp_dir("cdp_pdl_baml_write");
    defer {
        let _ = baml.fs.remove_dir_all(tmp) catch (e) {
            baml.errors.Io => null,
        };
    }
    let written =
        root.write_baml_protocol(browser_pdl, js_pdl, tmp, only_domains = ["Performance"]);
    assert.is_true(written.length() >= 3);
    for (let f in written) {
        assert.is_true(baml.fs.exists(f));
    }
}

test "SerdeSupport variants render imports, derives, attributes, and enum variants" {
    assert.equal(serde_imports(SerdeNone {}), "");
    assert.contains(serde_imports(SerdeDefault {}), "Serialize, Deserialize");
    assert.contains(
        serde_imports(serde_with_feature("serde-feat")),
        `#[cfg(feature = "serde-feat")]`,
    );

    assert.equal(serde_import_deserialize(SerdeNone {}), "");
    assert.contains(
        serde_import_deserialize(SerdeDefault {}),
        "use serde::Deserialize;",
    );
    assert.contains(
        serde_import_deserialize(serde_with_feature("f")),
        `#[cfg(feature = "f")]`,
    );

    assert.equal(serde_derives(SerdeNone {}), "");
    assert.contains(
        serde_derives(SerdeDefault {}),
        "#[derive(Serialize, Deserialize)]",
    );
    assert.contains(
        serde_derives(serde_with_feature("f")),
        `#[cfg_attr(feature = "f", derive(Serialize, Deserialize))]`,
    );

    assert.equal(serde_vec_field_attr(SerdeNone {}), "");
    assert.contains(serde_vec_field_attr(SerdeDefault {}), "Vec::is_empty");
    assert.contains(
        serde_vec_field_attr(serde_with_feature("f")),
        `#[cfg_attr(feature = "f", serde(skip_serializing_if = "Vec::is_empty"))]`,
    );

    assert.contains(serde_enum_de_with(false), "deserialize_from_str");
    assert.is_true(!serde_enum_de_with(false).includes("optional"));
    assert.contains(serde_enum_de_with(true), "deserialize_from_str_optional");

    let v = root.pdl.Variant {
        description: "Variant doc",
        name: "no-referrer",
    };
    let rendered = serde_variant(SerdeDefault {}, v);
    assert.contains(rendered, `#[doc = "Variant doc"]`);
    assert.contains(rendered, `#[serde(rename = "no-referrer")]`);
    assert.contains(rendered, "NoReferrer")
}

test "Generator.generate_enum emits AsRef<str> and multi-case FromStr arms" {
    let gen = Generator.default();
    let ident = root.pdl.Variant {
        description: "Kind enum",
        name: "Test.MyKind",
    };
    let vars = [
        root.pdl.Variant.new("booleanOrUndefined"),
        root.pdl.Variant.new("Self"),
        root.pdl.Variant.new("xml"),
    ];
    let code = gen.generate_enum(ident, vars);
    assert.contains(code, "pub enum MyKind");
    assert.contains(code, "BooleanOrUndefined");
    assert.contains(code, "KSelf");
    assert.contains(code, "Xml");
    assert.contains(code, `impl AsRef<str> for MyKind`);
    assert.contains(code, `impl ::std::str::FromStr for MyKind`);
    assert.contains(
        code,
        `"booleanOrUndefined" | "BooleanOrUndefined" | "booleanorundefined" => Ok(MyKind::BooleanOrUndefined),`,
    );
    assert.contains(code, `"Self" | "KSelf" | "self" => Ok(MyKind::KSelf),`);
    assert.contains(code, `"xml" | "Xml" => Ok(MyKind::Xml),`)
}

test "Builder non-plural Vec field creates singular + pluralized setters" {
    let b = Builder.new("Batch");
    let f = FieldDefinition {
        name: "data",
        name_ident: "data",
        ty: FieldType.new_vec("String"),
        optional: false,
        deprecated: false,
        is_enum: false,
        serde_skip: false,
    };
    b.fields.push(BuilderField {
        meta_tokens: f.field_definition(),
        def: f,
    });
    let code = b.generate_impl();
    assert.contains(
        code,
        "pub fn data(mut self, data: impl Into<String>) -> Self",
    );
    assert.contains(code, "pub fn datas<I, S>(mut self, datas: I) -> Self")
}

test "Builder with zero fields emits empty impl string" {
    let b = Builder.new("Empty");
    assert.is_true(!b.has_mandatory_types());
    assert.equal(b.generate_impl(), "")
}

test "BamlGenerator handles cross-domain refs, empty commands, arrays, and deduplicated enum variants" {
    let p1 = root.pdl.parser.parse_pdl(`
        version
          major 1
          minor 3
        domain Alpha
          type AlphaId extends string
          type DupEnum extends string
            enum
              one
              one
              two
          type EmptyEnum extends string
            enum
          command enable
    `);
    let p2 = root.pdl.parser.parse_pdl(`
        version
          major 1
          minor 3
        domain Beta
          depends on Alpha
          command run
            parameters
              array of Alpha.AlphaId ids
              optional object extra
              any rawVal
            returns
              number score
    `);
    let gen = BamlGenerator.default();
    let files = gen.generate_files_from_protocols([p1, p2], ["proto_a", "proto_b"]);
    assert.equal(files.length(), 5);

    let alpha = files.get("proto_a/alpha/alpha.baml") ?? "";
    assert.contains(alpha, `type DupEnum = "one" | "two";`);
    assert.contains(alpha, "type EmptyEnum = string;");
    assert.contains(alpha, "class EnableParams");
    assert.contains(alpha, "class EnableReturns {}");

    let beta = files.get("proto_b/beta/beta.baml") ?? "";
    assert.contains(beta, "ids: root.proto_a.alpha.AlphaId[],");
    assert.contains(beta, "extra: baml.json.json,");
    assert.contains(beta, `raw_val: baml.json.json @json.rename("rawVal"),`);
    assert.contains(beta, "score: float,")
}

test "BamlGenerator filters experimental and deprecated domains, types, commands, events, and fields" {
    let pdl = `
        version
          major 1
          minor 3
        experimental domain ExpDom
          command hidden
        deprecated domain DepDom
          command hidden2
        domain Main
          experimental type ExpType extends string
          deprecated type DepType extends string
          type StableType extends object
            properties
              string keep
              experimental optional string dropExp
              deprecated optional string dropDep
          experimental event expEv
          deprecated event depEv
          event stableEv
    `;
    let files = root.generate_baml_from_pdl(pdl, experimental = false, deprecated = false);
    assert.is_true(!files.has("protocol/exp_dom/exp_dom.baml"));
    assert.is_true(!files.has("protocol/dep_dom/dep_dom.baml"));
    let main = files.get("protocol/main/main.baml") ?? "";
    assert.is_true(!main.includes("ExpType"));
    assert.is_true(!main.includes("DepType"));
    assert.is_true(!main.includes("drop_exp"));
    assert.is_true(!main.includes("drop_dep"));
    assert.contains(main, "keep: string,");
    assert.is_true(!main.includes("EventExpEv"));
    assert.is_true(!main.includes("EventDepEv"));
    assert.contains(main, "class EventStableEv")
}

test "BamlGenerator.bombadil_defaults configures Bombadil domain subset" {
    let gen = BamlGenerator.bombadil_defaults();
    assert.is_true(gen.with_experimental);
    assert.is_true(!gen.with_deprecated);
    assert.is_true(gen.allowed_deprecated_types.has("emulateNetworkConditions"));
    assert.equal(BOMBADIL_DOMAINS.length(), 11)
}
