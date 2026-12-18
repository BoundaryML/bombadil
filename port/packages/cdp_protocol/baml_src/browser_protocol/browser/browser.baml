// Generated from Chrome DevTools Protocol domain `Browser`. Do not edit.

type BrowserContextId = string;

type WindowId = int;

/// The state of the browser window.
type WindowState = "normal" | "minimized" | "maximized" | "fullscreen";

/// Browser window bounds information
class Bounds {
    /// The offset from the left edge of the screen to the window in pixels.
    left: int?,
    /// The offset from the top edge of the screen to the window in pixels.
    top: int?,
    /// The window width in pixels.
    width: int?,
    /// The window height in pixels.
    height: int?,
    /// The window state. Default to normal.
    window_state: WindowState? @json.rename("windowState"),

    @@json.omit_nulls
}

type PermissionType = "ar"
    | "audioCapture"
    | "automaticFullscreen"
    | "backgroundFetch"
    | "backgroundSync"
    | "cameraPanTiltZoom"
    | "capturedSurfaceControl"
    | "clipboardReadWrite"
    | "clipboardSanitizedWrite"
    | "displayCapture"
    | "durableStorage"
    | "geolocation"
    | "handTracking"
    | "idleDetection"
    | "keyboardLock"
    | "localFonts"
    | "localNetwork"
    | "localNetworkAccess"
    | "loopbackNetwork"
    | "midi"
    | "midiSysex"
    | "nfc"
    | "notifications"
    | "paymentHandler"
    | "periodicBackgroundSync"
    | "pointerLock"
    | "protectedMediaIdentifier"
    | "sensors"
    | "smartCard"
    | "speakerSelection"
    | "storageAccess"
    | "topLevelStorageAccess"
    | "videoCapture"
    | "vr"
    | "wakeLockScreen"
    | "wakeLockSystem"
    | "webAppInstallation"
    | "webPrinting"
    | "windowManagement";

type PermissionSetting = "granted" | "denied" | "prompt";

/// Definition of PermissionDescriptor defined in the Permissions API:
/// https://w3c.github.io/permissions/#dom-permissiondescriptor.
class PermissionDescriptor {
    /// Name of permission.
    /// See https://cs.chromium.org/chromium/src/third_party/blink/renderer/modules/permissions/permission_descriptor.idl for valid permission names.
    name: string,
    /// For "midi" permission, may also specify sysex control.
    sysex: bool?,
    /// For "push" permission, may specify userVisibleOnly.
    /// Note that userVisibleOnly = true is the only currently supported type.
    user_visible_only: bool? @json.rename("userVisibleOnly"),
    /// For "clipboard" permission, may specify allowWithoutSanitization.
    allow_without_sanitization: bool? @json.rename("allowWithoutSanitization"),
    /// For "fullscreen" permission, must specify allowWithoutGesture:true.
    allow_without_gesture: bool? @json.rename("allowWithoutGesture"),
    /// For "camera" permission, may specify panTiltZoom.
    pan_tilt_zoom: bool? @json.rename("panTiltZoom"),

    @@json.omit_nulls
}

/// Browser command ids used by executeBrowserCommand.
type BrowserCommandId = "openTabSearch" | "closeTabSearch" | "openGlic";

/// Chrome histogram bucket.
class Bucket {
    /// Minimum value (inclusive).
    low: int,
    /// Maximum value (exclusive).
    high: int,
    /// Number of samples.
    count: int,
}

/// Chrome histogram.
class Histogram {
    /// Name.
    name: string,
    /// Sum of sample values.
    sum: int,
    /// Total number of samples.
    count: int,
    /// Buckets.
    buckets: Bucket[],
}

/// Set permission settings for given embedding and embedded origins.
class SetPermissionParams {
    /// Descriptor of permission to override.
    permission: PermissionDescriptor,
    /// Setting of the permission.
    setting: PermissionSetting,
    /// Embedding origin the permission applies to, all origins if not specified.
    origin: string?,
    /// Embedded origin the permission applies to. It is ignored unless the embedding origin is
    /// present and valid. If the embedding origin is provided but the embedded origin isn't, the
    /// embedding origin is used as the embedded origin.
    embedded_origin: string? @json.rename("embeddedOrigin"),
    /// Context to override. When omitted, default browser context is used.
    browser_context_id: BrowserContextId? @json.rename("browserContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.setPermission"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.setPermission"
        }
    }

    implements cdp_types.Command {
        type Response = SetPermissionReturns;
    }
}

