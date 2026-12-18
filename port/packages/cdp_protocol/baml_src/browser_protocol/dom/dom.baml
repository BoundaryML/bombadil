// Generated from Chrome DevTools Protocol domain `DOM`. Do not edit.

/// Unique DOM node identifier.
type NodeId = int;

/// Unique DOM node identifier used to reference a node that may not have been pushed to the
/// front-end.
type BackendNodeId = int;

/// Unique identifier for a CSS stylesheet.
type StyleSheetId = string;

/// Backend node with a friendly name.
class BackendNode {
    /// `Node`'s nodeType.
    node_type: int @json.rename("nodeType"),
    /// `Node`'s nodeName.
    node_name: string @json.rename("nodeName"),
    backend_node_id: BackendNodeId @json.rename("backendNodeId"),
}

/// Pseudo element type.
type PseudoType = "first-line"
    | "first-letter"
    | "checkmark"
    | "before"
    | "after"
    | "expand-icon"
    | "picker-icon"
    | "interest-button"
    | "marker"
    | "backdrop"
    | "column"
    | "selection"
    | "search-text"
    | "target-text"
    | "spelling-error"
    | "grammar-error"
    | "highlight"
    | "first-line-inherited"
    | "scroll-marker"
    | "scroll-marker-group"
    | "scroll-button"
    | "scrollbar"
    | "scrollbar-thumb"
    | "scrollbar-button"
    | "scrollbar-track"
    | "scrollbar-track-piece"
    | "scrollbar-corner"
    | "resizer"
    | "input-list-button"
    | "view-transition"
    | "view-transition-group"
    | "view-transition-image-pair"
    | "view-transition-group-children"
    | "view-transition-old"
    | "view-transition-new"
    | "placeholder"
    | "file-selector-button"
    | "details-content"
    | "picker"
    | "select-listbox"
    | "permission-icon"
    | "overscroll-area-parent"
    | "overscroll-backdrop"
    | "skeleton";

/// Shadow root type.
type ShadowRootType = "user-agent" | "open" | "closed";

/// Document compatibility mode.
type CompatibilityMode = "QuirksMode" | "LimitedQuirksMode" | "NoQuirksMode";

/// ContainerSelector physical axes
type PhysicalAxes = "Horizontal" | "Vertical" | "Both";

/// ContainerSelector logical axes
type LogicalAxes = "Inline" | "Block" | "Both";

/// Physical scroll orientation
type ScrollOrientation = "horizontal" | "vertical";

/// DOM interaction is implemented in terms of mirror objects that represent the actual DOM nodes.
/// DOMNode is a base node mirror type.
class Node {
    /// Node identifier that is passed into the rest of the DOM messages as the `nodeId`. Backend
    /// will only push node with given `id` once. It is aware of all requested nodes and will only
    /// fire DOM events for nodes known to the client.
    node_id: NodeId @json.rename("nodeId"),
    /// The id of the parent node if any.
    parent_id: NodeId? @json.rename("parentId"),
    /// The BackendNodeId for this node.
    backend_node_id: BackendNodeId @json.rename("backendNodeId"),
    /// `Node`'s nodeType.
    node_type: int @json.rename("nodeType"),
    /// `Node`'s nodeName.
    node_name: string @json.rename("nodeName"),
    /// `Node`'s localName.
    local_name: string @json.rename("localName"),
    /// `Node`'s nodeValue.
    node_value: string @json.rename("nodeValue"),
    /// Child count for `Container` nodes.
    child_node_count: int? @json.rename("childNodeCount"),
    /// Child nodes of this node when requested with children.
    children: Node[]?,
    /// Attributes of the `Element` node in the form of flat array `[name1, value1, name2, value2]`.
    attributes: string[]?,
    /// Document URL that `Document` or `FrameOwner` node points to.
    document_url: string? @json.rename("documentURL"),
    /// Base URL that `Document` or `FrameOwner` node uses for URL completion.
    base_url: string? @json.rename("baseURL"),
    /// `DocumentType`'s publicId.
    public_id: string? @json.rename("publicId"),
    /// `DocumentType`'s systemId.
    system_id: string? @json.rename("systemId"),
    /// `DocumentType`'s internalSubset.
    internal_subset: string? @json.rename("internalSubset"),
    /// `Document`'s XML version in case of XML documents.
    xml_version: string? @json.rename("xmlVersion"),
    /// `Attr`'s name.
    name: string?,
    /// `Attr`'s value.
    value: string?,
    /// Pseudo element type for this node.
    pseudo_type: PseudoType? @json.rename("pseudoType"),
    /// Pseudo element identifier for this node. Only present if there is a
    /// valid pseudoType.
    pseudo_identifier: string? @json.rename("pseudoIdentifier"),
    /// Shadow root type.
    shadow_root_type: ShadowRootType? @json.rename("shadowRootType"),
    /// Frame ID for frame owner elements.
    frame_id: root.browser_protocol.page.FrameId? @json.rename("frameId"),
    /// Content document for frame owner elements.
    content_document: Node? @json.rename("contentDocument"),
    /// Shadow root list for given element host.
    shadow_roots: Node[]? @json.rename("shadowRoots"),
    /// Content document fragment for template elements.
    template_content: Node? @json.rename("templateContent"),
    /// Pseudo elements associated with this node.
    pseudo_elements: Node[]? @json.rename("pseudoElements"),
    /// Distributed nodes for given insertion point.
    distributed_nodes: BackendNode[]? @json.rename("distributedNodes"),
    /// Whether the node is SVG.
    is_svg: bool? @json.rename("isSVG"),
    compatibility_mode: CompatibilityMode? @json.rename("compatibilityMode"),
    assigned_slot: BackendNode? @json.rename("assignedSlot"),
    is_scrollable: bool? @json.rename("isScrollable"),
    affected_by_starting_styles: bool? @json.rename("affectedByStartingStyles"),
    adopted_style_sheets: StyleSheetId[]? @json.rename("adoptedStyleSheets"),
    ad_provenance: root.browser_protocol.network.AdProvenance? @json.rename("adProvenance"),

