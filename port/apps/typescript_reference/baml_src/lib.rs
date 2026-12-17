use baml_typescript_reference::{
    BamlStr, Throws, impls,
    root::{
        DtsParseError, DtsSemanticError, DtsUnsupportedError, ParseDtsError,
        ParsedDeclaration, ParsedModule, Reexport,
    },
};
use oxc::{
    allocator::{
        self, Allocator, CloneIn, HashMap, Vec as OxcVec, hash_set::HashSet,
    },
    ast::ast,
    codegen::{self, Codegen, Gen},
    parser::Parser,
    semantic::SemanticBuilder,
    span::{GetSpan, SourceType},
};
use oxc_str::Ident;
use oxc_traverse::{Traverse, traverse_mut};

baml_typescript_reference::link!(pub struct Package);

// <baml> Written by baml. Edits in here are replaced.
// </baml>

impl impls::root::Namespace for Package {
    fn parse_dts(
        source_text: BamlStr,
    ) -> Result<ParsedModule, Throws<ParseDtsError>> {
        parse_dts_impl(&source_text)
    }
}

fn parse_dts_impl(
    source_text: &str,
) -> Result<ParsedModule, Throws<ParseDtsError>> {
    let allocator = Allocator::default();
    let parser = Parser::new(&allocator, source_text, SourceType::d_ts());
    let parsed = parser.parse();
    if parsed.panicked {
        let diagnostics =
            parsed.errors.iter().map(|e| e.to_string().into()).collect();
        return Err(DtsParseError { diagnostics }.into());
    }
    let mut program = parsed.program;

    let semantic = SemanticBuilder::new()
        .with_check_syntax_error(true)
        .build(&program);
    if !semantic.errors.is_empty() {
        let diagnostics = semantic
            .errors
            .iter()
            .map(|e| e.to_string().into())
            .collect();
        return Err(DtsSemanticError { diagnostics }.into());
    }
    let scoping = semantic.semantic.into_scoping();

    let comments = HashMap::from_iter_in(
        program
            .comments
            .iter()
            .filter(|comment| comment.is_leading())
            .map(|comment| (comment.attached_to, *comment)),
        &allocator,
    );

    let mut traverser = Traverser {
        comments,
        ..Traverser::new(&allocator)
    };
    traverse_mut(&mut traverser, &allocator, &mut program, scoping, ());

    if let Some(message) = traverser.error {
        return Err(DtsUnsupportedError {
            message: message.into(),
        }
        .into());
    }

    let declarations = traverser
        .declarations
        .into_iter()
        .map(|declaration| render_declaration(source_text, declaration))
        .collect();

    let reexports = traverser
        .reexports
        .into_iter()
        .map(|(specifier, identifiers)| Reexport {
            specifier: specifier.as_str().into(),
            identifiers: identifiers
                .into_iter()
                .map(|ident| ident.as_str().into())
                .collect(),
        })
        .collect();

    let mut imported_names: Vec<BamlStr> = traverser
        .imported_names
        .into_iter()
        .map(|ident| ident.as_str().into())
        .collect();
    imported_names.sort();

    let mut referenced_names: Vec<BamlStr> = traverser
        .referenced_names
        .into_iter()
        .map(|ident| ident.as_str().into())
        .collect();
    referenced_names.sort();

    let warnings = traverser.warnings.into_iter().map(Into::into).collect();

    Ok(ParsedModule {
        declarations,
        reexports,
        imported_names,
        referenced_names,
        warnings,
    })
}

enum ValueDeclaration<'a> {
    Function(allocator::Box<'a, ast::Function<'a>>),
    Variable(allocator::Box<'a, ast::VariableDeclaration<'a>>),
}

enum TypeDeclaration<'a> {
    Class(allocator::Box<'a, ast::Class<'a>>),
    Interface(allocator::Box<'a, ast::TSInterfaceDeclaration<'a>>),
    Enum(allocator::Box<'a, ast::TSEnumDeclaration<'a>>),
    Alias(allocator::Box<'a, ast::TSTypeAliasDeclaration<'a>>),
}

