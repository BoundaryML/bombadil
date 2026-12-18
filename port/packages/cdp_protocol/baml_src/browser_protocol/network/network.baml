// Generated from Chrome DevTools Protocol domain `Network`. Do not edit.

/// Resource type as it was perceived by the rendering engine.
type ResourceType = "Document"
    | "Stylesheet"
    | "Image"
    | "Media"
    | "Font"
    | "Script"
    | "TextTrack"
    | "XHR"
    | "Fetch"
    | "Prefetch"
    | "EventSource"
    | "WebSocket"
    | "Manifest"
    | "SignedExchange"
    | "Ping"
    | "CSPViolationReport"
    | "Preflight"
    | "FedCM"
    | "Other";

/// Unique loader identifier.
type LoaderId = string;

/// Unique network request identifier.
/// Note that this does not identify individual HTTP requests that are part of
/// a network request.
type RequestId = string;

/// Network level fetch failure reason.
type ErrorReason = "Failed"
    | "Aborted"
    | "TimedOut"
    | "AccessDenied"
    | "ConnectionClosed"
    | "ConnectionReset"
    | "ConnectionRefused"
    | "ConnectionAborted"
    | "ConnectionFailed"
    | "NameNotResolved"
    | "InternetDisconnected"
    | "AddressUnreachable"
    | "BlockedByClient"
    | "BlockedByResponse";

/// UTC time in seconds, counted from January 1, 1970.
type TimeSinceEpoch = float;

/// Monotonically increasing time in seconds since an arbitrary point in the past.
type MonotonicTime = float;

/// Request / response headers as keys / values of JSON object.
type Headers = baml.json.json;

/// The underlying connection technology that the browser is supposedly using.
type ConnectionType = "none"
    | "cellular2g"
    | "cellular3g"
    | "cellular4g"
    | "bluetooth"
    | "ethernet"
    | "wifi"
    | "wimax"
    | "other";

/// Represents the cookie's 'SameSite' status:
/// https://tools.ietf.org/html/draft-west-first-party-cookies
type CookieSameSite = "Strict" | "Lax" | "None";

/// Represents the cookie's 'Priority' status:
/// https://tools.ietf.org/html/draft-west-cookie-priority-00
type CookiePriority = "Low" | "Medium" | "High";

/// Represents the source scheme of the origin that originally set the cookie.
/// A value of "Unset" allows protocol clients to emulate legacy cookie scope for the scheme.
/// This is a temporary ability and it will be removed in the future.
type CookieSourceScheme = "Unset" | "NonSecure" | "Secure";

/// Timing information for the request.
class ResourceTiming {
    /// Timing's requestTime is a baseline in seconds, while the other numbers are ticks in
    /// milliseconds relatively to this requestTime.
    request_time: float @json.rename("requestTime"),
    /// Started resolving proxy.
    proxy_start: float @json.rename("proxyStart"),
    /// Finished resolving proxy.
    proxy_end: float @json.rename("proxyEnd"),
    /// Started DNS address resolve.
    dns_start: float @json.rename("dnsStart"),
    /// Finished DNS address resolve.
    dns_end: float @json.rename("dnsEnd"),
    /// Started connecting to the remote host.
    connect_start: float @json.rename("connectStart"),
    /// Connected to the remote host.
    connect_end: float @json.rename("connectEnd"),
    /// Started SSL handshake.
    ssl_start: float @json.rename("sslStart"),
    /// Finished SSL handshake.
    ssl_end: float @json.rename("sslEnd"),
    /// Started running ServiceWorker.
    worker_start: float @json.rename("workerStart"),
    /// Finished Starting ServiceWorker.
    worker_ready: float @json.rename("workerReady"),
    /// Started fetch event.
    worker_fetch_start: float @json.rename("workerFetchStart"),
    /// Settled fetch event respondWith promise.
    worker_respond_with_settled: float @json.rename("workerRespondWithSettled"),
    /// Started ServiceWorker static routing source evaluation.
    worker_router_evaluation_start: float? @json.rename("workerRouterEvaluationStart"),
    /// Started cache lookup when the source was evaluated to `cache`.
    worker_cache_lookup_start: float? @json.rename("workerCacheLookupStart"),
    /// Started sending request.
    send_start: float @json.rename("sendStart"),
    /// Finished sending request.
    send_end: float @json.rename("sendEnd"),
    /// Time the server started pushing request.
    push_start: float @json.rename("pushStart"),
    /// Time the server finished pushing request.
    push_end: float @json.rename("pushEnd"),
    /// Started receiving response headers.
    receive_headers_start: float @json.rename("receiveHeadersStart"),
    /// Finished receiving response headers.
    receive_headers_end: float @json.rename("receiveHeadersEnd"),

    @@json.omit_nulls
}

/// Loading priority of a resource request.
type ResourcePriority = "VeryLow" | "Low" | "Medium" | "High" | "VeryHigh";

/// The render-blocking behavior of a resource request.
type RenderBlockingBehavior = "Blocking"
    | "InBodyParserBlocking"
    | "NonBlocking"
    | "NonBlockingDynamic"
    | "PotentiallyBlocking";

/// Post data entry for HTTP request
class PostDataEntry {
    bytes: cdp_types.Binary?,

    @@json.omit_nulls
}

/// The referrer policy of the request, as defined in https://www.w3.org/TR/referrer-policy/
type RequestReferrerPolicy = "unsafe-url"
    | "no-referrer-when-downgrade"
    | "no-referrer"
    | "origin"
    | "origin-when-cross-origin"
    | "same-origin"
    | "strict-origin"
    | "strict-origin-when-cross-origin";

/// HTTP request data.
class Request {
    /// Request URL (without fragment).
    url: string,
    /// Fragment of the requested URL starting with hash, if present.
    url_fragment: string? @json.rename("urlFragment"),
    /// HTTP request method.
    method: string,
    /// HTTP request headers.
    headers: Headers,
    /// True when the request has POST data. Note that postData might still be omitted when this flag is true when the data is too long.
    has_post_data: bool? @json.rename("hasPostData"),
    /// Request body elements (post data broken into individual entries).
    post_data_entries: PostDataEntry[]? @json.rename("postDataEntries"),
    /// The mixed content type of the request.
    mixed_content_type: root.browser_protocol.security.MixedContentType?
        @json.rename("mixedContentType"),
    /// Priority of the resource request at the time request is sent.
    initial_priority: ResourcePriority @json.rename("initialPriority"),
    /// The referrer policy of the request, as defined in https://www.w3.org/TR/referrer-policy/
    referrer_policy: RequestReferrerPolicy @json.rename("referrerPolicy"),
    /// Whether is loaded via link preload.
    is_link_preload: bool? @json.rename("isLinkPreload"),
    /// Set for requests when the TrustToken API is used. Contains the parameters
    /// passed by the developer (e.g. via "fetch") as understood by the backend.
    trust_token_params: TrustTokenParams? @json.rename("trustTokenParams"),
    /// True if this resource request is considered to be the 'same site' as the
    /// request corresponding to the main frame.
    is_same_site: bool? @json.rename("isSameSite"),
    /// True when the resource request is ad-related.
    is_ad_related: bool? @json.rename("isAdRelated"),

    @@json.omit_nulls
}

/// Details of a signed certificate timestamp (SCT).
class SignedCertificateTimestamp {
    /// Validation status.
    status: string,
    /// Origin.
    origin: string,
    /// Log name / description.
    log_description: string @json.rename("logDescription"),
    /// Log ID.
    log_id: string @json.rename("logId"),
    /// Issuance date. Unlike TimeSinceEpoch, this contains the number of
    /// milliseconds since January 1, 1970, UTC, not the number of seconds.
    timestamp: float,
    /// Hash algorithm.
    hash_algorithm: string @json.rename("hashAlgorithm"),
    /// Signature algorithm.
    signature_algorithm: string @json.rename("signatureAlgorithm"),
    /// Signature data.
    signature_data: string @json.rename("signatureData"),
}

/// Security details about a request.
class SecurityDetails {
    /// Protocol name (e.g. "TLS 1.2" or "QUIC").
    protocol: string,
    /// Key Exchange used by the connection, or the empty string if not applicable.
    key_exchange: string @json.rename("keyExchange"),
    /// (EC)DH group used by the connection, if applicable.
    key_exchange_group: string? @json.rename("keyExchangeGroup"),
    /// Cipher name.
    cipher: string,
    /// TLS MAC. Note that AEAD ciphers do not have separate MACs.
    mac: string?,
    /// Certificate ID value.
    certificate_id: root.browser_protocol.security.CertificateId @json.rename("certificateId"),
    /// Certificate subject name.
    subject_name: string @json.rename("subjectName"),
    /// Subject Alternative Name (SAN) DNS names and IP addresses.
    san_list: string[] @json.rename("sanList"),
    /// Name of the issuing CA.
    issuer: string,
    /// Certificate valid from date.
    valid_from: TimeSinceEpoch @json.rename("validFrom"),
    /// Certificate valid to (expiration) date
    valid_to: TimeSinceEpoch @json.rename("validTo"),
    /// List of signed certificate timestamps (SCTs).
    signed_certificate_timestamp_list: SignedCertificateTimestamp[]
        @json.rename("signedCertificateTimestampList"),
    /// Whether the request complied with Certificate Transparency policy
    certificate_transparency_compliance: CertificateTransparencyCompliance
        @json.rename("certificateTransparencyCompliance"),
    /// The signature algorithm used by the server in the TLS server signature,
    /// represented as a TLS SignatureScheme code point. Omitted if not
    /// applicable or not known.
    server_signature_algorithm: int? @json.rename("serverSignatureAlgorithm"),
    /// Whether the connection used Encrypted ClientHello
    encrypted_client_hello: bool @json.rename("encryptedClientHello"),

    @@json.omit_nulls
}

/// Whether the request complied with Certificate Transparency policy.
type CertificateTransparencyCompliance = "unknown" | "not-compliant" | "compliant";

/// The reason why request was blocked.
type BlockedReason = "other"
    | "csp"
    | "mixed-content"
    | "origin"
    | "inspector"
    | "integrity"
    | "subresource-filter"
    | "content-type"
    | "coep-frame-resource-needs-coep-header"
    | "coop-sandboxed-iframe-cannot-navigate-to-coop-page"
    | "corp-not-same-origin"
    | "corp-not-same-origin-after-defaulted-to-same-origin-by-coep"
    | "corp-not-same-origin-after-defaulted-to-same-origin-by-dip"
    | "corp-not-same-origin-after-defaulted-to-same-origin-by-coep-and-dip"
    | "corp-not-same-site"
    | "sri-message-signature-mismatch";

/// The reason why request was blocked.
type CorsError = "DisallowedByMode"
    | "InvalidResponse"
    | "WildcardOriginNotAllowed"
    | "MissingAllowOriginHeader"
    | "MultipleAllowOriginValues"
    | "InvalidAllowOriginValue"
    | "AllowOriginMismatch"
    | "InvalidAllowCredentials"
    | "CorsDisabledScheme"
    | "PreflightInvalidStatus"
    | "PreflightDisallowedRedirect"
    | "PreflightWildcardOriginNotAllowed"
    | "PreflightMissingAllowOriginHeader"
    | "PreflightMultipleAllowOriginValues"
    | "PreflightInvalidAllowOriginValue"
    | "PreflightAllowOriginMismatch"
    | "PreflightInvalidAllowCredentials"
    | "PreflightMissingAllowExternal"
    | "PreflightInvalidAllowExternal"
    | "InvalidAllowMethodsPreflightResponse"
    | "InvalidAllowHeadersPreflightResponse"
    | "MethodDisallowedByPreflightResponse"
    | "HeaderDisallowedByPreflightResponse"
    | "RedirectContainsCredentials"
    | "InsecureLocalNetwork"
    | "InvalidLocalNetworkAccess"
    | "NoCorsRedirectModeNotFollow"
    | "LocalNetworkAccessPermissionDenied";

