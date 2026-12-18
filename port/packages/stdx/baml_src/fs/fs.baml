/// Thrown by `read_to_string_bounded` when a file exceeds `bytes_max` bytes.
class FileTooLarge {
    path: string,
    bytes_max: int,

    implements baml.ToString {
        function to_string(self) -> string {
            `the file is larger than ${self.bytes_max} bytes`
        }
    }
}

const READ_CHUNK_SIZE = 65536;

/// Reads a file as UTF-8, or throws `FileTooLarge` if it is over `bytes_max`.
/// The length is checked before reading, so a file that is too large is never
/// allocated for.
function read_to_string_bounded(path: string, bytes_max: int) -> string
    throws FileTooLarge | baml.errors.Io | baml.errors.ParseError | baml.errors.InvalidArgument
{
    if (bytes_max < 0) {
        throw baml.errors.InvalidArgument {
            message: `bytes_max must be non-negative, got ${bytes_max}`,
        };
    }

    let length = baml.fs.size(path);
    if (length > bytes_max) {
        throw FileTooLarge {
            path: path,
            bytes_max: bytes_max,
        };
    }

    let file = baml.fs.open(path, "r");
    defer {
        file.close() catch (e) {
            baml.errors.Io => null,
        };
    }

    // The file can grow after its length is read, and a pipe reports none.
    let chunks: uint8array[] = [];
    let total = 0;
    while (true) {
        let remaining = bytes_max - total;
        let limit = if (remaining >= READ_CHUNK_SIZE) {
            READ_CHUNK_SIZE
        } else {
            remaining + 1
        };
        let chunk = file.read(limit);
        if (chunk == null || chunk.length() == 0) {
            break;
        }
        total += chunk.length();
        if (total > bytes_max) {
            throw FileTooLarge {
                path: path,
                bytes_max: bytes_max,
            };
        }
        chunks.push(chunk);
    }

    let bytes = concat_chunks(chunks, total);
    string.from_utf8(bytes) catch (e) {
        baml.errors.InvalidArgument => throw baml.errors.ParseError { message: e.message },
    }
}

function concat_chunks(chunks: uint8array[], total: int) -> uint8array {
    if (chunks.length() == 0) {
        return uint8array.zeroes(0);
    }
    if (chunks.length() == 1) {
        return chunks[0];
    }
    let out = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(`invalid chunk total: ${e.message}`),
    };
    let offset = 0;
    for (let chunk in chunks) {
        let i = 0;
        let n = chunk.length();
        while (i < n) {
            out[offset + i] = chunk[i];
            i += 1;
        }
        offset += n;
    }
    out
}

/// Whether `a` and `b` name the same existing file, through any spelling or
/// link (including symlinks and hardlinks on Unix).
function same_file(a: string, b: string) -> bool throws never {
    let canon_a = baml.fs.canonicalize(a) catch (e) {
        baml.errors.Io => return false,
    };
    let canon_b = baml.fs.canonicalize(b) catch (e) {
        baml.errors.Io => return false,
    };
    if (canon_a == canon_b) {
        return true;
    }
    if (baml.sys.platform() != "windows") {
        // Canonical paths differ, so check whether they are hardlinks to the
        // same device/inode via POSIX `test a -ef b`.
        let res = baml.sys.run("test", args = [canon_a, "-ef", canon_b]) catch (e) {
            baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => return false,
        };
        return res.ok();
    }
    false
}

/// Whether `a` and `b` would be the same file, which need not exist: they
/// have the same name in the same existing directory.
function same_location(a: string, b: string) -> bool throws never {
    let name_a = path_file_name(a) ?? return false;
    let name_b = path_file_name(b) ?? return false;
    if (name_a != name_b) {
        return false;
    }
    let dir_a = canonical_parent(a) ?? return false;
    let dir_b = canonical_parent(b) ?? return false;
    dir_a == dir_b
}

function path_file_name(path: string) -> string? {
    let normalized = if (baml.sys.platform() == "windows") {
        path.replace_all("\\", "/")
    } else {
        path
    };
    let parts = normalized.split("/");
    let idx = parts.length() - 1;
    // Strip trailing empty segments (trailing `/`) and trailing `.` components,
    // matching Rust `Path::file_name`.
    while (idx >= 0 && (parts[idx] == "" || parts[idx] == ".")) {
        idx -= 1;
    }
    if (idx < 0 || parts[idx] == "..") {
        return null;
    }
    parts[idx]
}

function canonical_parent(path: string) -> string? {
    let parent = baml.path.parent(path) ?? return null;
    let dir = if (parent == "") { "." } else { parent };
    baml.fs.canonicalize(dir) catch (e) {
        baml.errors.Io => null,
    }
}

// ============================================================================
// Tests
// ============================================================================

function random_test_text(rng: baml.random.Xoshiro256PlusPlus, max_chars: int) -> string {
    let alphabet = ["a", "b", "0", "\n", " ", "é", "🎉", "中"];
    let len = int.random(0, max_chars + 1, rng = rng);
    let parts: string[] = [];
    let i = 0;
    while (i < len) {
        let idx = int.random(0, alphabet.length(), rng = rng);
        parts.push(alphabet[idx]);
        i += 1;
    }
    parts.join("")
}

