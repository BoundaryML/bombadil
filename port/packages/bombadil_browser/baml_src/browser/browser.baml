// CDP browser session lifecycle and event-driven state machine.
// Port of `lib/bombadil-browser/src/browser.rs`.

/// Maximum time to wait for a navigation before failing the session.
const NAVIGATION_TIMEOUT: baml.time.Duration = baml.time.Duration.from_seconds(30n);

const _CAPTURE_FAILURES_MAX: int = 5;

/// Error raised by `Browser` operations or reported via `BrowserEventError`.
class BrowserError {
    message: string,

    function new(message: string) -> BrowserError throws never {
        BrowserError { message: message }
    }

    function with_context(self, context: string) -> BrowserError throws never {
        BrowserError {
            message: `${context}: ${self.message}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Emitted when the browser pauses at a quiesced state and captures a `BrowserState`.
class BrowserEventStateChanged {
    state: root.browser.state.BrowserState,
}

/// Emitted when a fatal error occurs in the browser state machine or CDP workers.
class BrowserEventError {
    error: BrowserError,
}

/// Events produced by `Browser.next_event`.
type BrowserEvent = BrowserEventStateChanged | BrowserEventError;

/// Once-initialized crash description shared between the CDP event forwarder and `Browser`.
class _CrashSlot {
    message: string?,

    function new() -> _CrashSlot throws never {
        _CrashSlot { message: null }
    }

    function get(self) -> string? throws never {
        baml.sync.atomic(self, () -> string? { self.message })
    }

    function set(self, message: string) -> void throws never {
        baml.sync.atomic(self, () -> void {
            if (self.message == null) {
                self.message = message;
            }
        });
    }
}

// ============================================================================
// Internal State Machine Types
// ============================================================================

class _InnerStateShared {
    generation: root.browser.state.Generation,
    console_entries: root.browser.state.ConsoleEntries,
    exceptions: root.browser.state.Exception[],
    screenshot: root.browser.state.PendingScreenshot?,
    execution_context_id: string?,
    /// Consecutive failed captures, reset on success.
    capture_failures: int,

    function default() -> _InnerStateShared throws never {
        _InnerStateShared {
            generation: root.browser.state.Generation.default(),
            console_entries: root.browser.state.ConsoleEntries.default(),
            exceptions: [],
            screenshot: null,
            execution_context_id: null,
            capture_failures: 0,
        }
    }
}

class _KindPausing {}

class _KindPaused {
    screenshot: root.browser.state.PendingScreenshot,
}

class _KindResuming {
    action: root.browser.actions.BrowserAction,
}

class _KindNavigating {
    url: string,
    navigation_type: cdp_protocol.browser_protocol.page.FrameStartedNavigatingNavigationType?,
}

class _KindLoading {}

class _KindRunning {}

class _KindActing {}

type _InnerStateKind = _KindPausing
    | _KindPaused
    | _KindResuming
    | _KindNavigating
    | _KindLoading
    | _KindRunning
    | _KindActing;

function _kind_label(kind: _InnerStateKind) -> string throws never {
    match (kind) {
        _KindPausing => "Pausing",
        _KindPaused => "Paused",
        let r: _KindResuming => `Resuming(${r.action.format()})`,
        let n: _KindNavigating => `Navigating { url: ${n.url} }`,
        _KindLoading => "Loading",
        _KindRunning => "Running",
        _KindActing => "Acting",
    }
}

class _InnerState {
    kind: _InnerStateKind,
    shared: _InnerStateShared,
}

enum _StateRequestReason {
    Start,
    Quiesced,
}

class _EvStateRequested {
    reason: _StateRequestReason,
    generation: root.browser.state.Generation,
}

class _EvLoaded {}

class _EvPaused {
    reason: cdp_protocol.js_protocol.debugger.PausedReason,
    exception: baml.json.json,
    call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId?,
}

class _EvResumed {}

class _EvFrameNavigating {
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    reason: cdp_protocol.browser_protocol.page.ClientNavigationReason?,
    navigation_type: cdp_protocol.browser_protocol.page.FrameStartedNavigatingNavigationType?,
    url: string,
}

class _EvFrameNavigated {
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    navigation_type: cdp_protocol.browser_protocol.page.NavigationType,
}

class _EvDownloadWillBegin {
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    url: string,
}

class _EvExecutionContextCreated {
    unique_id: string,
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
}

class _EvExecutionContextDestroyed {
    unique_id: string,
}

class _EvTargetDestroyed {
    target_id: cdp_protocol.browser_protocol.target.TargetId,
}

class _EvPageOpened {
    target_id: cdp_protocol.browser_protocol.target.TargetId,
    opener_id: cdp_protocol.browser_protocol.target.TargetId,
}

class _EvConsoleEntry {
    entry: root.browser.state.ConsoleEntry,
}

class _EvActionAccepted {
    action: root.browser.actions.BrowserAction,
    generation: root.browser.state.Generation,
}

class _EvActionApplied {
    generation: root.browser.state.Generation,
}

class _EvExceptionThrown {
    exception: root.browser.state.Exception,
}

class _EvQuiesced {
    generation: root.browser.state.Generation,
}

class _EvNavigationTimedOut {
    generation: root.browser.state.Generation,
}

class _EvFatal {
    message: string,
}

type _InnerEvent = _EvStateRequested
    | _EvLoaded
    | _EvPaused
    | _EvResumed
    | _EvFrameNavigating
    | _EvFrameNavigated
    | _EvDownloadWillBegin
    | _EvExecutionContextCreated
    | _EvExecutionContextDestroyed
    | _EvTargetDestroyed
    | _EvPageOpened
    | _EvConsoleEntry
    | _EvActionAccepted
    | _EvActionApplied
    | _EvExceptionThrown
    | _EvQuiesced
    | _EvNavigationTimedOut
    | _EvFatal;

class _BrowserContext {
    sender: baml.sync.Channel<BrowserEvent>,
    events_tx: root.browser.inbox.InboxSender<_InnerEvent>,
    connection: cdp.Connection,
    target_id: cdp_protocol.browser_protocol.target.TargetId,
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    screencast: root.browser.screenshots.Screencast,
    frame_control: root.browser.screenshots.FrameControl?,
    origin: baml.url.Url,
    browser_options: root.browser_options.BrowserOptions,
    blocks: root.instrumentation.BlockRegistry,
    cancel: baml.spawn.CancelToken,
}

// ============================================================================
// Public Browser Handle
// ============================================================================

/// Active Chrome DevTools Protocol browser controller driving a single page target.
class Browser {
    _browser_events_rx: baml.sync.Channel<BrowserEvent>,
    _events_tx: root.browser.inbox.InboxSender<_InnerEvent>,
    _connection: cdp.Connection,
    _target_id: cdp_protocol.browser_protocol.target.TargetId,
    _session_id: cdp_protocol.browser_protocol.target.SessionId,
    _frame_id: cdp_protocol.browser_protocol.page.FrameId,
    _origin: baml.url.Url,
    _create_target: bool,
    _terminated: bombadil.driver.AtomicBool,
    _crashed: _CrashSlot,
    _cancel: baml.spawn.CancelToken,

    function new(
        origin: baml.url.Url,
        browser_options: root.browser_options.BrowserOptions,
        chromium: root.chromium.Chromium,
        blocks: root.instrumentation.BlockRegistry,
    ) -> Browser throws BrowserError {
        let connection = cdp.Connection.connect(chromium.web_socket_remote_debugger) catch (e) {
            cdp.CdpError => throw BrowserError.new(e.to_string()),
        };

        let (let events_tx, let events_rx) = root.browser.inbox.inbox<_InnerEvent>(32) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let browser_events_ch = baml.sync.Channel.bounded<BrowserEvent>(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };

        let (let target_id, let session_id, let frame_control) = _acquire_target(
            connection,
            browser_options.create_target,
            chromium.begin_frame_control,
        );
        log.info(`frame control: ${frame_control != null}`);

        let terminated = bombadil.driver.AtomicBool.new(false);
        let cancel = baml.spawn.CancelToken.new();
        if let fc: root.browser.screenshots.FrameControl = frame_control {
            fc.start_background_loop(terminated);
            root.browser.workers.shim_animation_frames(connection, session_id) catch (e) {
                cdp.CdpError => throw BrowserError.new(e.to_string()),
            };
        }

        let frame_tree = connection.send(
            cdp_protocol.browser_protocol.page.GetFrameTreeParams {},
            session_id = session_id,
        ) catch (e) {
            cdp.CdpError => throw BrowserError.new(e.to_string()),
        };
        let frame_id = frame_tree.frame_tree.frame.id;

        let screencast = root.browser.screenshots.Screencast.default();
        if (frame_control == null) {
            root.browser.screenshots.screencast_start(
                connection,
                session_id,
                browser_options.emulation.width,
                browser_options.emulation.height,
                screencast,
            ) catch (e) {
                cdp.CdpError => throw BrowserError.new(e.to_string()),
            };
        }

        let crashed = _CrashSlot.new();
        _forward_inner_events(connection, frame_id, target_id, crashed, events_tx.clone());
        // Observe new tabs and their opener IDs without attaching to them.
        connection.send(
            cdp_protocol.browser_protocol.target.SetDiscoverTargetsParams { discover: true },
        ) catch (e) {
            cdp.CdpError => throw BrowserError.new(e.to_string()),
        };
        log.debug(
            `browser debugger session=${session_id}, target=${target_id}, frame=${frame_id}`,
        );

        _configure_cdp_session(connection, session_id, origin, browser_options);
        _auto_accept_dialogs(connection, session_id, events_tx.clone());

        let context = _BrowserContext {
            sender: browser_events_ch,
            events_tx: events_tx.clone(),
            connection: connection,
            target_id: target_id,
            frame_id: frame_id,
            session_id: session_id,
            screencast: screencast,
            frame_control: frame_control,
            origin: origin,
            browser_options: browser_options,
            blocks: blocks,
            cancel: cancel,
        };

        // Just enabling interception makes some Chromium versions fail
        // preflighted cross-origin requests.
        if (browser_options.instrumentation != root.instrumentation.InstrumentationConfig.none()) {
            let err_ch = root.browser.instrumentation.instrument_js_coverage(
                connection,
                session_id,
                frame_id,
                browser_options.instrumentation,
                browser_options.allow_urls,
                blocks,
                origin,
            ) catch (e) {
                root.browser.instrumentation.InstrumentationError =>
                    throw BrowserError.new(e.to_string()),
            };
            let forward_tx = events_tx.clone();
            let _err_fwd = spawn with baml.spawn.Root.new() {
                let err_opt: root.browser.instrumentation.InstrumentationError? = err_ch
                    .recv() catch (_) {
                        baml.sync.ChannelClosed => null,
                    };
                if let err: root.browser.instrumentation.InstrumentationError = err_opt {
                    forward_tx.send(_EvFatal {
                        message: err.to_string(),
                    }) catch (_) {
                        baml.sync.ChannelClosed => {},
                    };
                }
            };
        }

        let state_shared = _InnerStateShared.default();
        let initial_kind: _InnerStateKind = if (browser_options.create_target) {
            _KindNavigating {
                url: origin.as_str(),
                navigation_type: null,
            }
        } else {
            _start_quiescence_timer(state_shared.generation, context, "initial state");
            _KindRunning {}
        };
        let state_initial = _InnerState {
            kind: initial_kind,
            shared: state_shared,
        };
        _run_state_machine(context, events_rx, state_initial, terminated);

        Browser {
            _browser_events_rx: browser_events_ch,
            _events_tx: events_tx,
            _connection: connection,
            _target_id: target_id,
            _session_id: session_id,
            _frame_id: frame_id,
            _origin: origin,
            _create_target: browser_options.create_target,
            _terminated: terminated,
            _crashed: crashed,
            _cancel: cancel,
        }
    }

    function initiate(self) -> void throws BrowserError {
        if (self._create_target) {
            log.info("going to origin");
            self._connection.post(
                cdp_protocol.browser_protocol.page.NavigateParams {
                    url: self._origin.as_str(),
                    frame_id: self._frame_id,
                },
                session_id = self._session_id,
            ) catch (e) {
                cdp.CdpError => throw BrowserError.new(e.to_string()),
            };
        } else {
            self._events_tx.send(_EvStateRequested {
                reason: _StateRequestReason.Start,
                generation: root.browser.state.Generation.default(),
            }) catch (_) {
                baml.sync.ChannelClosed => {},
            };
            log.debug(
                "using externally managed debugger, not doing anything on init",
            );
        }
    }

    function terminate(self) -> void throws never {
        if (self._terminated.swap(true)) {
            return;
        }
        log.info("terminating browser");
        self._cancel.cancel();
        if (self._create_target) {
            self._connection.post(
                cdp_protocol.browser_protocol.target.CloseTargetParams {
                    target_id: self._target_id,
                },
                session_id = self._session_id,
            ) catch (e) {
                cdp.CdpError => {
                    log.error(`failed to close created target: ${e}`);
                },
            };
        }
        self._events_tx.close();
        self._browser_events_rx.close();
        self._connection.close();
    }

    function next_event(self, timeout: baml.time.Duration) -> BrowserEvent
        throws baml.errors.Timeout | baml.sync.ChannelClosed
    {
        self._browser_events_rx.recv_timeout(timeout)
    }

    function apply(
        self,
        action: root.browser.actions.BrowserAction,
        state: root.browser.state.BrowserState,
    ) -> void throws BrowserError {
        self._events_tx.send(_EvActionAccepted {
            action: action,
            generation: state.generation,
        }) catch (_) {
            baml.sync.ChannelClosed =>
                throw BrowserError.new("browser event channel closed before action was accepted"),
        };
    }

    /// Says how the page under test crashed, once it has.
    function crashed(self) -> string? throws never {
        self._crashed.get()
    }

    function origin(self) -> baml.url.Url throws never {
        self._origin
    }

    function ensure_script_evaluated(self, script: string) -> void throws BrowserError {
        self._connection.send(
            cdp_protocol.browser_protocol.page.AddScriptToEvaluateOnNewDocumentParams {
                source: script,
                include_command_line_api: false,
                run_immediately: true,
            },
            session_id = self._session_id,
        ) catch (e) {
            cdp.CdpError => throw BrowserError.new(e.to_string()),
        };
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.terminate();
        }
    }
}

// ============================================================================
// Target Acquisition & Session Setup
// ============================================================================

function _acquire_target(
    connection: cdp.Connection,
    should_create: bool,
    begin_frame_control: bool,
) -> (
    cdp_protocol.browser_protocol.target.TargetId,
    cdp_protocol.browser_protocol.target.SessionId,
    root.browser.screenshots.FrameControl?,
) throws BrowserError {
    if (!should_create) {
        let (let tid, let sid) = _find_page(connection);
        return (tid, sid, null);
    }
    if (begin_frame_control) {
        if let res: (
            cdp_protocol.browser_protocol.target.TargetId,
            cdp_protocol.browser_protocol.target.SessionId,
            root.browser.screenshots.FrameControl,
        ) = _create_target_with_frame_control(connection) {
            return (res.0, res.1, res.2);
        }
    }
    let (let tid, let sid) = _create_target(connection);
    (tid, sid, null)
}

function _create_target(
    connection: cdp.Connection,
) -> (
    cdp_protocol.browser_protocol.target.TargetId,
    cdp_protocol.browser_protocol.target.SessionId,
) throws BrowserError {
    let created = connection.send(cdp_protocol.browser_protocol.target.CreateTargetParams {
        url: "",
    }) catch (e) {
        cdp.CdpError => throw BrowserError.new(e.to_string()),
    };
    _attach_to_target(connection, created.target_id)
}

function _attach_to_target(
    connection: cdp.Connection,
    target_id: cdp_protocol.browser_protocol.target.TargetId,
) -> (
    cdp_protocol.browser_protocol.target.TargetId,
    cdp_protocol.browser_protocol.target.SessionId,
) throws BrowserError {
    let attached = connection.send(cdp_protocol.browser_protocol.target.AttachToTargetParams {
        target_id: target_id,
        flatten: true,
    }) catch (e) {
        cdp.CdpError => throw BrowserError.new(e.to_string()),
    };
    (target_id, attached.session_id)
}

/// Create a target with begin frame control, or return `null` if the browser
/// doesn't support it (e.g. chrome-headless-shell on macOS).
function _create_target_with_frame_control(
    connection: cdp.Connection,
) -> (
    cdp_protocol.browser_protocol.target.TargetId,
    cdp_protocol.browser_protocol.target.SessionId,
    root.browser.screenshots.FrameControl,
)? throws BrowserError {
    let created: cdp_protocol.browser_protocol.target.CreateTargetReturns? = connection.send(
        cdp_protocol.browser_protocol.target.CreateTargetParams {
            url: "",
            enable_begin_frame_control: true,
        },
    ) catch (e) {
        cdp.CdpError => {
            log.debug(`creating target with begin frame control failed: ${e}`);
            null
        },
    };
    let target_res = created ?? return null;
    let (let target_id, let session_id) = _attach_to_target(connection, target_res.target_id);
    let frame_control = root.browser.screenshots.FrameControl.new(connection, session_id);
    let probed_ok = {
        frame_control.frame();
        true
    } catch (e) {
        root.browser.state.StateError => {
            log.warn(
                `begin frame control unavailable, falling back to screencast: ${e}`,
            );
            false
        },
    };
    if (probed_ok) {
        return (target_id, session_id, frame_control);
    }
    connection.send(cdp_protocol.browser_protocol.target.CloseTargetParams {
        target_id: target_id,
    }) catch (e) {
        cdp.CdpError => {
            log.warn(`failed to close target without frame control: ${e}`);
        },
    };
    null
}

function _find_page(
    connection: cdp.Connection,
) -> (
    cdp_protocol.browser_protocol.target.TargetId,
    cdp_protocol.browser_protocol.target.SessionId,
) throws BrowserError {
    let res = connection.send(cdp_protocol.browser_protocol.target.GetTargetsParams {
        filter: [
            cdp_protocol.browser_protocol.target.FilterEntry { type_: "page" },
        ],
    }) catch (e) {
        cdp.CdpError => throw BrowserError.new(e.to_string()),
    };
    let page_targets = res.target_infos;
    let target = page_targets.at(0) ?? throw BrowserError.new("no page target available");
    if (page_targets.length() >= 2) {
        log.warn(
            `there are multiple open page targets, picking the first one: ${target.url}`,
        );
    }
    let attempt = 1;
    while (attempt <= 5) {
        log.debug(`attempt ${attempt} at finding existing page`);
        baml.sys.sleep(baml.time.Duration.from_milliseconds((100 * attempt) + 0n));
        let attached: cdp_protocol.browser_protocol.target.AttachToTargetReturns? = connection.send(
            cdp_protocol.browser_protocol.target.AttachToTargetParams {
                target_id: target.target_id,
                flatten: true,
            },
        ) catch (_) {
            cdp.CdpError => null,
        };
        if let att: cdp_protocol.browser_protocol.target.AttachToTargetReturns = attached {
            return (target.target_id, att.session_id);
        }
        attempt += 1;
    }
    throw BrowserError.new("coulnd't find an existing page to use");
}

function _configure_cdp_session(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    origin: baml.url.Url,
    browser_options: root.browser_options.BrowserOptions,
) -> void throws BrowserError {
    _configure_cdp_session_inner(connection, session_id, origin, browser_options) catch (e) {
        cdp.CdpError | root.cookie.CookieParamError => throw BrowserError.new(e.to_string()),
    };
}

function _configure_cdp_session_inner(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    origin: baml.url.Url,
    browser_options: root.browser_options.BrowserOptions,
) -> void throws cdp.CdpError | root.cookie.CookieParamError {
    connection.send(
        cdp_protocol.js_protocol.runtime.EnableParams {},
        session_id = session_id,
    );
    connection.send(
        cdp_protocol.browser_protocol.dom.EnableParams {},
        session_id = session_id,
    );
    connection.send(
        cdp_protocol.browser_protocol.css.EnableParams {},
        session_id = session_id,
    );
    connection.send(
        cdp_protocol.browser_protocol.page.EnableParams {},
        session_id = session_id,
    );
    connection.send(
        cdp_protocol.js_protocol.debugger.EnableParams {},
        session_id = session_id,
    );
    connection.send(
        cdp_protocol.browser_protocol.network.EnableParams {},
        session_id = session_id,
    );
    connection.send(
        cdp_protocol.browser_protocol.performance.EnableParams {},
        session_id = session_id,
    );

    if let policy: root.browser_options.VirtualTimePolicy = browser_options.virtual_time_policy {
        connection.send(
            cdp_protocol.browser_protocol.emulation.SetVirtualTimePolicyParams {
                policy: root.browser_options.virtual_time_policy_to_cdp(policy),
                initial_virtual_time: 0.0,
            },
            session_id = session_id,
        );
    }

    if (browser_options.extra_headers) {
        let headers: map<string, baml.json.json> = {};
        for (let pair in browser_options.extra_headers) {
            headers.set(pair.0, pair.1.expose());
        }
        connection.send(
            cdp_protocol.browser_protocol.network.SetExtraHttpHeadersParams { headers: headers },
            session_id = session_id,
        );
    }

    if (browser_options.cookies) {
        let cookies = browser_options.cookies.map((cookie) -> {
            root.cookie.build_cookie_param(cookie, origin)
        });
        connection.send(
            cdp_protocol.browser_protocol.network.SetCookiesParams { cookies: cookies },
            session_id = session_id,
        );
    }

    // Prevent file downloads to avoid getting stuck.
    connection.send(
        cdp_protocol.browser_protocol.browser.SetDownloadBehaviorParams {
            behavior: "allowAndName",
            events_enabled: true,
            download_path: browser_options.downloads_directory,
        },
        session_id = session_id,
    );

    for (let permission in browser_options.grant_permissions) {
        connection.send(
            cdp_protocol.browser_protocol.browser.SetPermissionParams {
                permission: cdp_protocol.browser_protocol.browser.PermissionDescriptor {
                    name: permission,
                },
                setting: "granted",
            },
            session_id = session_id,
        );
    }

    connection.send(
        cdp_protocol.browser_protocol.emulation.SetDeviceMetricsOverrideParams {
            width: browser_options.emulation.width,
            height: browser_options.emulation.height,
            device_scale_factor: browser_options.emulation.device_scale_factor,
            mobile: false,
            scale: 1.0,
        },
        session_id = session_id,
    );
}

// ============================================================================
// Dialog Auto-Accept & CDP Event Forwarding
// ============================================================================

/// Auto-accept JavaScript dialogs (alert, confirm, prompt, beforeunload)
/// so they never block the test run.
function _auto_accept_dialogs(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    events_tx: root.browser.inbox.InboxSender<_InnerEvent>,
) -> void throws never {
    let events = connection.events
        .subscribe<cdp_protocol.browser_protocol.page.EventJavascriptDialogOpening>();
    let _worker = spawn with baml.spawn.Root.new() {
        let failure: string? = {
            while (true) {
                let event = events.next() ?? break;
                log.debug(
                    `auto-accepting JavaScript dialog: type=${event.type_} message=${event.message}`,
                );
                connection.post(
                    cdp_protocol.browser_protocol.page.HandleJavaScriptDialogParams {
                        accept: true,
                    },
                    session_id = session_id,
                );
            }
            null
        } catch (e) {
            cdp.CdpError => e.to_string(),
            baml.panics.Panic => "worker panicked",
        };
        if let err: string = failure {
            log.error(`JavaScript dialog worker failed: ${err}`);
            events_tx.send(_EvFatal {
                message: `JavaScript dialog worker failed: ${err}`,
            }) catch (_) {
                baml.sync.ChannelClosed => {},
            };
        }
    };
}

function _millis_to_schema_time(ts_ms: float) -> bombadil_schema.Time throws never {
    let micros = (ts_ms * 1000.0).itrunc() catch (_) {
        baml.errors.InvalidArgument => 0,
    };
    let clamped = if (micros < 0) { 0 } else { micros };
    bombadil_schema.Time.from_micros(clamped) catch (_) {
        baml.errors.InvalidArgument => bombadil_schema.Time.epoch(),
    }
}

function _remote_object_to_json(
    object: cdp_protocol.js_protocol.runtime.RemoteObject,
) -> baml.json.json throws never {
    if (object.value != null) {
        return object.value;
    }
    if (object.subtype == "null") {
        return null;
    }
    if let desc: string = object.description {
        return desc;
    }
    `<object of type ${object.type_}>`
}

function _translate_execution_context_created(params: baml.json.json) -> _InnerEvent?
    throws baml.json.DecodeError
{
    let ev = baml.json.to<cdp_protocol.js_protocol.runtime.EventExecutionContextCreated>(params);
    let aux_obj = match (ev.context.aux_data) {
        let m: map<string, baml.json.json> => m,
        _ => return null,
    };
    let is_default = match (aux_obj.get("isDefault")) {
        let b: bool => b,
        _ => false,
    };
    if (!is_default) {
        return null;
    }
    let frame_id = match (aux_obj.get("frameId")) {
        let s: string => s,
        _ => return null,
    };
    _EvExecutionContextCreated {
        unique_id: ev.context.unique_id,
        frame_id: frame_id,
    }
}

function _translate_console_api_called(params: baml.json.json) -> _InnerEvent?
    throws baml.json.DecodeError
{
    let call = baml.json.to<cdp_protocol.js_protocol.runtime.EventConsoleApiCalled>(params);
    let level = match (call.type_) {
        "error" => root.browser.state.ConsoleEntryLevel.Error,
        "warning" => root.browser.state.ConsoleEntryLevel.Warning,
        _ => return null,
    };
    let stack = match (call.stack_trace) {
        let st: cdp_protocol.js_protocol.runtime.StackTrace =>
            root.browser.state.console_stack_trace(st),
        null => null,
    };
    _EvConsoleEntry {
        entry: root.browser.state.ConsoleEntry {
            timestamp: _millis_to_schema_time(call.timestamp),
            level: level,
            args: call.args.map(_remote_object_to_json),
            stack_trace: stack,
        },
    }
}

function _translate_cdp_event(
    event: cdp_types.CdpJsonEventMessage,
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    target_id: cdp_protocol.browser_protocol.target.TargetId,
    crashed: _CrashSlot,
) -> _InnerEvent? throws baml.json.DecodeError {
    match (event.method) {
        "Runtime.executionContextCreated" => _translate_execution_context_created(event.params),
        "Runtime.executionContextDestroyed" => {
            let ev = baml.json
                .to<cdp_protocol.js_protocol.runtime.EventExecutionContextDestroyed>(event.params);
            _EvExecutionContextDestroyed {
                unique_id: ev.execution_context_unique_id,
            }
        },
        "Page.loadEventFired" => _EvLoaded {},
        "Debugger.paused" => {
            let ev = baml.json.to<cdp_protocol.js_protocol.debugger.EventPaused>(event.params);
            let call_frame_id: cdp_protocol.js_protocol.debugger.CallFrameId? =
                ev.call_frames.at(0)?.call_frame_id;
            log.debug(
                `forwarding Debugger.paused: session=${event.session_id ?? "none"}, reason=${ev.reason}, call_frame=${call_frame_id ?? "none"}`,
            );
            _EvPaused {
                reason: ev.reason,
                exception: ev.data,
                call_frame_id: call_frame_id,
            }
        },
        "Debugger.resumed" => {
            log.debug(
                `forwarding Debugger.resumed: session=${event.session_id ?? "none"}`,
            );
            _EvResumed {}
        },
        "Runtime.exceptionThrown" => {
            let ev =
                baml.json.to<cdp_protocol.js_protocol.runtime.EventExceptionThrown>(event.params);
            _EvExceptionThrown {
                exception: root.browser.state.Exception.from_exception_details(
                    ev.exception_details,
                    _millis_to_schema_time(ev.timestamp),
                ),
            }
        },
        "Page.frameRequestedNavigation" => {
            let nav = baml.json
                .to<cdp_protocol.browser_protocol.page.EventFrameRequestedNavigation>(event.params);
            if (nav.frame_id == frame_id) {
                _EvFrameNavigating {
                    frame_id: nav.frame_id,
                    reason: nav.reason,
                    navigation_type: null,
                    url: nav.url,
                }
            } else {
                null
            }
        },
        "Page.frameStartedNavigating" => {
            let nav = baml.json
                .to<cdp_protocol.browser_protocol.page.EventFrameStartedNavigating>(event.params);
            if (nav.frame_id == frame_id) {
                _EvFrameNavigating {
                    frame_id: nav.frame_id,
                    reason: null,
                    navigation_type: nav.navigation_type,
                    url: nav.url,
                }
            } else {
                null
            }
        },
        "Page.frameNavigated" => {
            let nav =
                baml.json.to<cdp_protocol.browser_protocol.page.EventFrameNavigated>(event.params);
            if (nav.frame.id == frame_id) {
                _EvFrameNavigated {
                    frame_id: nav.frame.id,
                    navigation_type: nav.type_,
                }
            } else {
                null
            }
        },
        "Page.frameStoppedLoading" => {
            let ev = baml.json
                .to<cdp_protocol.browser_protocol.page.EventFrameStoppedLoading>(event.params);
            if (ev.frame_id == frame_id) {
                _EvLoaded {}
            } else {
                null
            }
        },
        "Browser.downloadWillBegin" => {
            let ev = baml.json
                .to<cdp_protocol.browser_protocol.browser.EventDownloadWillBegin>(event.params);
            if (ev.frame_id == frame_id) {
                _EvDownloadWillBegin {
                    frame_id: ev.frame_id,
                    url: ev.url,
                }
            } else {
                null
            }
        },
        "Target.targetDestroyed" => {
            let ev = baml.json
                .to<cdp_protocol.browser_protocol.target.EventTargetDestroyed>(event.params);
            _EvTargetDestroyed {
                target_id: ev.target_id,
            }
        },
        "Target.targetCreated" => {
            let ev =
                baml.json.to<cdp_protocol.browser_protocol.target.EventTargetCreated>(event.params);
            let info = ev.target_info;
            if (info.type_ == "page") {
                if let opener: cdp_protocol.browser_protocol.target.TargetId = info.opener_id {
                    return _EvPageOpened {
                        target_id: info.target_id,
                        opener_id: opener,
                    };
                }
            }
            null
        },
        "Target.targetCrashed" => {
            let ev =
                baml.json.to<cdp_protocol.browser_protocol.target.EventTargetCrashed>(event.params);
            if (ev.target_id == target_id) {
                let crash = `the page under test crashed (status ${ev.status}, error code ${ev.error_code})`;
                crashed.set(crash);
                _EvFatal { message: crash }
            } else {
                log.warn(
                    `target ${ev.target_id} crashed, which isn't the page under test: status ${ev.status}, error code ${ev.error_code}`,
                );
                null
            }
        },
        "Runtime.consoleAPICalled" => _translate_console_api_called(event.params),
        _ => null,
    }
}