    @@json.omit_nulls
}

/// A structure to hold the top-level node of a detached tree and an array of its retained descendants.
class DetachedElementInfo {
    tree_node: Node @json.rename("treeNode"),
    retained_node_ids: NodeId[] @json.rename("retainedNodeIds"),
}

/// A structure holding an RGBA color.
class Rgba {
    /// The red component, in the [0-255] range.
    r: int,
    /// The green component, in the [0-255] range.
    g: int,
    /// The blue component, in the [0-255] range.
    b: int,
    /// The alpha component, in the [0-1] range (default: 1).
    a: float?,

    @@json.omit_nulls
}

/// An array of quad vertices, x immediately followed by y for each point, points clock-wise.
type Quad = float[];

/// Box model.
class BoxModel {
    /// Content box
    content: Quad,
    /// Padding box
    padding: Quad,
    /// Border box
    border: Quad,
    /// Margin box
    margin: Quad,
    /// Node width
    width: int,
    /// Node height
    height: int,
    /// Shape outside coordinates
    shape_outside: ShapeOutsideInfo? @json.rename("shapeOutside"),

    @@json.omit_nulls
}

/// CSS Shape Outside details.
class ShapeOutsideInfo {
    /// Shape bounds
    bounds: Quad,
    /// Shape coordinate details
    shape: baml.json.json[],
    /// Margin shape bounds
    margin_shape: baml.json.json[] @json.rename("marginShape"),
}

/// Rectangle.
class Rect {
    /// X coordinate
    x: float,
    /// Y coordinate
    y: float,
    /// Rectangle width
    width: float,
    /// Rectangle height
    height: float,
}

class CssComputedStyleProperty {
    /// Computed style property name.
    name: string,
    /// Computed style property value.
    value: string,
}

/// Collects class names for the node with given id and all of it's child nodes.
class CollectClassNamesFromSubtreeParams {
    /// Id of the node to collect class names.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.collectClassNamesFromSubtree"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.collectClassNamesFromSubtree"
        }
    }

    implements cdp_types.Command {
        type Response = CollectClassNamesFromSubtreeReturns;
    }
}

/// Collects class names for the node with given id and all of it's child nodes.
class CollectClassNamesFromSubtreeReturns {
    /// Class name list.
    class_names: string[] @json.rename("classNames"),
}

/// Creates a deep copy of the specified node and places it into the target container before the
/// given anchor.
class CopyToParams {
    /// Id of the node to copy.
    node_id: NodeId @json.rename("nodeId"),
    /// Id of the element to drop the copy into.
    target_node_id: NodeId @json.rename("targetNodeId"),
    /// Drop the copy before this node (if absent, the copy becomes the last child of
    /// `targetNodeId`).
    insert_before_node_id: NodeId? @json.rename("insertBeforeNodeId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.copyTo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.copyTo"
        }
    }

    implements cdp_types.Command {
        type Response = CopyToReturns;
    }
}

/// Creates a deep copy of the specified node and places it into the target container before the
/// given anchor.
class CopyToReturns {
    /// Id of the node clone.
    node_id: NodeId @json.rename("nodeId"),
}

/// Describes node given its id, does not require domain to be enabled. Does not start tracking any
/// objects, can be used for automation.
class DescribeNodeParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),
    /// The maximum depth at which children should be retrieved, defaults to 1. Use -1 for the
    /// entire subtree or provide an integer larger than 0.
    depth: int?,
    /// Whether or not iframes and shadow roots should be traversed when returning the subtree
    /// (default is false).
    pierce: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.describeNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.describeNode"
        }
    }

    implements cdp_types.Command {
        type Response = DescribeNodeReturns;
    }
}

/// Describes node given its id, does not require domain to be enabled. Does not start tracking any
/// objects, can be used for automation.
class DescribeNodeReturns {
    /// Node description.
    node: Node,
}

/// Scrolls the specified rect of the given node into view if not already visible.
/// Note: exactly one between nodeId, backendNodeId and objectId should be passed
/// to identify the node.
class ScrollIntoViewIfNeededParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),
    /// The rect to be scrolled into view, relative to the node's border box, in CSS pixels.
    /// When omitted, center of the node will be used, similar to Element.scrollIntoView.
    rect: Rect?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.scrollIntoViewIfNeeded"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.scrollIntoViewIfNeeded"
        }
    }

    implements cdp_types.Command {
        type Response = ScrollIntoViewIfNeededReturns;
    }
}

/// Scrolls the specified rect of the given node into view if not already visible.
/// Note: exactly one between nodeId, backendNodeId and objectId should be passed
/// to identify the node.
class ScrollIntoViewIfNeededReturns {}

/// Disables DOM agent for the given page.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables DOM agent for the given page.
class DisableReturns {}

/// Discards search results from the session with the given id. `getSearchResults` should no longer
/// be called for that search.
class DiscardSearchResultsParams {
    /// Unique search session identifier.
    search_id: string @json.rename("searchId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.discardSearchResults"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.discardSearchResults"
        }
    }

    implements cdp_types.Command {
        type Response = DiscardSearchResultsReturns;
    }
}

/// Discards search results from the session with the given id. `getSearchResults` should no longer
/// be called for that search.
class DiscardSearchResultsReturns {}

/// Whether to include whitespaces in the children array of returned Nodes.
type EnableIncludeWhitespace = "none" | "all";

/// Enables DOM agent for the given page.
class EnableParams {
    /// Whether to include whitespaces in the children array of returned Nodes.
    include_whitespace: EnableIncludeWhitespace? @json.rename("includeWhitespace"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables DOM agent for the given page.
class EnableReturns {}

/// Focuses the given element.
class FocusParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.focus"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.focus"
        }
    }

    implements cdp_types.Command {
        type Response = FocusReturns;
    }
}

