// Generated from Chrome DevTools Protocol domain `Fetch`. Do not edit.

/// Unique request identifier.
/// Note that this does not identify individual HTTP requests that are part of
/// a network request.
type RequestId = string;

/// Stages of the request to handle. Request will intercept before the request is
/// sent. Response will intercept after the response is received (but before response
/// body is received).
type RequestStage = "Request" | "Response";

class RequestPattern {
    /// Wildcards (`'*'` -> zero or more, `'?'` -> exactly one) are allowed. Escape character is
    /// backslash. Omitting is equivalent to `"*"`.
    url_pattern: string? @json.rename("urlPattern"),
    /// If set, only requests for matching resource types will be intercepted.
    resource_type: root.browser_protocol.network.ResourceType? @json.rename("resourceType"),
    /// Stage at which to begin intercepting requests. Default is Request.
    request_stage: RequestStage? @json.rename("requestStage"),

    @@json.omit_nulls
}

/// Response HTTP header entry
class HeaderEntry {
    name: string,
    value: string,
}

/// Source of the authentication challenge.
type AuthChallengeSource = "Server" | "Proxy";

/// Authorization challenge for HTTP status code 401 or 407.
class AuthChallenge {
    /// Source of the authentication challenge.
    source: AuthChallengeSource?,
    /// Origin of the challenger.
    origin: string,
    /// The authentication scheme used, such as basic or digest
    scheme: string,
    /// The realm of the challenge. May be empty.
    realm: string,

    @@json.omit_nulls
}

/// The decision on what to do in response to the authorization challenge.  Default means
/// deferring to the default behavior of the net stack, which will likely either the Cancel
/// authentication or display a popup dialog box.
type AuthChallengeResponseResponse = "Default" | "CancelAuth" | "ProvideCredentials";

/// Response to an AuthChallenge.
class AuthChallengeResponse {
    /// The decision on what to do in response to the authorization challenge.  Default means
    /// deferring to the default behavior of the net stack, which will likely either the Cancel
    /// authentication or display a popup dialog box.
    response: AuthChallengeResponseResponse,
    /// The username to provide, possibly empty. Should only be set if response is
    /// ProvideCredentials.
    username: string?,
    /// The password to provide, possibly empty. Should only be set if response is
    /// ProvideCredentials.
    password: string?,

    @@json.omit_nulls
}

/// Disables the fetch domain.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables the fetch domain.
class DisableReturns {}

/// Enables issuing of requestPaused events. A request will be paused until client
/// calls one of failRequest, fulfillRequest or continueRequest/continueWithAuth.
class EnableParams {
    /// If specified, only requests matching any of these patterns will produce
    /// fetchRequested event and will be paused until clients response. If not set,
    /// all requests will be affected.
    patterns: RequestPattern[]?,
    /// If true, authRequired events will be issued and requests will be paused
    /// expecting a call to continueWithAuth.
    handle_auth_requests: bool? @json.rename("handleAuthRequests"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables issuing of requestPaused events. A request will be paused until client
/// calls one of failRequest, fulfillRequest or continueRequest/continueWithAuth.
class EnableReturns {}

/// Causes the request to fail with specified reason.
class FailRequestParams {
    /// An id the client received in requestPaused event.
    request_id: RequestId @json.rename("requestId"),
    /// Causes the request to fail with the given reason.
    error_reason: root.browser_protocol.network.ErrorReason @json.rename("errorReason"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.failRequest"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.failRequest"
        }
    }

    implements cdp_types.Command {
        type Response = FailRequestReturns;
    }
}

/// Causes the request to fail with specified reason.
class FailRequestReturns {}

/// Provides response to the request.
class FulfillRequestParams {
    /// An id the client received in requestPaused event.
    request_id: RequestId @json.rename("requestId"),
    /// An HTTP response code.
    response_code: int @json.rename("responseCode"),
    /// Response headers.
    response_headers: HeaderEntry[]? @json.rename("responseHeaders"),
    /// Alternative way of specifying response headers as a \0-separated
    /// series of name: value pairs. Prefer the above method unless you
    /// need to represent some non-UTF8 values that can't be transmitted
    /// over the protocol as text.
    binary_response_headers: cdp_types.Binary? @json.rename("binaryResponseHeaders"),
    /// A response body. If absent, original response body will be used if
    /// the request is intercepted at the response stage and empty body
    /// will be used if the request is intercepted at the request stage.
    body: cdp_types.Binary?,
    /// A textual representation of responseCode.
    /// If absent, a standard phrase matching responseCode is used.
    response_phrase: string? @json.rename("responsePhrase"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.fulfillRequest"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.fulfillRequest"
        }
    }