function _forward_inner_events(
    connection: cdp.Connection,
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    target_id: cdp_protocol.browser_protocol.target.TargetId,
    crashed: _CrashSlot,
    events_tx: root.browser.inbox.InboxSender<_InnerEvent>,
) -> void throws never {
    let event_source = connection.events;
    let events = event_source.methods([
        "Runtime.executionContextCreated",
        "Runtime.executionContextDestroyed",
        "Page.loadEventFired",
        "Debugger.paused",
        "Debugger.resumed",
        "Runtime.exceptionThrown",
        "Page.frameRequestedNavigation",
        "Page.frameStartedNavigating",
        "Page.frameNavigated",
        "Page.frameStoppedLoading",
        "Browser.downloadWillBegin",
        "Target.targetDestroyed",
        "Target.targetCreated",
        "Target.targetCrashed",
        "Runtime.consoleAPICalled",
    ]);

    let _worker = spawn with baml.spawn.Root.new() {
        let error_tx = events_tx.clone();
        let failure: string? = {
            for (let event in events) {
                let inner = _translate_cdp_event(event, frame_id, target_id, crashed);
                if let ev: _InnerEvent = inner {
                    let sent = {
                        events_tx.send(ev);
                        true
                    } catch (_) {
                        baml.sync.ChannelClosed => false,
                    };
                    if (!sent) {
                        return;
                    }
                }
            }
            if let close_err: string = event_source.close_error() {
                `CDP connection closed: ${close_err}`
            } else {
                null
            }
        } catch (e) {
            baml.json.DecodeError => e.message,
            baml.panics.Panic => "worker panicked",
        };
        if let err: string = failure {
            log.error(`failed forwarding CDP events: ${err}`);
            error_tx.send(_EvFatal {
                message: `failed forwarding CDP events: ${err}`,
            }) catch (_) {
                baml.sync.ChannelClosed => {},
            };
        }
        log.debug("forward_inner_events terminated");
    };
}

