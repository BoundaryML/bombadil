// Generated from Chrome DevTools Protocol domain `Security`. Do not edit.

/// An internal certificate ID value.
type CertificateId = int;

/// A description of mixed content (HTTP resources on HTTPS pages), as defined by
/// https://www.w3.org/TR/mixed-content/#categories
type MixedContentType = "blockable" | "optionally-blockable" | "none";

/// The security level of a page or resource.
type SecurityState = "unknown" | "neutral" | "insecure" | "secure" | "info" | "insecure-broken";

/// Details about the security state of the page certificate.
class CertificateSecurityState {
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
    /// Page certificate.
    certificate: string[],
    /// Certificate subject name.
    subject_name: string @json.rename("subjectName"),
    /// Name of the issuing CA.
    issuer: string,
    /// Certificate valid from date.
    valid_from: root.browser_protocol.network.TimeSinceEpoch @json.rename("validFrom"),
    /// Certificate valid to (expiration) date
    valid_to: root.browser_protocol.network.TimeSinceEpoch @json.rename("validTo"),
    /// The highest priority network error code, if the certificate has an error.
    certificate_network_error: string? @json.rename("certificateNetworkError"),
    /// True if the certificate uses a weak signature algorithm.
    certificate_has_weak_signature: bool @json.rename("certificateHasWeakSignature"),
    /// True if the certificate has a SHA1 signature in the chain.
    certificate_has_sha1_signature: bool @json.rename("certificateHasSha1Signature"),
    /// True if modern SSL
    modern_ssl: bool @json.rename("modernSSL"),
    /// True if the connection is using an obsolete SSL protocol.
    obsolete_ssl_protocol: bool @json.rename("obsoleteSslProtocol"),
    /// True if the connection is using an obsolete SSL key exchange.
    obsolete_ssl_key_exchange: bool @json.rename("obsoleteSslKeyExchange"),
    /// True if the connection is using an obsolete SSL cipher.
    obsolete_ssl_cipher: bool @json.rename("obsoleteSslCipher"),
    /// True if the connection is using an obsolete SSL signature.
    obsolete_ssl_signature: bool @json.rename("obsoleteSslSignature"),

    @@json.omit_nulls
}

type SafetyTipStatus = "badReputation" | "lookalike";

class SafetyTipInfo {
    /// Describes whether the page triggers any safety tips or reputation warnings. Default is unknown.
    safety_tip_status: SafetyTipStatus @json.rename("safetyTipStatus"),
    /// The URL the safety tip suggested ("Did you mean?"). Only filled in for lookalike matches.
    safe_url: string? @json.rename("safeUrl"),

    @@json.omit_nulls
}

/// Security state information about the page.
class VisibleSecurityState {
    /// The security level of the page.
    security_state: SecurityState @json.rename("securityState"),
    /// Security state details about the page certificate.
    certificate_security_state: CertificateSecurityState? @json.rename("certificateSecurityState"),
    /// The type of Safety Tip triggered on the page. Note that this field will be set even if the Safety Tip UI was not actually shown.
    safety_tip_info: SafetyTipInfo? @json.rename("safetyTipInfo"),
    /// Array of security state issues ids.
    security_state_issue_ids: string[] @json.rename("securityStateIssueIds"),

    @@json.omit_nulls
}

/// An explanation of an factor contributing to the security state.
class SecurityStateExplanation {
    /// Security state representing the severity of the factor being explained.
    security_state: SecurityState @json.rename("securityState"),
    /// Title describing the type of factor.
    title: string,
    /// Short phrase describing the type of factor.
    summary: string,
    /// Full text explanation of the factor.
    description: string,
    /// The type of mixed content described by the explanation.
    mixed_content_type: MixedContentType @json.rename("mixedContentType"),
    /// Page certificate.
    certificate: string[],
    /// Recommendations to fix any issues.
    recommendations: string[]?,

    @@json.omit_nulls
}

/// The action to take when a certificate error occurs. continue will continue processing the
/// request and cancel will cancel the request.
type CertificateErrorAction = "continue" | "cancel";

/// Disables tracking security state changes.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Security.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Security.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disables tracking security state changes.
class DisableReturns {}

/// Enables tracking security state changes.
class EnableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Security.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Security.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enables tracking security state changes.
class EnableReturns {}

/// Enable/disable whether all certificate errors should be ignored.
class SetIgnoreCertificateErrorsParams {
    /// If true, all certificate errors will be ignored.
    ignore: bool,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Security.setIgnoreCertificateErrors"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Security.setIgnoreCertificateErrors"
        }
    }

    implements cdp_types.Command {
        type Response = SetIgnoreCertificateErrorsReturns;
    }
}

/// Enable/disable whether all certificate errors should be ignored.
class SetIgnoreCertificateErrorsReturns {}

/// The security state of the page changed.
class EventVisibleSecurityStateChanged {
    /// Security state information about the page.
    visible_security_state: VisibleSecurityState @json.rename("visibleSecurityState"),

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Security.visibleSecurityStateChanged"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Security.visibleSecurityStateChanged"
        }
    }
}