enum ModuleDeclarationKind<'a> {
    Module(allocator::Box<'a, ast::TSModuleDeclaration<'a>>),
    Type(TypeDeclaration<'a>),
    Value(ValueDeclaration<'a>),
}

#[derive(Clone)]
enum Export<Name> {
    Named {
        name: Name,
        comment: Option<ast::Comment>,
    },
    Default {
        comment: Option<ast::Comment>,
    },
}

impl<'a> Export<Option<Ident<'a>>> {
    fn require_named(self) -> Result<Export<Ident<'a>>, &'static str> {
        match self {
            Export::Named { name, comment } => Ok(Export::Named {
                name: name.ok_or("export has no name")?,
                comment,
            }),
            Export::Default { comment } => Ok(Export::Default { comment }),
        }
    }
}

impl<'a> Export<Ident<'a>> {
    fn name(&self) -> Option<&str> {
        match self {
            Export::Named { name, .. } => Some(name.as_str()),
            Export::Default { .. } => None,
        }
    }
}

impl<Name> Export<Name> {
    fn comment(&self) -> Option<ast::Comment> {
        match self {
            Export::Named { comment, .. } => *comment,
            Export::Default { comment } => *comment,
        }
    }
}

struct ModuleDeclaration<'a> {
    export: Export<Ident<'a>>,
    kind: ModuleDeclarationKind<'a>,
}

fn render_declaration<'a>(
    source_text: &'a str,
    declaration: ModuleDeclaration<'a>,
) -> ParsedDeclaration {
    let name = declaration.export.name().map(Into::into);
    let raw_comment = declaration
        .export
        .comment()
        .map(|comment| comment.content_span().source_text(source_text).into());
    let code = match declaration.kind {
        ModuleDeclarationKind::Module(mut module_declaration) => {
            module_declaration.declare = false;
            render_node(source_text, module_declaration)
        }
        ModuleDeclarationKind::Type(type_declaration) => match type_declaration
        {
            TypeDeclaration::Class(mut class) => {
                class.declare = false;
                render_node(source_text, class)
            }
            TypeDeclaration::Interface(mut interface) => {
                interface.declare = false;
                render_node(source_text, interface)
            }
            TypeDeclaration::Enum(mut enum_declaration) => {
                enum_declaration.declare = false;
                render_node(source_text, enum_declaration)
            }
            TypeDeclaration::Alias(alias) => render_node(source_text, alias),
        },
        ModuleDeclarationKind::Value(value) => match value {
            ValueDeclaration::Function(mut function) => {
                function.declare = false;
                render_node(source_text, function)
            }
            ValueDeclaration::Variable(mut variable) => {
                variable.declare = false;
                render_node(source_text, variable)
            }
        },
    };
    ParsedDeclaration {
        name,
        raw_comment,
        code: code.into(),
    }
}

fn render_node<'a, A: GetSpan + Gen>(
    source_text: &'a str,
    statement: allocator::Box<'a, A>,
) -> String {
    let mut codegen = Codegen::new()
        .with_source_text(source_text)
        .with_options(codegen::CodegenOptions {
            comments: codegen::CommentOptions::default(),
            single_quote: false,
            minify: false,
            source_map_path: None,
            indent_char: codegen::IndentChar::Space,
            indent_width: 2,
            initial_indent: 0,
        });
    let ctx = oxc_codegen::Context::empty().with_typescript();
    statement.r#gen(&mut codegen, ctx);
    codegen.into_source_text()
}

struct Traverser<'a> {
    exported_current: Option<Export<Option<Ident<'a>>>>,
    in_nested_module: bool,
    declarations: OxcVec<'a, ModuleDeclaration<'a>>,
    reexports: HashMap<'a, Ident<'a>, OxcVec<'a, Ident<'a>>>,
    imported_names: HashSet<'a, Ident<'a>>,
    referenced_names: HashSet<'a, Ident<'a>>,
    comments: HashMap<'a, u32, ast::Comment>,
    warnings: Vec<String>,
    error: Option<String>,
}

