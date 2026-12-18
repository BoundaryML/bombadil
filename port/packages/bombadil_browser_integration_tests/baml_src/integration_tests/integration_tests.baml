// Live headless-Chrome browser integration tests.
// Faithful 1-to-1 port of all 63 tests in
// `lib/bombadil-browser-integration-tests/tests/integration_tests.rs`.

const SUBDOMAIN_ALLOW_URL_SPEC: string = `
    import { eventually } from "@antithesishq/bombadil";
    import { actions, extract } from "@antithesishq/bombadil/browser";
    import { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

    const onSubdomain = extract(
      (state) => state.window.location.hostname === "app.localhost"
    );

    export const subdomainActions = actions(() => {
      if (onSubdomain.current) {
        return ["Wait"];
      }
      return clicks.generate();
    });

    const subdomainOk = extract((state) => {
      const el = state.document.querySelector("#subdomain-ok");
      return el != null && (el as HTMLElement).offsetParent !== null;
    });

    export const exploredSubdomain = eventually(
      () => subdomainOk.current === true
    ).within(10, "seconds");
`;

const SUBDOMAIN_DISALLOWED_SPEC: string = `
    import { always } from "@antithesishq/bombadil";
    import { actions, extract } from "@antithesishq/bombadil/browser";
    export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

    const onSubdomain = extract(
      (state) => state.window.location.hostname === "app.localhost"
    );

    export const keepRunning = always(() => !onSubdomain.current);
`;

const FILE_ORIGIN_QUERY_SPEC: string = `
    import { eventually } from "@antithesishq/bombadil";
    import { extract } from "@antithesishq/bombadil/browser";
    export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

    const search = extract((state) => state.window.location.search);

    export const reachesQueryRoute = eventually(
      () => search.current === "?page=2"
    ).within(10, "seconds");
`;

const FILE_ORIGIN_SIBLING_SPEC: string = `
    import { eventually } from "@antithesishq/bombadil";
    import { extract } from "@antithesishq/bombadil/browser";
    export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

    const onSibling = extract(
      (state) => state.document.querySelector("#sibling-ok") != null
    );

    export const reachesSibling = eventually(
      () => onSibling.current === true
    ).within(10, "seconds");
`;

const FILE_ORIGIN_KEEP_RUNNING_SPEC: string = `
    import { always } from "@antithesishq/bombadil";
    export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

    export const keepRunning = always(() => true);
`;

function _secs(s: int) -> baml.time.Duration throws never {
    baml.time.Duration.from_seconds(s + 0n)
}

