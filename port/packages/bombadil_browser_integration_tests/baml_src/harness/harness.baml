// Browser integration test harness: concurrency semaphore, trace collector,
// dual-port test server lifecycle, timeout guard, and outcome assertions.
// Port of the harness in `lib/bombadil-browser-integration-tests/tests/integration_tests.rs`.

/// Share of screenshots that may lag behind their state when frames are not
/// controlled, as a screencast frame can arrive too late.
const STALE_SCREENSHOTS_SCREENCAST_MAX: float = 0.1;

/// Limits live Chrome test instances to 4 at once (matching `TEST_SEMAPHORE` in Rust).
const _TEST_SEMAPHORE: root.Semaphore = root.Semaphore.new(4) catch (e) {
    baml.errors.InvalidArgument => baml.sys.panic(e.message),
};

/// Expected outcome of a `BrowserIntegrationTest`: no violations/errors.
class ExpectSuccess {
    implements baml.ToString {
        function to_string(self) -> string {
            "expecting success"
        }
    }
}

/// Expected outcome of a `BrowserIntegrationTest`: an error or violation containing `substring`.
class ExpectError {
    substring: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `expecting an error with substring ${bombadil.render.format_debug_string(self.substring)}`
        }
    }
}

type Expect = ExpectSuccess | ExpectError;

/// A boolean extractor, and the size a screenshot only exceeds when showing
/// the page with the extractor being true.
class ScreenshotCheck {
    extractor: string,
    bytes: int,
}

/// Actual outcome of a test run.
class _OutcomeSuccess {
    implements baml.ToString {
        function to_string(self) -> string {
            "success"
        }
    }
}

class _OutcomeError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `error: ${self.message}`
        }
    }
}

type _Outcome = _OutcomeSuccess | _OutcomeError;

/// Result message sent from the spawned runner task back to `BrowserIntegrationTest.run`.
class _RunnerOk {
    result: bombadil_browser.strategy.TestResult,
    violations_count: int,
}

class _RunnerErr {
    error: bombadil.driver.DriverError,
}

type _RunnerResult = _RunnerOk | _RunnerErr;

/// Chooses Chrome vs `chrome-headless-shell`, honoring `BOMBADIL_TEST_CHROME_VARIANT`.
function chrome_variant(requires_full_browser: bool) -> bombadil_browser.chromium.ChromeVariant
    throws never
{
    if (requires_full_browser) {
        return bombadil_browser.chromium.ChromeVariant.Full;
    }
    let variant: string? = baml.env.get("BOMBADIL_TEST_CHROME_VARIANT") catch (_) {
        baml.errors.Io | baml.errors.ParseError => null,
    };
    match (variant) {
        "headless-shell" => bombadil_browser.chromium.ChromeVariant.HeadlessShell,
        "full" | null => bombadil_browser.chromium.ChromeVariant.Full,
        let other: string => baml.sys.panic(`unknown BOMBADIL_TEST_CHROME_VARIANT: ${other}`),
    }
}

/// Locates `lib/bombadil-browser-integration-tests/tests` relative to the current working directory.
function fixtures_root() -> string throws never {
    let cwd = baml.sys.current_dir() catch (e) {
        baml.errors.Io => baml.sys.panic(`failed to read current_dir: ${e.message}`),
    };
    let candidates = [
        `${cwd}/lib/bombadil-browser-integration-tests/tests`,
        `${cwd}/../lib/bombadil-browser-integration-tests/tests`,
        `${cwd}/../../lib/bombadil-browser-integration-tests/tests`,
        `${cwd}/../../../lib/bombadil-browser-integration-tests/tests`,
    ];
    for (let candidate in candidates) {
        let canonical = baml.fs.canonicalize(candidate) catch (_) {
            baml.errors.Io => continue,
        };
        let has_fixture = baml.fs.exists(`${canonical}/console-error/index.html`) catch (_) {
            baml.errors.Io => false,
        };
        if (has_fixture) {
            return canonical;
        }
    }
    baml.sys.panic(
        `could not locate lib/bombadil-browser-integration-tests/tests from ${cwd}`,
    )
}