/// Focuses the given element.
class FocusReturns {}

/// Returns attributes for the specified node.
class GetAttributesParams {
    /// Id of the node to retrieve attributes for.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getAttributes"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getAttributes"
        }
    }

    implements cdp_types.Command {
        type Response = GetAttributesReturns;
    }
}

/// Returns attributes for the specified node.
class GetAttributesReturns {
    /// An interleaved array of node attribute names and values.
    attributes: string[],
}

/// Returns boxes for the given node.
class GetBoxModelParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getBoxModel"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getBoxModel"
        }
    }

    implements cdp_types.Command {
        type Response = GetBoxModelReturns;
    }
}

/// Returns boxes for the given node.
class GetBoxModelReturns {
    /// Box model for the node.
    model: BoxModel,
}

/// Returns quads that describe node position on the page. This method
/// might return multiple quads for inline nodes.
class GetContentQuadsParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getContentQuads"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getContentQuads"
        }
    }

    implements cdp_types.Command {
        type Response = GetContentQuadsReturns;
    }
}

/// Returns quads that describe node position on the page. This method
/// might return multiple quads for inline nodes.
class GetContentQuadsReturns {
    /// Quads that describe node layout relative to viewport.
    quads: Quad[],
}

/// Returns the root DOM node (and optionally the subtree) to the caller.
/// Implicitly enables the DOM domain events for the current target.
class GetDocumentParams {
    /// The maximum depth at which children should be retrieved, defaults to 1. Use -1 for the
    /// entire subtree or provide an integer larger than 0.
    depth: int?,
    /// Whether or not iframes and shadow roots should be traversed when returning the subtree
    /// (default is false).
    pierce: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getDocument"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getDocument"
        }
    }

    implements cdp_types.Command {
        type Response = GetDocumentReturns;
    }
}

/// Returns the root DOM node (and optionally the subtree) to the caller.
/// Implicitly enables the DOM domain events for the current target.
class GetDocumentReturns {
    /// Resulting node.
    root_: Node @json.rename("root"),
}

/// Finds nodes with a given computed style in a subtree.
class GetNodesForSubtreeByStyleParams {
    /// Node ID pointing to the root of a subtree.
    node_id: NodeId @json.rename("nodeId"),
    /// The style to filter nodes by (includes nodes if any of properties matches).
    computed_styles: CssComputedStyleProperty[] @json.rename("computedStyles"),
    /// Whether or not iframes and shadow roots in the same target should be traversed when returning the
    /// results (default is false).
    pierce: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getNodesForSubtreeByStyle"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getNodesForSubtreeByStyle"
        }
    }

    implements cdp_types.Command {
        type Response = GetNodesForSubtreeByStyleReturns;
    }
}

/// Finds nodes with a given computed style in a subtree.
class GetNodesForSubtreeByStyleReturns {
    /// Resulting nodes.
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Returns node id at given location. Depending on whether DOM domain is enabled, nodeId is
/// either returned or not.
class GetNodeForLocationParams {
    /// X coordinate.
    x: int,
    /// Y coordinate.
    y: int,
    /// False to skip to the nearest non-UA shadow root ancestor (default: false).
    include_user_agent_shadow_dom: bool? @json.rename("includeUserAgentShadowDOM"),
    /// Whether to ignore pointer-events: none on elements and hit test them.
    ignore_pointer_events_none: bool? @json.rename("ignorePointerEventsNone"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getNodeForLocation"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getNodeForLocation"
        }
    }

    implements cdp_types.Command {
        type Response = GetNodeForLocationReturns;
    }
}

/// Returns node id at given location. Depending on whether DOM domain is enabled, nodeId is
/// either returned or not.
class GetNodeForLocationReturns {
    /// Resulting node.
    backend_node_id: BackendNodeId @json.rename("backendNodeId"),
    /// Frame this node belongs to.
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),
    /// Id of the node at given coordinates, only when enabled and requested document.
    node_id: NodeId? @json.rename("nodeId"),

    @@json.omit_nulls
}

/// Returns node's HTML markup.
class GetOuterHtmlParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),
    /// Include all shadow roots. Equals to false if not specified.
    include_shadow_dom: bool? @json.rename("includeShadowDOM"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getOuterHTML"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getOuterHTML"
        }
    }

    implements cdp_types.Command {
        type Response = GetOuterHtmlReturns;
    }
}

/// Returns node's HTML markup.
class GetOuterHtmlReturns {
    /// Outer HTML markup.
    outer_html: string @json.rename("outerHTML"),
}

/// Returns the id of the nearest ancestor that is a relayout boundary.
class GetRelayoutBoundaryParams {
    /// Id of the node.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getRelayoutBoundary"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getRelayoutBoundary"
        }
    }

    implements cdp_types.Command {
        type Response = GetRelayoutBoundaryReturns;
    }
}

/// Returns the id of the nearest ancestor that is a relayout boundary.
class GetRelayoutBoundaryReturns {
    /// Relayout boundary node id for the given node.
    node_id: NodeId @json.rename("nodeId"),
}

/// Returns search results from given `fromIndex` to given `toIndex` from the search with the given
/// identifier.
class GetSearchResultsParams {
    /// Unique search session identifier.
    search_id: string @json.rename("searchId"),
    /// Start index of the search result to be returned.
    from_index: int @json.rename("fromIndex"),
    /// End index of the search result to be returned.
    to_index: int @json.rename("toIndex"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getSearchResults"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getSearchResults"
        }
    }

    implements cdp_types.Command {
        type Response = GetSearchResultsReturns;
    }
}

/// Returns search results from given `fromIndex` to given `toIndex` from the search with the given
/// identifier.
class GetSearchResultsReturns {
    /// Ids of the search result nodes.
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Hides any highlight.
class HideHighlightParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.hideHighlight"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.hideHighlight"
        }
    }

    implements cdp_types.Command {
        type Response = HideHighlightReturns;
    }
}

