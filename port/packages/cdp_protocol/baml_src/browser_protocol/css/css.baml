// Generated from Chrome DevTools Protocol domain `CSS`. Do not edit.

/// Stylesheet type: "injected" for stylesheets injected via extension, "user-agent" for user-agent
/// stylesheets, "inspector" for stylesheets created by the inspector (i.e. those holding the "via
/// inspector" rules), "regular" for regular stylesheets.
type StyleSheetOrigin = "injected" | "user-agent" | "inspector" | "regular";

/// CSS rule collection for a single pseudo style.
class PseudoElementMatches {
    /// Pseudo element type.
    pseudo_type: root.browser_protocol.dom.PseudoType @json.rename("pseudoType"),
    /// Pseudo element custom ident.
    pseudo_identifier: string? @json.rename("pseudoIdentifier"),
    /// Matches of CSS rules applicable to the pseudo style.
    matches: RuleMatch[],

    @@json.omit_nulls
}

/// CSS style coming from animations with the name of the animation.
class CssAnimationStyle {
    /// The name of the animation.
    name: string?,
    /// The style coming from the animation.
    style: CssStyle,

    @@json.omit_nulls
}

/// Inherited CSS rule collection from ancestor node.
class InheritedStyleEntry {
    /// The ancestor node's inline style, if any, in the style inheritance chain.
    inline_style: CssStyle? @json.rename("inlineStyle"),
    /// Matches of CSS rules matching the ancestor node in the style inheritance chain.
    matched_css_rules: RuleMatch[] @json.rename("matchedCSSRules"),

    @@json.omit_nulls
}

/// Inherited CSS style collection for animated styles from ancestor node.
class InheritedAnimatedStyleEntry {
    /// Styles coming from the animations of the ancestor, if any, in the style inheritance chain.
    animation_styles: CssAnimationStyle[]? @json.rename("animationStyles"),
    /// The style coming from the transitions of the ancestor, if any, in the style inheritance chain.
    transitions_style: CssStyle? @json.rename("transitionsStyle"),

    @@json.omit_nulls
}

/// Inherited pseudo element matches from pseudos of an ancestor node.
class InheritedPseudoElementMatches {
    /// Matches of pseudo styles from the pseudos of an ancestor node.
    pseudo_elements: PseudoElementMatches[] @json.rename("pseudoElements"),
}

/// Match data for a CSS rule.
class RuleMatch {
    /// CSS rule in the match.
    rule: CssRule,
    /// Matching selector indices in the rule's selectorList selectors (0-based).
    matching_selectors: int[] @json.rename("matchingSelectors"),
}

/// Data for a simple selector (these are delimited by commas in a selector list).
class Value {
    /// Value text.
    text: string,
    /// Value range in the underlying resource (if available).
    range: SourceRange?,
    /// Specificity of the selector.
    specificity: Specificity?,

    @@json.omit_nulls
}

/// Contribution of an individual simple selector to specificity.
class SpecificityComponent {
    /// The simple selector text that contributes to specificity.
    text: string,
    /// The a component contribution.
    a: int,
    /// The b component contribution.
    b: int,
    /// The c component contribution.
    c: int,
}

/// Specificity:
/// https://drafts.csswg.org/selectors/#specificity-rules
class Specificity {
    /// The a component, which represents the number of ID selectors.
    a: int,
    /// The b component, which represents the number of class selectors, attributes selectors, and
    /// pseudo-classes.
    b: int,
    /// The c component, which represents the number of type selectors and pseudo-elements.
    c: int,
    /// Per-simple-selector contributions used to explain this specificity.
    components: SpecificityComponent[]?,

    @@json.omit_nulls
}

/// Selector list data.
class SelectorList {
    /// Selectors in the list.
    selectors: Value[],
    /// Rule selector text.
    text: string,
}

/// CSS stylesheet metainformation.
class CssStyleSheetHeader {
    /// The stylesheet identifier.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    /// Owner frame identifier.
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),
    /// Stylesheet resource URL. Empty if this is a constructed stylesheet created using
    /// new CSSStyleSheet() (but non-empty if this is a constructed stylesheet imported
    /// as a CSS module script).
    source_url: string @json.rename("sourceURL"),
    /// URL of source map associated with the stylesheet (if any).
    source_map_url: string? @json.rename("sourceMapURL"),
    /// Stylesheet origin.
    origin: StyleSheetOrigin,
    /// Stylesheet title.
    title: string,
    /// The backend id for the owner node of the stylesheet.
    owner_node: root.browser_protocol.dom.BackendNodeId? @json.rename("ownerNode"),
    /// Denotes whether the stylesheet is disabled.
    disabled: bool,
    /// Whether the sourceURL field value comes from the sourceURL comment.
    has_source_url: bool? @json.rename("hasSourceURL"),
    /// Whether this stylesheet is created for STYLE tag by parser. This flag is not set for
    /// document.written STYLE tags.
    is_inline: bool @json.rename("isInline"),
    /// Whether this stylesheet is mutable. Inline stylesheets become mutable
    /// after they have been modified via CSSOM API.
    /// `<link>` element's stylesheets become mutable only if DevTools modifies them.
    /// Constructed stylesheets (new CSSStyleSheet()) are mutable immediately after creation.
    is_mutable: bool @json.rename("isMutable"),
    /// True if this stylesheet is created through new CSSStyleSheet() or imported as a
    /// CSS module script.
    is_constructed: bool @json.rename("isConstructed"),
    /// Line offset of the stylesheet within the resource (zero based).
    start_line: float @json.rename("startLine"),
    /// Column offset of the stylesheet within the resource (zero based).
    start_column: float @json.rename("startColumn"),
    /// Size of the content (in characters).
    length: float,
    /// Line offset of the end of the stylesheet within the resource (zero based).
    end_line: float @json.rename("endLine"),
    /// Column offset of the end of the stylesheet within the resource (zero based).
    end_column: float @json.rename("endColumn"),
    /// If the style sheet was loaded from a network resource, this indicates when the resource failed to load
    loading_failed: bool? @json.rename("loadingFailed"),

    @@json.omit_nulls
}