/// Set permission settings for given embedding and embedded origins.
class SetPermissionReturns {}

/// Reset all permission management for all origins.
class ResetPermissionsParams {
    /// BrowserContext to reset permissions. When omitted, default browser context is used.
    browser_context_id: BrowserContextId? @json.rename("browserContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.resetPermissions"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.resetPermissions"
        }
    }

    implements cdp_types.Command {
        type Response = ResetPermissionsReturns;
    }
}

/// Reset all permission management for all origins.
class ResetPermissionsReturns {}

/// Whether to allow all or deny all download requests, or use default Chrome behavior if
/// available (otherwise deny). |allowAndName| allows download and names files according to
/// their download guids.
type SetDownloadBehaviorBehavior = "deny" | "allow" | "allowAndName" | "default";

/// Set the behavior when downloading a file.
class SetDownloadBehaviorParams {
    /// Whether to allow all or deny all download requests, or use default Chrome behavior if
    /// available (otherwise deny). |allowAndName| allows download and names files according to
    /// their download guids.
    behavior: SetDownloadBehaviorBehavior,
    /// BrowserContext to set download behavior. When omitted, default browser context is used.
    browser_context_id: BrowserContextId? @json.rename("browserContextId"),
    /// The default path to save downloaded files to. This is required if behavior is set to 'allow'
    /// or 'allowAndName'.
    download_path: string? @json.rename("downloadPath"),
    /// Whether to emit download events (defaults to false).
    events_enabled: bool? @json.rename("eventsEnabled"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.setDownloadBehavior"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.setDownloadBehavior"
        }
    }

    implements cdp_types.Command {
        type Response = SetDownloadBehaviorReturns;
    }
}

/// Set the behavior when downloading a file.
class SetDownloadBehaviorReturns {}

/// Cancel a download if in progress
class CancelDownloadParams {
    /// Global unique identifier of the download.
    guid: string,
    /// BrowserContext to perform the action in. When omitted, default browser context is used.
    browser_context_id: BrowserContextId? @json.rename("browserContextId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.cancelDownload"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.cancelDownload"
        }
    }

    implements cdp_types.Command {
        type Response = CancelDownloadReturns;
    }
}

/// Cancel a download if in progress
class CancelDownloadReturns {}

/// Close browser gracefully.
class CloseParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.close"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.close"
        }
    }

    implements cdp_types.Command {
        type Response = CloseReturns;
    }
}

/// Close browser gracefully.
class CloseReturns {}

/// Crashes browser on the main thread.
class CrashParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.crash"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.crash"
        }
    }

    implements cdp_types.Command {
        type Response = CrashReturns;
    }
}

/// Crashes browser on the main thread.
class CrashReturns {}

/// Crashes GPU process.
class CrashGpuProcessParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.crashGpuProcess"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.crashGpuProcess"
        }
    }

    implements cdp_types.Command {
        type Response = CrashGpuProcessReturns;
    }
}

/// Crashes GPU process.
class CrashGpuProcessReturns {}

/// Returns version information.
class GetVersionParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getVersion"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getVersion"
        }
    }

    implements cdp_types.Command {
        type Response = GetVersionReturns;
    }
}

/// Returns version information.
class GetVersionReturns {
    /// Protocol version.
    protocol_version: string @json.rename("protocolVersion"),
    /// Product name.
    product: string,
    /// Product revision.
    revision: string,
    /// User-Agent.
    user_agent: string @json.rename("userAgent"),
    /// V8 version.
    js_version: string @json.rename("jsVersion"),
}

/// Returns the command line switches for the browser process if, and only if
/// --enable-automation is on the commandline.
class GetBrowserCommandLineParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getBrowserCommandLine"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getBrowserCommandLine"
        }
    }

    implements cdp_types.Command {
        type Response = GetBrowserCommandLineReturns;
    }
}

