// Generated from Chrome DevTools Protocol domain `Emulation`. Do not edit.

class SafeAreaInsets {
    /// Overrides safe-area-inset-top.
    top: int?,
    /// Overrides safe-area-max-inset-top.
    top_max: int? @json.rename("topMax"),
    /// Overrides safe-area-inset-left.
    left: int?,
    /// Overrides safe-area-max-inset-left.
    left_max: int? @json.rename("leftMax"),
    /// Overrides safe-area-inset-bottom.
    bottom: int?,
    /// Overrides safe-area-max-inset-bottom.
    bottom_max: int? @json.rename("bottomMax"),
    /// Overrides safe-area-inset-right.
    right: int?,
    /// Overrides safe-area-max-inset-right.
    right_max: int? @json.rename("rightMax"),

    @@json.omit_nulls
}

/// Orientation type.
type ScreenOrientationType = "portraitPrimary"
    | "portraitSecondary"
    | "landscapePrimary"
    | "landscapeSecondary";

/// Screen orientation.
class ScreenOrientation {
    /// Orientation type.
    type_: ScreenOrientationType @json.rename("type"),
    /// Orientation angle.
    angle: int,
}

/// Orientation of a display feature in relation to screen
type DisplayFeatureOrientation = "vertical" | "horizontal";

class DisplayFeature {
    /// Orientation of a display feature in relation to screen
    orientation: DisplayFeatureOrientation,
    /// The offset from the screen origin in either the x (for vertical
    /// orientation) or y (for horizontal orientation) direction.
    offset: int,
    /// A display feature may mask content such that it is not physically
    /// displayed - this length along with the offset describes this area.
    /// A display feature that only splits content will have a 0 mask_length.
    mask_length: int @json.rename("maskLength"),
}

/// Current posture of the device
type DevicePostureType = "continuous" | "folded";

class DevicePosture {
    /// Current posture of the device
    type_: DevicePostureType @json.rename("type"),
}

class MediaFeature {
    name: string,
    value: string,
}

/// advance: If the scheduler runs out of immediate work, the virtual time base may fast forward to
/// allow the next delayed task (if any) to run; pause: The virtual time base may not advance;
/// pauseIfNetworkFetchesPending: The virtual time base may not advance if there are any pending
/// resource fetches.
type VirtualTimePolicy = "advance" | "pause" | "pauseIfNetworkFetchesPending";

/// Used to specify User Agent Client Hints to emulate. See https://wicg.github.io/ua-client-hints
class UserAgentBrandVersion {
    brand: string,
    version: string,
}

/// Used to specify User Agent Client Hints to emulate. See https://wicg.github.io/ua-client-hints
/// Missing optional values will be filled in by the target with what it would normally use.
class UserAgentMetadata {
    /// Brands appearing in Sec-CH-UA.
    brands: UserAgentBrandVersion[]?,
    /// Brands appearing in Sec-CH-UA-Full-Version-List.
    full_version_list: UserAgentBrandVersion[]? @json.rename("fullVersionList"),
    platform: string,
    platform_version: string @json.rename("platformVersion"),
    architecture: string,
    model: string,
    mobile: bool,
    bitness: string?,
    wow64: bool?,
    /// Used to specify User Agent form-factor values.
    /// See https://wicg.github.io/ua-client-hints/#sec-ch-ua-form-factors
    form_factors: string[]? @json.rename("formFactors"),

    @@json.omit_nulls
}

/// Used to specify sensor types to emulate.
/// See https://w3c.github.io/sensors/#automation for more information.
type SensorType = "absolute-orientation"
    | "accelerometer"
    | "ambient-light"
    | "gravity"
    | "gyroscope"
    | "linear-acceleration"
    | "magnetometer"
    | "relative-orientation";

class SensorMetadata {
    available: bool?,
    minimum_frequency: float? @json.rename("minimumFrequency"),
    maximum_frequency: float? @json.rename("maximumFrequency"),

    @@json.omit_nulls
}

class SensorReadingSingle {
    value: float,
}

class SensorReadingXyz {
    x: float,
    y: float,
    z: float,
}

class SensorReadingQuaternion {
    x: float,
    y: float,
    z: float,
    w: float,
}

class SensorReading {
    single: SensorReadingSingle?,
    xyz: SensorReadingXyz?,
    quaternion: SensorReadingQuaternion?,

    @@json.omit_nulls
}

type PressureSource = "cpu";

type PressureState = "nominal" | "fair" | "serious" | "critical";

class PressureMetadata {
    available: bool?,

    @@json.omit_nulls
}