/// Hides any highlight.
class HideHighlightReturns {}

/// Highlights DOM node.
class HighlightNodeParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.highlightNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.highlightNode"
        }
    }

    implements cdp_types.Command {
        type Response = HighlightNodeReturns;
    }
}

/// Highlights DOM node.
class HighlightNodeReturns {}

/// Highlights given rectangle.
class HighlightRectParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.highlightRect"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.highlightRect"
        }
    }

    implements cdp_types.Command {
        type Response = HighlightRectReturns;
    }
}

/// Highlights given rectangle.
class HighlightRectReturns {}

/// Marks last undoable state.
class MarkUndoableStateParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.markUndoableState"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.markUndoableState"
        }
    }

    implements cdp_types.Command {
        type Response = MarkUndoableStateReturns;
    }
}

/// Marks last undoable state.
class MarkUndoableStateReturns {}

/// Moves node into the new container, places it before the given anchor.
class MoveToParams {
    /// Id of the node to move.
    node_id: NodeId @json.rename("nodeId"),
    /// Id of the element to drop the moved node into.
    target_node_id: NodeId @json.rename("targetNodeId"),
    /// Drop node before this one (if absent, the moved node becomes the last child of
    /// `targetNodeId`).
    insert_before_node_id: NodeId? @json.rename("insertBeforeNodeId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.moveTo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.moveTo"
        }
    }

    implements cdp_types.Command {
        type Response = MoveToReturns;
    }
}

/// Moves node into the new container, places it before the given anchor.
class MoveToReturns {
    /// New id of the moved node.
    node_id: NodeId @json.rename("nodeId"),
}

/// Searches for a given string in the DOM tree. Use `getSearchResults` to access search results or
/// `cancelSearch` to end this search session.
class PerformSearchParams {
    /// Plain text or query selector or XPath search query.
    query: string,
    /// True to search in user agent shadow DOM.
    include_user_agent_shadow_dom: bool? @json.rename("includeUserAgentShadowDOM"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.performSearch"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.performSearch"
        }
    }

    implements cdp_types.Command {
        type Response = PerformSearchReturns;
    }
}

/// Searches for a given string in the DOM tree. Use `getSearchResults` to access search results or
/// `cancelSearch` to end this search session.
class PerformSearchReturns {
    /// Unique search session identifier.
    search_id: string @json.rename("searchId"),
    /// Number of search results.
    result_count: int @json.rename("resultCount"),
}

/// Requests that the node is sent to the caller given its path. // FIXME, use XPath
class PushNodeByPathToFrontendParams {
    /// Path to node in the proprietary format.
    path: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.pushNodeByPathToFrontend"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.pushNodeByPathToFrontend"
        }
    }

    implements cdp_types.Command {
        type Response = PushNodeByPathToFrontendReturns;
    }
}

/// Requests that the node is sent to the caller given its path. // FIXME, use XPath
class PushNodeByPathToFrontendReturns {
    /// Id of the node for given path.
    node_id: NodeId @json.rename("nodeId"),
}

/// Requests that a batch of nodes is sent to the caller given their backend node ids.
class PushNodesByBackendIdsToFrontendParams {
    /// The array of backend node ids.
    backend_node_ids: BackendNodeId[] @json.rename("backendNodeIds"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.pushNodesByBackendIdsToFrontend"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.pushNodesByBackendIdsToFrontend"
        }
    }

    implements cdp_types.Command {
        type Response = PushNodesByBackendIdsToFrontendReturns;
    }
}

/// Requests that a batch of nodes is sent to the caller given their backend node ids.
class PushNodesByBackendIdsToFrontendReturns {
    /// The array of ids of pushed nodes that correspond to the backend ids specified in
    /// backendNodeIds.
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Executes `querySelector` on a given node.
class QuerySelectorParams {
    /// Id of the node to query upon.
    node_id: NodeId @json.rename("nodeId"),
    /// Selector string.
    selector: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.querySelector"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.querySelector"
        }
    }

    implements cdp_types.Command {
        type Response = QuerySelectorReturns;
    }
}

/// Executes `querySelector` on a given node.
class QuerySelectorReturns {
    /// Query selector result.
    node_id: NodeId @json.rename("nodeId"),
}

/// Executes `querySelectorAll` on a given node.
class QuerySelectorAllParams {
    /// Id of the node to query upon.
    node_id: NodeId @json.rename("nodeId"),
    /// Selector string.
    selector: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.querySelectorAll"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.querySelectorAll"
        }
    }

    implements cdp_types.Command {
        type Response = QuerySelectorAllReturns;
    }
}

/// Executes `querySelectorAll` on a given node.
class QuerySelectorAllReturns {
    /// Query selector result.
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Returns NodeIds of current top layer elements.
/// Top layer is rendered closest to the user within a viewport, therefore its elements always
/// appear on top of all other content.
class GetTopLayerElementsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getTopLayerElements"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getTopLayerElements"
        }
    }

    implements cdp_types.Command {
        type Response = GetTopLayerElementsReturns;
    }
}

/// Returns NodeIds of current top layer elements.
/// Top layer is rendered closest to the user within a viewport, therefore its elements always
/// appear on top of all other content.
class GetTopLayerElementsReturns {
    /// NodeIds of top layer elements
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Type of relation to get.
type GetElementByRelationRelation = "PopoverTarget" | "InterestTarget" | "CommandFor";

/// Returns the NodeId of the matched element according to certain relations.
class GetElementByRelationParams {
    /// Id of the node from which to query the relation.
    node_id: NodeId @json.rename("nodeId"),
    /// Type of relation to get.
    relation: GetElementByRelationRelation,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getElementByRelation"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getElementByRelation"
        }
    }

    implements cdp_types.Command {
        type Response = GetElementByRelationReturns;
    }
}

