// `bombadil browser`: test, test-external, fuzz, shrink, inspect for web UIs.
// Port of `lib/bombadil-cli/src/browser.rs`.

const DEFAULT_WIDTH: int = 1024;
const DEFAULT_HEIGHT: int = 768;
const DEFAULT_DEVICE_SCALE_FACTOR: float = 1.0;

const TEST_EXAMPLES: string = "Examples:\n  # Test a website using the default specification\n  bombadil browser test https://example.com\n\n  # Use a custom specification and stop at the first violation\n  bombadil browser test --exit-on-violation https://example.com spec.ts\n\n  # Run headless for five minutes\n  bombadil browser test --headless --time-limit 5m https://example.com\n\n  # Grant specific Chrome permissions\n  bombadil browser test --chrome-grant-permissions geolocation,notifications https://example.com\n\n  # Speed up a timer-heavy app by automatically advancing virtual time in Chrome\n  bombadil browser test --chrome-virtual-time-policy Advance https://example.com\n\n  # Reproduce a test run (best-effort, fails on divergence)\n  bombadil browser test --reproduce my-test https://example.com\n";

const TEST_EXTERNAL_EXAMPLES: string = "Examples:\n  # Start Chromium (or an Electron app) with remote debugging enabled, and launch a test against the existing open target\n  chromium --remote-debugging-port=9222 https://example.com\n  bombadil browser test-external --remote-debugger http://localhost:9222 https://example.com\n";

const SHRINK_EXAMPLES: string = "Examples:\n  # Shrink the trace in `my-test`, which violates a single property\n  bombadil browser shrink --headless --trace my-test https://example.com\n\n  # Shrink for a specific property, using four parallel browsers\n  bombadil browser shrink --headless --trace my-test --property noErrors --parallelism 4 https://example.com spec.ts\n";

const INSPECT_EXAMPLES: string = "Examples:\n  # Inspect the trace file named `my-test`\n  bombadil browser inspect my-test\n\n  # Serve on another port, without trying to open a browser\n  bombadil browser inspect --port 8080 --no-open my-test\n";

const _HTTP_TOKEN_SYMBOLS: string = "!#$%&'*+-.^_`|~";

class BrowserCliError {
    message: string,

    function new(message: string) -> BrowserCliError throws never {
        BrowserCliError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// RNG delegating to Antithesis's deterministic PRNG (or system entropy outside guest).
class AntithesisRng {
    implements baml.random.Rng {
        function random(self, bytes: int) -> uint8array throws never {
            antithesis_fuzzer.random_bytes(bytes) catch (_) {
                antithesis_fuzzer.AntithesisError => baml.random.SystemRandom {}.random(bytes),
            }
        }
    }
}

enum ChromeVariant {
    Full,
    HeadlessShell,
}

function _to_locator_variant(variant: ChromeVariant) -> bombadil_browser.chromium.ChromeVariant
    throws never
{
    match (variant) {
        ChromeVariant.Full => bombadil_browser.chromium.ChromeVariant.Full,
        ChromeVariant.HeadlessShell => bombadil_browser.chromium.ChromeVariant.HeadlessShell,
    }
}

class Origin {
    url: baml.url.Url,

    function parse(raw: string) -> Origin throws BrowserCliError {
        if let url: baml.url.Url = baml.url.try_parse(raw) {
            return Origin { url: url };
        }
        let abs = baml.path.absolute(raw) catch (e) {
            baml.errors.Io => throw BrowserCliError.new(`invalid path '${raw}': ${e.message}`),
        };
        let url = baml.url.from_file_path(abs) catch (e) {
            baml.url.Error =>
                throw BrowserCliError.new(`invalid origin '${raw}': ${e.to_string()}`),
        };
        Origin { url: url }
    }
}

class TargetOptions {
    origin: Origin,
    specification_file: string?,
    width: int,
    height: int,
    device_scale_factor: float,
    instrument_javascript: bombadil_browser.instrumentation.InstrumentationConfig,
    chrome_grant_permissions: string,
    chrome_virtual_time_policy: bombadil_browser.browser_options.VirtualTimePolicy?,
    headers: stdx.secret.Secret[],
    cookies: stdx.secret.Secret[],
    allow_urls: bombadil_browser.match_pattern.MatchPattern[],
}

class RunSharedOptions {
    target: TargetOptions,
    output_path: string?,
    output_path_overwrite: bool,
    coverage_symbols_path: string?,
    action_templates: root.action_templates.ActionTemplatesOptions,
    coverage_components: string[]?,
    exit_on_violation: bool,
}

class TestOptions {
    time_limit: baml.time.Duration?,
    reproduce: string?,
}

class ManagedBrowserOptions {
    headless: bool,
    no_sandbox: bool,
    chrome_variant: ChromeVariant,

    function debugger_options(self) -> bombadil_browser.driver.DebuggerOptions
        throws BrowserCliError
    {
        let exe = bombadil_browser.chromium.executable(_to_locator_variant(
            self.chrome_variant,
        )) catch (e) {
            let le: bombadil_browser.chromium.LocateError =>
                throw BrowserCliError.new(le.to_string()),
        };
        bombadil_browser.driver.DebuggerOptionsManaged {
            launch_options: bombadil_browser.chromium.LaunchOptions {
                executable: exe,
                // chrome-headless-shell has no headed mode.
                headless: self.headless || self.chrome_variant == ChromeVariant.HeadlessShell,
                no_sandbox: self.no_sandbox,
            },
        }
    }

    function reproduce_args(self) -> string[] throws never {
        let args: string[] = [];
        if (self.headless) {
            args.push("--headless");
        }
        if (self.no_sandbox) {
            args.push("--no-sandbox");
        }
        if (self.chrome_variant == ChromeVariant.HeadlessShell) {
            args.push("--chrome-variant=headless-shell");
        }
        args
    }
}

class FuzzOptions {
    swarm: bool,
    parallelism: int,
    time_limit_fuzz: baml.time.Duration,
    time_limit_run: baml.time.Duration,
    weights: string?,
}

class ReproduceCommand {
    args: string[],
    redacted: bool,
}

// ---------------------------------------------------------------------------
// Clap CLI definition
// ---------------------------------------------------------------------------

function _target_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("origin")
            .required(true)
            .value_parser((raw: string) -> string throws clap.ValueParseError {
                let _ = Origin.parse(raw) catch (e) {
                    let be: BrowserCliError => throw clap.ValueParseError {
                        message: be.to_string(),
                    },
                };
                raw
            })
            .help(
                "Starting URL of the test. Without `--allow-url`, exploration stays on the origin's scheme, host and port. For a `file://` origin it stays on that exact file. With one or more `--allow-url` entries, those define the exploration boundary instead (include the origin there if it should remain allowed).",
            ),
        clap.Arg.new("specification_file").help(
            "A custom specification in TypeScript or JavaScript, using the `@antithesishq/bombadil` package on NPM",
        ),
        clap.Arg.new("width")
            .long("width")
            .default_value(`${DEFAULT_WIDTH}`)
            .value_parser(clap.ValueParsers.u16_parser())
            .help("Browser viewport width in pixels"),
        clap.Arg.new("height")
            .long("height")
            .default_value(`${DEFAULT_HEIGHT}`)
            .value_parser(clap.ValueParsers.u16_parser())
            .help("Browser viewport height in pixels"),
        clap.Arg.new("device_scale_factor")
            .long("device-scale-factor")
            .default_value("1")
            .value_parser(clap.ValueParsers.float_parser())
            .help(
                "Scaling factor of the browser viewport, mostly useful on high-DPI monitors when in headed mode",
            ),
        clap.Arg.new("instrument_javascript")
            .long("instrument-javascript")
            .default_value("files,inline")
            .value_parser((raw: string) -> string throws clap.ValueParseError {
                let _ = parse_instrumentation_config(raw) catch (e) {
                    let be: BrowserCliError => throw clap.ValueParseError {
                        message: be.to_string(),
                    },
                };
                raw
            })
            .help(
                "What types of JavaScript to instrument for coverage tracking. Comma-separated list of: \"files\", \"inline\". While any is instrumented, the page's service workers are bypassed.",
            ),
        clap.Arg.new("chrome_grant_permissions")
            .long("chrome-grant-permissions")
            .default_value("local-network-access,local-network,loopback-network")
            .help("Comma-separated list of Chrome permissions to grant."),
        clap.Arg.new("chrome_virtual_time_policy")
            .long("chrome-virtual-time-policy")
            .value_parser((raw: string) -> string throws clap.ValueParseError {
                let _ = bombadil_browser.browser_options.parse_virtual_time_policy(raw) catch (e) {
                    let ve: bombadil_browser.browser_options.VirtualTimePolicyError => throw clap.ValueParseError {
                        message: ve.to_string(),
                    },
                };
                raw
            })
            .help(
                "Optional virtual time policy for Chrome, used to speed up execution of timer-heavy applications. One of: Advance, Pause, PauseIfNetworkFetchesPending. With virtual time, screenshots often lag a step behind the state unless `--chrome-variant headless-shell` is used.",
            ),
        clap.Arg.new("headers")
            .long("header")
            .value_name("KEY=VALUE")
            .action(clap.ArgAction.Append)
            .help(
                "Extra HTTP header to send with all browser requests, in KEY=VALUE format. Can be specified multiple times. The value of a header whose name looks like a credential (such as Authorization) is redacted in the printed reproduce command.",
            ),
        clap.Arg.new("cookies")
            .long("cookie")
            .value_name("SET-COOKIE")
            .action(clap.ArgAction.Append)
            .help(
                "Cookie to set in the browser before testing. Accepts plain NAME=VALUE (scoped to the origin) or Set-Cookie syntax with attributes such as Domain, Path, Secure, and HttpOnly. Unlike `--header`, these become real browser cookies. Can be specified multiple times. Cookie values are redacted in the printed reproduce command.",
            ),
        clap.Arg.new("allow_urls")
            .long("allow-url")
            .value_name("MATCH_PATTERN")
            .action(clap.ArgAction.Append)
            .value_parser((raw: string) -> string throws clap.ValueParseError {
                let _ = bombadil_browser.match_pattern.MatchPattern.parse(raw) catch (e) {
                    let me: bombadil_browser.match_pattern.MatchPatternError => throw clap.ValueParseError {
                        message: me.to_string(),
                    },
                };
                raw
            })
            .help(
                "Exploration boundary as Chrome extension match patterns, e.g. `*://*.example.com/*`. Replaces the implicit origin match pattern. For the pattern syntax, see [Match patterns](https://developer.chrome.com/docs/extensions/develop/concepts/match-patterns).",
            ),
    ]
}