/// Returns the command line switches for the browser process if, and only if
/// --enable-automation is on the commandline.
class GetBrowserCommandLineReturns {
    /// Commandline parameters
    arguments: string[],
}

/// Adds or updates a mock camera in the shared video capture device list for
/// test automation. The mock camera is not scoped to a particular page or
/// frame and is removed when the DevTools session that created it disconnects.
class AddMockCameraParams {
    /// Required non-empty identifier for the mock camera within the current
    /// DevTools session. Different sessions can use the same identifier
    /// without replacing each other's cameras. This is not the
    /// MediaDeviceInfo.deviceId exposed to the page.
    device_id: string @json.rename("deviceId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.addMockCamera"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.addMockCamera"
        }
    }

    implements cdp_types.Command {
        type Response = AddMockCameraReturns;
    }
}

/// Adds or updates a mock camera in the shared video capture device list for
/// test automation. The mock camera is not scoped to a particular page or
/// frame and is removed when the DevTools session that created it disconnects.
class AddMockCameraReturns {}

/// Get Chrome histograms.
class GetHistogramsParams {
    /// Requested substring in name. Only histograms which have query as a
    /// substring in their name are extracted. An empty or absent query returns
    /// all histograms.
    query: string?,
    /// If true, retrieve delta since last delta call.
    delta: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getHistograms"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getHistograms"
        }
    }

    implements cdp_types.Command {
        type Response = GetHistogramsReturns;
    }
}

/// Get Chrome histograms.
class GetHistogramsReturns {
    /// Histograms.
    histograms: Histogram[],
}

/// Get a Chrome histogram by name.
class GetHistogramParams {
    /// Requested histogram name.
    name: string,
    /// If true, retrieve delta since last delta call.
    delta: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getHistogram"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getHistogram"
        }
    }

    implements cdp_types.Command {
        type Response = GetHistogramReturns;
    }
}

/// Get a Chrome histogram by name.
class GetHistogramReturns {
    /// Histogram.
    histogram: Histogram,
}

/// Get position and size of the browser window.
class GetWindowBoundsParams {
    /// Browser window id.
    window_id: WindowId @json.rename("windowId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getWindowBounds"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getWindowBounds"
        }
    }

    implements cdp_types.Command {
        type Response = GetWindowBoundsReturns;
    }
}

/// Get position and size of the browser window.
class GetWindowBoundsReturns {
    /// Bounds information of the window. When window state is 'minimized', the restored window
    /// position and size are returned.
    bounds: Bounds,
}

/// Get the browser window that contains the devtools target.
class GetWindowForTargetParams {
    /// Devtools agent host id. If called as a part of the session, associated targetId is used.
    target_id: root.browser_protocol.target.TargetId? @json.rename("targetId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getWindowForTarget"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getWindowForTarget"
        }
    }

    implements cdp_types.Command {
        type Response = GetWindowForTargetReturns;
    }
}

/// Get the browser window that contains the devtools target.
class GetWindowForTargetReturns {
    /// Browser window id.
    window_id: WindowId @json.rename("windowId"),
    /// Bounds information of the window. When window state is 'minimized', the restored window
    /// position and size are returned.
    bounds: Bounds,
}

/// Set position and/or size of the browser window.
class SetWindowBoundsParams {
    /// Browser window id.
    window_id: WindowId @json.rename("windowId"),
    /// New window bounds. The 'minimized', 'maximized' and 'fullscreen' states cannot be combined
    /// with 'left', 'top', 'width' or 'height'. Leaves unspecified fields unchanged.
    bounds: Bounds,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.setWindowBounds"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.setWindowBounds"
        }
    }

    implements cdp_types.Command {
        type Response = SetWindowBoundsReturns;
    }
}

/// Set position and/or size of the browser window.
class SetWindowBoundsReturns {}

/// Set size of the browser contents resizing browser window as necessary.
class SetContentsSizeParams {
    /// Browser window id.
    window_id: WindowId @json.rename("windowId"),
    /// The window contents width in DIP. Assumes current width if omitted.
    /// Must be specified if 'height' is omitted.
    width: int?,
    /// The window contents height in DIP. Assumes current height if omitted.
    /// Must be specified if 'width' is omitted.
    height: int?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.setContentsSize"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.setContentsSize"
        }
    }

    implements cdp_types.Command {
        type Response = SetContentsSizeReturns;
    }
}

