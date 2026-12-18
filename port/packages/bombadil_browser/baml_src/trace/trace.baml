// Browser trace entry conversion to `bombadil_schema.browser.BrowserTraceEntry`.
// Port of `lib/bombadil-browser/src/trace/mod.rs`.

type PropertyViolation = bombadil.runner.PropertyViolation;

/// Browser trace record ready to convert to `bombadil_schema.browser.BrowserTraceEntry`.
class TraceEntry {
    timestamp: baml.time.Instant,
    url: baml.url.Url,
    action: root.browser.actions.BrowserAction?,
    /// The screenshot's format (file extension); the image is the state's payload in the trace.
    screenshot: string,
    snapshots: bombadil_schema.Snapshot[],
    violations: PropertyViolation[],
    resources: root.browser.state.Resources,
    actions_available: (bombadil_schema.ActionKey, float)[],
    action_taken: bombadil_schema.ActionKey?,
    branches: int[],

    implements bombadil.specification.convert.ToSchema<bombadil_schema.browser.BrowserTraceEntry> {
        function to_schema(self) -> bombadil_schema.browser.BrowserTraceEntry {
            let schema_action: bombadil_schema.browser.BrowserAction? = match (self.action) {
                let act: root.browser.actions.BrowserAction => act.to_schema(),
                null => null,
            };
            bombadil_schema.TraceEntry {
                timestamp: bombadil_schema.Time.from_system_time(self.timestamp),
                action: schema_action,
                state: bombadil_schema.browser.BrowserStateSummary {
                    url: self.url.as_str(),
                    screenshot: self.screenshot,
                    resources: self.resources.to_schema(),
                    actions_available: [...self.actions_available],
                    action_taken: self.action_taken,
                    branches: [...self.branches],
                },
                snapshots: [...self.snapshots],
                violations: self.violations.map((v) -> { v.to_schema() }),
            }
        }
    }
}
