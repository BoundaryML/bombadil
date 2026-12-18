// Trace file resolution, temp output path allocation, and dual-result error combining.
// Port of `lib/bombadil-cli/src/output_path.rs`.

/// Error raised when resolving a trace or output file path fails.
class OutputPathError {
    message: string,

    function new(message: string) -> OutputPathError throws never {
        OutputPathError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

class OutcomeOk<T> {
    value: T,
}

class OutcomeErr {
    error: string,
}

/// Lightweight fallible outcome for combining independent results via `or_logged`.
type Outcome<T> = OutcomeOk<T> | OutcomeErr;

class _TempCounter {
    next: int,
}

const _TEMP_COUNTER: _TempCounter = _TempCounter { next: 0 };

/// Returns the system temporary directory path (without a trailing separator unless root).
function system_temp_dir() -> string throws never {
    let raw = _env_opt("TMPDIR") ?? _env_opt("TEMP") ?? _env_opt("TMP") ?? "/tmp";
    if (raw.length() > 1 && raw.ends_with("/")) {
        raw.slice(0, raw.length() - 1)
    } else {
        raw
    }
}

/// Validates a browser trace file, without interpreting directories.
function resolve_browser_trace_file(path: string) -> string throws OutputPathError {
    let driver = bombadil_trace.trace_driver(path) catch (e) {
        let te: bombadil_trace.TraceError => throw OutputPathError.new(te.to_string()),
    };
    match (driver) {
        bombadil_trace.TraceDriverBrowser => path,
        let other: bombadil_trace.TraceDriver => throw OutputPathError.new(
            `${path} holds a trace written by the ${other} driver, not a browser trace`,
        ),
        null => throw OutputPathError.new(`no browser trace at ${path}`),
    }
}

/// Chooses an unused file path in system temp, without retaining an empty
/// placeholder that would conflict with the writer's `create_new`.
function resolve_output_path(output_path: string?) -> string throws OutputPathError {
    if let path: string = output_path {
        let is_dir = _path_is_dir(path);
        if (is_dir) {
            throw OutputPathError.new(
                `output path must name a trace file, not a directory: ${path}`,
            );
        }
        return path;
    }

    let tmp_dir = system_temp_dir();
    let pid = baml.sys.pid();
    let attempt = 0;
    while (attempt < 128) {
        let seq = baml.sync.atomic(_TEMP_COUNTER, () -> int {
            let n = _TEMP_COUNTER.next;
            _TEMP_COUNTER.next += 1;
            n
        });
        let rand_val = int.random(0, 1_000_000_000) catch (_) {
            baml.errors.InvalidArgument => 0,
        };
        let candidate = baml.path.join([tmp_dir, `bombadil-${pid}-${seq}-${rand_val}.bin`]);
        let exists = baml.fs.exists(candidate) catch (e) {
            let io: baml.errors.Io => throw OutputPathError.new(io.message),
        };
        if (!exists) {
            return candidate;
        }
        attempt += 1;
    }
    throw OutputPathError.new(
        `failed to allocate a unique temporary trace path in ${tmp_dir}`,
    );
}

/// Returns the value of `first` if both are `OutcomeOk`, otherwise throws the
/// error of `first` before that of `second`. When both failed, the error of
/// `second` is logged.
function or_logged<T>(first: Outcome<T>, second: Outcome<null>) -> T throws OutputPathError {
    match ((first, second)) {
        (let err1: OutcomeErr, let err2: OutcomeErr) => {
            log.error(err2.error);
            throw OutputPathError.new(err1.error);
        },
        (let err1: OutcomeErr, OutcomeOk<null>) => {
            throw OutputPathError.new(err1.error);
        },
        (OutcomeOk<T>, let err2: OutcomeErr) => {
            throw OutputPathError.new(err2.error);
        },
        (let ok: OutcomeOk<T>, OutcomeOk<null>) => ok.value,
    }
}

function _path_is_dir(path: string) -> bool throws never {
    let meta = baml.fs.metadata(path) catch (_) {
        baml.errors.Io => return false,
    };
    meta.is_dir
}

function _env_opt(key: string) -> string? throws never {
    baml.env.get(key) catch (_) {
        baml.errors.Io | baml.errors.ParseError => null,
    }
}

// ============================================================================
// Tests (port of lib/bombadil-cli/src/output_path.rs)
// ============================================================================

testset "output_path" {
    test "or_logged_returns_the_first_error_before_the_second" {
        let ok: Outcome<null> = OutcomeOk { value: null };
        let err_first: Outcome<null> = OutcomeErr { error: "first" };
        let err_second: Outcome<null> = OutcomeErr { error: "second" };

        assert.equal(or_logged(ok, ok), null);

        let m1 = {
            or_logged(err_first, ok);
            ""
        } catch (e) {
            let oe: OutputPathError => oe.to_string(),
        };
        assert.equal(m1, "first");

        let m2 = {
            or_logged(ok, err_second);
            ""
        } catch (e) {
            let oe: OutputPathError => oe.to_string(),
        };
        assert.equal(m2, "second");

        let m3 = {
            or_logged(err_first, err_second);
            ""
        } catch (e) {
            let oe: OutputPathError => oe.to_string(),
        };
        assert.equal(m3, "first")
    }

    test "arbitrary_files_and_directories_are_not_interchangeable" {
        let directory = baml.fs.make_temp_dir("bombadil-outpath-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }

        let path = baml.path.join([directory, "arbitrary.data"]);
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        baml.fs.write_bytes(path, buf.to_bytes());

        assert.equal(resolve_browser_trace_file(path), path);

        let dir_trace_err = {
            resolve_browser_trace_file(directory);
            false
        } catch (_) {
            OutputPathError => true,
        };
        assert.is_true(dir_trace_err);

        let dir_out_err = {
            resolve_output_path(directory);
            false
        } catch (_) {
            OutputPathError => true,
        };
        assert.is_true(dir_out_err);

        let default_path = resolve_output_path(null);
        assert.is_true(!baml.fs.exists(default_path));
        assert.equal(baml.path.parent(default_path), system_temp_dir())
    }
}
