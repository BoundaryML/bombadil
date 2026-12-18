// Trace file envelope encoding, decoding, and driver detection.
// Port of `lib/bombadil-trace/src/envelope.rs`.

/// The terminal driver (code 1).
class TraceDriverTerminal {
    implements baml.ToString {
        function to_string(self) -> string {
            "terminal"
        }
    }
}

/// The browser driver (code 2).
class TraceDriverBrowser {
    implements baml.ToString {
        function to_string(self) -> string {
            "browser"
        }
    }
}

/// An external driver (code 0xFFFF).
class TraceDriverExternal {
    implements baml.ToString {
        function to_string(self) -> string {
            "external"
        }
    }
}

/// A code this version of bombadil doesn't know.
class TraceDriverUnknown {
    code: int,

    implements baml.ToString {
        function to_string(self) -> string {
            `unknown (${self.code})`
        }
    }
}

/// The driver that wrote a trace.
///
/// | Code     | Driver                                         |
/// | -------: | :--------------------------------------------- |
/// |        0 | reserved, never written                        |
/// |        1 | terminal                                       |
/// |        2 | browser                                        |
/// | `0xFFFF` | external                                       |
///
/// Codes are never reused, even after a driver is removed.
type TraceDriver = TraceDriverTerminal
    | TraceDriverBrowser
    | TraceDriverExternal
    | TraceDriverUnknown;

/// Returns the wire `u16` code for `driver`.
function driver_to_code(driver: TraceDriver) -> int throws never {
    match (driver) {
        TraceDriverTerminal => 1,
        TraceDriverBrowser => 2,
        TraceDriverExternal => 0xFFFF,
        let u: TraceDriverUnknown => u.code,
    }
}

/// Decodes a wire `u16` code into its `TraceDriver`.
function driver_from_code(code: int) -> TraceDriver throws never {
    match (code) {
        1 => TraceDriverTerminal {},
        2 => TraceDriverBrowser {},
        0xFFFF => TraceDriverExternal {},
        _ => TraceDriverUnknown { code: code },
    }
}

/// Validates and returns the code to write for `driver`, failing for the
/// reserved code 0, out-of-range codes, or an `Unknown` code that belongs
/// to a known driver.
function driver_code(driver: TraceDriver) -> int throws baml.errors.Io {
    let code = driver_to_code(driver);
    if (code <= 0 || code > 0xFFFF || driver_from_code(code) != driver) {
        throw baml.errors.Io {
            message: `invalid trace driver code ${code}`,
        };
    }
    code
}

/// The 16-byte trace envelope, as laid out in the file.
class Envelope {
    magic: uint8array,
    version: int,
    driver: int,
    crc: int,

    /// Computes the IEEE CRC-32 of the first 12 bytes (magic, version, driver).
    function compute_crc(self) -> int throws never {
        let prefix = root.concat_bytes([
            self.magic,
            root.encode_u16_le(self.version),
            root.encode_u16_le(self.driver),
        ]);
        root.crc32.hash(prefix)
    }

    /// Serializes the envelope into its exact 16-byte wire representation.
    function to_bytes(self) -> uint8array throws never {
        root.concat_bytes([
            self.magic,
            root.encode_u16_le(self.version),
            root.encode_u16_le(self.driver),
            root.encode_u32_le(self.crc),
        ])
    }

    /// Decodes a 16-byte slice into an `Envelope`, or `null` if the length differs.
    function from_bytes(bytes: uint8array) -> Envelope? throws never {
        if (bytes.length() != root.ENVELOPE_LEN) {
            return null;
        }
        Envelope {
            magic: bytes.slice(0, 8),
            version: root.decode_u16_le(bytes, offset = 8),
            driver: root.decode_u16_le(bytes, offset = 10),
            crc: root.decode_u32_le(bytes, offset = 12),
        }
    }
}

/// Writes the envelope of a trace written by `driver`. Fails for the
/// reserved code 0, and for an `Unknown` code that belongs to a known
/// driver, so a code always reads back as the driver that wrote it.
function write_envelope(writer: baml.io.Write, driver: TraceDriver) -> void throws baml.errors.Io {
    let code = driver_code(driver);
    let envelope = Envelope {
        magic: root.MAGIC,
        version: root.FORMAT_VERSION,
        driver: code,
        crc: 0,
    };
    envelope.crc = envelope.compute_crc();
    writer.write(envelope.to_bytes());
}

