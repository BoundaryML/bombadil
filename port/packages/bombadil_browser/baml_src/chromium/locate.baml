// Locating Chrome / Chromium / chrome-headless-shell executables on the host OS.
// Port of `lib/bombadil-browser/src/chromium/locate.rs`.

const HEADLESS_SHELL: string = "chrome-headless-shell";
const HEADLESS_SHELL_WINDOWS: string = "chrome-headless-shell.exe";

/// Error raised when no matching Chrome / Chromium binary can be located.
class LocateError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Which kind of Chrome/Chromium build to run.
enum ChromeVariant {
    /// Regular Chrome or Chromium.
    Full,
    /// `chrome-headless-shell`.
    HeadlessShell,
}

function _path_file_name(path: string) -> string? throws never {
    let trimmed = path;
    while (trimmed.length() > 1 && (trimmed.ends_with("/") || trimmed.ends_with("\\"))) {
        trimmed = trimmed.slice(0, trimmed.length() - 1);
    }
    let last_fwd = trimmed.last_index_of("/") ?? -1;
    let last_back = trimmed.last_index_of("\\") ?? -1;
    let sep = if (last_fwd > last_back) {
        last_fwd
    } else {
        last_back
    };
    let name = if (sep >= 0) {
        trimmed.slice(sep + 1, trimmed.length())
    } else {
        trimmed
    };
    if (!name) {
        null
    } else {
        name
    }
}

function _join_path(dir: string, leaf: string) -> string throws never {
    if (!dir) {
        return leaf;
    }
    let sep = if (baml.sys.platform() == "windows") {
        "\\"
    } else {
        "/"
    };
    if (dir.ends_with("/") || dir.ends_with("\\")) {
        `${dir}${leaf}`
    } else {
        `${dir}${sep}${leaf}`
    }
}

function _exe_name(path: string) -> string throws never {
    if (baml.sys.platform() == "windows" && !path.to_lower_case().ends_with(".exe")) {
        `${path}.exe`
    } else {
        path
    }
}

function _env_get_opt(name: string) -> string? throws never {
    baml.env.get(name) catch (_) {
        baml.errors.Io | baml.errors.ParseError => null,
    }
}

/// Returns `true` if `executable` resolves to `chrome-headless-shell`.
function is_headless_shell(executable_path: string) -> bool throws never {
    // Resolve symlinks, e.g. a `chrome` link to chrome-headless-shell.
    let resolved = baml.fs.canonicalize(executable_path) catch (_) {
        baml.errors.Io => executable_path,
    };
    let name = _path_file_name(resolved) ?? return false;
    name == HEADLESS_SHELL || name == HEADLESS_SHELL_WINDOWS
}

function _is_executable(path: string) -> bool throws never {
    let meta = baml.fs.metadata(path) catch (_) {
        baml.errors.Io => return false,
    };
    if (baml.sys.platform() == "windows") {
        meta.is_file
    } else {
        meta.is_file && meta.is_executable
    }
}

function _matches_variant(path: string, variant: ChromeVariant) -> bool throws never {
    is_headless_shell(path) == (variant == ChromeVariant.HeadlessShell)
}

