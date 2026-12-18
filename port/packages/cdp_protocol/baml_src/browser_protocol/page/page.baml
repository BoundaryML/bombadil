// Generated from Chrome DevTools Protocol domain `Page`. Do not edit.

/// Unique frame identifier.
type FrameId = string;

/// Indicates whether a frame has been identified as an ad.
type AdFrameType = "none" | "child" | "root";

type AdFrameExplanation = "ParentIsAd" | "CreatedByAdScript" | "MatchedBlockingRule";

/// Indicates whether a frame has been identified as an ad and why.
class AdFrameStatus {
    ad_frame_type: AdFrameType @json.rename("adFrameType"),
    explanations: AdFrameExplanation[]?,

    @@json.omit_nulls
}

/// Indicates whether the frame is a secure context and why it is the case.
type SecureContextType = "Secure" | "SecureLocalhost" | "InsecureScheme" | "InsecureAncestor";

/// Indicates whether the frame is cross-origin isolated and why it is the case.
type CrossOriginIsolatedContextType = "Isolated" | "NotIsolated" | "NotIsolatedFeatureDisabled";

type GatedApiFeatures = "SharedArrayBuffers"
    | "SharedArrayBuffersTransferAllowed"
    | "PerformanceMeasureMemory"
    | "PerformanceProfile";

/// All Permissions Policy features. This enum should match the one defined
/// in services/network/public/cpp/permissions_policy/permissions_policy_features.json5.
/// LINT.IfChange(PermissionsPolicyFeature)
type PermissionsPolicyFeature = "accelerometer"
    | "all-screens-capture"
    | "ambient-light-sensor"
    | "aria-notify"
    | "autofill"
    | "autoplay"
    | "bluetooth"
    | "browsing-topics"
    | "camera"
    | "captured-surface-control"
    | "ch-dpr"
    | "ch-device-memory"
    | "ch-downlink"
    | "ch-ect"
    | "ch-prefers-color-scheme"
    | "ch-prefers-reduced-motion"
    | "ch-prefers-reduced-transparency"
    | "ch-rtt"
    | "ch-save-data"
    | "ch-ua"
    | "ch-ua-arch"
    | "ch-ua-bitness"
    | "ch-ua-high-entropy-values"
    | "ch-ua-platform"
    | "ch-ua-model"
    | "ch-ua-mobile"
    | "ch-ua-form-factors"
    | "ch-ua-full-version"
    | "ch-ua-full-version-list"
    | "ch-ua-platform-version"
    | "ch-ua-wow64"
    | "ch-viewport-height"
    | "ch-viewport-width"
    | "ch-width"
    | "clipboard-read"
    | "clipboard-write"
    | "compute-pressure"
    | "controlled-frame"
    | "cross-origin-isolated"
    | "deferred-fetch"
    | "deferred-fetch-minimal"
    | "device-attributes"
    | "digital-credentials-create"
    | "digital-credentials-get"
    | "direct-sockets"
    | "direct-sockets-multicast"
    | "display-capture"
    | "document-domain"
    | "encrypted-media"
    | "execution-while-out-of-viewport"
    | "execution-while-not-rendered"
    | "focus-without-user-activation"
    | "fullscreen"
    | "frobulate"
    | "gamepad"
    | "geolocation"
    | "gyroscope"
    | "haptics"
    | "hid"
    | "identity-credentials-get"
    | "idle-detection"
    | "interest-cohort"
    | "keyboard-map"
    | "language-detector"
    | "language-model"
    | "local-fonts"
    | "local-network"
    | "local-network-access"
    | "loopback-network"
    | "magnetometer"
    | "manual-text"
    | "media-playback-while-not-visible"
    | "microphone"
    | "midi"
    | "on-device-speech-recognition"
    | "otp-credentials"
    | "payment"
    | "picture-in-picture"
    | "private-state-token-issuance"
    | "private-state-token-redemption"
    | "publickey-credentials-create"
    | "publickey-credentials-get"
    | "publickey-credentials-remote-client-data-json"
    | "rewriter"
    | "screen-wake-lock"
    | "serial"
    | "smart-card"
    | "speaker-selection"
    | "storage-access"
    | "sub-apps"
    | "summarizer"
    | "sync-xhr"
    | "tools"
    | "translator"
    | "unbounded-element"
    | "unload"
    | "usb"
    | "usb-unrestricted"
    | "vertical-scroll"
    | "web-app-installation"
    | "webnn"
    | "web-printing"
    | "web-share"
    | "window-management"
    | "writer"
    | "xr-spatial-tracking";

/// LINT.ThenChange(//services/network/public/cpp/permissions_policy/permissions_policy_features.json5:PermissionsPolicy)
/// Reason for a permissions policy feature to be disabled.
type PermissionsPolicyBlockReason = "Header"
    | "IframeAttribute"
    | "InFencedFrameTree"
    | "InIsolatedApp";

class PermissionsPolicyBlockLocator {
    frame_id: FrameId @json.rename("frameId"),
    block_reason: PermissionsPolicyBlockReason @json.rename("blockReason"),
}

class PermissionsPolicyFeatureState {
    feature: PermissionsPolicyFeature,
    allowed: bool,
    locator: PermissionsPolicyBlockLocator?,

    @@json.omit_nulls
}

/// Origin Trial(https://www.chromium.org/blink/origin-trials) support.
/// Status for an Origin Trial token.
type OriginTrialTokenStatus = "Success"
    | "NotSupported"
    | "Insecure"
    | "Expired"
    | "WrongOrigin"
    | "InvalidSignature"
    | "Malformed"
    | "WrongVersion"
    | "FeatureDisabled"
    | "TokenDisabled"
    | "FeatureDisabledForUser"
    | "UnknownTrial";

/// Status for an Origin Trial.
type OriginTrialStatus = "Enabled" | "ValidTokenNotProvided" | "OSNotSupported" | "TrialNotAllowed";

type OriginTrialUsageRestriction = "None" | "Subset";

class OriginTrialToken {
    origin: string,
    match_sub_domains: bool @json.rename("matchSubDomains"),
    trial_name: string @json.rename("trialName"),
    expiry_time: root.browser_protocol.network.TimeSinceEpoch @json.rename("expiryTime"),
    is_third_party: bool @json.rename("isThirdParty"),
    usage_restriction: OriginTrialUsageRestriction @json.rename("usageRestriction"),
}

class OriginTrialTokenWithStatus {
    raw_token_text: string @json.rename("rawTokenText"),
    /// `parsedToken` is present only when the token is extractable and
    /// parsable.
    parsed_token: OriginTrialToken? @json.rename("parsedToken"),
    status: OriginTrialTokenStatus,

    @@json.omit_nulls
}

class OriginTrial {
    trial_name: string @json.rename("trialName"),
    status: OriginTrialStatus,
    tokens_with_status: OriginTrialTokenWithStatus[] @json.rename("tokensWithStatus"),
}

/// Additional information about the frame document's security origin.
class SecurityOriginDetails {
    /// Indicates whether the frame document's security origin is one
    /// of the local hostnames (e.g. "localhost") or IP addresses (IPv4
    /// 127.0.0.0/8 or IPv6 ::1).
    is_localhost: bool @json.rename("isLocalhost"),
}

/// Information about the Frame on the page.
class Frame {
    /// Frame unique identifier.
    id: FrameId,
    /// Parent frame identifier.
    parent_id: FrameId? @json.rename("parentId"),
    /// Identifier of the loader associated with this frame.
    loader_id: root.browser_protocol.network.LoaderId @json.rename("loaderId"),
    /// Frame's name as specified in the tag.
    name: string?,
    /// Frame document's URL without fragment.
    url: string,
    /// Frame document's URL fragment including the '#'.
    url_fragment: string? @json.rename("urlFragment"),
    /// Frame document's registered domain, taking the public suffixes list into account.
    /// Extracted from the Frame's url.
    /// Example URLs: http://www.google.com/file.html -> "google.com"
    /// http://a.b.co.uk/file.html      -> "b.co.uk"
    domain_and_registry: string @json.rename("domainAndRegistry"),
    /// Frame document's security origin.
    security_origin: string @json.rename("securityOrigin"),
    /// Additional details about the frame document's security origin.
    security_origin_details: SecurityOriginDetails? @json.rename("securityOriginDetails"),
    /// Frame document's mimeType as determined by the browser.
    mime_type: string @json.rename("mimeType"),
    /// If the frame failed to load, this contains the URL that could not be loaded. Note that unlike url above, this URL may contain a fragment.
    unreachable_url: string? @json.rename("unreachableUrl"),
    /// Indicates whether this frame was tagged as an ad and why.
    ad_frame_status: AdFrameStatus? @json.rename("adFrameStatus"),
    /// Indicates whether the main document is a secure context and explains why that is the case.
    secure_context_type: SecureContextType @json.rename("secureContextType"),
    /// Indicates whether this is a cross origin isolated context.
    cross_origin_isolated_context_type: CrossOriginIsolatedContextType
        @json.rename("crossOriginIsolatedContextType"),
    /// Indicated which gated APIs / features are available.
    gated_api_features: GatedApiFeatures[] @json.rename("gatedAPIFeatures"),

    @@json.omit_nulls
}