/// Trace writer that records property violations, state timestamps, hit coverage
/// block IDs, and optional screenshot freshness checks.
class ViolationsCollectingTraceWriter {
    violations: bombadil.runner.PropertyViolation[],
    state_times: baml.time.Instant[],
    blocks_hit: map<int, bool>,
    screenshot_check: ScreenshotCheck?,
    /// Whether each state's screenshot agrees with the extractor.
    screenshots_fresh: bool[],

    function new(screenshot_check: ScreenshotCheck?) -> ViolationsCollectingTraceWriter
        throws never
    {
        ViolationsCollectingTraceWriter {
            violations: [],
            state_times: [],
            blocks_hit: {},
            screenshot_check: screenshot_check,
            screenshots_fresh: [],
        }
    }

    function snapshot_state_times(self) -> baml.time.Instant[] throws never {
        baml.sync.atomic(self, () -> baml.time.Instant[] { [...self.state_times] })
    }

    function snapshot_violations(self) -> bombadil.runner.PropertyViolation[] throws never {
        baml.sync.atomic(self, () -> bombadil.runner.PropertyViolation[] {
            [...self.violations]
        })
    }

    function snapshot_blocks_hit(self) -> int[] throws never {
        baml.sync.atomic(self, () -> int[] { self.blocks_hit.keys().collect() })
    }

    function snapshot_screenshots_fresh(self) -> bool[] throws never {
        baml.sync.atomic(self, () -> bool[] { [...self.screenshots_fresh] })
    }

    implements bombadil.driver.TraceWriter<
        bombadil_browser.browser.actions.BrowserAction,
        bombadil_browser.browser.actions.BrowserActionTemplate,
        bombadil_browser.browser.state.BrowserState,
    > {
        function write(
            self,
            state: bombadil_browser.browser.state.BrowserState,
            snapshots: bombadil_schema.Snapshot[],
            violations: bombadil.runner.PropertyViolation[],
            actions_available: bombadil.tree.Leaves<
                bombadil_browser.browser.actions.BrowserActionTemplate,
            >,
            action_previous: bombadil.model.Picked<bombadil_browser.browser.actions.BrowserAction>?,
        ) -> void throws bombadil.driver.DriverError {
            let now = baml.time.Instant.now();
            baml.sync.atomic(self, () -> void {
                self.state_times.push(now);
                for (let v in violations) {
                    self.violations.push(v);
                }
            });

            if let check: ScreenshotCheck = self.screenshot_check {
                self._check_screenshot(check, state, snapshots);
            }

            if (action_previous != null) {
                baml.sync.atomic(self, () -> void {
                    for (let id in state.coverage.branches) {
                        self.blocks_hit.set(id, true);
                    }
                });
            }
        }

        function write_error(
            self,
            error: bombadil.model.StepError,
            action: bombadil.model.Picked<bombadil_browser.browser.actions.BrowserAction>?,
        ) -> void {
            return;
        }

        function finish(self) -> void {
            return;
        }
    }

    function _check_screenshot(
        self,
        check: ScreenshotCheck,
        state: bombadil_browser.browser.state.BrowserState,
        snapshots: bombadil_schema.Snapshot[],
    ) -> void throws bombadil.driver.DriverError {
        let snapshot = snapshots.find((s) -> { s.name == check.extractor }) ?? return;
        let expected: bool = match (snapshot.value) {
            let b: bool => b,
            _ => throw bombadil.driver.DriverError.new(
                `extractor ${check.extractor} is not a boolean`,
            ),
        };
        let shot = state.screenshot.get() catch (e) {
            bombadil_browser.browser.state.StateError =>
                throw bombadil.driver.DriverError.new(e.to_string()),
        };
        let shown = shot.data.length() > check.bytes;
        baml.sync.atomic(self, () -> void {
            self.screenshots_fresh.push(shown == expected);
        });
    }
}