/// Returns the NodeId of the matched element according to certain relations.
class GetElementByRelationReturns {
    /// NodeId of the element matching the queried relation.
    node_id: NodeId @json.rename("nodeId"),
}

/// Re-does the last undone action.
class RedoParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.redo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.redo"
        }
    }

    implements cdp_types.Command {
        type Response = RedoReturns;
    }
}

/// Re-does the last undone action.
class RedoReturns {}

/// Removes attribute with given name from an element with given id.
class RemoveAttributeParams {
    /// Id of the element to remove attribute from.
    node_id: NodeId @json.rename("nodeId"),
    /// Name of the attribute to remove.
    name: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.removeAttribute"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.removeAttribute"
        }
    }

    implements cdp_types.Command {
        type Response = RemoveAttributeReturns;
    }
}

/// Removes attribute with given name from an element with given id.
class RemoveAttributeReturns {}

/// Removes node with given id.
class RemoveNodeParams {
    /// Id of the node to remove.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.removeNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.removeNode"
        }
    }

    implements cdp_types.Command {
        type Response = RemoveNodeReturns;
    }
}

/// Removes node with given id.
class RemoveNodeReturns {}

/// Requests that children of the node with given id are returned to the caller in form of
/// `setChildNodes` events where not only immediate children are retrieved, but all children down to
/// the specified depth.
class RequestChildNodesParams {
    /// Id of the node to get children for.
    node_id: NodeId @json.rename("nodeId"),
    /// The maximum depth at which children should be retrieved, defaults to 1. Use -1 for the
    /// entire subtree or provide an integer larger than 0.
    depth: int?,
    /// Whether or not iframes and shadow roots should be traversed when returning the sub-tree
    /// (default is false).
    pierce: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.requestChildNodes"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.requestChildNodes"
        }
    }

    implements cdp_types.Command {
        type Response = RequestChildNodesReturns;
    }
}

/// Requests that children of the node with given id are returned to the caller in form of
/// `setChildNodes` events where not only immediate children are retrieved, but all children down to
/// the specified depth.
class RequestChildNodesReturns {}

/// Requests that the node is sent to the caller given the JavaScript node object reference. All
/// nodes that form the path from the node to the root are also sent to the client as a series of
/// `setChildNodes` notifications.
class RequestNodeParams {
    /// JavaScript object id to convert into node.
    object_id: root.js_protocol.runtime.RemoteObjectId @json.rename("objectId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.requestNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.requestNode"
        }
    }

    implements cdp_types.Command {
        type Response = RequestNodeReturns;
    }
}

/// Requests that the node is sent to the caller given the JavaScript node object reference. All
/// nodes that form the path from the node to the root are also sent to the client as a series of
/// `setChildNodes` notifications.
class RequestNodeReturns {
    /// Node id for given object.
    node_id: NodeId @json.rename("nodeId"),
}

/// Resolves the JavaScript node object for a given NodeId or BackendNodeId.
class ResolveNodeParams {
    /// Id of the node to resolve.
    node_id: NodeId? @json.rename("nodeId"),
    /// Backend identifier of the node to resolve.
    backend_node_id: root.browser_protocol.dom.BackendNodeId? @json.rename("backendNodeId"),
    /// Symbolic group name that can be used to release multiple objects.
    object_group: string? @json.rename("objectGroup"),
    /// Execution context in which to resolve the node.
    execution_context_id: root.js_protocol.runtime.ExecutionContextId?
        @json.rename("executionContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.resolveNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.resolveNode"
        }
    }

    implements cdp_types.Command {
        type Response = ResolveNodeReturns;
    }
}

/// Resolves the JavaScript node object for a given NodeId or BackendNodeId.
class ResolveNodeReturns {
    /// JavaScript object wrapper for given node.
    object: root.js_protocol.runtime.RemoteObject,
}

/// Sets attribute for an element with given id.
class SetAttributeValueParams {
    /// Id of the element to set attribute for.
    node_id: NodeId @json.rename("nodeId"),
    /// Attribute name.
    name: string,
    /// Attribute value.
    value: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setAttributeValue"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setAttributeValue"
        }
    }

    implements cdp_types.Command {
        type Response = SetAttributeValueReturns;
    }
}

/// Sets attribute for an element with given id.
class SetAttributeValueReturns {}

/// Sets attributes on element with given id. This method is useful when user edits some existing
/// attribute value and types in several attribute name/value pairs.
class SetAttributesAsTextParams {
    /// Id of the element to set attributes for.
    node_id: NodeId @json.rename("nodeId"),
    /// Text with a number of attributes. Will parse this text using HTML parser.
    text: string,
    /// Attribute name to replace with new attributes derived from text in case text parsed
    /// successfully.
    name: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setAttributesAsText"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setAttributesAsText"
        }
    }

    implements cdp_types.Command {
        type Response = SetAttributesAsTextReturns;
    }
}

/// Sets attributes on element with given id. This method is useful when user edits some existing
/// attribute value and types in several attribute name/value pairs.
class SetAttributesAsTextReturns {}

/// Sets files for the given file input element.
class SetFileInputFilesParams {
    /// Array of file paths to set.
    files: string[],
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setFileInputFiles"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setFileInputFiles"
        }
    }

    implements cdp_types.Command {
        type Response = SetFileInputFilesReturns;
    }
}

/// Sets files for the given file input element.
class SetFileInputFilesReturns {}

/// Sets if stack traces should be captured for Nodes. See `Node.getNodeStackTraces`. Default is disabled.
class SetNodeStackTracesEnabledParams {
    /// Enable or disable.
    enable: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setNodeStackTracesEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setNodeStackTracesEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetNodeStackTracesEnabledReturns;
    }
}

/// Sets if stack traces should be captured for Nodes. See `Node.getNodeStackTraces`. Default is disabled.
class SetNodeStackTracesEnabledReturns {}