/// Information about the Resource on the page.
class FrameResource {
    /// Resource URL.
    url: string,
    /// Type of this resource.
    type_: root.browser_protocol.network.ResourceType @json.rename("type"),
    /// Resource mimeType as determined by the browser.
    mime_type: string @json.rename("mimeType"),
    /// last-modified timestamp as reported by server.
    last_modified: root.browser_protocol.network.TimeSinceEpoch? @json.rename("lastModified"),
    /// Resource content size.
    content_size: float? @json.rename("contentSize"),
    /// True if the resource failed to load.
    failed: bool?,
    /// True if the resource was canceled during loading.
    canceled: bool?,

    @@json.omit_nulls
}

/// Information about the Frame hierarchy along with their cached resources.
class FrameResourceTree {
    /// Frame information for this tree item.
    frame: Frame,
    /// Child frames.
    child_frames: FrameResourceTree[]? @json.rename("childFrames"),
    /// Information about frame resources.
    resources: FrameResource[],

    @@json.omit_nulls
}

/// Information about the Frame hierarchy.
class FrameTree {
    /// Frame information for this tree item.
    frame: Frame,
    /// Child frames.
    child_frames: FrameTree[]? @json.rename("childFrames"),

    @@json.omit_nulls
}

/// Unique script identifier.
type ScriptIdentifier = string;

/// Transition type.
type TransitionType = "link"
    | "typed"
    | "address_bar"
    | "auto_bookmark"
    | "auto_subframe"
    | "manual_subframe"
    | "generated"
    | "auto_toplevel"
    | "form_submit"
    | "reload"
    | "keyword"
    | "keyword_generated"
    | "other";

/// Navigation history entry.
class NavigationEntry {
    /// Unique id of the navigation history entry.
    id: int,
    /// URL of the navigation history entry.
    url: string,
    /// URL that the user typed in the url bar.
    user_typed_url: string @json.rename("userTypedURL"),
    /// Title of the navigation history entry.
    title: string,
    /// Transition type.
    transition_type: TransitionType @json.rename("transitionType"),
}

/// Screencast frame metadata.
class ScreencastFrameMetadata {
    /// Top offset in DIP.
    offset_top: float @json.rename("offsetTop"),
    /// Page scale factor.
    page_scale_factor: float @json.rename("pageScaleFactor"),
    /// Device screen width in DIP.
    device_width: float @json.rename("deviceWidth"),
    /// Device screen height in DIP.
    device_height: float @json.rename("deviceHeight"),
    /// Position of horizontal scroll in CSS pixels.
    scroll_offset_x: float @json.rename("scrollOffsetX"),
    /// Position of vertical scroll in CSS pixels.
    scroll_offset_y: float @json.rename("scrollOffsetY"),
    /// Frame swap timestamp.
    timestamp: root.browser_protocol.network.TimeSinceEpoch?,
    /// Frame swap timestamp as monotonic time.
    monotonic_timestamp: root.browser_protocol.network.MonotonicTime?
        @json.rename("monotonicTimestamp"),

    @@json.omit_nulls
}

/// Javascript dialog type.
type DialogType = "alert" | "confirm" | "prompt" | "beforeunload";

/// Error while paring app manifest.
class AppManifestError {
    /// Error message.
    message: string,
    /// If critical, this is a non-recoverable parse error.
    critical: int,
    /// Error line.
    line: int,
    /// Error column.
    column: int,
}

/// Parsed app manifest properties.
class AppManifestParsedProperties {
    /// Computed scope value
    scope: string,
}

/// Layout viewport position and dimensions.
class LayoutViewport {
    /// Horizontal offset relative to the document (CSS pixels).
    page_x: int @json.rename("pageX"),
    /// Vertical offset relative to the document (CSS pixels).
    page_y: int @json.rename("pageY"),
    /// Width (CSS pixels), excludes scrollbar if present.
    client_width: int @json.rename("clientWidth"),
    /// Height (CSS pixels), excludes scrollbar if present.
    client_height: int @json.rename("clientHeight"),
}

/// Visual viewport position, dimensions, and scale.
class VisualViewport {
    /// Horizontal offset relative to the layout viewport (CSS pixels).
    offset_x: float @json.rename("offsetX"),
    /// Vertical offset relative to the layout viewport (CSS pixels).
    offset_y: float @json.rename("offsetY"),
    /// Horizontal offset relative to the document (CSS pixels).
    page_x: float @json.rename("pageX"),
    /// Vertical offset relative to the document (CSS pixels).
    page_y: float @json.rename("pageY"),
    /// Width (CSS pixels), excludes scrollbar if present.
    client_width: float @json.rename("clientWidth"),
    /// Height (CSS pixels), excludes scrollbar if present.
    client_height: float @json.rename("clientHeight"),
    /// Scale relative to the ideal viewport (size at width=device-width).
    scale: float,
    /// Page zoom factor (CSS to device independent pixels ratio).
    zoom: float?,

    @@json.omit_nulls
}

/// Viewport for capturing screenshot.
class Viewport {
    /// X offset in device independent pixels (dip).
    x: float,
    /// Y offset in device independent pixels (dip).
    y: float,
    /// Rectangle width in device independent pixels (dip).
    width: float,
    /// Rectangle height in device independent pixels (dip).
    height: float,
    /// Page scale factor.
    scale: float,
}

/// Generic font families collection.
class FontFamilies {
    /// The standard font-family.
    standard: string?,
    /// The fixed font-family.
    fixed: string?,
    /// The serif font-family.
    serif: string?,
    /// The sansSerif font-family.
    sans_serif: string? @json.rename("sansSerif"),
    /// The cursive font-family.
    cursive: string?,
    /// The fantasy font-family.
    fantasy: string?,
    /// The math font-family.
    math: string?,

    @@json.omit_nulls
}

/// Font families collection for a script.
class ScriptFontFamilies {
    /// Name of the script which these font families are defined for.
    script: string,
    /// Generic font families collection for the script.
    font_families: FontFamilies @json.rename("fontFamilies"),
}

/// Default font sizes.
class FontSizes {
    /// Default standard font size.
    standard: int?,
    /// Default fixed font size.
    fixed: int?,

    @@json.omit_nulls
}

type ClientNavigationReason = "anchorClick"
    | "formSubmissionGet"
    | "formSubmissionPost"
    | "httpHeaderRefresh"
    | "initialFrameNavigation"
    | "metaTagRefresh"
    | "other"
    | "pageBlockInterstitial"
    | "reload"
    | "scriptInitiated";

type ClientNavigationDisposition = "currentTab" | "newTab" | "newWindow" | "download";

class InstallabilityErrorArgument {
    /// Argument name (e.g. name:'minimum-icon-size-in-pixels').
    name: string,
    /// Argument value (e.g. value:'64').
    value: string,
}

/// The installability error
class InstallabilityError {
    /// The error id (e.g. 'manifest-missing-suitable-icon').
    error_id: string @json.rename("errorId"),
    /// The list of error arguments (e.g. {name:'minimum-icon-size-in-pixels', value:'64'}).
    error_arguments: InstallabilityErrorArgument[] @json.rename("errorArguments"),
}

/// The referring-policy used for the navigation.
type ReferrerPolicy = "noReferrer"
    | "noReferrerWhenDowngrade"
    | "origin"
    | "originWhenCrossOrigin"
    | "sameOrigin"
    | "strictOrigin"
    | "strictOriginWhenCrossOrigin"
    | "unsafeUrl";

/// Per-script compilation cache parameters for `Page.produceCompilationCache`
class CompilationCacheParams {
    /// The URL of the script to produce a compilation cache entry for.
    url: string,
    /// A hint to the backend whether eager compilation is recommended.
    /// (the actual compilation mode used is upon backend discretion).
    eager: bool?,

    @@json.omit_nulls
}

/// The manifest of a webapp, see
/// https://www.w3.org/TR/appmanifest/#dfn-manifest.
/// Some fields do not appear in the standard since the API is designed to
/// expose more browser internal states.
class FileFilter {
    name: string?,
    accepts: string[]?,

    @@json.omit_nulls
}

class FileHandler {
    action: string,
    name: string,
    /// Mimic a map, name is the key, accepts is the value.
    accepts: FileFilter[]?,
    /// Won't repeat the enums, using string for easy comparison. Same as the
    /// other enums below.
    launch_type: string @json.rename("launchType"),

    @@json.omit_nulls
}

/// The image definition used in both icon and screenshot.
class ImageResource {
    /// The src field in the definition, but changing to url in favor of
    /// consistency.
    url: string,
    sizes: string?,
    type_: string? @json.rename("type"),

    @@json.omit_nulls
}

class LaunchHandler {
    client_mode: string @json.rename("clientMode"),
}

class ProtocolHandler {
    protocol: string,
    url: string,
}

class RelatedApplication {
    id: string?,
    url: string,

    @@json.omit_nulls
}

class ScopeExtension {
    /// Instead of using tuple, this field always returns the serialized string
    /// for easy understanding and comparison.
    origin: string,
    has_origin_wildcard: bool @json.rename("hasOriginWildcard"),
}

class Screenshot {
    image_: ImageResource @json.rename("image"),
    form_factor: string @json.rename("formFactor"),
    label: string?,