function _run_shared_args() -> clap.Arg[] throws never {
    let args = _target_args();
    let extra: clap.Arg[] = [
        clap.Arg.new("output_path").long("output-path").help(
            "Trace FILE to write (any filename), with embedded screenshots. For fuzz, a file base: run.bin writes run-0.bin, run-1.bin, etc. Defaults to a unique file/base in system temp. Parents must exist.",
        ),
        clap.Arg.new("output_path_overwrite")
            .long("output-path-overwrite")
            .action(clap.ArgAction.SetTrue)
            .help(
                "Overwrite any existing trace at `--output-path`. Without this flag, Bombadil refuses to replace an existing file.",
            ),
        clap.Arg.new("coverage_symbols_path")
            .long("coverage-symbols")
            .value_name("FILE")
            .help(
                "Write the table of instrumented coverage blocks that trace `branches` ids refer to (id, script, function, line, column, original source) to this file, as JSON lines, as scripts are instrumented. The file must not exist, and its parent must. Without it no table is written.",
            ),
        root.action_templates.action_templates_arg(),
        clap.Arg.new("coverage_components")
            .long("coverage-components")
            .value_name("PREFIXES")
            .num_args(clap.ValueRange.at_least(0))
            .require_equals(true)
            .value_delimiter(",")
            .value_parser(clap.ValueParsers.non_empty_string())
            .help(
                "Give each state a `coverage.<script>#<function>` hash for every function whose blocks ran in that step: coverage as named hashes of the state. PREFIXES are script ID prefixes to include, comma separated (`--coverage-components=/app.js,/assets/chunks/theme`); without them every script is included. Vendor code never is. A script ID is the path and query of the script's URL, behind its host when the script is of another origin than the one under test (`cdn.example.com/lib/`).",
            ),
        clap.Arg.new("exit_on_violation")
            .long("exit-on-violation")
            .action(clap.ArgAction.SetTrue)
            .help(
                "Whether to exit the test when first failing property is found (useful in development and CI)",
            ),
    ];
    for (let a in extra) {
        args.push(a);
    }
    args
}

function _test_option_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("time_limit")
            .long("time-limit")
            .value_parser(root.duration.duration_value_parser())
            .help(
                "Maximum time to run the test. Accepts a number with a unit suffix: s (seconds), m (minutes), h (hours), or d (days).",
            ),
        clap.Arg.new("reproduce")
            .long("reproduce")
            .value_name("TRACE_FILE")
            .conflicts_with_all(["time_limit", "exit_on_violation"])
            .help(
                "Reproduce a previous test run from a trace file, instead of random exploration. Mutually exclusive with `--time-limit` and `--exit-on-violation`.",
            ),
    ]
}

function _managed_browser_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("headless")
            .long("headless")
            .action(clap.ArgAction.SetTrue)
            .help("Whether the browser should run in a visible window or not"),
        clap.Arg.new("no_sandbox")
            .long("no-sandbox")
            .action(clap.ArgAction.SetTrue)
            .help("Disable Chromium sandboxing"),
        clap.Arg.new("chrome_variant")
            .long("chrome-variant")
            .default_value("full")
            .possible_value_names(["full", "headless-shell"])
            .help(
                "Which kind of Chrome/Chromium build to run. `headless-shell` (chrome-headless-shell) controls rendering frame by frame, which is faster but experimental, and implies `--headless`",
            ),
    ]
}