    implements cdp_types.Command {
        type Response = FulfillRequestReturns;
    }
}

/// Provides response to the request.
class FulfillRequestReturns {}

/// Continues the request, optionally modifying some of its parameters.
class ContinueRequestParams {
    /// An id the client received in requestPaused event.
    request_id: RequestId @json.rename("requestId"),
    /// If set, the request url will be modified in a way that's not observable by page.
    url: string?,
    /// If set, the request method is overridden.
    method: string?,
    /// If set, overrides the post data in the request.
    post_data: cdp_types.Binary? @json.rename("postData"),
    /// If set, overrides the request headers. Note that the overrides do not
    /// extend to subsequent redirect hops, if a redirect happens. Another override
    /// may be applied to a different request produced by a redirect.
    headers: HeaderEntry[]?,
    /// If set, overrides response interception behavior for this request.
    intercept_response: bool? @json.rename("interceptResponse"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.continueRequest"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.continueRequest"
        }
    }

    implements cdp_types.Command {
        type Response = ContinueRequestReturns;
    }
}

/// Continues the request, optionally modifying some of its parameters.
class ContinueRequestReturns {}

/// Continues a request supplying authChallengeResponse following authRequired event.
class ContinueWithAuthParams {
    /// An id the client received in authRequired event.
    request_id: RequestId @json.rename("requestId"),
    /// Response to  with an authChallenge.
    auth_challenge_response: AuthChallengeResponse @json.rename("authChallengeResponse"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.continueWithAuth"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.continueWithAuth"
        }
    }

    implements cdp_types.Command {
        type Response = ContinueWithAuthReturns;
    }
}

/// Continues a request supplying authChallengeResponse following authRequired event.
class ContinueWithAuthReturns {}

/// Continues loading of the paused response, optionally modifying the
/// response headers. If either responseCode or headers are modified, all of them
/// must be present.
class ContinueResponseParams {
    /// An id the client received in requestPaused event.
    request_id: RequestId @json.rename("requestId"),
    /// An HTTP response code. If absent, original response code will be used.
    response_code: int? @json.rename("responseCode"),
    /// A textual representation of responseCode.
    /// If absent, a standard phrase matching responseCode is used.
    response_phrase: string? @json.rename("responsePhrase"),
    /// Response headers. If absent, original response headers will be used.
    response_headers: HeaderEntry[]? @json.rename("responseHeaders"),
    /// Alternative way of specifying response headers as a \0-separated
    /// series of name: value pairs. Prefer the above method unless you
    /// need to represent some non-UTF8 values that can't be transmitted
    /// over the protocol as text.
    binary_response_headers: cdp_types.Binary? @json.rename("binaryResponseHeaders"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.continueResponse"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.continueResponse"
        }
    }

    implements cdp_types.Command {
        type Response = ContinueResponseReturns;
    }
}

/// Continues loading of the paused response, optionally modifying the
/// response headers. If either responseCode or headers are modified, all of them
/// must be present.
class ContinueResponseReturns {}

/// Causes the body of the response to be received from the server and
/// returned as a single string. May only be issued for a request that
/// is paused in the Response stage and is mutually exclusive with
/// takeResponseBodyForInterceptionAsStream. Calling other methods that
/// affect the request or disabling fetch domain before body is received
/// results in an undefined behavior.
/// Note that the response body is not available for redirects. Requests
/// paused in the _redirect received_ state may be differentiated by
/// `responseCode` and presence of `location` response header, see
/// comments to `requestPaused` for details.
class GetResponseBodyParams {
    /// Identifier for the intercepted request to get body for.
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.getResponseBody"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.getResponseBody"
        }
    }

    implements cdp_types.Command {
        type Response = GetResponseBodyReturns;
    }
}

/// Causes the body of the response to be received from the server and
/// returned as a single string. May only be issued for a request that
/// is paused in the Response stage and is mutually exclusive with
/// takeResponseBodyForInterceptionAsStream. Calling other methods that
/// affect the request or disabling fetch domain before body is received
/// results in an undefined behavior.
/// Note that the response body is not available for redirects. Requests
/// paused in the _redirect received_ state may be differentiated by
/// `responseCode` and presence of `location` response header, see
/// comments to `requestPaused` for details.
class GetResponseBodyReturns {
    /// Response body.
    body: string,
    /// True, if content was sent as base64.
    base64_encoded: bool @json.rename("base64Encoded"),
}

