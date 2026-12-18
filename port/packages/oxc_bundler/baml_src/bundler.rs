use std::{
    collections::{BTreeMap, BTreeSet, VecDeque},
    fmt::{Display, Formatter},
    path::Path,
};

use oxc::{
    allocator::{Allocator, TakeIn},
    ast::{NONE, ast},
    parser::Parser,
    semantic::SemanticBuilder,
    span::{SPAN, SourceType},
    transformer::{TransformOptions, Transformer},
};
use oxc_codegen::Codegen;
use oxc_traverse::{Traverse, TraverseCtx, traverse_mut};
use serde_json as json;

use crate::resolver::{ModuleKey, ResolutionError, Resolver};

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
pub enum ImportType {
    Json,
    Text,
    Binary,
}

impl Display for ImportType {
    fn fmt(&self, f: &mut Formatter<'_>) -> std::fmt::Result {
        match self {
            ImportType::Json => write!(f, "json"),
            ImportType::Text => write!(f, "text"),
            ImportType::Binary => write!(f, "binary"),
        }
    }
}

#[derive(Debug)]
pub enum BundlerError {
    ParseErrors(Vec<oxc::diagnostics::OxcDiagnostic>),
    SemanticErrors(Vec<oxc::diagnostics::OxcDiagnostic>),
    Resolution(String),
    ConflictingImportTypes {
        module: String,
        type1: ImportType,
        type2: ImportType,
    },
    Io(std::io::Error),
    InvalidUtf8(String),
    InvalidJson(json::Error),
    InvalidImport(String),
}

impl std::error::Error for BundlerError {}

impl Display for BundlerError {
    fn fmt(&self, f: &mut Formatter<'_>) -> std::fmt::Result {
        match self {
            BundlerError::ParseErrors(errors) => {
                write!(f, "Parse errors: {:?}", errors)
            }
            BundlerError::SemanticErrors(errors) => {
                write!(f, "Semantic errors: {:?}", errors)
            }
            BundlerError::Resolution(msg) => f.write_str(msg),
            BundlerError::ConflictingImportTypes {
                module,
                type1,
                type2,
            } => {
                write!(
                    f,
                    "Module '{}' imported with conflicting types: {:?} and {:?}",
                    module, type1, type2
                )
            }
            BundlerError::Io(err) => err.fmt(f),
            BundlerError::InvalidUtf8(msg) => f.write_str(msg),
            BundlerError::InvalidJson(err) => err.fmt(f),
            BundlerError::InvalidImport(msg) => f.write_str(msg),
        }
    }
}

impl From<ResolutionError> for BundlerError {
    fn from(value: ResolutionError) -> Self {
        match value {
            ResolutionError::IoError(err) => BundlerError::Io(err),
            ResolutionError::InvalidUtf8 { path } => BundlerError::InvalidUtf8(
                format!("invalid utf8 in file: {}", path.display()),
            ),
            other => BundlerError::Resolution(other.to_string()),
        }
    }
}

impl From<std::io::Error> for BundlerError {
    fn from(value: std::io::Error) -> Self {
        BundlerError::Io(value)
    }
}

impl From<json::Error> for BundlerError {
    fn from(value: json::Error) -> Self {
        BundlerError::InvalidJson(value)
    }
}

pub enum ModuleContents {
    Code(String),
    File(Vec<u8>),
}

pub struct Module {
    key: ModuleKey,
    contents: ModuleContents,
}

#[derive(Debug, Clone)]
pub struct BundledOutput {
    pub code: String,
    pub entry_key: String,
    pub modules: Vec<String>,
}

pub fn module_key_to_relative_path(key: &ModuleKey, base: &Path) -> String {
    match key {
        ModuleKey::BrowserStub { specifier } => specifier.clone(),
        ModuleKey::Embedded { path, .. } | ModuleKey::OnDisk { path, .. } => {
            path.strip_prefix(base)
                .ok()
                .and_then(|p| p.to_str())
                .map(|s| format!("./{}", s))
                .unwrap_or_else(|| key.specifier().to_string())
        }
    }
}