function _fuzz_option_args() -> clap.Arg[] throws never {
    [
        clap.Arg.new("swarm")
            .long("swarm")
            .action(clap.ArgAction.SetTrue)
            .help(
                "Whether to apply swarm testing to actions. Otherwise all actions are enabled.",
            ),
        clap.Arg.new("parallelism")
            .long("parallelism")
            .default_value("1")
            .value_parser(clap.ValueParsers.non_zero_usize())
            .help("Number of test runs to execute in parallel."),
        clap.Arg.new("time_limit_fuzz")
            .long("time-limit-fuzz")
            .default_value("5m")
            .value_parser(root.duration.duration_value_parser()),
        clap.Arg.new("time_limit_run")
            .long("time-limit-run")
            .default_value("30s")
            .value_parser(root.duration.duration_value_parser())
            .help(
                "Maximum time to run an individual linear run. Accepts a number with a unit suffix: s (seconds), m (minutes), h (hours), or d (days).",
            ),
        clap.Arg.new("weights")
            .long("weights")
            .value_name("WEIGHTS_FILE")
            .help(
                "Learned action weights (JSON) to pick actions by in the states they cover. Other states use spec weights.",
            ),
    ]
}

/// Builds the `bombadil browser` clap subcommand tree.
function browser_command() -> clap.Command throws never {
    let test_cmd = clap.Command.new("test")
        .about("Run a test with a browser managed by Bombadil")
        .after_help(TEST_EXAMPLES)
        .args(_run_shared_args())
        .args(_test_option_args())
        .args(_managed_browser_args());

    let test_external_cmd = clap.Command.new("test-external")
        .about(
            "Run a test with an externally managed browser or Electron app (e.g. `chromium --remote-debugging-port=9992`)",
        )
        .after_help(TEST_EXTERNAL_EXAMPLES)
        .args(_run_shared_args())
        .args(_test_option_args())
        .args([
            clap.Arg.new("remote_debugger")
                .long("remote-debugger")
                .required(true)
                .value_parser((raw: string) -> string throws clap.ValueParseError {
                    let _ = baml.url.parse(raw) catch (e) {
                        baml.url.Error => throw clap.ValueParseError {
                            message: e.to_string(),
                        },
                    };
                    raw
                })
                .help(
                    "Address to the remote debugger's server, e.g. http://localhost:9222",
                ),
            clap.Arg.new("create_target")
                .long("create-target")
                .action(clap.ArgAction.SetTrue)
                .help(
                    "Whether Bombadil should create a new tab and navigate to the origin URL in it, as part of starting the test (this should probably be false if you test an Electron app)",
                ),
        ]);

    let fuzz_cmd = clap.Command.new("fuzz")
        .about(
            "(EXPERIMENTAL) Fuzz (running many tests) with a browser managed by Bombadil",
        )
        .args(_run_shared_args())
        .args(_fuzz_option_args())
        .args(_managed_browser_args());

    let shrink_cmd = clap.Command.new("shrink")
        .about(
            "(EXPERIMENTAL) Shrink a trace with a property violation into a smaller one that still violates it (best-effort)",
        )
        .after_help(SHRINK_EXAMPLES)
        .args(_target_args())
        .args(root.shrink.shrink_args())
        .args(_managed_browser_args());

    let inspect_cmd = clap.Command.new("inspect")
        .about("Launch Bombadil Inspect to inspect a trace file")
        .after_help(INSPECT_EXAMPLES)
        .args([
            clap.Arg.new("trace_path")
                .required(true)
                .help("Trace FILE to inspect (any filename, not a directory)"),
            clap.Arg.new("port")
                .long("port")
                .default_value("1073")
                .value_parser(clap.ValueParsers.u16_parser())
                .help("Port to bind the inspect server to"),
            clap.Arg.new("no_open")
                .long("no-open")
                .action(clap.ArgAction.SetTrue)
                .help("Skip auto-opening browser"),
        ]);

    clap.Command.new("browser")
        .about("Property-based testing for web UIs")
        .subcommand_required(true)
        .subcommand(test_cmd)
        .subcommand(test_external_cmd)
        .subcommand(fuzz_cmd)
        .subcommand(shrink_cmd)
        .subcommand(inspect_cmd)
}

// ---------------------------------------------------------------------------
// Match extraction
// ---------------------------------------------------------------------------

function target_options_from_matches(matches: clap.ArgMatches) -> TargetOptions
    throws BrowserCliError
{
    let origin_raw = matches.get_one("origin") ?? throw BrowserCliError.new("missing origin");
    let origin = Origin.parse(origin_raw);
    let width = _parse_int_opt(matches.get_one("width"), DEFAULT_WIDTH);
    let height = _parse_int_opt(matches.get_one("height"), DEFAULT_HEIGHT);
    let dsf = _parse_float_opt(
        matches.get_one("device_scale_factor"),
        DEFAULT_DEVICE_SCALE_FACTOR,
    );
    let instr_raw = matches.get_one("instrument_javascript") ?? "files,inline";
    let instrument_javascript = parse_instrumentation_config(instr_raw);
    let grant_perms = matches.get_one("chrome_grant_permissions")
        ?? "local-network-access,local-network,loopback-network";
    let vtp: bombadil_browser.browser_options.VirtualTimePolicy? = if let vtp_raw: string = matches
        .get_one("chrome_virtual_time_policy")
    {
        bombadil_browser.browser_options.parse_virtual_time_policy(vtp_raw) catch (e) {
            let ve: bombadil_browser.browser_options.VirtualTimePolicyError =>
                throw BrowserCliError.new(ve.to_string()),
        }
    } else {
        null
    };
    let headers = matches.get_many("headers").map((h) -> {
        stdx.secret.Secret.from(h)
    });
    let cookies = matches.get_many("cookies").map((c) -> {
        stdx.secret.Secret.from(c)
    });
    let allow_urls: bombadil_browser.match_pattern.MatchPattern[] = [];
    for (let raw in matches.get_many("allow_urls")) {
        let pat = bombadil_browser.match_pattern.MatchPattern.parse(raw) catch (e) {
            let me: bombadil_browser.match_pattern.MatchPatternError =>
                throw BrowserCliError.new(me.to_string()),
        };
        allow_urls.push(pat);
    }
    TargetOptions {
        origin: origin,
        specification_file: matches.get_one("specification_file"),
        width: width,
        height: height,
        device_scale_factor: dsf,
        instrument_javascript: instrument_javascript,
        chrome_grant_permissions: grant_perms,
        chrome_virtual_time_policy: vtp,
        headers: headers,
        cookies: cookies,
        allow_urls: allow_urls,
    }
}

