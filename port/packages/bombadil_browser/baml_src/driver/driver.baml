// Browser driver and active session implementing `bombadil.driver.InterfaceDriver`
// and `bombadil.driver.InterfaceSession`.
// Port of `lib/bombadil-browser/src/driver.rs`.

/// Connect to an externally launched Chrome / Chromium remote debugger.
class DebuggerOptionsExternal {
    remote_debugger: baml.url.Url,
}

/// Launch and manage a Chrome / Chromium subprocess for the duration of the session.
class DebuggerOptionsManaged {
    launch_options: root.chromium.LaunchOptions,
}

/// How `BrowserDriver` obtains a Chrome / Chromium instance for each session.
type DebuggerOptions = DebuggerOptionsExternal | DebuggerOptionsManaged;

/// Spawns `BrowserSession` instances and spec verifiers for fuzz/test runs.
class BrowserDriver {
    origin: baml.url.Url,
    browser_options: root.browser_options.BrowserOptions,
    debugger_options: DebuggerOptions,
    specification_bundle: string,
    /// Shared by all sessions.
    blocks: root.instrumentation.BlockRegistry,

    implements bombadil.driver.InterfaceDriver {
        type Session = BrowserSession;
        type ActionTemplate = root.browser.actions.BrowserActionTemplate;

        function new_session(
            self,
            run_id: bombadil.driver.RunId,
        ) -> (
            BrowserSession,
            bombadil.driver.StepVerifier<root.browser.actions.BrowserActionTemplate>,
        ) throws bombadil.driver.DriverError {
            let verifier = bombadil.specification.verifier
                .new_verifier<root.browser.actions.BrowserActionTemplate>(
                    self.specification_bundle,
                ) catch (e) {
                    bombadil.specification.result.SpecificationError => throw e.to_driver_error(),
                };

            let coverage: BrowserSessionCoverage? = if (
                self.browser_options.instrumentation
                    == root.instrumentation.InstrumentationConfig.none()
            ) {
                null
            } else {
                let offset = antithesis_fuzzer.init_coverage_module(
                    root.instrumentation.EDGE_MAP_SIZE,
                    "bombadil.tsv",
                ) catch (e) {
                    antithesis_fuzzer.AntithesisError =>
                        throw bombadil.driver.DriverError.new(e.to_string()),
                };
                let edges = uint8array.zeroes(root.instrumentation.EDGE_MAP_SIZE) catch (e) {
                    baml.errors.InvalidArgument => baml.sys.panic(e.message),
                };
                BrowserSessionCoverage {
                    edges: edges,
                    coverage_map_offset: offset,
                }
            };

            let chromium = match (self.debugger_options) {
                let ext: DebuggerOptionsExternal => root.chromium.Chromium.connect(
                    ext.remote_debugger,
                ) catch (e) {
                    root.chromium.ChromiumError =>
                        throw bombadil.driver.DriverError.new(e.to_string()),
                },
                let managed: DebuggerOptionsManaged => root.chromium.Chromium.launch(
                    managed.launch_options,
                ) catch (e) {
                    root.chromium.ChromiumError =>
                        throw bombadil.driver.DriverError.new(e.to_string()),
                },
            };

            let browser = {
                let b = root.browser.Browser.new(
                    self.origin,
                    self.browser_options,
                    chromium,
                    self.blocks,
                );
                b.ensure_script_evaluated(self.specification_bundle);
                b.initiate();
                b
            } catch (e) {
                root.browser.BrowserError => {
                    chromium.close();
                    throw bombadil.driver.DriverError.new(e.to_string());
                },
            };

            (
                BrowserSession {
                    _chromium: chromium,
                    coverage: coverage,
                    browser: browser,
                    specification_bundle: self.specification_bundle,
                },
                verifier,
            )
        }
    }
}

/// Edge-coverage bitmap and Antithesis coverage module offset for one session.
class BrowserSessionCoverage {
    edges: uint8array,
    coverage_map_offset: int,