class CorsErrorStatus {
    cors_error: CorsError @json.rename("corsError"),
    failed_parameter: string @json.rename("failedParameter"),
}

/// Source of serviceworker response.
type ServiceWorkerResponseSource = "cache-storage" | "http-cache" | "fallback-code" | "network";

/// Only set for "token-redemption" operation and determine whether
/// to request a fresh SRR or use a still valid cached SRR.
type TrustTokenParamsRefreshPolicy = "UseCached" | "Refresh";

/// Determines what type of Trust Token operation is executed and
/// depending on the type, some additional parameters. The values
/// are specified in third_party/blink/renderer/core/fetch/trust_token.idl.
class TrustTokenParams {
    operation: TrustTokenOperationType,
    /// Only set for "token-redemption" operation and determine whether
    /// to request a fresh SRR or use a still valid cached SRR.
    refresh_policy: TrustTokenParamsRefreshPolicy @json.rename("refreshPolicy"),
    /// Origins of issuers from whom to request tokens or redemption
    /// records.
    issuers: string[]?,

    @@json.omit_nulls
}

type TrustTokenOperationType = "Issuance" | "Redemption" | "Signing";

/// The reason why Chrome uses a specific transport protocol for HTTP semantics.
type AlternateProtocolUsage = "alternativeJobWonWithoutRace"
    | "alternativeJobWonRace"
    | "mainJobWonRace"
    | "mappingMissing"
    | "broken"
    | "dnsAlpnH3JobWonWithoutRace"
    | "dnsAlpnH3JobWonRace"
    | "unspecifiedReason";

/// Source of service worker router.
type ServiceWorkerRouterSource = "network"
    | "cache"
    | "fetch-event"
    | "race-network-and-fetch-handler"
    | "race-network-and-cache";

class ServiceWorkerRouterInfo {
    /// ID of the rule matched. If there is a matched rule, this field will
    /// be set, otherwiser no value will be set.
    rule_id_matched: int? @json.rename("ruleIdMatched"),
    /// The router source of the matched rule. If there is a matched rule, this
    /// field will be set, otherwise no value will be set.
    matched_source_type: ServiceWorkerRouterSource? @json.rename("matchedSourceType"),
    /// The actual router source used.
    actual_source_type: ServiceWorkerRouterSource? @json.rename("actualSourceType"),

    @@json.omit_nulls
}

/// HTTP response data.
class Response {
    /// Response URL. This URL can be different from CachedResource.url in case of redirect.
    url: string,
    /// HTTP response status code.
    status: int,
    /// HTTP response status text.
    status_text: string @json.rename("statusText"),
    /// HTTP response headers.
    headers: Headers,
    /// Resource mimeType as determined by the browser.
    mime_type: string @json.rename("mimeType"),
    /// Resource charset as determined by the browser (if applicable).
    charset: string,
    /// Refined HTTP request headers that were actually transmitted over the network.
    request_headers: Headers? @json.rename("requestHeaders"),
    /// Specifies whether physical connection was actually reused for this request.
    connection_reused: bool @json.rename("connectionReused"),
    /// Physical connection id that was actually used for this request.
    connection_id: float @json.rename("connectionId"),
    /// Remote IP address.
    remote_ip_address: string? @json.rename("remoteIPAddress"),
    /// Remote port.
    remote_port: int? @json.rename("remotePort"),
    /// Specifies that the request was served from the disk cache.
    from_disk_cache: bool? @json.rename("fromDiskCache"),
    /// Specifies that the request was served from the ServiceWorker.
    from_service_worker: bool? @json.rename("fromServiceWorker"),
    /// Specifies that the request was served from the prefetch cache.
    from_prefetch_cache: bool? @json.rename("fromPrefetchCache"),
    /// Specifies that the request was served from the prefetch cache.
    from_early_hints: bool? @json.rename("fromEarlyHints"),
    /// Information about how ServiceWorker Static Router API was used. If this
    /// field is set with `matchedSourceType` field, a matching rule is found.
    /// If this field is set without `matchedSource`, no matching rule is found.
    /// Otherwise, the API is not used.
    service_worker_router_info: ServiceWorkerRouterInfo? @json.rename("serviceWorkerRouterInfo"),
    /// Total number of bytes received for this request so far.
    encoded_data_length: float @json.rename("encodedDataLength"),
    /// Timing information for the given request.
    timing: ResourceTiming?,
    /// Response source of response from ServiceWorker.
    service_worker_response_source: ServiceWorkerResponseSource?
        @json.rename("serviceWorkerResponseSource"),
    /// The time at which the returned response was generated.
    response_time: TimeSinceEpoch? @json.rename("responseTime"),
    /// Cache Storage Cache Name.
    cache_storage_cache_name: string? @json.rename("cacheStorageCacheName"),
    /// Protocol used to fetch this request.
    protocol: string?,
    /// The reason why Chrome uses a specific transport protocol for HTTP semantics.
    alternate_protocol_usage: AlternateProtocolUsage? @json.rename("alternateProtocolUsage"),
    /// Security state of the request resource.
    security_state: root.browser_protocol.security.SecurityState @json.rename("securityState"),
    /// Security details for the request.
    security_details: SecurityDetails? @json.rename("securityDetails"),

    @@json.omit_nulls
}

/// WebSocket request data.
class WebSocketRequest {
    /// HTTP request headers.
    headers: Headers,
}

/// WebSocket response data.
class WebSocketResponse {
    /// HTTP response status code.
    status: int,
    /// HTTP response status text.
    status_text: string @json.rename("statusText"),
    /// HTTP response headers.
    headers: Headers,
    /// HTTP response headers text.
    headers_text: string? @json.rename("headersText"),
    /// HTTP request headers.
    request_headers: Headers? @json.rename("requestHeaders"),
    /// HTTP request headers text.
    request_headers_text: string? @json.rename("requestHeadersText"),

    @@json.omit_nulls
}

/// WebSocket message data. This represents an entire WebSocket message, not just a fragmented frame as the name suggests.
class WebSocketFrame {
    /// WebSocket message opcode.
    opcode: float,
    /// WebSocket message mask.
    mask: bool,
    /// WebSocket message payload data.
    /// If the opcode is 1, this is a text message and payloadData is a UTF-8 string.
    /// If the opcode isn't 1, then payloadData is a base64 encoded string representing binary data.
    payload_data: string @json.rename("payloadData"),
}

/// Information about the cached resource.
class CachedResource {
    /// Resource URL. This is the url of the original network request.
    url: string,
    /// Type of this resource.
    type_: ResourceType @json.rename("type"),
    /// Cached response data.
    response: Response?,
    /// Cached response body size.
    body_size: float @json.rename("bodySize"),

    @@json.omit_nulls
}

/// Type of this initiator.
type InitiatorType = "parser"
    | "script"
    | "preload"
    | "SignedExchange"
    | "preflight"
    | "FedCM"
    | "other";

/// Information about the request initiator.
class Initiator {
    /// Type of this initiator.
    type_: InitiatorType @json.rename("type"),
    /// Initiator JavaScript stack trace, set for Script only.
    /// Requires the Debugger domain to be enabled.
    stack: root.js_protocol.runtime.StackTrace?,
    /// Initiator URL, set for Parser type or for Script type (when script is importing module) or for SignedExchange type.
    url: string?,
    /// Initiator line number, set for Parser type or for Script type (when script is importing
    /// module) (0-based).
    line_number: float? @json.rename("lineNumber"),
    /// Initiator column number, set for Parser type or for Script type (when script is importing
    /// module) (0-based).
    column_number: float? @json.rename("columnNumber"),
    /// Set if another request triggered this request (e.g. preflight).
    request_id: RequestId? @json.rename("requestId"),

    @@json.omit_nulls
}

/// cookiePartitionKey object
/// The representation of the components of the key that are created by the cookiePartitionKey class contained in net/cookies/cookie_partition_key.h.
class CookiePartitionKey {
    /// The site of the top-level URL the browser was visiting at the start
    /// of the request to the endpoint that set the cookie.
    top_level_site: string @json.rename("topLevelSite"),
    /// Indicates if the cookie has any ancestors that are cross-site to the topLevelSite.
    has_cross_site_ancestor: bool @json.rename("hasCrossSiteAncestor"),
}

/// Cookie object
class Cookie {
    /// Cookie name.
    name: string,
    /// Cookie value.
    value: string,
    /// Cookie domain.
    domain: string,
    /// Cookie path.
    path: string,
    /// Cookie expiration date as the number of seconds since the UNIX epoch.
    /// The value is set to -1 if the expiry date is not set.
    /// The value can be null for values that cannot be represented in
    /// JSON (±Inf).
    expires: float,
    /// Cookie size.
    size: int,
    /// True if cookie is http-only.
    http_only: bool @json.rename("httpOnly"),
    /// True if cookie is secure.
    secure: bool,
    /// True in case of session cookie.
    session: bool,
    /// Cookie SameSite type.
    same_site: CookieSameSite? @json.rename("sameSite"),
    /// Cookie Priority
    priority: CookiePriority,
    /// Cookie source scheme type.
    source_scheme: CookieSourceScheme @json.rename("sourceScheme"),
    /// Cookie source port. Valid values are {-1, [1, 65535]}, -1 indicates an unspecified port.
    /// An unspecified port value allows protocol clients to emulate legacy cookie scope for the port.
    /// This is a temporary ability and it will be removed in the future.
    source_port: int @json.rename("sourcePort"),
    /// Cookie partition key.
    partition_key: CookiePartitionKey? @json.rename("partitionKey"),
    /// True if cookie partition key is opaque.
    partition_key_opaque: bool? @json.rename("partitionKeyOpaque"),

    @@json.omit_nulls
}

/// Types of reasons why a cookie may not be stored from a response.
type SetCookieBlockedReason = "SecureOnly"
    | "SameSiteStrict"
    | "SameSiteLax"
    | "SameSiteUnspecifiedTreatedAsLax"
    | "SameSiteNoneInsecure"
    | "UserPreferences"
    | "ThirdPartyPhaseout"
    | "SyntaxError"
    | "SchemeNotSupported"
    | "OverwriteSecure"
    | "InvalidDomain"
    | "InvalidPrefix"
    | "UnknownError"
    | "SchemefulSameSiteStrict"
    | "SchemefulSameSiteLax"
    | "SchemefulSameSiteUnspecifiedTreatedAsLax"
    | "NameValuePairExceedsMaxSize"
    | "DisallowedCharacter"
    | "NoCookieContent";

/// Types of reasons why a cookie may not be sent with a request.
type CookieBlockedReason = "SecureOnly"
    | "NotOnPath"
    | "DomainMismatch"
    | "SameSiteStrict"
    | "SameSiteLax"
    | "SameSiteUnspecifiedTreatedAsLax"
    | "SameSiteNoneInsecure"
    | "UserPreferences"
    | "ThirdPartyPhaseout"
    | "UnknownError"
    | "SchemefulSameSiteStrict"
    | "SchemefulSameSiteLax"
    | "SchemefulSameSiteUnspecifiedTreatedAsLax"
    | "NameValuePairExceedsMaxSize"
    | "PortMismatch"
    | "SchemeMismatch"
    | "AnonymousContext";

