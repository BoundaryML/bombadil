// Chrome DevTools Protocol client ported from Antithesis Bombadil `cdp`.
//
// Namespaces:
// - `root.error`  — typed CDP errors (`CdpError`, `CdpErrorKind`)
// - `root.events` — event hub (`Events`, `Subscribers`, `Subscriber<T>`)
// - `root.conn`   — WebSocket connection (`Connection`, `PendingResponse<T>`)

// Re-exports from `cdp_types`
type Binary = cdp_types.Binary;

type Command = cdp_types.Command;

type Method = cdp_types.Method;

type MethodType = cdp_types.MethodType;

type MethodId = cdp_types.MethodId;

// Re-exports from submodules
type CdpErrorKind = root.error.CdpErrorKind;

type CdpError = root.error.CdpError;

type Events = root.events.Events;

type Subscribers = root.events.Subscribers;

type Subscriber<T extends cdp_types.MethodType> = root.events.Subscriber<T>;

type Connection = root.conn.Connection;

type PendingResponse<T extends cdp_types.Command> = root.conn.PendingResponse<T>;

test "root re-exports expose core types" {
    let err: CdpError = root.error.CdpError.timeout("Page.reload");
    assert.equal(err.kind, root.error.CdpErrorKind.Timeout);
    let events: Events = root.events.Events.new();
    events.close();
    assert.equal(events.close_error(), null);
    let bin: Binary = cdp_types.Binary.new("YWJj");
    assert.equal(bin.as_str(), "YWJj")
}