function run_shared_from_matches(matches: clap.ArgMatches) -> RunSharedOptions
    throws BrowserCliError
{
    let cov_comp: string[]? = if (matches.contains_id("coverage_components")) {
        matches.get_many("coverage_components")
    } else {
        null
    };
    RunSharedOptions {
        target: target_options_from_matches(matches),
        output_path: matches.get_one("output_path"),
        output_path_overwrite: matches.get_flag("output_path_overwrite"),
        coverage_symbols_path: matches.get_one("coverage_symbols_path"),
        action_templates: root.action_templates.options_from_matches(matches),
        coverage_components: cov_comp,
        exit_on_violation: matches.get_flag("exit_on_violation"),
    }
}

function test_options_from_matches(matches: clap.ArgMatches) -> TestOptions throws BrowserCliError {
    let time_limit: baml.time.Duration? = if let tl_raw: string = matches.get_one("time_limit") {
        root.duration.parse_duration(tl_raw) catch (e) {
            let de: root.duration.DurationParseError => throw BrowserCliError.new(de.to_string()),
        }
    } else {
        null
    };
    TestOptions {
        time_limit: time_limit,
        reproduce: matches.get_one("reproduce"),
    }
}

function managed_options_from_matches(matches: clap.ArgMatches) -> ManagedBrowserOptions
    throws never
{
    let variant_raw = matches.get_one("chrome_variant") ?? "full";
    let variant = if (variant_raw == "headless-shell") {
        ChromeVariant.HeadlessShell
    } else {
        ChromeVariant.Full
    };
    ManagedBrowserOptions {
        headless: matches.get_flag("headless"),
        no_sandbox: matches.get_flag("no_sandbox"),
        chrome_variant: variant,
    }
}

function fuzz_options_from_matches(matches: clap.ArgMatches) -> FuzzOptions throws BrowserCliError {
    let tl_fuzz_raw = matches.get_one("time_limit_fuzz") ?? "5m";
    let tl_run_raw = matches.get_one("time_limit_run") ?? "30s";
    let tl_fuzz = root.duration.parse_duration(tl_fuzz_raw) catch (e) {
        let de: root.duration.DurationParseError => throw BrowserCliError.new(de.to_string()),
    };
    let tl_run = root.duration.parse_duration(tl_run_raw) catch (e) {
        let de: root.duration.DurationParseError => throw BrowserCliError.new(de.to_string()),
    };
    FuzzOptions {
        swarm: matches.get_flag("swarm"),
        parallelism: _parse_int_opt(matches.get_one("parallelism"), 1),
        time_limit_fuzz: tl_fuzz,
        time_limit_run: tl_run,
        weights: matches.get_one("weights"),
    }
}

function _parse_int_opt(raw: string?, fallback: int) -> int throws never {
    let s = raw ?? return fallback;
    int.parse(s) catch (_) {
        baml.errors.ParseError => fallback,
    }
}

function _parse_float_opt(raw: string?, fallback: float) -> float throws never {
    let s = raw ?? return fallback;
    float.parse(s) catch (_) {
        baml.errors.ParseError => fallback,
    }
}

// ---------------------------------------------------------------------------
// Parsing, formatting, and validation helpers
// ---------------------------------------------------------------------------

function parse_headers(raw: stdx.secret.Secret[]) -> (string, bombadil_browser.header.HeaderValue)[]
    throws BrowserCliError
{
    let headers: (string, bombadil_browser.header.HeaderValue)[] = [];
    let index = 0;
    while (index < raw.length()) {
        let position = index + 1;
        let text = raw[index].expose();
        let eq_idx = text.index_of("=")
            ?? throw BrowserCliError.new(`invalid --header #${position}, expected KEY=VALUE`);
        let name = text.slice(0, eq_idx);
        let val_str = text.slice(eq_idx + 1, text.length());
        if (!_is_http_token(name)) {
            throw BrowserCliError.new(
                `invalid --header #${position}, the header name has characters that are not allowed`,
            );
        }
        let value = bombadil_browser.header.HeaderValue.new(name, val_str);
        if (value.is_secret() && value.expose() == stdx.secret.REDACTED) {
            throw placeholder_error(`--header \`${name}\``);
        }
        headers.push((name, value));
        index += 1;
    }
    headers
}

function _is_http_token(name: string) -> bool throws never {
    if (name.is_empty()) {
        return false;
    }
    let bytes = name.to_utf8();
    let i = 0;
    while (i < bytes.length()) {
        let b = bytes[i];
        let is_alnum =
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a);
        if (!is_alnum) {
            let ch = string.from_utf8(
                uint8array.from_array([b]) catch (_) {
                    baml.errors.InvalidArgument => return false,
                },
            ) catch (_) {
                baml.errors.InvalidArgument => return false,
            };
            if (!_HTTP_TOKEN_SYMBOLS.includes(ch)) {
                return false;
            }
        }
        i += 1;
    }
    true
}

function parse_cookies(raw: stdx.secret.Secret[]) -> bombadil_browser.cookie.BrowserCookie[]
    throws BrowserCliError
{
    let cookies: bombadil_browser.cookie.BrowserCookie[] = [];
    let index = 0;
    while (index < raw.length()) {
        let text = raw[index].expose();
        let cookie = bombadil_browser.cookie.BrowserCookie.parse(text) catch (e) {
            let ce: bombadil_browser.cookie.CookieParseError => {
                // Parse just `name=value` to get a name for the error message.
                let name_value = match (text.index_of(";")) {
                    let semi: int => text.slice(0, semi),
                    null => text,
                };
                let parsed_name: bombadil_browser.cookie.CookieName? = {
                    bombadil_browser.cookie.BrowserCookie.parse(name_value).name
                } catch (_) {
                    bombadil_browser.cookie.CookieParseError => null,
                };
                throw BrowserCliError.new(
                    `invalid ${cookie_label(parsed_name, index)}: ${ce.to_string()}`,
                );
            },
        };
        if (
            cookie.value.expose() == stdx.secret.REDACTED
                || cookie.name.expose() == stdx.secret.REDACTED
        ) {
            throw placeholder_error(cookie_label(cookie.name, index));
        }
        cookies.push(cookie);
        index += 1;
    }
    cookies
}

/// Falls back to the cookie's position when its name can't be shown.
function cookie_label(name: bombadil_browser.cookie.CookieName?, index: int) -> string
    throws never
{
    if let cn: bombadil_browser.cookie.CookieName = name {
        match (cn.kind) {
            let plain: bombadil_browser.cookie.CookieNamePlain => {
                if (plain.name != stdx.secret.REDACTED) {
                    return `--cookie \`${plain.name}\``;
                }
            },
            _ => {},
        }
    }
    `--cookie #${index + 1}`
}

function placeholder_error(label: string) -> BrowserCliError throws never {
    BrowserCliError.new(
        `${label} has the placeholder ${stdx.secret.REDACTED}, replace it with a real value`,
    )
}

function header_args(headers: (string, bombadil_browser.header.HeaderValue)[]) -> string[]
    throws never
{
    headers.map((pair) -> {
        `--header ${shell_quote(`${pair.0}=${pair.1}`)}`
    })
}