    @@json.omit_nulls
}

class ShareTarget {
    action: string,
    method: string,
    enctype: string,
    /// Embed the ShareTargetParams
    title: string?,
    text: string?,
    url: string?,
    files: FileFilter[]?,

    @@json.omit_nulls
}

class Shortcut {
    name: string,
    url: string,
}

class WebAppManifest {
    background_color: string? @json.rename("backgroundColor"),
    /// The extra description provided by the manifest.
    description: string?,
    dir: string?,
    display: string?,
    /// The overrided display mode controlled by the user.
    display_overrides: string[]? @json.rename("displayOverrides"),
    /// The handlers to open files.
    file_handlers: FileHandler[]? @json.rename("fileHandlers"),
    icons: ImageResource[]?,
    id: string?,
    lang: string?,
    /// TODO(crbug.com/1231886): This field is non-standard and part of a Chrome
    /// experiment. See:
    /// https://github.com/WICG/web-app-launch/blob/main/launch_handler.md
    launch_handler: LaunchHandler? @json.rename("launchHandler"),
    name: string?,
    orientation: string?,
    prefer_related_applications: bool? @json.rename("preferRelatedApplications"),
    /// The handlers to open protocols.
    protocol_handlers: ProtocolHandler[]? @json.rename("protocolHandlers"),
    related_applications: RelatedApplication[]? @json.rename("relatedApplications"),
    scope: string?,
    /// Non-standard, see
    /// https://github.com/WICG/manifest-incubations/blob/gh-pages/scope_extensions-explainer.md
    scope_extensions: ScopeExtension[]? @json.rename("scopeExtensions"),
    /// The screenshots used by chromium.
    screenshots: Screenshot[]?,
    share_target: ShareTarget? @json.rename("shareTarget"),
    short_name: string? @json.rename("shortName"),
    shortcuts: Shortcut[]?,
    start_url: string? @json.rename("startUrl"),
    theme_color: string? @json.rename("themeColor"),

    @@json.omit_nulls
}

class SubApp {
    /// Display name of the sub-app.
    name: string,
    /// Scope of the sub-app.
    scope: string,
    /// Manifest id of the sub-app.
    manifest_id: string @json.rename("manifestId"),
    /// Start URL of the sub-app.
    start_url: string @json.rename("startUrl"),
}

/// The type of a frameNavigated event.
type NavigationType = "Navigation" | "BackForwardCacheRestore";

/// List of not restored reasons for back-forward cache.
type BackForwardCacheNotRestoredReason = "NotPrimaryMainFrame"
    | "BackForwardCacheDisabled"
    | "RelatedActiveContentsExist"
    | "HTTPStatusNotOK"
    | "SchemeNotHTTPOrHTTPS"
    | "Loading"
    | "WasGrantedMediaAccess"
    | "DisableForRenderFrameHostCalled"
    | "DomainNotAllowed"
    | "HTTPMethodNotGET"
    | "SubframeIsNavigating"
    | "Timeout"
    | "CacheLimit"
    | "JavaScriptExecution"
    | "RendererProcessKilled"
    | "RendererProcessCrashed"
    | "SchedulerTrackedFeatureUsed"
    | "ConflictingBrowsingInstance"
    | "CacheFlushed"
    | "ServiceWorkerVersionActivation"
    | "SessionRestored"
    | "ServiceWorkerPostMessage"
    | "EnteredBackForwardCacheBeforeServiceWorkerHostAdded"
    | "RenderFrameHostReused_SameSite"
    | "RenderFrameHostReused_CrossSite"
    | "ServiceWorkerClaim"
    | "IgnoreEventAndEvict"
    | "HaveInnerContents"
    | "TimeoutPuttingInCache"
    | "BackForwardCacheDisabledByLowMemory"
    | "BackForwardCacheDisabledByCommandLine"
    | "NetworkRequestDatapipeDrainedAsBytesConsumer"
    | "NetworkRequestRedirected"
    | "NetworkRequestTimeout"
    | "NetworkExceedsBufferLimit"
    | "NavigationCancelledWhileRestoring"
    | "NotMostRecentNavigationEntry"
    | "BackForwardCacheDisabledForPrerender"
    | "UserAgentOverrideDiffers"
    | "ForegroundCacheLimit"
    | "ForwardCacheDisabled"
    | "BrowsingInstanceNotSwapped"
    | "BackForwardCacheDisabledForDelegate"
    | "UnloadHandlerExistsInMainFrame"
    | "UnloadHandlerExistsInSubFrame"
    | "ServiceWorkerUnregistration"
    | "CacheControlNoStore"
    | "CacheControlNoStoreCookieModified"
    | "CacheControlNoStoreHTTPOnlyCookieModified"
    | "NoResponseHead"
    | "Unknown"
    | "ActivationNavigationsDisallowedForBug1234857"
    | "ErrorDocument"
    | "FencedFramesEmbedder"
    | "CookieDisabled"
    | "HTTPAuthRequired"
    | "CookieFlushed"
    | "BroadcastChannelOnMessage"
    | "WebViewSettingsChanged"
    | "WebViewJavaScriptObjectChanged"
    | "WebViewMessageListenerInjected"
    | "WebViewSafeBrowsingAllowlistChanged"
    | "WebViewDocumentStartJavascriptChanged"
    | "WebSocket"
    | "WebTransport"
    | "WebRTC"
    | "MainResourceHasCacheControlNoStore"
    | "MainResourceHasCacheControlNoCache"
    | "SubresourceHasCacheControlNoStore"
    | "SubresourceHasCacheControlNoCache"
    | "ContainsPlugins"
    | "DocumentLoaded"
    | "OutstandingNetworkRequestOthers"
    | "RequestedMIDIPermission"
    | "RequestedAudioCapturePermission"
    | "RequestedVideoCapturePermission"
    | "RequestedBackForwardCacheBlockedSensors"
    | "RequestedBackgroundWorkPermission"
    | "BroadcastChannel"
    | "WebXR"
    | "SharedWorker"
    | "SharedWorkerMessage"
    | "SharedWorkerWithNoActiveClient"
    | "WebLocks"
    | "WebLocksContention"
    | "WebHID"
    | "WebBluetooth"
    | "WebShare"
    | "RequestedStorageAccessGrant"
    | "WebNfc"
    | "OutstandingNetworkRequestFetch"
    | "OutstandingNetworkRequestXHR"
    | "AppBanner"
    | "Printing"
    | "WebDatabase"
    | "PictureInPicture"
    | "SpeechRecognizer"
    | "IdleManager"
    | "PaymentManager"
    | "SpeechSynthesis"
    | "KeyboardLock"
    | "WebOTPService"
    | "OutstandingNetworkRequestDirectSocket"
    | "InjectedJavascript"
    | "InjectedStyleSheet"
    | "KeepaliveRequest"
    | "IndexedDBEvent"
    | "Dummy"
    | "JsNetworkRequestReceivedCacheControlNoStoreResource"
    | "WebRTCUsedWithCCNS"
    | "WebTransportUsedWithCCNS"
    | "WebSocketUsedWithCCNS"
    | "SmartCard"
    | "LiveMediaStreamTrack"
    | "UnloadHandler"
    | "ParserAborted"
    | "ContentSecurityHandler"
    | "ContentWebAuthenticationAPI"
    | "ContentFileChooser"
    | "ContentSerial"
    | "ContentFileSystemAccess"
    | "ContentMediaDevicesDispatcherHost"
    | "ContentWebBluetooth"
    | "ContentWebUSB"
    | "ContentMediaSessionService"
    | "ContentScreenReader"
    | "ContentDiscarded"
    | "EmbedderPopupBlockerTabHelper"
    | "EmbedderSafeBrowsingTriggeredPopupBlocker"
    | "EmbedderSafeBrowsingThreatDetails"
    | "EmbedderAppBannerManager"
    | "EmbedderDomDistillerViewerSource"
    | "EmbedderDomDistillerSelfDeletingRequestDelegate"
    | "EmbedderOomInterventionTabHelper"
    | "EmbedderOfflinePage"
    | "EmbedderChromePasswordManagerClientBindCredentialManager"
    | "EmbedderPermissionRequestManager"
    | "EmbedderModalDialog"
    | "EmbedderExtensions"
    | "EmbedderExtensionMessaging"
    | "EmbedderExtensionMessagingForOpenPort"
    | "EmbedderExtensionSentMessageToCachedFrame"
    | "EmbedderExtensionFrame"
    | "EmbedderPrivilegedWebContents"
    | "RequestedByWebViewClient"
    | "PostMessageByWebViewClient"
    | "CacheControlNoStoreDeviceBoundSessionTerminated"
    | "CacheLimitPrunedOnModerateMemoryPressure"
    | "CacheLimitPrunedOnCriticalMemoryPressure";

/// Types of not restored reasons for back-forward cache.
type BackForwardCacheNotRestoredReasonType = "SupportPending"
    | "PageSupportNeeded"
    | "Circumstantial";

class BackForwardCacheBlockingDetails {
    /// Url of the file where blockage happened. Optional because of tests.
    url: string?,
    /// Function name where blockage happened. Optional because of anonymous functions and tests.
    function_: string? @json.rename("function"),
    /// Line number in the script (0-based).
    line_number: int @json.rename("lineNumber"),
    /// Column number in the script (0-based).
    column_number: int @json.rename("columnNumber"),