/// Fluent builder and runner for a live headless-Chrome integration test.
class BrowserIntegrationTest {
    _seed: int,
    _name: string,
    _expect: Expect,
    _time_limit: baml.time.Duration?,
    _state_interval_max: baml.time.Duration?,
    _specification: string?,
    _grant_permissions: string[],
    _extra_headers: (string, bombadil_browser.header.HeaderValue)[],
    _cookies: bombadil_browser.cookie.BrowserCookie[],
    _allow_urls: bombadil_browser.match_pattern.MatchPattern[]?,
    _file_origin: bool,
    _blocks_hit_expected: bool,
    _instrumentation: bombadil_browser.instrumentation.InstrumentationConfig,
    _requires_full_browser: bool,
    _screenshot_check: ScreenshotCheck?,
    _block_table_expected: baml.json.json[],
    _virtual_time_policy: bombadil_browser.browser_options.VirtualTimePolicy?,

    function new(name: string) -> BrowserIntegrationTest throws never {
        BrowserIntegrationTest {
            _seed: baml.random.SystemRandom.get().random_int(),
            _name: name,
            _expect: ExpectSuccess {},
            _time_limit: null,
            _state_interval_max: null,
            _specification: null,
            _grant_permissions: ["local-network-access", "local-network", "loopback-network"],
            _extra_headers: [],
            _cookies: [],
            _allow_urls: null,
            _file_origin: false,
            _blocks_hit_expected: false,
            _instrumentation: bombadil_browser.instrumentation.InstrumentationConfig.default(),
            _requires_full_browser: false,
            _screenshot_check: null,
            _block_table_expected: [],
            _virtual_time_policy: bombadil_browser.browser_options.VirtualTimePolicy.Advance,
        }
    }

    function seed(self, seed: int) -> BrowserIntegrationTest throws never {
        self._seed = seed;
        self
    }

    function expect_error(self, substring: string) -> BrowserIntegrationTest throws never {
        self._expect = ExpectError {
            substring: substring,
        };
        self
    }

    /// Fail unless some state after an action records a block as run.
    function expect_blocks_hit(self) -> BrowserIntegrationTest throws never {
        self._blocks_hit_expected = true;
        self
    }

    function instrumentation(
        self,
        config: bombadil_browser.instrumentation.InstrumentationConfig,
    ) -> BrowserIntegrationTest throws never {
        self._instrumentation = config;
        self
    }

    function expect_block_table(self, blocks: baml.json.json[]) -> BrowserIntegrationTest
        throws never
    {
        self._block_table_expected = blocks;
        self
    }

    function time_limit(self, duration: baml.time.Duration) -> BrowserIntegrationTest throws never {
        self._time_limit = duration;
        self
    }

    /// Fail if no state is captured within this interval, including up to the end of the test.
    function state_interval_max(self, interval: baml.time.Duration) -> BrowserIntegrationTest
        throws never
    {
        self._state_interval_max = interval;
        self
    }

    function specification(self, specification: string) -> BrowserIntegrationTest throws never {
        self._specification = specification;
        self
    }

    function expect_fresh_screenshots(self, extractor: string, bytes: int) -> BrowserIntegrationTest
        throws never
    {
        self._screenshot_check = ScreenshotCheck {
            extractor: extractor,
            bytes: bytes,
        };
        self
    }

    /// Run with full Chrome/Chromium rather than chrome-headless-shell.
    function requires_full_browser(self) -> BrowserIntegrationTest throws never {
        self._requires_full_browser = true;
        self
    }

    function grant_permissions(self, permissions: string[]) -> BrowserIntegrationTest throws never {
        self._grant_permissions = permissions;
        self
    }

    function extra_headers(self, headers: map<string, string>) -> BrowserIntegrationTest
        throws never
    {
        self._extra_headers = headers.keys().collect().map((name) -> {
            let val = headers[name];
            (name, bombadil_browser.header.HeaderValue.new(name, val))
        });
        self
    }

    function cookies(
        self,
        cookies: bombadil_browser.cookie.BrowserCookie[],
    ) -> BrowserIntegrationTest throws never {
        self._cookies = cookies;
        self
    }

    function allow_urls(
        self,
        allow_urls: bombadil_browser.match_pattern.MatchPattern[],
    ) -> BrowserIntegrationTest throws never {
        self._allow_urls = allow_urls;
        self
    }