function cookie_args(cookies: bombadil_browser.cookie.BrowserCookie[]) -> string[] throws never {
    cookies.map((cookie) -> {
        `--cookie ${shell_quote(cookie.to_string())}`
    })
}

function shell_quote(value: string) -> string throws never {
    `'${value.replace_all("'", "'\"'\"'")}'`
}

function parse_instrumentation_config(
    s: string,
) -> bombadil_browser.instrumentation.InstrumentationConfig throws BrowserCliError {
    if (s.is_empty()) {
        return bombadil_browser.instrumentation.InstrumentationConfig.none();
    }
    let instrument_files = false;
    let instrument_inline = false;
    for (let raw_part in s.split(",")) {
        let part = raw_part.trim();
        match (part) {
            "files" => {
                instrument_files = true;
            },
            "inline" => {
                instrument_inline = true;
            },
            "" => {},
            _ => throw BrowserCliError.new(
                `unknown instrumentation target '${part}', valid options are: files, inline`,
            ),
        }
    }
    bombadil_browser.instrumentation.InstrumentationConfig {
        instrument_files: instrument_files,
        instrument_inline: instrument_inline,
    }
}

function resolve_allow_urls(target: TargetOptions) -> bombadil_browser.match_pattern.MatchPattern[]
    throws BrowserCliError
{
    if (target.allow_urls.length() == 0) {
        let pat = bombadil_browser.match_pattern.MatchPattern.from_origin(
            target.origin.url,
        ) catch (e) {
            let me: bombadil_browser.match_pattern.MatchPatternError =>
                throw BrowserCliError.new(`invalid allow url: ${me.to_string()}`),
        };
        return [pat];
    }
    target.allow_urls
}

function browser_options_from_target(
    target: TargetOptions,
    downloads_path: string,
) -> bombadil_browser.browser_options.BrowserOptions throws BrowserCliError {
    let grant_permissions = target.chrome_grant_permissions
        .split(",")
        .map((s) -> { s.trim() })
        .filter((s) -> { !s.is_empty() });
    bombadil_browser.browser_options.BrowserOptions {
        create_target: true,
        emulation: bombadil_browser.browser_options.Emulation {
            width: target.width,
            height: target.height,
            device_scale_factor: target.device_scale_factor,
        },
        instrumentation: target.instrument_javascript,
        allow_urls: resolve_allow_urls(target),
        downloads_directory: downloads_path,
        grant_permissions: grant_permissions,
        virtual_time_policy: target.chrome_virtual_time_policy,
        extra_headers: parse_headers(target.headers),
        cookies: parse_cookies(target.cookies),
    }
}

function load_specification(target: TargetOptions) -> bombadil.specification.verifier.Specification
    throws never
{
    if let path: string = target.specification_file {
        let specifier = if (!path.starts_with("/") && !path.starts_with(".")) {
            `./${path}`
        } else {
            path
        };
        return bombadil.specification.verifier.Specification {
            module_specifier: specifier,
        };
    }
    bombadil.specification.verifier.Specification {
        module_specifier: "@antithesishq/bombadil/browser/defaults",
    }
}

function coverage_components(
    shared: RunSharedOptions,
) -> bombadil_browser.instrumentation.CoverageComponents? throws never {
    let prefixes = shared.coverage_components ?? return null;
    if (prefixes.length() == 0) {
        bombadil_browser.instrumentation.CoverageComponentsAllScripts {}
    } else {
        bombadil_browser.instrumentation.CoverageComponentsScriptPrefixes { prefixes: prefixes }
    }
}

function reproduce_command(
    subcommand: string,
    target: TargetOptions,
    browser_options: bombadil_browser.browser_options.BrowserOptions,
) -> ReproduceCommand throws never {
    let args: string[] = [subcommand, shell_quote(target.origin.url.as_str())];
    if let path: string = target.specification_file {
        args.push(path);
    }
    if (target.width != DEFAULT_WIDTH) {
        args.push(`--width ${target.width}`);
    }
    if (target.height != DEFAULT_HEIGHT) {
        args.push(`--height ${target.height}`);
    }
    let dsf_diff = target.device_scale_factor - DEFAULT_DEVICE_SCALE_FACTOR;
    if (dsf_diff > 1e-12 || dsf_diff < -1e-12) {
        args.push(`--device-scale-factor ${target.device_scale_factor}`);
    }
    for (let h in header_args(browser_options.extra_headers)) {
        args.push(h);
    }
    for (let c in cookie_args(browser_options.cookies)) {
        args.push(c);
    }
    for (let allow_url in target.allow_urls) {
        args.push(`--allow-url '${allow_url}'`);
    }
    let has_secret_header = browser_options.extra_headers.some((pair) -> { pair.1.is_secret() });
    ReproduceCommand {
        args: args,
        redacted: browser_options.cookies.length() > 0 || has_secret_header,
    }
}

function resolve_test_mode(test_options: TestOptions) -> bombadil_browser.strategy.TestMode
    throws BrowserCliError
{
    let path = test_options.reproduce ?? return bombadil_browser.strategy.TestModeRandomWalk {};
    let loaded = root.browser_trace.load_actions(path) catch (e) {
        let be: root.browser_trace.BrowserTraceError => throw BrowserCliError.new(be.to_string()),
    };
    let actions: bombadil.model.Recorded<bombadil_browser.browser.actions.BrowserAction>[] = loaded
        .map((rec) -> {
            bombadil.model.Recorded {
                action: bombadil_browser.convert.schema_action_to_internal(rec.action),
                template: rec.template,
            }
        });
    bombadil_browser.strategy.TestModeReproduce { actions: actions }
}

// ---------------------------------------------------------------------------
// Coverage symbols background JSONL writer
// ---------------------------------------------------------------------------

class CoverageSymbols {
    _writer: baml.future.Future<void, baml.errors.Io>,
    path: string,

    function create(
        path: string?,
        output_path: string,
        components: bombadil_browser.instrumentation.CoverageComponents?,
    ) -> (
        bombadil_browser.instrumentation.BlockRegistry,
        CoverageSymbols?,
    ) throws BrowserCliError {
        let sym_path = path ?? {
            let blocks = match (components) {
                let c: bombadil_browser.instrumentation.CoverageComponents =>
                    bombadil_browser.instrumentation.BlockRegistry.with_coverage_components(c),
                null => bombadil_browser.instrumentation.BlockRegistry.default(),
            };
            return (blocks, null);
        };
        if (
            stdx.fs.same_file(sym_path, output_path) || stdx.fs.same_location(sym_path, output_path)
        ) {
            throw BrowserCliError.new(
                `--coverage-symbols and --output-path name the same file: ${sym_path}`,
            );
        }
        let exists = baml.fs.exists(sym_path) catch (_) {
            baml.errors.Io => false,
        };
        if (exists) {
            throw BrowserCliError.new(
                `creating coverage symbols file ${sym_path}: file already exists`,
            );
        }
        let file = baml.fs.open(sym_path, "w") catch (e) {
            baml.errors.Io | baml.errors.InvalidArgument => throw BrowserCliError.new(
                `creating coverage symbols file ${sym_path}: ${e.to_string()}`,
            ),
        };
        let (let blocks, let new_blocks) =
            bombadil_browser.instrumentation.BlockRegistry.with_channel(components);
        let writer = spawn {
            defer {
                file.close() catch (_) {
                    baml.errors.Io => {},
                };
            }
            bombadil_browser.instrumentation.write_blocks(new_blocks, file);
        };
        (
            blocks,
            CoverageSymbols {
                _writer: writer,
                path: sym_path,
            },
        )
    }

