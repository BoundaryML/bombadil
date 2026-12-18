use std::collections::{BTreeSet, HashMap};
use std::sync::Arc;

use baml_oxc_instrument::root::{
    Block, InstrumentSourceCodeError, Instrumented, ParseError, SemanticError,
    SourcePosition, SourceType as BamlSourceType,
};
use oxc::allocator::{self, Allocator, CloneIn, TakeIn};
use oxc::ast::ast::{
    self, AssignmentOperator, AssignmentTarget, Expression, Statement,
};
use oxc::codegen::Codegen;
use oxc::parser::Parser;
use oxc::semantic::SemanticBuilder;
use oxc::span::{GetSpan, SPAN, SourceType, Span};
use oxc_traverse::{Ancestor, Traverse, TraverseCtx, traverse_mut};

use crate::block_id::BlockIdPrefix;
use crate::source_map::{Original, SourceMap};

pub const NAMESPACE: &str = "__bombadil__";
pub const EDGES_CURRENT: &str = "edges_current";
pub const EDGE_MAP_SIZE: usize = 64 * 1024;
pub const HITS: &str = "hits";
pub const HITS_CACHE: &str = "hits_cache";
pub const HITS_CACHE_SIZE: usize = 64 * 1024;
const LOCATION_PREVIOUS: &str = "previous";

const PRELUDE: &str = "globalThis.__bombadil__ = globalThis.__bombadil__ || {
        edges_previous: new globalThis.Uint8Array(65536),
        edges_current: new globalThis.Uint8Array(65536),
        previous: 0,
        hits: new globalThis.Set(),
        hits_cache: new globalThis.Int32Array(65536).fill(-1),
    };";

const TOP: &str = "<top>";
const SURPLUS_INTERVAL: usize = 64;

pub fn to_oxc_source_type(source_type: BamlSourceType) -> SourceType {
    match source_type {
        BamlSourceType::Cjs => SourceType::cjs(),
        BamlSourceType::Mjs => SourceType::mjs(),
        BamlSourceType::Unambiguous => SourceType::unambiguous(),
    }
}

/// With a `source_map`, a block that the map resolves to an original source
/// gets its ID from that source and its original function names. Other blocks
/// get their ID from `source_id` and the names in `source_text`.
pub fn instrument_source_code(
    source_id: &str,
    source_text: &str,
    source_type: SourceType,
    source_map: Option<&SourceMap>,
) -> Result<Instrumented, InstrumentSourceCodeError> {
    let allocator = Allocator::default();
    let mut program = parse(&allocator, source_text, source_type)?;
    let blocks = instrument_program(
        &allocator,
        &mut program,
        source_id,
        source_text,
        source_map,
    )?;

    let prelude = parse(&allocator, PRELUDE, source_type)?;
    program.body.splice(0..0, prelude.body);

    Ok(Instrumented {
        text: Codegen::new().build(&program).code.into(),
        blocks,
    })
}

fn parse<'a>(
    allocator: &'a Allocator,
    source_text: &'a str,
    source_type: SourceType,
) -> Result<ast::Program<'a>, InstrumentSourceCodeError> {
    let parser = Parser::new(allocator, source_text, source_type);
    let result = parser.parse();
    if result.panicked {
        let diagnostics = result
            .errors
            .into_iter()
            .map(|error| error.to_string().into())
            .collect();
        return Err(ParseError { diagnostics }.into());
    }
    Ok(result.program)
}

