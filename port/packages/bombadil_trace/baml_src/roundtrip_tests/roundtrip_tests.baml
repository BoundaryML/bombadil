// Property-based roundtrip and truncation tests for `TraceFileWriter` and `StateReader`.
// Port of `lib/bombadil-trace/src/roundtrip_tests.rs`.

class RoundtripMetadata {
    label: string,
    number: int,
}

class WrittenState {
    metadata: RoundtripMetadata,
    payload: uint8array?,
}

/// Generates a payload of `min..=max` bytes that doesn't repeat with a short
/// period, so a misplaced read can't accidentally match.
function patterned_payload_gen(min_len: int, max_len: int) -> hegel_test.Generator<uint8array>
    throws never
{
    hegel_test.from_fn((tc: hegel_test.TestCase) -> uint8array {
        let length = tc.draw_silent(hegel_test.integers(min_len, max_len));
        let seed = tc.draw_silent(hegel_test.integers(0, root.U32_MAX));
        let out = uint8array.zeroes(length) catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        let i = 0;
        while (i < length) {
            let mixed = ((i + seed) & 0xFFFFFFFF) * 0x9E3779B1;
            out[i] = (mixed >> 24) & 0xFF;
            i += 1;
        }
        out
    })
}

function written_state_gen() -> hegel_test.Generator<WrittenState>
    throws baml.errors.InvalidArgument
{
    let payload_gen = hegel_test.optional(hegel_test.one_of([
        hegel_test.bytes(0, 64),
        patterned_payload_gen(0, root.record.PAYLOAD_READ_CHUNK),
        patterned_payload_gen(root.record.PAYLOAD_READ_CHUNK + 1, 150 * 1024),
    ]));
    hegel_test.from_fn((tc: hegel_test.TestCase) -> WrittenState {
        let label = tc.draw_silent(hegel_test.text(min_len = 0, max_len = 32));
        let number = tc.draw_silent(hegel_test.integers(0, 1000000000));
        let payload = tc.draw_silent(payload_gen);
        WrittenState {
            metadata: RoundtripMetadata {
                label: label,
                number: number,
            },
            payload: payload,
        }
    })
}

function trace_states_gen() -> hegel_test.Generator<WrittenState[]>
    throws baml.errors.InvalidArgument
{
    let count_gen = hegel_test.one_of([
        hegel_test.integers(0, 65),
        hegel_test.sampled_from([0, 1, 31, 32, 33, 63, 64, 65]),
    ]);
    let item_gen = written_state_gen();
    hegel_test.from_fn((tc: hegel_test.TestCase) -> WrittenState[] {
        let count = tc.draw_silent(count_gen);
        tc.draw_silent(hegel_test.lists(item_gen, count, count))
    })
}

/// Writes `states` and optional `error` with `TraceFileWriter`, finishes it,
/// and verifies that subsequent writes fail with `"already finished"`.
function write_trace(
    directory: string,
    driver: root.envelope.TraceDriver,
    states: WrittenState[],
    error: int?,
) -> void throws root.TraceError {
    let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
    let writer = root.writer.TraceFileWriter.create<RoundtripMetadata>(path, driver, false);
    for (let state in states) {
        writer.write_state(state.metadata, state.payload);
    }
    if let err_val: int = error {
        writer.write_error(err_val);
    }
    writer.finish();
    let after_err = {
        writer.write_state(
            RoundtripMetadata {
                label: "",
                number: 0,
            },
            null,
        );
        ""
    } catch (e) {
        let err: root.TraceError => err.to_string(),
    };
    assert.contains(after_err, "already finished");
}

/// Returns the end byte offset (in the trace file) of the chunk containing each
/// state record, in state order.
function chunk_layout(file: uint8array) -> int[] throws zstd_codec.ZstdError {
    let position = root.ENVELOPE_LEN;
    let result: int[] = [];
    while (position < file.length() - root.RECORD_HEADER_LEN) {
        assert.equal(root.decode_u16_le(file, offset = position), root.tag.CHUNK);
        let length = root.decode_u32_le(file, offset = position + 4);
        let end = position + root.RECORD_HEADER_LEN + length;
        let body = file.slice(position + root.RECORD_HEADER_LEN, end);
        let decoded_length = root.decode_u32_le(body, offset = 0);
        let decoded =
            zstd_codec.decompress_with_limit(body.slice(4, body.length()), decoded_length);
        let offset = 0;
        while (offset < decoded.length()) {
            let rec_tag = root.decode_u16_le(decoded, offset = offset);
            let rec_len = root.decode_u32_le(decoded, offset = offset + 4);
            offset += root.RECORD_HEADER_LEN + rec_len;
            if (rec_tag == root.tag.STATE || rec_tag == root.tag.STATE_WITH_PAYLOAD) {
                result.push(end);
            } else if (rec_tag != root.tag.STATE_PAYLOAD) {
                baml.sys.panic(`unexpected chunk record tag ${rec_tag}`);
            }
        }
        position = end;
    }
    result
}

function check_states(
    read: root.reader.State<RoundtripMetadata>[],
    written: WrittenState[],
    without_payloads: bool,
) -> void throws never {
    let i = 0;
    while (i < read.length()) {
        let r = read[i];
        let w = written[i];
        assert.equal(r.index, i);
        assert.equal(r.metadata, w.metadata);
        if (without_payloads) {
            assert.equal(r.payload, null);
        } else {
            assert.equal(r.payload, w.payload);
        }
        let expected_len: int? = if let p: uint8array = w.payload {
            p.length()
        } else {
            null
        };
        assert.equal(r.payload_length, expected_len);
        assert.equal(r.payload_location != null, w.payload != null);
        i += 1;
    }
}