// ============================================================================
// State Machine Loop & Event Handlers
// ============================================================================

function _run_state_machine(
    context: _BrowserContext,
    events_rx: root.browser.inbox.InboxReceiver<_InnerEvent>,
    initial_state: _InnerState,
    terminated: bombadil.driver.AtomicBool,
) -> void throws never {
    let error_tx = context.sender;
    let _worker = spawn with baml.spawn.Root.new() {
        defer {
            error_tx.close();
        }
        let state_current = initial_state;
        let failure: string? = {
            log.info("processing events");
            while (!terminated.load()) {
                let event = events_rx.next() ?? break;
                state_current = _process_event(context, events_rx, state_current, event);
            }
            log.debug("shutting down browser state machine");
            null
        } catch (e) {
            BrowserError => e.to_string(),
            cdp.CdpError => e.to_string(),
            root.browser.state.StateError => e.to_string(),
            baml.panics.UserPanic => `state machine panicked: ${e.message}`,
            baml.panics.Panic => "state machine panicked",
        };
        if (terminated.load()) {
            if let err: string = failure {
                log.debug(`terminated with error: ${err}`);
            }
            return;
        }
        if let err: string = failure {
            log.error(`state machine error: ${err}`);
            error_tx.send(BrowserEventError {
                error: BrowserError.new(`error when processing event: ${err}`),
            }) catch (send_err) {
                baml.sync.ChannelClosed => {
                    log.error(`failed to send browser event: ${send_err.to_string()}`);
                },
            };
        }
    };
}