/// Set size of the browser contents resizing browser window as necessary.
class SetContentsSizeReturns {}

/// Set dock tile details, platform-specific.
class SetDockTileParams {
    badge_label: string? @json.rename("badgeLabel"),
    /// Png encoded image.
    image_: cdp_types.Binary? @json.rename("image"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.setDockTile"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.setDockTile"
        }
    }

    implements cdp_types.Command {
        type Response = SetDockTileReturns;
    }
}

/// Set dock tile details, platform-specific.
class SetDockTileReturns {}

/// Invoke custom browser commands used by telemetry.
class ExecuteBrowserCommandParams {
    command_id: BrowserCommandId @json.rename("commandId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.executeBrowserCommand"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.executeBrowserCommand"
        }
    }

    implements cdp_types.Command {
        type Response = ExecuteBrowserCommandReturns;
    }
}

/// Invoke custom browser commands used by telemetry.
class ExecuteBrowserCommandReturns {}

/// Allows a site to use privacy sandbox features that require enrollment
/// without the site actually being enrolled. Only supported on page targets.
class AddPrivacySandboxEnrollmentOverrideParams {
    url: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.addPrivacySandboxEnrollmentOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.addPrivacySandboxEnrollmentOverride"
        }
    }

    implements cdp_types.Command {
        type Response = AddPrivacySandboxEnrollmentOverrideReturns;
    }
}

/// Allows a site to use privacy sandbox features that require enrollment
/// without the site actually being enrolled. Only supported on page targets.
class AddPrivacySandboxEnrollmentOverrideReturns {}

/// Gets the current globally-applied privacy control status
/// See https://www.w3.org/TR/gpc/#get-global-privacy-control
class GetGlobalPrivacyControlParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.getGlobalPrivacyControl"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.getGlobalPrivacyControl"
        }
    }

    implements cdp_types.Command {
        type Response = GetGlobalPrivacyControlReturns;
    }
}

/// Gets the current globally-applied privacy control status
/// See https://www.w3.org/TR/gpc/#get-global-privacy-control
class GetGlobalPrivacyControlReturns {
    gpc: bool,
}

/// Sets and then gets the current globally-applied privacy control status
/// See https://www.w3.org/TR/gpc/#set-global-privacy-control
class SetGlobalPrivacyControlParams {
    gpc: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.setGlobalPrivacyControl"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.setGlobalPrivacyControl"
        }
    }

    implements cdp_types.Command {
        type Response = SetGlobalPrivacyControlReturns;
    }
}

/// Sets and then gets the current globally-applied privacy control status
/// See https://www.w3.org/TR/gpc/#set-global-privacy-control
class SetGlobalPrivacyControlReturns {
    gpc: bool,
}

/// Fired when page is about to start a download.
class EventDownloadWillBegin {
    /// Id of the frame that caused the download to begin.
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),
    /// Global unique identifier of the download.
    guid: string,
    /// URL of the resource being downloaded.
    url: string,
    /// Suggested file name of the resource (the actual name of the file saved on disk may differ).
    suggested_filename: string @json.rename("suggestedFilename"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.downloadWillBegin"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.downloadWillBegin"
        }
    }
}

/// Download status.
type DownloadProgressState = "inProgress" | "completed" | "canceled";

/// Fired when download makes progress. Last call has |done| == true.
class EventDownloadProgress {
    /// Global unique identifier of the download.
    guid: string,
    /// Total expected bytes to download.
    total_bytes: float @json.rename("totalBytes"),
    /// Total bytes received.
    received_bytes: float @json.rename("receivedBytes"),
    /// Download status.
    state: DownloadProgressState,
    /// If download is "completed", provides the path of the downloaded file.
    /// Depending on the platform, it is not guaranteed to be set, nor the file
    /// is guaranteed to exist.
    file_path: string? @json.rename("filePath"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Browser.downloadProgress"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Browser.downloadProgress"
        }
    }
}