pub fn bundle(
    path: impl AsRef<Path>,
    specifier: &str,
) -> Result<BundledOutput, BundlerError> {
    let path = path.as_ref();
    let canonical_path = path.canonicalize()?;
    let resolver = Resolver::new_with_cwd(canonical_path.clone());
    let allocator = Allocator::default();

    let mut modules = Vec::new();
    let mut keys_processed = BTreeSet::<ModuleKey>::new();
    let mut import_types = BTreeMap::<ModuleKey, ImportType>::new();
    let mut queue = VecDeque::new();

    queue.push_front(resolver.resolve(&canonical_path, specifier)?);

    while let Some(key) = queue.pop_front() {
        if keys_processed.contains(&key) {
            continue;
        }

        // Handle browser stubs (e.g., fs aliased to false).
        if matches!(key, ModuleKey::BrowserStub { .. }) {
            modules.push(Module {
                key: key.clone(),
                contents: ModuleContents::Code("module.exports = {};".into()),
            });
            keys_processed.insert(key);
            continue;
        }

        let Some(key_path) = key.path() else {
            continue;
        };

        let source_type = match SourceType::from_path(key_path) {
            Ok(source_type) => source_type,
            Err(_) => {
                let import_type = import_types.get(&key).copied();
                let raw_contents = key.contents()?;

                let is_json_extension = key_path
                    .extension()
                    .is_some_and(|e| e.eq_ignore_ascii_case("json"));

                let contents = match (import_type, is_json_extension) {
                    (Some(ImportType::Json), _) | (None, true) => {
                        let json_value: json::Value =
                            json::from_slice(&raw_contents)?;
                        ModuleContents::Code(format!(
                            "module.exports.__esModule=true;module.exports.default={};",
                            json::to_string(&json_value)?
                        ))
                    }
                    (Some(ImportType::Text), _) => {
                        let text =
                            String::from_utf8(raw_contents).map_err(|_| {
                                BundlerError::InvalidUtf8(format!(
                                    "invalid utf8 in file: {}",
                                    key_path.display()
                                ))
                            })?;
                        ModuleContents::Code(format!(
                            "module.exports.__esModule=true;module.exports.default={};",
                            json::to_string(&text)?
                        ))
                    }
                    (Some(ImportType::Binary), _) | (None, false) => {
                        ModuleContents::File(raw_contents)
                    }
                };

                modules.push(Module {
                    key: key.clone(),
                    contents,
                });
                keys_processed.insert(key);
                continue;
            }
        };

        let source_text = allocator.alloc_str(&key.source_text()?);

        let parser = Parser::new(&allocator, source_text, source_type);
        let result = parser.parse();
        if result.panicked || !result.errors.is_empty() {
            return Err(BundlerError::ParseErrors(result.errors.to_vec()));
        }
        let mut program = result.program;

        // Strip TypeScript types first so the rewriter only sees plain JavaScript.
        let transform_options = TransformOptions {
            typescript: oxc::transformer::TypeScriptOptions {
                only_remove_type_imports: true,
                allow_namespaces: true,
                remove_class_fields_without_initializer: false,
                rewrite_import_extensions: None,
                ..Default::default()
            },
            ..Default::default()
        };

        let semantic = SemanticBuilder::new().build(&program);
        let scopes = semantic.semantic.into_scoping();
        let transformer =
            Transformer::new(&allocator, key_path, &transform_options);
        transformer.build_with_scoping(scopes, &mut program);

        // Now run semantic checks on the transformed JS.
        let semantic = SemanticBuilder::new()
            .with_check_syntax_error(true)
            .build(&program);
        if !semantic.errors.is_empty() {
            let errors = semantic.errors.to_vec();
            return Err(BundlerError::SemanticErrors(errors));
        }
        let scopes = semantic.semantic.into_scoping();

        let mut rewriter = Rewriter::default();
        let mut state = RewriterState {
            imports: BTreeSet::new(),
            import_types: BTreeMap::new(),
            export_statements: oxc::allocator::Vec::new_in(&allocator),
            resolver: &resolver,
            resolution_errors: Vec::new(),
            conflict_error: None,
            invalid_import_error: None,
            key: key.clone(),
            base_path: &canonical_path,
        };
        traverse_mut(
            &mut rewriter,
            &allocator,
            &mut program,
            scopes,
            &mut state,
        );

        if let Some((module, type1, type2)) = state.conflict_error {
            return Err(BundlerError::ConflictingImportTypes {
                module,
                type1,
                type2,
            });
        }

        if let Some(msg) = state.invalid_import_error {
            return Err(BundlerError::InvalidImport(msg));
        }

        if !state.resolution_errors.is_empty() {
            return Err(BundlerError::Resolution(format!(
                "Failed to resolve imports in {:?}:\n  {}",
                key_path,
                state.resolution_errors.join("\n  ")
            )));
        }

        program.body.append(&mut state.export_statements);

        for import_canonical in state.imports {
            if !keys_processed.contains(&import_canonical) {
                queue.push_back(import_canonical);
            }
        }

        for (import_key, import_type) in state.import_types {
            if let Some(existing_type) = import_types.get(&import_key) {
                if *existing_type != import_type {
                    return Err(BundlerError::ConflictingImportTypes {
                        module: import_key.specifier().to_string(),
                        type1: *existing_type,
                        type2: import_type,
                    });
                }
            } else {
                import_types.insert(import_key, import_type);
            }
        }

        let codegen = Codegen::new().build(&program);

        // Prepend __esModule marker to prevent CommonJS interop from adding circular .default.
        let code = format!("module.exports.__esModule=true;{}", codegen.code);

        modules.push(Module {
            key: key.clone(),
            contents: ModuleContents::Code(code),
        });
        keys_processed.insert(key);
    }

    let mut bundle = String::from(
        r#"(function() {
  const modules = {};
  const cache = {};

  function require(path) {
    if (cache[path]) {
      return cache[path].exports;
    }

    const module = { exports: {} };
    cache[path] = module;

    if (!modules[path]) {
      throw new Error("Module not found: " + path);
    }

    modules[path](module, module.exports, require);

    // ESM interop: ensure .default exists for pure CommonJS modules
    // Skip if module already has __esModule marker (transpiled ESM) or .default property
    if (!module.exports.__esModule && typeof module.exports.default === 'undefined') {
      module.exports.default = module.exports;
    }

    return module.exports;
  }

  globalThis.__bombadilRequire = require;
  // Until the runtime's module has loaded there is no cell to name.
  globalThis.__bombadilNamed = function(name, value) {
    const bombadil = cache["@antithesishq/bombadil"];
    const runtime = bombadil && bombadil.exports.runtime;
    return runtime ? runtime.nameExtractor(name, value) : value;
  };

"#,
    );

    let mut module_keys = Vec::with_capacity(modules.len());

    for module in &modules {
        let relative =
            module_key_to_relative_path(&module.key, &canonical_path);
        bundle.push_str(&format!(
            "  modules[{:?}] = function(module, exports, require) {{\n",
            relative
        ));
        module_keys.push(relative);
        match &module.contents {
            ModuleContents::Code(code) => {
                for line in code.lines() {
                    bundle.push_str("    ");
                    bundle.push_str(line);
                    bundle.push('\n');
                }
            }
            ModuleContents::File(contents) => {
                // Boa doesn't yet support ArrayBuffer.fromBase64, so we use Uint8Array.
                bundle
                    .push_str("    module.exports.default = (new Uint8Array([");
                for byte in contents {
                    bundle.push_str(&format!("{},", byte));
                }
                bundle.push_str("])).buffer;");
                bundle.push('\n');
            }
        }
        bundle.push_str("  };\n\n");
    }

    let entry_key = if let Some(entry) = module_keys.first() {
        bundle.push_str(&format!("  return require({:?});\n", entry));
        entry.clone()
    } else {
        bundle.push_str("  return {};\n");
        String::new()
    };

    bundle.push_str("})();\n");

    Ok(BundledOutput {
        code: bundle,
        entry_key,
        modules: module_keys,
    })
}