class WorkAreaInsets {
    /// Work area top inset in pixels. Default is 0;
    top: int?,
    /// Work area left inset in pixels. Default is 0;
    left: int?,
    /// Work area bottom inset in pixels. Default is 0;
    bottom: int?,
    /// Work area right inset in pixels. Default is 0;
    right: int?,

    @@json.omit_nulls
}

type ScreenId = string;

/// Screen information similar to the one returned by window.getScreenDetails() method,
/// see https://w3c.github.io/window-management/#screendetailed.
class ScreenInfo {
    /// Offset of the left edge of the screen.
    left: int,
    /// Offset of the top edge of the screen.
    top: int,
    /// Width of the screen.
    width: int,
    /// Height of the screen.
    height: int,
    /// Offset of the left edge of the available screen area.
    avail_left: int @json.rename("availLeft"),
    /// Offset of the top edge of the available screen area.
    avail_top: int @json.rename("availTop"),
    /// Width of the available screen area.
    avail_width: int @json.rename("availWidth"),
    /// Height of the available screen area.
    avail_height: int @json.rename("availHeight"),
    /// Specifies the screen's device pixel ratio.
    device_pixel_ratio: float @json.rename("devicePixelRatio"),
    /// Specifies the screen's orientation.
    orientation: ScreenOrientation,
    /// Specifies the screen's color depth in bits.
    color_depth: int @json.rename("colorDepth"),
    /// Indicates whether the device has multiple screens.
    is_extended: bool @json.rename("isExtended"),
    /// Indicates whether the screen is internal to the device or external, attached to the device.
    is_internal: bool @json.rename("isInternal"),
    /// Indicates whether the screen is set as the the operating system primary screen.
    is_primary: bool @json.rename("isPrimary"),
    /// Specifies the descriptive label for the screen.
    label: string,
    /// Specifies the unique identifier of the screen.
    id: ScreenId,
}

/// Enum of image types that can be disabled.
type DisabledImageType = "avif" | "jxl" | "webp";

/// Clears the overridden device metrics.
class ClearDeviceMetricsOverrideParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.clearDeviceMetricsOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.clearDeviceMetricsOverride"
        }
    }

    implements cdp_types.Command {
        type Response = ClearDeviceMetricsOverrideReturns;
    }
}

/// Clears the overridden device metrics.
class ClearDeviceMetricsOverrideReturns {}

/// Clears the overridden Geolocation Position and Error.
class ClearGeolocationOverrideParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.clearGeolocationOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.clearGeolocationOverride"
        }
    }

    implements cdp_types.Command {
        type Response = ClearGeolocationOverrideReturns;
    }
}

/// Clears the overridden Geolocation Position and Error.
class ClearGeolocationOverrideReturns {}

/// Requests that page scale factor is reset to initial values.
class ResetPageScaleFactorParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.resetPageScaleFactor"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.resetPageScaleFactor"
        }
    }

    implements cdp_types.Command {
        type Response = ResetPageScaleFactorReturns;
    }
}

/// Requests that page scale factor is reset to initial values.
class ResetPageScaleFactorReturns {}

/// Enables or disables simulating a focused and active page.
class SetFocusEmulationEnabledParams {
    /// Whether to enable to disable focus emulation.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setFocusEmulationEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setFocusEmulationEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetFocusEmulationEnabledReturns;
    }
}

/// Enables or disables simulating a focused and active page.
class SetFocusEmulationEnabledReturns {}

/// Automatically render all web contents using a dark theme.
class SetAutoDarkModeOverrideParams {
    /// Whether to enable or disable automatic dark mode.
    /// If not specified, any existing override will be cleared.
    enabled: bool?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setAutoDarkModeOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setAutoDarkModeOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetAutoDarkModeOverrideReturns;
    }
}

/// Automatically render all web contents using a dark theme.
class SetAutoDarkModeOverrideReturns {}

/// Enables CPU throttling to emulate slow CPUs.
class SetCpuThrottlingRateParams {
    /// Throttling rate as a slowdown factor (1 is no throttle, 2 is 2x slowdown, etc).
    rate: float,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setCPUThrottlingRate"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setCPUThrottlingRate"
        }
    }

    implements cdp_types.Command {
        type Response = SetCpuThrottlingRateReturns;
    }
}

/// Enables CPU throttling to emulate slow CPUs.
class SetCpuThrottlingRateReturns {}

/// Sets or clears an override of the default background color of the frame. This override is used
/// if the content does not specify one.
class SetDefaultBackgroundColorOverrideParams {
    /// RGBA of the default background color. If not specified, any existing override will be
    /// cleared.
    color: root.browser_protocol.dom.Rgba?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDefaultBackgroundColorOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDefaultBackgroundColorOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetDefaultBackgroundColorOverrideReturns;
    }
}

