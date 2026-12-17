// Browser test execution strategy (random walk & deterministic trace reproduction).
// Port of `lib/bombadil-browser/src/strategy.rs`.

/// Random walk exploration mode.
class TestModeRandomWalk {}

/// Deterministic replay of a recorded action sequence.
class TestModeReproduce {
    actions: bombadil.model.Recorded<root.browser.actions.BrowserAction>[],
}

/// Execution mode for `TestStrategy`.
type TestMode = TestModeRandomWalk | TestModeReproduce;

/// Why a browser test run stopped.
enum ExitReason {
    ExitOnViolation,
    TimeLimit,
    Stalled,
    Interrupted,
    Reproduced,
    AllDefinite,
}

/// Summary returned when `TestStrategy` stops a run.
class TestResult {
    exit_reason: ExitReason,
    violations_count: int,
}

/// Error raised by browser test strategy helpers.
class TestError {
    message: string,

    function new(message: string) -> TestError throws never {
        TestError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Strategy driving action selection, URL-boundary filtering, and stop conditions
/// for `bombadil.runner.run` over a `BrowserSession`.
class TestStrategy {
    rng: baml.random.Rng,
    mode: TestMode,
    exit_on_violation: bool,
    test_start: bombadil_schema.Time?,
    deadline: baml.time.Instant?,
    allow_urls: root.match_pattern.MatchPattern[],
    violations_count: int,
    quiet: bool,

    function is_url_allowed(self, url: baml.url.Url) -> bool throws never {
        self.allow_urls.some((pattern) -> { pattern.matches(url) })
    }

    function exclude_disallowed_urls(
        self,
        state: root.browser.state.BrowserState,
        tree: bombadil.tree.Tree<root.browser.actions.BrowserActionTemplate>,
    ) -> bombadil.tree.Tree<root.browser.actions.BrowserActionTemplate> throws never {
        if (!self.is_url_allowed(state.url)) {
            // If we've already ended up at a disallowed URL, force a backwards
            // navigation if possible.
            return tree.filter((a) -> { a.kind is root.browser.actions.ActionBack });
        }
        // Preemptively drop clicks that would take us to a disallowed URL.
        tree.filter((a) -> {
            let href: string? = match (a.kind) {
                let c: root.browser.actions.ActionClick<bombadil.render.RangeInclusive<float>> =>
                    c.fingerprint.href,
                let dc: root.browser.actions.ActionDoubleClick<
                    bombadil.render.RangeInclusive<float>,
                > => dc.fingerprint.href,
                _ => null,
            };
            let target_href = href ?? return true;
            let resolved: baml.url.Url? = root.url
                .parse_browser_url(target_href, state.url) catch (_) {
                    baml.url.Error => null,
                };
            match (resolved) {
                let u: baml.url.Url => self.is_url_allowed(u),
                null => true,
            }
        })
    }

    function pick_action(
        self,
        leaves: bombadil.tree.Leaves<root.browser.actions.BrowserActionTemplate>,
    ) -> bombadil.model.Picked<root.browser.actions.BrowserAction>
        throws bombadil.driver.DriverError
    {
        if (!leaves.as_slice()) {
            throw bombadil.driver.DriverError.new("no actions available");
        }
        match (self.mode) {
            TestModeRandomWalk => {
                let chosen = leaves.pick(self.rng) catch (e) {
                    bombadil.tree.TreeError => throw bombadil.driver.DriverError.new(e.message),
                };
                bombadil.model.Picked.generate<
                    root.browser.actions.BrowserAction,
                    root.browser.actions.BrowserActionTemplate,
                >(chosen, self.rng)
            },
            let repro: TestModeReproduce => {
                let original = repro.actions.shift()
                    ?? throw bombadil.driver.DriverError.new(
                        "no remaining actions in prefix to apply (this is a bug)",
                    );
                let template = bombadil.model
                    .accepting_key<
                        root.browser.actions.BrowserAction,
                        root.browser.actions.BrowserActionTemplate,
                    >(leaves, original);
                if let key: bombadil_schema.ActionKey = template {
                    return bombadil.model.Picked {
                        action: original.action,
                        template: key,
                    };
                }
                let available = leaves
                    .as_slice()
                    .map((pair) -> { bombadil.render.formatted(pair.0) })
                    .join("\n");
                baml.io.println(
                    `\n${bombadil.styled.red(bombadil.styled.bold("no match for original:"))}\n\n${bombadil.render.formatted(original.action)}\n\n${bombadil.styled.red(bombadil.styled.bold("in the set of available actions:"))}\n\n${available}\n`,
                );
                throw bombadil.driver.DriverError.new("reproduction and original test diverged!");
            },
        }
    }

    function _stop_reason(
        self,
        state: root.browser.state.BrowserState,
        all_definite: bool,
    ) -> ExitReason? throws never {
        if (self.violations_count > 0 && self.exit_on_violation) {
            return ExitReason.ExitOnViolation;
        }
        if (all_definite) {
            log.info("all properties are definite, stopping");
            return ExitReason.AllDefinite;
        }
        if let repro: TestModeReproduce = self.mode {
            if (!repro.actions) {
                return ExitReason.Reproduced;
            }
        }
        if let dl: bombadil_schema.Time = self.deadline() {
            if (state.timestamp() >= dl) {
                log.info("time limit reached, stopping");
                return ExitReason.TimeLimit;
            }
        }
        null
    }

    implements bombadil.runner.RunStrategy<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    > {
        type StopValue = TestResult;

        function on_new_state(
            self,
            state: root.browser.state.BrowserState,
            leaves: bombadil.tree.Leaves<root.browser.actions.BrowserActionTemplate>,
            last_action: root.browser.actions.BrowserAction?,
            snapshots: bombadil_schema.Snapshot[],
            properties: bombadil.runner.PropertiesState,
        ) -> bombadil.runner.ControlFlow<
            TestResult,
            bombadil.model.Picked<root.browser.actions.BrowserAction>,
        > throws bombadil.driver.DriverError {
            let test_start = self.test_start ?? {
                let t = bombadil_schema.Time.from_system_time(state.timestamp);
                self.test_start = t;
                t
            };

            self.violations_count += properties.violations.length();
            if (!self.quiet) {
                for (let violation in properties.violations) {
                    log.info(`violation of property \`${violation.name}\``);
                    let api_violation = violation.to_schema();
                    let markup = bombadil_schema.markup.render_violation(api_violation);
                    let text = bombadil.styled.markup_to_styled(markup, test_start);
                    let heading = bombadil.styled.red(
                        bombadil.styled.bold(`${violation.name} was violated:`),
                    );
                    baml.io.println(`\n${heading}\n\n${text}\n`);
                }
            }

            if let reason: ExitReason = self._stop_reason(state, properties.all_definite) {
                return bombadil.runner.ControlFlowStop {
                    value: TestResult {
                        exit_reason: reason,
                        violations_count: self.violations_count,
                    },
                };
            }

            let picked = self.pick_action(leaves);
            let state_us = state.timestamp().as_micros();
            let start_us = test_start.as_micros();
            let delta_us = if (state_us >= start_us) {
                state_us - start_us
            } else {
                0n
            };
            let elapsed = baml.time.Duration.from_microseconds(delta_us);
            if (!self.quiet) {
                baml.io.println(
                    `${bombadil.render.formatted(elapsed)} ${bombadil.render.formatted(picked.action)}`,
                );
            }
            bombadil.runner.ControlFlowContinue { value: picked }
        }

        function deadline(self) -> bombadil_schema.Time? {
            match (self.deadline) {
                let dl: baml.time.Instant => bombadil_schema.Time.from_system_time(dl),
                null => null,
            }
        }

        function on_time_limit(self) -> TestResult {
            TestResult {
                exit_reason: ExitReason.TimeLimit,
                violations_count: self.violations_count,
            }
        }

        function on_stalled(self) -> TestResult {
            TestResult {
                exit_reason: ExitReason.Stalled,
                violations_count: self.violations_count,
            }
        }

        function constrain(
            self,
            state: root.browser.state.BrowserState,
            tree: bombadil.tree.Tree<root.browser.actions.BrowserActionTemplate>,
        ) -> bombadil.tree.Tree<root.browser.actions.BrowserActionTemplate> {
            self.exclude_disallowed_urls(state, tree)
        }

        function on_interrupted(self) -> TestResult {
            TestResult {
                exit_reason: ExitReason.Interrupted,
                violations_count: self.violations_count,
            }
        }
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/strategy.rs)
// ============================================================================

testset "strategy" {
    // The recorded key wins over an earlier template that also accepts the action.
    test "reproduced_action_keeps_its_recorded_template" {
        let text = root.browser.actions.BrowserActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.text(
                bombadil.render.RangeInclusive.new(1, 100),
            ),
        );
        let email = root.browser.actions.BrowserActionTemplate.type_text(
            bombadil.specification.generators.StringGenerator.email(),
        );
        let picked = bombadil.model.Picked {
            action: root.browser.actions.BrowserAction.type_text("tom@example.com"),
            template: bombadil.model
                .action_key<
                    root.browser.actions.BrowserAction,
                    root.browser.actions.BrowserActionTemplate,
                >(email),
        };
        let tree = bombadil.tree.Tree.branch([
            (1, bombadil.tree.Tree.leaf(text)),
            (1, bombadil.tree.Tree.leaf(email)),
        ]);
        let recorded = bombadil.model.Recorded {
            action: picked.action,
            template: picked.template,
        };
        let strategy = TestStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(0)),
            mode: TestModeReproduce {
                actions: [recorded],
            },
            exit_on_violation: false,
            test_start: null,
            deadline: null,
            allow_urls: [],
            violations_count: 0,
            quiet: true,
        };
        assert.equal(strategy.pick_action(tree.leaves()), picked)
    }