testset "fs" {
    test "bounded_read_returns_the_text_unless_it_is_over_the_bound" {
        let dir = baml.fs.make_temp_dir("stdx-fs-bounded-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let file = baml.path.join([dir, "file"]);
        let rng = baml.random.Xoshiro256PlusPlus.new(seed = uint8array.from_array([
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            26,
            27,
            28,
            29,
            30,
            31,
            32,
        ]));

        let case_idx = 0;
        while (case_idx < 40) {
            let written = random_test_text(rng, 16);
            let bytes_max = int.random(0, 33, rng = rng);
            baml.fs.write(file, written);

            let outcome: string | FileTooLarge = read_to_string_bounded(file, bytes_max) catch (e) {
                let err: FileTooLarge => err,
            };
            match (outcome) {
                let read: string => {
                    assert.equal(read, written);
                    assert.is_true(written.byte_length() <= bytes_max);
                },
                let err: FileTooLarge => {
                    assert.equal(err.bytes_max, bytes_max);
                    assert.equal(
                        err.to_string(),
                        `the file is larger than ${bytes_max} bytes`,
                    );
                    assert.is_true(written.byte_length() > bytes_max);
                },
            }
            case_idx += 1;
        }
        assert.equal(case_idx, 40)
    }

    test "bounded_read_rejects_negative_bound_and_missing_file" {
        let dir = baml.fs.make_temp_dir("stdx-fs-err-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let missing = baml.path.join([dir, "missing.txt"]);
        let missing_io = read_to_string_bounded(missing, 10) catch (e) {
            baml.errors.Io => "io",
        };
        assert.equal(missing_io, "io");

        let invalid = read_to_string_bounded(missing, -1) catch (e) {
            baml.errors.InvalidArgument => "invalid",
        };
        assert.equal(invalid, "invalid")
    }

    test "bounded_read_rejects_invalid_utf8_with_parse_error" {
        let dir = baml.fs.make_temp_dir("stdx-fs-utf8-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let file = baml.path.join([dir, "bad.bin"]);
        baml.fs.write_bytes(file, uint8array.from_array([0xFF, 0xFE]));

        let res = read_to_string_bounded(file, 16) catch (e) {
            baml.errors.ParseError => "parse_error",
        };
        assert.equal(res, "parse_error")
    }

    test "bounded_read_handles_multi_chunk_files" {
        let dir = baml.fs.make_temp_dir("stdx-fs-chunk-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let file = baml.path.join([dir, "large.txt"]);
        let text = "abcdefgh".repeat(10000); // 80_000 bytes (> 65_536 chunk size)
        baml.fs.write(file, text);

        assert.equal(read_to_string_bounded(file, 80000), text);
        let too_big = read_to_string_bounded(file, 79999) catch (e) {
            let err: FileTooLarge => err.bytes_max,
        };
        assert.equal(too_big, 79999)
    }

    test "same_location_sees_through_spellings_of_the_directory" {
        let dir = baml.fs.make_temp_dir("stdx-fs-loc-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let file = baml.path.join([dir, "trace.bin"]);
        assert.is_true(same_location(file, file));
        assert.is_true(same_location(file, baml.path.join([dir, "./trace.bin"])));
        assert.is_true(!same_location(file, baml.path.join([dir, "other.bin"])));
        assert.is_true(
            !same_location(file, baml.path.join([dir, "missing/trace.bin"])),
        );
        assert.is_true(same_location("trace.bin", "./trace.bin"));
        assert.is_true(!same_location("/", "/"));
        assert.is_true(!same_location("", ""));
        assert.is_true(!same_location(".", "./."))
    }

    test "links_are_the_same_file_and_siblings_are_not" {
        let dir = baml.fs.make_temp_dir("stdx-fs-same-");
        defer {
            baml.fs.remove_dir_all(dir) catch (e) {
                baml.errors.Io => null,
            };
        }
        let file = baml.path.join([dir, "run-k2.bin"]);
        baml.fs.write(file, "");
        assert.is_true(same_file(file, file));
        assert.is_true(!same_file(file, baml.path.join([dir, "shrunk.bin"])));

        let sibling = baml.path.join([dir, "sibling.bin"]);
        baml.fs.write(sibling, "");
        assert.is_true(!same_file(file, sibling));

        if (baml.sys.platform() != "windows") {
            let hardlink = baml.path.join([dir, "hardlink"]);
            let ln_res = baml.sys.run("ln", args = [file, hardlink]);
            assert.is_true(ln_res.ok());
            assert.is_true(same_file(file, hardlink));

            let symlink = baml.path.join([dir, "symlink"]);
            baml.fs.symlink(file, symlink);
            assert.is_true(same_file(file, symlink));
        }
        assert.is_true(same_file(file, baml.path.join([dir, "./run-k2.bin"])))
    }
}