/// Sets or clears an override of the default background color of the frame. This override is used
/// if the content does not specify one.
class SetDefaultBackgroundColorOverrideReturns {}

/// Overrides the values for env(safe-area-inset-*) and env(safe-area-max-inset-*). Unset values will cause the
/// respective variables to be undefined, even if previously overridden.
class SetSafeAreaInsetsOverrideParams {
    insets: SafeAreaInsets,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setSafeAreaInsetsOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setSafeAreaInsetsOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetSafeAreaInsetsOverrideReturns;
    }
}

/// Overrides the values for env(safe-area-inset-*) and env(safe-area-max-inset-*). Unset values will cause the
/// respective variables to be undefined, even if previously overridden.
class SetSafeAreaInsetsOverrideReturns {}

/// Overrides virtual keyboard geometry in CSS pixels, relative to the top-level viewport. The
/// provided rect is used for navigator.virtualKeyboard.boundingRect, geometrychange events, and
/// env(keyboard-inset-*) values on the inspected frame. The override applies independently of
/// navigator.virtualKeyboard.overlaysContent so clients can preview overlay geometry without
/// mutating page state. Values are rounded to the nearest CSS pixel. Omitting the rect clears the
/// override.
class SetVirtualKeyboardGeometryOverrideParams {
    keyboard_rect: root.browser_protocol.dom.Rect? @json.rename("keyboardRect"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setVirtualKeyboardGeometryOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setVirtualKeyboardGeometryOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetVirtualKeyboardGeometryOverrideReturns;
    }
}

/// Overrides virtual keyboard geometry in CSS pixels, relative to the top-level viewport. The
/// provided rect is used for navigator.virtualKeyboard.boundingRect, geometrychange events, and
/// env(keyboard-inset-*) values on the inspected frame. The override applies independently of
/// navigator.virtualKeyboard.overlaysContent so clients can preview overlay geometry without
/// mutating page state. Values are rounded to the nearest CSS pixel. Omitting the rect clears the
/// override.
class SetVirtualKeyboardGeometryOverrideReturns {}

/// Scrollbar type. Default: `default`.
type SetDeviceMetricsOverrideScrollbarType = "overlay" | "default";

/// Viewport meta tag behavior. Default: `default`. Note: if `mobile` is `true`,
/// the viewport meta tag is always enabled.
type SetDeviceMetricsOverrideViewportMeta = "enable" | "default";

/// Text layout mode. Default: `default`. Note: if `mobile` is `true`,
/// mobile text layout mode (text autosizing) is always enabled.
type SetDeviceMetricsOverrideTextLayoutMode = "mobile" | "default";

/// Overrides the values of device screen dimensions (window.screen.width, window.screen.height,
/// window.innerWidth, window.innerHeight, and "device-width"/"device-height"-related CSS media
/// query results).
class SetDeviceMetricsOverrideParams {
    /// Overriding width value in pixels (minimum 0, maximum 10000000). 0 disables the override.
    width: int,
    /// Overriding height value in pixels (minimum 0, maximum 10000000). 0 disables the override.
    height: int,
    /// Overriding device scale factor value. 0 disables the override.
    device_scale_factor: float @json.rename("deviceScaleFactor"),
    /// Whether to emulate mobile device. This includes viewport meta tag, overlay scrollbars, text
    /// autosizing and more.
    mobile: bool,
    /// Scale to apply to resulting view image.
    scale: float?,
    /// Overriding screen width value in pixels (minimum 0, maximum 10000000).
    screen_width: int? @json.rename("screenWidth"),
    /// Overriding screen height value in pixels (minimum 0, maximum 10000000).
    screen_height: int? @json.rename("screenHeight"),
    /// Overriding view X position on screen in pixels (minimum 0, maximum 10000000).
    position_x: int? @json.rename("positionX"),
    /// Overriding view Y position on screen in pixels (minimum 0, maximum 10000000).
    position_y: int? @json.rename("positionY"),
    /// Do not set visible view size, rely upon explicit setVisibleSize call.
    dont_set_visible_size: bool? @json.rename("dontSetVisibleSize"),
    /// Screen orientation override.
    screen_orientation: ScreenOrientation? @json.rename("screenOrientation"),
    /// If set, the visible area of the page will be overridden to this viewport. This viewport
    /// change is not observed by the page, e.g. viewport-relative elements do not change positions.
    viewport: root.browser_protocol.page.Viewport?,
    /// Scrollbar type. Default: `default`.
    scrollbar_type: SetDeviceMetricsOverrideScrollbarType? @json.rename("scrollbarType"),
    /// If set to true, enables screen orientation lock emulation, which
    /// intercepts screen.orientation.lock() calls from the page and reports
    /// orientation changes via screenOrientationLockChanged events. This is
    /// useful for emulating mobile device orientation lock behavior in
    /// responsive design mode.
    screen_orientation_lock_emulation: bool? @json.rename("screenOrientationLockEmulation"),
    /// Viewport meta tag behavior. Default: `default`. Note: if `mobile` is `true`,
    /// the viewport meta tag is always enabled.
    viewport_meta: SetDeviceMetricsOverrideViewportMeta? @json.rename("viewportMeta"),
    /// Text layout mode. Default: `default`. Note: if `mobile` is `true`,
    /// mobile text layout mode (text autosizing) is always enabled.
    text_layout_mode: SetDeviceMetricsOverrideTextLayoutMode? @json.rename("textLayoutMode"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDeviceMetricsOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDeviceMetricsOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetDeviceMetricsOverrideReturns;
    }
}