fn instrument_program<'a>(
    allocator: &'a Allocator,
    program: &mut ast::Program<'a>,
    source_id: &str,
    source_text: &'a str,
    source_map: Option<&'a SourceMap>,
) -> Result<Vec<Block>, InstrumentSourceCodeError> {
    let semantic = SemanticBuilder::new()
        .with_check_syntax_error(true)
        .build(program);

    if !semantic.errors.is_empty() {
        let diagnostics = semantic
            .errors
            .into_iter()
            .map(|error| error.to_string().into())
            .collect();
        return Err(SemanticError { diagnostics }.into());
    }
    let scopes = semantic.semantic.into_scoping();
    let top: Arc<str> = TOP.into();
    let mut instrumenter = Instrumenter {
        positions: Positions::new(source_text),
        functions: Functions::new(Arc::from(source_id), top.clone()),
        originals: source_map.map(|source_map| Originals {
            source_map,
            sources: std::iter::repeat_with(|| None)
                .take(source_map.sources_len())
                .collect(),
            top,
        }),
        scopes: vec![Scope {
            function: 0,
            original: None,
        }],
        name: Name::default(),
        path: String::new(),
        blocks: Vec::new(),
        ids: BTreeSet::new(),
    };
    traverse_mut(&mut instrumenter, allocator, program, scopes, ());

    Ok(instrumenter.blocks)
}

pub struct Positions<'s> {
    source_text: &'s [u8],
    line_starts: Vec<u32>,
    /// Running [`surplus`] totals: one entry per `SURPLUS_INTERVAL` bytes, plus
    /// one for the whole text. Empty for ASCII text. Lines in minified bundles
    /// are too long to scan from the start for every position.
    surpluses: Vec<u32>,
}

/// How many more bytes than UTF-16 units `bytes` has: one per continuation
/// byte, minus one per four-byte character (which is two units). `bytes` may
/// start or end inside a character, so the count wraps, but the counts of
/// adjacent slices still add up.
fn surplus(bytes: &[u8]) -> u32 {
    bytes.iter().fold(0, |surplus: u32, &byte| {
        let continuation = u32::from(byte & 0xC0 == 0x80);
        let four_bytes = u32::from(byte >= 0xF0);
        surplus.wrapping_add(continuation).wrapping_sub(four_bytes)
    })
}

impl<'s> Positions<'s> {
    pub fn new(source_text: &'s str) -> Self {
        let mut surpluses = Vec::new();
        if !source_text.is_ascii() {
            let chunks = source_text.as_bytes().chunks(SURPLUS_INTERVAL);
            surpluses.reserve_exact(chunks.len() + 1);
            let mut before = 0u32;
            for chunk in chunks {
                surpluses.push(before);
                before = before.wrapping_add(surplus(chunk));
            }
            surpluses.push(before);
        }
        Positions {
            source_text: source_text.as_bytes(),
            line_starts: line_starts(source_text),
            surpluses,
        }
    }

    fn surplus_before(&self, offset: usize) -> u32 {
        let chunk = offset / SURPLUS_INTERVAL;
        let counted = chunk * SURPLUS_INTERVAL;
        self.surpluses[chunk]
            .wrapping_add(surplus(&self.source_text[counted..offset]))
    }

    /// The 1-based line and 0-based column (UTF-16 units) of `offset`.
    pub fn line_column(&self, offset: u32) -> (u32, u32) {
        let offset = offset.min(self.source_text.len() as u32);
        let line = self.line_starts.partition_point(|&start| start <= offset);
        let start = self.line_starts[line - 1];
        let (from, to) = (start as usize, offset as usize);
        let surplus = if self.surpluses.is_empty() {
            0
        } else if to - from <= SURPLUS_INTERVAL {
            surplus(&self.source_text[from..to])
        } else {
            self.surplus_before(to)
                .wrapping_sub(self.surplus_before(from))
        };
        (line as u32, offset - start - surplus)
    }
}

pub fn compute_line_column(
    source_text: &str,
    byte_offset: i64,
) -> SourcePosition {
    let clamped = byte_offset.clamp(0, source_text.len() as i64) as u32;
    let (line, column) = Positions::new(source_text).line_column(clamped);
    SourcePosition {
        line: i64::from(line),
        column: i64::from(column),
    }
}

