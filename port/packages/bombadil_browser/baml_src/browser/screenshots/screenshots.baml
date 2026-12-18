// Screenshot capture, headless begin-frame control, and CDP screencast streaming.
// Uses `baml.sync.Channel<float?>.unbounded()` and `baml.sync.Semaphore` (no hand-rolled channels).
// Port of `lib/bombadil-browser/src/browser/screenshots.rs`.

const SCREENSHOT_QUALITY: int = 50;
const SCREENSHOT_FORMAT: root.browser.state.ScreenshotFormat =
    root.browser.state.ScreenshotFormat.Jpeg;

/// Interval between frames driven by the background loop (16ms).
const _FRAME_LOOP_INTERVAL_MS: bigint = 16n;

/// How long to wait for a frame, as for any other CDP command (5s).
const _FRAME_TIMEOUT_SECS: bigint = 5n;

const _SCREENSHOT_CAPTURE_RETRIES: int = 3;

/// Captures a clipped viewport screenshot via `Page.captureScreenshot`.
function screenshot_capture(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    width: int,
    height: int,
) -> root.browser.state.Screenshot throws root.browser.state.StateError {
    let params = cdp_protocol.browser_protocol.page.CaptureScreenshotParams {
        format: root.browser.state.screenshot_format_to_capture(SCREENSHOT_FORMAT),
        quality: SCREENSHOT_QUALITY,
        clip: cdp_protocol.browser_protocol.page.Viewport {
            x: 0.0,
            y: 0.0,
            width: width * 1.0,
            height: height * 1.0,
            scale: 1.0,
        },
        capture_beyond_viewport: false,
        optimize_for_speed: true,
    };
    let result = connection.send(params, session_id = session_id) catch (e) {
        cdp.CdpError => throw root.browser.state.StateError.new(e.to_string()),
    };
    let data = uint8array.from_base64(result.data.as_str()) catch (e) {
        baml.errors.InvalidArgument => throw root.browser.state.StateError.new(
            `screenshot base64 decode failed: ${e.message}`,
        ),
    };
    root.browser.state.Screenshot {
        format: SCREENSHOT_FORMAT,
        data: data,
    }
}

type _PendingBeginFrame = cdp.PendingResponse<
    cdp_protocol.browser_protocol.headless_experimental.BeginFrameParams,
>;

class _InFlightSlot {
    pending: _PendingBeginFrame?,
}

/// Drives frames of a target created with `begin_frame_control` enabled.
///
/// Chrome rejects a `beginFrame` while another is in flight ("Another
/// frame is pending"), so all frames for a target serialize through `_lock`.
/// A frame whose response timed out is still in flight in Chrome, so `_in_flight`
/// holds it until it finishes, and the next frame waits for it.
class FrameControl {
    _connection: cdp.Connection,
    _session_id: cdp_protocol.browser_protocol.target.SessionId,
    _lock: baml.sync.Semaphore,
    _in_flight: _InFlightSlot,
    _pauses: bombadil.driver.AtomicInt,

    function new(
        connection: cdp.Connection,
        session_id: cdp_protocol.browser_protocol.target.SessionId,
    ) -> FrameControl throws never {
        let sem = baml.sync.Semaphore.new(1) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        FrameControl {
            _connection: connection,
            _session_id: session_id,
            _lock: sem,
            _in_flight: _InFlightSlot { pending: null },
            _pauses: bombadil.driver.AtomicInt.new(0),
        }
    }

    function _begin_frame(
        self,
        params: cdp_protocol.browser_protocol.headless_experimental.BeginFrameParams,
    ) -> cdp_protocol.browser_protocol.headless_experimental.BeginFrameReturns
        throws root.browser.state.StateError
    {
        self._lock.with(() -> { self._begin_frame_locked(params) })
    }

    /// Send a frame while holding `_lock`, first waiting for any frame still in flight.
    function _begin_frame_locked(
        self,
        params: cdp_protocol.browser_protocol.headless_experimental.BeginFrameParams,
    ) -> cdp_protocol.browser_protocol.headless_experimental.BeginFrameReturns
        throws root.browser.state.StateError
    {
        let timeout = baml.time.Duration.from_seconds(_FRAME_TIMEOUT_SECS);
        if let previous: _PendingBeginFrame = self._in_flight.pending {
            let timed_out = {
                let res = previous.wait_deadline(baml.time.Instant.now() + timeout);
                res == null
            } catch (_) {
                // An error response or a closed connection also ends the frame.
                cdp.CdpError => false,
            };
            if (timed_out) {
                throw root.browser.state.StateError.new("previous begin frame still pending");
            }
            self._in_flight.pending = null;
        }

        let pending = self._connection.request(params, session_id = self._session_id) catch (e) {
            cdp.CdpError => throw root.browser.state.StateError.new(e.to_string()),
        };
        let result = pending.wait_deadline(baml.time.Instant.now() + timeout) catch (e) {
            cdp.CdpError => throw root.browser.state.StateError.new(e.to_string()),
        };
        if let returns: cdp_protocol.browser_protocol.headless_experimental.BeginFrameReturns = result {
            returns
        } else {
            self._in_flight.pending = pending;
            throw root.browser.state.StateError.new("timed out waiting for begin frame");
        }
    }