    @@json.omit_nulls
}

class BackForwardCacheNotRestoredExplanation {
    /// Type of the reason
    type_: BackForwardCacheNotRestoredReasonType @json.rename("type"),
    /// Not restored reason
    reason: BackForwardCacheNotRestoredReason,
    /// Context associated with the reason. The meaning of this context is
    /// dependent on the reason:
    /// - EmbedderExtensionSentMessageToCachedFrame: the extension ID.
    context: string?,
    details: BackForwardCacheBlockingDetails[]?,

    @@json.omit_nulls
}

class BackForwardCacheNotRestoredExplanationTree {
    /// URL of each frame
    url: string,
    /// Not restored reasons of each frame
    explanations: BackForwardCacheNotRestoredExplanation[],
    /// Array of children frame
    children: BackForwardCacheNotRestoredExplanationTree[],
}

/// Evaluates given script in every frame upon creation (before loading frame's scripts).
class AddScriptToEvaluateOnNewDocumentParams {
    source: string,
    /// If specified, creates an isolated world with the given name and evaluates given script in it.
    /// This world name will be used as the ExecutionContextDescription::name when the corresponding
    /// event is emitted.
    world_name: string? @json.rename("worldName"),
    /// Specifies whether command line API should be available to the script, defaults
    /// to false.
    include_command_line_api: bool? @json.rename("includeCommandLineAPI"),
    /// If true, runs the script immediately on existing execution contexts or worlds.
    /// Default: false.
    run_immediately: bool? @json.rename("runImmediately"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.addScriptToEvaluateOnNewDocument"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.addScriptToEvaluateOnNewDocument"
        }
    }

    implements cdp_types.Command {
        type Response = AddScriptToEvaluateOnNewDocumentReturns;
    }
}

/// Evaluates given script in every frame upon creation (before loading frame's scripts).
class AddScriptToEvaluateOnNewDocumentReturns {
    /// Identifier of the added script.
    identifier: ScriptIdentifier,
}

/// Brings page to front (activates tab).
class BringToFrontParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.bringToFront"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.bringToFront"
        }
    }

    implements cdp_types.Command {
        type Response = BringToFrontReturns;
    }
}

/// Brings page to front (activates tab).
class BringToFrontReturns {}

/// Image compression format (defaults to png).
type CaptureScreenshotFormat = "jpeg" | "png" | "webp";

/// Capture page screenshot.
class CaptureScreenshotParams {
    /// Image compression format (defaults to png).
    format: CaptureScreenshotFormat?,
    /// Compression quality from range [0..100] (jpeg only).
    quality: int?,
    /// Capture the screenshot of a given region only.
    clip: Viewport?,
    /// Capture the screenshot from the surface, rather than the view. Defaults to true.
    from_surface: bool? @json.rename("fromSurface"),
    /// Capture the screenshot beyond the viewport. Defaults to false.
    capture_beyond_viewport: bool? @json.rename("captureBeyondViewport"),
    /// Optimize image encoding for speed, not for resulting size (defaults to false)
    optimize_for_speed: bool? @json.rename("optimizeForSpeed"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.captureScreenshot"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.captureScreenshot"
        }
    }

    implements cdp_types.Command {
        type Response = CaptureScreenshotReturns;
    }
}

/// Capture page screenshot.
class CaptureScreenshotReturns {
    /// Base64-encoded image data.
    data: cdp_types.Binary,
}

/// Format (defaults to mhtml).
type CaptureSnapshotFormat = "mhtml";

/// Returns a snapshot of the page as a string. For MHTML format, the serialization includes
/// iframes, shadow DOM, external resources, and element-inline styles.
class CaptureSnapshotParams {
    /// Format (defaults to mhtml).
    format: CaptureSnapshotFormat?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.captureSnapshot"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.captureSnapshot"
        }
    }

    implements cdp_types.Command {
        type Response = CaptureSnapshotReturns;
    }
}

/// Returns a snapshot of the page as a string. For MHTML format, the serialization includes
/// iframes, shadow DOM, external resources, and element-inline styles.
class CaptureSnapshotReturns {
    /// Serialized page data.
    data: string,
}

/// Creates an isolated world for the given frame.
class CreateIsolatedWorldParams {
    /// Id of the frame in which the isolated world should be created.
    frame_id: FrameId @json.rename("frameId"),
    /// An optional name which is reported in the Execution Context.
    world_name: string? @json.rename("worldName"),
    /// Whether or not universal access should be granted to the isolated world. This is a powerful
    /// option, use with caution.
    grant_univeral_access: bool? @json.rename("grantUniveralAccess"),
    /// An optional content security policy to set for the isolated world.
    /// If omitted, any existing CSP for the world will be cleared.
    /// Note that clearing or updating the CSP does not immediately affect the active
    /// context in the same document because LocalDOMWindow caches the
    /// ContentSecurityPolicy object. The change takes effect on subsequent
    /// navigations when a new window context is created.
    content_security_policy: string? @json.rename("contentSecurityPolicy"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.createIsolatedWorld"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.createIsolatedWorld"
        }
    }

    implements cdp_types.Command {
        type Response = CreateIsolatedWorldReturns;
    }
}

/// Creates an isolated world for the given frame.
class CreateIsolatedWorldReturns {
    /// Execution context of the isolated world.
    execution_context_id: root.js_protocol.runtime.ExecutionContextId
        @json.rename("executionContextId"),
}

/// Disables page domain notifications.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables page domain notifications.
class DisableReturns {}

/// Enables page domain notifications.
class EnableParams {
    /// If true, the `Page.fileChooserOpened` event will be emitted regardless of the state set by
    /// `Page.setInterceptFileChooserDialog` command (default: false).
    enable_file_chooser_opened_event: bool? @json.rename("enableFileChooserOpenedEvent"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables page domain notifications.
class EnableReturns {}

/// Gets the processed manifest for this current document.
/// This API always waits for the manifest to be loaded.
/// If manifestId is provided, and it does not match the manifest of the
/// current document, this API errors out.
/// If there is not a loaded page, this API errors out immediately.
class GetAppManifestParams {
    manifest_id: string? @json.rename("manifestId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getAppManifest"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getAppManifest"
        }
    }

    implements cdp_types.Command {
        type Response = GetAppManifestReturns;
    }
}

/// Gets the processed manifest for this current document.
/// This API always waits for the manifest to be loaded.
/// If manifestId is provided, and it does not match the manifest of the
/// current document, this API errors out.
/// If there is not a loaded page, this API errors out immediately.
class GetAppManifestReturns {
    /// Manifest location.
    url: string,
    errors: AppManifestError[],
    /// Manifest content.
    data: string?,
    manifest: WebAppManifest,

    @@json.omit_nulls
}

class GetInstallabilityErrorsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getInstallabilityErrors"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getInstallabilityErrors"
        }
    }

    implements cdp_types.Command {
        type Response = GetInstallabilityErrorsReturns;
    }
}

class GetInstallabilityErrorsReturns {
    installability_errors: InstallabilityError[] @json.rename("installabilityErrors"),
}

/// Returns the unique (PWA) app id, along with IWA bundle ID and parent app info.
/// Only returns values if the feature flag 'WebAppEnableManifestId' is enabled
class GetAppIdParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getAppId"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getAppId"
        }
    }

    implements cdp_types.Command {
        type Response = GetAppIdReturns;
    }
}

/// Returns the unique (PWA) app id, along with IWA bundle ID and parent app info.
/// Only returns values if the feature flag 'WebAppEnableManifestId' is enabled
class GetAppIdReturns {
    /// App id, either from manifest's id attribute or computed from start_url
    app_id: string? @json.rename("appId"),
    /// Recommendation for manifest's id attribute to match current id computed from start_url
    recommended_id: string? @json.rename("recommendedId"),
    /// The bundle ID for an Isolated Web App (IWA)
    bundle_id: string? @json.rename("bundleId"),
    /// The name of the parent app if this app is a Sub-App
    parent_app_name: string? @json.rename("parentAppName"),

    @@json.omit_nulls
}

/// Returns the list of installed child Sub-Apps for the inspected parent app.
class GetSubAppsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getSubApps"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getSubApps"
        }
    }

    implements cdp_types.Command {
        type Response = GetSubAppsReturns;
    }
}

/// Returns the list of installed child Sub-Apps for the inspected parent app.
class GetSubAppsReturns {
    sub_apps: SubApp[] @json.rename("subApps"),
}

/// Returns the list of sibling Sub-Apps sharing the same parent app if the inspected context is a Sub-App.
class GetSiblingSubAppsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getSiblingSubApps"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getSiblingSubApps"
        }
    }

    implements cdp_types.Command {
        type Response = GetSiblingSubAppsReturns;
    }
}

/// Returns the list of sibling Sub-Apps sharing the same parent app if the inspected context is a Sub-App.
class GetSiblingSubAppsReturns {
    sub_apps: SubApp[] @json.rename("subApps"),
}

class GetAdScriptAncestryParams {
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getAdScriptAncestry"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getAdScriptAncestry"
        }
    }

    implements cdp_types.Command {
        type Response = GetAdScriptAncestryReturns;
    }
}