function _apply_action_async(
    browser_action: root.browser.actions.BrowserAction,
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    execution_context_id: string?,
    action_options: root.browser.actions.ActionOptions,
    events_tx: root.browser.inbox.InboxSender<_InnerEvent>,
    generation: root.browser.state.Generation,
) -> void throws never {
    let _worker = spawn with baml.spawn.Root.new() {
        log.debug(`applying: ${browser_action.format()}`);
        let run_apply = () -> void throws root.browser.actions.ActionError {
            browser_action.apply(connection, session_id, execution_context_id, action_options);
        };
        // Pump frames overlapping discrete input events can get stuck, so built-in
        // input pauses the pump and drives its own frames where needed. Custom JS
        // may await requestAnimationFrame, so it keeps the pump running.
        let pause_pump = !(browser_action.kind is root.browser.actions.ActionCustom);
        let panicked = false;
        {
            if (pause_pump) {
                if let fc: root.browser.screenshots.FrameControl = action_options.frame_control {
                    fc.paused<void, root.browser.actions.ActionError>(run_apply);
                } else {
                    run_apply();
                }
            } else {
                run_apply();
            }
            log.debug(`applied: ${browser_action.format()}`);
        } catch (e) {
            root.browser.actions.ActionError => {
                log.info(`failed to apply action ${browser_action.format()}: ${e}`);
            },
            baml.panics.Panic => {
                panicked = true;
                let msg = `worker panicked while applying action ${browser_action.format()}`;
                log.error(msg);
                events_tx.send(_EvFatal { message: msg }) catch (_) {
                    baml.sync.ChannelClosed => {},
                };
            },
        };
        if (!panicked) {
            events_tx.send(_EvActionApplied {
                generation: generation,
            }) catch (e) {
                baml.sync.ChannelClosed => {
                    log.debug(`failed to send ActionApplied: ${e.to_string()}`);
                },
            };
        }
    };
}