    /// Start at `file://{test_dir}/{name}/index.html` instead of over HTTP.
    function file_origin(self) -> BrowserIntegrationTest throws never {
        self._file_origin = true;
        self
    }

    function virtual_time_policy(
        self,
        policy: bombadil_browser.browser_options.VirtualTimePolicy?,
    ) -> BrowserIntegrationTest throws never {
        self._virtual_time_policy = policy;
        self
    }

    function fixture_directory(name: string) -> string throws never {
        `${fixtures_root()}/${name}`
    }

    /// Executes this browser integration test end-to-end against live headless Chrome.
    function run(self) -> void throws never {
        let guard = _TEST_SEMAPHORE.acquire();
        defer {
            guard.release();
        }
        log.info(`starting browser test: ${self._name}`);
        let test_dir = fixtures_root();
        let server = DualTestServer.start(test_dir) catch (e) {
            baml.errors.Io => baml.sys.panic(`failed to start dual test server: ${e.message}`),
        };
        defer {
            server.stop();
        }

        let origin = _resolve_origin(self._file_origin, self._name, server.port);
        let (let spec, let spec_temp_dir) = _prepare_specification(self._specification);
        defer {
            if let dir: string = spec_temp_dir {
                baml.fs.remove_dir_all(dir) catch (_) {
                    baml.errors.Io => {},
                };
            }
        }

        let downloads_dir = baml.fs.make_temp_dir("bombadil-downloads-") catch (e) {
            baml.errors.Io | baml.errors.InvalidArgument =>
                baml.sys.panic(`failed creating downloads temp dir: ${e.to_string()}`),
        };
        defer {
            baml.fs.remove_dir_all(downloads_dir) catch (_) {
                baml.errors.Io => {},
            };
        }

        let allow_urls = self._allow_urls
            ?? [
                bombadil_browser.match_pattern.MatchPattern.from_origin(origin) catch (e) {
                    bombadil_browser.match_pattern.MatchPatternError =>
                        baml.sys.panic(`MatchPattern.from_origin failed: ${e}`),
                },
            ];
        let browser_options = _build_browser_options(self, allow_urls, downloads_dir);
        let debugger_options = _build_debugger_options(self._requires_full_browser);

        let test_start = baml.time.Instant.now();
        let deadline = match (self._time_limit) {
            let limit: baml.time.Duration => test_start + limit,
            null => null,
        };
        let trace_writer = ViolationsCollectingTraceWriter.new(self._screenshot_check);
        let strategy = bombadil_browser.strategy.TestStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = _seed_to_bytes(self._seed)),
            test_start: bombadil_schema.Time.from_system_time(test_start),
            deadline: deadline,
            mode: bombadil_browser.strategy.TestModeRandomWalk {},
            exit_on_violation: true,
            violations_count: 0,
            allow_urls: allow_urls,
            quiet: false,
        };
        let (let blocks, let new_blocks) =
            bombadil_browser.instrumentation.BlockRegistry.with_channel(null);

        let run_result = _launch_with_timeout(
            origin,
            spec,
            browser_options,
            debugger_options,
            blocks,
            trace_writer,
            strategy,
            self._time_limit,
        );

        let test_end = baml.time.Instant.now();
        let outcome = _evaluate_outcome(
            run_result,
            test_start,
            test_end,
            self._state_interval_max,
            trace_writer,
        );

        _verify_blocks_hit(blocks, trace_writer, self._blocks_hit_expected);
        if (self._screenshot_check != null) {
            _verify_screenshots(trace_writer, self._requires_full_browser);
        }
        if (self._block_table_expected) {
            _verify_block_table(blocks, new_blocks, self._block_table_expected);
        }

        log.info(`checking outcome for ${self._name}`);
        _assert_outcome(outcome, self._expect, self._seed);
    }
}

function _resolve_origin(file_origin: bool, name: string, port: int) -> baml.url.Url throws never {
    if (file_origin) {
        let index_path = `${BrowserIntegrationTest.fixture_directory(name)}/index.html`;
        baml.url.from_file_path(index_path) catch (e) {
            baml.url.Error => baml.sys.panic(`from_file_path(${index_path}) failed: ${e}`),
        }
    } else {
        baml.url.parse(`http://localhost:${port}/${name}`) catch (e) {
            baml.url.Error => baml.sys.panic(`url.parse failed: ${e}`),
        }
    }
}