/// Byte offset of each line start. Lines end at LF, CR, CRLF, U+2028 or
/// U+2029, as in ECMAScript.
pub fn line_starts(source_text: &str) -> Vec<u32> {
    let bytes = source_text.as_bytes();
    let mut starts = vec![0];
    for (index, byte) in bytes.iter().enumerate() {
        let terminator_length = match byte {
            b'\n' => 1,
            b'\r' if bytes.get(index + 1) != Some(&b'\n') => 1,
            // U+2028 and U+2029 in UTF-8.
            0xE2 if matches!(
                bytes.get(index + 1..index + 3),
                Some([0x80, 0xA8 | 0xA9])
            ) =>
            {
                3
            }
            _ => continue,
        };
        starts.push((index + terminator_length) as u32);
    }
    starts
}

struct Instrumenter<'m> {
    positions: Positions<'m>,
    functions: Functions,
    originals: Option<Originals<'m>>,
    /// The enclosing classes and functions, innermost last. An anonymous one
    /// repeats its parent's entry.
    scopes: Vec<Scope>,
    name: Name,
    path: String,
    blocks: Vec<Block>,
    ids: BTreeSet<u32>,
}

#[derive(Clone, Copy)]
struct Scope {
    function: usize,
    original: Option<(u32, usize)>,
}

struct Function {
    path: Arc<str>,
    id_prefix: BlockIdPrefix,
    blocks_count: u32,
}

struct Functions {
    key: Arc<str>,
    functions: Vec<Function>,
    /// Doesn't include `<top>`.
    indexes: HashMap<Arc<str>, usize>,
}

impl Functions {
    fn new(key: Arc<str>, top: Arc<str>) -> Self {
        let top = Function {
            id_prefix: BlockIdPrefix::new(&key, &top),
            path: top,
            blocks_count: 0,
        };
        Functions {
            key,
            functions: vec![top],
            indexes: HashMap::new(),
        }
    }

    fn child(&mut self, parent: usize, name: &str, path: &mut String) -> usize {
        let path: &str = match parent {
            0 => name,
            _ => {
                path.clear();
                path.push_str(&self.functions[parent].path);
                path.push('.');
                path.push_str(name);
                path
            }
        };
        if path == TOP {
            return 0;
        }
        if let Some(&index) = self.indexes.get(path) {
            return index;
        }
        let path: Arc<str> = path.into();
        let index = self.functions.len();
        self.indexes.insert(path.clone(), index);
        self.functions.push(Function {
            id_prefix: BlockIdPrefix::new(&self.key, &path),
            path,
            blocks_count: 0,
        });
        index
    }
}

struct Originals<'m> {
    source_map: &'m SourceMap,
    sources: Vec<Option<Functions>>,
    top: Arc<str>,
}

impl Originals<'_> {
    fn functions(&mut self, original: &Original<'_>) -> &mut Functions {
        self.sources[original.source_index as usize].get_or_insert_with(|| {
            Functions::new(original.source.clone(), self.top.clone())
        })
    }
}

#[derive(Default)]
struct Name {
    script: String,
    original: String,
}

struct NameWriter<'i> {
    name: &'i mut Name,
    originals: Option<(&'i SourceMap, &'i Positions<'i>)>,
}

impl NameWriter<'_> {
    fn text(&mut self, text: &str) {
        self.name.script.push_str(text);
        if self.originals.is_some() {
            self.name.original.push_str(text);
        }
    }

    fn identifier(&mut self, span: Span, name: &str) {
        self.name.script.push_str(name);
        if let Some((source_map, positions)) = self.originals {
            let (line, column) = positions.line_column(span.start);
            let original = source_map.lookup_name(line, column).unwrap_or(name);
            self.name.original.push_str(original);
        }
    }

    fn mark(&self) -> (usize, usize) {
        (self.name.script.len(), self.name.original.len())
    }

    fn reset(&mut self, (script, original): (usize, usize)) {
        self.name.script.truncate(script);
        self.name.original.truncate(original);
    }
}

fn key_name(key: &ast::PropertyKey<'_>, out: &mut NameWriter<'_>) -> bool {
    match key {
        ast::PropertyKey::PrivateIdentifier(identifier) => {
            out.text("#");
            out.text(&identifier.name);
        }
        ast::PropertyKey::StaticIdentifier(identifier) => {
            out.identifier(identifier.span, &identifier.name);
        }
        _ => match key.static_name() {
            Some(name) => out.text(&name),
            None => return false,
        },
    }
    true
}