function _process_state_requested(
    context: _BrowserContext,
    state: _InnerState,
    ev: _EvStateRequested,
) -> _InnerState throws cdp.CdpError | root.browser.state.StateError {
    if (state.shared.generation != ev.generation) {
        log.debug("ignoring stale state request");
        return state;
    }
    if (state.kind is _KindNavigating | _KindLoading | _KindPaused | _KindPausing) {
        log.debug(
            `skipping state capture during ${_kind_label(state.kind)} (reason: ${ev.reason})`,
        );
        return state;
    }
    log.debug(
        `forcing pause from ${_kind_label(state.kind)} because of ${ev.reason}`,
    );
    _capture_browser_state(state, context)
}

function _process_paused_event(
    context: _BrowserContext,
    state: _InnerState,
    ev: _EvPaused,
) -> _InnerState throws BrowserError | cdp.CdpError | root.browser.state.StateError {
    // Only our own capture pause is expected. Other pauses are immediately resumed.
    if (!(state.kind is _KindPausing)) {
        log.debug(
            `resuming unexpected pause during ${_kind_label(state.kind)}`,
        );
        _resume_ignoring_errors(context);
        return state;
    }

    let call_frame_id = ev.call_frame_id ?? {
        log.debug("paused without call frame, resuming and retrying capture");
        context.connection.send(
            cdp_protocol.js_protocol.debugger.ResumeParams {},
            session_id = context.session_id,
        );
        _start_quiescence_timer(
            state.shared.generation,
            context,
            "paused without call frame retry",
        );
        return _capture_browser_state(
            _InnerState {
                kind: _KindRunning {},
                shared: state.shared,
            },
            context,
        );
    };

    log.debug(`got paused event: reason=${ev.reason}`);
    if (ev.reason != "other") {
        throw BrowserError.new(
            `unexpected pause reason ${ev.reason} when in state: ${_kind_label(state.kind)}`,
        );
    }

    let shared = state.shared;
    let next_gen = shared.generation.next();
    let screenshot = shared.screenshot ?? match (context.frame_control) {
        let fc: root.browser.screenshots.FrameControl => fc.screenshot_spawn(),
        null => throw BrowserError.new("no screenshot available for state capture"),
    };

    let capture_err: BrowserError? = null;
    let captured: root.browser.state.BrowserState? = root.browser.state.BrowserState.current(
        context.connection,
        context.session_id,
        call_frame_id,
        shared.console_entries,
        shared.exceptions,
        screenshot,
        next_gen,
    ) catch (e) {
        root.browser.state.StateError => {
            capture_err = BrowserError.new(
                `state capture failed: generation=${next_gen}, session=${context.session_id}, call_frame=${call_frame_id}: ${e}`,
            );
            null
        },
    };

    if let browser_state: root.browser.state.BrowserState = captured {
        browser_state.hashes = context.blocks.function_hashes(browser_state.coverage.branches);
        context.sender.send(BrowserEventStateChanged {
            state: browser_state,
        }) catch (_) {
            baml.sync.ChannelClosed =>
                throw BrowserError.new("browser event channel closed while sending state"),
        };
        return _InnerState {
            kind: _KindPaused {
                screenshot: screenshot,
            },
            shared: _InnerStateShared {
                generation: next_gen,
                console_entries: root.browser.state.ConsoleEntries.default(),
                exceptions: [],
                screenshot: null,
                execution_context_id: shared.execution_context_id,
                capture_failures: 0,
            },
        };
    }

    let err = capture_err ?? BrowserError.new("state capture failed");
    // The page can navigate away mid-capture, e.g. after a reload, destroying the paused call frame.
    if (shared.capture_failures < _CAPTURE_FAILURES_MAX) {
        log.warn(`${err}, retrying`);
        _resume_ignoring_errors(context);
        _start_quiescence_timer(next_gen, context, "capture failed");
        return _InnerState {
            kind: _KindRunning {},
            shared: _InnerStateShared {
                generation: next_gen,
                console_entries: shared.console_entries,
                exceptions: shared.exceptions,
                screenshot: null,
                execution_context_id: shared.execution_context_id,
                capture_failures: shared.capture_failures + 1,
            },
        };
    }
    throw err;
}