/// CSS rule representation.
class CssRule {
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Rule selector data.
    selector_list: SelectorList @json.rename("selectorList"),
    /// Array of selectors from ancestor style rules, sorted by distance from the current rule.
    nesting_selectors: string[]? @json.rename("nestingSelectors"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// Associated style declaration.
    style: CssStyle,
    /// The BackendNodeId of the DOM node that constitutes the origin tree scope of this rule.
    origin_tree_scope_node_id: root.browser_protocol.dom.BackendNodeId?
        @json.rename("originTreeScopeNodeId"),
    /// Media list array (for rules involving media queries). The array enumerates media queries
    /// starting with the innermost one, going outwards.
    media: CssMedia[]?,
    /// Container query list array (for rules involving container queries).
    /// The array enumerates container queries starting with the innermost one, going outwards.
    container_queries: CssContainerQuery[]? @json.rename("containerQueries"),
    /// @supports CSS at-rule array.
    /// The array enumerates @supports at-rules starting with the innermost one, going outwards.
    supports: CssSupports[]?,
    /// Cascade layer array. Contains the layer hierarchy that this rule belongs to starting
    /// with the innermost layer and going outwards.
    layers: CssLayer[]?,
    /// @scope CSS at-rule array.
    /// The array enumerates @scope at-rules starting with the innermost one, going outwards.
    scopes: CssScope[]?,
    /// The array keeps the types of ancestor CSSRules from the innermost going outwards.
    rule_types: CssRuleType[]? @json.rename("ruleTypes"),
    /// @starting-style CSS at-rule array.
    /// The array enumerates @starting-style at-rules starting with the innermost one, going outwards.
    starting_styles: CssStartingStyle[]? @json.rename("startingStyles"),
    /// @navigation CSS at-rule array.
    /// The array enumerates @navigation at-rules starting with the innermost one, going outwards.
    navigations: CssNavigation[]?,

    @@json.omit_nulls
}

/// Enum indicating the type of a CSS rule, used to represent the order of a style rule's ancestors.
/// This list only contains rule types that are collected during the ancestor rule collection.
type CssRuleType = "MediaRule"
    | "SupportsRule"
    | "ContainerRule"
    | "LayerRule"
    | "ScopeRule"
    | "StyleRule"
    | "StartingStyleRule"
    | "NavigationRule";

/// CSS coverage information.
class RuleUsage {
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    /// Offset of the start of the rule (including selector) from the beginning of the stylesheet.
    start_offset: float @json.rename("startOffset"),
    /// Offset of the end of the rule body from the beginning of the stylesheet.
    end_offset: float @json.rename("endOffset"),
    /// Indicates whether the rule was actually used by some element in the page.
    used: bool,
}

/// Text range within a resource. All numbers are zero-based.
class SourceRange {
    /// Start line of range.
    start_line: int @json.rename("startLine"),
    /// Start column of range (inclusive).
    start_column: int @json.rename("startColumn"),
    /// End line of range
    end_line: int @json.rename("endLine"),
    /// End column of range (exclusive).
    end_column: int @json.rename("endColumn"),
}

class ShorthandEntry {
    /// Shorthand name.
    name: string,
    /// Shorthand value.
    value: string,
    /// Whether the property has "!important" annotation (implies `false` if absent).
    important: bool?,

    @@json.omit_nulls
}

class CssComputedStyleProperty {
    /// Computed style property name.
    name: string,
    /// Computed style property value.
    value: string,
}

class ComputedStyleExtraFields {
    /// Returns whether or not this node is being rendered with base appearance,
    /// which happens when it has its appearance property set to base/base-select
    /// or it is in the subtree of an element being rendered with base appearance.
    is_appearance_base: bool @json.rename("isAppearanceBase"),
}

/// CSS style representation.
class CssStyle {
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// CSS properties in the style.
    css_properties: CssProperty[] @json.rename("cssProperties"),
    /// Computed values for all shorthands found in the style.
    shorthand_entries: ShorthandEntry[] @json.rename("shorthandEntries"),
    /// Style declaration text (if available).
    css_text: string? @json.rename("cssText"),
    /// Style declaration range in the enclosing stylesheet (if available).
    range: SourceRange?,

    @@json.omit_nulls
}

/// CSS property declaration data.
class CssProperty {
    /// The property name.
    name: string,
    /// The property value.
    value: string,
    /// Whether the property has "!important" annotation (implies `false` if absent).
    important: bool?,
    /// Whether the property is implicit (implies `false` if absent).
    implicit: bool?,
    /// The full property text as specified in the style.
    text: string?,
    /// Whether the property is understood by the browser (implies `true` if absent).
    parsed_ok: bool? @json.rename("parsedOk"),
    /// Whether the property is disabled by the user (present for source-based properties only).
    disabled: bool?,
    /// The entire property range in the enclosing style declaration (if available).
    range: SourceRange?,
    /// Parsed longhand components of this property if it is a shorthand.
    /// This field will be empty if the given property is not a shorthand.
    longhand_properties: CssProperty[]? @json.rename("longhandProperties"),

    @@json.omit_nulls
}

/// Source of the media query: "mediaRule" if specified by a @media rule, "importRule" if
/// specified by an @import rule, "linkedSheet" if specified by a "media" attribute in a linked
/// stylesheet's LINK tag, "inlineSheet" if specified by a "media" attribute in an inline
/// stylesheet's STYLE tag.
type CssMediaSource = "mediaRule" | "importRule" | "linkedSheet" | "inlineSheet";

/// CSS media rule descriptor.
class CssMedia {
    /// Media query text.
    text: string,
    /// Source of the media query: "mediaRule" if specified by a @media rule, "importRule" if
    /// specified by an @import rule, "linkedSheet" if specified by a "media" attribute in a linked
    /// stylesheet's LINK tag, "inlineSheet" if specified by a "media" attribute in an inline
    /// stylesheet's STYLE tag.
    source: CssMediaSource,
    /// URL of the document containing the media query description.
    source_url: string? @json.rename("sourceURL"),
    /// The associated rule (@media or @import) header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Array of media queries.
    media_list: MediaQuery[]? @json.rename("mediaList"),