/// `a.b.c` for static member chains rooted at an identifier or `this`.
fn member_path(expression: &Expression<'_>, out: &mut NameWriter<'_>) -> bool {
    match expression {
        Expression::Identifier(identifier) => {
            out.identifier(identifier.span, &identifier.name);
        }
        Expression::ThisExpression(_) => out.text("this"),
        Expression::StaticMemberExpression(member) => {
            if !member_path(&member.object, out) {
                return false;
            }
            out.text(".");
            out.identifier(member.property.span, &member.property.name);
        }
        _ => return false,
    }
    true
}

fn target_name(
    target: &AssignmentTarget<'_>,
    out: &mut NameWriter<'_>,
) -> bool {
    match target {
        AssignmentTarget::StaticMemberExpression(member) => {
            if member_path(&member.object, out) {
                out.text(".");
            }
            out.identifier(member.property.span, &member.property.name);
        }
        AssignmentTarget::AssignmentTargetIdentifier(identifier) => {
            out.identifier(identifier.span, &identifier.name);
        }
        _ => match target.get_identifier_name() {
            Some(name) => out.text(name),
            None => return false,
        },
    }
    true
}

/// The name a function or class expression gets from its position.
/// `ancestors` starts at its parent. Object literal values are prefixed
/// with the object's name.
fn name_from_ancestors<'a, 't>(
    mut ancestors: impl Iterator<Item = Ancestor<'a, 't>>,
    out: &mut NameWriter<'_>,
) -> bool {
    let mark = out.mark();
    let named = match ancestors.next() {
        Some(Ancestor::VariableDeclaratorInit(declarator)) => {
            match declarator.id().get_binding_identifier() {
                Some(identifier) => {
                    out.identifier(identifier.span, &identifier.name);
                    true
                }
                None => false,
            }
        }
        Some(Ancestor::MethodDefinitionValue(method)) => {
            match method.kind() {
                ast::MethodDefinitionKind::Get => out.text("get "),
                ast::MethodDefinitionKind::Set => out.text("set "),
                _ => {}
            }
            key_name(method.key(), out)
        }
        Some(Ancestor::ObjectPropertyValue(property)) => {
            let in_object = matches!(
                ancestors.next(),
                Some(Ancestor::ObjectExpressionProperties(_))
            );
            if in_object && name_from_ancestors(ancestors, out) {
                out.text(".");
            }
            match property.kind() {
                ast::PropertyKind::Get => out.text("get "),
                ast::PropertyKind::Set => out.text("set "),
                ast::PropertyKind::Init => {}
            }
            key_name(property.key(), out)
        }
        Some(Ancestor::PropertyDefinitionValue(property)) => {
            key_name(property.key(), out)
        }
        Some(Ancestor::AssignmentExpressionRight(assignment)) => {
            target_name(assignment.left(), out)
        }
        _ => false,
    };
    if !named {
        out.reset(mark);
    }
    named
}

fn declared_name(
    identifier: Option<&ast::BindingIdentifier<'_>>,
    out: &mut NameWriter<'_>,
) -> bool {
    match identifier {
        Some(identifier) => {
            out.identifier(identifier.span, &identifier.name);
            true
        }
        None => false,
    }
}

fn id_unused(
    ids: &mut BTreeSet<u32>,
    prefix: BlockIdPrefix,
    ordinal: u32,
) -> u32 {
    let mut attempt = 0;
    let mut id = prefix.id_attempt(ordinal, attempt);
    while !ids.insert(id) {
        attempt += 1;
        id = prefix.id_attempt(ordinal, attempt);
    }
    id
}