function _process_action_accepted(
    context: _BrowserContext,
    state: _InnerState,
    ev: _EvActionAccepted,
) -> _InnerState throws BrowserError | cdp.CdpError | root.browser.state.StateError {
    if let paused: _KindPaused = state.kind {
        if (state.shared.generation != ev.generation) {
            throw BrowserError.new(
                `cannot accept action from stale generation ${ev.generation}`,
            );
        }
        paused.screenshot.wait();
        context.connection.send(
            cdp_protocol.js_protocol.debugger.ResumeParams {},
            session_id = context.session_id,
        );
        return _InnerState {
            kind: _KindResuming { action: ev.action },
            shared: state.shared,
        };
    }
    if (state.shared.generation >= ev.generation) {
        log.warn(
            `ignoring stale action ${ev.action.format()}(${ev.generation}) received during ${_kind_label(state.kind)}(${state.shared.generation})`,
        );
        return state;
    }
    throw BrowserError.new(
        `unhandled transition: ${_kind_label(state.kind)} + ActionAccepted(${ev.generation})`,
    );
}

function _process_resumed_event(context: _BrowserContext, state: _InnerState) -> _InnerState
    throws never
{
    match (state.kind) {
        _KindPausing => {
            log.debug("resumed while pausing, ignoring");
            state
        },
        _KindRunning => {
            log.warn("running + resumed");
            state.shared.console_entries.clear();
            state
        },
        let resuming: _KindResuming => {
            let action_options = root.browser.actions.ActionOptions {
                device_scale_factor: context.browser_options.emulation.device_scale_factor,
                frame_control: context.frame_control,
            };
            // We can't block on running the action, in case it synchronously throws
            // an uncaught exception blocking evaluation indefinitely.
            _apply_action_async(
                resuming.action,
                context.connection,
                context.session_id,
                state.shared.execution_context_id,
                action_options,
                context.events_tx.clone(),
                state.shared.generation,
            );
            state.shared.console_entries.clear();
            _InnerState {
                kind: _KindActing {},
                shared: state.shared,
            }
        },
        _ => {
            // Follows our resume of an unexpected pause or failed capture.
            log.debug(`ignoring Resumed during ${_kind_label(state.kind)}`);
            state
        },
    }
}

function _process_loaded_event(context: _BrowserContext, state: _InnerState) -> _InnerState
    throws never
{
    match (state.kind) {
        // A back/forward cache restore signals `Loaded` before `FrameNavigated`,
        // while the previous document is still current.
        let nav: _KindNavigating if nav.navigation_type == "historyDifferentDocument" => {
            log.debug(`ignoring Loaded during ${_kind_label(state.kind)}`);
            state
        },
        // Navigations that don't commit (same-document history, 204) only signal `Loaded`.
        _KindNavigating | _KindLoading => {
            _start_quiescence_timer(state.shared.generation, context, "loaded");
            _InnerState {
                kind: _KindRunning {},
                shared: state.shared,
            }
        },
        _ => {
            log.debug(`ignoring Loaded during ${_kind_label(state.kind)}`);
            state
        },
    }
}

function _process_frame_navigating(
    context: _BrowserContext,
    state: _InnerState,
    ev: _EvFrameNavigating,
) -> _InnerState throws never {
    if (ev.frame_id != context.frame_id) {
        return state;
    }
    log.debug(
        `navigating to ${ev.url} (current state is ${_kind_label(state.kind)}, ${state.shared.generation})`,
    );
    let generation = state.shared.generation;
    let sender = context.events_tx.clone();
    let _timer = spawn with context.cancel {
        baml.sys.sleep(NAVIGATION_TIMEOUT);
        if (!context.cancel.is_cancelled()) {
            sender.send(_EvNavigationTimedOut {
                generation: generation,
            }) catch (e) {
                baml.sync.ChannelClosed => {
                    log.debug(`failed to send NavigationTimedOut: ${e.to_string()}`);
                },
            };
        }
    };
    _InnerState {
        kind: _KindNavigating {
            url: ev.url,
            navigation_type: ev.navigation_type,
        },
        shared: state.shared,
    }
}