class GetAdScriptAncestryReturns {
    /// The ancestry chain of ad script identifiers leading to this frame's
    /// creation, along with the root script's filterlist rule. The ancestry
    /// chain is ordered from the most immediate script (in the frame creation
    /// stack) to more distant ancestors (that created the immediately preceding
    /// script). Only sent if frame is labelled as an ad and ids are available.
    ad_script_ancestry: root.browser_protocol.network.AdAncestry? @json.rename("adScriptAncestry"),

    @@json.omit_nulls
}

/// Returns the words that the frame's document added to its spell check custom
/// dictionary with `document.spellCheckCustomDictionary.addWords()`, sorted.
/// Page script cannot read the dictionary back; this lets developers inspect
/// it.
class GetSpellCheckCustomDictionaryParams {
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getSpellCheckCustomDictionary"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getSpellCheckCustomDictionary"
        }
    }

    implements cdp_types.Command {
        type Response = GetSpellCheckCustomDictionaryReturns;
    }
}

/// Returns the words that the frame's document added to its spell check custom
/// dictionary with `document.spellCheckCustomDictionary.addWords()`, sorted.
/// Page script cannot read the dictionary back; this lets developers inspect
/// it.
class GetSpellCheckCustomDictionaryReturns {
    words: string[],
}

/// Returns present frame tree structure.
class GetFrameTreeParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getFrameTree"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getFrameTree"
        }
    }

    implements cdp_types.Command {
        type Response = GetFrameTreeReturns;
    }
}

/// Returns present frame tree structure.
class GetFrameTreeReturns {
    /// Present frame tree structure.
    frame_tree: FrameTree @json.rename("frameTree"),
}

/// Returns metrics relating to the layouting of the page, such as viewport bounds/scale.
class GetLayoutMetricsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getLayoutMetrics"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getLayoutMetrics"
        }
    }

    implements cdp_types.Command {
        type Response = GetLayoutMetricsReturns;
    }
}

/// Returns metrics relating to the layouting of the page, such as viewport bounds/scale.
class GetLayoutMetricsReturns {
    /// Metrics relating to the layout viewport in CSS pixels.
    css_layout_viewport: LayoutViewport @json.rename("cssLayoutViewport"),
    /// Metrics relating to the visual viewport in CSS pixels.
    css_visual_viewport: VisualViewport @json.rename("cssVisualViewport"),
    /// Size of scrollable area in CSS pixels.
    css_content_size: root.browser_protocol.dom.Rect @json.rename("cssContentSize"),
}

/// Returns navigation history for the current page.
class GetNavigationHistoryParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getNavigationHistory"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getNavigationHistory"
        }
    }

    implements cdp_types.Command {
        type Response = GetNavigationHistoryReturns;
    }
}

/// Returns navigation history for the current page.
class GetNavigationHistoryReturns {
    /// Index of the current navigation history entry.
    current_index: int @json.rename("currentIndex"),
    /// Array of navigation history entries.
    entries: NavigationEntry[],
}

/// Resets navigation history for the current page.
class ResetNavigationHistoryParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.resetNavigationHistory"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.resetNavigationHistory"
        }
    }

    implements cdp_types.Command {
        type Response = ResetNavigationHistoryReturns;
    }
}

/// Resets navigation history for the current page.
class ResetNavigationHistoryReturns {}

/// Returns content of the given resource.
class GetResourceContentParams {
    /// Frame id to get resource for.
    frame_id: FrameId @json.rename("frameId"),
    /// URL of the resource to get content for.
    url: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getResourceContent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getResourceContent"
        }
    }

    implements cdp_types.Command {
        type Response = GetResourceContentReturns;
    }
}

/// Returns content of the given resource.
class GetResourceContentReturns {
    /// Resource content.
    content: string,
    /// True, if content was served as base64.
    base64_encoded: bool @json.rename("base64Encoded"),
}

/// Returns present frame / resource tree structure.
class GetResourceTreeParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getResourceTree"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getResourceTree"
        }
    }

    implements cdp_types.Command {
        type Response = GetResourceTreeReturns;
    }
}

/// Returns present frame / resource tree structure.
class GetResourceTreeReturns {
    /// Present frame / resource tree structure.
    frame_tree: FrameResourceTree @json.rename("frameTree"),
}

/// Accepts or dismisses a JavaScript initiated dialog (alert, confirm, prompt, or onbeforeunload).
class HandleJavaScriptDialogParams {
    /// Whether to accept or dismiss the dialog.
    accept: bool,
    /// The text to enter into the dialog prompt before accepting. Used only if this is a prompt
    /// dialog.
    prompt_text: string? @json.rename("promptText"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.handleJavaScriptDialog"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.handleJavaScriptDialog"
        }
    }

    implements cdp_types.Command {
        type Response = HandleJavaScriptDialogReturns;
    }
}

/// Accepts or dismisses a JavaScript initiated dialog (alert, confirm, prompt, or onbeforeunload).
class HandleJavaScriptDialogReturns {}

/// Navigates current page to the given URL.
class NavigateParams {
    /// URL to navigate the page to.
    url: string,
    /// Referrer URL.
    referrer: string?,
    /// Intended transition type.
    transition_type: TransitionType? @json.rename("transitionType"),
    /// Frame id to navigate, if not specified navigates the top frame.
    frame_id: FrameId? @json.rename("frameId"),
    /// Referrer-policy used for the navigation.
    referrer_policy: ReferrerPolicy? @json.rename("referrerPolicy"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.navigate"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.navigate"
        }
    }

    implements cdp_types.Command {
        type Response = NavigateReturns;
    }
}

/// Navigates current page to the given URL.
class NavigateReturns {
    /// Frame id that has navigated (or failed to navigate)
    frame_id: FrameId @json.rename("frameId"),
    /// Loader identifier. This is omitted in case of same-document navigation,
    /// as the previously committed loaderId would not change.
    loader_id: root.browser_protocol.network.LoaderId? @json.rename("loaderId"),
    /// User friendly error message, present if and only if navigation has failed.
    error_text: string? @json.rename("errorText"),
    /// Whether the navigation resulted in a download.
    is_download: bool? @json.rename("isDownload"),

    @@json.omit_nulls
}

/// Navigates current page to the given history entry.
class NavigateToHistoryEntryParams {
    /// Unique id of the entry to navigate to.
    entry_id: int @json.rename("entryId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.navigateToHistoryEntry"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.navigateToHistoryEntry"
        }
    }

    implements cdp_types.Command {
        type Response = NavigateToHistoryEntryReturns;
    }
}

/// Navigates current page to the given history entry.
class NavigateToHistoryEntryReturns {}

/// return as stream
type PrintToPdfTransferMode = "ReturnAsBase64" | "ReturnAsStream";

/// Print page as PDF.
class PrintToPdfParams {
    /// Paper orientation. Defaults to false.
    landscape: bool?,
    /// Display header and footer. Defaults to false.
    display_header_footer: bool? @json.rename("displayHeaderFooter"),
    /// Print background graphics. Defaults to false.
    print_background: bool? @json.rename("printBackground"),
    /// Scale of the webpage rendering. Defaults to 1.
    scale: float?,
    /// Paper width in inches. Defaults to 8.5 inches.
    paper_width: float? @json.rename("paperWidth"),
    /// Paper height in inches. Defaults to 11 inches.
    paper_height: float? @json.rename("paperHeight"),
    /// Top margin in inches. Defaults to 1cm (~0.4 inches).
    margin_top: float? @json.rename("marginTop"),
    /// Bottom margin in inches. Defaults to 1cm (~0.4 inches).
    margin_bottom: float? @json.rename("marginBottom"),
    /// Left margin in inches. Defaults to 1cm (~0.4 inches).
    margin_left: float? @json.rename("marginLeft"),
    /// Right margin in inches. Defaults to 1cm (~0.4 inches).
    margin_right: float? @json.rename("marginRight"),
    /// Paper ranges to print, one based, e.g., '1-5, 8, 11-13'. Pages are
    /// printed in the document order, not in the order specified, and no
    /// more than once.
    /// Defaults to empty string, which implies the entire document is printed.
    /// The page numbers are quietly capped to actual page count of the
    /// document, and ranges beyond the end of the document are ignored.
    /// If this results in no pages to print, an error is reported.
    /// It is an error to specify a range with start greater than end.
    page_ranges: string? @json.rename("pageRanges"),
    /// HTML template for the print header. Should be valid HTML markup with following
    /// classes used to inject printing values into them:
    /// - `date`: formatted print date
    /// - `title`: document title
    /// - `url`: document location
    /// - `pageNumber`: current page number
    /// - `totalPages`: total pages in the document
    ///
    /// For example, `<span class=title></span>` would generate span containing the title.
    header_template: string? @json.rename("headerTemplate"),
    /// HTML template for the print footer. Should use the same format as the `headerTemplate`.
    footer_template: string? @json.rename("footerTemplate"),
    /// Whether or not to prefer page size as defined by css. Defaults to false,
    /// in which case the content will be scaled to fit the paper size.
    prefer_css_page_size: bool? @json.rename("preferCSSPageSize"),
    /// return as stream
    transfer_mode: PrintToPdfTransferMode? @json.rename("transferMode"),
    /// Whether or not to generate tagged (accessible) PDF. Defaults to embedder choice.
    generate_tagged_pdf: bool? @json.rename("generateTaggedPDF"),
    /// Whether or not to embed the document outline into the PDF.
    generate_document_outline: bool? @json.rename("generateDocumentOutline"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.printToPDF"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.printToPDF"
        }
    }

    implements cdp_types.Command {
        type Response = PrintToPdfReturns;
    }
}