impl Instrumenter<'_> {
    fn enter_scope(
        &mut self,
        start: u32,
        name: impl FnOnce(&mut NameWriter<'_>) -> bool,
    ) {
        let parent = *self.scopes.last().expect("no <top> scope");
        self.name.script.clear();
        self.name.original.clear();
        let source_map_with_names = self
            .originals
            .as_ref()
            .map(|originals| originals.source_map)
            .filter(|source_map| source_map.has_any_names());
        let named = name(&mut NameWriter {
            name: &mut self.name,
            originals: source_map_with_names
                .map(|source_map| (source_map, &self.positions)),
        });
        if !named {
            self.scopes.push(parent);
            return;
        }
        let function = self.functions.child(
            parent.function,
            &self.name.script,
            &mut self.path,
        );
        let mut original = parent.original;
        if let Some(originals) = &mut self.originals {
            let (line, column) = self.positions.line_column(start);
            if let Some(position) =
                originals.source_map.lookup_original(line, column)
            {
                let source = position.source_index;
                let parent = match parent.original {
                    Some((parent_source, index)) if parent_source == source => {
                        index
                    }
                    _ => 0,
                };
                let name = match source_map_with_names {
                    Some(_) => &self.name.original,
                    None => &self.name.script,
                };
                let functions = originals.functions(&position);
                let index = functions.child(parent, name, &mut self.path);
                original = Some((source, index));
            }
        }
        self.scopes.push(Scope { function, original });
    }

    fn exit_scope(&mut self) {
        self.scopes.pop();
    }

    fn new_block(&mut self, span: Span) -> u32 {
        let scope = *self.scopes.last().expect("no <top> scope");
        let (line, column) = self.positions.line_column(span.start);
        let function = &mut self.functions.functions[scope.function];
        let ordinal = function.blocks_count;
        function.blocks_count += 1;
        let script = self.functions.key.clone();
        let resolved = self.originals.as_mut().and_then(|originals| {
            let original =
                originals.source_map.lookup_original(line, column)?;
            Some((original, originals.functions(&original)))
        });
        let (id, block) = match resolved {
            None => {
                let id = id_unused(&mut self.ids, function.id_prefix, ordinal);
                let block = Block {
                    id: i64::from(id),
                    script: script.as_ref().into(),
                    function_name: function.path.as_ref().into(),
                    line: i64::from(line),
                    column: i64::from(column),
                    source: None,
                    source_line: None,
                    vendor: false,
                };
                (id, block)
            }
            Some((original, functions)) => {
                let index = match scope.original {
                    Some((source, index))
                        if source == original.source_index =>
                    {
                        index
                    }
                    _ => 0,
                };
                let function = &mut functions.functions[index];
                let id = id_unused(
                    &mut self.ids,
                    function.id_prefix,
                    function.blocks_count,
                );
                function.blocks_count += 1;
                let block = Block {
                    id: i64::from(id),
                    script: script.as_ref().into(),
                    function_name: function.path.as_ref().into(),
                    line: i64::from(line),
                    column: i64::from(column),
                    source: Some(original.source.as_ref().into()),
                    source_line: Some(i64::from(original.line)),
                    vendor: original.vendor,
                };
                (id, block)
            }
        };
        self.blocks.push(block);
        id
    }

    fn coverage_hooks<'b>(
        &mut self,
        ctx: &mut TraverseCtx<'b, ()>,
        span: Span,
    ) -> allocator::Vec<'b, Expression<'b>> {
        let antithesis_member = |name: &'static str| -> Expression<'b> {
            ctx.ast
                .member_expression_static(
                    SPAN,
                    ctx.ast.expression_identifier(SPAN, NAMESPACE),
                    ctx.ast.identifier_name(SPAN, name),
                    false,
                )
                .into()
        };

        let id = self.new_block(span);

        let branch_id = ctx.ast.expression_numeric_literal(
            SPAN,
            id as f64,
            None,
            ast::NumberBase::Decimal,
        );

        let edge_index = ctx.ast.expression_binary(
            SPAN,
            ctx.ast.expression_binary(
                SPAN,
                ctx.ast.expression_binary(
                    SPAN,
                    branch_id.clone_in_with_semantic_ids(ctx.ast.allocator),
                    ast::BinaryOperator::BitwiseXOR,
                    antithesis_member(LOCATION_PREVIOUS),
                ),
                ast::BinaryOperator::ShiftRightZeroFill,
                ctx.ast.expression_numeric_literal(
                    SPAN,
                    0.0,
                    None,
                    ast::NumberBase::Decimal,
                ),
            ),
            ast::BinaryOperator::Remainder,
            ctx.ast.expression_numeric_literal(
                SPAN,
                EDGE_MAP_SIZE as f64,
                None,
                ast::NumberBase::Decimal,
            ),
        );

        let edge_addition = ctx.ast.expression_assignment(
            SPAN,
            AssignmentOperator::Addition,
            AssignmentTarget::ComputedMemberExpression(
                ctx.ast.alloc_computed_member_expression(
                    SPAN,
                    antithesis_member(EDGES_CURRENT),
                    edge_index,
                    false,
                ),
            ),
            ctx.ast.expression_numeric_literal(
                SPAN,
                1.0,
                None,
                ast::NumberBase::Decimal,
            ),
        );

        let location_previous_update = ctx.ast.expression_assignment(
            SPAN,
            AssignmentOperator::Assign,
            AssignmentTarget::StaticMemberExpression(
                ctx.ast.alloc_static_member_expression(
                    SPAN,
                    ctx.ast.expression_identifier(SPAN, NAMESPACE),
                    ctx.ast.identifier_name(SPAN, LOCATION_PREVIOUS),
                    false,
                ),
            ),
            ctx.ast.expression_binary(
                SPAN,
                branch_id.clone_in_with_semantic_ids(ctx.ast.allocator),
                ast::BinaryOperator::ShiftRight,
                ctx.ast.expression_numeric_literal(
                    SPAN,
                    1.0,
                    None,
                    ast::NumberBase::Decimal,
                ),
            ),
        );

        let hits_cache_slot = || {
            ctx.ast.alloc_computed_member_expression(
                SPAN,
                antithesis_member(HITS_CACHE),
                ctx.ast.expression_numeric_literal(
                    SPAN,
                    (id as usize % HITS_CACHE_SIZE) as f64,
                    None,
                    ast::NumberBase::Decimal,
                ),
                false,
            )
        };
        let hit_add = ctx.ast.expression_call(
            SPAN,
            ctx.ast
                .member_expression_static(
                    SPAN,
                    antithesis_member(HITS),
                    ctx.ast.identifier_name(SPAN, "add"),
                    false,
                )
                .into(),
            None::<
                oxc::allocator::Box<'_, ast::TSTypeParameterInstantiation<'_>>,
            >,
            ctx.ast.vec1(ast::Argument::from(
                branch_id.clone_in_with_semantic_ids(ctx.ast.allocator),
            )),
            false,
        );
        let hit = ctx.ast.expression_logical(
            SPAN,
            ctx.ast.expression_binary(
                SPAN,
                Expression::ComputedMemberExpression(hits_cache_slot()),
                ast::BinaryOperator::StrictEquality,
                branch_id.clone_in_with_semantic_ids(ctx.ast.allocator),
            ),
            ast::LogicalOperator::Or,
            ctx.ast.expression_sequence(
                SPAN,
                ctx.ast.vec_from_array([
                    ctx.ast.expression_assignment(
                        SPAN,
                        AssignmentOperator::Assign,
                        AssignmentTarget::ComputedMemberExpression(
                            hits_cache_slot(),
                        ),
                        branch_id.clone_in_with_semantic_ids(ctx.ast.allocator),
                    ),
                    hit_add,
                ]),
            ),
        );

        ctx.ast
            .vec_from_array([edge_addition, location_previous_update, hit])
    }

    fn insert_coverage_hook<'b>(
        &mut self,
        ctx: &mut TraverseCtx<'b, ()>,
        statement: &'_ mut Statement<'b>,
        span: Span,
    ) {
        let hook_expressions = self.coverage_hooks(ctx, span);
        let mut statements =
            ctx.ast.vec_with_capacity(hook_expressions.len() + 1);
        for expression in hook_expressions {
            statements.push(ctx.ast.statement_expression(SPAN, expression));
        }
        if let Statement::BlockStatement(block_statement) = statement {
            block_statement.body.splice(0..0, statements);
        } else {
            statements.push(statement.take_in(ctx.ast.allocator));
            *statement = ctx.ast.statement_block(SPAN, statements);
        }
    }

    fn wrap_expression_with_coverage_hook<'b>(
        &mut self,
        ctx: &mut TraverseCtx<'b, ()>,
        expression: &'_ mut Expression<'b>,
    ) {
        let span = expression.span();
        let mut expressions = self.coverage_hooks(ctx, span);

        let expression_old = expression.take_in(ctx.ast.allocator);
        expressions.push(expression_old);

        *expression = ctx.ast.expression_sequence(SPAN, expressions);
    }
}