function _process_frame_navigated(
    context: _BrowserContext,
    state: _InnerState,
    ev: _EvFrameNavigated,
) -> _InnerState throws never {
    if (ev.frame_id != context.frame_id) {
        return state;
    }
    let next_gen = state.shared.generation.next();
    state.shared.generation = next_gen;
    let kind: _InnerStateKind = match (ev.navigation_type) {
        "Navigation" => _KindLoading {},
        "BackForwardCacheRestore" => {
            _start_quiescence_timer(next_gen, context, "bfcache restore");
            _KindRunning {}
        },
    };
    _InnerState {
        kind: kind,
        shared: state.shared,
    }
}

function _process_event(
    context: _BrowserContext,
    events_rx: root.browser.inbox.InboxReceiver<_InnerEvent>,
    state: _InnerState,
    event: _InnerEvent,
) -> _InnerState throws BrowserError | cdp.CdpError | root.browser.state.StateError {
    match (event) {
        let fatal: _EvFatal => throw BrowserError.new(fatal.message),
        let ec: _EvExecutionContextCreated => {
            if (context.frame_id == ec.frame_id) {
                log.debug(
                    `execution context id created for main frame: ${ec.unique_id}`,
                );
                state.shared.execution_context_id = ec.unique_id;
            } else {
                log.debug(`ignoring execution context id: ${ec.unique_id}`);
            }
            state
        },
        let ed: _EvExecutionContextDestroyed => {
            log.debug(`execution context id destroyed: ${ed.unique_id}`);
            if (state.shared.execution_context_id == ed.unique_id) {
                state.shared.execution_context_id = null;
            }
            state
        },
        let sr: _EvStateRequested => _process_state_requested(context, state, sr),
        let p: _EvPaused => _process_paused_event(context, state, p),
        let aa: _EvActionAccepted => _process_action_accepted(context, state, aa),
        _EvResumed => _process_resumed_event(context, state),
        let applied: _EvActionApplied => {
            if (state.kind is _KindActing && state.shared.generation == applied.generation) {
                _start_quiescence_timer(state.shared.generation, context, "action applied");
                _InnerState {
                    kind: _KindRunning {},
                    shared: state.shared,
                }
            } else {
                log.debug("ignoring stale ActionApplied");
                state
            }
        },
        _EvLoaded => _process_loaded_event(context, state),
        let fn_ev: _EvFrameNavigating => _process_frame_navigating(context, state, fn_ev),
        let dl: _EvDownloadWillBegin => {
            if (state.kind is _KindNavigating && dl.frame_id == context.frame_id) {
                log.debug(`download started: ${dl.url}`);
                _start_quiescence_timer(state.shared.generation, context, "download started");
                _InnerState {
                    kind: _KindRunning {},
                    shared: state.shared,
                }
            } else {
                state
            }
        },
        let ce: _EvConsoleEntry => {
            if (state.kind is _KindNavigating) {
                // Clearing between page navigations.
                state.shared.console_entries.clear();
            } else {
                state.shared.console_entries.push(ce.entry);
            }
            state
        },
        let exc: _EvExceptionThrown => {
            state.shared.exceptions.push(exc.exception);
            if (state.kind is _KindRunning) {
                _capture_browser_state(state, context)
            } else {
                state
            }
        },
        let nav: _EvFrameNavigated => _process_frame_navigated(context, state, nav),
        let td: _EvTargetDestroyed => {
            if (td.target_id == context.target_id) {
                throw BrowserError.new(`page target ${td.target_id} was destroyed`);
            }
            state
        },
        let po: _EvPageOpened => {
            // Immediately close any new targets opened by the page, and keep
            // driving the existing target.
            if (po.opener_id == context.target_id) {
                log.warn(
                    `closing page target ${po.target_id} opened by the page and bringing the driven page back to front`,
                );
                context.connection.post(cdp_protocol.browser_protocol.target.CloseTargetParams {
                    target_id: po.target_id,
                });
                context.connection.post(
                    cdp_protocol.browser_protocol.page.BringToFrontParams {},
                    session_id = context.session_id,
                );
            }
            state
        },
        let q: _EvQuiesced => {
            if (state.shared.generation != q.generation) {
                log.debug(
                    `ignoring stale Quiesced event from generation ${q.generation}`,
                );
            } else if (state.kind is _KindRunning) {
                log.debug("quiesced, requesting new state capture");
                events_rx.send_to_self(_EvStateRequested {
                    reason: _StateRequestReason.Quiesced,
                    generation: state.shared.generation,
                });
            } else {
                log.debug(`ignoring Quiesced during ${_kind_label(state.kind)}`);
            }
            state
        },
        let nto: _EvNavigationTimedOut => {
            if (state.shared.generation != nto.generation) {
                log.debug("ignoring stale NavigationTimedOut");
                state
            } else if (state.kind is _KindNavigating | _KindLoading) {
                throw BrowserError.new(
                    `navigation timed out after ${NAVIGATION_TIMEOUT.to_seconds()}s during ${_kind_label(state.kind)}`,
                );
            } else {
                state
            }
        },
    }
}

function _start_quiescence_timer(
    generation: root.browser.state.Generation,
    context: _BrowserContext,
    reason: string,
) -> void throws never {
    let events_tx = context.events_tx.clone();
    let has_frame_control = context.frame_control != null;
    root.browser.quiescence.next_state(
        context.connection,
        context.session_id,
        context.frame_control,
        context.screencast,
        context.browser_options.virtual_time_policy != null,
        (outcome: root.browser.quiescence.QuiescedOutcome) -> void {
            match (outcome) {
                let ok: root.browser.quiescence.QuiescedOk => {
                    if (!has_frame_control && !ok.state.has_frame) {
                        log.debug(
                            `failed to select new frame for '${reason}' and generation ${generation}`,
                        );
                    }
                    log.debug(
                        `quiescence timer (${reason}) fired for generation ${generation} after ${ok.state.elapsed.to_milliseconds()}ms`,
                    );
                },
                let err: root.browser.quiescence.QuiescedErr => {
                    log.warn(
                        `quiescence timer (${reason}) failed for generation ${generation}, sending Quiesced anyway to avoid stall: ${err.error}`,
                    );
                },
            }
            events_tx.send(_EvQuiesced {
                generation: generation,
            }) catch (e) {
                baml.sync.ChannelClosed => {
                    log.debug(
                        `failed sending Quiesced message for generation ${generation}: ${e.to_string()}`,
                    );
                },
            };
        },
    );
}

// The pause stackframe might be gone, like on a navigation.
function _resume_ignoring_errors(context: _BrowserContext) -> void throws never {
    context.connection.post(
        cdp_protocol.js_protocol.debugger.ResumeParams {},
        session_id = context.session_id,
    ) catch (e) {
        cdp.CdpError => {
            log.debug(`failed to resume: ${e}`);
        },
    };
}

