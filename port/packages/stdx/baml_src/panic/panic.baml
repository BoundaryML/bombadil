/// The message of a caught panic, unless its payload isn't a string.
function message(payload: unknown) -> string? throws never {
    match (payload) {
        let p: baml.panics.UserPanic => p.message,
        let p: baml.panics.AssertionFailed => p.message,
        let p: baml.panics.Unreachable => p.message,
        let p: baml.panics.Todo => p.message,
        let s: string => s,
        _ => null,
    }
}

// ============================================================================
// Tests
// ============================================================================

class NonStringPanic {
    code: int,

    implements baml.panics.Panic {}
}

function trigger_panic(text: string) -> void {
    baml.sys.panic(text);
}

function trigger_non_string_panic(code: int) -> void {
    throw NonStringPanic { code: code };
}

testset "panic" {
    test "message_is_the_panic_text" {
        let samples = [
            "",
            "boom",
            "hello world",
            "line1\nline2",
            "emoji 🎉",
            "a\\nb",
        ];
        for (let text in samples) {
            let caught: unknown = null;
            trigger_panic(text) catch (e) {
                let p: baml.panics.Panic => {
                    caught = p;
                },
            };
            assert.equal(message(caught), text);
        }
        assert.equal(samples.length(), 6)
    }

    test "message_of_literal_panic" {
        let caught: unknown = null;
        trigger_panic("literal") catch (e) {
            let p: baml.panics.Panic => {
                caught = p;
            },
        };
        assert.equal(message(caught), "literal")
    }

    test "message_of_string_and_assertion_payloads" {
        assert.equal(message("direct string"), "direct string");
        assert.equal(
            message(baml.panics.AssertionFailed {
                message: "check failed",
            }),
            "check failed",
        )
    }

    test "no_message_for_other_payloads" {
        let caught: unknown = null;
        trigger_non_string_panic(1) catch (e) {
            let p: baml.panics.Panic => {
                caught = p;
            },
        };
        assert.equal(message(caught), null);
        assert.equal(message(1), null);
        assert.equal(message(null), null);
        assert.equal(message(baml.panics.DivisionByZero { dividend: 1 }), null)
    }
}