/// Types of reasons why a cookie should have been blocked by 3PCD but is exempted for the request.
type CookieExemptionReason = "None"
    | "UserSetting"
    | "EnterprisePolicy"
    | "StorageAccess"
    | "TopLevelStorageAccess"
    | "Scheme"
    | "SameSiteNoneCookiesInSandbox";

/// A cookie which was not stored from a response with the corresponding reason.
class BlockedSetCookieWithReason {
    /// The reason(s) this cookie was blocked.
    blocked_reasons: SetCookieBlockedReason[] @json.rename("blockedReasons"),
    /// The string representing this individual cookie as it would appear in the header.
    /// This is not the entire "cookie" or "set-cookie" header which could have multiple cookies.
    cookie_line: string @json.rename("cookieLine"),
    /// The cookie object which represents the cookie which was not stored. It is optional because
    /// sometimes complete cookie information is not available, such as in the case of parsing
    /// errors.
    cookie: Cookie?,

    @@json.omit_nulls
}

/// A cookie should have been blocked by 3PCD but is exempted and stored from a response with the
/// corresponding reason. A cookie could only have at most one exemption reason.
class ExemptedSetCookieWithReason {
    /// The reason the cookie was exempted.
    exemption_reason: CookieExemptionReason @json.rename("exemptionReason"),
    /// The string representing this individual cookie as it would appear in the header.
    cookie_line: string @json.rename("cookieLine"),
    /// The cookie object representing the cookie.
    cookie: Cookie,
}

/// A cookie associated with the request which may or may not be sent with it.
/// Includes the cookies itself and reasons for blocking or exemption.
class AssociatedCookie {
    /// The cookie object representing the cookie which was not sent.
    cookie: Cookie,
    /// The reason(s) the cookie was blocked. If empty means the cookie is included.
    blocked_reasons: CookieBlockedReason[] @json.rename("blockedReasons"),
    /// The reason the cookie should have been blocked by 3PCD but is exempted. A cookie could
    /// only have at most one exemption reason.
    exemption_reason: CookieExemptionReason? @json.rename("exemptionReason"),

    @@json.omit_nulls
}

/// Cookie parameter object
class CookieParam {
    /// Cookie name.
    name: string,
    /// Cookie value.
    value: string,
    /// The request-URI to associate with the setting of the cookie. This value can affect the
    /// default domain, path, source port, and source scheme values of the created cookie.
    url: string?,
    /// Cookie domain.
    domain: string?,
    /// Cookie path.
    path: string?,
    /// True if cookie is secure.
    secure: bool?,
    /// True if cookie is http-only.
    http_only: bool? @json.rename("httpOnly"),
    /// Cookie SameSite type.
    same_site: CookieSameSite? @json.rename("sameSite"),
    /// Cookie expiration date, session cookie if not set
    expires: TimeSinceEpoch?,
    /// Cookie Priority.
    priority: CookiePriority?,
    /// Cookie source scheme type.
    source_scheme: CookieSourceScheme? @json.rename("sourceScheme"),
    /// Cookie source port. Valid values are {-1, [1, 65535]}, -1 indicates an unspecified port.
    /// An unspecified port value allows protocol clients to emulate legacy cookie scope for the port.
    /// This is a temporary ability and it will be removed in the future.
    source_port: int? @json.rename("sourcePort"),
    /// Cookie partition key. If not set, the cookie will be set as not partitioned.
    partition_key: CookiePartitionKey? @json.rename("partitionKey"),

    @@json.omit_nulls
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

/// Information about a signed exchange signature.
/// https://wicg.github.io/webpackage/draft-yasskin-httpbis-origin-signed-exchanges-impl.html#rfc.section.3.1
class SignedExchangeSignature {
    /// Signed exchange signature label.
    label: string,
    /// The hex string of signed exchange signature.
    signature: string,
    /// Signed exchange signature integrity.
    integrity: string,
    /// Signed exchange signature cert Url.
    cert_url: string? @json.rename("certUrl"),
    /// The hex string of signed exchange signature cert sha256.
    cert_sha256: string? @json.rename("certSha256"),
    /// Signed exchange signature validity Url.
    validity_url: string @json.rename("validityUrl"),
    /// Signed exchange signature date.
    date: int,
    /// Signed exchange signature expires.
    expires: int,
    /// The encoded certificates.
    certificates: string[]?,

    @@json.omit_nulls
}

/// Information about a signed exchange header.
/// https://wicg.github.io/webpackage/draft-yasskin-httpbis-origin-signed-exchanges-impl.html#cbor-representation
class SignedExchangeHeader {
    /// Signed exchange request URL.
    request_url: string @json.rename("requestUrl"),
    /// Signed exchange response code.
    response_code: int @json.rename("responseCode"),
    /// Signed exchange response headers.
    response_headers: Headers @json.rename("responseHeaders"),
    /// Signed exchange response signature.
    signatures: SignedExchangeSignature[],
    /// Signed exchange header integrity hash in the form of `sha256-<base64-hash-value>`.
    header_integrity: string @json.rename("headerIntegrity"),
}

/// Field type for a signed exchange related error.
type SignedExchangeErrorField = "signatureSig"
    | "signatureIntegrity"
    | "signatureCertUrl"
    | "signatureCertSha256"
    | "signatureValidityUrl"
    | "signatureTimestamps";

/// Information about a signed exchange response.
class SignedExchangeError {
    /// Error message.
    message: string,
    /// The index of the signature which caused the error.
    signature_index: int? @json.rename("signatureIndex"),
    /// The field which caused the error.
    error_field: SignedExchangeErrorField? @json.rename("errorField"),

    @@json.omit_nulls
}

/// Information about a signed exchange response.
class SignedExchangeInfo {
    /// The outer response of signed HTTP exchange which was received from network.
    outer_response: Response @json.rename("outerResponse"),
    /// Whether network response for the signed exchange was accompanied by
    /// extra headers.
    has_extra_info: bool @json.rename("hasExtraInfo"),
    /// Information about the signed exchange header.
    header: SignedExchangeHeader?,
    /// Security details for the signed exchange header.
    security_details: SecurityDetails? @json.rename("securityDetails"),
    /// Errors occurred while handling the signed exchange.
    errors: SignedExchangeError[]?,

    @@json.omit_nulls
}

class NetworkConditions {
    /// Only matching requests will be affected by these conditions. Patterns use the URLPattern constructor string
    /// syntax (https://urlpattern.spec.whatwg.org/) and must be absolute. If the pattern is empty, all requests are
    /// matched (including p2p connections).
    url_pattern: string @json.rename("urlPattern"),
    /// Minimum latency from request sent to response headers received (ms).
    latency: float,
    /// Maximal aggregated download throughput (bytes/sec). -1 disables download throttling.
    download_throughput: float @json.rename("downloadThroughput"),
    /// Maximal aggregated upload throughput (bytes/sec).  -1 disables upload throttling.
    upload_throughput: float @json.rename("uploadThroughput"),
    /// Connection type if known.
    connection_type: ConnectionType? @json.rename("connectionType"),
    /// WebRTC packet loss (percent, 0-100). 0 disables packet loss emulation, 100 drops all the packets.
    packet_loss: float? @json.rename("packetLoss"),
    /// WebRTC packet queue length (packet). 0 removes any queue length limitations.
    packet_queue_length: int? @json.rename("packetQueueLength"),
    /// WebRTC packetReordering feature.
    packet_reordering: bool? @json.rename("packetReordering"),
    /// True to emulate internet disconnection.
    offline: bool?,

    @@json.omit_nulls
}

class BlockPattern {
    /// URL pattern to match. Patterns use the URLPattern constructor string syntax
    /// (https://urlpattern.spec.whatwg.org/) and must be absolute. Example: `*://*:*/*.css`.
    url_pattern: string @json.rename("urlPattern"),
    /// Whether or not to block the pattern. If false, a matching request will not be blocked even if it matches a later
    /// `BlockPattern`.
    block: bool,
}

type DirectSocketDnsQueryType = "ipv4" | "ipv6";

class DirectTcpSocketOptions {
    /// TCP_NODELAY option
    no_delay: bool @json.rename("noDelay"),
    /// Expected to be unsigned integer.
    keep_alive_delay: float? @json.rename("keepAliveDelay"),
    /// Expected to be unsigned integer.
    send_buffer_size: float? @json.rename("sendBufferSize"),
    /// Expected to be unsigned integer.
    receive_buffer_size: float? @json.rename("receiveBufferSize"),
    dns_query_type: DirectSocketDnsQueryType? @json.rename("dnsQueryType"),

    @@json.omit_nulls
}

class DirectUdpSocketOptions {
    remote_addr: string? @json.rename("remoteAddr"),
    /// Unsigned int 16.
    remote_port: int? @json.rename("remotePort"),
    local_addr: string? @json.rename("localAddr"),
    /// Unsigned int 16.
    local_port: int? @json.rename("localPort"),
    dns_query_type: DirectSocketDnsQueryType? @json.rename("dnsQueryType"),
    /// Expected to be unsigned integer.
    send_buffer_size: float? @json.rename("sendBufferSize"),
    /// Expected to be unsigned integer.
    receive_buffer_size: float? @json.rename("receiveBufferSize"),
    multicast_loopback: bool? @json.rename("multicastLoopback"),
    /// Unsigned int 8.
    multicast_time_to_live: int? @json.rename("multicastTimeToLive"),
    multicast_allow_address_sharing: bool? @json.rename("multicastAllowAddressSharing"),

    @@json.omit_nulls
}

class DirectUdpMessage {
    data: cdp_types.Binary,
    /// Null for connected mode.
    remote_addr: string? @json.rename("remoteAddr"),
    /// Null for connected mode.
    /// Expected to be unsigned integer.
    remote_port: int? @json.rename("remotePort"),

    @@json.omit_nulls
}

type LocalNetworkAccessRequestPolicy = "Allow"
    | "BlockFromInsecureToMorePrivate"
    | "WarnFromInsecureToMorePrivate"
    | "PermissionBlock"
    | "PermissionWarn";

type IpAddressSpace = "Loopback" | "Local" | "Public" | "Unknown";

class ConnectTiming {
    /// Timing's requestTime is a baseline in seconds, while the other numbers are ticks in
    /// milliseconds relatively to this requestTime. Matches ResourceTiming's requestTime for
    /// the same request (but not for redirected requests).
    request_time: float @json.rename("requestTime"),
}

class ClientSecurityState {
    initiator_is_secure_context: bool @json.rename("initiatorIsSecureContext"),
    initiator_ip_address_space: IpAddressSpace @json.rename("initiatorIPAddressSpace"),
    local_network_access_request_policy: LocalNetworkAccessRequestPolicy
        @json.rename("localNetworkAccessRequestPolicy"),
}

/// Identifies the script on the stack that caused a resource or element to be
/// labeled as an ad. For resources, this indicates the context that triggered
/// the fetch. For elements, this indicates the context that caused the element
/// to be appended to the DOM.
class AdScriptIdentifier {
    /// The script's V8 identifier.
    script_id: root.js_protocol.runtime.ScriptId @json.rename("scriptId"),
    /// V8's debugging ID for the v8::Context.
    debugger_id: root.js_protocol.runtime.UniqueDebuggerId @json.rename("debuggerId"),
    /// The script's url (or generated name based on id if inline script).
    name: string,
}

/// Encapsulates the script ancestry and the root script filter list rule that
/// caused the resource or element to be labeled as an ad.
class AdAncestry {
    /// A chain of `AdScriptIdentifier`s representing the ancestry of an ad
    /// script that led to the creation of a resource or element. The chain is
    /// ordered from the script itself (lowest level) up to its root ancestor
    /// that was flagged by a filter list.
    ancestry_chain: AdScriptIdentifier[] @json.rename("ancestryChain"),
    /// The filter list rule that caused the root (last) script in
    /// `ancestryChain` to be tagged as an ad.
    root_script_filterlist_rule: string? @json.rename("rootScriptFilterlistRule"),