function _prepare_specification(
    source: string?,
) -> (bombadil.specification.verifier.Specification, string?) throws never {
    match (source) {
        let code: string => {
            let dir = baml.fs.make_temp_dir("bombadil-spec-") catch (e) {
                baml.errors.Io | baml.errors.InvalidArgument =>
                    baml.sys.panic(`failed creating spec temp dir: ${e.to_string()}`),
            };
            let path = `${dir}/spec.ts`;
            baml.fs.write(path, code) catch (e) {
                baml.errors.Io => baml.sys.panic(`failed writing spec file: ${e.message}`),
            };
            (bombadil.specification.verifier.Specification.new(path), dir)
        },
        null => (
            bombadil.specification.verifier.Specification.new(
                "@antithesishq/bombadil/browser/defaults",
            ),
            null,
        ),
    }
}

function _build_browser_options(
    cfg: BrowserIntegrationTest,
    allow_urls: bombadil_browser.match_pattern.MatchPattern[],
    downloads_dir: string,
) -> bombadil_browser.browser_options.BrowserOptions throws never {
    // The screenshot check needs the page's clock to be the real one.
    let vtp = if (cfg._screenshot_check == null) {
        cfg._virtual_time_policy
    } else {
        null
    };
    bombadil_browser.browser_options.BrowserOptions {
        create_target: true,
        emulation: bombadil_browser.browser_options.Emulation {
            width: 800,
            height: 600,
            device_scale_factor: 1.0,
        },
        instrumentation: cfg._instrumentation,
        allow_urls: allow_urls,
        downloads_directory: downloads_dir,
        grant_permissions: cfg._grant_permissions,
        extra_headers: cfg._extra_headers,
        cookies: cfg._cookies,
        virtual_time_policy: vtp,
    }
}

function _build_debugger_options(
    requires_full_browser: bool,
) -> bombadil_browser.driver.DebuggerOptions throws never {
    let executable = bombadil_browser.chromium.executable(chrome_variant(
        requires_full_browser,
    )) catch (e) {
        bombadil_browser.chromium.LocateError =>
            baml.sys.panic(`failed to locate chrome executable: ${e}`),
    };
    bombadil_browser.driver.DebuggerOptionsManaged {
        launch_options: bombadil_browser.chromium.LaunchOptions {
            executable: executable,
            headless: true,
            no_sandbox: true,
        },
    }
}

function _launch_with_timeout(
    origin: baml.url.Url,
    specification: bombadil.specification.verifier.Specification,
    browser_options: bombadil_browser.browser_options.BrowserOptions,
    debugger_options: bombadil_browser.driver.DebuggerOptions,
    blocks: bombadil_browser.instrumentation.BlockRegistry,
    trace_writer: ViolationsCollectingTraceWriter,
    strategy: bombadil_browser.strategy.TestStrategy,
    time_limit: baml.time.Duration?,
) -> _RunnerResult throws never {
    let timeout = _infrastructure_timeout(time_limit);
    let interrupted = bombadil.driver.AtomicBool.new(false);
    let result_ch: baml.sync.Channel<_RunnerResult> = baml.sync.Channel.bounded(1) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let worker = spawn with baml.spawn.Root.new() {
        let outcome: _RunnerResult = {
            let res = bombadil_browser.runner
                .launch<bombadil_browser.strategy.TestStrategy, ViolationsCollectingTraceWriter>(
                    bombadil.driver.RunId.default(),
                    origin,
                    specification,
                    browser_options,
                    debugger_options,
                    blocks,
                    trace_writer,
                    null,
                    interrupted,
                    strategy,
                );
            _RunnerOk {
                result: res,
                violations_count: strategy.violations_count,
            }
        } catch (e) {
            bombadil.driver.DriverError => _RunnerErr { error: e },
        };
        result_ch.send(outcome) catch (_) {
            baml.sync.ChannelClosed => {},
        };
    };

    let received = result_ch.recv_timeout(timeout) catch (e) {
        baml.errors.Timeout => {
            interrupted.store(true);
            baml.sys.panic(
                `test infrastructure timeout: test hung for ${timeout.to_seconds()}s`,
            )
        },
        baml.sync.ChannelClosed => baml.sys.panic("runner task exited without result"),
    };
    await worker catch (_) {
        baml.panics.Panic => {},
    };
    received
}

