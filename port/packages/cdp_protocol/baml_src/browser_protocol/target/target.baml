// Generated from Chrome DevTools Protocol domain `Target`. Do not edit.

type TargetId = string;

/// Unique identifier of attached debugging session.
type SessionId = string;

class TargetInfo {
    target_id: TargetId @json.rename("targetId"),
    /// List of types: https://source.chromium.org/chromium/chromium/src/+/main:content/browser/devtools/devtools_agent_host_impl.cc?ss=chromium&q=f:devtools%20-f:out%20%22::kTypeTab%5B%5D%22
    type_: string @json.rename("type"),
    title: string,
    url: string,
    /// Whether the target has an attached client.
    attached: bool,
    /// Id of the parent target, if any. For example, "iframe" target may have a "page" parent.
    parent_id: TargetId? @json.rename("parentId"),
    /// Opener target Id
    opener_id: TargetId? @json.rename("openerId"),
    /// Whether the target has access to the originating window.
    can_access_opener: bool @json.rename("canAccessOpener"),
    /// Frame id of originating window (is only set if target has an opener).
    opener_frame_id: root.browser_protocol.page.FrameId? @json.rename("openerFrameId"),
    /// Id of the parent frame, present for "iframe" and "worker" targets. For nested workers,
    /// this is the "ancestor" frame that created the first worker in the nested chain.
    parent_frame_id: root.browser_protocol.page.FrameId? @json.rename("parentFrameId"),
    browser_context_id: root.browser_protocol.browser.BrowserContextId?
        @json.rename("browserContextId"),
    /// Provides additional details for specific target types. For example, for
    /// the type of "page", this may be set to "prerender".
    subtype: string?,
    /// Embedder-specific target metadata. This is only set for targets of
    /// type "tab".
    embedder_data: baml.json.json @json.rename("embedderData"),

    @@json.omit_nulls
}

/// A filter used by target query/discovery/auto-attach operations.
class FilterEntry {
    /// If set, causes exclusion of matching targets from the list.
    exclude: bool?,
    /// If not present, matches any type.
    type_: string? @json.rename("type"),

    @@json.omit_nulls
}

/// The entries in TargetFilter are matched sequentially against targets and
/// the first entry that matches determines if the target is included or not,
/// depending on the value of `exclude` field in the entry.
/// If filter is not specified, the one assumed is
/// [{type: "browser", exclude: true}, {type: "tab", exclude: true}, {}]
/// (i.e. include everything but `browser` and `tab`).
type TargetFilter = FilterEntry[];

class RemoteLocation {
    host: string,
    port: int,
}

/// The state of the target window.
type WindowState = "normal" | "minimized" | "maximized" | "fullscreen";

/// Activates (focuses) the target.
class ActivateTargetParams {
    target_id: TargetId @json.rename("targetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.activateTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.activateTarget"
        }
    }

    implements cdp_types.Command {
        type Response = ActivateTargetReturns;
    }
}

/// Activates (focuses) the target.
class ActivateTargetReturns {}

/// Attaches to the target with given id.
class AttachToTargetParams {
    target_id: TargetId @json.rename("targetId"),
    /// Enables "flat" access to the session via specifying sessionId attribute in the commands.
    /// We plan to make this the default, deprecate non-flattened mode,
    /// and eventually retire it. See crbug.com/991325.
    flatten: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.attachToTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.attachToTarget"
        }
    }

    implements cdp_types.Command {
        type Response = AttachToTargetReturns;
    }
}

/// Attaches to the target with given id.
class AttachToTargetReturns {
    /// Id assigned to the session.
    session_id: SessionId @json.rename("sessionId"),
}

/// Attaches to the browser target, only uses flat sessionId mode.
class AttachToBrowserTargetParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.attachToBrowserTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.attachToBrowserTarget"
        }
    }

    implements cdp_types.Command {
        type Response = AttachToBrowserTargetReturns;
    }
}