/// Print page as PDF.
class PrintToPdfReturns {
    /// Base64-encoded pdf data. Empty if |returnAsStream| is specified.
    data: cdp_types.Binary,
    /// A handle of the stream that holds resulting PDF data.
    stream: root.browser_protocol.io.StreamHandle?,

    @@json.omit_nulls
}

/// Reloads given page optionally ignoring the cache.
class ReloadParams {
    /// If true, browser cache is ignored (as if the user pressed Shift+refresh).
    ignore_cache: bool? @json.rename("ignoreCache"),
    /// If set, the script will be injected into all frames of the inspected page after reload.
    /// Argument will be ignored if reloading dataURL origin.
    script_to_evaluate_on_load: string? @json.rename("scriptToEvaluateOnLoad"),
    /// If set, an error will be thrown if the target page's main frame's
    /// loader id does not match the provided id. This prevents accidentally
    /// reloading an unintended target in case there's a racing navigation.
    loader_id: root.browser_protocol.network.LoaderId? @json.rename("loaderId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.reload"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.reload"
        }
    }

    implements cdp_types.Command {
        type Response = ReloadReturns;
    }
}

/// Reloads given page optionally ignoring the cache.
class ReloadReturns {}

/// Removes given script from the list.
class RemoveScriptToEvaluateOnNewDocumentParams {
    identifier: ScriptIdentifier,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.removeScriptToEvaluateOnNewDocument"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.removeScriptToEvaluateOnNewDocument"
        }
    }

    implements cdp_types.Command {
        type Response = RemoveScriptToEvaluateOnNewDocumentReturns;
    }
}

/// Removes given script from the list.
class RemoveScriptToEvaluateOnNewDocumentReturns {}

/// Acknowledges that a screencast frame has been received by the frontend.
class ScreencastFrameAckParams {
    /// Frame number.
    session_id: int @json.rename("sessionId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.screencastFrameAck"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.screencastFrameAck"
        }
    }

    implements cdp_types.Command {
        type Response = ScreencastFrameAckReturns;
    }
}

/// Acknowledges that a screencast frame has been received by the frontend.
class ScreencastFrameAckReturns {}

/// Searches for given string in resource content.
class SearchInResourceParams {
    /// Frame id for resource to search in.
    frame_id: FrameId @json.rename("frameId"),
    /// URL of the resource to search in.
    url: string,
    /// String to search for.
    query: string,
    /// If true, search is case sensitive.
    case_sensitive: bool? @json.rename("caseSensitive"),
    /// If true, treats string parameter as regex.
    is_regex: bool? @json.rename("isRegex"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.searchInResource"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.searchInResource"
        }
    }

    implements cdp_types.Command {
        type Response = SearchInResourceReturns;
    }
}

/// Searches for given string in resource content.
class SearchInResourceReturns {
    /// List of search matches.
    result: root.js_protocol.debugger.SearchMatch[],
}

/// Enable Chrome's experimental ad filter on all sites.
class SetAdBlockingEnabledParams {
    /// Whether to block ads.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setAdBlockingEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setAdBlockingEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetAdBlockingEnabledReturns;
    }
}

/// Enable Chrome's experimental ad filter on all sites.
class SetAdBlockingEnabledReturns {}

/// Enable page Content Security Policy by-passing.
class SetBypassCspParams {
    /// Whether to bypass page CSP.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setBypassCSP"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setBypassCSP"
        }
    }

    implements cdp_types.Command {
        type Response = SetBypassCspReturns;
    }
}

/// Enable page Content Security Policy by-passing.
class SetBypassCspReturns {}

/// Get Permissions Policy state on given frame.
class GetPermissionsPolicyStateParams {
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getPermissionsPolicyState"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getPermissionsPolicyState"
        }
    }

    implements cdp_types.Command {
        type Response = GetPermissionsPolicyStateReturns;
    }
}

/// Get Permissions Policy state on given frame.
class GetPermissionsPolicyStateReturns {
    states: PermissionsPolicyFeatureState[],
}

/// Get Origin Trials on given frame.
class GetOriginTrialsParams {
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getOriginTrials"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getOriginTrials"
        }
    }

    implements cdp_types.Command {
        type Response = GetOriginTrialsReturns;
    }
}

/// Get Origin Trials on given frame.
class GetOriginTrialsReturns {
    origin_trials: OriginTrial[] @json.rename("originTrials"),
}

/// Set generic font families.
class SetFontFamiliesParams {
    /// Specifies font families to set. If a font family is not specified, it won't be changed.
    font_families: FontFamilies @json.rename("fontFamilies"),
    /// Specifies font families to set for individual scripts.
    for_scripts: ScriptFontFamilies[]? @json.rename("forScripts"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setFontFamilies"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setFontFamilies"
        }
    }

    implements cdp_types.Command {
        type Response = SetFontFamiliesReturns;
    }
}

/// Set generic font families.
class SetFontFamiliesReturns {}

/// Set default font sizes.
class SetFontSizesParams {
    /// Specifies font sizes to set. If a font size is not specified, it won't be changed.
    font_sizes: FontSizes @json.rename("fontSizes"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setFontSizes"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setFontSizes"
        }
    }

    implements cdp_types.Command {
        type Response = SetFontSizesReturns;
    }
}

/// Set default font sizes.
class SetFontSizesReturns {}

/// Sets given markup as the document's HTML.
class SetDocumentContentParams {
    /// Frame id to set HTML for.
    frame_id: FrameId @json.rename("frameId"),
    /// HTML content to set.
    html: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setDocumentContent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setDocumentContent"
        }
    }

    implements cdp_types.Command {
        type Response = SetDocumentContentReturns;
    }
}

/// Sets given markup as the document's HTML.
class SetDocumentContentReturns {}

/// Controls whether page will emit lifecycle events.
class SetLifecycleEventsEnabledParams {
    /// If true, starts emitting lifecycle events.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setLifecycleEventsEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setLifecycleEventsEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetLifecycleEventsEnabledReturns;
    }
}

/// Controls whether page will emit lifecycle events.
class SetLifecycleEventsEnabledReturns {}

/// Image compression format.
type StartScreencastFormat = "jpeg" | "png";

/// Starts sending each frame using the `screencastFrame` event.
class StartScreencastParams {
    /// Image compression format.
    format: StartScreencastFormat?,
    /// Compression quality from range [0..100].
    quality: int?,
    /// Maximum screenshot width.
    max_width: int? @json.rename("maxWidth"),
    /// Maximum screenshot height.
    max_height: int? @json.rename("maxHeight"),
    /// Send every n-th frame. Must be a positive integer.
    every_nth_frame: int? @json.rename("everyNthFrame"),
    /// Maximum number of frames sent until screencastFrameAck is required.
    /// Defaults to 3. Must be a positive integer.
    max_frames_in_flight: int? @json.rename("maxFramesInFlight"),
    /// By default, after screencastFrameAck arrives, the next produced frame is sent.
    /// Passing this flag enables storing the last produced frame in memory, which is
    /// immediately sent upon screencastFrameAck. This way, overall performance is
    /// traded for a better latency.
    send_last_frame: bool? @json.rename("sendLastFrame"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.startScreencast"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.startScreencast"
        }
    }

    implements cdp_types.Command {
        type Response = StartScreencastReturns;
    }
}

/// Starts sending each frame using the `screencastFrame` event.
class StartScreencastReturns {}

/// Starts screencast video recording.
class StartScreenRecordingParams {
    audio_: bool? @json.rename("audio"),
    /// Maximum frame width in pixels.
    max_width: int? @json.rename("maxWidth"),
    /// Maximum frame height in pixels.
    max_height: int? @json.rename("maxHeight"),
    /// Maximum frame rate in frames per second.
    frame_rate: int? @json.rename("frameRate"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.startScreenRecording"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.startScreenRecording"
        }
    }

    implements cdp_types.Command {
        type Response = StartScreenRecordingReturns;
    }
}

/// Starts screencast video recording.
class StartScreenRecordingReturns {
    /// A handle of the stream that holds resulting screencast data.
    stream: root.browser_protocol.io.StreamHandle,
}

/// Stops screencast video recording.
class StopScreenRecordingParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.stopScreenRecording"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.stopScreenRecording"
        }
    }

    implements cdp_types.Command {
        type Response = StopScreenRecordingReturns;
    }
}

/// Stops screencast video recording.
class StopScreenRecordingReturns {
    /// A handle of the stream that holds resulting screencast data.
    stream: root.browser_protocol.io.StreamHandle,
}

/// Force the page stop all navigations and pending resource fetches.
class StopLoadingParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.stopLoading"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.stopLoading"
        }
    }

    implements cdp_types.Command {
        type Response = StopLoadingReturns;
    }
}