    @@json.omit_nulls
}

/// Media query descriptor.
class MediaQuery {
    /// Array of media query expressions.
    expressions: MediaQueryExpression[],
    /// Whether the media query condition is satisfied.
    active: bool,
}

/// Media query expression descriptor.
class MediaQueryExpression {
    /// Media query expression value.
    value: float,
    /// Media query expression units.
    unit: string,
    /// Media query expression feature.
    feature: string,
    /// The associated range of the value text in the enclosing stylesheet (if available).
    value_range: SourceRange? @json.rename("valueRange"),
    /// Computed length of media query expression (if applicable).
    computed_length: float? @json.rename("computedLength"),

    @@json.omit_nulls
}

/// CSS container query rule descriptor.
class CssContainerQuery {
    /// The associated rule header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Optional name for the container.
    name: string?,
    /// Optional physical axes queried for the container.
    physical_axes: root.browser_protocol.dom.PhysicalAxes? @json.rename("physicalAxes"),
    /// Optional logical axes queried for the container.
    logical_axes: root.browser_protocol.dom.LogicalAxes? @json.rename("logicalAxes"),
    /// true if the query contains scroll-state() queries.
    queries_scroll_state: bool? @json.rename("queriesScrollState"),
    /// true if the query contains anchored() queries.
    queries_anchored: bool? @json.rename("queriesAnchored"),
    /// CSSContainerRule.conditionText
    condition_text: string @json.rename("conditionText"),

    @@json.omit_nulls
}

/// CSS Supports at-rule descriptor.
class CssSupports {
    /// Supports rule text.
    text: string,
    /// Whether the supports condition is satisfied.
    active: bool,
    /// The associated rule header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),

    @@json.omit_nulls
}

/// CSS Navigation at-rule descriptor.
class CssNavigation {
    /// Navigation rule text.
    text: string,
    /// Whether the navigation condition is satisfied.
    active: bool?,
    /// The associated rule header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),

    @@json.omit_nulls
}

/// CSS Scope at-rule descriptor.
class CssScope {
    /// Scope rule text.
    text: string,
    /// The associated rule header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),

    @@json.omit_nulls
}

/// CSS Layer at-rule descriptor.
class CssLayer {
    /// Layer name.
    text: string,
    /// The associated rule header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),

    @@json.omit_nulls
}

/// CSS Starting Style at-rule descriptor.
class CssStartingStyle {
    /// The associated rule header range in the enclosing stylesheet (if
    /// available).
    range: SourceRange?,
    /// Identifier of the stylesheet containing this object (if exists).
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),

    @@json.omit_nulls
}

/// CSS Layer data.
class CssLayerData {
    /// Layer name.
    name: string,
    /// Direct sub-layers
    sub_layers: CssLayerData[]? @json.rename("subLayers"),
    /// Layer order. The order determines the order of the layer in the cascade order.
    /// A higher number has higher priority in the cascade order.
    order: float,

    @@json.omit_nulls
}

/// Information about amount of glyphs that were rendered with given font.
class PlatformFontUsage {
    /// Font's family name reported by platform.
    family_name: string @json.rename("familyName"),
    /// Font's PostScript name reported by platform.
    post_script_name: string @json.rename("postScriptName"),
    /// Indicates if the font was downloaded or resolved locally.
    is_custom_font: bool @json.rename("isCustomFont"),
    /// Amount of glyphs that were rendered with this font.
    glyph_count: float @json.rename("glyphCount"),
}

/// Information about font variation axes for variable fonts
class FontVariationAxis {
    /// The font-variation-setting tag (a.k.a. "axis tag").
    tag: string,
    /// Human-readable variation name in the default language (normally, "en").
    name: string,
    /// The minimum value (inclusive) the font supports for this tag.
    min_value: float @json.rename("minValue"),
    /// The maximum value (inclusive) the font supports for this tag.
    max_value: float @json.rename("maxValue"),
    /// The default value.
    default_value: float @json.rename("defaultValue"),
}

/// Properties of a web font: https://www.w3.org/TR/2008/REC-CSS2-20080411/fonts.html#font-descriptions
/// and additional information such as platformFontFamily and fontVariationAxes.
class FontFace {
    /// The font-family.
    font_family: string @json.rename("fontFamily"),
    /// The font-style.
    font_style: string @json.rename("fontStyle"),
    /// The font-variant.
    font_variant: string @json.rename("fontVariant"),
    /// The font-weight.
    font_weight: string @json.rename("fontWeight"),
    /// The font-stretch.
    font_stretch: string @json.rename("fontStretch"),
    /// The font-display.
    font_display: string @json.rename("fontDisplay"),
    /// The unicode-range.
    unicode_range: string @json.rename("unicodeRange"),
    /// The src.
    src: string,
    /// The resolved platform font family
    platform_font_family: string @json.rename("platformFontFamily"),
    /// Available variation settings (a.k.a. "axes").
    font_variation_axes: FontVariationAxis[]? @json.rename("fontVariationAxes"),

    @@json.omit_nulls
}

/// CSS try rule representation.
class CssTryRule {
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// Associated style declaration.
    style: CssStyle,

    @@json.omit_nulls
}

/// CSS @position-try rule representation.
class CssPositionTryRule {
    /// The prelude dashed-ident name
    name: Value,
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// Associated style declaration.
    style: CssStyle,
    active: bool,

    @@json.omit_nulls
}

/// CSS keyframes rule representation.
class CssKeyframesRule {
    /// Animation name.
    animation_name: Value @json.rename("animationName"),
    /// List of keyframes.
    keyframes: CssKeyframeRule[],
}

/// Representation of a custom property registration through CSS.registerProperty
class CssPropertyRegistration {
    property_name: string @json.rename("propertyName"),
    initial_value: Value? @json.rename("initialValue"),
    inherits: bool,
    syntax: string,

