/// Categories of failures that can occur in CDP transport, protocol handling,
/// and event dispatch.
enum CdpErrorKind {
    InvalidUrl,
    Transport,
    Protocol,
    Serialization,
    Parse,
    Decode,
    Timeout,
    Disconnected,
    Overflow,
    Worker,
    UnexpectedMessage,
}

/// Typed error raised by CDP connections, pending responses, and event subscribers.
class CdpError {
    kind: CdpErrorKind,
    message: string,
    method: cdp_types.MethodId?,
    call_id: cdp_types.CallId?,
    protocol_error: cdp_types.Error?,

    /// Construct a `CdpError` with a message and optional kind.
    function new(message: string, kind: CdpErrorKind = CdpErrorKind.Worker) -> Self {
        CdpError {
            kind: kind,
            message: message,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct an invalid WebSocket URL error.
    function invalid_url(url: string, reason: string) -> Self {
        CdpError {
            kind: CdpErrorKind.InvalidUrl,
            message: `invalid CDP WebSocket URL '${url}': ${reason}`,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a WebSocket transport/IO error.
    function transport(message: string) -> Self {
        CdpError {
            kind: CdpErrorKind.Transport,
            message: message,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a CDP protocol error returned by the remote server.
    function protocol(
        error: cdp_types.Error,
        method: cdp_types.MethodId? = null,
        call_id: cdp_types.CallId? = null,
    ) -> Self {
        CdpError {
            kind: CdpErrorKind.Protocol,
            message: error.to_string(),
            method: method,
            call_id: call_id,
            protocol_error: error,
        }
    }

    /// Construct a command serialization error.
    function serialization(message: string, method: cdp_types.MethodId? = null) -> Self {
        CdpError {
            kind: CdpErrorKind.Serialization,
            message: message,
            method: method,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a frame/event JSON parse error.
    function parse(message: string) -> Self {
        CdpError {
            kind: CdpErrorKind.Parse,
            message: message,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a response or event payload decoding error.
    function decode(method: cdp_types.MethodId, reason: string) -> Self {
        CdpError {
            kind: CdpErrorKind.Decode,
            message: `decoding response for ${method}: ${reason}`,
            method: method,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a response timeout error.
    function timeout(method: cdp_types.MethodId) -> Self {
        CdpError {
            kind: CdpErrorKind.Timeout,
            message: `timed out waiting for response for ${method}`,
            method: method,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a channel-disconnected error while awaiting a command response.
    function disconnected(method: cdp_types.MethodId) -> Self {
        CdpError {
            kind: CdpErrorKind.Disconnected,
            message: `channel disconnected while waiting for response for ${method}`,
            method: method,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct an event-subscriber backpressure overflow error.
    function overflow(max_pending: int) -> Self {
        CdpError {
            kind: CdpErrorKind.Overflow,
            message: `more than ${max_pending} unprocessed CDP events: the page likely emits events faster than they can be processed`,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct a background worker failure error.
    function worker(message: string) -> Self {
        CdpError {
            kind: CdpErrorKind.Worker,
            message: message,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct an unexpected WebSocket frame error.
    function unexpected_message(message: string) -> Self {
        CdpError {
            kind: CdpErrorKind.UnexpectedMessage,
            message: message,
            method: null,
            call_id: null,
            protocol_error: null,
        }
    }

    /// Construct an unexpected response error when no matching call is in flight.
    function unexpected_response(call_id: cdp_types.CallId) -> Self {
        CdpError {
            kind: CdpErrorKind.Protocol,
            message: `got unexpected response (${call_id}) with no corresponding request in flight`,
            method: null,
            call_id: call_id,
            protocol_error: null,
        }
    }

    /// Prepend contextual information while preserving structured error metadata.
    function with_context(self, context: string) -> Self {
        CdpError {
            ...self,
            message: `${context}: ${self.message}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

// ============================================================================
// Tests
// ============================================================================

testset "error" {
    test "constructors preserve kind, metadata, and display messages" {
        let timeout_err = CdpError.timeout("Page.navigate");
        assert.equal(timeout_err.kind, CdpErrorKind.Timeout);
        assert.equal(timeout_err.method, "Page.navigate");
        assert.equal(
            timeout_err.to_string(),
            "timed out waiting for response for Page.navigate",
        );

        let disc_err = CdpError.disconnected("Runtime.evaluate");
        assert.equal(disc_err.kind, CdpErrorKind.Disconnected);
        assert.equal(disc_err.method, "Runtime.evaluate");
        assert.contains(disc_err.to_string(), "disconnected");

        let proto = cdp_types.Error {
            code: -32000,
            message: "injected failure",
        };
        let proto_err = CdpError.protocol(
            proto,
            method = "Test.command",
            call_id = cdp_types.CallId.new(4),
        );
        assert.equal(proto_err.kind, CdpErrorKind.Protocol);
        assert.equal(proto_err.protocol_error, proto);
        assert.equal(proto_err.call_id, cdp_types.CallId.new(4));
        assert.equal(proto_err.to_string(), "Error -32000: injected failure");

        let wrapped = proto_err.with_context("send failed for Test.command");
        assert.equal(wrapped.kind, CdpErrorKind.Protocol);
        assert.equal(wrapped.protocol_error, proto);
        assert.contains(wrapped.to_string(), "Test.command");
        assert.contains(wrapped.to_string(), "injected failure");

        let overflow_err = CdpError.overflow(16);
        assert.equal(overflow_err.kind, CdpErrorKind.Overflow);
        assert.contains(
            overflow_err.to_string(),
            "more than 16 unprocessed CDP events",
        );
        assert.contains(overflow_err.to_string(), "faster than");

        let url_err = CdpError.invalid_url("http://example.com", "expected ws or wss scheme");
        assert.equal(url_err.kind, CdpErrorKind.InvalidUrl);
        assert.contains(url_err.to_string(), "http://example.com");

        let unexpected = CdpError.unexpected_response(cdp_types.CallId.new(8));
        assert.equal(unexpected.call_id, cdp_types.CallId.new(8));
        assert.contains(unexpected.to_string(), "no corresponding request");
        assert.contains(unexpected.to_string(), "CallId(8)")
    }
}