/// Overrides the values of device screen dimensions (window.screen.width, window.screen.height,
/// window.innerWidth, window.innerHeight, and "device-width"/"device-height"-related CSS media
/// query results).
class SetDeviceMetricsOverrideReturns {}

/// Start reporting the given posture value to the Device Posture API.
/// This override can also be set in setDeviceMetricsOverride().
class SetDevicePostureOverrideParams {
    posture: DevicePosture,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDevicePostureOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDevicePostureOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetDevicePostureOverrideReturns;
    }
}

/// Start reporting the given posture value to the Device Posture API.
/// This override can also be set in setDeviceMetricsOverride().
class SetDevicePostureOverrideReturns {}

/// Clears a device posture override set with either setDeviceMetricsOverride()
/// or setDevicePostureOverride() and starts using posture information from the
/// platform again.
/// Does nothing if no override is set.
class ClearDevicePostureOverrideParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.clearDevicePostureOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.clearDevicePostureOverride"
        }
    }

    implements cdp_types.Command {
        type Response = ClearDevicePostureOverrideReturns;
    }
}

/// Clears a device posture override set with either setDeviceMetricsOverride()
/// or setDevicePostureOverride() and starts using posture information from the
/// platform again.
/// Does nothing if no override is set.
class ClearDevicePostureOverrideReturns {}

/// Start using the given display features to pupulate the Viewport Segments API.
/// This override can also be set in setDeviceMetricsOverride().
class SetDisplayFeaturesOverrideParams {
    features: DisplayFeature[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDisplayFeaturesOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDisplayFeaturesOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetDisplayFeaturesOverrideReturns;
    }
}

/// Start using the given display features to pupulate the Viewport Segments API.
/// This override can also be set in setDeviceMetricsOverride().
class SetDisplayFeaturesOverrideReturns {}

/// Clears the display features override set with either setDeviceMetricsOverride()
/// or setDisplayFeaturesOverride() and starts using display features from the
/// platform again.
/// Does nothing if no override is set.
class ClearDisplayFeaturesOverrideParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.clearDisplayFeaturesOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.clearDisplayFeaturesOverride"
        }
    }

    implements cdp_types.Command {
        type Response = ClearDisplayFeaturesOverrideReturns;
    }
}

/// Clears the display features override set with either setDeviceMetricsOverride()
/// or setDisplayFeaturesOverride() and starts using display features from the
/// platform again.
/// Does nothing if no override is set.
class ClearDisplayFeaturesOverrideReturns {}

class SetScrollbarsHiddenParams {
    /// Whether scrollbars should be always hidden.
    hidden: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setScrollbarsHidden"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setScrollbarsHidden"
        }
    }

    implements cdp_types.Command {
        type Response = SetScrollbarsHiddenReturns;
    }
}

class SetScrollbarsHiddenReturns {}

class SetDocumentCookieDisabledParams {
    /// Whether document.coookie API should be disabled.
    disabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDocumentCookieDisabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDocumentCookieDisabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetDocumentCookieDisabledReturns;
    }
}

class SetDocumentCookieDisabledReturns {}

/// Touch/gesture events configuration. Default: current platform.
type SetEmitTouchEventsForMouseConfiguration = "mobile" | "desktop";

class SetEmitTouchEventsForMouseParams {
    /// Whether touch emulation based on mouse input should be enabled.
    enabled: bool,
    /// Touch/gesture events configuration. Default: current platform.
    configuration: SetEmitTouchEventsForMouseConfiguration?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setEmitTouchEventsForMouse"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setEmitTouchEventsForMouse"
        }
    }

    implements cdp_types.Command {
        type Response = SetEmitTouchEventsForMouseReturns;
    }
}

class SetEmitTouchEventsForMouseReturns {}