function _platform_locations() -> string[] throws never {
    match (baml.sys.platform()) {
        "macos" => {
            let paths = [
                "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                "/Applications/Chromium.app/Contents/MacOS/Chromium",
                "/Applications/Google Chrome Canary.app/Contents/MacOS/Google Chrome Canary",
                "/Applications/Google Chrome Beta.app/Contents/MacOS/Google Chrome Beta",
            ];
            let home: string? = baml.sys.home_dir() catch (_) {
                baml.errors.Io => null,
            };
            if let h: string = home {
                paths.push(_join_path(
                    h,
                    "Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                ));
                paths.push(
                    _join_path(h, "Applications/Chromium.app/Contents/MacOS/Chromium"),
                );
            }
            paths
        },
        "linux" => [
            "/usr/bin/google-chrome-stable",
            "/usr/bin/google-chrome",
            "/usr/bin/chromium-browser",
            "/usr/bin/chromium",
            "/snap/bin/chromium",
            "/opt/google/chrome/chrome",
            "/usr/local/bin/chrome",
            "/usr/local/bin/chromium",
        ],
        "windows" => {
            let paths: string[] = [];
            let rels = [
                "Google\\Chrome\\Application\\chrome.exe",
                "Chromium\\Application\\chrome.exe",
            ];
            for (let env_key in ["PROGRAMFILES", "PROGRAMFILES(X86)", "LOCALAPPDATA"]) {
                if let pf: string = _env_get_opt(env_key) {
                    for (let rel in rels) {
                        paths.push(_join_path(pf, rel));
                    }
                }
            }
            paths
        },
        _ => [],
    }
}

function _find_in_chrome_env(variant: ChromeVariant) -> string? throws never {
    let chrome_env = _env_get_opt("CHROME") ?? return null;
    if (!_is_executable(chrome_env)) {
        return null;
    }
    if (_matches_variant(chrome_env, variant)) {
        return chrome_env;
    }
    let expected = match (variant) {
        ChromeVariant.Full => "full Chrome or Chromium",
        ChromeVariant.HeadlessShell => HEADLESS_SHELL,
    };
    log.warn(
        `ignoring CHROME (${chrome_env}), which is not the ${expected} that --chrome-variant asks for`,
    );
    null
}

function _find_in_path(variant: ChromeVariant, candidates: string[]) -> string? throws never {
    let path_var = _env_get_opt("PATH") ?? return null;
    let sep = if (baml.sys.platform() == "windows") {
        ";"
    } else {
        ":"
    };
    let dirs = path_var.split(sep).filter((d) -> { d.length() > 0 });
    // Names take priority over PATH order.
    for (let name in candidates) {
        for (let dir in dirs) {
            let full = _exe_name(_join_path(dir, name));
            if (_is_executable(full) && _matches_variant(full, variant)) {
                return full;
            }
        }
    }
    null
}

/// Try to locate an executable of the given variant on the system. The
/// `CHROME` environment variable takes priority if it points at an
/// executable of that variant.
function executable(variant: ChromeVariant) -> string throws LocateError {
    if let from_env: string = _find_in_chrome_env(variant) {
        return from_env;
    }

    let candidates: string[] = match (variant) {
        ChromeVariant.Full => [
            "google-chrome-stable",
            "google-chrome",
            "chromium-browser",
            "chromium",
            "chrome",
        ],
        ChromeVariant.HeadlessShell => [HEADLESS_SHELL],
    };
    if let from_path: string = _find_in_path(variant, candidates) {
        return from_path;
    }

    match (variant) {
        ChromeVariant.Full => _platform_locations().find((p) -> {
            _is_executable(p) && _matches_variant(p, variant)
        }) ?? throw LocateError {
            message: "failed to locate chromium/chrome executable",
        },
        ChromeVariant.HeadlessShell => throw LocateError {
            message: `failed to locate ${HEADLESS_SHELL} executable (set CHROME or put it on PATH)`,
        },
    }
}

// ============================================================================
// Tests
// ============================================================================

testset "chromium_locate" {
    test "is_headless_shell_detects_name_and_symlinks" {
        assert.is_true(is_headless_shell("/usr/local/bin/chrome-headless-shell"));
        assert.is_true(is_headless_shell("C:\\tools\\chrome-headless-shell.exe"));
        assert.is_true(
            !is_headless_shell(
                "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            ),
        );
        assert.is_true(!is_headless_shell("/usr/bin/chromium"));

        let tmp = baml.fs.make_temp_dir("bombadil_locate_test_");
        defer {
            baml.fs.remove_dir_all(tmp) catch (_) {
                baml.errors.Io => {},
            };
        }
        let target = `${tmp}/${HEADLESS_SHELL}`;
        let link = `${tmp}/chrome`;
        baml.fs.write(target, "#!/bin/sh\n");
        baml.fs.symlink(target, link);
        assert.is_true(is_headless_shell(link))
    }
}