    function finish(self, blocks: bombadil_browser.instrumentation.BlockRegistry) -> void
        throws BrowserCliError
    {
        blocks.close();
        (await self._writer) catch (e) {
            let io: baml.errors.Io => throw BrowserCliError.new(
                `writing coverage symbols to ${self.path}: ${io.message}`,
            ),
        };
    }
}

// ---------------------------------------------------------------------------
// Subcommand execution (returns process exit code: 0, 1, or 2)
// ---------------------------------------------------------------------------

/// Runs `bombadil browser <subcommand>` from parsed clap matches.
/// Returns exit code `0` (success), `1` (error/stall), or `2` (property violation).
function run_matches(matches: clap.ArgMatches) -> int throws never {
    let code = _run_matches_inner(matches) catch (e) {
        let be: BrowserCliError => {
            baml.io.eprintln(`Error: ${be.to_string()}`);
            return 1;
        },
    };
    code
}

function _run_matches_inner(matches: clap.ArgMatches) -> int throws BrowserCliError {
    let sub = matches.subcommand() ?? throw BrowserCliError.new("missing browser subcommand");
    match (sub.name) {
        "test" => _run_test(sub.matches),
        "test-external" => _run_test_external(sub.matches),
        "fuzz" => _run_fuzz(sub.matches),
        "shrink" => _run_shrink(sub.matches),
        "inspect" => _run_inspect(sub.matches),
        _ => throw BrowserCliError.new(`unknown browser subcommand '${sub.name}'`),
    }
}

function _make_temp_dir(prefix: string) -> string throws BrowserCliError {
    baml.fs.make_temp_dir(prefix) catch (e) {
        baml.errors.Io | baml.errors.InvalidArgument =>
            throw BrowserCliError.new(`failed to create temp directory: ${e.to_string()}`),
    }
}

function _run_test(matches: clap.ArgMatches) -> int throws BrowserCliError {
    let shared = run_shared_from_matches(matches);
    let test_options = test_options_from_matches(matches);
    let launch_options = managed_options_from_matches(matches);
    let downloads = _make_temp_dir("bombadil-downloads-");
    defer {
        baml.fs.remove_dir_all(downloads) catch (_) {
            baml.errors.Io => {},
        };
    }
    let output_path = root.output_path.resolve_output_path(shared.output_path) catch (e) {
        let oe: root.output_path.OutputPathError => throw BrowserCliError.new(oe.to_string()),
    };
    let browser_options = browser_options_from_target(shared.target, downloads);
    let repro = reproduce_command("browser test", shared.target, browser_options);
    for (let arg in launch_options.reproduce_args()) {
        repro.args.push(arg);
    }
    let debugger_options = launch_options.debugger_options();
    _browser_test(
        repro,
        output_path,
        shared,
        test_options,
        browser_options,
        debugger_options,
    )
}

function _run_test_external(matches: clap.ArgMatches) -> int throws BrowserCliError {
    let shared = run_shared_from_matches(matches);
    let test_options = test_options_from_matches(matches);
    let remote_raw = matches.get_one("remote_debugger")
        ?? throw BrowserCliError.new("missing --remote-debugger");
    let remote_debugger = baml.url.parse(remote_raw) catch (e) {
        baml.url.Error => throw BrowserCliError.new(`invalid --remote-debugger: ${e.to_string()}`),
    };
    let create_target = matches.get_flag("create_target");
    let downloads = _make_temp_dir("bombadil-downloads-");
    defer {
        baml.fs.remove_dir_all(downloads) catch (_) {
            baml.errors.Io => {},
        };
    }
    let output_path = root.output_path.resolve_output_path(shared.output_path) catch (e) {
        let oe: root.output_path.OutputPathError => throw BrowserCliError.new(oe.to_string()),
    };
    let base_opts = browser_options_from_target(shared.target, downloads);
    let browser_options = bombadil_browser.browser_options.BrowserOptions {
        ...base_opts,
        create_target: create_target,
    };
    let repro = reproduce_command("browser test-external", shared.target, browser_options);
    repro.args.push(`--remote-debugger ${remote_debugger.as_str()}`);
    if (create_target) {
        repro.args.push("--create-target");
    }
    let debugger_options = bombadil_browser.driver.DebuggerOptionsExternal {
        remote_debugger: remote_debugger,
    };
    _browser_test(
        repro,
        output_path,
        shared,
        test_options,
        browser_options,
        debugger_options,
    )
}

function _browser_test(
    repro: ReproduceCommand,
    output_path: string,
    shared: RunSharedOptions,
    test_options: TestOptions,
    browser_options: bombadil_browser.browser_options.BrowserOptions,
    debugger_options: bombadil_browser.driver.DebuggerOptions,
) -> int throws BrowserCliError {
    let mode = resolve_test_mode(test_options);
    let (let blocks, let coverage_symbols) = CoverageSymbols.create(
        shared.coverage_symbols_path,
        output_path,
        coverage_components(shared),
    );
    let action_templates = root.action_templates.ActionTemplates.create(
        shared.action_templates,
    ) catch (e) {
        let ae: root.action_templates.ActionTemplatesError =>
            throw BrowserCliError.new(ae.to_string()),
    };
    let specification = load_specification(shared.target);
    let is_reproduce = test_options.reproduce != null;
    let deadline: baml.time.Instant? = if let dur: baml.time.Duration = test_options.time_limit {
        baml.time.Instant.now() + dur
    } else {
        null
    };
    let trace_writer = bombadil_browser.trace.FileTraceWriter.initialize(
        output_path,
        shared.output_path_overwrite,
    ) catch (e) {
        let de: bombadil.driver.DriverError => throw BrowserCliError.new(de.to_string()),
    };
    let strategy = bombadil_browser.strategy.TestStrategy {
        rng: AntithesisRng {},
        mode: mode,
        exit_on_violation: shared.exit_on_violation,
        test_start: null,
        deadline: deadline,
        allow_urls: browser_options.allow_urls,
        violations_count: 0,
        quiet: false,
    };
    let templates_reg: bombadil.model.TemplateRegistry? =
        if let at: root.action_templates.ActionTemplates = action_templates {
            at.registry()
        } else {
            null
        };
    let interrupted = bombadil.driver.AtomicBool.new(false);

    let test_result: bombadil_browser.strategy.TestResult? = null;
    let run_err: string? = null;
    {
        test_result = bombadil_browser.runner
            .launch<bombadil_browser.strategy.TestStrategy, bombadil_browser.trace.FileTraceWriter>(
                bombadil.driver.RunId.default(),
                shared.target.origin.url,
                specification,
                browser_options,
                debugger_options,
                blocks,
                trace_writer,
                templates_reg,
                interrupted,
                strategy,
            );
    } catch (e) {
        let de: bombadil.driver.DriverError => {
            run_err = de.to_string();
        },
    };
    blocks.log_ids_shared();
    let sym_err = _finish_coverage_symbols(coverage_symbols, blocks);
    let tmpl_err = _finish_action_templates(action_templates);
    let final_err = _combine_errors(run_err, _combine_errors(sym_err, tmpl_err));
    if let err_msg: string = final_err {
        throw BrowserCliError.new(err_msg);
    }
    let result = test_result ?? throw BrowserCliError.new("browser test returned no result");
    _print_browser_test_summary(result, output_path, repro, is_reproduce);

    if (result.violations_count > 0) {
        return 2;
    }
    if (result.exit_reason == bombadil_browser.strategy.ExitReason.Stalled) {
        return 1;
    }
    0
}