/// Reads the envelope, checking that this is a bombadil trace in the
/// supported format version, and returns the driver that wrote it.
function read_envelope(reader: baml.io.Read) -> TraceDriver throws root.TraceError {
    let bytes = root.record.read_full(reader, root.ENVELOPE_LEN) catch (e) {
        let io: baml.errors.Io => throw root.TraceError.new(io.message),
    };
    parse_envelope(bytes)
}

function parse_envelope(bytes: uint8array) -> TraceDriver throws root.TraceError {
    let magic_len = bytes.length();
    if (magic_len > root.MAGIC.length()) {
        magic_len = root.MAGIC.length();
    }
    if (bytes.slice(0, magic_len) != root.MAGIC.slice(0, magic_len)) {
        throw root.TraceError.new("not a bombadil trace");
    }
    let envelope = Envelope.from_bytes(bytes)
        ?? throw root.TraceError.new(
            `empty or truncated trace (${bytes.length()} bytes, the envelope alone is ${root.ENVELOPE_LEN})`,
        );
    if (envelope.version != root.FORMAT_VERSION) {
        throw root.TraceError.new(
            `unsupported trace format version ${envelope.version} (expected ${root.FORMAT_VERSION})`,
        );
    }
    if (envelope.compute_crc() != envelope.crc) {
        throw root.TraceError.new("corrupt trace envelope (checksum mismatch)");
    }
    driver_from_code(envelope.driver)
}

function has_magic(bytes: uint8array) -> bool throws never {
    bytes.length() >= root.MAGIC.length() && bytes.slice(0, root.MAGIC.length()) == root.MAGIC
}

/// The driver of the trace file at `path`, or `null` if it is missing or
/// does not start with the trace magic. Directories are rejected.
function trace_driver(path: string) -> TraceDriver? throws root.TraceError {
    let file = baml.fs.open(path, "r") catch (e) {
        let io: baml.errors.Io => {
            if (root.is_not_found_io(io)) {
                return null;
            }
            throw root.TraceError.new(io.message).with_context(`failed to open ${path}`);
        },
        baml.errors.InvalidArgument => {
            throw root.TraceError.new(e.message).with_context(`failed to open ${path}`);
        },
    };
    defer {
        file.close() catch (e) {
            baml.errors.Io => null,
        };
    }
    let bytes = root.record.read_full(file, root.ENVELOPE_LEN) catch (e) {
        let io: baml.errors.Io => {
            throw root.TraceError.new(io.message).with_context(`failed to read ${path}`);
        },
    };
    if (!has_magic(bytes)) {
        // Some other file, e.g. a legacy JSON lines trace.
        return null;
    }
    parse_envelope(bytes) catch (e) {
        let err: root.TraceError => throw err.with_context(`failed to read ${path}`),
    }
}