/// Attaches to the browser target, only uses flat sessionId mode.
class AttachToBrowserTargetReturns {
    /// Id assigned to the session.
    session_id: SessionId @json.rename("sessionId"),
}

/// Closes the target. If the target is a page that gets closed too.
class CloseTargetParams {
    target_id: TargetId @json.rename("targetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.closeTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.closeTarget"
        }
    }

    implements cdp_types.Command {
        type Response = CloseTargetReturns;
    }
}

/// Closes the target. If the target is a page that gets closed too.
class CloseTargetReturns {}

/// Inject object to the target's main frame that provides a communication
/// channel with browser target.
///
/// Injected object will be available as `window[bindingName]`.
///
/// The object has the following API:
/// - `binding.send(json)` - a method to send messages over the remote debugging protocol
/// - `binding.onmessage = json => handleMessage(json)` - a callback that will be called for the protocol notifications and command responses.
class ExposeDevToolsProtocolParams {
    target_id: TargetId @json.rename("targetId"),
    /// Binding name, 'cdp' if not specified.
    binding_name: string? @json.rename("bindingName"),
    /// If true, inherits the current root session's permissions (default: false).
    inherit_permissions: bool? @json.rename("inheritPermissions"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.exposeDevToolsProtocol"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.exposeDevToolsProtocol"
        }
    }

    implements cdp_types.Command {
        type Response = ExposeDevToolsProtocolReturns;
    }
}

/// Inject object to the target's main frame that provides a communication
/// channel with browser target.
///
/// Injected object will be available as `window[bindingName]`.
///
/// The object has the following API:
/// - `binding.send(json)` - a method to send messages over the remote debugging protocol
/// - `binding.onmessage = json => handleMessage(json)` - a callback that will be called for the protocol notifications and command responses.
class ExposeDevToolsProtocolReturns {}

/// Creates a new empty BrowserContext. Similar to an incognito profile but you can have more than
/// one.
class CreateBrowserContextParams {
    /// If specified, disposes this context when debugging session disconnects.
    dispose_on_detach: bool? @json.rename("disposeOnDetach"),
    /// Proxy server, similar to the one passed to --proxy-server
    proxy_server: string? @json.rename("proxyServer"),
    /// Proxy bypass list, similar to the one passed to --proxy-bypass-list
    proxy_bypass_list: string? @json.rename("proxyBypassList"),
    /// An optional list of origins to grant unlimited cross-origin access to.
    /// Parts of the URL other than those constituting origin are ignored.
    origins_with_universal_network_access: string[]?
        @json.rename("originsWithUniversalNetworkAccess"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.createBrowserContext"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.createBrowserContext"
        }
    }

    implements cdp_types.Command {
        type Response = CreateBrowserContextReturns;
    }
}

/// Creates a new empty BrowserContext. Similar to an incognito profile but you can have more than
/// one.
class CreateBrowserContextReturns {
    /// The id of the context created.
    browser_context_id: root.browser_protocol.browser.BrowserContextId
        @json.rename("browserContextId"),
}

/// Returns all browser contexts created with `Target.createBrowserContext` method.
class GetBrowserContextsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.getBrowserContexts"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.getBrowserContexts"
        }
    }

    implements cdp_types.Command {
        type Response = GetBrowserContextsReturns;
    }
}

/// Returns all browser contexts created with `Target.createBrowserContext` method.
class GetBrowserContextsReturns {
    /// An array of browser context ids.
    browser_context_ids: root.browser_protocol.browser.BrowserContextId[]
        @json.rename("browserContextIds"),
    /// The id of the default browser context if available.
    default_browser_context_id: root.browser_protocol.browser.BrowserContextId?
        @json.rename("defaultBrowserContextId"),

    @@json.omit_nulls
}