    @@json.omit_nulls
}

/// Type of at-rule.
type CssAtRuleType = "font-face" | "font-feature-values" | "font-palette-values" | "counter-style";

/// Subsection of font-feature-values, if this is a subsection.
type CssAtRuleSubsection = "swash"
    | "annotation"
    | "ornaments"
    | "stylistic"
    | "styleset"
    | "character-variant";

/// CSS generic @rule representation.
class CssAtRule {
    /// Type of at-rule.
    type_: CssAtRuleType @json.rename("type"),
    /// Subsection of font-feature-values, if this is a subsection.
    subsection: CssAtRuleSubsection?,
    /// LINT.ThenChange(//third_party/blink/renderer/core/inspector/inspector_style_sheet.cc:FontVariantAlternatesFeatureType,//third_party/blink/renderer/core/inspector/inspector_css_agent.cc:FontVariantAlternatesFeatureType)
    /// Associated name, if applicable.
    name: Value?,
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// Associated style declaration.
    style: CssStyle,

    @@json.omit_nulls
}

/// CSS property at-rule representation.
class CssPropertyRule {
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// Associated property name.
    property_name: Value @json.rename("propertyName"),
    /// Associated style declaration.
    style: CssStyle,

    @@json.omit_nulls
}

/// CSS function argument representation.
class CssFunctionParameter {
    /// The parameter name.
    name: string,
    /// The parameter type.
    type_: string @json.rename("type"),
}

/// CSS function conditional block representation.
class CssFunctionConditionNode {
    /// Media query for this conditional block. Only one type of condition should be set.
    media: CssMedia?,
    /// Container query for this conditional block. Only one type of condition should be set.
    container_queries: CssContainerQuery? @json.rename("containerQueries"),
    /// @supports CSS at-rule condition. Only one type of condition should be set.
    supports: CssSupports?,
    /// @navigation condition. Only one type of condition should be set.
    navigation: CssNavigation?,
    /// Block body.
    children: CssFunctionNode[],
    /// The condition text.
    condition_text: string @json.rename("conditionText"),

    @@json.omit_nulls
}

/// Section of the body of a CSS function rule.
class CssFunctionNode {
    /// A conditional block. If set, style should not be set.
    condition: CssFunctionConditionNode?,
    /// Values set by this node. If set, condition should not be set.
    style: CssStyle?,

    @@json.omit_nulls
}

/// CSS function at-rule representation.
class CssFunctionRule {
    /// Name of the function.
    name: Value,
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// List of parameters.
    parameters: CssFunctionParameter[],
    /// Function body.
    children: CssFunctionNode[],
    /// The BackendNodeId of the DOM node that constitutes the origin tree scope of this rule.
    origin_tree_scope_node_id: root.browser_protocol.dom.BackendNodeId?
        @json.rename("originTreeScopeNodeId"),

    @@json.omit_nulls
}

/// CSS keyframe rule representation.
class CssKeyframeRule {
    /// The css style sheet identifier (absent for user agent stylesheet and user-specified
    /// stylesheet rules) this rule came from.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId? @json.rename("styleSheetId"),
    /// Parent stylesheet's origin.
    origin: StyleSheetOrigin,
    /// Associated key text.
    key_text: Value @json.rename("keyText"),
    /// Associated style declaration.
    style: CssStyle,

    @@json.omit_nulls
}

/// A descriptor of operation to mutate style declaration text.
class StyleDeclarationEdit {
    /// The css style sheet identifier.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    /// The range of the style text in the enclosing stylesheet.
    range: SourceRange,
    /// New style text.
    text: string,
}

/// Inserts a new rule with the given `ruleText` in a stylesheet with given `styleSheetId`, at the
/// position specified by `location`.
class AddRuleParams {
    /// The css style sheet identifier where a new rule should be inserted.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    /// The text of a new rule.
    rule_text: string @json.rename("ruleText"),
    /// Text position of a new rule in the target style sheet.
    location: SourceRange,
    /// NodeId for the DOM node in whose context custom property declarations for registered properties should be
    /// validated. If omitted, declarations in the new rule text can only be validated statically, which may produce
    /// incorrect results if the declaration contains a var() for example.
    node_for_property_syntax_validation: root.browser_protocol.dom.NodeId?
        @json.rename("nodeForPropertySyntaxValidation"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.addRule"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.addRule"
        }
    }

    implements cdp_types.Command {
        type Response = AddRuleReturns;
    }
}

/// Inserts a new rule with the given `ruleText` in a stylesheet with given `styleSheetId`, at the
/// position specified by `location`.
class AddRuleReturns {
    /// The newly created rule.
    rule: CssRule,
}

/// Returns all class names from specified stylesheet.
class CollectClassNamesParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.collectClassNames"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.collectClassNames"
        }
    }

    implements cdp_types.Command {
        type Response = CollectClassNamesReturns;
    }
}

/// Returns all class names from specified stylesheet.
class CollectClassNamesReturns {
    /// Class name list.
    class_names: string[] @json.rename("classNames"),
}

/// Creates a new special "via-inspector" stylesheet in the frame with given `frameId`.
class CreateStyleSheetParams {
    /// Identifier of the frame where "via-inspector" stylesheet should be created.
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),
    /// If true, creates a new stylesheet for every call. If false,
    /// returns a stylesheet previously created by a call with force=false
    /// for the frame's document if it exists or creates a new stylesheet
    /// (default: false).
    force: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.createStyleSheet"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.createStyleSheet"
        }
    }

    implements cdp_types.Command {
        type Response = CreateStyleSheetReturns;
    }
}

/// Creates a new special "via-inspector" stylesheet in the frame with given `frameId`.
class CreateStyleSheetReturns {
    /// Identifier of the created "via-inspector" stylesheet.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
}

/// Disables the CSS agent for the given page.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables the CSS agent for the given page.
class DisableReturns {}

