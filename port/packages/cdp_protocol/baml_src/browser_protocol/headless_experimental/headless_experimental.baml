// Generated from Chrome DevTools Protocol domain `HeadlessExperimental`. Do not edit.

/// Image compression format (defaults to png).
type ScreenshotParamsFormat = "jpeg" | "png" | "webp";

/// Encoding options for a screenshot.
class ScreenshotParams {
    /// Image compression format (defaults to png).
    format: ScreenshotParamsFormat?,
    /// Compression quality from range [0..100] (jpeg and webp only).
    quality: int?,
    /// Optimize image encoding for speed, not for resulting size (defaults to false)
    optimize_for_speed: bool? @json.rename("optimizeForSpeed"),

    @@json.omit_nulls
}

/// Sends a BeginFrame to the target and returns when the frame was completed. Optionally captures a
/// screenshot from the resulting frame. Requires that the target was created with enabled
/// BeginFrameControl. Designed for use with --run-all-compositor-stages-before-draw, see also
/// https://goo.gle/chrome-headless-rendering for more background.
class BeginFrameParams {
    /// Timestamp of this BeginFrame in Renderer TimeTicks (milliseconds of uptime). If not set,
    /// the current time will be used.
    frame_time_ticks: float? @json.rename("frameTimeTicks"),
    /// The interval between BeginFrames that is reported to the compositor, in milliseconds.
    /// Defaults to a 60 frames/second interval, i.e. about 16.666 milliseconds.
    interval: float?,
    /// Whether updates should not be committed and drawn onto the display. False by default. If
    /// true, only side effects of the BeginFrame will be run, such as layout and animations, but
    /// any visual updates may not be visible on the display or in screenshots.
    no_display_updates: bool? @json.rename("noDisplayUpdates"),
    /// If set, a screenshot of the frame will be captured and returned in the response. Otherwise,
    /// no screenshot will be captured. Note that capturing a screenshot can fail, for example,
    /// during renderer initialization. In such a case, no screenshot data will be returned.
    screenshot: ScreenshotParams?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "HeadlessExperimental.beginFrame"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "HeadlessExperimental.beginFrame"
        }
    }

    implements cdp_types.Command {
        type Response = BeginFrameReturns;
    }
}

/// Sends a BeginFrame to the target and returns when the frame was completed. Optionally captures a
/// screenshot from the resulting frame. Requires that the target was created with enabled
/// BeginFrameControl. Designed for use with --run-all-compositor-stages-before-draw, see also
/// https://goo.gle/chrome-headless-rendering for more background.
class BeginFrameReturns {
    /// Whether the BeginFrame resulted in damage and, thus, a new frame was committed to the
    /// display. Reported for diagnostic uses, may be removed in the future.
    has_damage: bool @json.rename("hasDamage"),
    /// Base64-encoded image data of the screenshot, if one was requested and successfully taken.
    screenshot_data: cdp_types.Binary? @json.rename("screenshotData"),

    @@json.omit_nulls
}
