// Browser driver, instrumentation, strategy, runner, and trace support for Antithesis Bombadil.
// Port of `lib/bombadil-browser/src/lib.rs`.
//
// Sub-namespaces (folder = namespace):
// - `root.browser`                  — `Browser`, `BrowserEvent`, `BrowserError`, `NAVIGATION_TIMEOUT`
// - `root.browser.actions`          — `BrowserAction`, `BrowserActionTemplate`, `ActionOptions`, `ActionError`
// - `root.browser.evaluation`       — debugger expression/script/function evaluation
// - `root.browser.inbox`            — priority event inbox
// - `root.browser.instrumentation`  — CDP Fetch JS/HTML instrumentation & source-map resolution
// - `root.browser.keys`             — DOM key name lookup
// - `root.browser.quiescence`       — rAF/screencast & frame-control quiescence detection
// - `root.browser.screenshots`      — `FrameControl`, `Screencast`, `screenshot_capture`
// - `root.browser.state`            — `BrowserState`, `Generation`, `Coverage`, `Resources`, `MediaQuery`
// - `root.browser.workers`          — dedicated worker rAF shim
// - `root.browser_options`          — `BrowserOptions`, `Emulation`, `VirtualTimePolicy`
// - `root.chromium`                 — `Chromium`, `LaunchOptions`, `ChromiumError`, `locate_chromium`
// - `root.convert`                  — schema/internal conversions
// - `root.cookie`                   — `BrowserCookie`, `CookieName`, `build_cookie_param`
// - `root.driver`                   — `BrowserDriver`, `BrowserSession`, `DebuggerOptions`
// - `root.geometry`                 — `Point<N>`
// - `root.header`                   — `HeaderValue`, `is_secret_name`
// - `root.instrumentation`          — `BlockRegistry`, `InstrumentationConfig`, `SourceId`, `SourceMap`
// - `root.js_action`                — `JsAction`, `JsFingerprint`, `JsPoint`, `JsActionError`
// - `root.match_pattern`            — `MatchPattern`, `MatchPatternError`, `ALL_URLS`
// - `root.render`                   — `format_browser_action`
// - `root.runner`                   — `run`, `launch`, `launch_with_bundle`, `ControlFlow`, `RunStrategy`
// - `root.strategy`                 — `TestStrategy`, `TestMode`, `TestResult`, `ExitReason`, `TestError`
// - `root.trace`                    — `TraceEntry`, `FileTraceWriter`, `FileOutputWriter`
// - `root.url`                      — `parse_browser_url`, `Url`

// --- Convenience root re-exports ---

type Browser = root.browser.Browser;

type BrowserEvent = root.browser.BrowserEvent;

type BrowserError = root.browser.BrowserError;

type BrowserAction = root.browser.actions.BrowserAction;

type BrowserActionTemplate = root.browser.actions.BrowserActionTemplate;

type ActionOptions = root.browser.actions.ActionOptions;

type ActionError = root.browser.actions.ActionError;

type BrowserState = root.browser.state.BrowserState;

type BrowserOptions = root.browser_options.BrowserOptions;

type Emulation = root.browser_options.Emulation;

type VirtualTimePolicy = root.browser_options.VirtualTimePolicy;

type Chromium = root.chromium.Chromium;

type LaunchOptions = root.chromium.LaunchOptions;

type BrowserCookie = root.cookie.BrowserCookie;

type HeaderValue = root.header.HeaderValue;

type MatchPattern = root.match_pattern.MatchPattern;

type BlockRegistry = root.instrumentation.BlockRegistry;

type InstrumentationConfig = root.instrumentation.InstrumentationConfig;

type BrowserDriver = root.driver.BrowserDriver;

type BrowserSession = root.driver.BrowserSession;

type DebuggerOptions = root.driver.DebuggerOptions;

type TestStrategy = root.strategy.TestStrategy;

type TestMode = root.strategy.TestMode;

type TestResult = root.strategy.TestResult;

type ExitReason = root.strategy.ExitReason;

type TestError = root.strategy.TestError;

type TraceEntry = root.trace.TraceEntry;

type FileTraceWriter = root.trace.FileTraceWriter;

type FileOutputWriter = root.trace.FileOutputWriter;