/// Gets stack traces associated with a Node. As of now, only provides stack trace for Node creation.
class GetNodeStackTracesParams {
    /// Id of the node to get stack traces for.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getNodeStackTraces"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getNodeStackTraces"
        }
    }

    implements cdp_types.Command {
        type Response = GetNodeStackTracesReturns;
    }
}

/// Gets stack traces associated with a Node. As of now, only provides stack trace for Node creation.
class GetNodeStackTracesReturns {
    /// Creation stack trace, if available.
    creation: root.js_protocol.runtime.StackTrace?,

    @@json.omit_nulls
}

/// Returns file information for the given
/// File wrapper.
class GetFileInfoParams {
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId @json.rename("objectId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getFileInfo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getFileInfo"
        }
    }

    implements cdp_types.Command {
        type Response = GetFileInfoReturns;
    }
}

/// Returns file information for the given
/// File wrapper.
class GetFileInfoReturns {
    path: string,
}

/// Returns list of detached nodes
class GetDetachedDomNodesParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getDetachedDomNodes"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getDetachedDomNodes"
        }
    }

    implements cdp_types.Command {
        type Response = GetDetachedDomNodesReturns;
    }
}

/// Returns list of detached nodes
class GetDetachedDomNodesReturns {
    /// The list of detached nodes
    detached_nodes: DetachedElementInfo[] @json.rename("detachedNodes"),
}

/// Enables console to refer to the node with given id via $x (see Command Line API for more details
/// $x functions).
class SetInspectedNodeParams {
    /// DOM node id to be accessible by means of $x command line API.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setInspectedNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setInspectedNode"
        }
    }

    implements cdp_types.Command {
        type Response = SetInspectedNodeReturns;
    }
}

/// Enables console to refer to the node with given id via $x (see Command Line API for more details
/// $x functions).
class SetInspectedNodeReturns {}

/// Sets node name for a node with given id.
class SetNodeNameParams {
    /// Id of the node to set name for.
    node_id: NodeId @json.rename("nodeId"),
    /// New node's name.
    name: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setNodeName"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setNodeName"
        }
    }

    implements cdp_types.Command {
        type Response = SetNodeNameReturns;
    }
}

/// Sets node name for a node with given id.
class SetNodeNameReturns {
    /// New node's id.
    node_id: NodeId @json.rename("nodeId"),
}

/// Sets node value for a node with given id.
class SetNodeValueParams {
    /// Id of the node to set value for.
    node_id: NodeId @json.rename("nodeId"),
    /// New node's value.
    value: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setNodeValue"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setNodeValue"
        }
    }

    implements cdp_types.Command {
        type Response = SetNodeValueReturns;
    }
}

/// Sets node value for a node with given id.
class SetNodeValueReturns {}

/// Sets node HTML markup, returns new node id.
class SetOuterHtmlParams {
    /// Id of the node to set markup for.
    node_id: NodeId @json.rename("nodeId"),
    /// Outer HTML markup to set.
    outer_html: string @json.rename("outerHTML"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setOuterHTML"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setOuterHTML"
        }
    }

    implements cdp_types.Command {
        type Response = SetOuterHtmlReturns;
    }
}

/// Sets node HTML markup, returns new node id.
class SetOuterHtmlReturns {}

/// Undoes the last performed action.
class UndoParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.undo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.undo"
        }
    }

    implements cdp_types.Command {
        type Response = UndoReturns;
    }
}

/// Undoes the last performed action.
class UndoReturns {}

/// Returns iframe node that owns iframe with the given domain.
class GetFrameOwnerParams {
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getFrameOwner"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getFrameOwner"
        }
    }

    implements cdp_types.Command {
        type Response = GetFrameOwnerReturns;
    }
}

/// Returns iframe node that owns iframe with the given domain.
class GetFrameOwnerReturns {
    /// Resulting node.
    backend_node_id: BackendNodeId @json.rename("backendNodeId"),
    /// Id of the node at given coordinates, only when enabled and requested document.
    node_id: NodeId? @json.rename("nodeId"),

    @@json.omit_nulls
}

/// Returns the query container of the given node based on container query
/// conditions: containerName, physical and logical axes, and whether it queries
/// scroll-state or anchored elements. If no axes are provided and
/// queriesScrollState is false, the style container is returned, which is the
/// direct parent or the closest element with a matching container-name.
class GetContainerForNodeParams {
    node_id: NodeId @json.rename("nodeId"),
    container_name: string? @json.rename("containerName"),
    physical_axes: PhysicalAxes? @json.rename("physicalAxes"),
    logical_axes: LogicalAxes? @json.rename("logicalAxes"),
    queries_scroll_state: bool? @json.rename("queriesScrollState"),
    queries_anchored: bool? @json.rename("queriesAnchored"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getContainerForNode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getContainerForNode"
        }
    }

    implements cdp_types.Command {
        type Response = GetContainerForNodeReturns;
    }
}

/// Returns the query container of the given node based on container query
/// conditions: containerName, physical and logical axes, and whether it queries
/// scroll-state or anchored elements. If no axes are provided and
/// queriesScrollState is false, the style container is returned, which is the
/// direct parent or the closest element with a matching container-name.
class GetContainerForNodeReturns {
    /// The container node for the given node, or null if not found.
    node_id: NodeId? @json.rename("nodeId"),

    @@json.omit_nulls
}

/// Returns the descendants of a container query container that have
/// container queries against this container.
class GetQueryingDescendantsForContainerParams {
    /// Id of the container node to find querying descendants from.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getQueryingDescendantsForContainer"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getQueryingDescendantsForContainer"
        }
    }

    implements cdp_types.Command {
        type Response = GetQueryingDescendantsForContainerReturns;
    }
}