/// Rewrites a single module from ESM to CommonJS style, making it suitable for
/// inclusion in the bundle. Tracks what imports were made.
#[derive(Default)]
struct Rewriter {}

struct RewriterState<'a> {
    imports: BTreeSet<ModuleKey>,
    import_types: BTreeMap<ModuleKey, ImportType>,
    export_statements: oxc::allocator::Vec<'a, ast::Statement<'a>>,
    resolver: &'a Resolver,
    key: ModuleKey,
    resolution_errors: Vec<String>,
    conflict_error: Option<(String, ImportType, ImportType)>,
    invalid_import_error: Option<String>,
    base_path: &'a Path,
}

/// A top-level `const x = <call>` becomes `const x = __bombadilNamed("x",
/// <call>)`, so that an extractor cell gets its snapshot name from its binding.
/// Other declarations, and those inside functions and blocks, are left as-is.
fn name_call_bindings<'a>(
    declaration: &mut ast::VariableDeclaration<'a>,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) {
    if !declaration.kind.is_const() || !ctx.parent().is_program() {
        return;
    }
    for declarator in &mut declaration.declarations {
        name_call_binding(declarator, ctx);
    }
}

fn name_call_binding<'a>(
    declarator: &mut ast::VariableDeclarator<'a>,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) {
    let ast::BindingPattern::BindingIdentifier(binding_identifier) =
        &declarator.id
    else {
        return;
    };
    if !matches!(&declarator.init, Some(ast::Expression::CallExpression(_))) {
        return;
    }
    let name_string = ctx
        .ast
        .allocator
        .alloc_str(binding_identifier.name.as_str());
    let Some(init) = declarator.init.take() else {
        return;
    };
    let mut arguments = ctx.ast.vec_with_capacity(2);
    arguments.push(ast::Argument::StringLiteral(
        ctx.ast
            .alloc(ctx.ast.string_literal(SPAN, name_string, None)),
    ));
    arguments.push(ast::Argument::from(init));
    declarator.init = Some(ctx.ast.expression_call(
        SPAN,
        ctx.ast.expression_identifier(SPAN, "__bombadilNamed"),
        NONE,
        arguments,
        false,
    ));
}

