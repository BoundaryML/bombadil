function pseudo_random_bytes(size: int) -> uint8array {
    let buf = uint8array.zeroes(size);
    let state = 2654435761;
    let i = 0;
    while (i < size) {
        state = ((state * 1103515245) + 12345) & 2147483647;
        buf[i] = (state >> 16) & 255;
        i += 1;
    }
    buf
}

function all_byte_values() -> uint8array {
    let buf = uint8array.zeroes(256);
    let i = 0;
    while (i < 256) {
        buf[i] = i;
        i += 1;
    }
    buf
}

function expect_zstd_error<T>(action: () -> T throws ZstdError) -> string {
    let _ = action() catch (e) {
        ZstdError => {
            return e.to_string();
        },
    };
    assert.is_true(false);
    ""
}

test "compress and decompress empty payload" {
    let empty = uint8array.zeroes(0);
    let compressed = compress(empty, DEFAULT_LEVEL);
    assert.is_true(compressed.length() > 0);
    assert.equal(decompress(compressed), empty);
    assert.equal(decompress_with_limit(compressed, 0), empty)
}

test "compress and decompress small payloads across levels" {
    let text = "hello bombadil trace zstd codec!".to_utf8();
    let binary = all_byte_values();
    for (let level in [-1, 1, DEFAULT_LEVEL, 10]) {
        assert.equal(decompress(compress(text, level)), text);
        assert.equal(decompress(compress(binary, level)), binary);
    }
}

test "compress and decompress large compressible payloads" {
    let repeated = "bombadil-trace-chunk-record-payload-0123456789abcdef\n"
        .repeat(4096)
        .to_utf8();
    let compressed = compress(repeated, DEFAULT_LEVEL);
    assert.is_true(compressed.length() < repeated.length() / 10);
    assert.equal(decompress(compressed), repeated);

    // Exact multiple of the 64 KiB decode scratch buffer.
    let zeroes_128k = uint8array.zeroes(131072);
    let compressed_zeroes = compress(zeroes_128k, DEFAULT_LEVEL);
    assert.is_true(compressed_zeroes.length() < 128);
    assert.equal(decompress(compressed_zeroes), zeroes_128k)
}

test "compress and decompress incompressible pseudo-random payload" {
    let random = pseudo_random_bytes(65536);
    let compressed = compress(random, DEFAULT_LEVEL);
    assert.is_true(compressed.length() <= compress_bound(random.length()));
    assert.equal(decompress(compressed), random)
}

test "decompress multi-frame concatenated stream" {
    let part1 = "first-frame-content-".repeat(20).to_utf8();
    let part2 = uint8array.zeroes(0);
    let part3 = "third-frame-payload-".repeat(50).to_utf8();

    let combined_frames = compress(part1, DEFAULT_LEVEL)
        .concat(compress(part2, DEFAULT_LEVEL))
        .concat(compress(part3, DEFAULT_LEVEL));
    let expected = part1.concat(part2).concat(part3);

    assert.equal(decompress(combined_frames), expected);
    assert.equal(
        decompress_with_limit(combined_frames, expected.length()),
        expected,
    )
}

test "decompress rejects empty, corrupt, truncated, and trailing garbage inputs" {
    let valid = compress(
        "payload for corruption tests".repeat(10).to_utf8(),
        DEFAULT_LEVEL,
    );

    // Empty input is not a valid frame.
    let empty = uint8array.zeroes(0);
    let err_empty = expect_zstd_error(() -> { decompress(empty) });
    assert.is_true(err_empty.length() > 0);

    // Non-zstd bytes.
    let err_garbage = expect_zstd_error(() -> { decompress("not zstd".to_utf8()) });
    assert.is_true(err_garbage.length() > 0);

    // Bit-flipped compressed frame.
    let corrupted = valid.slice(0, valid.length());
    corrupted[valid.length() - 1] = (corrupted[valid.length() - 1] ^ 1) & 255;
    let err_corrupt = expect_zstd_error(() -> { decompress(corrupted) });
    assert.is_true(err_corrupt.length() > 0);

    // Truncated frame.
    let truncated = valid.slice(0, valid.length() - 2);
    let err_trunc = expect_zstd_error(() -> { decompress(truncated) });
    assert.is_true(err_trunc.length() > 0);

    // Valid frame followed by trailing garbage.
    let trailing = valid.concat("junk".to_utf8());
    let err_trailing = expect_zstd_error(() -> { decompress(trailing) });
    assert.is_true(err_trailing.length() > 0)
}

