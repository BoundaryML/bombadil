// Dedicated worker animation-frame shim for headless frame control.
// Port of `lib/bombadil-browser/src/browser/workers.rs`.

/// Under frame control, a dedicated worker that calls `requestAnimationFrame`
/// makes Chrome wait on the worker's frame sink forever, so that no
/// `beginFrame` completes again. Timers don't involve the compositor, and the
/// short delay keeps worker rendering from lagging behind our frames.
const ANIMATION_FRAME_SHIM: string = `
    self.requestAnimationFrame = (callback) =>
      setTimeout(() => callback(performance.now()), 1);
    self.cancelAnimationFrame = (id) => clearTimeout(id);
`;

/// Install the shim in every dedicated worker of the page, before any of the
/// worker's own scripts run.
function shim_animation_frames(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
) -> void throws cdp.CdpError {
    let attached =
        connection.events.subscribe<cdp_protocol.browser_protocol.target.EventAttachedToTarget>();
    _auto_attach(connection, session_id);

    let _worker = spawn with baml.spawn.Root.new() {
        let err: cdp.CdpError? = {
            while (true) {
                let ev = attached.next() ?? break;
                if (ev.target_info.type_ != "worker") {
                    continue;
                }
                // The worker may already be gone, which is not an error.
                _shim(connection, ev.session_id) catch (e) {
                    cdp.CdpError => {
                        log.debug(`failed to shim worker ${ev.target_info.url}: ${e}`);
                    },
                };
            }
            null
        } catch (e) {
            cdp.CdpError => e,
        };
        if let e: cdp.CdpError = err {
            log.error(`worker shim listener failed: ${e}`);
        }
    };
}

/// Workers are held at start until `_shim` has run and resumes them.
function _auto_attach(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
) -> void throws cdp.CdpError {
    let params = cdp_protocol.browser_protocol.target.SetAutoAttachParams {
        auto_attach: true,
        wait_for_debugger_on_start: true,
        flatten: true,
        filter: [
            cdp_protocol.browser_protocol.target.FilterEntry {
                exclude: false,
                type_: "worker",
            },
            cdp_protocol.browser_protocol.target.FilterEntry {
                exclude: true,
                type_: null,
            },
        ],
    };
    connection.send(params, session_id = session_id);
}

function _shim(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
) -> void throws cdp.CdpError {
    let err: cdp.CdpError? = {
        let eval_params = cdp_protocol.js_protocol.runtime.EvaluateParams {
            expression: ANIMATION_FRAME_SHIM,
        };
        connection.send(eval_params, session_id = session_id);
        // Workers can start workers of their own.
        _auto_attach(connection, session_id);
        null
    } catch (e) {
        cdp.CdpError => e,
    };
    // Always resume, or the worker never starts.
    connection.post(
        cdp_protocol.js_protocol.runtime.RunIfWaitingForDebuggerParams {},
        session_id = session_id,
    );
    if let e: cdp.CdpError = err {
        throw e;
    }
}

// ============================================================================
// Tests
// ============================================================================

testset "workers" {
    test "shim_animation_frames_evaluates_and_resumes_attached_worker" {
        let seen_methods = baml.sync.Channel.unbounded<string>();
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
                seen_methods.send(method) catch (_) {
                    baml.sync.ChannelClosed => {},
                };
                if (id != null) {
                    let reply: baml.json.json = match (method) {
                        "Runtime.evaluate" =>
                            ({ "id": id, "result": { "result": { "type": "undefined" } } }),
                        _ => ({ "id": id, "result": empty_res }),
                    };
                    ws.send_json(reply) catch (_) {
                        baml.errors.Io => break,
                    };
                }
                if (method == "Target.setAutoAttach" && obj.get("sessionId") == "page-session") {
                    ws.send_json({
                        "method": "Target.attachedToTarget",
                        "params": {
                            "sessionId": "worker-session",
                            "targetInfo": {
                                "targetId": "w1",
                                "type": "worker",
                                "title": "",
                                "url": "https://example.com/worker.js",
                                "attached": true,
                                "canAccessOpener": false,
                            },
                            "waitingForDebugger": true,
                        },
                    }) catch (_) {
                        baml.errors.Io => break,
                    };
                }
                if (method == "Runtime.runIfWaitingForDebugger") {
                    break;
                }
            }
        });
        defer {
            server.stop();
        }

        let conn = cdp.Connection.connect(server.url);
        defer {
            conn.close();
        }

        shim_animation_frames(conn, "page-session");
        let methods: string[] = [];
        let i = 0;
        while (i < 4) {
            let m = seen_methods.recv_timeout(baml.time.Duration.from_seconds(2n));
            methods.push(m);
            i += 1;
        }
        assert.equal(methods, [
            "Target.setAutoAttach",
            "Runtime.evaluate",
            "Target.setAutoAttach",
            "Runtime.runIfWaitingForDebugger",
        ])
    }
}