function _capture_browser_state(state: _InnerState, context: _BrowserContext) -> _InnerState
    throws cdp.CdpError | root.browser.state.StateError
{
    log.debug("pausing, going into next generation...");
    let execution_context_id = state.shared.execution_context_id ?? {
        log.debug("no execution context id available, skipping state capture");
        _start_quiescence_timer(state.shared.generation, context, "retry with timer");
        return _InnerState {
            kind: _KindRunning {},
            shared: state.shared,
        };
    };

    if let frame: root.browser.screenshots.ScreencastFrame = context.screencast.latest_frame() {
        state.shared.screenshot = root.browser.state.PendingScreenshot.ready(
            root.browser.state.Screenshot {
                format: root.browser.screenshots.SCREENSHOT_FORMAT,
                data: frame.data,
            },
        );
    } else if (context.frame_control == null) {
        log.info("no screencast frame available, forcing screen capture");
        let shot = root.browser.screenshots.screenshot_capture(
            context.connection,
            context.session_id,
            context.browser_options.emulation.width,
            context.browser_options.emulation.height,
        );
        state.shared.screenshot = root.browser.state.PendingScreenshot.ready(shot);
    }

    let next_gen = state.shared.generation.next();
    log.debug(
        `requesting capture pause: generation=${next_gen}, session=${context.session_id}, frame=${context.frame_id}, execution_context=${execution_context_id}`,
    );
    context.connection.post(
        cdp_protocol.js_protocol.runtime.EvaluateParams {
            expression: "debugger;0",
            unique_context_id: execution_context_id,
            await_promise: false,
        },
        session_id = context.session_id,
    );

    state.shared.generation = next_gen;
    _InnerState {
        kind: _KindPausing {},
        shared: state.shared,
    }
}

// ============================================================================
// Tests (mock CDP WebSocket lifecycle & event translation tests)
// ============================================================================

testset "browser" {
    test "browser_new_initiate_captures_state_and_terminates_cleanly" {
        let seen = baml.sync.Channel.unbounded<string>();
        let server = root._TestWsServer.start((ws) -> {
            let empty_res: map<string, baml.json.json> = {};
            while (true) {
                let raw: string? = ws.next_text() catch (_) {
                    baml.errors.Io => null,
                };
                let text = raw ?? break;
                let msg = baml.json.parse(text) catch (_) {
                    baml.json.ParseError => break,
                };
                let obj = match (msg) {
                    let m: map<string, baml.json.json> => m,
                    _ => break,
                };
                let method = match (obj.get("method")) {
                    let s: string => s,
                    _ => "",
                };
                let id = obj.get("id");
                seen.send(method) catch (_) {
                    baml.sync.ChannelClosed => {},
                };
                if (id != null) {
                    let reply: baml.json.json = match (method) {
                        "Target.createTarget" => ({ "id": id, "result": { "targetId": "t-1" } }),
                        "Target.attachToTarget" => ({ "id": id, "result": { "sessionId": "s-1" } }),
                        "Debugger.enable" => ({ "id": id, "result": { "debuggerId": "dbg-1" } }),
                        "Page.getFrameTree" => ({
                            "id": id,
                            "result": {
                                "frameTree": {
                                    "frame": {
                                        "id": "f-1",
                                        "loaderId": "l-1",
                                        "url": "about:blank",
                                        "domainAndRegistry": "",
                                        "securityOrigin": "://",
                                        "mimeType": "text/html",
                                        "secureContextType": "InsecureScheme",
                                        "crossOriginIsolatedContextType": "NotIsolated",
                                        "gatedAPIFeatures": [],
                                    },
                                },
                            },
                        }),
                        "Page.captureScreenshot" =>
                            ({ "id": id, "result": { "data": b"fakejpeg".to_base64() } }),
                        "Debugger.evaluateOnCallFrame" => ({
                            "id": id,
                            "result": {
                                "result": {
                                    "type": "object",
                                    "value": {
                                        "url": "https://example.test/",
                                        "title": "Home",
                                        "content_type": "text/html",
                                        "edges_new": [],
                                        "branches": [],
                                    },
                                },
                            },
                        }),
                        "Page.getNavigationHistory" => ({
                            "id": id,
                            "result": {
                                "currentIndex": 0,
                                "entries": [
                                    {
                                        "id": 1,
                                        "url": "https://example.test/",
                                        "userTypedURL": "https://example.test/",
                                        "title": "Home",
                                        "transitionType": "typed",
                                    },
                                ],
                            },
                        }),
                        "CSS.getMediaQueries" => ({ "id": id, "result": { "medias": [] } }),
                        "Performance.getMetrics" => ({ "id": id, "result": { "metrics": [] } }),
                        "Runtime.evaluate" => ({
                            "id": id,
                            "result": { "result": { "type": "object", "value": [10.0, 1000.0] } },
                        }),
                        _ => ({ "id": id, "result": empty_res }),
                    };
                    ws.send_json(reply) catch (_) {
                        baml.errors.Io => break,
                    };
                }

                if (method == "Page.navigate") {
                    ws.send_json({
                        "method": "Runtime.executionContextCreated",
                        "params": {
                            "context": {
                                "id": 1,
                                "origin": "https://example.test",
                                "name": "",
                                "uniqueId": "ctx-1",
                                "auxData": { "frameId": "f-1", "isDefault": true },
                            },
                        },
                    }) catch (_) {
                        baml.errors.Io => break,
                    };
                    ws.send_json({
                        "method": "Page.frameNavigated",
                        "params": {
                            "frame": {
                                "id": "f-1",
                                "loaderId": "l-2",
                                "url": "https://example.test/",
                                "domainAndRegistry": "example.test",
                                "securityOrigin": "https://example.test",
                                "mimeType": "text/html",
                                "secureContextType": "Secure",
                                "crossOriginIsolatedContextType": "NotIsolated",
                                "gatedAPIFeatures": [],
                            },
                            "type": "Navigation",
                        },
                    }) catch (_) {
                        baml.errors.Io => break,
                    };
                    ws.send_json({
                        "method": "Page.loadEventFired",
                        "params": { "timestamp": 1.0 },
                    }) catch (_) {
                        baml.errors.Io => break,
                    };
                }

                if (method == "Runtime.evaluate") {
                    let params = match (obj.get("params")) {
                        let pm: map<string, baml.json.json> => pm,
                        _ => empty_res,
                    };
                    if (params.get("expression") == "debugger;0") {
                        ws.send_json({
                            "method": "Debugger.paused",
                            "params": {
                                "callFrames": [
                                    {
                                        "callFrameId": "cf-1",
                                        "functionName": "",
                                        "location": { "scriptId": "1", "lineNumber": 0 },
                                        "url": "",
                                        "scopeChain": [],
                                        "this": { "type": "object" },
                                    },
                                ],
                                "reason": "other",
                                "data": null,
                            },
                        }) catch (_) {
                            baml.errors.Io => break,
                        };
                    }
                }
            }
        });
        defer {
            server.stop();
        }

        let origin = baml.url.parse("https://example.test/");
        let opts = root.browser_options.BrowserOptions {
            emulation: root.browser_options.Emulation {
                width: 800,
                height: 600,
                device_scale_factor: 1.0,
            },
            create_target: true,
            instrumentation: root.instrumentation.InstrumentationConfig.none(),
            allow_urls: [root.match_pattern.MatchPattern.from_origin(origin)],
            downloads_directory: "/tmp",
            grant_permissions: [],
            extra_headers: [],
            cookies: [],
            virtual_time_policy: null,
        };
        let chromium = root.chromium.Chromium {
            web_socket_remote_debugger: baml.url.parse(server.url),
            begin_frame_control: false,
            _process: null,
        };
        let blocks = root.instrumentation.BlockRegistry.default();

        let browser = Browser.new(origin, opts, chromium, blocks);
        defer {
            browser.terminate();
        }
        browser.initiate();

        let ev = browser.next_event(baml.time.Duration.from_seconds(5n));
        match (ev) {
            let sc: BrowserEventStateChanged => {
                assert.equal(sc.state.title, "Home");
                assert.equal(sc.state.url.as_str(), "https://example.test/");
                assert.equal(sc.state.screenshot.get().data, b"fakejpeg");
            },
            let err: BrowserEventError => baml.sys.panic(`unexpected error: ${err.error}`),
        }
        assert.equal(browser.crashed(), null)
    }
}