    @@json.omit_nulls
}

/// Represents the provenance of an ad resource or element. Only one of
/// `filterlistRule` or `adScriptAncestry` can be set. If `filterlistRule`
/// is provided, the resource URL directly matches a filter list rule. If
/// `adScriptAncestry` is provided, an ad script initiated the resource fetch or
/// appended the element to the DOM. If neither is provided, the entity is
/// known to be an ad, but provenance tracking information is unavailable.
class AdProvenance {
    /// The filterlist rule that matched, if any.
    filterlist_rule: string? @json.rename("filterlistRule"),
    /// The script ancestry that created the ad, if any.
    /// Note: depending on the context, this may represent the full ancestry up
    /// to the root script, or it may contain only one script representing the
    /// immediate ancestor.
    ad_script_ancestry: AdAncestry? @json.rename("adScriptAncestry"),

    @@json.omit_nulls
}

type CrossOriginOpenerPolicyValue = "SameOrigin"
    | "SameOriginAllowPopups"
    | "RestrictProperties"
    | "UnsafeNone"
    | "SameOriginPlusCoep"
    | "RestrictPropertiesPlusCoep"
    | "NoopenerAllowPopups";

class CrossOriginOpenerPolicyStatus {
    value: CrossOriginOpenerPolicyValue,
    report_only_value: CrossOriginOpenerPolicyValue @json.rename("reportOnlyValue"),
    reporting_endpoint: string? @json.rename("reportingEndpoint"),
    report_only_reporting_endpoint: string? @json.rename("reportOnlyReportingEndpoint"),

    @@json.omit_nulls
}

type CrossOriginEmbedderPolicyValue = "None" | "Credentialless" | "RequireCorp";

class CrossOriginEmbedderPolicyStatus {
    value: CrossOriginEmbedderPolicyValue,
    report_only_value: CrossOriginEmbedderPolicyValue @json.rename("reportOnlyValue"),
    reporting_endpoint: string? @json.rename("reportingEndpoint"),
    report_only_reporting_endpoint: string? @json.rename("reportOnlyReportingEndpoint"),

    @@json.omit_nulls
}

type ContentSecurityPolicySource = "HTTP" | "Meta";

class ContentSecurityPolicyStatus {
    effective_directives: string @json.rename("effectiveDirectives"),
    is_enforced: bool @json.rename("isEnforced"),
    source: ContentSecurityPolicySource,
}

class SecurityIsolationStatus {
    coop: CrossOriginOpenerPolicyStatus?,
    coep: CrossOriginEmbedderPolicyStatus?,
    csp: ContentSecurityPolicyStatus[]?,

    @@json.omit_nulls
}

/// The status of a Reporting API report.
type ReportStatus = "Queued" | "Pending" | "MarkedForRemoval" | "Success";

type ReportId = string;

/// An object representing a report generated by the Reporting API.
class ReportingApiReport {
    id: ReportId,
    /// The URL of the document that triggered the report.
    initiator_url: string @json.rename("initiatorUrl"),
    /// The name of the endpoint group that should be used to deliver the report.
    destination: string,
    /// The type of the report (specifies the set of data that is contained in the report body).
    type_: string @json.rename("type"),
    /// When the report was generated.
    timestamp: root.browser_protocol.network.TimeSinceEpoch,
    /// How many uploads deep the related request was.
    depth: int,
    /// The number of delivery attempts made so far, not including an active attempt.
    completed_attempts: int @json.rename("completedAttempts"),
    body: baml.json.json,
    status: ReportStatus,
}

class ReportingApiEndpoint {
    /// The URL of the endpoint to which reports may be delivered.
    url: string,
    /// Name of the endpoint group.
    group_name: string @json.rename("groupName"),
}

/// Unique identifier for a device bound session.
class DeviceBoundSessionKey {
    /// The site the session is set up for.
    site: string,
    /// The id of the session.
    id: string,
}

/// How the session was used (or not used).
type DeviceBoundSessionWithUsageUsage = "NotInScope"
    | "InScopeRefreshNotYetNeeded"
    | "InScopeRefreshNotAllowed"
    | "ProactiveRefreshNotPossible"
    | "ProactiveRefreshAttempted"
    | "Deferred";

/// How a device bound session was used during a request.
class DeviceBoundSessionWithUsage {
    /// The key for the session.
    session_key: DeviceBoundSessionKey @json.rename("sessionKey"),
    /// How the session was used (or not used).
    usage: DeviceBoundSessionWithUsageUsage,
}

/// A device bound session's cookie craving.
class DeviceBoundSessionCookieCraving {
    /// The name of the craving.
    name: string,
    /// The domain of the craving.
    domain: string,
    /// The path of the craving.
    path: string,
    /// The `Secure` attribute of the craving attributes.
    secure: bool,
    /// The `HttpOnly` attribute of the craving attributes.
    http_only: bool @json.rename("httpOnly"),
    /// The `SameSite` attribute of the craving attributes.
    same_site: CookieSameSite? @json.rename("sameSite"),

    @@json.omit_nulls
}

/// See comments on `net::device_bound_sessions::SessionInclusionRules::UrlRule::rule_type`.
type DeviceBoundSessionUrlRuleRuleType = "Exclude" | "Include";

/// A device bound session's inclusion URL rule.
class DeviceBoundSessionUrlRule {
    /// See comments on `net::device_bound_sessions::SessionInclusionRules::UrlRule::rule_type`.
    rule_type: DeviceBoundSessionUrlRuleRuleType @json.rename("ruleType"),
    /// See comments on `net::device_bound_sessions::SessionInclusionRules::UrlRule::host_pattern`.
    host_pattern: string @json.rename("hostPattern"),
    /// See comments on `net::device_bound_sessions::SessionInclusionRules::UrlRule::path_prefix`.
    path_prefix: string @json.rename("pathPrefix"),
}

/// A device bound session's inclusion rules.
class DeviceBoundSessionInclusionRules {
    /// See comments on `net::device_bound_sessions::SessionInclusionRules::origin_`.
    origin: string,
    /// Whether the whole site is included. See comments on
    /// `net::device_bound_sessions::SessionInclusionRules::include_site_` for more
    /// details; this boolean is true if that value is populated.
    include_site: bool @json.rename("includeSite"),
    /// See comments on `net::device_bound_sessions::SessionInclusionRules::url_rules_`.
    url_rules: DeviceBoundSessionUrlRule[] @json.rename("urlRules"),
}

/// A device bound session.
class DeviceBoundSession {
    /// The site and session ID of the session.
    key: DeviceBoundSessionKey,
    /// See comments on `net::device_bound_sessions::Session::refresh_url_`.
    refresh_url: string @json.rename("refreshUrl"),
    /// See comments on `net::device_bound_sessions::Session::inclusion_rules_`.
    inclusion_rules: DeviceBoundSessionInclusionRules @json.rename("inclusionRules"),
    /// See comments on `net::device_bound_sessions::Session::cookie_cravings_`.
    cookie_cravings: DeviceBoundSessionCookieCraving[] @json.rename("cookieCravings"),
    /// See comments on `net::device_bound_sessions::Session::expiry_date_`.
    expiry_date: root.browser_protocol.network.TimeSinceEpoch @json.rename("expiryDate"),
    /// See comments on `net::device_bound_sessions::Session::cached_challenge__`.
    cached_challenge: string? @json.rename("cachedChallenge"),
    /// See comments on `net::device_bound_sessions::Session::allowed_refresh_initiators_`.
    allowed_refresh_initiators: string[] @json.rename("allowedRefreshInitiators"),

    @@json.omit_nulls
}

/// A unique identifier for a device bound session event.
type DeviceBoundSessionEventId = string;

/// A fetch result for a device bound session creation or refresh.
/// LINT.IfChange(DeviceBoundSessionFetchResult)
type DeviceBoundSessionFetchResult = "Success"
    | "SigningKeyGenerationError"
    | "AttestationKeyGenerationError"
    | "SigningError"
    | "TransientSigningError"
    | "ServerRequestedTermination"
    | "InvalidSessionId"
    | "InvalidChallenge"
    | "TooManyChallenges"
    | "InvalidFetcherUrl"
    | "InvalidRefreshUrl"
    | "TransientHttpError"
    | "ScopeOriginSameSiteMismatch"
    | "RefreshUrlSameSiteMismatch"
    | "MismatchedSessionId"
    | "MissingScope"
    | "NoCredentials"
    | "SubdomainRegistrationWellKnownUnavailable"
    | "SubdomainRegistrationUnauthorized"
    | "SubdomainRegistrationWellKnownMalformed"
    | "SessionProviderWellKnownUnavailable"
    | "RelyingPartyWellKnownUnavailable"
    | "FederatedKeyThumbprintMismatch"
    | "InvalidFederatedSessionUrl"
    | "InvalidFederatedKey"
    | "TooManyRelyingOriginLabels"
    | "BoundCookieSetForbidden"
    | "NetError"
    | "ProxyError"
    | "EmptySessionConfig"
    | "InvalidCredentialsConfig"
    | "InvalidCredentialsType"
    | "InvalidCredentialsEmptyName"
    | "InvalidCredentialsCookie"
    | "PersistentHttpError"
    | "RegistrationAttemptedChallenge"
    | "InvalidScopeOrigin"
    | "ScopeOriginContainsPath"
    | "RefreshInitiatorNotString"
    | "RefreshInitiatorInvalidHostPattern"
    | "InvalidScopeSpecification"
    | "MissingScopeSpecificationType"
    | "EmptyScopeSpecificationDomain"
    | "EmptyScopeSpecificationPath"
    | "InvalidScopeSpecificationType"
    | "InvalidScopeIncludeSite"
    | "MissingScopeIncludeSite"
    | "FederatedNotAuthorizedByProvider"
    | "FederatedNotAuthorizedByRelyingParty"
    | "SessionProviderWellKnownMalformed"
    | "SessionProviderWellKnownHasProviderOrigin"
    | "RelyingPartyWellKnownMalformed"
    | "RelyingPartyWellKnownHasRelyingOrigins"
    | "InvalidFederatedSessionProviderSessionMissing"
    | "InvalidFederatedSessionWrongProviderOrigin"
    | "InvalidCredentialsCookieCreationTime"
    | "InvalidCredentialsCookieName"
    | "InvalidCredentialsCookieParsing"
    | "InvalidCredentialsCookieUnpermittedAttribute"
    | "InvalidCredentialsCookieInvalidDomain"
    | "InvalidCredentialsCookiePrefix"
    | "InvalidScopeRulePath"
    | "InvalidScopeRuleHostPattern"
    | "ScopeRuleOriginScopedHostPatternMismatch"
    | "ScopeRuleSiteScopedHostPatternMismatch"
    | "SigningQuotaExceeded"
    | "InvalidConfigJson"
    | "InvalidFederatedSessionProviderFailedToRestoreKey"
    | "FailedToUnwrapKey"
    | "SessionDeletedDuringRefresh"
    | "CrossOriginRegistrationSiteNotIncluded"
    | "InvalidPreProvisionedKeyInitiatorMissing"
    | "PreProvisionedKeyAccessNotGranted"
    | "PreProvisionedKeyNotFound"
    | "AttestationCertificationError"
    | "AttestationSigningError"
    | "FederatedRegistrationRedirected";

/// LINT.ThenChange(//content/browser/devtools/protocol/network_handler.cc:DeviceBoundSessionFetchResult)
/// Details about a failed device bound session network request.
class DeviceBoundSessionFailedRequest {
    /// The failed request URL.
    request_url: string @json.rename("requestUrl"),
    /// The net error of the response if it was not OK.
    net_error: string? @json.rename("netError"),
    /// The response code if the net error was OK and the response code was not
    /// 200.
    response_error: int? @json.rename("responseError"),
    /// The body of the response if the net error was OK, the response code was
    /// not 200, and the response body was not empty.
    response_error_body: string? @json.rename("responseErrorBody"),