/// Returns a handle to the stream representing the response body.
/// The request must be paused in the HeadersReceived stage.
/// Note that after this command the request can't be continued
/// as is -- client either needs to cancel it or to provide the
/// response body.
/// The stream only supports sequential read, IO.read will fail if the position
/// is specified.
/// This method is mutually exclusive with getResponseBody.
/// Calling other methods that affect the request or disabling fetch
/// domain before body is received results in an undefined behavior.
class TakeResponseBodyAsStreamParams {
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.takeResponseBodyAsStream"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.takeResponseBodyAsStream"
        }
    }

    implements cdp_types.Command {
        type Response = TakeResponseBodyAsStreamReturns;
    }
}

/// Returns a handle to the stream representing the response body.
/// The request must be paused in the HeadersReceived stage.
/// Note that after this command the request can't be continued
/// as is -- client either needs to cancel it or to provide the
/// response body.
/// The stream only supports sequential read, IO.read will fail if the position
/// is specified.
/// This method is mutually exclusive with getResponseBody.
/// Calling other methods that affect the request or disabling fetch
/// domain before body is received results in an undefined behavior.
class TakeResponseBodyAsStreamReturns {
    stream: root.browser_protocol.io.StreamHandle,
}

/// Issued when the domain is enabled and the request URL matches the
/// specified filter. The request is paused until the client responds
/// with one of continueRequest, failRequest or fulfillRequest.
/// The stage of the request can be determined by presence of responseErrorReason
/// and responseStatusCode -- the request is at the response stage if either
/// of these fields is present and in the request stage otherwise.
/// Redirect responses and subsequent requests are reported similarly to regular
/// responses and requests. Redirect responses may be distinguished by the value
/// of `responseStatusCode` (which is one of 301, 302, 303, 307, 308) along with
/// presence of the `location` header. Requests resulting from a redirect will
/// have `redirectedRequestId` field set.
class EventRequestPaused {
    /// Each request the page makes will have a unique id.
    request_id: RequestId @json.rename("requestId"),
    /// The details of the request.
    request: root.browser_protocol.network.Request,
    /// The id of the frame that initiated the request.
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),
    /// How the requested resource will be used.
    resource_type: root.browser_protocol.network.ResourceType @json.rename("resourceType"),
    /// Response error if intercepted at response stage.
    response_error_reason: root.browser_protocol.network.ErrorReason?
        @json.rename("responseErrorReason"),
    /// Response code if intercepted at response stage.
    response_status_code: int? @json.rename("responseStatusCode"),
    /// Response status text if intercepted at response stage.
    response_status_text: string? @json.rename("responseStatusText"),
    /// Response headers if intercepted at the response stage.
    response_headers: HeaderEntry[]? @json.rename("responseHeaders"),
    /// If the intercepted request had a corresponding Network.requestWillBeSent event fired for it,
    /// then this networkId will be the same as the requestId present in the requestWillBeSent event.
    network_id: root.browser_protocol.network.RequestId? @json.rename("networkId"),
    /// If the request is due to a redirect response from the server, the id of the request that
    /// has caused the redirect.
    redirected_request_id: RequestId? @json.rename("redirectedRequestId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.requestPaused"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.requestPaused"
        }
    }
}

/// Issued when the domain is enabled with handleAuthRequests set to true.
/// The request is paused until client responds with continueWithAuth.
class EventAuthRequired {
    /// Each request the page makes will have a unique id.
    request_id: RequestId @json.rename("requestId"),
    /// The details of the request.
    request: root.browser_protocol.network.Request,
    /// The id of the frame that initiated the request.
    frame_id: root.browser_protocol.page.FrameId @json.rename("frameId"),
    /// How the requested resource will be used.
    resource_type: root.browser_protocol.network.ResourceType @json.rename("resourceType"),
    /// Details of the Authorization Challenge encountered.
    /// If this is set, client should respond with continueRequest that
    /// contains AuthChallengeResponse.
    auth_challenge: AuthChallenge @json.rename("authChallenge"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Fetch.authRequired"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Fetch.authRequired"
        }
    }
}