testset "integration_tests" {
    test "test_console_error" {
        root.harness.BrowserIntegrationTest.new("console-error")
            .expect_error("oh no you pressed too much")
            .expect_blocks_hit()
            .run()
    }

    test "test_console_error_stack_trace" {
        root.harness.BrowserIntegrationTest.new("console-error")
            .expect_error("noErrorWithComponentAndCallStack")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const console = extract((state) => state.console);

                export const noErrorWithComponentAndCallStack = always(
                  () =>
                    !console.current.some(
                      (entry) =>
                        entry.args[0] ===
                          "oh no you pressed too much\\n    in Counter\\n    in App" &&
                        entry.stackTrace !== null &&
                        entry.stackTrace[0]?.name === "reportTooMuch" &&
                        entry.stackTrace[1]?.name === "onPress" &&
                        entry.stackTrace[0].url.includes("/console-error") &&
                        typeof entry.timestamp === "number",
                    ),
                );
            `)
            .run()
    }

    test "test_links" {
        root.harness.BrowserIntegrationTest.new("links")
            .expect_error("404")
            .run()
    }

    test "test_uncaught_exception" {
        root.harness.BrowserIntegrationTest.new("uncaught-exception")
            .expect_error("oh no you pressed too much")
            .run()
    }

    test "test_unhandled_promise_rejection" {
        root.harness.BrowserIntegrationTest.new("unhandled-promise-rejection")
            .expect_error("oh no you pressed too much")
            .run()
    }

    test "test_other_domain" {
        root.harness.BrowserIntegrationTest.new("other-domain")
            .time_limit(_secs(5))
            .run()
    }

    test "test_other_domain_document_is_never_loaded" {
        root.harness.BrowserIntegrationTest.new("other-domain")
            .time_limit(_secs(5))
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks, back } from "@antithesishq/bombadil/browser/defaults/actions";

                const title = extract((state) => state.document.title);

                export const staysOffOtherDomain = always(
                  () => !title.current.startsWith("Other Domain")
                );
            `)
            .run()
    }

    test "test_outside_allow_url_script_and_frame_load_uninstrumented" {
        root.harness.BrowserIntegrationTest.new("outside-allow-url")
            .time_limit(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const outputs = extract((state) =>
                  ["own", "other", "frame"].map(
                    (id) => state.document.getElementById(id)?.textContent ?? ""
                  ).join(", ")
                );

                export const loaded = eventually(
                  () => outputs.current === "instrumented, as served, frame loaded"
                ).within(3, "seconds");
            `)
            .run()
    }

    test "test_navigation_outside_allow_url_is_blocked" {
        root.harness.BrowserIntegrationTest.new("blocked-navigation")
            .time_limit(_secs(10))
            .specification(`
                import { always, eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks, back } from "@antithesishq/bombadil/browser/defaults/actions";

                const title = extract((state) => state.document.title);

                const attempts = extract(
                  (state) => state.document.getElementById("attempts")?.textContent ?? ""
                );

                export const neverOutside = always(() => title.current !== "Outside");

                export const returnsFromEveryAttempt = eventually(
                  () => attempts.current === "auto, redirect, scripted"
                ).within(8, "seconds");
            `)
            .run()
    }

    test "test_file_origin_instruments_its_script_files" {
        root.harness.BrowserIntegrationTest.new("file-origin-script")
            .file_origin()
            .time_limit(_secs(5))
            .expect_blocks_hit()
            .run()
    }

    test "test_blocks_resolve_through_the_source_map_of_their_script" {
        let expected: baml.json.json[] = [
            {
                "script": "/source-map/app.js",
                "function": "label",
                "line": 1,
                "column": 43,
                "source": "node_modules/label/index.js",
                "source_line": 1,
                "vendor": true,
            },
            {
                "script": "/source-map/app.js",
                "function": "label",
                "line": 1,
                "column": 54,
                "source": "node_modules/label/index.js",
                "source_line": 1,
                "vendor": true,
            },
            {
                "script": "/source-map/app.js",
                "function": "<top>",
                "line": 2,
                "column": 95,
                "source": "src/app.ts",
                "source_line": 1,
            },
            {
                "script": "/source-map/app.js",
                "function": "<top>",
                "line": 2,
                "column": 110,
                "source": "src/app.ts",
                "source_line": 1,
            },
        ];
        root.harness.BrowserIntegrationTest.new("source-map")
            .time_limit(_secs(5))
            .expect_blocks_hit()
            .expect_block_table(expected)
            .run()
    }

    test "test_action_within_iframe" {
        root.harness.BrowserIntegrationTest.new("action-within-iframe")
            .time_limit(_secs(5))
            .run()
    }

    test "test_no_action_available" {
        root.harness.BrowserIntegrationTest.new("no-action-available")
            .expect_error("no actions available")
            .run()
    }

    test "test_back_from_non_html" {
        root.harness.BrowserIntegrationTest.new("back-from-non-html")
            .time_limit(_secs(30))
            .specification(`
                import { now, next, eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks, back } from "@antithesishq/bombadil/browser/defaults/actions";

                const contentType = extract((state) => state.document.contentType);

                export const navigatesBackFromNonHtml = eventually(
                  now(() => contentType.current === "text/html")
                    .and(next(
                      now(() => contentType.current !== "text/html")
                        .and(next(
                          now(() => contentType.current === "text/html")
                        ))
                    ))
                ).within(20, "seconds");
            `)
            .run()
    }

    test "test_random_text_input" {
        root.harness.BrowserIntegrationTest.new("random-text-input")
            .specification(`
                import { now, eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks, inputs } from "@antithesishq/bombadil/browser/defaults/actions";

                const inputValue = extract((state) => {
                  const input = state.document.querySelector("#text-input");
                  return input ? input.value : "";
                });

                export const inputEventuallyHasText = eventually(
                  () => inputValue.current.length > 0
                ).within(10, "seconds");
            `)
            .run()
    }

    test "test_lone_surrogate" {
        // The run only ends, in the expected violation, once the halves in the
        // page and of the typed text have all been read as U+FFFD.
        root.harness.BrowserIntegrationTest.new("lone-surrogate")
            .expect_error("halvesNeverAllReplaced")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                export const emoji = actions(() => [
                  { TypeText: { text: { CharSet: [{ Range: [0x1f600, 0x1f64f] }] } } },
                ]);

                const halves = extract((state) => {
                  const value = state.document.querySelector("#text-input").value;
                  return [
                    state.document.querySelector("#half").textContent,
                    value.slice(0, 1),
                    value.slice(-1),
                  ];
                });

                const replacement = String.fromCharCode(0xfffd);

                export const halvesNeverAllReplaced = always(
                  () => !halves.current.every((half) => half === replacement),
                );
            `)
            .run()
    }

    test "test_lone_surrogate_in_specification" {
        // The violation needs a half typed and a half parsed, both as U+FFFD.
        root.harness.BrowserIntegrationTest.new("lone-surrogate")
            .expect_error("halvesNeverBothReplaced")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                const half = String.fromCodePoint(0x1f600).slice(0, 1);

                export const typeHalf = actions(() => [
                  { TypeText: { text: { CharSet: [{ Literal: "A" + half }] } } },
                ]);

                const serialised = extract((state) =>
                  JSON.stringify(state.document.querySelector("#half").textContent),
                );

                const typed = extract(
                  (state) => state.document.querySelector("#text-input").value,
                );

                const replacement = String.fromCharCode(0xfffd);

                export const halvesNeverBothReplaced = always(
                  () =>
                    !(
                      JSON.parse(serialised.current) === replacement &&
                      typed.current.startsWith("A" + replacement)
                    ),
                );
            `)
            .run()
    }

    test "test_textarea_backspace" {
        root.harness.BrowserIntegrationTest.new("textarea-backspace")
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                export const backspaces = actions(() => [{ PressKey: { code: 8 } }]);

                const editorValue = extract((state) => {
                  const editor = state.document.querySelector("#editor");
                  return editor ? editor.value : "";
                });

                export const editorEventuallyEmpty = eventually(
                  () => editorValue.current === ""
                ).within(10, "seconds");
            `)
            .run()
    }

    test "test_counter_state_machine" {
        root.harness.BrowserIntegrationTest.new("counter-state-machine")
            .time_limit(_secs(3))
            .specification(`
                import { now, next, always } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const counterValue = extract((state) => {
                  const element = state.document.body.querySelector("#counter");
                  return parseInt(element?.textContent ?? "0", 10);
                });

                const unchanged = now(() => {
                  const current = counterValue.current;
                  return next(() => counterValue.current === current);
                });

                const increment = now(() => {
                  const current = counterValue.current;
                  return next(() => counterValue.current === current + 1);
                });

                const decrement = now(() => {
                  const current = counterValue.current;
                  return next(() => counterValue.current === current - 1);
                });

                export const counterStateMachine = always(unchanged.or(increment).or(decrement));
            `)
            .run()
    }

    test "test_scroll_settles_before_next_state" {
        root.harness.BrowserIntegrationTest.new("scroll-race")
            .time_limit(_secs(2))
            .specification(`
                import { now, next, always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";
                import { lastAction } from "@antithesishq/bombadil/browser/defaults/actions";

                const scrollY = extract((state) => state.window.scrollY);
                const innerHeight = extract((state) => state.window.innerHeight);
                const maxScrollY = extract(
                  (state) =>
                    (state.document.body?.scrollHeight ?? 0) - state.window.innerHeight,
                );

                // Only scroll down; wait once we've reached the bottom so the runner keeps
                // evaluating the property until the time limit fires. This uses the
                // deprecated \`ScrollDown\`, which becomes a \`Scroll\`.
                export const scrollDown = actions(() => {
                  const remaining = maxScrollY.current - scrollY.current;
                  if (remaining < 1) return ["Wait"];
                  return [
                    {
                      ScrollDown: {
                        origin: { x: 400, y: innerHeight.current / 2 },
                        distance: Math.min(innerHeight.current / 2, remaining),
                      },
                    },
                  ];
                });

                // If the last action was a scroll, window.scrollY in the state that follows
                // must be offset from the previous scrollY by exactly the scroll distance.
                // If state is captured before the synthesized scroll gesture has finished,
                // this property observes a partial scroll and fails.
                //
                // TODO: this should ideally be defined using an \`until\` operator when that
                // is implemented, where the stop condition is "at end of document".
                export const scrollSettlesBeforeNextState = always(() => {
                  const previous = scrollY.current;
                  return next(() => {
                    const action = lastAction.current;
                    if (!action || typeof action !== "object") return true;
                    if (!("Scroll" in action)) return true;
                    const expected = previous + action.Scroll.delta.y;
                    return Math.abs(scrollY.current - expected) < 2;
                  });
                });
            `)
            .run()
    }

    test "test_screenshot_shows_state" {
        root.harness.BrowserIntegrationTest.new("stale-screenshot")
            .time_limit(_secs(5))
            .expect_fresh_screenshots("textShown", 20000)
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";
                import { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const textShown = extract(
                  (state) => !state.document.getElementById("text").hidden,
                );

                export const _actions = actions(() => clicks.generate());
                export const ok = always(() => textShown.current || true);
            `)
            .run()
    }

    test "test_resource_leak_detected" {
        root.harness.BrowserIntegrationTest.new("resource-leak")
            .time_limit(_secs(8))
            .expect_error("noDomLeak")
            .specification(`
                import { noResourceLeak } from "@antithesishq/bombadil/browser/extras/resources";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                export const noDomLeak = noResourceLeak({
                  metric: "dom_nodes",
                  growthLimit: 150,
                  windowMillis: 1000,
                });
            `)
            .run()
    }

    test "test_no_resource_leak" {
        root.harness.BrowserIntegrationTest.new("no-resource-leak")
            .time_limit(_secs(8))
            .specification(`
                import { noResourceLeak } from "@antithesishq/bombadil/browser/extras/resources";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                export const noDomLeak = noResourceLeak({
                  metric: "dom_nodes",
                  growthLimit: 150,
                  windowMillis: 1000,
                });
            `)
            .run()
    }

    test "test_extractor_exception_stack_trace" {
        root.harness.BrowserIntegrationTest.new("extractor-exception")
            .expect_error("\n    at throwingFunction")
            .specification(`
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                function throwingFunction() {
                  throw new Error("extractor stack trace test");
                }

                const bad = extract((state) => throwingFunction());
            `)
            .run()
    }

    test "test_wait_action" {
        root.harness.BrowserIntegrationTest.new("wait-action")
            .time_limit(_secs(3))
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                export const waits = actions(() => ["Wait"]);

                const counterValue = extract((state) => {
                  const element = state.document.body.querySelector("#counter");
                  return parseInt(element?.textContent ?? "0", 10);
                });

                export const counterNeverChanges = always(() => counterValue.current === 0);
            `)
            .run()
    }

    test "test_double_click" {
        root.harness.BrowserIntegrationTest.new("double-click")
            .time_limit(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract, getFingerprint } from "@antithesishq/bombadil/browser";

                const counterValue = extract((state) => {
                  const element = state.document.body.querySelector("#counter");
                  return parseInt(element?.textContent ?? "0", 10);
                });

                const fingerprint = extract((state) => {
                  return getFingerprint(state.document.getElementById( "double-click-target"));
                });

                export const doubleClicks = actions(() => [
                  {
                    DoubleClick: {
                      fingerprint: fingerprint.current,
                      point: { x: 400, y: 300 },
                      delayMillis: 100,
                    },
                  },
                ]);

                export const counterIncreases = eventually(() => counterValue.current > 0);
            `)
            .run()
    }

    test "test_hover" {
        root.harness.BrowserIntegrationTest.new("hover")
            .time_limit(_secs(5))
            .expect_error("menuOpensOnlyAfterPress")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract, getFingerprint } from "@antithesishq/bombadil/browser";

                const menuOpen = extract((state) => {
                  return !state.document.getElementById("menu").hidden;
                });

                const pressCount = extract((state) => {
                  const element = state.document.getElementById("presses");
                  return parseInt(element?.textContent ?? "0", 10);
                });

                const target = extract((state) => {
                  const element = state.document.getElementById("hover-target");
                  const rect = element.getBoundingClientRect();
                  return {
                    fingerprint: getFingerprint(element),
                    point: {
                      x: rect.left + rect.width / 2,
                      y: rect.top + rect.height / 2,
                    },
                  };
                });

                export const hovers = actions(() => [{ Hover: target.current }]);

                // Violated only by a hover that opens the menu and presses nothing.
                export const menuOpensOnlyAfterPress = always(
                  () => !menuOpen.current || pressCount.current > 0,
                );
            `)
            .run()
    }

    test "test_hover_default" {
        root.harness.BrowserIntegrationTest.new("hover-default")
            .time_limit(_secs(5))
            .expect_error("itemsStayHidden")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { hovers } from "@antithesishq/bombadil/browser/defaults/actions";

                const itemsShown = extract((state) => {
                  const items = state.document.getElementById("items");
                  return items !== null && state.window.getComputedStyle(items).display !== "none";
                });

                export const itemsStayHidden = always(() => !itemsShown.current);
            `)
            .run()
    }

    test "test_extractor_guard" {
        root.harness.BrowserIntegrationTest.new("extractor-guard")
            .expect_error("Cannot access cell.current from within an extractor")
            .specification(`
                import { actions, extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                // First extractor
                const foo = extract((state) => state.document.title);

                // Second extractor tries to access the first - this should fail
                const bar = extract((state) => foo.current);
            `)
            .run()
    }

    test "test_module_script" {
        root.harness.BrowserIntegrationTest.new("module-script")
            .time_limit(_secs(5))
            .specification(`
                import { now } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const outputText = extract((state) => {
                  const output = state.document.querySelector("#output");
                  return output ? output.textContent : "";
                });

                export const moduleLoaded = now(() => {
                  return outputText.current === "ES module loaded successfully";
                });
            `)
            .run()
    }

    test "test_snapshot_references_in_violation" {
        root.harness.BrowserIntegrationTest.new("snapshot-references")
            .expect_error("pageValue =")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const pageValue = extract((state) => {
                  return parseInt(
                    state.document.querySelector("#value")?.textContent ?? "0", 10
                  );
                });

                export const valueShouldStayZero = always(
                  () => pageValue.current === 0
                );
            `)
            .run()
    }

    test "test_module_script_external" {
        root.harness.BrowserIntegrationTest.new("module-script-external")
            .time_limit(_secs(5))
            .specification(`
                import { now } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const outputText = extract((state) => {
                  const output = state.document.querySelector("#output");
                  return output ? output.textContent : "";
                });

                export const moduleLoaded = now(() => {
                  return outputText.current === "External ES module loaded successfully";
                });
            `)
            .run()
    }

    test "test_no_interception_without_instrumentation" {
        root.harness.BrowserIntegrationTest.new("module-script-external")
            .instrumentation(
                bombadil_browser.instrumentation.InstrumentationConfig.none(),
            )
            .time_limit(_secs(5))
            .specification(`
                import { now } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                // Chromium reports an empty protocol for responses we fulfilled through
                // interception, so a non-empty one means the response came from the network.
                const protocols = extract((state) =>
                  state.window.performance
                    .getEntries()
                    .filter(
                      (entry) =>
                        entry.entryType === "navigation" || entry.name.endsWith("/script.js"),
                    )
                    .map((entry) => entry.nextHopProtocol),
                );

                export const servedByNetwork = now(() => {
                  return (
                    protocols.current.length === 2 &&
                    protocols.current.every((protocol) => protocol !== "")
                  );
                });
            `)
            .run()
    }

    test "test_service_worker" {
        root.harness.BrowserIntegrationTest.new("service-worker")
            .time_limit(_secs(10))
            // A worker that fetches during install never activates under virtual time.
            .virtual_time_policy(null)
            // Only script.js has blocks, so a block hit means the page ran the
            // instrumented script and not the worker's cached copy.
            .instrumentation(bombadil_browser.instrumentation.InstrumentationConfig {
                instrument_files: true,
                instrument_inline: false,
            })
            .expect_blocks_hit()
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const count = extract((state) =>
                  Number(state.document.querySelector("#count")?.textContent)
                );

                export const scriptHandlesClicks = eventually(
                  () => count.current > 0
                ).within(8, "seconds");
            `)
            .run()
    }

    test "test_time_limit" {
        root.harness.BrowserIntegrationTest.new("time-limit")
            .time_limit(_secs(5))
            .specification(`
                import { always } from "@antithesishq/bombadil";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";
                export const neverDone = always(() => true);
            `)
            .run()
    }

    test "test_file_download" {
        root.harness.BrowserIntegrationTest.new("file-download")
            .time_limit(_secs(10))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const messageText = extract((state) => {
                  const message = state.document.querySelector("#message");
                  return message ? message.textContent : "";
                });

                export const downloadCompletes = eventually(
                  () => messageText.current === "you have downloaded the file"
                );
            `)
            .run()
    }

    test "test_file_picker" {
        let tmp_dir = baml.fs.make_temp_dir("bombadil-file-picker-");
        defer {
            baml.fs.remove_dir_all(tmp_dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let file_path = `${tmp_dir}/upload.txt`;
        baml.fs.write(file_path, "test file content");

        let specification = `
            import { eventually } from "@antithesishq/bombadil";
            import { actions, extract, weighted } from "@antithesishq/bombadil/browser";
            export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

            const statusText = extract((state) => {
              const status = state.document.querySelector("#status");
              return status ? status.textContent : "";
            });

            const fileIsSet = extract((state) => {
              const input = state.document.querySelector("#file-input");
              return input && input.files && input.files.length > 0;
            });

            export const fileActions = actions(() => {
              if (fileIsSet.current) return [];
              return [
                {
                  SetFileInputFiles: {
                    selector: "#file-input",
                    files: ["${file_path}"],
                  },
                },
              ];
            });

            export const fileUploaded = eventually(
              () => statusText.current === "you have uploaded a file"
            ).within(20, "seconds");
        `;

        root.harness.BrowserIntegrationTest.new("file-picker")
            .time_limit(_secs(30))
            .specification(specification)
            .run()
    }

    test "test_granted_permissions" {
        root.harness.BrowserIntegrationTest.new("granted-permissions")
            .time_limit(_secs(5))
            .specification(`
                import { now } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const notificationPermission = extract((state) => {
                  const element = state.document.querySelector("#notification-permission");
                  return element ? element.textContent : "";
                });

                const geolocationPermission = extract((state) => {
                  const element = state.document.querySelector("#geolocation-permission");
                  return element ? element.textContent : "";
                });

                export const notificationsGranted = now(() => {
                  return notificationPermission.current === "notifications: granted";
                });

                export const geolocationGranted = now(() => {
                  return geolocationPermission.current === "geolocation: granted";
                });
            `)
            // chrome-headless-shell always reports notifications as denied.
            .requires_full_browser()
            .grant_permissions(["notifications", "geolocation"])
            .run()
    }

    test "test_extra_headers" {
        root.harness.BrowserIntegrationTest.new("fetch-headers")
            .extra_headers({ "Authorization": "Bearer bombadil" })
            .time_limit(_secs(15))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const loaded = extract((state) => {
                  return state.document.querySelector('#secret-loaded') !== null;
                });

                export const secretResourceLoaded = eventually(
                  () => loaded.current === true
                ).within(10, "seconds");
            `)
            .run()
    }

    test "test_sse_message" {
        root.harness.BrowserIntegrationTest.new("sse-message")
            .time_limit(_secs(15))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions,extract } from "@antithesishq/bombadil/browser";

                export const waits = actions(() => ["Wait"]);

                const sse_messages = extract((state) => {
                  return Array.from(
                    state.document.querySelectorAll('#sse-message>li')
                  ).map((item) => item.textContent);
                });

                export const sseMessageReceived = eventually(
                  () => sse_messages.current.includes("message: hi!")
                ).within(10, "seconds");
            `)
            .run()
    }

    test "test_ws_message" {
        root.harness.BrowserIntegrationTest.new("ws-message")
            .time_limit(_secs(15))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                export const waits = actions(() => ["Wait"]);

                const conversation = extract((state) => {
                  const container = state.document.querySelector('#ws-conversation');
                  const messages = Array.from(
                    state.document.querySelectorAll('#ws-conversation>li')
                  ).map((item) => item.textContent);
                  return { name: container?.getAttribute("data-name") ?? null, messages };
                });

                export const greetedByName = eventually(() => {
                  const { name, messages } = conversation.current;
                  return name !== null && messages.includes(\`server: Nice to meet you \${name}\`);
                }).within(10, "seconds");
            `)
            .run()
    }

    test "test_cookies" {
        root.harness.BrowserIntegrationTest.new("fetch-headers")
            .cookies([
                bombadil_browser.cookie.BrowserCookie.parse("session=bombadil"),
            ])
            .time_limit(_secs(15))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const cookieSet = extract((state) => {
                  return state.document.cookie.includes("session=bombadil");
                });

                export const sessionCookiePresent = eventually(
                  () => cookieSet.current === true
                ).within(10, "seconds");
            `)
            .run()
    }

    test "test_cookie_domain" {
        root.harness.BrowserIntegrationTest.new("cookie-domain")
            .cookies([
                bombadil_browser.cookie.BrowserCookie.parse("session=bombadil; Domain=localhost"),
            ])
            .allow_urls([
                bombadil_browser.match_pattern.MatchPattern.parse("http://localhost/*"),
            ])
            .time_limit(_secs(15))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const cookieOk = extract((state) => {
                  const el = state.document.querySelector("#cookie-ok");
                  return el != null && (el as HTMLElement).offsetParent !== null;
                });

                export const sessionCookieOnOtherPort = eventually(
                  () => cookieOk.current === true
                ).within(10, "seconds");
            `)
            .run()
    }

    test "test_allow_url_subdomain" {
        root.harness.BrowserIntegrationTest.new("subdomain-origin")
            .allow_urls([
                bombadil_browser.match_pattern.MatchPattern.parse("*://*.localhost:*/*"),
            ])
            .time_limit(_secs(15))
            .specification(SUBDOMAIN_ALLOW_URL_SPEC)
            .run()
    }

    test "test_allow_url_required_for_subdomain_wait" {
        root.harness.BrowserIntegrationTest.new("subdomain-origin")
            .expect_error("no actions available")
            .time_limit(_secs(15))
            .specification(SUBDOMAIN_DISALLOWED_SPEC)
            .run()
    }

    test "test_file_origin_allows_its_own_query_string" {
        root.harness.BrowserIntegrationTest.new("file-origin-query")
            .file_origin()
            .time_limit(_secs(15))
            .specification(FILE_ORIGIN_QUERY_SPEC)
            .run()
    }

    test "test_file_origin_excludes_sibling_files" {
        root.harness.BrowserIntegrationTest.new("file-origin-sibling")
            .file_origin()
            .expect_error("no actions available")
            .time_limit(_secs(15))
            .specification(FILE_ORIGIN_KEEP_RUNNING_SPEC)
            .run()
    }

    test "test_allow_url_opens_up_the_file_directory" {
        let directory =
            root.harness.BrowserIntegrationTest.fixture_directory("file-origin-sibling");
        root.harness.BrowserIntegrationTest.new("file-origin-sibling")
            .file_origin()
            .allow_urls([
                bombadil_browser.match_pattern.MatchPattern.parse(`file://${directory}/*`),
            ])
            .time_limit(_secs(15))
            .specification(FILE_ORIGIN_SIBLING_SPEC)
            .run()
    }

    test "test_confirm_dialog" {
        root.harness.BrowserIntegrationTest.new("confirm-dialog")
            .time_limit(_secs(5))
            .specification(`
                import { now } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const message = extract((state) => {
                  const element = state.document.querySelector("#message");
                  return element ? element.textContent : "";
                });

                export const dialogWasAccepted = now(
                  () => message.current === "dialog accepted"
                );
            `)
            .run()
    }

    test "test_disabled_clicks" {
        root.harness.BrowserIntegrationTest.new("disabled-clicks")
            .expect_error("no actions available")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                export const keepRunning = always(() => true);
            `)
            .run()
    }

    test "test_mouse_drag" {
        root.harness.BrowserIntegrationTest.new("mouse-drag")
            .time_limit(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                const status = extract((state) => {
                  const element = state.document.body.querySelector("#status");
                  return element?.textContent ?? "";
                });

                export const drag = actions(() => [
                  {
                    MouseDrag: {
                      from: { x: 100, y: 200 },
                      to: { x: 400, y: 200 },
                      steps: 5,
                      delayMillis: 10,
                    },
                  },
                ]);

                export const wasDragged = eventually(() => status.current === "dragged");
            `)
            .run()
    }

    test "test_set_viewport" {
        root.harness.BrowserIntegrationTest.new("set-viewport")
            .time_limit(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                const size = extract((state) => {
                  const element = state.document.body.querySelector("#size");
                  return element?.textContent ?? "";
                });

                export const resize = actions(() => [
                  { SetViewport: { width: 1024, height: 768 } },
                ]);

                export const viewportApplied = eventually(() => size.current === "1024x768");
            `)
            .run()
    }

    test "test_media_queries" {
        root.harness.BrowserIntegrationTest.new("media-queries")
            .time_limit(_secs(10))
            .specification(`
                import { always, eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                import {
                  mediaQueriesActive,
                  viewports,
                } from "@antithesishq/bombadil/browser/defaults/actions";

                export { viewports };

                const queries: [string, (width: number) => boolean][] = [
                  ["(min-width: 300px)", (width) => width >= 300],
                  ["(400px <= width < 2000px)", (width) => width >= 400 && width < 2000],
                  ["(min-width: 600px)", (width) => width >= 600],
                  ["screen and (max-width: 600px)", (width) => width <= 600],
                  ["(max-width: 899px)", (width) => width <= 899],
                  ["(min-width: 75em)", (width) => width >= 1200],
                  ["(width >= 1500px)", (width) => width >= 1500],
                  ["(min-width: 1700px)", (width) => width >= 1700],
                  ["(min-width: 1800px)", (width) => width >= 1800],
                ];

                const widthInner = extract((state) => state.window.innerWidth);

                export const activeQueriesFollowWidth = always(() => {
                  const expected = queries
                    .filter(([, matches]) => matches(widthInner.current))
                    .map(([text]) => text)
                    .sort();
                  return JSON.stringify(mediaQueriesActive.current) === JSON.stringify(expected);
                });

                export const reachesCrossOriginQuery = eventually(() =>
                  mediaQueriesActive.current.includes("(min-width: 1700px)"),
                );
            `)
            .run()
    }

    test "test_custom_element_slot" {
        root.harness.BrowserIntegrationTest.new("custom-element-slot")
            .time_limit(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const isDone = extract((state) => {
                  const element = state.document.getElementById("result");
                  return element?.textContent === "Done";
                });

                export const eventuallyDone = eventually(() => isDone.current);
            `)
            .run()
    }

    test "test_custom_action" {
        root.harness.BrowserIntegrationTest.new("custom-action")
            .time_limit(_secs(10))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { actions, extract, registerCustomAction } from "@antithesishq/bombadil/browser";

                const counter = extract((state) => {
                  const element = state.document.getElementById("counter");
                  return parseInt(element?.textContent ?? "0", 10);
                });

                const result = extract((state) => {
                  const element = state.document.getElementById("result");
                  return element?.textContent ?? "";
                });

                const multiplyCounter = registerCustomAction(
                  "multiplyCounter",
                  async (_window, _document, factor: number, ignore: bool) => {
                    const resultElement = document.getElementById("result");
                    if (resultElement && !ignore) {
                      resultElement.textContent = (counter.current * factor).toString();
                    }
                  });

                export const _actions = actions(() => {
                  if (result.current === "") {
                    return [multiplyCounter(2, false)];
                  }
                  return ["Wait"];
                });

                export const counterDoubled = eventually(() =>
                  result.current === "10"
                ).within(5, "seconds");
            `)
            .run()
    }

    test "test_back_forward" {
        root.harness.BrowserIntegrationTest.new("back-forward")
            .time_limit(_secs(5))
            .specification(`
                import { eventually, always } from "@antithesishq/bombadil";
                import { branch } from "@antithesishq/bombadil/actions";
                import { actions, extract } from "@antithesishq/bombadil/browser";
                import { clicks, back, forward, lastAction } from "@antithesishq/bombadil/browser/defaults/actions";

                export const _actions = actions(() => {
                  if (lastAction.current === null) {
                    return clicks.generate();
                  }
                  return branch([[1, back.generate()], [1, forward.generate()]]);
                });

                // export const eventuallyDone = eventually(() => lastAction.current == "Forward");
                export const ok = always(() => true);
            `)
            .run()
    }

    test "test_back_forward_cache" {
        root.harness.BrowserIntegrationTest.new("back-forward")
            .time_limit(_secs(10))
            .state_interval_max(_secs(5))
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { weighted } from "@antithesishq/bombadil/browser";
                import { clicks, back, forward } from "@antithesishq/bombadil/browser/defaults/actions";

                export const history = weighted([[1, clicks], [3, back], [3, forward]]);

                export const ok = always(() => true);
            `)
            .run()
    }

    test "test_opens_tabs" {
        root.harness.BrowserIntegrationTest.new("opens-tabs")
            .state_interval_max(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const count = extract((state) =>
                  parseInt(state.document.querySelector("#counter").textContent, 10)
                );

                // Each click opens a popup or a new tab. The driven page must stay in front.
                export const keepsGoing = eventually(() => count.current >= 10).within(
                  20,
                  "seconds"
                );
            `)
            .run()
    }

    test "test_debugger_in_handler" {
        root.harness.BrowserIntegrationTest.new("debugger-in-handler")
            .state_interval_max(_secs(5))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                export { clicks } from "@antithesishq/bombadil/browser/defaults/actions";

                const count = extract((state) =>
                  parseInt(state.document.querySelector("#counter").textContent, 10)
                );

                // Each click pauses with a \`debugger;\` statement. We expect the browser driver to resume and
                // continue.
                export const handlerCompletes = eventually(() => count.current >= 3).within(
                  10,
                  "seconds"
                );
            `)
            .run()
    }

    test "test_load_while_paused" {
        root.harness.BrowserIntegrationTest.new("load-while-paused")
            .time_limit(_secs(30))
            .state_interval_max(_secs(10))
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract } from "@antithesishq/bombadil/browser";

                const complete = extract((state) => state.document.readyState === "complete");

                // Every full load is a chance for load events to arrive while paused.
                export const reloads = actions(() => (complete.current ? ["Reload"] : ["Wait"]));

                // Keeps the page paused for longer.
                export const slow = always(() => {
                  const start = Date.now();
                  while (Date.now() - start < 100) {}
                  return true;
                });
            `)
            .run()
    }

    test "test_recovers_from_blocked_main_thread" {
        // The page blocks its main thread for longer than a CDP command's
        // timeout. The run must keep taking actions once it recovers, which
        // violates the property.
        root.harness.BrowserIntegrationTest.new("blocked-main-thread")
            .time_limit(_secs(30))
            .expect_error("stillBlocked")
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract, getFingerprint } from "@antithesishq/bombadil/browser";

                const fingerprint = extract((state) =>
                  getFingerprint(state.document.getElementById("target")),
                );
                const clicks = extract((state) =>
                  Number(state.document.getElementById("clicks")?.textContent ?? "0"),
                );

                export const click = actions(() => [
                  { Click: { fingerprint: fingerprint.current, point: { x: 400, y: 300 } } },
                ]);

                export const stillBlocked = always(() => clicks.current < 3);
            `)
            .run()
    }

    test "test_hit_test" {
        root.harness.BrowserIntegrationTest.new("hit-test")
            .time_limit(_secs(30))
            .specification(`
                import { eventually } from "@antithesishq/bombadil";
                import { extract } from "@antithesishq/bombadil/browser";
                import { queryAll } from "@antithesishq/bombadil/browser/dom";
                export { clicks, scroll } from "@antithesishq/bombadil/browser/defaults/actions";
                export { noUncaughtExceptions } from "@antithesishq/bombadil/browser/defaults/properties";

                const TARGET_COUNT = 9;

                const clicked = extract(
                  (state) =>
                    queryAll(state.document.body, "button, a").filter(
                      (element) => element.textContent === "clicked",
                    ).length,
                );

                export const targetsAreClicked = eventually(
                  () => clicked.current === TARGET_COUNT,
                ).within(27, "seconds");
            `)
            .run()
    }

    test "test_generated_ids" {
        root.harness.BrowserIntegrationTest.new("generated-ids")
            .time_limit(_secs(5))
            .specification(`
                import { always } from "@antithesishq/bombadil";
                import { actions, extract, getFingerprint } from "@antithesishq/bombadil/browser";

                const ids = extract((state) =>
                  Array.from(state.document.querySelectorAll("div")).map((element) => ({
                    generated: element.classList.contains("generated"),
                    attribute: element.id,
                    fingerprint: getFingerprint(element).id,
                  })),
                );

                export const reload = actions(() => ["Reload"]);

                export const onlyGeneratedIdsAreDropped = always(
                  () =>
                    ids.current.length === 17 &&
                    ids.current.every(({ generated, attribute, fingerprint }) =>
                      generated ? fingerprint === null : fingerprint === attribute,
                    ),
                );
            `)
            .run()
    }
}
