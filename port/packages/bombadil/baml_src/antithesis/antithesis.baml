// Antithesis guest environment detection.
// Port of `lib/bombadil/src/antithesis.rs`.

/// Returns `true` when running inside the Antithesis guest environment
/// (detected once via the `ANTITHESIS_OUTPUT_DIR` environment variable).
function is_in_guest() -> bool throws never {
    antithesis_fuzzer.is_in_guest()
}

testset "antithesis" {
    test "is_in_guest_matches_environment" {
        let expected = baml.env.get("ANTITHESIS_OUTPUT_DIR") != null;
        assert.equal(is_in_guest(), expected)
    }
}
