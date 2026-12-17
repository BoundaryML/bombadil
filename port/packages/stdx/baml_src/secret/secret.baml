const REDACTED = "<redacted>";

/// Prints as `REDACTED` in `to_string` and JSON serialization. Use
/// `Secret.expose` to get the real value.
class Secret {
    value: string @trace.redact,

    /// Wraps `value` as a `Secret`.
    function new(value: string) -> Self throws never {
        Secret { value: value }
    }

    /// Wraps `value` as a `Secret` (matches Rust `Secret::from`).
    function from(value: string) -> Self throws never {
        Secret { value: value }
    }

    /// Returns the underlying secret value.
    function expose(self) -> string throws never {
        self.value
    }

    implements baml.ToString {
        function to_string(self) -> string {
            REDACTED
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.value == other.value
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.value.hash(state);
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            baml.json.from(REDACTED)
        }
    }
}

// ============================================================================
// Tests
// ============================================================================

testset "secret" {
    test "only_expose_gives_the_value" {
        let samples = ["", "s3cr3t", "Bearer tok_123", "line1\nline2", "🔑"];
        for (let value in samples) {
            let secret = Secret.from(value);
            assert.equal(secret.expose(), value);
            assert.equal(`${secret}`, REDACTED);
            assert.equal(secret.to_string(), REDACTED);
            assert.equal(baml.json.stringify(secret), `"${REDACTED}"`);
        }
        assert.equal(samples.length(), 5)
    }

    test "equality_and_hashing_compare_exposed_values" {
        let a = Secret.new("alpha");
        let b = Secret.from("alpha");
        let c = Secret.new("beta");
        assert.is_true(a == b);
        assert.is_true(a != c);

        let ha = root.hash.StableHasher.default();
        a.hash(ha);
        let hb = root.hash.StableHasher.default();
        b.hash(hb);
        assert.equal(ha.finish(), hb.finish())
    }
}
