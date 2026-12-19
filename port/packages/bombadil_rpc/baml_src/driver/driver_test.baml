// Unit and property tests for `driver.baml`.
// Port of `lib/bombadil-rpc/src/driver.rs` `mod tests`.

function _read_next_frame(frame: Frame, reader: BufferedByteReader) -> Received
    throws bombadil.driver.DriverError
{
    while (true) {
        if let rec: Received = frame.read(reader) {
            return rec;
        }
    }
}

testset "driver" {
    test "clean_exit_before_terminate_is_an_error" {
        let bundle = bombadil.specification.bundler
            .bundle_source(`import "@antithesishq/bombadil/external";`);
        let driver = ExternalDriver {
            interrupted: bombadil.driver.AtomicBool.new(false),
            deadline: null,
            specification_bundle: bundle,
            program: "sh",
            arguments: ["-c", `
                echo '{"type":"initialized","protocol":0,"name":"quit"}'
                echo '{"type":"state","state":true}'
                exit 0
            `],
        };
        let session = driver.new_session(bombadil.driver.RunId.default());
        let event = session.next_event(baml.time.Duration.from_seconds(2n));
        assert.is_true(
            event is bombadil.driver.DriverEventStateChanged<ExternalState>,
        );
        // Wait for the child to exit while keeping stdin open, mirroring Rust's
        // `Child::wait` with retained stdin pipe.
        let exit = session._child.wait(timeout = baml.time.Duration.from_seconds(5n));
        assert.is_true(exit.ok());
        let err_msg = {
            session.terminate();
            ""
        } catch (e) {
            let de: bombadil.driver.DriverError => de.to_string(),
        };
        assert.contains(err_msg, "exited before terminate")
    }

    test "fragmented_frames_preserve_payload_and_next_message" {
        hegel_test.hegel(
            (tc) -> {
                let extra_ints = tc.draw(hegel_test.lists(hegel_test.integers(0, 255), 0, 64));
                let extra = uint8array.from_array(extra_ints);
                let blob = _PNG_SIGNATURE.concat(extra);
                let header = `{"type":"state","state":"🎲","blobs":[{"name":"screen","media_type":"image/png","bytes":${blob.length()}}]}\n`
                    .to_utf8();
                let stream = header.concat(blob);
                let cut = tc.draw(hegel_test.integers(1, stream.length() - 1));
                let truncated_reader = BufferedByteReader.with_capacity(
                    cut,
                    bombadil_trace.BytesReader.new(stream.slice(0, cut)),
                );
                let trunc_frame = Frame.default();
                let saw_eof_err = false;
                while (!saw_eof_err) {
                    let res: Received? = trunc_frame.read(truncated_reader) catch (e) {
                        bombadil.driver.DriverError => {
                            saw_eof_err = true;
                            null
                        },
                    };
                    assert.equal(res, null);
                }
                assert.is_true(saw_eof_err);

                let full_stream = stream.concat(`{"type":"error","message":"end"}\n`.to_utf8());
                let capacity = tc.draw(hegel_test.integers(1, full_stream.length()));
                let reader = BufferedByteReader.with_capacity(
                    capacity,
                    bombadil_trace.BytesReader.new(full_stream),
                );
                let frame = Frame.default();
                let first = _read_next_frame(frame, reader);
                match (first.message.kind) {
                    let st: root.protocol.DriverMessageState => {
                        assert.equal(st.state, "🎲");
                    },
                    _ => baml.sys.panic("expected state message"),
                }
                assert.equal(first.screenshot_png, blob);
                let second = _read_next_frame(frame, reader);
                assert.equal(second.message, root.protocol.DriverMessage.error("end"));
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "frame_replaces_lone_surrogates_and_validates_stall_timeout_and_timestamps" {
        // Lone surrogate in driver JSON is replaced with U+FFFD before decoding.
        let raw = `{"type":"state","state":"bad\\ud83dtext"}\n`.to_utf8();
        let reader =
            BufferedByteReader.with_capacity(raw.length(), bombadil_trace.BytesReader.new(raw));
        let frame = Frame.default();
        let rec = _read_next_frame(frame, reader);
        match (rec.message.kind) {
            let st: root.protocol.DriverMessageState => {
                assert.equal(st.state, "bad\u{fffd}text");
            },
            _ => baml.sys.panic("expected state message"),
        }

        // Driver reporting custom stall_timeout_ms, backwards timestamps, and not_applied on first state.
        let bundle = bombadil.specification.bundler
            .bundle_source(`import "@antithesishq/bombadil/external";`);
        let driver = ExternalDriver {
            interrupted: bombadil.driver.AtomicBool.new(false),
            deadline: null,
            specification_bundle: bundle,
            program: "sh",
            arguments: ["-c", `
                echo '{"type":"initialized","protocol":0,"name":"ts","stall_timeout_ms":1234}'
                echo '{"type":"state","state":1,"timestamp_us":2000}'
                read -r _
                echo '{"type":"state","state":2,"timestamp_us":1000}'
                read -r _
                exit 0
            `],
        };
        let session = driver.new_session(bombadil.driver.RunId.default());
        defer {
            session.terminate() catch (e) {
                bombadil.driver.DriverError => null,
            };
        }
        assert.equal(session.stall_timeout().to_milliseconds(), 1234n);
        let ev1 = session.next_event(baml.time.Duration.from_seconds(2n));
        let st1 = match (ev1) {
            let sc: bombadil.driver.DriverEventStateChanged<ExternalState> => sc.state,
            _ => baml.sys.panic("expected first state"),
        };
        session.apply(root.action.ExternalAction.new(null), st1);
        let ev2 = session.next_event(baml.time.Duration.from_seconds(2n));
        match (ev2) {
            let err: bombadil.driver.DriverEventError => {
                assert.contains(err.error.to_string(), "timestamped before the previous one");
            },
            _ => baml.sys.panic("expected timestamp ordering error"),
        }

        // `not_applied` on the first state must be rejected.
        let bad_first = ExternalDriver {
            interrupted: bombadil.driver.AtomicBool.new(false),
            deadline: null,
            specification_bundle: bundle,
            program: "sh",
            arguments: ["-c", `
                echo '{"type":"initialized","protocol":0,"name":"na"}'
                echo '{"type":"state","state":1,"not_applied":"nope"}'
                read -r _
                exit 0
            `],
        };
        let s2 = bad_first.new_session(bombadil.driver.RunId.default());
        defer {
            s2.terminate() catch (e) {
                bombadil.driver.DriverError => null,
            };
        }
        let ev_na = s2.next_event(baml.time.Duration.from_seconds(2n));
        match (ev_na) {
            let err: bombadil.driver.DriverEventError => {
                assert.contains(err.error.to_string(), "first state");
            },
            _ => baml.sys.panic("expected first-state not_applied error"),
        }
    }
}