    function record(self, coverage: root.browser.state.Coverage) -> void throws never {
        for (let pair in coverage.edges_new) {
            let index = pair.0;
            let bucket = pair.1;
            if (index < 0 || index >= self.edges.length()) {
                continue;
            }
            if (self.edges[index] == 0) {
                antithesis_fuzzer.notify_coverage(self.coverage_map_offset + index) catch (_) {
                    antithesis_fuzzer.AntithesisError => {},
                };
            }
            if (bucket > self.edges[index]) {
                self.edges[index] = bucket;
            }
        }
        _log_coverage_stats_increment(coverage);
        _log_coverage_stats_total(self.edges);
    }
}

/// Active browser driver session interacting with a live Chrome / Chromium page.
class BrowserSession {
    // Kept alive throughout the session so managed Chromium is terminated on close.
    _chromium: root.chromium.Chromium,
    coverage: BrowserSessionCoverage?,
    browser: root.browser.Browser,
    specification_bundle: string,

    /// A crash fails whatever was using the page, so the crash is the error to report.
    function _crash_or(self, error: bombadil.driver.DriverError) -> bombadil.driver.DriverError
        throws never
    {
        if let crash: string = self.browser.crashed() {
            log.debug(`failed as the page crashed: ${error}`);
            bombadil.driver.DriverError.new(crash)
        } else {
            error
        }
    }

    implements baml.Cleanup {
        function cleanup(self) -> void throws never {
            self.browser.terminate();
            self._chromium.close();
        }
    }

    implements bombadil.driver.InterfaceSession {
        type Action = root.browser.actions.BrowserAction;
        type ActionTemplate = root.browser.actions.BrowserActionTemplate;
        type State = root.browser.state.BrowserState;

        function stall_timeout(self) -> baml.time.Duration {
            baml.time.Duration.from_nanoseconds(
                root.browser.NAVIGATION_TIMEOUT.to_nanoseconds() * 2n,
            )
        }

        function terminate(self) -> void {
            self.browser.terminate();
            self._chromium.close();
        }

        function next_event(
            self,
            timeout: baml.time.Duration,
        ) -> bombadil.driver.DriverEvent<root.browser.state.BrowserState>? {
            let ev: root.browser.BrowserEvent = self.browser.next_event(timeout) catch (_) {
                baml.errors.Timeout => return bombadil.driver.DriverEventTimeout {},
                baml.sync.ChannelClosed => return null,
            };
            match (ev) {
                let sc: root.browser.BrowserEventStateChanged => {
                    if let cov: BrowserSessionCoverage = self.coverage {
                        cov.record(sc.state.coverage);
                    }
                    bombadil.driver.DriverEventStateChanged { state: sc.state }
                },
                let err: root.browser.BrowserEventError => {
                    let message = self.browser.crashed() ?? err.error.to_string();
                    bombadil.driver.DriverEventError {
                        error: bombadil.driver.DriverError.new(message),
                    }
                },
            }
        }

        function apply(
            self,
            action: root.browser.actions.BrowserAction,
            state: root.browser.state.BrowserState,
        ) -> void throws bombadil.driver.DriverError {
            self.browser.apply(action, state) catch (e) {
                root.browser.BrowserError =>
                    throw self._crash_or(bombadil.driver.DriverError.new(e.to_string())),
            };
        }

        function extract_snapshots(
            self,
            state: root.browser.state.BrowserState,
            last_action: root.browser.actions.BrowserAction?,
        ) -> bombadil_schema.Snapshot[] throws bombadil.driver.DriverError {
            {
                let defined = _await_bundle_defined(state) catch (e) {
                    root.browser.state.StateError =>
                        throw bombadil.driver.DriverError.new(`failed to run extractors: ${e}`),
                };
                if (!defined) {
                    log.warn("specification bundle not defined, reevaluating...");
                    state.evaluate_script(self.specification_bundle) catch (e) {
                        root.browser.state.StateError =>
                            throw bombadil.driver.DriverError.new(e.to_string()),
                    };
                }
                _run_extractors(state, last_action)
            } catch (e) {
                bombadil.driver.DriverError => throw self._crash_or(e),
            }
        }

        function state_timestamp(
            self,
            state: root.browser.state.BrowserState,
        ) -> baml.time.Instant {
            state.timestamp
        }
    }
}