test "decompress_with_limit enforces decoded size bounds" {
    let data = "0123456789abcdef".repeat(128).to_utf8();
    let compressed = compress(data, DEFAULT_LEVEL);

    assert.equal(decompress_with_limit(compressed, data.length()), data);

    let err_small = expect_zstd_error(() -> {
        decompress_with_limit(compressed, data.length() - 1)
    });
    assert.is_true(err_small.includes("limit"));

    let err_neg = expect_zstd_error(() -> { decompress_with_limit(compressed, -1) });
    assert.is_true(err_neg.length() > 0);

    // Guard against expansion bombs.
    let bomb = compress(uint8array.zeroes(262144), DEFAULT_LEVEL);
    let err_bomb = expect_zstd_error(() -> { decompress_with_limit(bomb, 1024) });
    assert.is_true(err_bomb.includes("limit"))
}

test "compress_bound validates input size and bounds output" {
    assert.is_true(compress_bound(0) > 0);
    assert.is_true(compress_bound(1048576) >= 1048576);
    let err = expect_zstd_error(() -> { compress_bound(-1) });
    assert.is_true(err.length() > 0)
}

test "reusable Compressor compresses multiple frames independently" {
    let compressor = Compressor.new(DEFAULT_LEVEL);
    let inputs = [
        uint8array.zeroes(0),
        "small-state-record".to_utf8(),
        all_byte_values(),
        "repeated-chunk-data-".repeat(1000).to_utf8(),
    ];
    for (let input in inputs) {
        let frame = compressor.compress(input);
        assert.equal(decompress(frame), input);
    }
}

test "streaming Encoder writes incrementally with and without flush" {
    let chunk1 = "header-part-".repeat(50).to_utf8();
    let chunk2 = "middle-part-".repeat(50).to_utf8();
    let chunk3 = "footer-part-".repeat(50).to_utf8();
    let expected = chunk1.concat(chunk2).concat(chunk3);

    // Without intermediate flushes.
    let enc_a = Encoder.new(DEFAULT_LEVEL);
    enc_a.write(chunk1);
    enc_a.write(chunk2);
    enc_a.write(chunk3);
    let frame_a = enc_a.finish();
    assert.equal(decompress(frame_a), expected);

    // With intermediate flushes.
    let enc_b = Encoder.new(DEFAULT_LEVEL);
    enc_b.write(chunk1);
    let out1 = enc_b.flush();
    enc_b.write(chunk2);
    let out2 = enc_b.flush();
    enc_b.write(chunk3);
    let out3 = enc_b.finish();
    let frame_b = out1.concat(out2).concat(out3);
    assert.equal(decompress(frame_b), expected);

    // Post-finish calls fail.
    let err_write = expect_zstd_error(() -> { enc_a.write(chunk1) });
    assert.is_true(err_write.length() > 0);
    let err_flush = expect_zstd_error(() -> { enc_a.flush() });
    assert.is_true(err_flush.length() > 0);
    let err_finish = expect_zstd_error(() -> { enc_a.finish() });
    assert.is_true(err_finish.length() > 0)
}