    /// Start the background loop, running until `terminated` is set.
    function start_background_loop(self, terminated: bombadil.driver.AtomicBool) -> void
        throws never
    {
        let interval = baml.time.Duration.from_milliseconds(_FRAME_LOOP_INTERVAL_MS);
        let _bg = spawn with baml.spawn.Root.new() {
            while (!terminated.load()) {
                self._request_frame() catch (e) {
                    root.browser.state.StateError => {
                        if (!terminated.load()) {
                            log.debug(`background frame failed: ${e}`);
                        }
                    },
                };
                baml.sys.sleep(interval);
            }
        };
    }

    function _request_frame(self) -> void throws root.browser.state.StateError {
        self._lock.with(() -> void {
            if (self._pauses.load() > 0) {
                return;
            }
            self._begin_frame_locked(
                cdp_protocol.browser_protocol.headless_experimental.BeginFrameParams {},
            );
        });
    }

    /// Run `f` with the background loop paused. Explicit frame requests still go through.
    function paused<T, E>(self, f: () -> T throws E) -> T throws E {
        self._pauses.fetch_add(1);
        defer {
            self._pauses.fetch_add(-1);
        }
        // Wait for any in-flight loop frame to finish.
        self._lock.with(() -> void {
            return;
        });
        f()
    }

    /// Request a single frame without capturing it. Returns whether the frame had "damage".
    function frame(self) -> bool throws root.browser.state.StateError {
        self._begin_frame(
            cdp_protocol.browser_protocol.headless_experimental.BeginFrameParams {},
        ).has_damage
    }

    /// Request a single frame and capture it (if possible).
    function capture(self) -> cdp.Binary? throws root.browser.state.StateError {
        let params = cdp_protocol.browser_protocol.headless_experimental.BeginFrameParams {
            screenshot: cdp_protocol.browser_protocol.headless_experimental.ScreenshotParams {
                format: root.browser.state.screenshot_format_to_headless(SCREENSHOT_FORMAT),
                quality: SCREENSHOT_QUALITY,
                optimize_for_speed: true,
            },
        };
        let result = self._begin_frame(params);
        log.debug(`begin frame: has_damage=${result.has_damage}`);
        result.screenshot_data
    }

    /// Capture a frame and decode it, blocking until done.
    function screenshot(self) -> root.browser.state.Screenshot
        throws root.browser.state.StateError
    {
        let raw_opt =
            self.paused<cdp.Binary?, root.browser.state.StateError>(() -> { self.capture() });
        let raw = raw_opt
            ?? throw root.browser.state.StateError.new("begin frame produced no screenshot");
        let data = uint8array.from_base64(raw.as_str()) catch (e) {
            baml.errors.InvalidArgument => throw root.browser.state.StateError.new(
                `begin frame base64 decode failed: ${e.message}`,
            ),
        };
        root.browser.state.Screenshot {
            format: SCREENSHOT_FORMAT,
            data: data,
        }
    }

    /// Like `screenshot`, but starts the capture on another task and returns at once.
    /// The result is awaited, and a failed capture retried, by whoever first reads it.
    function screenshot_spawn(self) -> root.browser.state.PendingScreenshot throws never {
        let worker = spawn with baml.spawn.Root.new() { self.screenshot() };
        root.browser.state.PendingScreenshot.capturing(() -> root.browser.state.Screenshot {
            let attempt_err: root.browser.state.StateError? = null;
            let got: root.browser.state.Screenshot? = { await worker } catch (e) {
                root.browser.state.StateError => {
                    attempt_err = e;
                    null
                },
                baml.panics.Panic => {
                    attempt_err =
                        root.browser.state.StateError.new("screenshot capture worker panicked");
                    null
                },
            };
            if let s: root.browser.state.Screenshot = got {
                return s;
            }
            let retry = 0;
            while (retry < _SCREENSHOT_CAPTURE_RETRIES) {
                if let err: root.browser.state.StateError = attempt_err {
                    log.warn(`screenshot capture failed, retrying: ${err}`);
                }
                let next: root.browser.state.Screenshot? = self.screenshot() catch (e) {
                    root.browser.state.StateError => {
                        attempt_err = e;
                        null
                    },
                };
                if let s: root.browser.state.Screenshot = next {
                    return s;
                }
                retry += 1;
            }
            throw attempt_err
                ?? root.browser.state.StateError.new("screenshot capture failed after retries");
        })
    }

    implements baml.ToString {
        function to_string(self) -> string {
            `FrameControl { session_id: ${self._session_id} }`
        }
    }
}

