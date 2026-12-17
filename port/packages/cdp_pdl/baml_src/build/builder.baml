/// Holds a rendered Rust field meta+definition alongside its structured `FieldDefinition`.
class BuilderField {
    meta_tokens: string,
    def: FieldDefinition,
}

/// Rust struct & fluent builder code generator (ports `cdp_pdl::build::builder::Builder`).
class Builder {
    fields: BuilderField[],
    name: string,

    function new(name: string) -> Self {
        Builder {
            fields: [],
            name: name,
        }
    }

    function mandatory(self) -> FieldDefinition[] {
        self.fields.filter((f) -> { !f.def.optional }).map((f) -> {
            f.def
        })
    }

    function has_mandatory_types(self) -> bool {
        self.mandatory().length() > 0
    }

    function generate_struct_def(self) -> string {
        let body = self.fields.map((f) -> { f.meta_tokens }).join(",\n");
        `pub struct ${self.name} {\n${body}\n}\n`
    }

    function _generate_ctor_impls(self, mandatory_fields: FieldDefinition[]) -> string {
        let chunks: string[] = [];
        let optional_names = self.fields.filter((f) -> { f.def.optional }).map((f) -> {
            `${f.def.name_ident}: None`
        });

        if (mandatory_fields && mandatory_fields.length() <= 4) {
            let param_list = mandatory_fields
                .map((f) -> { `${f.name_ident}: ${f.ty.param_type_def()}` })
                .join(", ");
            let assigns = mandatory_fields.map((f) -> {
                if (f.ty.is_vec) {
                    f.name_ident
                } else if (f.ty.needs_box) {
                    `${f.name_ident}: Box::new(${f.name_ident}.into())`
                } else {
                    `${f.name_ident}: ${f.name_ident}.into()`
                }
            });
            let all_assigns = [...assigns, ...optional_names].join(", ");
            chunks.push(
                `impl ${self.name} {\n    pub fn new(${param_list}) -> Self {\n        Self { ${all_assigns} }\n    }\n}\n`,
            );
        }

        if (mandatory_fields.length() == 1) {
            let f = mandatory_fields[0];
            if (!f.ty.is_vec && f.ty.ty == "String") {
                chunks.push(
                    `impl<T: Into<String>> From<T> for ${self.name} {\n    fn from(url: T) -> Self {\n        ${self.name}::new(url)\n    }\n}\n`,
                );
            }
        }
        chunks.join("\n")
    }

    function _generate_setter(self, field: FieldDefinition) -> string {
        let field_name = field.name_ident;
        if (field.ty.is_vec) {
            let ty = field.ty.ty;
            let s = to_snake_case(field_name);
            let pair: (string, string) = if (s.ends_with("s")) {
                (field_name, generate_field_name(s.slice(0, s.length() - 1)))
            } else {
                (`${s}s`, field_name)
            };
            let iter_setter = pair.0;
            let single_setter = pair.1;
            return `
                pub fn ${single_setter}(mut self, ${single_setter}: impl Into<${ty}>) -> Self {
                    let v = self.${field_name}.get_or_insert(Vec::new());
                    v.push(${single_setter}.into());
                    self
                }

                pub fn ${iter_setter}<I, S>(mut self, ${iter_setter}: I) -> Self
                where
                    I: IntoIterator<Item = S>,
                    S: Into<${ty}>,
                {
                    let v = self.${field_name}.get_or_insert(Vec::new());
                    for val in ${iter_setter} {
                        v.push(val.into());
                    }
                    self
                }
            `;
        }
        let ty_param = field.ty.param_type_def();
        `
            pub fn ${field_name}(mut self, ${field_name}: ${ty_param}) -> Self {
                self.${field_name} = Some(${field_name}.into());
                self
            }
        `
    }

    function _generate_build_assign(self, field: FieldDefinition) -> string {
        let field_name = field.name_ident;
        if (field.optional) {
            if (field.ty.needs_box) {
                `${field_name}: self.${field_name}.map(Box::new),`
            } else {
                `${field_name}: self.${field_name},`
            }
        } else if (field.ty.needs_box) {
            `${field_name}: Box::new(self.${field_name}.ok_or_else(|| std::stringify!("Field \`{}\` is mandatory.", std::stringify!(${field_name})))?),`
        } else {
            `${field_name}: self.${field_name}.ok_or_else(|| format!("Field \`{}\` is mandatory.", std::stringify!(${field_name})))?,`
        }
    }

    function generate_impl(self) -> string {
        if (!self.fields) {
            return "";
        }

        let mandatory_fields = self.mandatory();
        let ctor_impls = self._generate_ctor_impls(mandatory_fields);
        let builder_name = `${self.name}Builder`;

        let builder_type_defs = self.fields
            .map((f) -> {
                `    ${f.def.name_ident}: Option<${f.def.ty.builder_type()}>,`
            })
            .join("\n");
        let setters = self.fields
            .map((f) -> { self._generate_setter(f.def) })
            .join("\n");
        let build_assigns = self.fields
            .map((f) -> { `        ${self._generate_build_assign(f.def)}` })
            .join("\n");

        let build_fn = if (!mandatory_fields) {
            `    pub fn build(self) -> ${self.name} {\n        ${self.name} {\n${build_assigns}\n        }\n    }`
        } else {
            `    pub fn build(self) -> Result<${self.name}, String> {\n        Ok(${self.name} {\n${build_assigns}\n        })\n    }`
        };

        `
            ${ctor_impls}impl ${self.name} {
                pub fn builder() -> ${builder_name} {
                    ${builder_name}::default()
                }
            }

            #[derive(Default, Clone)]
            pub struct ${builder_name} {
            ${builder_type_defs}
            }

            impl ${builder_name} {
            ${setters}
            ${build_fn}
            }
        `
    }
}