class _PartialSnapshot {
    index: int,
    name: string?,
    value: baml.json.json,
    excluded: bool,
}

function _run_extractors(
    state: root.browser.state.BrowserState,
    last_action: root.browser.actions.BrowserAction?,
) -> bombadil_schema.Snapshot[] throws bombadil.driver.DriverError {
    let console_entries = state.console_entries.as_slice().map((entry) -> {
        baml.json.from(entry) catch (e) {
            baml.json.SerializationError => throw bombadil.driver.DriverError.new(e.message),
        }
    });
    let state_partial: baml.json.json = {
        {
            "errors": { "uncaughtExceptions": baml.json.from(state.exceptions) },
            "console": console_entries,
            "navigationHistory": baml.json.from(state.navigation_history),
            "lastAction": baml.json.from(last_action),
            "resources": baml.json.from(state.resources),
            "mediaQueries": baml.json.from(state.media_queries),
        }
    } catch (e) {
        baml.json.SerializationError => throw bombadil.driver.DriverError.new(e.message),
    };

    let partial_snapshots = state.evaluate_function_call<_PartialSnapshot[]>(
        "(state) => __bombadilRequire('@antithesishq/bombadil').runtime.runExtractors({ ...state, document, window })",
        [state_partial],
    ) catch (e) {
        root.browser.state.StateError => throw bombadil.driver.DriverError.new(e.to_string()),
    };

    let time = bombadil_schema.Time.from_system_time(state.timestamp);
    partial_snapshots.map((partial) -> {
        bombadil_schema.Snapshot {
            index: partial.index,
            name: partial.name,
            value: partial.value,
            time: time,
            excluded: partial.excluded,
        }
    })
}

/// Ensure `__bombadilRequire` is available (wait for bundle script to execute
/// after reload/navigation).
function _await_bundle_defined(state: root.browser.state.BrowserState) -> bool
    throws root.browser.state.StateError
{
    let n = 0;
    while (n < 5) {
        let defined = state.evaluate_function_call<bool>(
            "() => typeof globalThis.__bombadilRequire === 'function'",
            [],
        );
        if (defined) {
            return true;
        }
        if (n > 0) {
            baml.sys.sleep(baml.time.Duration.from_milliseconds((200 * n) + 0n));
        }
        n += 1;
    }
    false
}

function _log_coverage_stats_increment(coverage: root.browser.state.Coverage) -> void throws never {
    let added = 0;
    let removed = 0;
    for (let pair in coverage.edges_new) {
        if (pair.1 > 0) {
            added += 1;
        } else {
            removed += 1;
        }
    }
    log.debug(`edge delta: +${added}/-${removed}`);
}

function _log_coverage_stats_total(edges: uint8array) -> void throws never {
    let buckets = [0, 0, 0, 0, 0, 0, 0, 0];
    let hits_total = 0;
    let i = 0;
    let n = edges.length();
    while (i < n) {
        let bucket = edges[i];
        if (bucket > 0 && bucket <= 8) {
            buckets[bucket - 1] += 1;
            hits_total += 1;
        }
        i += 1;
    }
    log.debug(`total hits: ${hits_total}`);
    log.debug(
        `total edges (max bucket): ${buckets[0]} ${buckets[1]} ${buckets[2]} ${buckets[3]} ${buckets[4]} ${buckets[5]} ${buckets[6]} ${buckets[7]}`,
    );
}

// ============================================================================
// Tests
// ============================================================================

testset "driver" {
    test "session_coverage_records_edge_max_buckets" {
        let edges = uint8array.zeroes(16);
        let cov = BrowserSessionCoverage {
            edges: edges,
            coverage_map_offset: 0,
        };
        cov.record(root.browser.state.Coverage {
            edges_new: [(2, 3), (5, 7)],
            branches: [],
        });
        assert.equal(cov.edges[2], 3);
        assert.equal(cov.edges[5], 7);
        // Never decreases existing bucket.
        cov.record(root.browser.state.Coverage {
            edges_new: [(2, 1), (5, 8)],
            branches: [],
        });
        assert.equal(cov.edges[2], 3);
        assert.equal(cov.edges[5], 8)
    }
}