    @@json.omit_nulls
}

/// Session event details specific to creation.
class CreationEventDetails {
    /// The result of the fetch attempt.
    fetch_result: DeviceBoundSessionFetchResult @json.rename("fetchResult"),
    /// The session if there was a newly created session. This is populated for
    /// all successful creation events.
    new_session: DeviceBoundSession? @json.rename("newSession"),
    /// Details about a failed device bound session network request if there was
    /// one.
    failed_request: DeviceBoundSessionFailedRequest? @json.rename("failedRequest"),

    @@json.omit_nulls
}

/// The result of a refresh.
/// LINT.IfChange(DeviceBoundSessionRefreshResult)
type RefreshEventDetailsRefreshResult = "Refreshed"
    | "InitializedService"
    | "Unreachable"
    | "ServerError"
    | "FatalError"
    | "SigningQuotaExceeded"
    | "RefreshedAsWaiter"
    | "TransientSigningError"
    | "InScopeRefreshNotYetNeeded"
    | "Canceled";

/// Session event details specific to refresh.
class RefreshEventDetails {
    /// The result of a refresh.
    /// LINT.IfChange(DeviceBoundSessionRefreshResult)
    refresh_result: RefreshEventDetailsRefreshResult @json.rename("refreshResult"),
    /// LINT.ThenChange(//net/device_bound_sessions/refresh_result.h:DeviceBoundSessionRefreshResult,//content/browser/devtools/protocol/network_handler.cc:DeviceBoundSessionRefreshResult)
    /// If there was a fetch attempt, the result of that.
    fetch_result: DeviceBoundSessionFetchResult? @json.rename("fetchResult"),
    /// The session display if there was a newly created session. This is populated
    /// for any refresh event that modifies the session config.
    new_session: DeviceBoundSession? @json.rename("newSession"),
    /// See comments on `net::device_bound_sessions::RefreshEventResult::was_fully_proactive_refresh`.
    was_fully_proactive_refresh: bool @json.rename("wasFullyProactiveRefresh"),
    /// Details about a failed device bound session network request if there was
    /// one.
    failed_request: DeviceBoundSessionFailedRequest? @json.rename("failedRequest"),

    @@json.omit_nulls
}

/// The reason for a session being deleted.
type TerminationEventDetailsDeletionReason = "Expired"
    | "FailedToRestoreKey"
    | "FailedToUnwrapKey"
    | "StoragePartitionCleared"
    | "ClearBrowsingData"
    | "ServerRequested"
    | "InvalidSessionParams"
    | "RefreshFatalError"
    | "DevTools"
    | "Replaced";

/// Session event details specific to termination.
class TerminationEventDetails {
    /// The reason for a session being deleted.
    deletion_reason: TerminationEventDetailsDeletionReason @json.rename("deletionReason"),
}

/// The result of a challenge.
type ChallengeEventDetailsChallengeResult = "Success"
    | "NoSessionId"
    | "NoSessionMatch"
    | "CantSetBoundCookie";

/// Session event details specific to challenges.
class ChallengeEventDetails {
    /// The result of a challenge.
    challenge_result: ChallengeEventDetailsChallengeResult @json.rename("challengeResult"),
    /// The challenge set.
    challenge: string,
}

/// An object providing the result of a network resource load.
class LoadNetworkResourcePageResult {
    success: bool,
    /// Optional values used for error reporting.
    net_error: float? @json.rename("netError"),
    net_error_name: string? @json.rename("netErrorName"),
    http_status_code: float? @json.rename("httpStatusCode"),
    /// If successful, one of the following two fields holds the result.
    stream: root.browser_protocol.io.StreamHandle?,
    /// Response headers.
    headers: root.browser_protocol.network.Headers?,

    @@json.omit_nulls
}

/// An options object that may be extended later to better support CORS,
/// CORB and streaming.
class LoadNetworkResourceOptions {
    disable_cache: bool @json.rename("disableCache"),
    include_credentials: bool @json.rename("includeCredentials"),
}

/// Clears browser cache.
class ClearBrowserCacheParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.clearBrowserCache"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.clearBrowserCache"
        }
    }

    implements cdp_types.Command {
        type Response = ClearBrowserCacheReturns;
    }
}

/// Clears browser cache.
class ClearBrowserCacheReturns {}

/// Clears browser cookies.
class ClearBrowserCookiesParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.clearBrowserCookies"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.clearBrowserCookies"
        }
    }

    implements cdp_types.Command {
        type Response = ClearBrowserCookiesReturns;
    }
}

/// Clears browser cookies.
class ClearBrowserCookiesReturns {}

/// Deletes browser cookies with matching name and url or domain/path/partitionKey pair.
class DeleteCookiesParams {
    /// Name of the cookies to remove.
    name: string,
    /// If specified, deletes all the cookies with the given name where domain and path match
    /// provided URL.
    url: string?,
    /// If specified, deletes only cookies with the exact domain.
    domain: string?,
    /// If specified, deletes only cookies with the exact path.
    path: string?,
    /// If specified, deletes only cookies with the the given name and partitionKey where
    /// all partition key attributes match the cookie partition key attribute.
    partition_key: CookiePartitionKey? @json.rename("partitionKey"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.deleteCookies"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.deleteCookies"
        }
    }

    implements cdp_types.Command {
        type Response = DeleteCookiesReturns;
    }
}

/// Deletes browser cookies with matching name and url or domain/path/partitionKey pair.
class DeleteCookiesReturns {}

/// Disables network tracking, prevents network events from being sent to the client.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables network tracking, prevents network events from being sent to the client.
class DisableReturns {}

/// Activates emulation of network conditions. This command is deprecated in favor of the emulateNetworkConditionsByRule
/// and overrideNetworkState commands, which can be used together to the same effect.
class EmulateNetworkConditionsParams {
    /// True to emulate internet disconnection.
    offline: bool,
    /// Minimum latency from request sent to response headers received (ms).
    latency: float,
    /// Maximal aggregated download throughput (bytes/sec). -1 disables download throttling.
    download_throughput: float @json.rename("downloadThroughput"),
    /// Maximal aggregated upload throughput (bytes/sec).  -1 disables upload throttling.
    upload_throughput: float @json.rename("uploadThroughput"),
    /// Connection type if known.
    connection_type: ConnectionType? @json.rename("connectionType"),
    /// WebRTC packet loss (percent, 0-100). 0 disables packet loss emulation, 100 drops all the packets.
    packet_loss: float? @json.rename("packetLoss"),
    /// WebRTC packet queue length (packet). 0 removes any queue length limitations.
    packet_queue_length: int? @json.rename("packetQueueLength"),
    /// WebRTC packetReordering feature.
    packet_reordering: bool? @json.rename("packetReordering"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.emulateNetworkConditions"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.emulateNetworkConditions"
        }
    }

    implements cdp_types.Command {
        type Response = EmulateNetworkConditionsReturns;
    }
}

/// Activates emulation of network conditions. This command is deprecated in favor of the emulateNetworkConditionsByRule
/// and overrideNetworkState commands, which can be used together to the same effect.
class EmulateNetworkConditionsReturns {}

/// Activates emulation of network conditions for individual requests using URL match patterns. Unlike the deprecated
/// Network.emulateNetworkConditions this method does not affect `navigator` state. Use Network.overrideNetworkState to
/// explicitly modify `navigator` behavior.
class EmulateNetworkConditionsByRuleParams {
    /// True to emulate offline service worker.
    emulate_offline_service_worker: bool? @json.rename("emulateOfflineServiceWorker"),
    /// Configure conditions for matching requests. If multiple entries match a request, the first entry wins.  Global
    /// conditions can be configured by leaving the urlPattern for the conditions empty. These global conditions are
    /// also applied for throttling of p2p connections.
    matched_network_conditions: NetworkConditions[] @json.rename("matchedNetworkConditions"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.emulateNetworkConditionsByRule"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.emulateNetworkConditionsByRule"
        }
    }

    implements cdp_types.Command {
        type Response = EmulateNetworkConditionsByRuleReturns;
    }
}

/// Activates emulation of network conditions for individual requests using URL match patterns. Unlike the deprecated
/// Network.emulateNetworkConditions this method does not affect `navigator` state. Use Network.overrideNetworkState to
/// explicitly modify `navigator` behavior.
class EmulateNetworkConditionsByRuleReturns {
    /// An id for each entry in matchedNetworkConditions. The id will be included in the requestWillBeSentExtraInfo for
    /// requests affected by a rule.
    rule_ids: string[] @json.rename("ruleIds"),
}

/// Override the state of navigator.onLine and navigator.connection.
class OverrideNetworkStateParams {
    /// True to emulate internet disconnection.
    offline: bool,
    /// Minimum latency from request sent to response headers received (ms).
    latency: float,
    /// Maximal aggregated download throughput (bytes/sec). -1 disables download throttling.
    download_throughput: float @json.rename("downloadThroughput"),
    /// Maximal aggregated upload throughput (bytes/sec).  -1 disables upload throttling.
    upload_throughput: float @json.rename("uploadThroughput"),
    /// Connection type if known.
    connection_type: ConnectionType? @json.rename("connectionType"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.overrideNetworkState"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.overrideNetworkState"
        }
    }

    implements cdp_types.Command {
        type Response = OverrideNetworkStateReturns;
    }
}

/// Override the state of navigator.onLine and navigator.connection.
class OverrideNetworkStateReturns {}