/// Force the page stop all navigations and pending resource fetches.
class StopLoadingReturns {}

/// Crashes renderer on the IO thread, generates minidumps.
class CrashParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.crash"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.crash"
        }
    }

    implements cdp_types.Command {
        type Response = CrashReturns;
    }
}

/// Crashes renderer on the IO thread, generates minidumps.
class CrashReturns {}

/// Tries to close page, running its beforeunload hooks, if any.
class CloseParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.close"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.close"
        }
    }

    implements cdp_types.Command {
        type Response = CloseReturns;
    }
}

/// Tries to close page, running its beforeunload hooks, if any.
class CloseReturns {}

/// Target lifecycle state
type SetWebLifecycleStateState = "frozen" | "active";

/// Tries to update the web lifecycle state of the page.
/// It will transition the page to the given state according to:
/// https://github.com/WICG/web-lifecycle/
class SetWebLifecycleStateParams {
    /// Target lifecycle state
    state: SetWebLifecycleStateState,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setWebLifecycleState"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setWebLifecycleState"
        }
    }

    implements cdp_types.Command {
        type Response = SetWebLifecycleStateReturns;
    }
}

/// Tries to update the web lifecycle state of the page.
/// It will transition the page to the given state according to:
/// https://github.com/WICG/web-lifecycle/
class SetWebLifecycleStateReturns {}

/// Stops sending each frame in the `screencastFrame`.
class StopScreencastParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.stopScreencast"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.stopScreencast"
        }
    }

    implements cdp_types.Command {
        type Response = StopScreencastReturns;
    }
}

/// Stops sending each frame in the `screencastFrame`.
class StopScreencastReturns {}

/// Requests backend to produce compilation cache for the specified scripts.
/// `scripts` are appended to the list of scripts for which the cache
/// would be produced. The list may be reset during page navigation.
/// When script with a matching URL is encountered, the cache is optionally
/// produced upon backend discretion, based on internal heuristics.
/// See also: `Page.compilationCacheProduced`.
class ProduceCompilationCacheParams {
    scripts: CompilationCacheParams[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.produceCompilationCache"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.produceCompilationCache"
        }
    }

    implements cdp_types.Command {
        type Response = ProduceCompilationCacheReturns;
    }
}

/// Requests backend to produce compilation cache for the specified scripts.
/// `scripts` are appended to the list of scripts for which the cache
/// would be produced. The list may be reset during page navigation.
/// When script with a matching URL is encountered, the cache is optionally
/// produced upon backend discretion, based on internal heuristics.
/// See also: `Page.compilationCacheProduced`.
class ProduceCompilationCacheReturns {}

/// Seeds compilation cache for given url. Compilation cache does not survive
/// cross-process navigation.
class AddCompilationCacheParams {
    url: string,
    /// Base64-encoded data
    data: cdp_types.Binary,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.addCompilationCache"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.addCompilationCache"
        }
    }

    implements cdp_types.Command {
        type Response = AddCompilationCacheReturns;
    }
}

/// Seeds compilation cache for given url. Compilation cache does not survive
/// cross-process navigation.
class AddCompilationCacheReturns {}

/// Clears seeded compilation cache.
class ClearCompilationCacheParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.clearCompilationCache"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.clearCompilationCache"
        }
    }

    implements cdp_types.Command {
        type Response = ClearCompilationCacheReturns;
    }
}

/// Clears seeded compilation cache.
class ClearCompilationCacheReturns {}

type SetSpcTransactionModeMode = "none"
    | "autoAccept"
    | "autoChooseToAuthAnotherWay"
    | "autoReject"
    | "autoOptOut";

/// Sets the Secure Payment Confirmation transaction mode.
/// https://w3c.github.io/secure-payment-confirmation/#sctn-automation-set-spc-transaction-mode
class SetSpcTransactionModeParams {
    mode: SetSpcTransactionModeMode,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setSPCTransactionMode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setSPCTransactionMode"
        }
    }

    implements cdp_types.Command {
        type Response = SetSpcTransactionModeReturns;
    }
}

/// Sets the Secure Payment Confirmation transaction mode.
/// https://w3c.github.io/secure-payment-confirmation/#sctn-automation-set-spc-transaction-mode
class SetSpcTransactionModeReturns {}

type SetRphRegistrationModeMode = "none" | "autoAccept" | "autoReject";

/// Extensions for Custom Handlers API:
/// https://html.spec.whatwg.org/multipage/system-state.html#rph-automation
class SetRphRegistrationModeParams {
    mode: SetRphRegistrationModeMode,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setRPHRegistrationMode"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setRPHRegistrationMode"
        }
    }

    implements cdp_types.Command {
        type Response = SetRphRegistrationModeReturns;
    }
}

/// Extensions for Custom Handlers API:
/// https://html.spec.whatwg.org/multipage/system-state.html#rph-automation
class SetRphRegistrationModeReturns {}

/// Generates a report for testing.
class GenerateTestReportParams {
    /// Message to be displayed in the report.
    message: string,
    /// Specifies the endpoint group to deliver the report to.
    group: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.generateTestReport"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.generateTestReport"
        }
    }

    implements cdp_types.Command {
        type Response = GenerateTestReportReturns;
    }
}

/// Generates a report for testing.
class GenerateTestReportReturns {}

/// Pauses page execution. Can be resumed using generic Runtime.runIfWaitingForDebugger.
class WaitForDebuggerParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.waitForDebugger"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.waitForDebugger"
        }
    }

    implements cdp_types.Command {
        type Response = WaitForDebuggerReturns;
    }
}

/// Pauses page execution. Can be resumed using generic Runtime.runIfWaitingForDebugger.
class WaitForDebuggerReturns {}

/// Intercept file chooser requests and transfer control to protocol clients.
/// When file chooser interception is enabled, native file chooser dialog is not shown.
/// Instead, a protocol event `Page.fileChooserOpened` is emitted.
class SetInterceptFileChooserDialogParams {
    enabled: bool,
    /// If true, cancels the dialog by emitting relevant events (if any)
    /// in addition to not showing it if the interception is enabled
    /// (default: false).
    cancel: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setInterceptFileChooserDialog"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setInterceptFileChooserDialog"
        }
    }

    implements cdp_types.Command {
        type Response = SetInterceptFileChooserDialogReturns;
    }
}

/// Intercept file chooser requests and transfer control to protocol clients.
/// When file chooser interception is enabled, native file chooser dialog is not shown.
/// Instead, a protocol event `Page.fileChooserOpened` is emitted.
class SetInterceptFileChooserDialogReturns {}

/// Enable/disable prerendering manually.
///
/// This command is a short-term solution for https://crbug.com/1440085.
/// See https://docs.google.com/document/d/12HVmFxYj5Jc-eJr5OmWsa2bqTJsbgGLKI6ZIyx0_wpA
/// for more details.
///
/// TODO(https://crbug.com/1440085): Remove this once Puppeteer supports tab targets.
class SetPrerenderingAllowedParams {
    is_allowed: bool @json.rename("isAllowed"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setPrerenderingAllowed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setPrerenderingAllowed"
        }
    }

    implements cdp_types.Command {
        type Response = SetPrerenderingAllowedReturns;
    }
}

/// Enable/disable prerendering manually.
///
/// This command is a short-term solution for https://crbug.com/1440085.
/// See https://docs.google.com/document/d/12HVmFxYj5Jc-eJr5OmWsa2bqTJsbgGLKI6ZIyx0_wpA
/// for more details.
///
/// TODO(https://crbug.com/1440085): Remove this once Puppeteer supports tab targets.
class SetPrerenderingAllowedReturns {}

/// Get the annotated page content for the main frame.
/// This is an experimental command that is subject to change.
class GetAnnotatedPageContentParams {
    /// Whether to include actionable information. Defaults to true.
    include_actionable_information: bool? @json.rename("includeActionableInformation"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.getAnnotatedPageContent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.getAnnotatedPageContent"
        }
    }

    implements cdp_types.Command {
        type Response = GetAnnotatedPageContentReturns;
    }
}

/// Get the annotated page content for the main frame.
/// This is an experimental command that is subject to change.
class GetAnnotatedPageContentReturns {
    /// The annotated page content as a base64 encoded protobuf.
    /// The format is defined by the `AnnotatedPageContent` message in
    /// components/optimization_guide/proto/features/common_quality_data.proto
    content: cdp_types.Binary,
}

/// Configures input visualization on the page.
class SetInputVisualizationParams {
    /// Whether to enable click visualization.
    clicks: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.setInputVisualization"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.setInputVisualization"
        }
    }

    implements cdp_types.Command {
        type Response = SetInputVisualizationReturns;
    }
}

/// Configures input visualization on the page.
class SetInputVisualizationReturns {}

class EventDomContentEventFired {
    timestamp: root.browser_protocol.network.MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.domContentEventFired"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.domContentEventFired"
        }
    }
}

/// Input mode.
type FileChooserOpenedMode = "selectSingle" | "selectMultiple";

