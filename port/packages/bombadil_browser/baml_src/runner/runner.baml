// Browser test runner entrypoints wrapping `bombadil.runner.run`.
// Port of `lib/bombadil-browser/src/runner.rs`.

type ControlFlow<T, A> = bombadil.runner.ControlFlow<T, A>;

type ControlFlowContinue<A> = bombadil.runner.ControlFlowContinue<A>;

type ControlFlowStop<T> = bombadil.runner.ControlFlowStop<T>;

type PropertyViolation = bombadil.runner.PropertyViolation;

type PropertiesState = bombadil.runner.PropertiesState;

type RunStrategy<A, T, St> = bombadil.runner.RunStrategy<A, T, St>;

/// Executes an already-initialized `BrowserSession` with `strategy`, `verifier`,
/// and `trace_writer` via `bombadil.runner.run`.
function run<
    S extends bombadil.runner.RunStrategy<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    >,
    W extends bombadil.driver.TraceWriter<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    >,
>(
    session: root.driver.BrowserSession,
    strategy: S,
    verifier: bombadil.driver.StepVerifier<root.browser.actions.BrowserActionTemplate>,
    trace_writer: W,
    templates: bombadil.model.TemplateRegistry?,
    weights: bombadil.model.WeightsRun<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
    >?,
    interrupted: bombadil.driver.AtomicBool,
) -> S.StopValue throws bombadil.driver.DriverError {
    bombadil.runner
        .run<
            root.browser.actions.BrowserAction,
            root.browser.actions.BrowserActionTemplate,
            root.browser.state.BrowserState,
            root.driver.BrowserSession,
            S,
            W,
        >(
            session,
            strategy,
            verifier,
            trace_writer,
            templates,
            weights,
            interrupted,
        )
}

/// Launches a browser test session using a pre-bundled specification script.
function launch_with_bundle<
    S extends bombadil.runner.RunStrategy<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    >,
    W extends bombadil.driver.TraceWriter<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    >,
>(
    run_id: bombadil.driver.RunId,
    origin: baml.url.Url,
    specification_bundle: string,
    browser_options: root.browser_options.BrowserOptions,
    debugger_options: root.driver.DebuggerOptions,
    blocks: root.instrumentation.BlockRegistry,
    trace_writer: W,
    templates: bombadil.model.TemplateRegistry?,
    interrupted: bombadil.driver.AtomicBool,
    strategy: S,
) -> S.StopValue throws bombadil.driver.DriverError {
    let verifier = bombadil.specification.verifier
        .new_verifier<root.browser.actions.BrowserActionTemplate>(specification_bundle) catch (e) {
            bombadil.specification.result.SpecificationError => throw e.to_driver_error(),
        };
    let driver = root.driver.BrowserDriver {
        origin: origin,
        browser_options: browser_options,
        debugger_options: debugger_options,
        specification_bundle: specification_bundle,
        blocks: blocks,
    };
    let session = driver.new_session(run_id);
    run<S, W>(
        session,
        strategy,
        verifier,
        trace_writer,
        templates,
        null,
        interrupted,
    )
}

/// Bundles `specification` from the current directory and launches a browser test run.
function launch<
    S extends bombadil.runner.RunStrategy<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    >,
    W extends bombadil.driver.TraceWriter<
        root.browser.actions.BrowserAction,
        root.browser.actions.BrowserActionTemplate,
        root.browser.state.BrowserState,
    >,
>(
    run_id: bombadil.driver.RunId,
    origin: baml.url.Url,
    specification: bombadil.specification.verifier.Specification,
    browser_options: root.browser_options.BrowserOptions,
    debugger_options: root.driver.DebuggerOptions,
    blocks: root.instrumentation.BlockRegistry,
    trace_writer: W,
    templates: bombadil.model.TemplateRegistry?,
    interrupted: bombadil.driver.AtomicBool,
    strategy: S,
) -> S.StopValue throws bombadil.driver.DriverError {
    let specification_bundle = specification.bundle(base_dir = ".") catch (e) {
        bombadil.specification.result.SpecificationError => throw e.to_driver_error(),
    };
    launch_with_bundle<S, W>(
        run_id,
        origin,
        specification_bundle,
        browser_options,
        debugger_options,
        blocks,
        trace_writer,
        templates,
        interrupted,
        strategy,
    )
}