function _infrastructure_timeout(time_limit: baml.time.Duration?) -> baml.time.Duration
    throws never
{
    match (time_limit) {
        null => baml.time.Duration.from_seconds(120n),
        let limit: baml.time.Duration => {
            let doubled = limit * 2;
            let min_timeout = baml.time.Duration.from_seconds(60n);
            if (doubled.to_nanoseconds() > min_timeout.to_nanoseconds()) {
                doubled
            } else {
                min_timeout
            }
        },
    }
}

function _longest_state_interval(
    test_start: baml.time.Instant,
    state_times: baml.time.Instant[],
    test_end: baml.time.Instant,
) -> baml.time.Duration throws never {
    let timeline: baml.time.Instant[] = [test_start, ...state_times, test_end];
    let longest = baml.time.Duration.from_nanoseconds(0n);
    let i = 1;
    while (i < timeline.length()) {
        let delta = timeline[i] - timeline[i - 1];
        if (delta.to_nanoseconds() > longest.to_nanoseconds()) {
            longest = delta;
        }
        i += 1;
    }
    longest
}

function _evaluate_outcome(
    run_result: _RunnerResult,
    test_start: baml.time.Instant,
    test_end: baml.time.Instant,
    state_interval_max: baml.time.Duration?,
    trace_writer: ViolationsCollectingTraceWriter,
) -> _Outcome throws never {
    let longest =
        _longest_state_interval(test_start, trace_writer.snapshot_state_times(), test_end);
    match (run_result) {
        let err: _RunnerErr => _OutcomeError {
            message: err.error.to_string(),
        },
        let ok: _RunnerOk => {
            if (ok.result.exit_reason == bombadil_browser.strategy.ExitReason.Stalled) {
                return _OutcomeError {
                    message: "browser stalled",
                };
            }
            if let max_interval: baml.time.Duration = state_interval_max {
                if (longest.to_nanoseconds() > max_interval.to_nanoseconds()) {
                    return _OutcomeError {
                        message: `no new state for ${longest.to_milliseconds()}ms, the browser likely stalled`,
                    };
                }
            }
            if (ok.violations_count == 0) {
                return _OutcomeSuccess {};
            }
            let rendered = _render_violations(trace_writer.snapshot_violations(), test_start);
            _OutcomeError {
                message: `violations:\n\n${rendered}`,
            }
        },
    }
}

function _render_violations(
    violations: bombadil.runner.PropertyViolation[],
    test_start: baml.time.Instant,
) -> string throws never {
    let start_time = bombadil_schema.Time.from_system_time(test_start);
    violations
        .map((violation) -> {
            let markup = bombadil_schema.markup.render_violation(violation.to_schema());
            let rendered = bombadil.styled.markup_to_styled(markup, start_time);
            `${violation.name}:\n${rendered}\n\n`
        })
        .join("")
}

function _verify_blocks_hit(
    blocks: bombadil_browser.instrumentation.BlockRegistry,
    trace_writer: ViolationsCollectingTraceWriter,
    blocks_hit_expected: bool,
) -> void throws never {
    let hit = trace_writer.snapshot_blocks_hit();
    let unregistered = hit.filter((id) -> { !blocks.contains(id) });
    if (unregistered) {
        baml.sys.panic(`blocks hit but not registered: ${unregistered}`);
    }
    if (blocks_hit_expected && !hit) {
        baml.sys.panic("no block hit after an action");
    }
}