fn record_import_type<'a>(
    key: &ModuleKey,
    with_clause: &Option<oxc::allocator::Box<'a, ast::WithClause<'a>>>,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> bool {
    let Some(import_type) = extract_import_type(with_clause) else {
        return true;
    };
    if let Some(existing_type) = ctx.state.import_types.get(key) {
        if *existing_type != import_type {
            ctx.state.conflict_error = Some((
                key.specifier().to_string(),
                *existing_type,
                import_type,
            ));
            return false;
        }
    } else {
        ctx.state.import_types.insert(key.clone(), import_type);
    }
    true
}

impl<'a, 'b> Traverse<'a, &'b mut RewriterState<'a>> for Rewriter
where
    'a: 'b,
{
    fn enter_statement(
        &mut self,
        statement: &mut ast::Statement<'a>,
        ctx: &mut TraverseCtx<'a, &'b mut RewriterState<'a>>,
    ) {
        match statement {
            ast::Statement::ImportDeclaration(import_declaration) => {
                let source_specifier = import_declaration.source.value.as_str();

                let Some(key) = resolve_import(source_specifier, ctx) else {
                    return;
                };
                ctx.state.imports.insert(key.clone());

                if !record_import_type(
                    &key,
                    &import_declaration.with_clause,
                    ctx,
                ) {
                    return;
                }

                let require_call = build_require_call(&key, ctx);

                let Some(specifiers) = &import_declaration.specifiers else {
                    *statement =
                        ctx.ast.statement_expression(SPAN, require_call);
                    return;
                };

                let namespace_import = specifiers.iter().find_map(|s| match s {
                    ast::ImportDeclarationSpecifier::ImportNamespaceSpecifier(ns) => Some(ns),
                    _ => None,
                });

                let binding_pattern = if let Some(ns) = namespace_import {
                    if specifiers.len() > 1 {
                        ctx.state.invalid_import_error = Some(
                            "Cannot mix namespace import with other imports"
                                .to_string(),
                        );
                        return;
                    }
                    ctx.ast
                        .binding_pattern_binding_identifier(SPAN, ns.local.name)
                } else {
                    let mut properties =
                        ctx.ast.vec_with_capacity(specifiers.len());
                    for specifier in specifiers {
                        match specifier {
                            ast::ImportDeclarationSpecifier::ImportSpecifier(import_specifier) => {
                                let imported = &import_specifier.imported;
                                let local = &import_specifier.local;
                                match import_specifier.import_kind {
                                    ast::ImportOrExportKind::Value => {
                                        properties.push(ctx.ast.binding_property(
                                            SPAN,
                                            ctx.ast
                                                .property_key_static_identifier(SPAN, imported.name()),
                                            ctx.ast
                                                .binding_pattern_binding_identifier(SPAN, local.name),
                                            false,
                                            false,
                                        ));
                                    }
                                    ast::ImportOrExportKind::Type => continue,
                                }
                            }
                            ast::ImportDeclarationSpecifier::ImportDefaultSpecifier(
                                import_default_specifier,
                            ) => {
                                properties.push(ctx.ast.binding_property(
                                    SPAN,
                                    ctx.ast.property_key_static_identifier(SPAN, "default"),
                                    ctx.ast.binding_pattern_binding_identifier(
                                        SPAN,
                                        import_default_specifier.local.name,
                                    ),
                                    false,
                                    false,
                                ));
                            }
                            ast::ImportDeclarationSpecifier::ImportNamespaceSpecifier(_) => {
                                unreachable!("handled above");
                            }
                        }
                    }
                    if properties.is_empty() {
                        *statement =
                            ctx.ast.statement_expression(SPAN, require_call);
                        return;
                    }
                    ctx.ast
                        .binding_pattern_object_pattern(SPAN, properties, NONE)
                };

                *statement =
                    build_const_declaration(binding_pattern, require_call, ctx);
            }
            ast::Statement::ExportAllDeclaration(export_all_declaration) => {
                let source_specifier =
                    export_all_declaration.source.value.as_str();

                let Some(key) = resolve_import(source_specifier, ctx) else {
                    return;
                };
                ctx.state.imports.insert(key.clone());

                if !record_import_type(
                    &key,
                    &export_all_declaration.with_clause,
                    ctx,
                ) {
                    return;
                }

                let require_call = build_require_call(&key, ctx);
                let module_exports = build_module_exports(ctx);

                let object_assign_call = ctx.ast.expression_call(
                    SPAN,
                    ctx.ast
                        .member_expression_static(
                            SPAN,
                            ctx.ast.expression_identifier(SPAN, "Object"),
                            ctx.ast.identifier_name(SPAN, "assign"),
                            false,
                        )
                        .into(),
                    NONE,
                    ctx.ast.vec_from_iter([
                        ast::Argument::from(ast::Expression::from(
                            module_exports,
                        )),
                        ast::Argument::from(require_call),
                    ]),
                    false,
                );

                *statement =
                    ctx.ast.statement_expression(SPAN, object_assign_call);
            }
            ast::Statement::ExportDefaultDeclaration(
                export_default_declaration,
            ) => {
                let declaration_expression = match &mut export_default_declaration.declaration {
                    ast::ExportDefaultDeclarationKind::FunctionDeclaration(func) => {
                        ast::Expression::FunctionExpression(func.take_in_box(ctx.ast.allocator))
                    }
                    ast::ExportDefaultDeclarationKind::ClassDeclaration(class) => {
                        ast::Expression::ClassExpression(class.take_in_box(ctx.ast.allocator))
                    }
                    ast::ExportDefaultDeclarationKind::TSInterfaceDeclaration(_) => {
                        return;
                    }
                    expression => expression.to_expression_mut().take_in(ctx.ast.allocator),
                };

                *statement = build_module_exports_assignment(
                    "default",
                    declaration_expression,
                    ctx,
                );
            }
            ast::Statement::ExportNamedDeclaration(
                export_named_declaration,
            ) => match export_named_declaration.export_kind {
                ast::ImportOrExportKind::Type => {
                    *statement = ctx.ast.statement_empty(SPAN);
                }
                ast::ImportOrExportKind::Value => {
                    if export_named_declaration.declaration.is_none()
                        && export_named_declaration.specifiers.is_empty()
                        && export_named_declaration.source.is_none()
                    {
                        *statement = ctx.ast.statement_empty(SPAN);
                        return;
                    }
                    if let Some(declaration) =
                        &mut export_named_declaration.declaration
                    {
                        match declaration {
                            ast::Declaration::VariableDeclaration(
                                variable_declaration,
                            ) => {
                                name_call_bindings(variable_declaration, ctx);
                                for declarator in
                                    &variable_declaration.declarations
                                {
                                    let mut queue = VecDeque::new();
                                    queue.push_front(&declarator.id);

                                    while let Some(id) = queue.pop_front() {
                                        match id {
                                                ast::BindingPattern::BindingIdentifier(
                                                    binding_identifier,
                                                ) => {
                                                    let export_statement = commonjs_export_name(
                                                        binding_identifier.name,
                                                        ctx,
                                                    );
                                                    ctx.state
                                                        .export_statements
                                                        .push(export_statement);
                                                }
                                                ast::BindingPattern::ObjectPattern(
                                                    object_pattern,
                                                ) => {
                                                    for property in &object_pattern.properties {
                                                        queue.push_back(&property.value);
                                                    }
                                                }
                                                ast::BindingPattern::ArrayPattern(
                                                    array_pattern,
                                                ) => {
                                                    for pattern in
                                                        (&array_pattern.elements).into_iter().flatten()
                                                    {
                                                        queue.push_back(pattern);
                                                    }
                                                }
                                                ast::BindingPattern::AssignmentPattern(
                                                    assignment_pattern,
                                                ) => {
                                                    queue.push_back(&assignment_pattern.left);
                                                }
                                            }
                                    }
                                }
                                *statement =
                                    ast::Statement::VariableDeclaration(
                                        variable_declaration
                                            .take_in_box(ctx.ast.allocator),
                                    );
                            }
                            ast::Declaration::FunctionDeclaration(function) => {
                                let Some(name) = function.name() else {
                                    ctx.state.invalid_import_error = Some(
                                        "cannot export function without a name"
                                            .to_string(),
                                    );
                                    return;
                                };
                                let export_statement =
                                    commonjs_export_name(name, ctx);
                                ctx.state
                                    .export_statements
                                    .push(export_statement);
                                *statement =
                                    ast::Statement::FunctionDeclaration(
                                        function.take_in_box(ctx.ast.allocator),
                                    );
                            }
                            ast::Declaration::ClassDeclaration(class) => {
                                let Some(name) = class.name() else {
                                    ctx.state.invalid_import_error = Some(
                                        "cannot export class without a name"
                                            .to_string(),
                                    );
                                    return;
                                };
                                let export_statement =
                                    commonjs_export_name(name, ctx);
                                ctx.state
                                    .export_statements
                                    .push(export_statement);
                                *statement = ast::Statement::ClassDeclaration(
                                    class.take_in_box(ctx.ast.allocator),
                                );
                            }
                            ast::Declaration::TSTypeAliasDeclaration(_)
                            | ast::Declaration::TSInterfaceDeclaration(_)
                            | ast::Declaration::TSEnumDeclaration(_)
                            | ast::Declaration::TSModuleDeclaration(_)
                            | ast::Declaration::TSGlobalDeclaration(_)
                            | ast::Declaration::TSImportEqualsDeclaration(_) => {
                                *statement = ctx.ast.statement_empty(SPAN);
                            }
                        }
                    } else if let Some(source) =
                        &export_named_declaration.source
                    {
                        let source_specifier = source.value.as_str();

                        let Some(key) = resolve_import(source_specifier, ctx)
                        else {
                            return;
                        };
                        ctx.state.imports.insert(key.clone());

                        if !record_import_type(
                            &key,
                            &export_named_declaration.with_clause,
                            ctx,
                        ) {
                            return;
                        }

                        let require_call = build_require_call(&key, ctx);

                        let mut properties = ctx.ast.vec_with_capacity(
                            export_named_declaration.specifiers.len(),
                        );
                        for export_specifier in
                            &export_named_declaration.specifiers
                        {
                            if export_specifier.export_kind
                                == ast::ImportOrExportKind::Type
                            {
                                continue;
                            }
                            let local_name = export_specifier.local.name();
                            let exported_name =
                                export_specifier.exported.name();
                            let binding_name = if local_name == "default" {
                                exported_name
                            } else {
                                local_name
                            };

                            properties.push(ctx.ast.binding_property(
                                SPAN,
                                ctx.ast.property_key_static_identifier(
                                    SPAN, local_name,
                                ),
                                ctx.ast.binding_pattern_binding_identifier(
                                    SPAN,
                                    binding_name,
                                ),
                                false,
                                false,
                            ));

                            let export_statement =
                                build_module_exports_assignment(
                                    exported_name.as_str(),
                                    ctx.ast.expression_identifier(
                                        SPAN,
                                        binding_name,
                                    ),
                                    ctx,
                                );
                            ctx.state.export_statements.push(export_statement);
                        }

                        if properties.is_empty() {
                            *statement = ctx
                                .ast
                                .statement_expression(SPAN, require_call);
                            return;
                        }

                        let binding_pattern =
                            ctx.ast.binding_pattern_object_pattern(
                                SPAN, properties, NONE,
                            );

                        *statement = build_const_declaration(
                            binding_pattern,
                            require_call,
                            ctx,
                        );
                    } else {
                        for export_specifier in
                            &export_named_declaration.specifiers
                        {
                            if export_specifier.export_kind
                                == ast::ImportOrExportKind::Type
                            {
                                continue;
                            }
                            let local_name = export_specifier.local.name();
                            let exported_name =
                                export_specifier.exported.name();

                            let export_statement =
                                build_module_exports_assignment(
                                    exported_name.as_str(),
                                    ctx.ast.expression_identifier(
                                        SPAN, local_name,
                                    ),
                                    ctx,
                                );
                            ctx.state.export_statements.push(export_statement);
                        }
                        *statement = ctx.ast.statement_empty(SPAN);
                    }
                }
            },
            ast::Statement::VariableDeclaration(variable_declaration) => {
                name_call_bindings(variable_declaration, ctx);
            }
            _ => {}
        }
    }

    fn exit_expression(
        &mut self,
        expr: &mut ast::Expression<'a>,
        ctx: &mut TraverseCtx<'a, &'b mut RewriterState<'a>>,
    ) {
        // Handle require() calls in expressions (e.g., in CommonJS files).
        // We use __bombadilRequire for ESM transforms, so this only sees
        // original require() calls from CommonJS source files.
        if let ast::Expression::CallExpression(call) = expr
            && let ast::Expression::Identifier(ident) = &call.callee
            && ident.name == "require"
            && !call.arguments.is_empty()
            && let ast::Argument::StringLiteral(string_lit) = &call.arguments[0]
        {
            let specifier = string_lit.value.as_str();
            if let Some(key) = resolve_import(specifier, ctx) {
                ctx.state.imports.insert(key.clone());

                let relative_path =
                    module_key_to_relative_path(&key, ctx.state.base_path);
                let key_string = ctx.ast.allocator.alloc_str(&relative_path);

                *expr = ctx.ast.expression_call(
                    SPAN,
                    ctx.ast.expression_identifier(SPAN, "__bombadilRequire"),
                    NONE,
                    ctx.ast.vec1(ast::Argument::StringLiteral(ctx.ast.alloc(
                        ctx.ast.string_literal(SPAN, key_string, None),
                    ))),
                    false,
                );
            }
        }
    }
}

