// DOM key name lookup for browser keyboard events.
// Port of `lib/bombadil-browser/src/browser/keys.rs`.

/// Returns the DOM `key` value for a keyboard event, e.g. `"a"`, `"Enter"`, or
/// `"Backspace"`, or `null` for an unrecognized key code.
function key_name(code: int) -> string? throws never {
    bombadil_browser_keys.key_name(code)
}

// ============================================================================
// Tests
// ============================================================================

testset "browser_keys" {
    test "known_and_unknown_key_codes" {
        assert.equal(key_name(8), "Backspace");
        assert.equal(key_name(13), "Enter");
        assert.equal(key_name(32), " ");
        assert.equal(key_name(65), "a");
        assert.equal(key_name(112), "F1");
        assert.equal(key_name(222), "'");
        assert.equal(key_name(0), null);
        assert.equal(key_name(255), null)
    }
}