function _print_browser_test_summary(
    result: bombadil_browser.strategy.TestResult,
    output_path: string,
    repro: ReproduceCommand,
    is_reproduce: bool,
) -> void throws never {
    let findings = match (result.violations_count) {
        0 => "",
        1 => ", finding 1 violation",
        let n => `, finding ${n} violations`,
    };
    let raw_heading = match (result.exit_reason) {
        bombadil_browser.strategy.ExitReason.ExitOnViolation => `Test finished${findings}!`,
        bombadil_browser.strategy.ExitReason.TimeLimit =>
            `Test finished after time limit${findings}!`,
        bombadil_browser.strategy.ExitReason.Stalled =>
            `Test stopped after the browser stalled${findings}!`,
        bombadil_browser.strategy.ExitReason.Interrupted =>
            `Test was interrupted by SIGINT${findings}!`,
        bombadil_browser.strategy.ExitReason.Reproduced => `Reproduction finished${findings}!`,
        bombadil_browser.strategy.ExitReason.AllDefinite =>
            `Test finished with all properties definite${findings}!`,
    };
    let heading = bombadil.styled
        .red(bombadil.styled.bold(raw_heading))
        .when(result.violations_count > 0);
    let inspect_command = bombadil.styled.italic(`bombadil browser inspect ${output_path}`);
    baml.io.println(
        `\n${heading}\n\nInspect the test results using:\n\n  ${inspect_command}\n`,
    );
    if (!is_reproduce) {
        let cmd = bombadil.styled.italic(
            `bombadil ${repro.args.join(" ")} --reproduce ${output_path}`,
        );
        baml.io.println(`Reproduce this test using:\n\n  ${cmd}\n`);
        if (repro.redacted) {
            baml.io.println(`Replace ${stdx.secret.REDACTED} with real values.\n`);
        }
    }
}

function _run_fuzz(matches: clap.ArgMatches) -> int throws BrowserCliError {
    if (bombadil.antithesis.is_in_guest()) {
        throw BrowserCliError.new(
            "bombadil fuzzing mode is not available in antithesis; use `test` or `test-external`",
        );
    }
    let shared = run_shared_from_matches(matches);
    let fuzz_opts = fuzz_options_from_matches(matches);
    let launch_opts = managed_options_from_matches(matches);
    let downloads = _make_temp_dir("bombadil-downloads-");
    defer {
        baml.fs.remove_dir_all(downloads) catch (_) {
            baml.errors.Io => {},
        };
    }
    let output_path = root.output_path.resolve_output_path(shared.output_path) catch (e) {
        let oe: root.output_path.OutputPathError => throw BrowserCliError.new(oe.to_string()),
    };
    let browser_options = browser_options_from_target(shared.target, downloads);
    let debugger_options = launch_opts.debugger_options();
    let (let blocks, let coverage_symbols) = CoverageSymbols.create(
        shared.coverage_symbols_path,
        output_path,
        coverage_components(shared),
    );
    let action_templates = root.action_templates.ActionTemplates.create(
        shared.action_templates,
    ) catch (e) {
        let ae: root.action_templates.ActionTemplatesError =>
            throw BrowserCliError.new(ae.to_string()),
    };
    let specification = load_specification(shared.target);
    let weights: bombadil.model.Weights<
        bombadil_browser.browser.actions.BrowserAction,
        bombadil_browser.browser.actions.BrowserActionTemplate,
    >? = if let wpath: string = fuzz_opts.weights {
        bombadil.model.Weights.load<
            bombadil_browser.browser.actions.BrowserAction,
            bombadil_browser.browser.actions.BrowserActionTemplate,
        >(wpath) catch (e) {
            let me: bombadil.model.ModelError => throw BrowserCliError.new(me.to_string()),
        }
    } else {
        null
    };
    let specification_bundle = bombadil.specification.bundler
        .bundle(".", specification.module_specifier) catch (e) {
            let se: bombadil.specification.result.SpecificationError =>
                throw BrowserCliError.new(se.to_string()),
        };
    let allow_urls = browser_options.allow_urls;
    let driver = bombadil_browser.driver.BrowserDriver {
        origin: shared.target.origin.url,
        browser_options: browser_options,
        debugger_options: debugger_options,
        specification_bundle: specification_bundle,
        blocks: blocks,
    };
    let output_writer = bombadil_browser.trace.FileOutputWriter {
        root_path: output_path,
        overwrite: shared.output_path_overwrite,
    };
    let templates_reg: bombadil.model.TemplateRegistry? =
        if let at: root.action_templates.ActionTemplates = action_templates {
            at.registry()
        } else {
            null
        };
    let fuzz_result: bombadil.fuzzer.FuzzResult? = null;
    let run_err: string? = null;
    {
        fuzz_result = bombadil.fuzzer
            .fuzz<
                bombadil_browser.browser.actions.BrowserAction,
                bombadil_browser.browser.actions.BrowserActionTemplate,
                bombadil_browser.browser.state.BrowserState,
                bombadil_browser.driver.BrowserSession,
                bombadil_browser.driver.BrowserDriver,
                bombadil_browser.trace.FileOutputWriter,
                bombadil_browser.strategy.TestStrategy,
            >(bombadil.fuzzer.FuzzOptions {
                rng: AntithesisRng {},
                driver: driver,
                specification_bundle: specification_bundle,
                strategy: () -> bombadil_browser.strategy.TestStrategy throws never {
                    bombadil_browser.strategy.TestStrategy {
                        rng: AntithesisRng {},
                        mode: bombadil_browser.strategy.TestModeRandomWalk {},
                        exit_on_violation: false,
                        test_start: null,
                        deadline: null,
                        violations_count: 0,
                        allow_urls: allow_urls,
                        quiet: true,
                    }
                },
                weights: weights,
                interrupted: bombadil.driver.AtomicBool.new(false),
                time_limit_fuzz: fuzz_opts.time_limit_fuzz,
                time_limit_run: fuzz_opts.time_limit_run,
                swarm: fuzz_opts.swarm,
                parallelism: fuzz_opts.parallelism,
                exit_on_violation: shared.exit_on_violation,
                output_writer: output_writer,
                templates: templates_reg,
            });
    } catch (e) {
        let de: bombadil.driver.DriverError => {
            run_err = de.to_string();
        },
    };
    blocks.log_ids_shared();
    let sym_err = _finish_coverage_symbols(coverage_symbols, blocks);
    let tmpl_err = _finish_action_templates(action_templates);
    let final_err = _combine_errors(run_err, _combine_errors(sym_err, tmpl_err));
    if let err_msg: string = final_err {
        throw BrowserCliError.new(err_msg);
    }
    let result = fuzz_result ?? throw BrowserCliError.new("browser fuzz returned no result");
    baml.io.print(
        root.fuzz_report.render(result, output_path, "bombadil browser inspect"),
    );
    root.fuzz_report.exit_code(result) catch (e) {
        let fe: root.fuzz_report.FuzzExitError => throw BrowserCliError.new(fe.to_string()),
    }
}