fn build_require_call<'a>(
    key: &ModuleKey,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> ast::Expression<'a> {
    let relative_path = module_key_to_relative_path(key, ctx.state.base_path);
    let key_string = ctx.ast.allocator.alloc_str(&relative_path);
    ctx.ast.expression_call(
        SPAN,
        ctx.ast.expression_identifier(SPAN, "__bombadilRequire"),
        NONE,
        ctx.ast.vec1(ast::Argument::StringLiteral(
            ctx.ast
                .alloc(ctx.ast.string_literal(SPAN, key_string, None)),
        )),
        false,
    )
}

fn build_module_exports<'a>(
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> ast::MemberExpression<'a> {
    ctx.ast.member_expression_static(
        SPAN,
        ctx.ast.expression_identifier(SPAN, "module"),
        ctx.ast.identifier_name(SPAN, "exports"),
        false,
    )
}

fn build_module_exports_assignment<'a>(
    export_name: &'a str,
    value: ast::Expression<'a>,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> ast::Statement<'a> {
    let module_exports = build_module_exports(ctx);
    let member_expression = ctx.ast.member_expression_static(
        SPAN,
        module_exports.into(),
        ctx.ast.identifier_name(SPAN, export_name),
        false,
    );
    let assignment = ctx.ast.expression_assignment(
        SPAN,
        ast::AssignmentOperator::Assign,
        member_expression.into(),
        value,
    );
    ctx.ast.statement_expression(SPAN, assignment)
}