/// Enables the CSS agent for the given page. Clients should not assume that the CSS agent has been
/// enabled until the result of this command is received.
class EnableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables the CSS agent for the given page. Clients should not assume that the CSS agent has been
/// enabled until the result of this command is received.
class EnableReturns {}

/// Ensures that the given node will have specified pseudo-classes whenever its style is computed by
/// the browser.
class ForcePseudoStateParams {
    /// The element id for which to force the pseudo state.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// Element pseudo classes to force when computing the element's style.
    forced_pseudo_classes: string[] @json.rename("forcedPseudoClasses"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.forcePseudoState"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.forcePseudoState"
        }
    }

    implements cdp_types.Command {
        type Response = ForcePseudoStateReturns;
    }
}

/// Ensures that the given node will have specified pseudo-classes whenever its style is computed by
/// the browser.
class ForcePseudoStateReturns {}

/// Ensures that the given node is in its starting-style state.
class ForceStartingStyleParams {
    /// The element id for which to force the starting-style state.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// Boolean indicating if this is on or off.
    forced: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.forceStartingStyle"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.forceStartingStyle"
        }
    }

    implements cdp_types.Command {
        type Response = ForceStartingStyleReturns;
    }
}

/// Ensures that the given node is in its starting-style state.
class ForceStartingStyleReturns {}

/// Forces a position-try option for the given node.
class ForcePositionTryOptionParams {
    /// The element id for which to force the position-try option.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// The 1-based index of the position-try fallback option, 0 for base position (no fallback),
    /// or omitted to clear the forced state.
    index: int?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.forcePositionTryOption"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.forcePositionTryOption"
        }
    }

    implements cdp_types.Command {
        type Response = ForcePositionTryOptionReturns;
    }
}

/// Forces a position-try option for the given node.
class ForcePositionTryOptionReturns {}

class GetBackgroundColorsParams {
    /// Id of the node to get background colors for.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getBackgroundColors"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getBackgroundColors"
        }
    }

    implements cdp_types.Command {
        type Response = GetBackgroundColorsReturns;
    }
}

class GetBackgroundColorsReturns {
    /// The range of background colors behind this element, if it contains any visible text. If no
    /// visible text is present, this will be undefined. In the case of a flat background color,
    /// this will consist of simply that color. In the case of a gradient, this will consist of each
    /// of the color stops. For anything more complicated, this will be an empty array. Images will
    /// be ignored (as if the image had failed to load).
    background_colors: string[]? @json.rename("backgroundColors"),
    /// The computed font size for this node, as a CSS computed value string (e.g. '12px').
    computed_font_size: string? @json.rename("computedFontSize"),
    /// The computed font weight for this node, as a CSS computed value string (e.g. 'normal' or
    /// '100').
    computed_font_weight: string? @json.rename("computedFontWeight"),

    @@json.omit_nulls
}

/// Returns the computed style for a DOM node identified by `nodeId`.
class GetComputedStyleForNodeParams {
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getComputedStyleForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getComputedStyleForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetComputedStyleForNodeReturns;
    }
}

/// Returns the computed style for a DOM node identified by `nodeId`.
class GetComputedStyleForNodeReturns {
    /// Computed style for the specified DOM node.
    computed_style: CssComputedStyleProperty[] @json.rename("computedStyle"),
    /// A list of non-standard "extra fields" which blink stores alongside each
    /// computed style.
    extra_fields: ComputedStyleExtraFields @json.rename("extraFields"),
}

/// Resolve the specified values in the context of the provided element.
/// For example, a value of '1em' is evaluated according to the computed
/// 'font-size' of the element and a value 'calc(1px + 2px)' will be
/// resolved to '3px'.
/// If the `propertyName` was specified the `values` are resolved as if
/// they were property's declaration. If a value cannot be parsed according
/// to the provided property syntax, the value is parsed using combined
/// syntax as if null `propertyName` was provided. If the value cannot be
/// resolved even then, return the provided value without any changes.
/// Note: this function currently does not resolve CSS random() function,
/// it returns unmodified random() function parts.`
class ResolveValuesParams {
    /// Cascade-dependent keywords (revert/revert-layer) do not work.
    values: string[],
    /// Id of the node in whose context the expression is evaluated
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// Only longhands and custom property names are accepted.
    property_name: string? @json.rename("propertyName"),
    /// Pseudo element type, only works for pseudo elements that generate
    /// elements in the tree, such as ::before and ::after.
    pseudo_type: root.browser_protocol.dom.PseudoType? @json.rename("pseudoType"),
    /// Pseudo element custom ident.
    pseudo_identifier: string? @json.rename("pseudoIdentifier"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.resolveValues"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.resolveValues"
        }
    }

    implements cdp_types.Command {
        type Response = ResolveValuesReturns;
    }
}

/// Resolve the specified values in the context of the provided element.
/// For example, a value of '1em' is evaluated according to the computed
/// 'font-size' of the element and a value 'calc(1px + 2px)' will be
/// resolved to '3px'.
/// If the `propertyName` was specified the `values` are resolved as if
/// they were property's declaration. If a value cannot be parsed according
/// to the provided property syntax, the value is parsed using combined
/// syntax as if null `propertyName` was provided. If the value cannot be
/// resolved even then, return the provided value without any changes.
/// Note: this function currently does not resolve CSS random() function,
/// it returns unmodified random() function parts.`
class ResolveValuesReturns {
    results: string[],
}

class GetLonghandPropertiesParams {
    shorthand_name: string @json.rename("shorthandName"),
    value: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getLonghandProperties"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getLonghandProperties"
        }
    }

    implements cdp_types.Command {
        type Response = GetLonghandPropertiesReturns;
    }
}

class GetLonghandPropertiesReturns {
    longhand_properties: CssProperty[] @json.rename("longhandProperties"),
}

/// Returns the styles defined inline (explicitly in the "style" attribute and implicitly, using DOM
/// attributes) for a DOM node identified by `nodeId`.
class GetInlineStylesForNodeParams {
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getInlineStylesForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getInlineStylesForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetInlineStylesForNodeReturns;
    }
}