/// Emulates the given media type or media feature for CSS media queries.
class SetEmulatedMediaParams {
    /// Media type to emulate. Empty string disables the override.
    media: string?,
    /// Media features to emulate.
    features: MediaFeature[]?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setEmulatedMedia"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setEmulatedMedia"
        }
    }

    implements cdp_types.Command {
        type Response = SetEmulatedMediaReturns;
    }
}

/// Emulates the given media type or media feature for CSS media queries.
class SetEmulatedMediaReturns {}

/// Vision deficiency to emulate. Order: best-effort emulations come first, followed by any
/// physiologically accurate emulations for medically recognized color vision deficiencies.
type SetEmulatedVisionDeficiencyType = "none"
    | "blurredVision"
    | "reducedContrast"
    | "achromatopsia"
    | "deuteranopia"
    | "protanopia"
    | "tritanopia";

/// Emulates the given vision deficiency.
class SetEmulatedVisionDeficiencyParams {
    /// Vision deficiency to emulate. Order: best-effort emulations come first, followed by any
    /// physiologically accurate emulations for medically recognized color vision deficiencies.
    type_: SetEmulatedVisionDeficiencyType @json.rename("type"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setEmulatedVisionDeficiency"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setEmulatedVisionDeficiency"
        }
    }

    implements cdp_types.Command {
        type Response = SetEmulatedVisionDeficiencyReturns;
    }
}

/// Emulates the given vision deficiency.
class SetEmulatedVisionDeficiencyReturns {}

/// Emulates the given OS text scale.
class SetEmulatedOsTextScaleParams {
    scale: float?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setEmulatedOSTextScale"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setEmulatedOSTextScale"
        }
    }

    implements cdp_types.Command {
        type Response = SetEmulatedOsTextScaleReturns;
    }
}

/// Emulates the given OS text scale.
class SetEmulatedOsTextScaleReturns {}

/// Overrides the Geolocation Position or Error. Omitting latitude, longitude or
/// accuracy emulates position unavailable.
class SetGeolocationOverrideParams {
    /// Mock latitude
    latitude: float?,
    /// Mock longitude
    longitude: float?,
    /// Mock accuracy
    accuracy: float?,
    /// Mock altitude
    altitude: float?,
    /// Mock altitudeAccuracy
    altitude_accuracy: float? @json.rename("altitudeAccuracy"),
    /// Mock heading
    heading: float?,
    /// Mock speed
    speed: float?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setGeolocationOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setGeolocationOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetGeolocationOverrideReturns;
    }
}

/// Overrides the Geolocation Position or Error. Omitting latitude, longitude or
/// accuracy emulates position unavailable.
class SetGeolocationOverrideReturns {}

class GetOverriddenSensorInformationParams {
    type_: SensorType @json.rename("type"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.getOverriddenSensorInformation"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.getOverriddenSensorInformation"
        }
    }

    implements cdp_types.Command {
        type Response = GetOverriddenSensorInformationReturns;
    }
}

class GetOverriddenSensorInformationReturns {
    requested_sampling_frequency: float @json.rename("requestedSamplingFrequency"),
}

/// Overrides a platform sensor of a given type. If |enabled| is true, calls to
/// Sensor.start() will use a virtual sensor as backend rather than fetching
/// data from a real hardware sensor. Otherwise, existing virtual
/// sensor-backend Sensor objects will fire an error event and new calls to
/// Sensor.start() will attempt to use a real sensor instead.
class SetSensorOverrideEnabledParams {
    enabled: bool,
    type_: SensorType @json.rename("type"),
    metadata: SensorMetadata?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setSensorOverrideEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setSensorOverrideEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetSensorOverrideEnabledReturns;
    }
}

/// Overrides a platform sensor of a given type. If |enabled| is true, calls to
/// Sensor.start() will use a virtual sensor as backend rather than fetching
/// data from a real hardware sensor. Otherwise, existing virtual
/// sensor-backend Sensor objects will fire an error event and new calls to
/// Sensor.start() will attempt to use a real sensor instead.
class SetSensorOverrideEnabledReturns {}

/// Updates the sensor readings reported by a sensor type previously overridden
/// by setSensorOverrideEnabled.
class SetSensorOverrideReadingsParams {
    type_: SensorType @json.rename("type"),
    reading: SensorReading,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setSensorOverrideReadings"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setSensorOverrideReadings"
        }
    }

    implements cdp_types.Command {
        type Response = SetSensorOverrideReadingsReturns;
    }
}

/// Updates the sensor readings reported by a sensor type previously overridden
/// by setSensorOverrideEnabled.
class SetSensorOverrideReadingsReturns {}

/// Overrides a pressure source of a given type, as used by the Compute
/// Pressure API, so that updates to PressureObserver.observe() are provided
/// via setPressureStateOverride instead of being retrieved from
/// platform-provided telemetry data.
class SetPressureSourceOverrideEnabledParams {
    enabled: bool,
    source: PressureSource,
    metadata: PressureMetadata?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setPressureSourceOverrideEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setPressureSourceOverrideEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetPressureSourceOverrideEnabledReturns;
    }
}

