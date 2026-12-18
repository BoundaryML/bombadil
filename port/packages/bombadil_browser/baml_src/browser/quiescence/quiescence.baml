// Browser quiescence detection via `requestAnimationFrame` + screencast timestamps
// or explicit headless frame-control settling.
// Port of `lib/bombadil-browser/src/browser/quiescence.rs`.

/// Error raised when waiting for quiescence fails.
class QuiescenceError {
    message: string,

    function new(message: string) -> QuiescenceError throws never {
        QuiescenceError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

class QuiescedState {
    elapsed: baml.time.Duration,
    has_frame: bool,
}

class QuiescedOk {
    state: QuiescedState,
}

class QuiescedErr {
    error: QuiescenceError,
}

type QuiescedOutcome = QuiescedOk | QuiescedErr;

/// Where a document's `performance.now()` clock starts on Chrome's monotonic
/// clock, the one screencast frames are stamped with.
class TimeOrigin {
    /// The document's `performance.timeOrigin`, identifying the document.
    epoch_millis: float,
    monotonic_seconds: float,
}

/// How long to wait for a frame (40ms), as an action without a visible effect produces none.
const FRAME_WAIT_MS: bigint = 40n;

/// Slack when comparing a frame time to the reference, as page clocks are
/// coarsened to 100 microseconds.
const TOLERANCE_SECONDS: float = 0.001;

/// Upper bound on frames driven while settling, as pages with continuous
/// animations never stop producing damage.
const SETTLE_FRAMES_MAX: int = 3;

const RAF_EXPRESSION: string = "new Promise((resolve) => requestAnimationFrame((time) => resolve([time, performance.timeOrigin])))";

const _FALLBACK_LOGGED: bombadil.driver.AtomicBool = bombadil.driver.AtomicBool.new(false);

/// Await the next quiesced browser state. This tries to be as fast as
/// possible and only await pending work in the JS event queue, and
/// the subsequent rendered frame.
function next_state(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    frame_control: root.browser.screenshots.FrameControl?,
    screencast: root.browser.screenshots.Screencast,
    page_clock_virtual: bool,
    on_quiesced: (QuiescedOutcome) -> void throws never,
) -> void throws never {
    if let fc: root.browser.screenshots.FrameControl = frame_control {
        _next_state_frame_control(fc, on_quiesced);
        return;
    }

    let start = baml.time.Instant.now();
    let frames_rx = screencast.frame_times();

    let _worker = spawn with baml.spawn.Root.new() {
        let outcome: QuiescedOutcome = {
            let raf_pair = _evaluate<(float, float)>(connection, session_id, RAF_EXPRESSION);
            let raf_millis = raf_pair.0;
            let origin_epoch_millis = raf_pair.1;

            // Under virtual time the page's clock runs ahead of Chrome's.
            let reference: float? = if (page_clock_virtual) {
                null
            } else {
                match (
                    _time_origin_monotonic(connection, session_id, screencast, origin_epoch_millis)
                ) {
                    let origin: float => origin + raf_millis / 1000.0,
                    null => null,
                }
            };

            let frames_before = frames_rx.len();
            let deadline =
                baml.time.Instant.now() + baml.time.Duration.from_milliseconds(FRAME_WAIT_MS);
            let has_frame = frame_arrives(() -> float? {
                let remaining = deadline - baml.time.Instant.now();
                if (remaining.to_nanoseconds() <= 0n) {
                    return null;
                }
                let received_ok = true;
                let frame: float? = frames_rx.recv_timeout(remaining) catch (_) {
                    baml.errors.Timeout | baml.sync.ChannelClosed => {
                        received_ok = false;
                        null
                    },
                };
                if (!received_ok) {
                    return null;
                }
                let before = frames_before > 0;
                if (frames_before > 0) {
                    frames_before -= 1;
                }
                seconds_after(reference, frame, before)
            });

            QuiescedOk {
                state: QuiescedState {
                    elapsed: start.elapsed(),
                    has_frame: has_frame,
                },
            }
        } catch (e) {
            QuiescenceError => QuiescedErr { error: e },
        };
        on_quiesced(outcome);
    };
}

function _evaluate<T>(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    expression: string,
) -> T throws QuiescenceError {
    let params = cdp_protocol.js_protocol.runtime.EvaluateParams {
        await_promise: true,
        return_by_value: true,
        timeout: 50.0,
        expression: expression,
    };
    let result = connection.send(params, session_id = session_id) catch (e) {
        cdp.CdpError => throw QuiescenceError.new(e.to_string()),
    };
    if let exc_details: cdp_protocol.js_protocol.runtime.ExceptionDetails = result.exception_details {
        let exc = root.browser.state.Exception.from_exception_details(exc_details, null);
        throw QuiescenceError.new(`quiescence timer evaluation failed: ${exc.text}`);
    }
    if (result.result.value == null) {
        throw QuiescenceError.new("quiescence timer evaluation returned no value");
    }
    baml.json.to<T>(result.result.value) catch (e) {
        baml.json.DecodeError =>
            throw QuiescenceError.new(`parsing quiescence timer evaluation result: ${e.message}`),
    }
}

/// Seconds from the reference until the frame, or without both times, whether
/// the frame arrived before the reference was taken, which lets a frame
/// rendered before the action through.
function seconds_after(reference: float?, frame: float?, arrived_before: bool) -> float
    throws never
{
    if (reference != null && frame != null) {
        return frame - reference;
    }
    if (!_FALLBACK_LOGGED.swap(true)) {
        log.debug(
            "no monotonic time for screencast frames, going by their arrival",
        );
    }
    if (arrived_before) {
        -1.0 / 0.0
    } else {
        0.0
    }
}

/// The document's time origin in seconds on Chrome's monotonic clock, read once per document.
function _time_origin_monotonic(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    screencast: root.browser.screenshots.Screencast,
    epoch_millis: float,
) -> float? throws never {
    if let cached: TimeOrigin = screencast.time_origin() {
        if (cached.epoch_millis == epoch_millis) {
            return cached.monotonic_seconds;
        }
    }

    let read_res: float? = {
        let metrics_res = connection.send(
            cdp_protocol.browser_protocol.performance.GetMetricsParams {},
            session_id = session_id,
        ) catch (e) {
            cdp.CdpError => throw QuiescenceError.new(e.to_string()),
        };
        let nav_metric = metrics_res.metrics.find((m) -> {
            m.name == "NavigationStart" && m.value > 0.0
        }) ?? throw QuiescenceError.new("no NavigationStart metric");
        // The metric is not tied to a document, so check that the page did not navigate in the meantime.
        let epoch_after = _evaluate<float>(connection, session_id, "performance.timeOrigin");
        if (epoch_after != epoch_millis) {
            throw QuiescenceError.new("document changed");
        }
        nav_metric.value
    } catch (e) {
        QuiescenceError => {
            log.debug(`failed reading time origin: ${e}`);
            null
        },
    };

    if let monotonic: float = read_res {
        screencast.set_time_origin(TimeOrigin {
            epoch_millis: epoch_millis,
            monotonic_seconds: monotonic,
        });
        return monotonic;
    }
    null
}

/// Whether a frame from the reference or later arrives, given frames in
/// seconds after the reference until `next` returns `null`.
function frame_arrives(next: () -> float? throws never) -> bool throws never {
    while (true) {
        let seconds = next() ?? return false;
        if (seconds >= -TOLERANCE_SECONDS) {
            return true;
        }
    }
}

/// Drive frames until one has no damage, i.e. rendering has settled.
function _settle(frame_control: root.browser.screenshots.FrameControl) -> void
    throws root.browser.state.StateError
{
    let frames = 1;
    while (frames <= SETTLE_FRAMES_MAX) {
        if (!frame_control.frame()) {
            log.debug(`settled after ${frames} frame(s)`);
            return;
        }
        frames += 1;
    }
    log.debug(
        `not settled after ${SETTLE_FRAMES_MAX} frames, capturing anyway`,
    );
}

function _next_state_frame_control(
    frame_control: root.browser.screenshots.FrameControl,
    on_quiesced: (QuiescedOutcome) -> void throws never,
) -> void throws never {
    let start = baml.time.Instant.now();
    let _worker = spawn with baml.spawn.Root.new() {
        // In the case we can't produce a new frame, we still report quiescence to keep going.
        frame_control.paused<void, never>(() -> void {
            _settle(frame_control) catch (e) {
                root.browser.state.StateError => {
                    log.error(`begin frame failed: ${e}`);
                },
            };
        });
        on_quiesced(QuiescedOk {
            state: QuiescedState {
                elapsed: start.elapsed(),
                has_frame: false,
            },
        });
    };
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/browser/quiescence.rs)
// ============================================================================

testset "quiescence" {
    test "arrives_with_first_fresh_frame" {
        hegel_test.hegel(
            (tc) -> {
                let frames = tc.draw(hegel_test.lists(hegel_test.floats(-1.0, 1.0), 0, 16));
                let cursor = 0;
                let arrives = frame_arrives(() -> float? {
                    let v = frames.at(cursor) ?? return null;
                    cursor += 1;
                    v
                });
                let fresh_idx: int? = null;
                let i = 0;
                while (i < frames.length()) {
                    if (frames[i] >= -TOLERANCE_SECONDS) {
                        fresh_idx = i;
                        break;
                    }
                    i += 1;
                }
                assert.equal(arrives, fresh_idx != null);
                let expected_read = match (fresh_idx) {
                    let idx: int => idx + 1,
                    null => frames.length(),
                };
                assert.equal(cursor, expected_read);
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "seconds_after_handles_monotonic_and_fallback" {
        assert.approx_equal(seconds_after(10.0, 10.02, false), 0.02, 1e-12);
        assert.equal(seconds_after(null, null, false), 0.0);
        assert.is_true(seconds_after(null, null, true) < -1e30)
    }
}