/// Returns the styles defined inline (explicitly in the "style" attribute and implicitly, using DOM
/// attributes) for a DOM node identified by `nodeId`.
class GetInlineStylesForNodeReturns {
    /// Inline style for the specified DOM node.
    inline_style: CssStyle? @json.rename("inlineStyle"),
    /// Attribute-defined element style (e.g. resulting from "width=20 height=100%").
    attributes_style: CssStyle? @json.rename("attributesStyle"),

    @@json.omit_nulls
}

/// Returns the styles coming from animations & transitions
/// including the animation & transition styles coming from inheritance chain.
class GetAnimatedStylesForNodeParams {
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getAnimatedStylesForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getAnimatedStylesForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetAnimatedStylesForNodeReturns;
    }
}

/// Returns the styles coming from animations & transitions
/// including the animation & transition styles coming from inheritance chain.
class GetAnimatedStylesForNodeReturns {
    /// Styles coming from animations.
    animation_styles: CssAnimationStyle[]? @json.rename("animationStyles"),
    /// Style coming from transitions.
    transitions_style: CssStyle? @json.rename("transitionsStyle"),
    /// Inherited style entries for animationsStyle and transitionsStyle from
    /// the inheritance chain of the element.
    inherited: InheritedAnimatedStyleEntry[]?,

    @@json.omit_nulls
}

/// Returns requested styles for a DOM node identified by `nodeId`.
class GetMatchedStylesForNodeParams {
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getMatchedStylesForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getMatchedStylesForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetMatchedStylesForNodeReturns;
    }
}

/// Returns requested styles for a DOM node identified by `nodeId`.
class GetMatchedStylesForNodeReturns {
    /// Inline style for the specified DOM node.
    inline_style: CssStyle? @json.rename("inlineStyle"),
    /// Attribute-defined element style (e.g. resulting from "width=20 height=100%").
    attributes_style: CssStyle? @json.rename("attributesStyle"),
    /// CSS rules matching this node, from all applicable stylesheets.
    matched_css_rules: RuleMatch[]? @json.rename("matchedCSSRules"),
    /// Pseudo style matches for this node.
    pseudo_elements: PseudoElementMatches[]? @json.rename("pseudoElements"),
    /// A chain of inherited styles (from the immediate node parent up to the DOM tree root).
    inherited: InheritedStyleEntry[]?,
    /// A chain of inherited pseudo element styles (from the immediate node parent up to the DOM tree root).
    inherited_pseudo_elements: InheritedPseudoElementMatches[]?
        @json.rename("inheritedPseudoElements"),
    /// A list of CSS keyframed animations matching this node.
    css_keyframes_rules: CssKeyframesRule[]? @json.rename("cssKeyframesRules"),
    /// A list of CSS @position-try rules matching this node, based on the position-try-fallbacks property.
    css_position_try_rules: CssPositionTryRule[]? @json.rename("cssPositionTryRules"),
    /// Index of the active fallback in the applied position-try-fallback property,
    /// will not be set if there is no active position-try fallback.
    active_position_fallback_index: int? @json.rename("activePositionFallbackIndex"),
    /// A list of CSS at-property rules matching this node.
    css_property_rules: CssPropertyRule[]? @json.rename("cssPropertyRules"),
    /// A list of CSS property registrations matching this node.
    css_property_registrations: CssPropertyRegistration[]? @json.rename("cssPropertyRegistrations"),
    /// A list of simple @rules matching this node or its pseudo-elements.
    css_at_rules: CssAtRule[]? @json.rename("cssAtRules"),
    /// Id of the first parent element that does not have display: contents.
    parent_layout_node_id: root.browser_protocol.dom.NodeId? @json.rename("parentLayoutNodeId"),
    /// A list of CSS at-function rules referenced by styles of this node.
    css_function_rules: CssFunctionRule[]? @json.rename("cssFunctionRules"),

    @@json.omit_nulls
}

/// Returns the values of the default UA-defined environment variables used in env()
class GetEnvironmentVariablesParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getEnvironmentVariables"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getEnvironmentVariables"
        }
    }

    implements cdp_types.Command {
        type Response = GetEnvironmentVariablesReturns;
    }
}

/// Returns the values of the default UA-defined environment variables used in env()
class GetEnvironmentVariablesReturns {
    environment_variables: baml.json.json @json.rename("environmentVariables"),
}

/// Returns all media queries parsed by the rendering engine.
class GetMediaQueriesParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getMediaQueries"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getMediaQueries"
        }
    }

    implements cdp_types.Command {
        type Response = GetMediaQueriesReturns;
    }
}

/// Returns all media queries parsed by the rendering engine.
class GetMediaQueriesReturns {
    medias: CssMedia[],
}

/// Requests information about platform fonts which we used to render child TextNodes in the given
/// node.
class GetPlatformFontsForNodeParams {
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getPlatformFontsForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getPlatformFontsForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetPlatformFontsForNodeReturns;
    }
}

/// Requests information about platform fonts which we used to render child TextNodes in the given
/// node.
class GetPlatformFontsForNodeReturns {
    /// Usage statistics for every employed platform font.
    fonts: PlatformFontUsage[],
}

/// Returns the current textual content for a stylesheet.
class GetStyleSheetTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getStyleSheetText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getStyleSheetText"
        }
    }

    implements cdp_types.Command {
        type Response = GetStyleSheetTextReturns;
    }
}

/// Returns the current textual content for a stylesheet.
class GetStyleSheetTextReturns {
    /// The stylesheet text.
    text: string,
}

/// Returns all layers parsed by the rendering engine for the tree scope of a node.
/// Given a DOM element identified by nodeId, getLayersForNode returns the root
/// layer for the nearest ancestor document or shadow root. The layer root contains
/// the full layer tree for the tree scope and their ordering.
class GetLayersForNodeParams {
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getLayersForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getLayersForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetLayersForNodeReturns;
    }
}