function _verify_screenshots(
    trace_writer: ViolationsCollectingTraceWriter,
    requires_full_browser: bool,
) -> void throws never {
    let fresh = trace_writer.snapshot_screenshots_fresh();
    let stale = fresh.filter((ok) -> { !ok }).length();
    let stale_max = match (chrome_variant(requires_full_browser)) {
        bombadil_browser.chromium.ChromeVariant.HeadlessShell => 0.0,
        bombadil_browser.chromium.ChromeVariant.Full => STALE_SCREENSHOTS_SCREENCAST_MAX,
    };
    log.info(`${stale} of ${fresh.length()} screenshots stale`);
    if (fresh.length() <= 10) {
        baml.sys.panic(`too few states: ${fresh.length()}`);
    }
    if (stale * 1.0 > stale_max * (fresh.length() * 1.0)) {
        baml.sys.panic(`${stale} of ${fresh.length()} screenshots are stale`);
    }
}

function _json_int_field(obj: baml.json.json, key: string) -> int throws never {
    match (obj) {
        let m: map<string, baml.json.json> => match (m.get(key)) {
            let n: int => n,
            _ => -1,
        },
        _ => -1,
    }
}

function _verify_block_table(
    blocks: bombadil_browser.instrumentation.BlockRegistry,
    new_blocks: baml.sync.Channel<bombadil_browser.instrumentation.Block>,
    expected: baml.json.json[],
) -> void throws never {
    blocks.close();
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_browser.instrumentation.write_blocks(new_blocks, buf) catch (e) {
        baml.errors.Io => baml.sys.panic(`write_blocks failed: ${e.message}`),
    };
    let text = string.from_utf8(buf.to_bytes()) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`block table UTF-8 error: ${e.message}`),
    };
    let table: baml.json.json[] = text
        .split("\n")
        .filter((line) -> { line.length() > 0 })
        .map((line) -> {
            let parsed = baml.json.parse(line) catch (e) {
                baml.json.ParseError => baml.sys.panic(`invalid block JSON: ${e.message}`),
            };
            match (parsed) {
                let m: map<string, baml.json.json> => {
                    m.delete("id");
                    m
                },
                _ => baml.sys.panic("expected JSON object for block entry"),
            }
        });
    table.sort_by((a, b) -> {
        let la = _json_int_field(a, "line");
        let lb = _json_int_field(b, "line");
        if (la != lb) {
            la.cmp(lb)
        } else {
            _json_int_field(a, "column").cmp(_json_int_field(b, "column"))
        }
    });
    assert.equal(table, expected);
}

function _assert_outcome(outcome: _Outcome, expect: Expect, seed: int) -> void throws never {
    match (outcome) {
        let err: _OutcomeError => match (expect) {
            let exp: ExpectError => {
                if (!err.message.includes(exp.substring)) {
                    baml.sys.panic(
                        `expected error message ${bombadil.render.format_debug_string(exp.substring)} not found in:\n\n${err.message}\n\ntry reproducing by adding .seed(${seed})`,
                    );
                }
            },
            ExpectSuccess => baml.sys.panic(
                `${expect} but got ${err}\n\ntry reproducing by adding .seed(${seed})`,
            ),
        },
        _OutcomeSuccess => match (expect) {
            ExpectSuccess => {},
            ExpectError => baml.sys.panic(
                `${expect} but got ${outcome}\n\ntry reproducing by adding .seed(${seed})`,
            ),
        },
    }
}

/// Expands a 64-bit integer seed into a 32-byte seed for `Xoshiro256PlusPlus`.
function _seed_to_bytes(seed: int) -> uint8array throws never {
    let out = uint8array.zeroes(32) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let mask64 = 0xFFFFFFFFFFFFFFFFn;
    let state: bigint = (seed + 0n) & mask64;
    let word = 0;
    while (word < 4) {
        state = (state + 0x9E3779B97F4A7C15n) & mask64;
        let z = state;
        z = ((z ^ (z >> 30n)) * 0xBF58476D1CE4E5B9n) & mask64;
        z = ((z ^ (z >> 27n)) * 0x94D049BB133111EBn) & mask64;
        z = (z ^ (z >> 31n)) & mask64;
        let b = 0;
        while (b < 8) {
            let shift: bigint = (b * 8) + 0n;
            let byte_val = ((z >> shift) & 0xFFn).to_int() catch (_) {
                baml.errors.InvalidArgument => 0,
            };
            out[word * 8 + b] = byte_val;
            b += 1;
        }
        word += 1;
    }
    out
}