/// Overrides a pressure source of a given type, as used by the Compute
/// Pressure API, so that updates to PressureObserver.observe() are provided
/// via setPressureStateOverride instead of being retrieved from
/// platform-provided telemetry data.
class SetPressureSourceOverrideEnabledReturns {}

/// Provides a given pressure state that will be processed and eventually be
/// delivered to PressureObserver users. |source| must have been previously
/// overridden by setPressureSourceOverrideEnabled.
class SetPressureStateOverrideParams {
    source: PressureSource,
    state: PressureState,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setPressureStateOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setPressureStateOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetPressureStateOverrideReturns;
    }
}

/// Provides a given pressure state that will be processed and eventually be
/// delivered to PressureObserver users. |source| must have been previously
/// overridden by setPressureSourceOverrideEnabled.
class SetPressureStateOverrideReturns {}

/// Overrides the Idle state.
class SetIdleOverrideParams {
    /// Mock isUserActive
    is_user_active: bool @json.rename("isUserActive"),
    /// Mock isScreenUnlocked
    is_screen_unlocked: bool @json.rename("isScreenUnlocked"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setIdleOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setIdleOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetIdleOverrideReturns;
    }
}

/// Overrides the Idle state.
class SetIdleOverrideReturns {}

/// Clears Idle state overrides.
class ClearIdleOverrideParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.clearIdleOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.clearIdleOverride"
        }
    }

    implements cdp_types.Command {
        type Response = ClearIdleOverrideReturns;
    }
}

/// Clears Idle state overrides.
class ClearIdleOverrideReturns {}

/// Sets a specified page scale factor.
class SetPageScaleFactorParams {
    /// Page scale factor.
    page_scale_factor: float @json.rename("pageScaleFactor"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setPageScaleFactor"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setPageScaleFactor"
        }
    }

    implements cdp_types.Command {
        type Response = SetPageScaleFactorReturns;
    }
}

/// Sets a specified page scale factor.
class SetPageScaleFactorReturns {}

/// Switches script execution in the page.
class SetScriptExecutionDisabledParams {
    /// Whether script execution should be disabled in the page.
    value: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setScriptExecutionDisabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setScriptExecutionDisabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetScriptExecutionDisabledReturns;
    }
}

/// Switches script execution in the page.
class SetScriptExecutionDisabledReturns {}

/// Enables touch on platforms which do not support them.
class SetTouchEmulationEnabledParams {
    /// Whether the touch event emulation should be enabled.
    enabled: bool,
    /// Maximum touch points supported. Defaults to one.
    max_touch_points: int? @json.rename("maxTouchPoints"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setTouchEmulationEnabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setTouchEmulationEnabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetTouchEmulationEnabledReturns;
    }
}

/// Enables touch on platforms which do not support them.
class SetTouchEmulationEnabledReturns {}

/// Turns on virtual time for all frames (replacing real-time with a synthetic time source) and sets
/// the current virtual time policy.  Note this supersedes any previous time budget.
class SetVirtualTimePolicyParams {
    policy: VirtualTimePolicy,
    /// If set, after this many virtual milliseconds have elapsed virtual time will be paused and a
    /// virtualTimeBudgetExpired event is sent.
    budget: float?,
    /// If set this specifies the maximum number of tasks that can be run before virtual is forced
    /// forwards to prevent deadlock.
    max_virtual_time_task_starvation_count: int? @json.rename("maxVirtualTimeTaskStarvationCount"),
    /// If set, base::Time::Now will be overridden to initially return this value.
    initial_virtual_time: root.browser_protocol.network.TimeSinceEpoch?
        @json.rename("initialVirtualTime"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setVirtualTimePolicy"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setVirtualTimePolicy"
        }
    }

    implements cdp_types.Command {
        type Response = SetVirtualTimePolicyReturns;
    }
}

/// Turns on virtual time for all frames (replacing real-time with a synthetic time source) and sets
/// the current virtual time policy.  Note this supersedes any previous time budget.
class SetVirtualTimePolicyReturns {
    /// Absolute timestamp at which virtual time was first enabled (up time in milliseconds).
    virtual_time_ticks_base: float @json.rename("virtualTimeTicksBase"),
}

/// Overrides default host system locale with the specified one.
class SetLocaleOverrideParams {
    /// ICU style C locale (e.g. "en_US"). If not specified or empty, disables the override and
    /// restores default host system locale.
    locale: string?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setLocaleOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setLocaleOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetLocaleOverrideReturns;
    }
}