/// Enables network tracking, network events will now be delivered to the client.
class EnableParams {
    /// Buffer size in bytes to use when preserving network payloads (XHRs, etc).
    /// This is the maximum number of bytes that will be collected by this
    /// DevTools session.
    max_total_buffer_size: int? @json.rename("maxTotalBufferSize"),
    /// Per-resource buffer size in bytes to use when preserving network payloads (XHRs, etc).
    max_resource_buffer_size: int? @json.rename("maxResourceBufferSize"),
    /// Longest post body size (in bytes) that would be included in requestWillBeSent notification
    max_post_data_size: int? @json.rename("maxPostDataSize"),
    /// Whether DirectSocket chunk send/receive events should be reported.
    report_direct_socket_traffic: bool? @json.rename("reportDirectSocketTraffic"),
    /// Enable storing response bodies outside of renderer, so that these survive
    /// a cross-process navigation. Requires maxTotalBufferSize to be set.
    /// Currently defaults to false. This field is being deprecated in favor of the dedicated
    /// configureDurableMessages command, due to the possibility of deadlocks when awaiting
    /// Network.enable before issuing Runtime.runIfWaitingForDebugger.
    enable_durable_messages: bool? @json.rename("enableDurableMessages"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables network tracking, network events will now be delivered to the client.
class EnableReturns {}

/// Configures storing response bodies outside of renderer, so that these survive
/// a cross-process navigation.
/// If maxTotalBufferSize is not set, durable messages are disabled.
class ConfigureDurableMessagesParams {
    /// Buffer size in bytes to use when preserving network payloads (XHRs, etc).
    max_total_buffer_size: int? @json.rename("maxTotalBufferSize"),
    /// Per-resource buffer size in bytes to use when preserving network payloads (XHRs, etc).
    max_resource_buffer_size: int? @json.rename("maxResourceBufferSize"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.configureDurableMessages"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.configureDurableMessages"
        }
    }

    implements cdp_types.Command {
        type Response = ConfigureDurableMessagesReturns;
    }
}

/// Configures storing response bodies outside of renderer, so that these survive
/// a cross-process navigation.
/// If maxTotalBufferSize is not set, durable messages are disabled.
class ConfigureDurableMessagesReturns {}

/// Returns the DER-encoded certificate.
class GetCertificateParams {
    /// Origin to get certificate for.
    origin: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.getCertificate"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.getCertificate"
        }
    }

    implements cdp_types.Command {
        type Response = GetCertificateReturns;
    }
}

/// Returns the DER-encoded certificate.
class GetCertificateReturns {
    table_names: string[] @json.rename("tableNames"),
}

/// Returns all browser cookies for the current URL. Depending on the backend support, will return
/// detailed cookie information in the `cookies` field.
class GetCookiesParams {
    /// The list of URLs for which applicable cookies will be fetched.
    /// If not specified, it's assumed to be set to the list containing
    /// the URLs of the page and all of its subframes.
    urls: string[]?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.getCookies"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.getCookies"
        }
    }

    implements cdp_types.Command {
        type Response = GetCookiesReturns;
    }
}

/// Returns all browser cookies for the current URL. Depending on the backend support, will return
/// detailed cookie information in the `cookies` field.
class GetCookiesReturns {
    /// Array of cookie objects.
    cookies: Cookie[],
}

/// Returns content served for the given request.
class GetResponseBodyParams {
    /// Identifier of the network request to get content for.
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.getResponseBody"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.getResponseBody"
        }
    }

    implements cdp_types.Command {
        type Response = GetResponseBodyReturns;
    }
}

/// Returns content served for the given request.
class GetResponseBodyReturns {
    /// Response body.
    body: string,
    /// True, if content was sent as base64.
    base64_encoded: bool @json.rename("base64Encoded"),
}

/// Returns post data sent with the request. Returns an error when no data was sent with the request.
class GetRequestPostDataParams {
    /// Identifier of the network request to get content for.
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.getRequestPostData"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.getRequestPostData"
        }
    }

    implements cdp_types.Command {
        type Response = GetRequestPostDataReturns;
    }
}

/// Returns post data sent with the request. Returns an error when no data was sent with the request.
class GetRequestPostDataReturns {
    /// Request body string, omitting files from multipart requests
    post_data: string @json.rename("postData"),
    /// True, if content was sent as base64.
    base64_encoded: bool @json.rename("base64Encoded"),
}

/// This method sends a new XMLHttpRequest which is identical to the original one. The following
/// parameters should be identical: method, url, async, request body, extra headers, withCredentials
/// attribute, user, password.
class ReplayXhrParams {
    /// Identifier of XHR to replay.
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.replayXHR"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.replayXHR"
        }
    }

    implements cdp_types.Command {
        type Response = ReplayXhrReturns;
    }
}

/// This method sends a new XMLHttpRequest which is identical to the original one. The following
/// parameters should be identical: method, url, async, request body, extra headers, withCredentials
/// attribute, user, password.
class ReplayXhrReturns {}

/// Searches for given string in response content.
class SearchInResponseBodyParams {
    /// Identifier of the network response to search.
    request_id: RequestId @json.rename("requestId"),
    /// String to search for.
    query: string,
    /// If true, search is case sensitive.
    case_sensitive: bool? @json.rename("caseSensitive"),
    /// If true, treats string parameter as regex.
    is_regex: bool? @json.rename("isRegex"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.searchInResponseBody"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.searchInResponseBody"
        }
    }

    implements cdp_types.Command {
        type Response = SearchInResponseBodyReturns;
    }
}

/// Searches for given string in response content.
class SearchInResponseBodyReturns {
    /// List of search matches.
    result: root.js_protocol.debugger.SearchMatch[],
}

/// Blocks URLs from loading.
class SetBlockedUrLsParams {
    /// Patterns to match in the order in which they are given. These patterns
    /// also take precedence over any wildcard patterns defined in `urls`.
    url_patterns: BlockPattern[]? @json.rename("urlPatterns"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setBlockedURLs"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setBlockedURLs"
        }
    }

    implements cdp_types.Command {
        type Response = SetBlockedUrLsReturns;
    }
}

/// Blocks URLs from loading.
class SetBlockedUrLsReturns {}

/// Toggles ignoring of service worker for each request.
class SetBypassServiceWorkerParams {
    /// Bypass service worker and load from network.
    bypass: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setBypassServiceWorker"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setBypassServiceWorker"
        }
    }

    implements cdp_types.Command {
        type Response = SetBypassServiceWorkerReturns;
    }
}

/// Toggles ignoring of service worker for each request.
class SetBypassServiceWorkerReturns {}

/// Toggles ignoring cache for each request. If `true`, cache will not be used.
class SetCacheDisabledParams {
    /// Cache disabled state.
    cache_disabled: bool @json.rename("cacheDisabled"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setCacheDisabled"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setCacheDisabled"
        }
    }

    implements cdp_types.Command {
        type Response = SetCacheDisabledReturns;
    }
}

/// Toggles ignoring cache for each request. If `true`, cache will not be used.
class SetCacheDisabledReturns {}

/// Sets a cookie with the given cookie data; may overwrite equivalent cookies if they exist.
class SetCookieParams {
    /// Cookie name.
    name: string,
    /// Cookie value.
    value: string,
    /// The request-URI to associate with the setting of the cookie. This value can affect the
    /// default domain, path, source port, and source scheme values of the created cookie.
    url: string?,
    /// Cookie domain.
    domain: string?,
    /// Cookie path.
    path: string?,
    /// True if cookie is secure.
    secure: bool?,
    /// True if cookie is http-only.
    http_only: bool? @json.rename("httpOnly"),
    /// Cookie SameSite type.
    same_site: CookieSameSite? @json.rename("sameSite"),
    /// Cookie expiration date, session cookie if not set
    expires: TimeSinceEpoch?,
    /// Cookie Priority type.
    priority: CookiePriority?,
    /// Cookie source scheme type.
    source_scheme: CookieSourceScheme? @json.rename("sourceScheme"),
    /// Cookie source port. Valid values are {-1, [1, 65535]}, -1 indicates an unspecified port.
    /// An unspecified port value allows protocol clients to emulate legacy cookie scope for the port.
    /// This is a temporary ability and it will be removed in the future.
    source_port: int? @json.rename("sourcePort"),
    /// Cookie partition key. If not set, the cookie will be set as not partitioned.
    partition_key: CookiePartitionKey? @json.rename("partitionKey"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setCookie"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setCookie"
        }
    }

    implements cdp_types.Command {
        type Response = SetCookieReturns;
    }
}

/// Sets a cookie with the given cookie data; may overwrite equivalent cookies if they exist.
class SetCookieReturns {}

/// Sets given cookies.
class SetCookiesParams {
    /// Cookies to be set.
    cookies: CookieParam[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setCookies"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setCookies"
        }
    }

    implements cdp_types.Command {
        type Response = SetCookiesReturns;
    }
}

/// Sets given cookies.
class SetCookiesReturns {}

/// Specifies whether to always send extra HTTP headers with the requests from this page.
class SetExtraHttpHeadersParams {
    /// Map with extra HTTP headers.
    headers: Headers,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setExtraHTTPHeaders"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setExtraHTTPHeaders"
        }
    }

    implements cdp_types.Command {
        type Response = SetExtraHttpHeadersReturns;
    }
}

/// Specifies whether to always send extra HTTP headers with the requests from this page.
class SetExtraHttpHeadersReturns {}

/// Specifies whether to attach a page script stack id in requests
class SetAttachDebugStackParams {
    /// Whether to attach a page script stack for debugging purpose.
    enabled: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setAttachDebugStack"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setAttachDebugStack"
        }
    }

    implements cdp_types.Command {
        type Response = SetAttachDebugStackReturns;
    }
}

/// Specifies whether to attach a page script stack id in requests
class SetAttachDebugStackReturns {}

/// Allows overriding user agent with the given string.
class SetUserAgentOverrideParams {
    /// User agent to use.
    user_agent: string @json.rename("userAgent"),
    /// Browser language to emulate.
    accept_language: string? @json.rename("acceptLanguage"),
    /// The platform navigator.platform should return.
    platform: string?,
    /// To be sent in Sec-CH-UA-* headers and returned in navigator.userAgentData
    user_agent_metadata: root.browser_protocol.emulation.UserAgentMetadata?
        @json.rename("userAgentMetadata"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setUserAgentOverride"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setUserAgentOverride"
        }
    }

    implements cdp_types.Command {
        type Response = SetUserAgentOverrideReturns;
    }
}

/// Allows overriding user agent with the given string.
class SetUserAgentOverrideReturns {}

/// Enables streaming of the response for the given requestId.
/// If enabled, the dataReceived event contains the data that was received during streaming.
class StreamResourceContentParams {
    /// Identifier of the request to stream.
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.streamResourceContent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.streamResourceContent"
        }
    }

    implements cdp_types.Command {
        type Response = StreamResourceContentReturns;
    }
}

/// Enables streaming of the response for the given requestId.
/// If enabled, the dataReceived event contains the data that was received during streaming.
class StreamResourceContentReturns {
    /// Data that has been buffered until streaming is enabled.
    buffered_data: cdp_types.Binary @json.rename("bufferedData"),
}

/// Returns information about the COEP/COOP isolation status.
class GetSecurityIsolationStatusParams {
    /// If no frameId is provided, the status of the target is provided.
    frame_id: root.browser_protocol.page.FrameId? @json.rename("frameId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.getSecurityIsolationStatus"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.getSecurityIsolationStatus"
        }
    }

    implements cdp_types.Command {
        type Response = GetSecurityIsolationStatusReturns;
    }
}

/// Returns information about the COEP/COOP isolation status.
class GetSecurityIsolationStatusReturns {
    status: SecurityIsolationStatus,
}

/// Enables tracking for the Reporting API, events generated by the Reporting API will now be delivered to the client.
/// Enabling triggers 'reportingApiReportAdded' for all existing reports.
class EnableReportingApiParams {
    /// Whether to enable or disable events for the Reporting API
    enable: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.enableReportingApi"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.enableReportingApi"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReportingApiReturns;
    }
}