/// Returns the descendants of a container query container that have
/// container queries against this container.
class GetQueryingDescendantsForContainerReturns {
    /// Descendant nodes with container queries against the given container.
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Returns the target anchor element of the given anchor query according to
/// https://www.w3.org/TR/css-anchor-position-1/#target.
class GetAnchorElementParams {
    /// Id of the positioned element from which to find the anchor.
    node_id: NodeId @json.rename("nodeId"),
    /// An optional anchor specifier, as defined in
    /// https://www.w3.org/TR/css-anchor-position-1/#anchor-specifier.
    /// If not provided, it will return the implicit anchor element for
    /// the given positioned element.
    anchor_specifier: string? @json.rename("anchorSpecifier"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getAnchorElement"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getAnchorElement"
        }
    }

    implements cdp_types.Command {
        type Response = GetAnchorElementReturns;
    }
}

/// Returns the target anchor element of the given anchor query according to
/// https://www.w3.org/TR/css-anchor-position-1/#target.
class GetAnchorElementReturns {
    /// The anchor element of the given anchor query.
    node_id: NodeId @json.rename("nodeId"),
}

/// When enabling, this API force-opens the popover identified by nodeId
/// and keeps it open until disabled.
class ForceShowPopoverParams {
    /// Id of the popover HTMLElement
    node_id: NodeId @json.rename("nodeId"),
    /// If true, opens the popover and keeps it open. If false, closes the
    /// popover if it was previously force-opened.
    enable: bool,
    /// Optional ID of the element invoking this popover, used to establish the implicit anchor.
    /// If not provided, it will fall back to the first invoker in the document, preferring
    /// elements with a popovertarget attribute over those with a commandfor attribute. Note that
    /// if there are multiple invokers, this is just an estimate.
    invoker_node_id: BackendNodeId? @json.rename("invokerNodeId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.forceShowPopover"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.forceShowPopover"
        }
    }

    implements cdp_types.Command {
        type Response = ForceShowPopoverReturns;
    }
}

/// When enabling, this API force-opens the popover identified by nodeId
/// and keeps it open until disabled.
class ForceShowPopoverReturns {
    /// List of popovers that were closed in order to respect popover stacking order.
    node_ids: NodeId[] @json.rename("nodeIds"),
}

/// Returns candidate nodes that are configured as triggers for the given popover.
class GetImplicitAnchorCandidatesParams {
    /// Id of the popover HTMLElement.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.getImplicitAnchorCandidates"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.getImplicitAnchorCandidates"
        }
    }

    implements cdp_types.Command {
        type Response = GetImplicitAnchorCandidatesReturns;
    }
}

/// Returns candidate nodes that are configured as triggers for the given popover.
class GetImplicitAnchorCandidatesReturns {
    /// Candidate elements that can invoke this popover.
    backend_node_ids: BackendNodeId[] @json.rename("backendNodeIds"),
}

/// When enabling, this API forces an element to gain interest in its target,
/// keeping interest active until disabled.
class ForceShowInterestParams {
    /// Id of the interest invoker HTMLElement.
    node_id: NodeId @json.rename("nodeId"),
    /// If true, opens and holds interest. If false, releases forced interest.
    enable: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.forceShowInterest"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.forceShowInterest"
        }
    }

    implements cdp_types.Command {
        type Response = ForceShowInterestReturns;
    }
}

/// When enabling, this API forces an element to gain interest in its target,
/// keeping interest active until disabled.
class ForceShowInterestReturns {}

/// The type of marker to set on the given range of text.
type SetTextMarkerType = "spelling" | "grammar";

/// Sets a spelling or grammar error marker on the given range of text.
/// See https://github.com/Igalia/explainers/blob/main/force-spelling-grammar-markers/README.md
/// Note: exactly one between nodeId, backendNodeId and objectId should be passed
/// to identify the node.
class SetTextMarkerParams {
    /// Identifier of the node.
    node_id: NodeId? @json.rename("nodeId"),
    /// Identifier of the backend node.
    backend_node_id: BackendNodeId? @json.rename("backendNodeId"),
    /// JavaScript object id of the node wrapper.
    object_id: root.js_protocol.runtime.RemoteObjectId? @json.rename("objectId"),
    /// The type of marker to set on the given range of text.
    type_: SetTextMarkerType @json.rename("type"),
    /// Start offset into the element's rendered text in UTF-16 code units.
    /// For a text control, an offset into the control's value.
    /// Offsets count text in DOM order and do not enter shadow trees.
    /// To mark text inside a shadow tree, pass the element inside the shadow tree.
    start: int,
    /// End offset (exclusive) in the same units and space as start.
    end: int,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setTextMarker"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setTextMarker"
        }
    }

    implements cdp_types.Command {
        type Response = SetTextMarkerReturns;
    }
}

/// Sets a spelling or grammar error marker on the given range of text.
/// See https://github.com/Igalia/explainers/blob/main/force-spelling-grammar-markers/README.md
/// Note: exactly one between nodeId, backendNodeId and objectId should be passed
/// to identify the node.
class SetTextMarkerReturns {}

/// Clears the spelling and grammar error text markers overlapping the ranges
/// set by setTextMarker in this session. These markers are also removed when
/// the DOM domain is disabled or the session ends.
class ClearTextMarkersParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.clearTextMarkers"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.clearTextMarkers"
        }
    }

    implements cdp_types.Command {
        type Response = ClearTextMarkersReturns;
    }
}

/// Clears the spelling and grammar error text markers overlapping the ranges
/// set by setTextMarker in this session. These markers are also removed when
/// the DOM domain is disabled or the session ends.
class ClearTextMarkersReturns {}

/// Fired when `Element`'s attribute is modified.
class EventAttributeModified {
    /// Id of the node that has changed.
    node_id: NodeId @json.rename("nodeId"),
    /// Attribute name.
    name: string,
    /// Attribute value.
    value: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.attributeModified"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.attributeModified"
        }
    }
}