/// Creates a new page.
class CreateTargetParams {
    /// The initial URL the page will be navigated to. An empty string indicates about:blank.
    url: string,
    /// Frame left origin in DIP (requires newWindow to be true or headless shell).
    left: int?,
    /// Frame top origin in DIP (requires newWindow to be true or headless shell).
    top: int?,
    /// Frame width in DIP (requires newWindow to be true or headless shell).
    width: int?,
    /// Frame height in DIP (requires newWindow to be true or headless shell).
    height: int?,
    /// Frame window state (requires newWindow to be true or headless shell).
    /// Default is normal.
    window_state: WindowState? @json.rename("windowState"),
    /// The browser context to create the page in.
    browser_context_id: root.browser_protocol.browser.BrowserContextId?
        @json.rename("browserContextId"),
    /// Whether BeginFrames for this target will be controlled via DevTools (headless shell only,
    /// not supported on MacOS yet, false by default).
    enable_begin_frame_control: bool? @json.rename("enableBeginFrameControl"),
    /// Whether to create a new Window or Tab (false by default, not supported by headless shell).
    new_window: bool? @json.rename("newWindow"),
    /// Whether to create the target in background or foreground (false by default, not supported
    /// by headless shell).
    background: bool?,
    /// Whether to create the target of type "tab".
    for_tab: bool? @json.rename("forTab"),
    /// Whether to create a hidden target. The hidden target is observable via protocol, but not
    /// present in the tab UI strip. Cannot be created with `forTab: true`, `newWindow: true` or
    /// `background: false`. The life-time of the tab is limited to the life-time of the session.
    hidden: bool?,
    /// If specified, determines whether the new target should be focused.
    /// By default, the focus behavior depends on the `background` parameter:
    /// - If `background` is false (default) and `focus` is omitted, the new target is focused and the browser window is brought to the foreground.
    /// - If `background` is false and `focus` is false, the target is opened but the browser window's focus remains unchanged (e.g., if the window was in the background, it stays there).
    /// - If `background` is true, setting `focus` to true is not supported and will result in an error.
    focus: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.createTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.createTarget"
        }
    }

    implements cdp_types.Command {
        type Response = CreateTargetReturns;
    }
}

/// Creates a new page.
class CreateTargetReturns {
    /// The id of the page opened.
    target_id: TargetId @json.rename("targetId"),
}

/// Detaches session with given id.
class DetachFromTargetParams {
    /// Session to detach.
    session_id: SessionId? @json.rename("sessionId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.detachFromTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.detachFromTarget"
        }
    }

    implements cdp_types.Command {
        type Response = DetachFromTargetReturns;
    }
}

/// Detaches session with given id.
class DetachFromTargetReturns {}

/// Deletes a BrowserContext. All the belonging pages will be closed without calling their
/// beforeunload hooks.
class DisposeBrowserContextParams {
    browser_context_id: root.browser_protocol.browser.BrowserContextId
        @json.rename("browserContextId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.disposeBrowserContext"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.disposeBrowserContext"
        }
    }

    implements cdp_types.Command {
        type Response = DisposeBrowserContextReturns;
    }
}

/// Deletes a BrowserContext. All the belonging pages will be closed without calling their
/// beforeunload hooks.
class DisposeBrowserContextReturns {}

/// Returns information about a target.
class GetTargetInfoParams {
    target_id: TargetId? @json.rename("targetId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.getTargetInfo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.getTargetInfo"
        }
    }

    implements cdp_types.Command {
        type Response = GetTargetInfoReturns;
    }
}

/// Returns information about a target.
class GetTargetInfoReturns {
    target_info: TargetInfo @json.rename("targetInfo"),
}

/// Retrieves a list of available targets.
class GetTargetsParams {
    /// Only targets matching filter will be reported. If filter is not specified
    /// and target discovery is currently enabled, a filter used for target discovery
    /// is used for consistency.
    filter: TargetFilter?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.getTargets"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.getTargets"
        }
    }

    implements cdp_types.Command {
        type Response = GetTargetsReturns;
    }
}