impl<'a> Traverser<'a> {
    fn new(allocator: &'a Allocator) -> Self {
        Traverser {
            exported_current: None,
            in_nested_module: false,
            declarations: OxcVec::new_in(allocator),
            reexports: HashMap::new_in(allocator),
            imported_names: HashSet::new_in(allocator),
            referenced_names: HashSet::new_in(allocator),
            comments: HashMap::new_in(allocator),
            warnings: Vec::new(),
            error: None,
        }
    }

    fn set_error(&mut self, message: impl Into<String>) {
        if self.error.is_none() {
            self.error = Some(message.into());
        }
    }
}

impl<'a> Traverse<'a, ()> for Traverser<'a> {
    fn enter_import_declaration_specifier(
        &mut self,
        node: &mut ast::ImportDeclarationSpecifier<'a>,
        _ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        self.imported_names.insert(node.local().name);
    }

    fn enter_import_default_specifier(
        &mut self,
        node: &mut ast::ImportDefaultSpecifier<'a>,
        _ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        self.imported_names.insert(node.local.name);
    }

    fn enter_export_named_declaration(
        &mut self,
        node: &mut ast::ExportNamedDeclaration<'a>,
        ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        if let Some(source) = &node.source {
            let mut identifiers: OxcVec<'a, Ident<'a>> =
                OxcVec::new_in(ctx.ast.allocator);
            for specifier in &node.specifiers {
                if specifier.local.name() != specifier.exported.name() {
                    self.warnings.push(format!(
                        "ignoring renamed reexport: {:?} -> {:?}",
                        specifier.local.name(),
                        specifier.exported.name()
                    ));
                }
                identifiers.push(specifier.local.name().into());
            }
            self.reexports.insert(source.value.into(), identifiers);
        } else if let Some(declaration) = &node.declaration {
            if self.in_nested_module {
                return;
            }
            let name = declaration.id().map(|id| id.name);
            let comment = self.comments.get(&node.span.start).copied();
            self.exported_current = Some(Export::Named { name, comment });
        } else if !node.specifiers.is_empty() {
            self.set_error("bare exports not supported yet");
        }
    }

    fn exit_export_named_declaration(
        &mut self,
        _node: &mut ast::ExportNamedDeclaration<'a>,
        _ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        self.exported_current = None;
    }

    fn enter_export_default_declaration(
        &mut self,
        node: &mut ast::ExportDefaultDeclaration<'a>,
        ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        let comment = self.comments.get(&node.span.start).copied();
        let export = Export::Default { comment };
        match &node.declaration {
            ast::ExportDefaultDeclarationKind::FunctionDeclaration(
                function,
            ) => {
                self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Value(
                        ValueDeclaration::Function(
                            function.clone_in(ctx.ast.allocator),
                        ),
                    ),
                });
            }
            ast::ExportDefaultDeclarationKind::ClassDeclaration(class) => {
                self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Type(TypeDeclaration::Class(
                        class.clone_in(ctx.ast.allocator),
                    )),
                });
            }
            ast::ExportDefaultDeclarationKind::TSInterfaceDeclaration(
                interface,
            ) => {
                self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Type(
                        TypeDeclaration::Interface(
                            interface.clone_in(ctx.ast.allocator),
                        ),
                    ),
                });
            }
            declaration => {
                self.set_error(format!(
                    "no support for default-exported expressions: {:?}",
                    declaration.clone_in(ctx.ast.allocator).into_expression()
                ));
            }
        }
        self.exported_current = Some(Export::Default { comment });
    }

    fn exit_export_default_declaration(
        &mut self,
        _node: &mut ast::ExportDefaultDeclaration<'a>,
        _ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        self.exported_current = None;
    }

    fn enter_ts_type_reference(
        &mut self,
        node: &mut ast::TSTypeReference<'a>,
        ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        if self.exported_current.is_some() {
            let mut current = Some(&node.type_name);
            while let Some(type_name) = current.take() {
                match type_name {
                    ast::TSTypeName::IdentifierReference(
                        identifier_reference,
                    ) => {
                        if ctx
                            .scoping()
                            .get_root_binding(identifier_reference.name)
                            .is_some()
                        {
                            self.referenced_names
                                .insert(identifier_reference.name);
                        }
                    }
                    ast::TSTypeName::QualifiedName(name) => {
                        current = Some(&name.left);
                        if ctx
                            .scoping()
                            .get_root_binding(name.right.name)
                            .is_some()
                        {
                            self.referenced_names.insert(name.right.name);
                        }
                    }
                    ast::TSTypeName::ThisExpression(this) => {
                        self.warnings.push(format!(
                            "ignoring This type reference: {this:?}"
                        ));
                    }
                }
            }
        }
    }

    fn enter_ts_module_declaration(
        &mut self,
        _: &mut ast::TSModuleDeclaration<'a>,
        _: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        self.in_nested_module = true;
    }

    fn exit_ts_module_declaration(
        &mut self,
        _: &mut ast::TSModuleDeclaration<'a>,
        _: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        self.in_nested_module = false;
    }

    fn enter_export_specifier(
        &mut self,
        node: &mut ast::ExportSpecifier<'a>,
        _: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        if node.local.name() != node.exported.name() {
            self.warnings.push(format!(
                "ignoring renamed export: {:?} -> {:?}",
                node.local.name(),
                node.exported.name()
            ));
        } else {
            self.referenced_names.insert(node.exported.name().into());
        }
    }

    fn enter_declaration(
        &mut self,
        node: &mut ast::Declaration<'a>,
        ctx: &mut oxc_traverse::TraverseCtx<'a, ()>,
    ) {
        use ast::Declaration::*;

        if self.in_nested_module {
            return;
        }

        let Some(export) = self.exported_current.clone() else {
            return;
        };

        match node {
            FunctionDeclaration(function) => match export.require_named() {
                Ok(export) => self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Value(
                        ValueDeclaration::Function(
                            function.clone_in(ctx.ast.allocator),
                        ),
                    ),
                }),
                Err(msg) => self.set_error(msg),
            },
            VariableDeclaration(variable) => {
                for declaration in &variable.declarations {
                    let Some(name) = declaration.id.get_identifier_name()
                    else {
                        self.set_error("variable declaration is missing name");
                        return;
                    };
                    let comment = self
                        .comments
                        .get(&declaration.span.start)
                        .copied()
                        .or(export.comment());
                    self.declarations.push(ModuleDeclaration {
                        export: Export::Named { name, comment },
                        kind: ModuleDeclarationKind::Value(
                            ValueDeclaration::Variable(
                                variable.clone_in(ctx.ast.allocator),
                            ),
                        ),
                    });
                }
            }
            TSInterfaceDeclaration(interface) => match export.require_named() {
                Ok(export) => self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Type(
                        TypeDeclaration::Interface(
                            interface.clone_in(ctx.ast.allocator),
                        ),
                    ),
                }),
                Err(msg) => self.set_error(msg),
            },
            ClassDeclaration(class) => match export.require_named() {
                Ok(export) => self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Type(TypeDeclaration::Class(
                        class.clone_in(ctx.ast.allocator),
                    )),
                }),
                Err(msg) => self.set_error(msg),
            },
            TSModuleDeclaration(module) => match export.require_named() {
                Ok(export) => self.declarations.push(ModuleDeclaration {
                    export,
                    kind: ModuleDeclarationKind::Module(
                        module.clone_in(ctx.ast.allocator),
                    ),
                }),
                Err(msg) => self.set_error(msg),
            },
            TSEnumDeclaration(enum_declaration) => {
                match export.require_named() {
                    Ok(export) => self.declarations.push(ModuleDeclaration {
                        export,
                        kind: ModuleDeclarationKind::Type(
                            TypeDeclaration::Enum(
                                enum_declaration.clone_in(ctx.ast.allocator),
                            ),
                        ),
                    }),
                    Err(msg) => self.set_error(msg),
                }
            }
            TSTypeAliasDeclaration(alias) => {
                self.referenced_names.insert(alias.id.name);
                match export.require_named() {
                    Ok(export) => self.declarations.push(ModuleDeclaration {
                        export,
                        kind: ModuleDeclarationKind::Type(
                            TypeDeclaration::Alias(
                                alias.clone_in(ctx.ast.allocator),
                            ),
                        ),
                    }),
                    Err(msg) => self.set_error(msg),
                }
            }
            other => {
                self.set_error(format!("unsupported node: {other:?}"));
            }
        }
    }
}