test "streaming Decoder decodes chunked single-frame and multi-frame streams" {
    let payload1 = "alpha-stream-payload-".repeat(400).to_utf8();
    let payload2 = "beta-stream-payload-".repeat(400).to_utf8();
    let stream = compress(payload1, DEFAULT_LEVEL).concat(compress(payload2, DEFAULT_LEVEL));
    let expected = payload1.concat(payload2);

    // Feed 7 bytes at a time across the frame boundary.
    let dec = Decoder.new();
    let decoded = uint8array.zeroes(0);
    let pos = 0;
    while (pos < stream.length()) {
        let next = if (pos + 7 < stream.length()) {
            pos + 7
        } else {
            stream.length()
        };
        let piece = dec.write(stream.slice(pos, next));
        decoded = decoded.concat(piece);
        pos = next;
    }
    decoded = decoded.concat(dec.finish());
    assert.equal(decoded, expected);

    // Feed 1 byte at a time for a single frame.
    let small = "byte-by-byte-streaming-test".to_utf8();
    let small_frame = compress(small, DEFAULT_LEVEL);
    let dec_single = Decoder.new();
    let out_single = uint8array.zeroes(0);
    let idx = 0;
    while (idx < small_frame.length()) {
        out_single = out_single.concat(dec_single.write(small_frame.slice(idx, idx + 1)));
        idx += 1;
    }
    out_single = out_single.concat(dec_single.finish());
    assert.equal(out_single, small)
}

test "streaming Decoder rejects empty, truncated, corrupt, and post-finish calls" {
    // Empty stream.
    let dec_empty = Decoder.new();
    let err_empty = expect_zstd_error(() -> { dec_empty.finish() });
    assert.is_true(err_empty.length() > 0);

    // Truncated stream.
    let valid = compress(
        "truncated-streaming-frame".repeat(20).to_utf8(),
        DEFAULT_LEVEL,
    );
    let dec_trunc = Decoder.new();
    let _ = dec_trunc.write(valid.slice(0, valid.length() - 3));
    let err_trunc = expect_zstd_error(() -> { dec_trunc.finish() });
    assert.is_true(err_trunc.length() > 0);

    // Corrupt bytes.
    let dec_corrupt = Decoder.new();
    let err_corrupt = expect_zstd_error(() -> { dec_corrupt.write("not valid zstd".to_utf8()) });
    assert.is_true(err_corrupt.length() > 0);

    // Post-finish calls fail.
    let dec_done = Decoder.new();
    let _ = dec_done.write(valid);
    let _ = dec_done.finish();
    let err_write = expect_zstd_error(() -> { dec_done.write(valid) });
    assert.is_true(err_write.length() > 0);
    let err_finish = expect_zstd_error(() -> { dec_done.finish() });
    assert.is_true(err_finish.length() > 0)
}

test "rejects out-of-range levels and truncated second frame; streaming frames obey limits" {
    let sample = "sample-payload".to_utf8();
    let err_level_fn = expect_zstd_error(() -> { compress(sample, 3000000000) });
    assert.is_true(err_level_fn.length() > 0);
    let err_level_comp = expect_zstd_error(() -> { Compressor.new(3000000000) });
    assert.is_true(err_level_comp.length() > 0);
    let err_level_enc = expect_zstd_error(() -> { Encoder.new(3000000000) });
    assert.is_true(err_level_enc.length() > 0);

    // Multi-frame stream where the second frame is truncated.
    let frame1 = compress("frame-one".to_utf8(), DEFAULT_LEVEL);
    let frame2 = compress("frame-two-data".repeat(10).to_utf8(), DEFAULT_LEVEL);
    let truncated_multi = frame1.concat(frame2.slice(0, 5));
    let err_multi = expect_zstd_error(() -> { decompress(truncated_multi) });
    assert.is_true(err_multi.length() > 0);

    // Streaming Encoder frame (no content size header) checked with decompress_with_limit and Decoder.
    let enc = Encoder.new(DEFAULT_LEVEL);
    let payload = "streaming-frame-without-size-header-".repeat(25).to_utf8();
    enc.write(payload);
    let streamed = enc.finish();
    assert.equal(decompress_with_limit(streamed, payload.length()), payload);
    let err_limit = expect_zstd_error(() -> {
        decompress_with_limit(streamed, payload.length() - 1)
    });
    assert.is_true(err_limit.includes("limit"));
    let dec = Decoder.new();
    let decoded = dec.write(streamed).concat(dec.finish());
    assert.equal(decoded, payload)
}