/// Returns all layers parsed by the rendering engine for the tree scope of a node.
/// Given a DOM element identified by nodeId, getLayersForNode returns the root
/// layer for the nearest ancestor document or shadow root. The layer root contains
/// the full layer tree for the tree scope and their ordering.
class GetLayersForNodeReturns {
    root_layer: CssLayerData @json.rename("rootLayer"),
}

/// Given a CSS selector text and a style sheet ID, getLocationForSelector
/// returns an array of locations of the CSS selector in the style sheet.
class GetLocationForSelectorParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    selector_text: string @json.rename("selectorText"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.getLocationForSelector"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.getLocationForSelector"
        }
    }

    implements cdp_types.Command {
        type Response = GetLocationForSelectorReturns;
    }
}

/// Given a CSS selector text and a style sheet ID, getLocationForSelector
/// returns an array of locations of the CSS selector in the style sheet.
class GetLocationForSelectorReturns {
    ranges: SourceRange[],
}

/// Starts tracking the given node for the computed style updates
/// and whenever the computed style is updated for node, it queues
/// a `computedStyleUpdated` event with throttling.
/// There can only be 1 node tracked for computed style updates
/// so passing a new node id removes tracking from the previous node.
/// Pass `undefined` to disable tracking.
class TrackComputedStyleUpdatesForNodeParams {
    node_id: root.browser_protocol.dom.NodeId? @json.rename("nodeId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.trackComputedStyleUpdatesForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.trackComputedStyleUpdatesForNode"
        }
    }

    implements cdp_types.Command {
        type Response = TrackComputedStyleUpdatesForNodeReturns;
    }
}

/// Starts tracking the given node for the computed style updates
/// and whenever the computed style is updated for node, it queues
/// a `computedStyleUpdated` event with throttling.
/// There can only be 1 node tracked for computed style updates
/// so passing a new node id removes tracking from the previous node.
/// Pass `undefined` to disable tracking.
class TrackComputedStyleUpdatesForNodeReturns {}

/// Starts tracking the given computed styles for updates. The specified array of properties
/// replaces the one previously specified. Pass empty array to disable tracking.
/// Use takeComputedStyleUpdates to retrieve the list of nodes that had properties modified.
/// The changes to computed style properties are only tracked for nodes pushed to the front-end
/// by the DOM agent. If no changes to the tracked properties occur after the node has been pushed
/// to the front-end, no updates will be issued for the node.
class TrackComputedStyleUpdatesParams {
    properties_to_track: CssComputedStyleProperty[] @json.rename("propertiesToTrack"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.trackComputedStyleUpdates"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.trackComputedStyleUpdates"
        }
    }

    implements cdp_types.Command {
        type Response = TrackComputedStyleUpdatesReturns;
    }
}

/// Starts tracking the given computed styles for updates. The specified array of properties
/// replaces the one previously specified. Pass empty array to disable tracking.
/// Use takeComputedStyleUpdates to retrieve the list of nodes that had properties modified.
/// The changes to computed style properties are only tracked for nodes pushed to the front-end
/// by the DOM agent. If no changes to the tracked properties occur after the node has been pushed
/// to the front-end, no updates will be issued for the node.
class TrackComputedStyleUpdatesReturns {}

/// Polls the next batch of computed style updates.
class TakeComputedStyleUpdatesParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.takeComputedStyleUpdates"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.takeComputedStyleUpdates"
        }
    }

    implements cdp_types.Command {
        type Response = TakeComputedStyleUpdatesReturns;
    }
}

/// Polls the next batch of computed style updates.
class TakeComputedStyleUpdatesReturns {
    /// The list of node Ids that have their tracked computed styles updated.
    node_ids: root.browser_protocol.dom.NodeId[] @json.rename("nodeIds"),
}

/// Find a rule with the given active property for the given node and set the new value for this
/// property
class SetEffectivePropertyValueForNodeParams {
    /// The element id for which to set property.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    property_name: string @json.rename("propertyName"),
    value: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setEffectivePropertyValueForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setEffectivePropertyValueForNode"
        }
    }

    implements cdp_types.Command {
        type Response = SetEffectivePropertyValueForNodeReturns;
    }
}

/// Find a rule with the given active property for the given node and set the new value for this
/// property
class SetEffectivePropertyValueForNodeReturns {}

/// Modifies the property rule property name.
class SetPropertyRulePropertyNameParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    property_name: string @json.rename("propertyName"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setPropertyRulePropertyName"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setPropertyRulePropertyName"
        }
    }

    implements cdp_types.Command {
        type Response = SetPropertyRulePropertyNameReturns;
    }
}

/// Modifies the property rule property name.
class SetPropertyRulePropertyNameReturns {
    /// The resulting key text after modification.
    property_name: Value @json.rename("propertyName"),
}

/// Modifies the keyframe rule key text.
class SetKeyframeKeyParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    key_text: string @json.rename("keyText"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setKeyframeKey"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setKeyframeKey"
        }
    }

    implements cdp_types.Command {
        type Response = SetKeyframeKeyReturns;
    }
}

/// Modifies the keyframe rule key text.
class SetKeyframeKeyReturns {
    /// The resulting key text after modification.
    key_text: Value @json.rename("keyText"),
}

/// Modifies the rule selector.
class SetMediaTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    text: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setMediaText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setMediaText"
        }
    }

    implements cdp_types.Command {
        type Response = SetMediaTextReturns;
    }
}

/// Modifies the rule selector.
class SetMediaTextReturns {
    /// The resulting CSS media rule after modification.
    media: CssMedia,
}

class SetContainerQueryConditionTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    text: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setContainerQueryConditionText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setContainerQueryConditionText"
        }
    }

    implements cdp_types.Command {
        type Response = SetContainerQueryConditionTextReturns;
    }
}

class SetContainerQueryConditionTextReturns {
    /// The resulting CSS container query rule after modification.
    container_query: CssContainerQuery @json.rename("containerQuery"),
}

/// Modifies the expression of a supports at-rule.
class SetSupportsTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    text: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setSupportsText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setSupportsText"
        }
    }

    implements cdp_types.Command {
        type Response = SetSupportsTextReturns;
    }
}