impl<'a> Traverse<'a, ()> for Instrumenter<'_> {
    fn enter_function(
        &mut self,
        function: &mut ast::Function<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.enter_scope(function.span.start, |out| {
            declared_name(function.id.as_ref(), out)
                || name_from_ancestors(ctx.ancestors(), out)
        });
    }

    fn exit_function(
        &mut self,
        _function: &mut ast::Function<'a>,
        _ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.exit_scope();
    }

    fn enter_arrow_function_expression(
        &mut self,
        function: &mut ast::ArrowFunctionExpression<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.enter_scope(function.span.start, |out| {
            name_from_ancestors(ctx.ancestors(), out)
        });
    }

    fn exit_arrow_function_expression(
        &mut self,
        _function: &mut ast::ArrowFunctionExpression<'a>,
        _ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.exit_scope();
    }

    fn enter_class(
        &mut self,
        class: &mut ast::Class<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.enter_scope(class.span.start, |out| {
            declared_name(class.id.as_ref(), out)
                || name_from_ancestors(ctx.ancestors(), out)
        });
    }

    fn exit_class(
        &mut self,
        _class: &mut ast::Class<'a>,
        _ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.exit_scope();
    }

    fn exit_conditional_expression(
        &mut self,
        expression: &mut ast::ConditionalExpression<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        self.wrap_expression_with_coverage_hook(
            ctx,
            &mut expression.consequent,
        );
        self.wrap_expression_with_coverage_hook(ctx, &mut expression.alternate);
    }

    fn exit_if_statement(
        &mut self,
        statement: &mut ast::IfStatement<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        let span = statement.consequent.span();
        self.insert_coverage_hook(ctx, &mut statement.consequent, span);

        let alternate_span = statement
            .alternate
            .as_ref()
            .map_or(statement.span, |alternate| alternate.span());
        let empty_block = ctx.ast.statement_block(SPAN, ctx.ast.vec());
        if statement.alternate.is_none() {
            statement.alternate = Some(empty_block);
        }
        let alternate = statement.alternate.as_mut().unwrap();

        self.insert_coverage_hook(ctx, alternate, alternate_span);
    }

    fn exit_for_statement(
        &mut self,
        statement: &mut ast::ForStatement<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        let span = statement.body.span();
        self.insert_coverage_hook(ctx, &mut statement.body, span);
    }

    fn exit_for_in_statement(
        &mut self,
        statement: &mut ast::ForInStatement<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        let span = statement.body.span();
        self.insert_coverage_hook(ctx, &mut statement.body, span);
    }

    fn exit_for_of_statement(
        &mut self,
        statement: &mut ast::ForOfStatement<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        let span = statement.body.span();
        self.insert_coverage_hook(ctx, &mut statement.body, span);
    }

    fn exit_switch_case(
        &mut self,
        node: &mut ast::SwitchCase<'a>,
        ctx: &mut TraverseCtx<'a, ()>,
    ) {
        let expressions = self.coverage_hooks(ctx, node.span);
        let mut statements = ctx.ast.vec_with_capacity(expressions.len() + 1);
        for expression in expressions {
            statements.push(ctx.ast.statement_expression(SPAN, expression));
        }
        node.consequent.splice(0..0, statements);
    }
}