/// Enables tracking for the Reporting API, events generated by the Reporting API will now be delivered to the client.
/// Enabling triggers 'reportingApiReportAdded' for all existing reports.
class EnableReportingApiReturns {}

/// Sets up tracking device bound sessions and fetching of initial set of sessions.
class EnableDeviceBoundSessionsParams {
    /// Whether to enable or disable events.
    enable: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.enableDeviceBoundSessions"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.enableDeviceBoundSessions"
        }
    }

    implements cdp_types.Command {
        type Response = EnableDeviceBoundSessionsReturns;
    }
}

/// Sets up tracking device bound sessions and fetching of initial set of sessions.
class EnableDeviceBoundSessionsReturns {}

/// Deletes a device bound session.
class DeleteDeviceBoundSessionParams {
    key: DeviceBoundSessionKey,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.deleteDeviceBoundSession"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.deleteDeviceBoundSession"
        }
    }

    implements cdp_types.Command {
        type Response = DeleteDeviceBoundSessionReturns;
    }
}

/// Deletes a device bound session.
class DeleteDeviceBoundSessionReturns {}

/// Fetches the schemeful site for a specific origin.
class FetchSchemefulSiteParams {
    /// The URL origin.
    origin: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.fetchSchemefulSite"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.fetchSchemefulSite"
        }
    }

    implements cdp_types.Command {
        type Response = FetchSchemefulSiteReturns;
    }
}

/// Fetches the schemeful site for a specific origin.
class FetchSchemefulSiteReturns {
    /// The corresponding schemeful site.
    schemeful_site: string @json.rename("schemefulSite"),
}

/// Fetches the resource and returns the content.
class LoadNetworkResourceParams {
    /// Frame id to get the resource for. Mandatory for frame targets, and
    /// should be omitted for worker targets.
    frame_id: root.browser_protocol.page.FrameId? @json.rename("frameId"),
    /// URL of the resource to get content for.
    url: string,
    /// Options for the request.
    options: LoadNetworkResourceOptions,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.loadNetworkResource"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.loadNetworkResource"
        }
    }

    implements cdp_types.Command {
        type Response = LoadNetworkResourceReturns;
    }
}

/// Fetches the resource and returns the content.
class LoadNetworkResourceReturns {
    resource: LoadNetworkResourcePageResult,
}

/// Sets Controls for third-party cookie access
/// Page reload is required before the new cookie behavior will be observed
class SetCookieControlsParams {
    /// Whether 3pc restriction is enabled.
    enable_third_party_cookie_restriction: bool @json.rename("enableThirdPartyCookieRestriction"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.setCookieControls"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.setCookieControls"
        }
    }

    implements cdp_types.Command {
        type Response = SetCookieControlsReturns;
    }
}

/// Sets Controls for third-party cookie access
/// Page reload is required before the new cookie behavior will be observed
class SetCookieControlsReturns {}

/// Fired when data chunk was received over the network.
class EventDataReceived {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Data chunk length.
    data_length: int @json.rename("dataLength"),
    /// Actual bytes received (might be less than dataLength for compressed encodings).
    encoded_data_length: int @json.rename("encodedDataLength"),
    /// Data that was received.
    data: cdp_types.Binary?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.dataReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.dataReceived"
        }
    }
}

/// Fired when EventSource message is received.
class EventEventSourceMessageReceived {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Message type.
    event_name: string @json.rename("eventName"),
    /// Message identifier.
    event_id: string @json.rename("eventId"),
    /// Message content.
    data: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.eventSourceMessageReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.eventSourceMessageReceived"
        }
    }
}

/// Fired when HTTP request has failed to load.
class EventLoadingFailed {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Resource type.
    type_: ResourceType @json.rename("type"),
    /// Error message. List of network errors: https://cs.chromium.org/chromium/src/net/base/net_error_list.h
    error_text: string @json.rename("errorText"),
    /// True if loading was canceled.
    canceled: bool?,
    /// The reason why loading was blocked, if any.
    blocked_reason: BlockedReason? @json.rename("blockedReason"),
    /// The reason why loading was blocked by CORS, if any.
    cors_error_status: CorsErrorStatus? @json.rename("corsErrorStatus"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.loadingFailed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.loadingFailed"
        }
    }
}

/// Fired when HTTP request has finished loading.
class EventLoadingFinished {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Total number of bytes received for this request.
    encoded_data_length: float @json.rename("encodedDataLength"),
    /// Size of the response body before removing content encodings.
    /// Includes cached bodies, but excludes headers and transfer framing.
    encoded_body_length: float? @json.rename("encodedBodyLength"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.loadingFinished"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.loadingFinished"
        }
    }
}

/// Fired if request ended up loading from cache.
class EventRequestServedFromCache {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.requestServedFromCache"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.requestServedFromCache"
        }
    }
}

/// Fired when page is about to send HTTP request.
class EventRequestWillBeSent {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Loader identifier. Empty string if the request is fetched from worker.
    loader_id: LoaderId @json.rename("loaderId"),
    /// URL of the document this request is loaded for.
    document_url: string @json.rename("documentURL"),
    /// Request data.
    request: Request,
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Timestamp.
    wall_time: TimeSinceEpoch @json.rename("wallTime"),
    /// Request initiator.
    initiator: Initiator,
    /// In the case that redirectResponse is populated, this flag indicates whether
    /// requestWillBeSentExtraInfo and responseReceivedExtraInfo events will be or were emitted
    /// for the request which was just redirected.
    redirect_has_extra_info: bool @json.rename("redirectHasExtraInfo"),
    /// Redirect response data.
    redirect_response: Response? @json.rename("redirectResponse"),
    /// Type of this resource.
    type_: ResourceType? @json.rename("type"),
    /// Frame identifier.
    frame_id: root.browser_protocol.page.FrameId? @json.rename("frameId"),
    /// Whether the request is initiated by a user gesture. Defaults to false.
    has_user_gesture: bool? @json.rename("hasUserGesture"),
    /// The render-blocking behavior of the request.
    render_blocking_behavior: RenderBlockingBehavior? @json.rename("renderBlockingBehavior"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.requestWillBeSent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.requestWillBeSent"
        }
    }
}

/// Fired when resource loading priority is changed
class EventResourceChangedPriority {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// New priority
    new_priority: ResourcePriority @json.rename("newPriority"),
    /// Timestamp.
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.resourceChangedPriority"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.resourceChangedPriority"
        }
    }
}

/// Fired when a signed exchange was received over the network
class EventSignedExchangeReceived {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Information about the signed exchange response.
    info: SignedExchangeInfo,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.signedExchangeReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.signedExchangeReceived"
        }
    }
}

/// Fired when HTTP response is available.
class EventResponseReceived {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Loader identifier. Empty string if the request is fetched from worker.
    loader_id: LoaderId @json.rename("loaderId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Resource type.
    type_: ResourceType @json.rename("type"),
    /// Response data.
    response: Response,
    /// Indicates whether requestWillBeSentExtraInfo and responseReceivedExtraInfo events will be
    /// or were emitted for this request.
    has_extra_info: bool @json.rename("hasExtraInfo"),
    /// Frame identifier.
    frame_id: root.browser_protocol.page.FrameId? @json.rename("frameId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.responseReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.responseReceived"
        }
    }
}

/// Fired when WebSocket is closed.
class EventWebSocketClosed {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketClosed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketClosed"
        }
    }
}

/// Fired upon WebSocket creation.
class EventWebSocketCreated {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// WebSocket request URL.
    url: string,
    /// Request initiator.
    initiator: Initiator?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketCreated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketCreated"
        }
    }
}

/// Fired when WebSocket message error occurs.
class EventWebSocketFrameError {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// WebSocket error message.
    error_message: string @json.rename("errorMessage"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketFrameError"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketFrameError"
        }
    }
}

/// Fired when WebSocket message is received.
class EventWebSocketFrameReceived {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// WebSocket response data.
    response: WebSocketFrame,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketFrameReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketFrameReceived"
        }
    }
}

/// Fired when WebSocket message is sent.
class EventWebSocketFrameSent {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// WebSocket response data.
    response: WebSocketFrame,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketFrameSent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketFrameSent"
        }
    }
}

/// Fired when WebSocket handshake response becomes available.
class EventWebSocketHandshakeResponseReceived {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// WebSocket response data.
    response: WebSocketResponse,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketHandshakeResponseReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketHandshakeResponseReceived"
        }
    }
}

/// Fired when WebSocket is about to initiate handshake.
class EventWebSocketWillSendHandshakeRequest {
    /// Request identifier.
    request_id: RequestId @json.rename("requestId"),
    /// Timestamp.
    timestamp: MonotonicTime,
    /// UTC Timestamp.
    wall_time: TimeSinceEpoch @json.rename("wallTime"),
    /// WebSocket request data.
    request: WebSocketRequest,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webSocketWillSendHandshakeRequest"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webSocketWillSendHandshakeRequest"
        }
    }
}

/// Fired upon WebTransport creation.
class EventWebTransportCreated {
    /// WebTransport identifier.
    transport_id: RequestId @json.rename("transportId"),
    /// WebTransport request URL.
    url: string,
    /// Timestamp.
    timestamp: MonotonicTime,
    /// Request initiator.
    initiator: Initiator?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webTransportCreated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webTransportCreated"
        }
    }
}

/// Fired when WebTransport handshake is finished.
class EventWebTransportConnectionEstablished {
    /// WebTransport identifier.
    transport_id: RequestId @json.rename("transportId"),
    /// Timestamp.
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webTransportConnectionEstablished"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webTransportConnectionEstablished"
        }
    }
}

/// Fired when WebTransport is disposed.
class EventWebTransportClosed {
    /// WebTransport identifier.
    transport_id: RequestId @json.rename("transportId"),
    /// Timestamp.
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.webTransportClosed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.webTransportClosed"
        }
    }
}

/// Fired upon direct_socket.TCPSocket creation.
class EventDirectTcpSocketCreated {
    identifier: RequestId,
    remote_addr: string @json.rename("remoteAddr"),
    /// Unsigned int 16.
    remote_port: int @json.rename("remotePort"),
    options: DirectTcpSocketOptions,
    timestamp: MonotonicTime,
    initiator: Initiator?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directTCPSocketCreated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directTCPSocketCreated"
        }
    }
}

/// Fired when direct_socket.TCPSocket connection is opened.
class EventDirectTcpSocketOpened {
    identifier: RequestId,
    remote_addr: string @json.rename("remoteAddr"),
    /// Expected to be unsigned integer.
    remote_port: int @json.rename("remotePort"),
    timestamp: MonotonicTime,
    local_addr: string? @json.rename("localAddr"),
    /// Expected to be unsigned integer.
    local_port: int? @json.rename("localPort"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directTCPSocketOpened"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directTCPSocketOpened"
        }
    }
}

/// Fired when direct_socket.TCPSocket is aborted.
class EventDirectTcpSocketAborted {
    identifier: RequestId,
    error_message: ErrorReason @json.rename("errorMessage"),
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directTCPSocketAborted"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directTCPSocketAborted"
        }
    }
}

/// Fired when direct_socket.TCPSocket is closed.
class EventDirectTcpSocketClosed {
    identifier: RequestId,
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directTCPSocketClosed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directTCPSocketClosed"
        }
    }
}