fn extract_import_type<'a>(
    with_clause: &Option<oxc::allocator::Box<'a, ast::WithClause<'a>>>,
) -> Option<ImportType> {
    with_clause.as_ref()?.with_entries.iter().find_map(|entry| {
        let key_str = match &entry.key {
            ast::ImportAttributeKey::Identifier(ident) => ident.name.as_str(),
            ast::ImportAttributeKey::StringLiteral(lit) => lit.value.as_str(),
        };

        if key_str == "type" {
            match entry.value.value.as_str() {
                "json" => Some(ImportType::Json),
                "text" => Some(ImportType::Text),
                "binary" => Some(ImportType::Binary),
                _ => None,
            }
        } else {
            None
        }
    })
}

fn resolve_import<'a>(
    source_specifier: &str,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> Option<ModuleKey> {
    let Some(referrer) = ctx.state.key.path().and_then(Path::parent) else {
        ctx.state.resolution_errors.push(format!(
            "Cannot resolve '{}': module '{}' has no parent directory",
            source_specifier,
            ctx.state.key.specifier()
        ));
        return None;
    };

    let referrer = if referrer.is_absolute() {
        referrer.to_path_buf()
    } else {
        ctx.state.base_path.join(referrer)
    };

    match ctx.state.resolver.resolve(&referrer, source_specifier) {
        Ok(key) => Some(key),
        Err(e) => {
            ctx.state
                .resolution_errors
                .push(format!("Cannot resolve '{}': {}", source_specifier, e));
            None
        }
    }
}

fn build_const_declaration<'a>(
    binding_pattern: ast::BindingPattern<'a>,
    init: ast::Expression<'a>,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> ast::Statement<'a> {
    ast::Statement::VariableDeclaration(
        ctx.ast
            .variable_declaration(
                SPAN,
                ast::VariableDeclarationKind::Const,
                ctx.ast.vec1(ctx.ast.variable_declarator(
                    SPAN,
                    ast::VariableDeclarationKind::Const,
                    binding_pattern,
                    NONE,
                    Some(init),
                    false,
                )),
                false,
            )
            .take_in_box(ctx.ast.allocator),
    )
}

fn commonjs_export_name<'a>(
    name: oxc_str::Ident<'a>,
    ctx: &mut TraverseCtx<'a, &mut RewriterState<'a>>,
) -> ast::Statement<'a> {
    build_module_exports_assignment(
        name.as_str(),
        ctx.ast.expression_identifier(SPAN, name),
        ctx,
    )
}