/// A decoded screencast frame with its optional Chrome monotonic timestamp (in seconds).
class ScreencastFrame {
    time: float?,
    data: uint8array,
}

/// The newest screencast frame, the time-origin cache, and the active frame-times channel.
class Screencast {
    _latest_frame: ScreencastFrame?,
    _frame_times: baml.sync.Channel<float?>?,
    _time_origin: root.browser.quiescence.TimeOrigin?,

    function default() -> Screencast throws never {
        Screencast {
            _latest_frame: null,
            _frame_times: null,
            _time_origin: null,
        }
    }

    /// Returns the most recently received screencast frame, if any.
    function latest_frame(self) -> ScreencastFrame? throws never {
        baml.sync.atomic(self, () -> ScreencastFrame? { self._latest_frame })
    }

    /// Gets the cached document `TimeOrigin`, if set.
    function time_origin(self) -> root.browser.quiescence.TimeOrigin? throws never {
        baml.sync.atomic(self, () -> root.browser.quiescence.TimeOrigin? {
            self._time_origin
        })
    }

    /// Updates the cached document `TimeOrigin`.
    function set_time_origin(self, origin: root.browser.quiescence.TimeOrigin?) -> void
        throws never
    {
        baml.sync.atomic(self, () -> void {
            self._time_origin = origin;
        });
    }

    /// The time of each frame from now on, sent once the frame is the
    /// latest one, until this is called again.
    function frame_times(self) -> baml.sync.Channel<float?> throws never {
        let ch: baml.sync.Channel<float?> = baml.sync.Channel.unbounded();
        baml.sync.atomic(self, () -> void {
            if let old: baml.sync.Channel<float?> = self._frame_times {
                old.close();
            }
            self._frame_times = ch;
        });
        ch
    }

    function publish(self, frame: ScreencastFrame) -> void throws never {
        let time = frame.time;
        baml.sync.atomic(self, () -> void {
            self._latest_frame = frame;
            if let ch: baml.sync.Channel<float?> = self._frame_times {
                ch.send(time) catch (_) {
                    baml.sync.ChannelClosed => {
                        self._frame_times = null;
                        null
                    },
                };
            }
        });
    }
}

/// Starts a CDP screencast on `session_id` and spawns a listener task publishing frames to `screencast`.
function screencast_start(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    width: int,
    height: int,
    screencast: Screencast,
) -> void throws cdp.CdpError {
    let frames =
        connection.events.subscribe<cdp_protocol.browser_protocol.page.EventScreencastFrame>();
    let params = cdp_protocol.browser_protocol.page.StartScreencastParams {
        format: root.browser.state.screenshot_format_to_screencast(SCREENSHOT_FORMAT),
        quality: SCREENSHOT_QUALITY,
        max_width: width,
        max_height: height,
        every_nth_frame: 1,
        send_last_frame: true,
    };
    connection.send(params, session_id = session_id);

    let _listener = spawn with baml.spawn.Root.new() {
        log.debug("screencast: listener started");
        let err_msg: string? = {
            while (true) {
                let event = frames.next() ?? break;
                log.debug(
                    `screencast: frame received (session_id=${event.session_id}), acking`,
                );
                let decoded = uint8array.from_base64(event.data.as_str()) catch (e) {
                    baml.errors.InvalidArgument => {
                        log.error(
                            `screencast worker failed: screencast base64 decode failed: ${e.message}`,
                        );
                        return;
                    },
                };
                screencast.publish(ScreencastFrame {
                    time: event.metadata.monotonic_timestamp,
                    data: decoded,
                });
                connection.post(
                    cdp_protocol.browser_protocol.page.ScreencastFrameAckParams {
                        session_id: event.session_id,
                    },
                    session_id = session_id,
                );
            }
            log.debug("screencast: listener ended");
            null
        } catch (e) {
            cdp.CdpError => e.to_string(),
            baml.panics.Panic => "screencast worker panicked",
        };
        if let msg: string = err_msg {
            log.error(`screencast worker failed: ${msg}`);
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

testset "screenshots" {
    test "screencast_publishes_latest_frame_and_frame_times_channel" {
        let sc = Screencast.default();
        assert.equal(sc.latest_frame(), null);

        let rx1 = sc.frame_times();
        sc.publish(ScreencastFrame {
            time: 1.5,
            data: b"frame1",
        });
        assert.equal(sc.latest_frame()?.data, b"frame1");
        assert.equal(rx1.try_recv(), 1.5);

        // Replacing the listener closes the previous channel and delivers to the new one.
        let rx2 = sc.frame_times();
        assert.is_true(rx1.is_closed());
        sc.publish(ScreencastFrame {
            time: null,
            data: b"frame2",
        });
        assert.equal(sc.latest_frame()?.data, b"frame2");
        assert.equal(rx2.try_recv(), null)
    }
}