function record_boundaries(file: uint8array) -> int[] throws never {
    let boundaries: int[] = [root.ENVELOPE_LEN];
    let start = root.ENVELOPE_LEN;
    while (start < file.length()) {
        let length = root.decode_u32_le(file, offset = start + 4);
        let end = start + root.RECORD_HEADER_LEN + length;
        boundaries.push(start);
        boundaries.push(start + root.RECORD_HEADER_LEN);
        boundaries.push(end);
        start = end;
    }
    boundaries.push(file.length());
    boundaries
}

testset "roundtrip_tests" {
    // A finished trace reads back as the states written, with or without
    // their payloads, and each payload reads back at its location.
    test "reads_back_what_was_written" {
        let states_gen = trace_states_gen();
        let drivers: root.envelope.TraceDriver[] = [
            root.envelope.TraceDriverTerminal {},
            root.envelope.TraceDriverBrowser {},
        ];
        let driver_gen = hegel_test.sampled_from(drivers);
        let err_gen = hegel_test.optional(hegel_test.integers(0, 1000000));

        hegel_test.hegel(
            (tc) -> {
                let states = tc.draw_silent(states_gen);
                let driver = tc.draw_silent(driver_gen);
                let error = tc.draw_silent(err_gen);
                let directory = baml.fs.make_temp_dir("bombadil-rt-");
                defer {
                    baml.fs.remove_dir_all(directory) catch (e) {
                        baml.errors.Io => null,
                    };
                }
                write_trace(directory, driver, states, error);
                let path = baml.path.join([directory, root.TRACE_FILE_NAME]);

                let file = baml.fs.open(path, "r");
                defer {
                    file.close() catch (e) {
                        baml.errors.Io => null,
                    };
                }
                for (let without_payloads in [false, true]) {
                    let reader = root.reader.open_trace<RoundtripMetadata>(path);
                    defer {
                        reader.close();
                    }
                    if (without_payloads) {
                        reader.without_payloads();
                    }
                    assert.equal(reader.driver, driver);
                    let read = reader.collect_states();
                    assert.is_true(reader.finished());
                    assert.equal(reader.error<int>(), error);
                    assert.equal(read.length(), states.length());
                    check_states(read, states, without_payloads);
                    let idx = 0;
                    while (idx < read.length()) {
                        if let expected_payload: uint8array = states[idx].payload {
                            let loc = read[idx].payload_location
                                ?? baml.sys.panic("expected payload_location");
                            assert.equal(root.reader.read_payload_at(path, loc), expected_payload);
                            assert
                                .equal(root.reader.read_payload_from(file, loc), expected_payload);
                        }
                        idx += 1;
                    }
                }
            },
            cases = 20,
        );
        assert.is_true(true)
    }

    // A trace cut anywhere after its envelope reads without an error as the
    // states complete before the cut, and is finished only if uncut.
    test "reads_the_complete_states_of_a_cut_trace" {
        let states_gen = trace_states_gen();
        let mode_gen = hegel_test.integers(0, 2);

        hegel_test.hegel(
            (tc) -> {
                let states = tc.draw_silent(states_gen);
                let directory = baml.fs.make_temp_dir("bombadil-cut-");
                defer {
                    baml.fs.remove_dir_all(directory) catch (e) {
                        baml.errors.Io => null,
                    };
                }
                write_trace(
                    directory,
                    root.envelope.TraceDriverTerminal {},
                    states,
                    null,
                );
                let path = baml.path.join([directory, root.TRACE_FILE_NAME]);
                let file = root.read_file_bytes(path);
                let state_ends = chunk_layout(file);
                let boundaries = record_boundaries(file);
                let boundary_gen = hegel_test.sampled_from(boundaries);

                let cut = match (tc.draw_silent(mode_gen)) {
                    0 => tc.draw_silent(hegel_test.integers(root.ENVELOPE_LEN, file.length())),
                    1 => tc.draw_silent(boundary_gen),
                    _ => {
                        let b = tc.draw_silent(boundary_gen);
                        let lo = if (b - root.RECORD_HEADER_LEN > root.ENVELOPE_LEN) {
                            b - root.RECORD_HEADER_LEN
                        } else {
                            root.ENVELOPE_LEN
                        };
                        let hi = if (b + root.RECORD_HEADER_LEN < file.length()) {
                            b + root.RECORD_HEADER_LEN
                        } else {
                            file.length()
                        };
                        tc.draw_silent(hegel_test.integers(lo, hi))
                    },
                };

                let complete = 0;
                while (complete < state_ends.length() && state_ends[complete] <= cut) {
                    complete += 1;
                }

                let truncated = file.slice(0, cut);
                for (let without_payloads in [false, true]) {
                    let reader = root.reader.StateReader.new<RoundtripMetadata>(
                        root.BytesReader.new(truncated),
                    );
                    if (without_payloads) {
                        reader.without_payloads();
                    }
                    let read = reader.collect_states();
                    assert.equal(reader.finished(), cut == file.length());
                    assert.equal(read.length(), complete);
                    check_states(read, states, without_payloads);
                }
            },
            cases = 20,
        );
        assert.is_true(true)
    }
}
