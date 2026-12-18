// Unit and property tests for `protocol.baml`.
// Port of `lib/bombadil-rpc/src/protocol.rs` `mod tests`.

function _draw_blob(tc: hegel_test.TestCase) -> Blob
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let name = tc.draw(hegel_test.text(min_len = 0, max_len = 16));
    let media_type = tc.draw(hegel_test.text(min_len = 0, max_len = 32));
    let hi = tc.draw(hegel_test.integers(0, 2_147_483_647));
    let lo = tc.draw(hegel_test.integers(0, 2_147_483_647));
    let bytes = ((hi + 0n) << 31) + (lo + 0n);
    Blob.new(name, media_type, bytes)
}

function _draw_driver_message(tc: hegel_test.TestCase) -> DriverMessage
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    match (tc.draw(hegel_test.integers(0, 2))) {
        0 => {
            let protocol = tc.draw(hegel_test.integers(0, 1_000_000));
            let name = tc.draw(hegel_test.text(min_len = 0, max_len = 32));
            let has_timeout = tc.draw(hegel_test.booleans());
            let timeout: bigint? = if (has_timeout) {
                tc.draw(hegel_test.integers(0, 10_000_000)) + 0n
            } else {
                null
            };
            DriverMessage.initialized(protocol, name, stall_timeout_ms = timeout)
        },
        1 => {
            let count = tc.draw(hegel_test.integers(-1_000_000, 1_000_000));
            let label = tc.draw(hegel_test.text(min_len = 0, max_len = 16));
            let blob_count = tc.draw(hegel_test.integers(0, 3));
            let blobs: Blob[] = [];
            let i = 0;
            while (i < blob_count) {
                blobs.push(_draw_blob(tc));
                i += 1;
            }
            let settled = tc.draw(hegel_test.booleans());
            let not_applied: string? = if (tc.draw(hegel_test.booleans())) {
                tc.draw(hegel_test.text(min_len = 0, max_len = 32))
            } else {
                null
            };
            let timestamp_us: bigint? = if (tc.draw(hegel_test.booleans())) {
                tc.draw(hegel_test.integers(0, 2_000_000_000)) + 0n
            } else {
                null
            };
            DriverMessage.state(
                { "count": count, "label": label },
                blobs = blobs,
                settled = settled,
                not_applied = not_applied,
                timestamp_us = timestamp_us,
            )
        },
        _ => DriverMessage.error(tc.draw(hegel_test.text(min_len = 0, max_len = 64))),
    }
}

testset "protocol" {
    test "driver_message_round_trips" {
        hegel_test.hegel(
            (tc) -> {
                let message = _draw_driver_message(tc);
                let line = baml.json.stringify(message);
                assert.is_true(!line.includes("\n"));
                let parsed = baml.json.decode<DriverMessage>(line);
                assert.equal(baml.json.stringify(parsed), line);
                assert.equal(parsed, message);
            },
            cases = 80,
        );
        assert.is_true(true)
    }

    test "bombadil_message_round_trips" {
        hegel_test.hegel(
            (tc) -> {
                let message = if (tc.draw(hegel_test.booleans())) {
                    BombadilMessage.apply_action({
                        "tag": tc.draw(hegel_test.text(min_len = 0, max_len = 16)),
                        "n": tc.draw(hegel_test.integers(-1_000_000, 1_000_000)),
                    })
                } else {
                    BombadilMessage.terminate()
                };
                let line = baml.json.stringify(message);
                assert.is_true(!line.includes("\n"));
                assert.equal(baml.json.decode<BombadilMessage>(line), message);
            },
            cases = 80,
        );
        assert.is_true(true)
    }

    test "state_rejects_positional_blobs" {
        let invalid = `{"type":"state","state":{},"blobs":[["screen","image/png",3]]}`;
        let failed = {
            baml.json.decode<DriverMessage>(invalid);
            false
        } catch (e) {
            baml.json.ParseError | baml.json.DecodeError => true,
        };
        assert.is_true(failed)
    }

    test "state_null_and_apply_action_null_are_valid" {
        let state_msg = baml.json.decode<DriverMessage>(`{"type":"state","state":null}`);
        assert.equal(state_msg, DriverMessage.state(null));

        let action_msg = baml.json.decode<BombadilMessage>(`{"type":"apply_action","action":null}`);
        assert.equal(action_msg, BombadilMessage.apply_action(null));

        // Missing `state` field must be rejected.
        let missing_state = {
            baml.json.decode<DriverMessage>(`{"type":"state"}`);
            false
        } catch (e) {
            baml.json.ParseError | baml.json.DecodeError => true,
        };
        assert.is_true(missing_state);

        // u64::MAX bytes decodes cleanly; negative bytes is rejected.
        let max_blob = baml.json.decode<DriverMessage>(
            `{"type":"state","state":0,"blobs":[{"name":"s","media_type":"image/png","bytes":18446744073709551615}]}`,
        );
        match (max_blob.kind) {
            let st: DriverMessageState => {
                assert.equal(st.blobs[0].bytes, 18_446_744_073_709_551_615n);
            },
            _ => baml.sys.panic("expected state message"),
        }

        let neg_blob = {
            baml.json.decode<DriverMessage>(
                `{"type":"state","state":0,"blobs":[{"name":"s","media_type":"image/png","bytes":-1}]}`,
            );
            false
        } catch (e) {
            baml.json.ParseError | baml.json.DecodeError => true,
        };
        assert.is_true(neg_blob)
    }
}