/// Modifies the expression of a supports at-rule.
class SetSupportsTextReturns {
    /// The resulting CSS Supports rule after modification.
    supports: CssSupports,
}

/// Modifies the expression of a navigation at-rule.
class SetNavigationTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    text: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setNavigationText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setNavigationText"
        }
    }

    implements cdp_types.Command {
        type Response = SetNavigationTextReturns;
    }
}

/// Modifies the expression of a navigation at-rule.
class SetNavigationTextReturns {
    /// The resulting CSS Navigation rule after modification.
    navigation: CssNavigation,
}

/// Modifies the expression of a scope at-rule.
class SetScopeTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    text: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setScopeText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setScopeText"
        }
    }

    implements cdp_types.Command {
        type Response = SetScopeTextReturns;
    }
}

/// Modifies the expression of a scope at-rule.
class SetScopeTextReturns {
    /// The resulting CSS Scope rule after modification.
    scope: CssScope,
}

/// Modifies the rule selector.
class SetRuleSelectorParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    range: SourceRange,
    selector: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setRuleSelector"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setRuleSelector"
        }
    }

    implements cdp_types.Command {
        type Response = SetRuleSelectorReturns;
    }
}

/// Modifies the rule selector.
class SetRuleSelectorReturns {
    /// The resulting selector list after modification.
    selector_list: SelectorList @json.rename("selectorList"),
}

/// Sets the new stylesheet text.
class SetStyleSheetTextParams {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),
    text: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setStyleSheetText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setStyleSheetText"
        }
    }

    implements cdp_types.Command {
        type Response = SetStyleSheetTextReturns;
    }
}

/// Sets the new stylesheet text.
class SetStyleSheetTextReturns {
    /// URL of source map associated with script (if any).
    source_map_url: string? @json.rename("sourceMapURL"),

    @@json.omit_nulls
}

/// Applies specified style edits one after another in the given order.
class SetStyleTextsParams {
    edits: StyleDeclarationEdit[],
    /// NodeId for the DOM node in whose context custom property declarations for registered properties should be
    /// validated. If omitted, declarations in the new rule text can only be validated statically, which may produce
    /// incorrect results if the declaration contains a var() for example.
    node_for_property_syntax_validation: root.browser_protocol.dom.NodeId?
        @json.rename("nodeForPropertySyntaxValidation"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setStyleTexts"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setStyleTexts"
        }
    }

    implements cdp_types.Command {
        type Response = SetStyleTextsReturns;
    }
}

/// Applies specified style edits one after another in the given order.
class SetStyleTextsReturns {
    /// The resulting styles after modification.
    styles: CssStyle[],
}

/// Enables the selector recording.
class StartRuleUsageTrackingParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.startRuleUsageTracking"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.startRuleUsageTracking"
        }
    }

    implements cdp_types.Command {
        type Response = StartRuleUsageTrackingReturns;
    }
}

/// Enables the selector recording.
class StartRuleUsageTrackingReturns {}

/// Stop tracking rule usage and return the list of rules that were used since last call to
/// `takeCoverageDelta` (or since start of coverage instrumentation).
class StopRuleUsageTrackingParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.stopRuleUsageTracking"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.stopRuleUsageTracking"
        }
    }

    implements cdp_types.Command {
        type Response = StopRuleUsageTrackingReturns;
    }
}

/// Stop tracking rule usage and return the list of rules that were used since last call to
/// `takeCoverageDelta` (or since start of coverage instrumentation).
class StopRuleUsageTrackingReturns {
    rule_usage: RuleUsage[] @json.rename("ruleUsage"),
}

/// Obtain list of rules that became used since last call to this method (or since start of coverage
/// instrumentation).
class TakeCoverageDeltaParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.takeCoverageDelta"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.takeCoverageDelta"
        }
    }

    implements cdp_types.Command {
        type Response = TakeCoverageDeltaReturns;
    }
}

/// Obtain list of rules that became used since last call to this method (or since start of coverage
/// instrumentation).
class TakeCoverageDeltaReturns {
    coverage: RuleUsage[],
    /// Monotonically increasing time, in seconds.
    timestamp: float,
}

/// Enables/disables rendering of local CSS fonts (enabled by default).
class SetLocalFontsEnabledParams {
    /// Whether rendering of local fonts is enabled.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.setLocalFontsEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.setLocalFontsEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetLocalFontsEnabledReturns;
    }
}

/// Enables/disables rendering of local CSS fonts (enabled by default).
class SetLocalFontsEnabledReturns {}

/// Fires whenever a web font is updated.  A non-empty font parameter indicates a successfully loaded
/// web font.
class EventFontsUpdated {
    /// The web font that has loaded.
    font: FontFace?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.fontsUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.fontsUpdated"
        }
    }
}

/// Fires whenever a MediaQuery result changes (for example, after a browser window has been
/// resized.) The current implementation considers only viewport-dependent media features.
class EventMediaQueryResultChanged {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.mediaQueryResultChanged"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.mediaQueryResultChanged"
        }
    }
}

/// Fired whenever an active document stylesheet is added.
class EventStyleSheetAdded {
    /// Added stylesheet metainfo.
    header: CssStyleSheetHeader,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.styleSheetAdded"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.styleSheetAdded"
        }
    }
}

/// Fired whenever a stylesheet is changed as a result of the client operation.
class EventStyleSheetChanged {
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.styleSheetChanged"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.styleSheetChanged"
        }
    }
}

/// Fired whenever an active document stylesheet is removed.
class EventStyleSheetRemoved {
    /// Identifier of the removed stylesheet.
    style_sheet_id: root.browser_protocol.dom.StyleSheetId @json.rename("styleSheetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.styleSheetRemoved"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.styleSheetRemoved"
        }
    }
}

class EventComputedStyleUpdated {
    /// The node id that has updated computed styles.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "CSS.computedStyleUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "CSS.computedStyleUpdated"
        }
    }
}