/// Retrieves a list of available targets.
class GetTargetsReturns {
    /// The list of targets.
    target_infos: TargetInfo[] @json.rename("targetInfos"),
}

/// Controls whether to automatically attach to new targets which are considered
/// to be directly related to this one (for example, iframes or workers).
/// When turned on, attaches to all existing related targets as well. When turned off,
/// automatically detaches from all currently attached targets.
/// This also clears all targets added by `autoAttachRelated` from the list of targets to watch
/// for creation of related targets.
/// You might want to call this recursively for auto-attached targets to attach
/// to all available targets.
class SetAutoAttachParams {
    /// Whether to auto-attach to related targets.
    auto_attach: bool @json.rename("autoAttach"),
    /// Whether to pause new targets when attaching to them. Use `Runtime.runIfWaitingForDebugger`
    /// to run paused targets.
    wait_for_debugger_on_start: bool @json.rename("waitForDebuggerOnStart"),
    /// Enables "flat" access to the session via specifying sessionId attribute in the commands.
    /// We plan to make this the default, deprecate non-flattened mode,
    /// and eventually retire it. See crbug.com/991325.
    flatten: bool?,
    /// Only targets matching filter will be attached.
    filter: TargetFilter?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.setAutoAttach"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.setAutoAttach"
        }
    }

    implements cdp_types.Command {
        type Response = SetAutoAttachReturns;
    }
}

/// Controls whether to automatically attach to new targets which are considered
/// to be directly related to this one (for example, iframes or workers).
/// When turned on, attaches to all existing related targets as well. When turned off,
/// automatically detaches from all currently attached targets.
/// This also clears all targets added by `autoAttachRelated` from the list of targets to watch
/// for creation of related targets.
/// You might want to call this recursively for auto-attached targets to attach
/// to all available targets.
class SetAutoAttachReturns {}

/// Adds the specified target to the list of targets that will be monitored for any related target
/// creation (such as child frames, child workers and new versions of service worker) and reported
/// through `attachedToTarget`. The specified target is also auto-attached.
/// This cancels the effect of any previous `setAutoAttach` and is also cancelled by subsequent
/// `setAutoAttach`. Only available at the Browser target.
class AutoAttachRelatedParams {
    target_id: TargetId @json.rename("targetId"),
    /// Whether to pause new targets when attaching to them. Use `Runtime.runIfWaitingForDebugger`
    /// to run paused targets.
    wait_for_debugger_on_start: bool @json.rename("waitForDebuggerOnStart"),
    /// Only targets matching filter will be attached.
    filter: TargetFilter?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.autoAttachRelated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.autoAttachRelated"
        }
    }

    implements cdp_types.Command {
        type Response = AutoAttachRelatedReturns;
    }
}

/// Adds the specified target to the list of targets that will be monitored for any related target
/// creation (such as child frames, child workers and new versions of service worker) and reported
/// through `attachedToTarget`. The specified target is also auto-attached.
/// This cancels the effect of any previous `setAutoAttach` and is also cancelled by subsequent
/// `setAutoAttach`. Only available at the Browser target.
class AutoAttachRelatedReturns {}

/// Controls whether to discover available targets and notify via
/// `targetCreated/targetInfoChanged/targetDestroyed` events.
class SetDiscoverTargetsParams {
    /// Whether to discover available targets.
    discover: bool,
    /// Only targets matching filter will be attached. If `discover` is false,
    /// `filter` must be omitted or empty.
    filter: TargetFilter?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.setDiscoverTargets"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.setDiscoverTargets"
        }
    }

    implements cdp_types.Command {
        type Response = SetDiscoverTargetsReturns;
    }
}

/// Controls whether to discover available targets and notify via
/// `targetCreated/targetInfoChanged/targetDestroyed` events.
class SetDiscoverTargetsReturns {}