function _run_shrink(matches: clap.ArgMatches) -> int throws BrowserCliError {
    let target = target_options_from_matches(matches);
    let shrink_opts = root.shrink.options_from_matches(matches) catch (e) {
        let se: root.shrink.ShrinkCliError => throw BrowserCliError.new(se.to_string()),
    };
    let launch_opts = managed_options_from_matches(matches);
    let downloads = _make_temp_dir("bombadil-downloads-");
    defer {
        baml.fs.remove_dir_all(downloads) catch (_) {
            baml.errors.Io => {},
        };
    }
    // Check the trace before looking for a browser to run it in.
    let options = shrink_opts.resolve<bombadil_schema.browser.BrowserAction>(
        (p: string) -> bombadil.shrink.TraceActions<bombadil_schema.browser.BrowserAction>
            throws root.shrink.ShrinkCliError
        {
            root.browser_trace.load_trace_actions(p) catch (e) {
                let be: root.browser_trace.BrowserTraceError =>
                    throw root.shrink.ShrinkCliError.new(be.to_string()),
            }
        },
    ) catch (e) {
        let se: root.shrink.ShrinkCliError => throw BrowserCliError.new(se.to_string()),
    };
    let debugger_options = launch_opts.debugger_options();
    let specification = load_specification(target);
    let browser_options = browser_options_from_target(target, downloads);
    let allow_urls = browser_options.allow_urls;
    let blocks = bombadil_browser.instrumentation.BlockRegistry.default();
    let specification_bundle = bombadil.specification.bundler
        .bundle(".", specification.module_specifier) catch (e) {
            let se: bombadil.specification.result.SpecificationError =>
                throw BrowserCliError.new(se.to_string()),
        };
    let driver = bombadil_browser.driver.BrowserDriver {
        origin: target.origin.url,
        browser_options: browser_options,
        debugger_options: debugger_options,
        specification_bundle: specification_bundle,
        blocks: blocks,
    };
    let internal_actions: bombadil.model.Recorded<
        bombadil_browser.browser.actions.BrowserAction,
    >[] = options.trace.actions.map((rec) -> {
        bombadil.model.Recorded {
            action: bombadil_browser.convert.schema_action_to_internal(rec.action),
            template: rec.template,
        }
    });
    let internal_trace = bombadil.shrink.TraceActions {
        actions: internal_actions,
        violations_earliest: options.trace.violations_earliest,
    };
    let result = bombadil.shrink
        .shrink<
            bombadil_browser.browser.actions.BrowserAction,
            bombadil_browser.browser.actions.BrowserActionTemplate,
            bombadil_browser.browser.state.BrowserState,
            bombadil_browser.driver.BrowserSession,
            bombadil_browser.driver.BrowserDriver,
            bombadil_browser.strategy.TestStrategy,
            bombadil_browser.trace.FileTraceWriter,
        >(bombadil.shrink.ShrinkOptions {
            driver: driver,
            specification_bundle: specification_bundle,
            strategy: () -> bombadil_browser.strategy.TestStrategy throws never {
                bombadil_browser.strategy.TestStrategy {
                    rng: AntithesisRng {},
                    mode: bombadil_browser.strategy.TestModeRandomWalk {},
                    exit_on_violation: false,
                    test_start: null,
                    deadline: null,
                    violations_count: 0,
                    allow_urls: allow_urls,
                    quiet: true,
                }
            },
            trace_writer: (p: string) -> bombadil_browser.trace.FileTraceWriter
                throws bombadil.driver.DriverError
            {
                bombadil_browser.trace.FileTraceWriter.initialize(p, false)
            },
            trace: internal_trace,
            property_name: options.property_name,
            output_path: options.output_path,
            output_path_overwrite: options.output_path_overwrite,
            parallelism: options.parallelism,
            interrupted: options.interrupted,
            time_limit: options.time_limit,
            settings: options.settings,
        }) catch (e) {
            let se: bombadil.shrink.ShrinkError => {
                blocks.log_ids_shared();
                throw BrowserCliError.new(se.to_string());
            },
        };
    blocks.log_ids_shared();
    root.shrink.print_result(result);
    let inspect_cmd = bombadil.styled.italic(`bombadil browser inspect ${options.output_path}`);
    baml.io.println(`Inspect the shrunk trace using:\n\n  ${inspect_cmd}\n`);
    0
}

function _run_inspect(matches: clap.ArgMatches) -> int throws BrowserCliError {
    let trace_path =
        matches.get_one("trace_path") ?? throw BrowserCliError.new("missing trace_path");
    let port = _parse_int_opt(matches.get_one("port"), 1073);
    let no_open = matches.get_flag("no_open");
    root.inspect_server.serve(trace_path, port, !no_open) catch (e) {
        let ie: root.inspect_server.InspectError => throw BrowserCliError.new(ie.to_string()),
    };
    0
}

function _finish_coverage_symbols(
    symbols: CoverageSymbols?,
    blocks: bombadil_browser.instrumentation.BlockRegistry,
) -> string? throws never {
    let syms = symbols ?? return null;
    syms.finish(blocks) catch (e) {
        let be: BrowserCliError => return be.to_string(),
    };
    null
}

function _finish_action_templates(templates: root.action_templates.ActionTemplates?) -> string?
    throws never
{
    let at = templates ?? return null;
    at.finish() catch (e) {
        let ae: root.action_templates.ActionTemplatesError => return ae.to_string(),
    };
    null
}

function _combine_errors(primary: string?, secondary: string?) -> string? throws never {
    if let a: string = primary {
        if let b: string = secondary {
            baml.io.eprintln(b);
        }
        return a;
    }
    secondary
}