/// Fired when `Element`'s adoptedStyleSheets are modified.
class EventAdoptedStyleSheetsModified {
    /// Id of the node that has changed.
    node_id: NodeId @json.rename("nodeId"),
    /// New adoptedStyleSheets array.
    adopted_style_sheets: StyleSheetId[] @json.rename("adoptedStyleSheets"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.adoptedStyleSheetsModified"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.adoptedStyleSheetsModified"
        }
    }
}

/// Fired when `Element`'s attribute is removed.
class EventAttributeRemoved {
    /// Id of the node that has changed.
    node_id: NodeId @json.rename("nodeId"),
    /// A ttribute name.
    name: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.attributeRemoved"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.attributeRemoved"
        }
    }
}

/// Mirrors `DOMCharacterDataModified` event.
class EventCharacterDataModified {
    /// Id of the node that has changed.
    node_id: NodeId @json.rename("nodeId"),
    /// New text value.
    character_data: string @json.rename("characterData"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.characterDataModified"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.characterDataModified"
        }
    }
}

/// Fired when `Container`'s child node count has changed.
class EventChildNodeCountUpdated {
    /// Id of the node that has changed.
    node_id: NodeId @json.rename("nodeId"),
    /// New node count.
    child_node_count: int @json.rename("childNodeCount"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.childNodeCountUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.childNodeCountUpdated"
        }
    }
}

/// Mirrors `DOMNodeInserted` event.
class EventChildNodeInserted {
    /// Id of the node that has changed.
    parent_node_id: NodeId @json.rename("parentNodeId"),
    /// Id of the previous sibling.
    previous_node_id: NodeId @json.rename("previousNodeId"),
    /// Inserted node data.
    node: Node,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.childNodeInserted"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.childNodeInserted"
        }
    }
}

/// Mirrors `DOMNodeRemoved` event.
class EventChildNodeRemoved {
    /// Parent id.
    parent_node_id: NodeId @json.rename("parentNodeId"),
    /// Id of the node that has been removed.
    node_id: NodeId @json.rename("nodeId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.childNodeRemoved"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.childNodeRemoved"
        }
    }
}

/// Called when distribution is changed.
class EventDistributedNodesUpdated {
    /// Insertion point where distributed nodes were updated.
    insertion_point_id: NodeId @json.rename("insertionPointId"),
    /// Distributed nodes for given insertion point.
    distributed_nodes: BackendNode[] @json.rename("distributedNodes"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.distributedNodesUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.distributedNodesUpdated"
        }
    }
}

/// Fired when `Document` has been totally updated. Node ids are no longer valid.
class EventDocumentUpdated {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.documentUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.documentUpdated"
        }
    }
}

/// Fired when `Element`'s inline style is modified via a CSS property modification.
class EventInlineStyleInvalidated {
    /// Ids of the nodes for which the inline styles have been invalidated.
    node_ids: NodeId[] @json.rename("nodeIds"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.inlineStyleInvalidated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.inlineStyleInvalidated"
        }
    }
}

/// Called when a pseudo element is added to an element.
class EventPseudoElementAdded {
    /// Pseudo element's parent element id.
    parent_id: NodeId @json.rename("parentId"),
    /// The added pseudo element.
    pseudo_element: Node @json.rename("pseudoElement"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.pseudoElementAdded"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.pseudoElementAdded"
        }
    }
}

/// Called when top layer elements are changed.
class EventTopLayerElementsUpdated {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.topLayerElementsUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.topLayerElementsUpdated"
        }
    }
}

/// Fired when a node's scrollability state changes.
class EventScrollableFlagUpdated {
    /// The id of the node.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// If the node is scrollable.
    is_scrollable: bool @json.rename("isScrollable"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.scrollableFlagUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.scrollableFlagUpdated"
        }
    }
}

/// Fired when a node's ad related state changes.
class EventAdRelatedStateUpdated {
    /// The id of the node.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// The provenance of the ad related node, if it is ad related.
    ad_provenance: root.browser_protocol.network.AdProvenance? @json.rename("adProvenance"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.adRelatedStateUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.adRelatedStateUpdated"
        }
    }
}

/// Fired when a node's starting styles changes.
class EventAffectedByStartingStylesFlagUpdated {
    /// The id of the node.
    node_id: root.browser_protocol.dom.NodeId @json.rename("nodeId"),
    /// If the node has starting styles.
    affected_by_starting_styles: bool @json.rename("affectedByStartingStyles"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.affectedByStartingStylesFlagUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.affectedByStartingStylesFlagUpdated"
        }
    }
}

/// Called when a pseudo element is removed from an element.
class EventPseudoElementRemoved {
    /// Pseudo element's parent element id.
    parent_id: NodeId @json.rename("parentId"),
    /// The removed pseudo element id.
    pseudo_element_id: NodeId @json.rename("pseudoElementId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.pseudoElementRemoved"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.pseudoElementRemoved"
        }
    }
}

/// Fired when backend wants to provide client with the missing DOM structure. This happens upon
/// most of the calls requesting node ids.
class EventSetChildNodes {
    /// Parent node id to populate with children.
    parent_id: NodeId @json.rename("parentId"),
    /// Child nodes array.
    nodes: Node[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.setChildNodes"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.setChildNodes"
        }
    }
}

/// Called when shadow root is popped from the element.
class EventShadowRootPopped {
    /// Host element id.
    host_id: NodeId @json.rename("hostId"),
    /// Shadow root id.
    root_id: NodeId @json.rename("rootId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.shadowRootPopped"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.shadowRootPopped"
        }
    }
}

/// Called when shadow root is pushed into the element.
class EventShadowRootPushed {
    /// Host element id.
    host_id: NodeId @json.rename("hostId"),
    /// Shadow root.
    root_: Node @json.rename("root"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "DOM.shadowRootPushed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "DOM.shadowRootPushed"
        }
    }
}