    test "strategy_callbacks_and_empty_leaves_error" {
        let dl = baml.time.Instant.now();
        let strategy = TestStrategy {
            rng: baml.random.Xoshiro256PlusPlus.new(seed = hegel_test.seed_to_bytes(1)),
            mode: TestModeRandomWalk {},
            exit_on_violation: true,
            test_start: null,
            deadline: dl,
            allow_urls: [root.match_pattern.MatchPattern.parse("https://app.test/*")],
            violations_count: 2,
            quiet: true,
        };
        assert.equal(
            strategy.deadline(),
            bombadil_schema.Time.from_system_time(dl),
        );
        assert.equal(strategy.on_time_limit(), TestResult {
            exit_reason: ExitReason.TimeLimit,
            violations_count: 2,
        });
        assert.equal(strategy.on_stalled(), TestResult {
            exit_reason: ExitReason.Stalled,
            violations_count: 2,
        });
        assert.equal(strategy.on_interrupted(), TestResult {
            exit_reason: ExitReason.Interrupted,
            violations_count: 2,
        });
        assert.is_true(
            strategy.is_url_allowed(baml.url.parse("https://app.test/home")),
        );
        assert.is_true(
            !strategy.is_url_allowed(baml.url.parse("https://other.test/home")),
        );

        let empty_leaves =
            bombadil.tree.Tree.branch<root.browser.actions.BrowserActionTemplate>([]).leaves();
        let err = {
            strategy.pick_action(empty_leaves);
            ""
        } catch (e) {
            bombadil.driver.DriverError => e.to_string(),
        };
        assert.equal(err, "no actions available")
    }
}