testset "envelope" {
    test "envelope_round_trips_driver" {
        let drivers: TraceDriver[] = [
            TraceDriverTerminal {},
            TraceDriverBrowser {},
            TraceDriverExternal {},
            TraceDriverUnknown { code: 0x1234 },
        ];
        for (let driver in drivers) {
            let buf = root.ByteBuffer.new();
            write_envelope(buf, driver);
            let bytes = buf.to_bytes();
            assert.equal(bytes.length(), root.ENVELOPE_LEN);
            assert.equal(read_envelope(root.BytesReader.new(bytes)), driver);
        }
        // Also verify ToString formatting matches Rust Display.
        assert.equal(`${TraceDriverTerminal {}}`, "terminal");
        assert.equal(`${TraceDriverBrowser {}}`, "browser");
        assert.equal(`${TraceDriverExternal {}}`, "external");
        assert.equal(`${TraceDriverUnknown { code: 42 }}`, "unknown (42)");
        assert.equal(`${TraceDriverUnknown { code: 0xFFFF }}`, "unknown (65535)")
    }

    test "envelope_refuses_reserved_and_aliased_driver_codes" {
        let bad: TraceDriver[] = [
            TraceDriverUnknown { code: 0 },
            TraceDriverUnknown { code: 1 },
            TraceDriverUnknown { code: 2 },
            TraceDriverUnknown { code: 0xFFFF },
        ];
        for (let driver in bad) {
            let failed = {
                write_envelope(root.ByteBuffer.new(), driver);
                false
            } catch (e) {
                baml.errors.Io => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }

    test "envelope_rejects_other_files_versions_and_corruption" {
        let err1 = {
            read_envelope(root.BytesReader.new(`{"timestamp":0}\n`.to_utf8()));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.equal(err1, "not a bombadil trace");

        // Too short, but not the start of a trace either.
        let err2 = {
            read_envelope(root.BytesReader.new(b"{"));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.equal(err2, "not a bombadil trace");

        let buf = root.ByteBuffer.new();
        write_envelope(buf, TraceDriverTerminal {});
        let bytes = buf.to_bytes();
        for (let length in [0, 4, root.ENVELOPE_LEN - 1]) {
            let err = {
                read_envelope(root.BytesReader.new(bytes.slice(0, length)));
                ""
            } catch (e) {
                let err: root.TraceError => err.to_string(),
            };
            assert.is_true(err.starts_with("empty or truncated trace"));
        }

        let newer = Envelope.from_bytes(bytes) ?? baml.sys.panic("expected envelope");
        newer.version = 2;
        let err_ver = {
            read_envelope(root.BytesReader.new(newer.to_bytes()));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_ver, "format version 2");

        // Terminal (1) flipped to browser (2) would otherwise be misread.
        let flipped = Envelope.from_bytes(bytes) ?? baml.sys.panic("expected envelope");
        flipped.driver = 2;
        let err_crc = {
            read_envelope(root.BytesReader.new(flipped.to_bytes()));
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err_crc, "checksum")
    }

    test "trace_driver_detects_binary_traces" {
        let directory = baml.fs.make_temp_dir("bombadil-env-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }

        // Missing file returns null; directory is rejected.
        let missing = baml.path.join([directory, "does-not-exist.bin"]);
        assert.equal(trace_driver(missing), null);
        let dir_err = {
            trace_driver(directory);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(dir_err);

        let buf = root.ByteBuffer.new();
        write_envelope(buf, TraceDriverTerminal {});
        let bytes = buf.to_bytes();
        let trace = baml.path.join([directory, root.TRACE_FILE_NAME]);
        baml.fs.write_bytes(trace, bytes);
        assert.equal(trace_driver(trace), TraceDriverTerminal {});

        // Under another name, recognized by its magic bytes.
        let other = baml.path.join([directory, "other.bin"]);
        baml.fs.write_bytes(other, bytes);
        assert.equal(trace_driver(other), TraceDriverTerminal {});

        let jsonl = baml.path.join([directory, "trace.jsonl"]);
        baml.fs.write(jsonl, `{"timestamp":0}\n`);
        assert.equal(trace_driver(jsonl), null);

        // A damaged envelope is reported under any name.
        let damaged = bytes.slice(0, bytes.length());
        damaged[12] = damaged[12] ^ 1;
        baml.fs.write_bytes(trace, damaged);
        let damaged_err = {
            trace_driver(trace);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(damaged_err);

        // A failure to open other than a missing file is reported too (ENOTDIR).
        let impossible = baml.path.join([jsonl, root.TRACE_FILE_NAME]);
        let open_err = {
            trace_driver(impossible);
            false
        } catch (e) {
            root.TraceError => true,
        };
        assert.is_true(open_err)
    }

    test "driver_code_validates_bounds_and_aliases" {
        assert.equal(driver_code(TraceDriverTerminal {}), 1);
        assert.equal(driver_code(TraceDriverBrowser {}), 2);
        assert.equal(driver_code(TraceDriverExternal {}), 0xFFFF);
        assert.equal(driver_code(TraceDriverUnknown { code: 3 }), 3);
        assert.equal(driver_code(TraceDriverUnknown { code: 0x1234 }), 0x1234);

        for (let bad in [-1, 0, 1, 2, 0xFFFF, 0x10000]) {
            let failed = {
                driver_code(TraceDriverUnknown { code: bad });
                false
            } catch (e) {
                baml.errors.Io => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }

    test "trace_driver_treats_short_magic_prefix_as_non_trace" {
        let directory = baml.fs.make_temp_dir("bombadil-shortmagic-");
        defer {
            baml.fs.remove_dir_all(directory) catch (e) {
                baml.errors.Io => null,
            };
        }
        let short_path = baml.path.join([directory, "short.bin"]);
        baml.fs.write_bytes(short_path, b"BMBD");
        assert.equal(trace_driver(short_path), null);

        // Full 8-byte magic but truncated envelope IS reported as an error.
        let trunc_path = baml.path.join([directory, "trunc.bin"]);
        baml.fs.write_bytes(trunc_path, root.MAGIC.concat(b"\x01\x00"));
        let err = {
            trace_driver(trunc_path);
            ""
        } catch (e) {
            let err: root.TraceError => err.to_string(),
        };
        assert.contains(err, "empty or truncated trace")
    }
}