/// Enables target discovery for the specified locations, when `setDiscoverTargets` was set to
/// `true`.
class SetRemoteLocationsParams {
    /// List of remote locations.
    locations: RemoteLocation[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.setRemoteLocations"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.setRemoteLocations"
        }
    }

    implements cdp_types.Command {
        type Response = SetRemoteLocationsReturns;
    }
}

/// Enables target discovery for the specified locations, when `setDiscoverTargets` was set to
/// `true`.
class SetRemoteLocationsReturns {}

/// Gets the targetId of the DevTools page target opened for the given target
/// (if any).
class GetDevToolsTargetParams {
    /// Page or tab target ID.
    target_id: TargetId @json.rename("targetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.getDevToolsTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.getDevToolsTarget"
        }
    }

    implements cdp_types.Command {
        type Response = GetDevToolsTargetReturns;
    }
}

/// Gets the targetId of the DevTools page target opened for the given target
/// (if any).
class GetDevToolsTargetReturns {
    /// The targetId of DevTools page target if exists.
    target_id: TargetId? @json.rename("targetId"),

    @@json.omit_nulls
}

/// Opens a DevTools window for the target.
class OpenDevToolsParams {
    /// This can be the page or tab target ID.
    target_id: TargetId @json.rename("targetId"),
    /// The id of the panel we want DevTools to open initially. Currently
    /// supported panels are elements, console, network, sources, resources,
    /// timeline, chrome-recorder, heap-profiler, lighthouse, and security.
    panel_id: string? @json.rename("panelId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.openDevTools"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.openDevTools"
        }
    }

    implements cdp_types.Command {
        type Response = OpenDevToolsReturns;
    }
}

/// Opens a DevTools window for the target.
class OpenDevToolsReturns {
    /// The targetId of DevTools page target.
    target_id: TargetId @json.rename("targetId"),
}

/// Issued when attached to target because of auto-attach or `attachToTarget` command.
class EventAttachedToTarget {
    /// Identifier assigned to the session used to send/receive messages.
    session_id: SessionId @json.rename("sessionId"),
    target_info: TargetInfo @json.rename("targetInfo"),
    waiting_for_debugger: bool @json.rename("waitingForDebugger"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.attachedToTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.attachedToTarget"
        }
    }
}

/// Issued when detached from target for any reason (including `detachFromTarget` command). Can be
/// issued multiple times per target if multiple sessions have been attached to it.
class EventDetachedFromTarget {
    /// Detached session identifier.
    session_id: SessionId @json.rename("sessionId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.detachedFromTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.detachedFromTarget"
        }
    }
}

/// Notifies about a new protocol message received from the session (as reported in
/// `attachedToTarget` event).
class EventReceivedMessageFromTarget {
    /// Identifier of a session which sends a message.
    session_id: SessionId @json.rename("sessionId"),
    message: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.receivedMessageFromTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.receivedMessageFromTarget"
        }
    }
}

/// Issued when a possible inspection target is created.
class EventTargetCreated {
    target_info: TargetInfo @json.rename("targetInfo"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.targetCreated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.targetCreated"
        }
    }
}

/// Issued when a target is destroyed.
class EventTargetDestroyed {
    target_id: TargetId @json.rename("targetId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.targetDestroyed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.targetDestroyed"
        }
    }
}

/// Issued when a target has crashed.
class EventTargetCrashed {
    target_id: TargetId @json.rename("targetId"),
    /// Termination status type.
    status: string,
    /// Termination error code.
    error_code: int @json.rename("errorCode"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.targetCrashed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.targetCrashed"
        }
    }
}

/// Issued when some information about a target has changed. This only happens between
/// `targetCreated` and `targetDestroyed`.
class EventTargetInfoChanged {
    target_info: TargetInfo @json.rename("targetInfo"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Target.targetInfoChanged"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Target.targetInfoChanged"
        }
    }
}