/// Fired when data is sent to tcp direct socket stream.
class EventDirectTcpSocketChunkSent {
    identifier: RequestId,
    data: cdp_types.Binary,
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directTCPSocketChunkSent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directTCPSocketChunkSent"
        }
    }
}

/// Fired when data is received from tcp direct socket stream.
class EventDirectTcpSocketChunkReceived {
    identifier: RequestId,
    data: cdp_types.Binary,
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directTCPSocketChunkReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directTCPSocketChunkReceived"
        }
    }
}

class EventDirectUdpSocketJoinedMulticastGroup {
    identifier: RequestId,
    /// Multicast group address.
    ip_address: string @json.rename("IPAddress"),
    /// Source address of a source-specific multicast (SSM) membership. Absent
    /// for any-source multicast (ASM) memberships.
    source_address: string? @json.rename("sourceAddress"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketJoinedMulticastGroup"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketJoinedMulticastGroup"
        }
    }
}

class EventDirectUdpSocketLeftMulticastGroup {
    identifier: RequestId,
    /// Multicast group address.
    ip_address: string @json.rename("IPAddress"),
    /// Source address of a source-specific multicast (SSM) membership. Absent
    /// for any-source multicast (ASM) memberships.
    source_address: string? @json.rename("sourceAddress"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketLeftMulticastGroup"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketLeftMulticastGroup"
        }
    }
}

/// Fired upon direct_socket.UDPSocket creation.
class EventDirectUdpSocketCreated {
    identifier: RequestId,
    options: DirectUdpSocketOptions,
    timestamp: MonotonicTime,
    initiator: Initiator?,

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketCreated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketCreated"
        }
    }
}

/// Fired when direct_socket.UDPSocket connection is opened.
class EventDirectUdpSocketOpened {
    identifier: RequestId,
    local_addr: string @json.rename("localAddr"),
    /// Expected to be unsigned integer.
    local_port: int @json.rename("localPort"),
    timestamp: MonotonicTime,
    remote_addr: string? @json.rename("remoteAddr"),
    /// Expected to be unsigned integer.
    remote_port: int? @json.rename("remotePort"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketOpened"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketOpened"
        }
    }
}

/// Fired when direct_socket.UDPSocket is aborted.
class EventDirectUdpSocketAborted {
    identifier: RequestId,
    error_message: ErrorReason @json.rename("errorMessage"),
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketAborted"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketAborted"
        }
    }
}

/// Fired when direct_socket.UDPSocket is closed.
class EventDirectUdpSocketClosed {
    identifier: RequestId,
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketClosed"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketClosed"
        }
    }
}

/// Fired when message is sent to udp direct socket stream.
class EventDirectUdpSocketChunkSent {
    identifier: RequestId,
    message: DirectUdpMessage,
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketChunkSent"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketChunkSent"
        }
    }
}

/// Fired when message is received from udp direct socket stream.
class EventDirectUdpSocketChunkReceived {
    identifier: RequestId,
    message: DirectUdpMessage,
    timestamp: MonotonicTime,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.directUDPSocketChunkReceived"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.directUDPSocketChunkReceived"
        }
    }
}

/// Fired when additional information about a requestWillBeSent event is available from the
/// network stack. Not every requestWillBeSent event will have an additional
/// requestWillBeSentExtraInfo fired for it, and there is no guarantee whether requestWillBeSent
/// or requestWillBeSentExtraInfo will be fired first for the same request.
class EventRequestWillBeSentExtraInfo {
    /// Request identifier. Used to match this information to an existing requestWillBeSent event.
    request_id: RequestId @json.rename("requestId"),
    /// A list of cookies potentially associated to the requested URL. This includes both cookies sent with
    /// the request and the ones not sent; the latter are distinguished by having blockedReasons field set.
    associated_cookies: AssociatedCookie[] @json.rename("associatedCookies"),
    /// Raw request headers as they will be sent over the wire.
    headers: Headers,
    /// Connection timing information for the request.
    connect_timing: ConnectTiming @json.rename("connectTiming"),
    /// How the request site's device bound sessions were used during this request.
    device_bound_session_usages: DeviceBoundSessionWithUsage[]?
        @json.rename("deviceBoundSessionUsages"),
    /// The client security state set for the request.
    client_security_state: ClientSecurityState? @json.rename("clientSecurityState"),
    /// Whether the site has partitioned cookies stored in a partition different than the current one.
    site_has_cookie_in_other_partition: bool? @json.rename("siteHasCookieInOtherPartition"),
    /// The network conditions id if this request was affected by network conditions configured via
    /// emulateNetworkConditionsByRule.
    applied_network_conditions_id: string? @json.rename("appliedNetworkConditionsId"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.requestWillBeSentExtraInfo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.requestWillBeSentExtraInfo"
        }
    }
}

/// Fired when additional information about a responseReceived event is available from the network
/// stack. Not every responseReceived event will have an additional responseReceivedExtraInfo for
/// it, and responseReceivedExtraInfo may be fired before or after responseReceived.
class EventResponseReceivedExtraInfo {
    /// Request identifier. Used to match this information to another responseReceived event.
    request_id: RequestId @json.rename("requestId"),
    /// A list of cookies which were not stored from the response along with the corresponding
    /// reasons for blocking. The cookies here may not be valid due to syntax errors, which
    /// are represented by the invalid cookie line string instead of a proper cookie.
    blocked_cookies: BlockedSetCookieWithReason[] @json.rename("blockedCookies"),
    /// Raw response headers as they were received over the wire.
    /// Duplicate headers in the response are represented as a single key with their values
    /// concatentated using `\n` as the separator.
    /// See also `headersText` that contains verbatim text for HTTP/1.*.
    headers: Headers,
    /// The IP address space of the resource. The address space can only be determined once the transport
    /// established the connection, so we can't send it in `requestWillBeSentExtraInfo`.
    resource_ip_address_space: IpAddressSpace @json.rename("resourceIPAddressSpace"),
    /// The status code of the response. This is useful in cases the request failed and no responseReceived
    /// event is triggered, which is the case for, e.g., CORS errors. This is also the correct status code
    /// for cached requests, where the status in responseReceived is a 200 and this will be 304.
    status_code: int @json.rename("statusCode"),
    /// Raw response header text as it was received over the wire. The raw text may not always be
    /// available, such as in the case of HTTP/2 or QUIC.
    headers_text: string? @json.rename("headersText"),
    /// The cookie partition key that will be used to store partitioned cookies set in this response.
    /// Only sent when partitioned cookies are enabled.
    cookie_partition_key: CookiePartitionKey? @json.rename("cookiePartitionKey"),
    /// True if partitioned cookies are enabled, but the partition key is not serializable to string.
    cookie_partition_key_opaque: bool? @json.rename("cookiePartitionKeyOpaque"),
    /// A list of cookies which should have been blocked by 3PCD but are exempted and stored from
    /// the response with the corresponding reason.
    exempted_cookies: ExemptedSetCookieWithReason[]? @json.rename("exemptedCookies"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.responseReceivedExtraInfo"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.responseReceivedExtraInfo"
        }
    }
}

/// Fired when 103 Early Hints headers is received in addition to the common response.
/// Not every responseReceived event will have an responseReceivedEarlyHints fired.
/// Only one responseReceivedEarlyHints may be fired for eached responseReceived event.
class EventResponseReceivedEarlyHints {
    /// Request identifier. Used to match this information to another responseReceived event.
    request_id: RequestId @json.rename("requestId"),
    /// Raw response headers as they were received over the wire.
    /// Duplicate headers in the response are represented as a single key with their values
    /// concatentated using `\n` as the separator.
    /// See also `headersText` that contains verbatim text for HTTP/1.*.
    headers: Headers,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.responseReceivedEarlyHints"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.responseReceivedEarlyHints"
        }
    }
}

/// Detailed success or error status of the operation.
/// 'AlreadyExists' also signifies a successful operation, as the result
/// of the operation already exists und thus, the operation was abort
/// preemptively (e.g. a cache hit).
type TrustTokenOperationDoneStatus = "Ok"
    | "InvalidArgument"
    | "MissingIssuerKeys"
    | "FailedPrecondition"
    | "ResourceExhausted"
    | "AlreadyExists"
    | "ResourceLimited"
    | "Unauthorized"
    | "BadResponse"
    | "InternalError"
    | "UnknownError"
    | "FulfilledLocally"
    | "SiteIssuerLimit";

/// Fired exactly once for each Trust Token operation. Depending on
/// the type of the operation and whether the operation succeeded or
/// failed, the event is fired before the corresponding request was sent
/// or after the response was received.
class EventTrustTokenOperationDone {
    /// Detailed success or error status of the operation.
    /// 'AlreadyExists' also signifies a successful operation, as the result
    /// of the operation already exists und thus, the operation was abort
    /// preemptively (e.g. a cache hit).
    status: TrustTokenOperationDoneStatus,
    type_: TrustTokenOperationType @json.rename("type"),
    request_id: RequestId @json.rename("requestId"),
    /// Top level origin. The context in which the operation was attempted.
    top_level_origin: string? @json.rename("topLevelOrigin"),
    /// Origin of the issuer in case of a "Issuance" or "Redemption" operation.
    issuer_origin: string? @json.rename("issuerOrigin"),
    /// The number of obtained Trust Tokens on a successful "Issuance" operation.
    issued_token_count: int? @json.rename("issuedTokenCount"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.trustTokenOperationDone"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.trustTokenOperationDone"
        }
    }
}

/// Fired once security policy has been updated.
class EventPolicyUpdated {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.policyUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.policyUpdated"
        }
    }
}

/// Is sent whenever a new report is added.
/// And after 'enableReportingApi' for all existing reports.
class EventReportingApiReportAdded {
    report: ReportingApiReport,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.reportingApiReportAdded"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.reportingApiReportAdded"
        }
    }
}

class EventReportingApiReportUpdated {
    report: ReportingApiReport,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.reportingApiReportUpdated"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.reportingApiReportUpdated"
        }
    }
}

class EventReportingApiEndpointsChangedForOrigin {
    /// Origin of the document(s) which configured the endpoints.
    origin: string,
    endpoints: ReportingApiEndpoint[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.reportingApiEndpointsChangedForOrigin"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.reportingApiEndpointsChangedForOrigin"
        }
    }
}

/// Triggered when the initial set of device bound sessions is added.
class EventDeviceBoundSessionsAdded {
    /// The device bound sessions.
    sessions: DeviceBoundSession[],

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.deviceBoundSessionsAdded"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.deviceBoundSessionsAdded"
        }
    }
}

/// Triggered when a device bound session event occurs.
class EventDeviceBoundSessionEventOccurred {
    /// A unique identifier for this session event.
    event_id: DeviceBoundSessionEventId @json.rename("eventId"),
    /// The site this session event is associated with.
    site: string,
    /// Whether this event was considered successful.
    succeeded: bool,
    /// The session ID this event is associated with. May not be populated for
    /// failed events.
    session_id: string? @json.rename("sessionId"),
    /// The below are the different session event type details. Exactly one is populated.
    creation_event_details: CreationEventDetails? @json.rename("creationEventDetails"),
    refresh_event_details: RefreshEventDetails? @json.rename("refreshEventDetails"),
    termination_event_details: TerminationEventDetails? @json.rename("terminationEventDetails"),
    challenge_event_details: ChallengeEventDetails? @json.rename("challengeEventDetails"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Network.deviceBoundSessionEventOccurred"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Network.deviceBoundSessionEventOccurred"
        }
    }
}