/// Overrides default host system locale with the specified one.
class SetLocaleOverrideReturns {}

/// Overrides default host system timezone with the specified one.
class SetTimezoneOverrideParams {
    /// The timezone identifier. List of supported timezones:
    /// https://source.chromium.org/chromium/chromium/deps/icu.git/+/faee8bc70570192d82d2978a71e2a615788597d1:source/data/misc/metaZones.txt
    /// If empty, disables the override and restores default host system timezone.
    timezone_id: string @json.rename("timezoneId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setTimezoneOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setTimezoneOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetTimezoneOverrideReturns;
    }
}

/// Overrides default host system timezone with the specified one.
class SetTimezoneOverrideReturns {}

class SetDisabledImageTypesParams {
    /// Image types to disable.
    image_types: DisabledImageType[] @json.rename("imageTypes"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDisabledImageTypes"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDisabledImageTypes"
        }
    }

    implements cdp_types.Command {
        type Response = SetDisabledImageTypesReturns;
    }
}

class SetDisabledImageTypesReturns {}

/// Override the value of navigator.connection.saveData
class SetDataSaverOverrideParams {
    /// Override value. Omitting the parameter disables the override.
    data_saver_enabled: bool? @json.rename("dataSaverEnabled"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setDataSaverOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setDataSaverOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetDataSaverOverrideReturns;
    }
}

/// Override the value of navigator.connection.saveData
class SetDataSaverOverrideReturns {}

class SetHardwareConcurrencyOverrideParams {
    /// Hardware concurrency to report
    hardware_concurrency: int @json.rename("hardwareConcurrency"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setHardwareConcurrencyOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setHardwareConcurrencyOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetHardwareConcurrencyOverrideReturns;
    }
}

class SetHardwareConcurrencyOverrideReturns {}

/// Override value. Omitting the parameter disables the override.
type SetCpuPerformanceOverridePerformanceTier = "unknown" | "low" | "mid" | "high" | "ultra";

/// Overrides the value of navigator.cpuPerformance
class SetCpuPerformanceOverrideParams {
    /// Override value. Omitting the parameter disables the override.
    performance_tier: SetCpuPerformanceOverridePerformanceTier? @json.rename("performanceTier"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setCPUPerformanceOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setCPUPerformanceOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetCpuPerformanceOverrideReturns;
    }
}

/// Overrides the value of navigator.cpuPerformance
class SetCpuPerformanceOverrideReturns {}

/// Allows overriding user agent with the given string.
/// `userAgentMetadata` must be set for Client Hint headers to be sent.
class SetUserAgentOverrideParams {
    /// User agent to use.
    user_agent: string @json.rename("userAgent"),
    /// Browser language to emulate.
    accept_language: string? @json.rename("acceptLanguage"),
    /// The platform navigator.platform should return.
    platform: string?,
    /// To be sent in Sec-CH-UA-* headers and returned in navigator.userAgentData
    user_agent_metadata: UserAgentMetadata? @json.rename("userAgentMetadata"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setUserAgentOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setUserAgentOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetUserAgentOverrideReturns;
    }
}

/// Allows overriding user agent with the given string.
/// `userAgentMetadata` must be set for Client Hint headers to be sent.
class SetUserAgentOverrideReturns {}

/// Allows overriding the automation flag.
class SetAutomationOverrideParams {
    /// Whether the override should be enabled.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setAutomationOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setAutomationOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetAutomationOverrideReturns;
    }
}

/// Allows overriding the automation flag.
class SetAutomationOverrideReturns {}

/// Allows overriding the difference between the small and large viewport sizes, which determine the
/// value of the `svh` and `lvh` unit, respectively. Only supported for top-level frames.
class SetSmallViewportHeightDifferenceOverrideParams {
    /// This will cause an element of size 100svh to be `difference` pixels smaller than an element
    /// of size 100lvh.
    difference: int,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setSmallViewportHeightDifferenceOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setSmallViewportHeightDifferenceOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetSmallViewportHeightDifferenceOverrideReturns;
    }
}

/// Allows overriding the difference between the small and large viewport sizes, which determine the
/// value of the `svh` and `lvh` unit, respectively. Only supported for top-level frames.
class SetSmallViewportHeightDifferenceOverrideReturns {}

/// Returns device's screen configuration. In headful mode, the physical screens configuration is returned,
/// whereas in headless mode, a virtual headless screen configuration is provided instead.
class GetScreenInfosParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.getScreenInfos"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.getScreenInfos"
        }
    }

    implements cdp_types.Command {
        type Response = GetScreenInfosReturns;
    }
}