/// Emitted only when `page.interceptFileChooser` is enabled.
class EventFileChooserOpened {
    /// Id of the frame containing input node.
    frame_id: FrameId @json.rename("frameId"),
    /// Input mode.
    mode: FileChooserOpenedMode,
    /// Input node id. Only present for file choosers opened via an `<input type="file">` element.
    backend_node_id: root.browser_protocol.dom.BackendNodeId? @json.rename("backendNodeId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.fileChooserOpened"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.fileChooserOpened"
        }
    }
}

/// Fired when frame has been attached to its parent.
class EventFrameAttached {
    /// Id of the frame that has been attached.
    frame_id: FrameId @json.rename("frameId"),
    /// Parent frame identifier.
    parent_frame_id: FrameId @json.rename("parentFrameId"),
    /// JavaScript stack trace of when frame was attached, only set if frame initiated from script.
    stack: root.js_protocol.runtime.StackTrace?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameAttached"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameAttached"
        }
    }
}

type FrameDetachedReason = "remove" | "swap";

/// Fired when frame has been detached from its parent.
class EventFrameDetached {
    /// Id of the frame that has been detached.
    frame_id: FrameId @json.rename("frameId"),
    reason: FrameDetachedReason,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameDetached"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameDetached"
        }
    }
}

/// Fired before frame subtree is detached. Emitted before any frame of the
/// subtree is actually detached.
class EventFrameSubtreeWillBeDetached {
    /// Id of the frame that is the root of the subtree that will be detached.
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameSubtreeWillBeDetached"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameSubtreeWillBeDetached"
        }
    }
}

/// Fired once navigation of the frame has completed. Frame is now associated with the new loader.
class EventFrameNavigated {
    /// Frame object.
    frame: Frame,
    type_: NavigationType @json.rename("type"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameNavigated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameNavigated"
        }
    }
}

/// Fired when opening document to write to.
class EventDocumentOpened {
    /// Frame object.
    frame: Frame,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.documentOpened"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.documentOpened"
        }
    }
}

class EventFrameResized {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameResized"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameResized"
        }
    }
}

type FrameStartedNavigatingNavigationType = "reload"
    | "reloadBypassingCache"
    | "restore"
    | "restoreWithPost"
    | "historySameDocument"
    | "historyDifferentDocument"
    | "sameDocument"
    | "differentDocument";

/// Fired when a navigation starts. This event is fired for both
/// renderer-initiated and browser-initiated navigations. For renderer-initiated
/// navigations, the event is fired after `frameRequestedNavigation`.
/// Navigation may still be cancelled after the event is issued. Multiple events
/// can be fired for a single navigation, for example, when a same-document
/// navigation becomes a cross-document navigation (such as in the case of a
/// frameset).
class EventFrameStartedNavigating {
    /// ID of the frame that is being navigated.
    frame_id: FrameId @json.rename("frameId"),
    /// The URL the navigation started with. The final URL can be different.
    url: string,
    /// Loader identifier. Even though it is present in case of same-document
    /// navigation, the previously committed loaderId would not change unless
    /// the navigation changes from a same-document to a cross-document
    /// navigation.
    loader_id: root.browser_protocol.network.LoaderId @json.rename("loaderId"),
    navigation_type: FrameStartedNavigatingNavigationType @json.rename("navigationType"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameStartedNavigating"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameStartedNavigating"
        }
    }
}

/// Fired when a renderer-initiated navigation is requested.
/// Navigation may still be cancelled after the event is issued.
class EventFrameRequestedNavigation {
    /// Id of the frame that is being navigated.
    frame_id: FrameId @json.rename("frameId"),
    /// The reason for the navigation.
    reason: ClientNavigationReason,
    /// The destination URL for the requested navigation.
    url: string,
    /// The disposition for the navigation.
    disposition: ClientNavigationDisposition,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameRequestedNavigation"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameRequestedNavigation"
        }
    }
}

/// Fired when frame has started loading.
class EventFrameStartedLoading {
    /// Id of the frame that has started loading.
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameStartedLoading"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameStartedLoading"
        }
    }
}

/// Fired when frame has stopped loading.
class EventFrameStoppedLoading {
    /// Id of the frame that has stopped loading.
    frame_id: FrameId @json.rename("frameId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.frameStoppedLoading"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.frameStoppedLoading"
        }
    }
}

/// Fired when interstitial page was hidden
class EventInterstitialHidden {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.interstitialHidden"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.interstitialHidden"
        }
    }
}

/// Fired when interstitial page was shown
class EventInterstitialShown {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.interstitialShown"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.interstitialShown"
        }
    }
}

/// Fired when a JavaScript initiated dialog (alert, confirm, prompt, or onbeforeunload) has been
/// closed.
class EventJavascriptDialogClosed {
    /// Frame id.
    frame_id: FrameId @json.rename("frameId"),
    /// Whether dialog was confirmed.
    result: bool,
    /// User input in case of prompt.
    user_input: string @json.rename("userInput"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.javascriptDialogClosed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.javascriptDialogClosed"
        }
    }
}

/// Fired when a JavaScript initiated dialog (alert, confirm, prompt, or onbeforeunload) is about to
/// open.
class EventJavascriptDialogOpening {
    /// Frame url.
    url: string,
    /// Frame id.
    frame_id: FrameId @json.rename("frameId"),
    /// Message that will be displayed by the dialog.
    message: string,
    /// Dialog type.
    type_: DialogType @json.rename("type"),
    /// True iff browser is capable showing or acting on the given dialog. When browser has no
    /// dialog handler for given target, calling alert while Page domain is engaged will stall
    /// the page execution. Execution can be resumed via calling Page.handleJavaScriptDialog.
    has_browser_handler: bool @json.rename("hasBrowserHandler"),
    /// Default dialog prompt.
    default_prompt: string? @json.rename("defaultPrompt"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.javascriptDialogOpening"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.javascriptDialogOpening"
        }
    }
}

/// Fired for lifecycle events (navigation, load, paint, etc) in the current
/// target (including local frames).
class EventLifecycleEvent {
    /// Id of the frame.
    frame_id: FrameId @json.rename("frameId"),
    /// Loader identifier. Empty string if the request is fetched from worker.
    loader_id: root.browser_protocol.network.LoaderId @json.rename("loaderId"),
    name: string,
    timestamp: root.browser_protocol.network.MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.lifecycleEvent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.lifecycleEvent"
        }
    }
}

/// Fired for failed bfcache history navigations if BackForwardCache feature is enabled. Do
/// not assume any ordering with the Page.frameNavigated event. This event is fired only for
/// main-frame history navigation where the document changes (non-same-document navigations),
/// when bfcache navigation fails.
class EventBackForwardCacheNotUsed {
    /// The loader id for the associated navigation.
    loader_id: root.browser_protocol.network.LoaderId @json.rename("loaderId"),
    /// The frame id of the associated frame.
    frame_id: FrameId @json.rename("frameId"),
    /// Array of reasons why the page could not be cached. This must not be empty.
    not_restored_explanations: BackForwardCacheNotRestoredExplanation[]
        @json.rename("notRestoredExplanations"),
    /// Tree structure of reasons why the page could not be cached for each frame.
    not_restored_explanations_tree: BackForwardCacheNotRestoredExplanationTree?
        @json.rename("notRestoredExplanationsTree"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.backForwardCacheNotUsed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.backForwardCacheNotUsed"
        }
    }
}

class EventLoadEventFired {
    timestamp: root.browser_protocol.network.MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.loadEventFired"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.loadEventFired"
        }
    }
}

/// Navigation type
type NavigatedWithinDocumentNavigationType = "fragment" | "historyApi" | "other";

/// Fired when same-document navigation happens, e.g. due to history API usage or anchor navigation.
class EventNavigatedWithinDocument {
    /// Id of the frame.
    frame_id: FrameId @json.rename("frameId"),
    /// Frame's new url.
    url: string,
    /// Navigation type
    navigation_type: NavigatedWithinDocumentNavigationType @json.rename("navigationType"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.navigatedWithinDocument"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.navigatedWithinDocument"
        }
    }
}

/// Compressed image data requested by the `startScreencast`.
class EventScreencastFrame {
    /// Base64-encoded compressed image.
    data: cdp_types.Binary,
    /// Screencast frame metadata.
    metadata: ScreencastFrameMetadata,
    /// Frame number.
    session_id: int @json.rename("sessionId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.screencastFrame"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.screencastFrame"
        }
    }
}

/// Fired when the page with currently enabled screencast was shown or hidden `.
class EventScreencastVisibilityChanged {
    /// True if the page is visible.
    visible: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.screencastVisibilityChanged"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.screencastVisibilityChanged"
        }
    }
}

/// Fired when a new window is going to be opened, via window.open(), link click, form submission,
/// etc.
class EventWindowOpen {
    /// The URL for the new window.
    url: string,
    /// Window name.
    window_name: string @json.rename("windowName"),
    /// An array of enabled window features.
    window_features: string[] @json.rename("windowFeatures"),
    /// Whether or not it was triggered by user gesture.
    user_gesture: bool @json.rename("userGesture"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.windowOpen"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.windowOpen"
        }
    }
}

/// Issued for every compilation cache generated.
class EventCompilationCacheProduced {
    url: string,
    /// Base64-encoded data
    data: cdp_types.Binary,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Page.compilationCacheProduced"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Page.compilationCacheProduced"
        }
    }
}
