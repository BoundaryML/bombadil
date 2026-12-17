// Browser launch and runtime configuration options.
// Port of `lib/bombadil-browser/src/browser_options.rs`.

/// Error raised when parsing an invalid `VirtualTimePolicy` string.
class VirtualTimePolicyError {
    value: string,

    implements baml.ToString {
        function to_string(self) -> string {
            `invalid virtual time policy: ${self.value}`
        }
    }
}

/// Viewport and scale factor emulation parameters.
class Emulation {
    width: int,
    height: int,
    device_scale_factor: float,
}

/// CDP virtual-time scheduling policy.
enum VirtualTimePolicy {
    Advance,
    Pause,
    PauseIfNetworkFetchesPending,
}

/// Parses a CLI virtual-time policy string into `VirtualTimePolicy`.
function parse_virtual_time_policy(s: string) -> VirtualTimePolicy throws VirtualTimePolicyError {
    match (s) {
        "Advance" => VirtualTimePolicy.Advance,
        "Pause" => VirtualTimePolicy.Pause,
        "PauseIfNetworkFetchesPending" => VirtualTimePolicy.PauseIfNetworkFetchesPending,
        _ => throw VirtualTimePolicyError { value: s },
    }
}

/// Converts a `VirtualTimePolicy` to its CDP emulation wire value.
function virtual_time_policy_to_cdp(
    policy: VirtualTimePolicy,
) -> cdp_protocol.browser_protocol.emulation.VirtualTimePolicy throws never {
    match (policy) {
        VirtualTimePolicy.Advance => "advance",
        VirtualTimePolicy.Pause => "pause",
        VirtualTimePolicy.PauseIfNetworkFetchesPending => "pauseIfNetworkFetchesPending",
    }
}

/// Configuration for a Bombadil browser session.
class BrowserOptions {
    emulation: Emulation,
    create_target: bool,
    instrumentation: root.instrumentation.InstrumentationConfig,
    allow_urls: root.match_pattern.MatchPattern[],
    downloads_directory: string,
    grant_permissions: string[],
    extra_headers: (string, root.header.HeaderValue)[],
    cookies: root.cookie.BrowserCookie[],
    virtual_time_policy: VirtualTimePolicy?,
}

// ============================================================================
// Tests
// ============================================================================

testset "browser_options" {
    test "virtual_time_policy_parse_and_cdp_conversion" {
        assert.equal(
            parse_virtual_time_policy("Advance"),
            VirtualTimePolicy.Advance,
        );
        assert.equal(parse_virtual_time_policy("Pause"), VirtualTimePolicy.Pause);
        assert.equal(
            parse_virtual_time_policy("PauseIfNetworkFetchesPending"),
            VirtualTimePolicy.PauseIfNetworkFetchesPending,
        );
        assert.equal(
            virtual_time_policy_to_cdp(VirtualTimePolicy.Advance),
            "advance",
        );
        assert.equal(virtual_time_policy_to_cdp(VirtualTimePolicy.Pause), "pause");
        assert.equal(
            virtual_time_policy_to_cdp(VirtualTimePolicy.PauseIfNetworkFetchesPending),
            "pauseIfNetworkFetchesPending",
        );

        let err = {
            parse_virtual_time_policy("Unknown");
            ""
        } catch (e) {
            let ve: VirtualTimePolicyError => ve.to_string(),
        };
        assert.equal(err, "invalid virtual time policy: Unknown")
    }
}