/// Returns device's screen configuration. In headful mode, the physical screens configuration is returned,
/// whereas in headless mode, a virtual headless screen configuration is provided instead.
class GetScreenInfosReturns {
    screen_infos: ScreenInfo[] @json.rename("screenInfos"),
}

/// Add a new screen to the device. Only supported in headless mode.
class AddScreenParams {
    /// Offset of the left edge of the screen in pixels.
    left: int,
    /// Offset of the top edge of the screen in pixels.
    top: int,
    /// The width of the screen in pixels.
    width: int,
    /// The height of the screen in pixels.
    height: int,
    /// Specifies the screen's work area. Default is entire screen.
    work_area_insets: WorkAreaInsets? @json.rename("workAreaInsets"),
    /// Specifies the screen's device pixel ratio. Default is 1.
    device_pixel_ratio: float? @json.rename("devicePixelRatio"),
    /// Specifies the screen's rotation angle. Available values are 0, 90, 180 and 270. Default is 0.
    rotation: int?,
    /// Specifies the screen's color depth in bits. Default is 24.
    color_depth: int? @json.rename("colorDepth"),
    /// Specifies the descriptive label for the screen. Default is none.
    label: string?,
    /// Indicates whether the screen is internal to the device or external, attached to the device. Default is false.
    is_internal: bool? @json.rename("isInternal"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.addScreen"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.addScreen"
        }
    }

    implements cdp_types.Command {
        type Response = AddScreenReturns;
    }
}

/// Add a new screen to the device. Only supported in headless mode.
class AddScreenReturns {
    screen_info: ScreenInfo @json.rename("screenInfo"),
}

/// Updates specified screen parameters. Only supported in headless mode.
class UpdateScreenParams {
    /// Target screen identifier.
    screen_id: ScreenId @json.rename("screenId"),
    /// Offset of the left edge of the screen in pixels.
    left: int?,
    /// Offset of the top edge of the screen in pixels.
    top: int?,
    /// The width of the screen in pixels.
    width: int?,
    /// The height of the screen in pixels.
    height: int?,
    /// Specifies the screen's work area.
    work_area_insets: WorkAreaInsets? @json.rename("workAreaInsets"),
    /// Specifies the screen's device pixel ratio.
    device_pixel_ratio: float? @json.rename("devicePixelRatio"),
    /// Specifies the screen's rotation angle. Available values are 0, 90, 180 and 270.
    rotation: int?,
    /// Specifies the screen's color depth in bits.
    color_depth: int? @json.rename("colorDepth"),
    /// Specifies the descriptive label for the screen.
    label: string?,
    /// Indicates whether the screen is internal to the device or external, attached to the device. Default is false.
    is_internal: bool? @json.rename("isInternal"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.updateScreen"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.updateScreen"
        }
    }

    implements cdp_types.Command {
        type Response = UpdateScreenReturns;
    }
}

/// Updates specified screen parameters. Only supported in headless mode.
class UpdateScreenReturns {
    screen_info: ScreenInfo @json.rename("screenInfo"),
}

/// Remove screen from the device. Only supported in headless mode.
class RemoveScreenParams {
    screen_id: ScreenId @json.rename("screenId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.removeScreen"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.removeScreen"
        }
    }

    implements cdp_types.Command {
        type Response = RemoveScreenReturns;
    }
}

/// Remove screen from the device. Only supported in headless mode.
class RemoveScreenReturns {}

/// Set primary screen. Only supported in headless mode.
/// Note that this changes the coordinate system origin to the top-left
/// of the new primary screen, updating the bounds and work areas
/// of all existing screens accordingly.
class SetPrimaryScreenParams {
    screen_id: ScreenId @json.rename("screenId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.setPrimaryScreen"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.setPrimaryScreen"
        }
    }

    implements cdp_types.Command {
        type Response = SetPrimaryScreenReturns;
    }
}

/// Set primary screen. Only supported in headless mode.
/// Note that this changes the coordinate system origin to the top-left
/// of the new primary screen, updating the bounds and work areas
/// of all existing screens accordingly.
class SetPrimaryScreenReturns {}

/// Notification sent after the virtual time budget for the current VirtualTimePolicy has run out.
class EventVirtualTimeBudgetExpired {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.virtualTimeBudgetExpired"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.virtualTimeBudgetExpired"
        }
    }
}

/// Fired when a page calls screen.orientation.lock() or screen.orientation.unlock()
/// while device emulation is enabled. This allows the DevTools frontend to update the
/// emulated device orientation accordingly.
class EventScreenOrientationLockChanged {
    /// Whether the screen orientation is currently locked.
    locked: bool,
    /// The orientation lock type requested by the page. Only set when locked is true.
    orientation: ScreenOrientation?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Emulation.screenOrientationLockChanged"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Emulation.screenOrientationLockChanged"
        }
    }
}
