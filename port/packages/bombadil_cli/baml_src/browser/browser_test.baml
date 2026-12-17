// Tests for `root.browser` (port of all 9 tests in `lib/bombadil-cli/src/browser.rs`,
// including all 6 `hegel_test` property tests).

const _BLOCK_ROW: string =
    "{\"id\":7,\"script\":\"/app.js\",\"function\":\"<top>\",\"line\":1,\"column\":0}\n";
const _HEADER_TOKEN_CHARS: string =
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-.^_`|~";
const _COOKIE_NAME_CHARS: string =
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-.^_`|~";
const _LOWER_ASCII: string = "abcdefghijklmnopqrstuvwxyz";
const _VALUE_CHARS: string =
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _-.:/+!@#%^&*()[]{}'\"\\";

function _secrets(raw: string[]) -> stdx.secret.Secret[] throws never {
    raw.map((s) -> { stdx.secret.Secret.from(s) })
}

/// Splits `command` the way `sh` would.
function _shell_words(command: string) -> string[] throws never {
    let out = baml.sys.run(
        "sh",
        args = ["-c", `printf '%s\\0' ${command}`],
        capture_output = true,
    ) catch (e) {
        baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument =>
            baml.sys.panic(`sh failed: ${e.to_string()}`),
    };
    if (!out.ok()) {
        baml.sys.panic(`sh failed: ${out.stderr.to_string()}`);
    }
    let raw = out.stdout.to_string();
    if (raw.is_empty()) {
        return [];
    }
    let trimmed = if (raw.ends_with("\u{0000}")) {
        raw.slice(0, raw.length() - 1)
    } else {
        raw
    };
    trimmed.split("\u{0000}")
}

function _draw_from_alphabet(
    tc: hegel_test.TestCase,
    alphabet: string,
    min_len: int,
    max_len: int,
) -> string throws hegel_test.Rejected {
    let len = { tc.draw(hegel_test.integers(min_len, max_len)) } catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let n = alphabet.length();
    let chars: string[] = [];
    let i = 0;
    while (i < len) {
        let idx = { tc.draw(hegel_test.integers(0, n - 1)) } catch (e) {
            baml.errors.InvalidArgument => baml.sys.panic(e.message),
        };
        chars.push(alphabet.at(idx) ?? "a");
        i += 1;
    }
    chars.join("")
}

function _header_name_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let part = tc.draw(hegel_test.sampled_from(["x", "auth", "Cookie", "KEY"]));
        let pre = _draw_from_alphabet(tc, _HEADER_TOKEN_CHARS, 0, 4);
        let suf = _draw_from_alphabet(tc, _HEADER_TOKEN_CHARS, 0, 4);
        `${pre}${part}${suf}`
    })
}

function _cookie_name_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        _draw_from_alphabet(tc, _COOKIE_NAME_CHARS, 1, 8)
    })
}

function _cookie_raw_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let value = if (tc.draw(hegel_test.booleans())) {
            _draw_from_alphabet(tc, _VALUE_CHARS, 0, 8)
        } else {
            tc.draw(hegel_test.sampled_from(["", "=", "=="]))
        };
        let name = tc.draw(_cookie_name_gen());
        let parts: string[] = [`${name}=${value}`];
        if (tc.draw(hegel_test.booleans())) {
            let domain = _draw_from_alphabet(tc, _LOWER_ASCII, 1, 6);
            parts.push(`Domain=${domain}`);
        }
        if (tc.draw(hegel_test.booleans())) {
            let path = _draw_from_alphabet(tc, _LOWER_ASCII, 1, 6);
            parts.push(`Path=/${path}`);
        }
        if (tc.draw(hegel_test.booleans())) {
            parts.push("Secure");
        }
        if (tc.draw(hegel_test.booleans())) {
            parts.push("HttpOnly");
        }
        parts.join("; ")
    })
}

function _script_prefixes_gen() -> hegel_test.Generator<string[]> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string[] {
        let raw = tc.draw_silent(hegel_test.lists(hegel_test.text(max_len = 8), 0, 4));
        raw.map((t) -> { `/${t.replace_all(",", "")}` })
    })
}

function _parse_coverage_components_cli(argument: string) -> string[]?
    throws clap.ParseError | BrowserCliError
{
    let cmd = browser_command();
    let m = cmd.try_get_matches_from(["browser", "test", argument, "https://example.com"]);
    let sub = m.subcommand() ?? baml.sys.panic("expected test subcommand");
    let shared = run_shared_from_matches(sub.matches);
    assert.equal(shared.target.origin.url.as_str(), "https://example.com/");
    shared.coverage_components
}

function _test_block() -> bombadil_browser.instrumentation.Block throws never {
    bombadil_browser.instrumentation.Block {
        id: 7,
        script: "/app.js",
        function_name: "<top>",
        line: 1,
        column: 0,
        source: null,
        source_line: null,
        vendor: false,
    }
}

testset "browser" {
    test "header_args_redact_secret_values" {
        hegel_test.hegel(
            (tc) -> {
                let count = tc.draw(hegel_test.integers(1, 3)) catch (e) {
                    baml.errors.InvalidArgument => baml.sys.panic(e.message),
                };
                let raw: (string, string)[] = [];
                let i = 0;
                while (i < count) {
                    let name = tc.draw(_header_name_gen());
                    let val = _draw_from_alphabet(tc, _VALUE_CHARS, 0, 8);
                    raw.push((name, val));
                    i += 1;
                }
                let secret_inputs = _secrets(raw.map((p) -> { `${p.0}=${p.1}` }));
                let headers = parse_headers(secret_inputs) catch (e) {
                    BrowserCliError => baml.sys.panic(e.to_string()),
                };
                let args = header_args(headers);
                let words = _shell_words(args.join(" "));
                assert.equal(words.length(), 2 * raw.length());
                let idx = 0;
                while (idx < raw.length()) {
                    let pair = raw[idx];
                    let header = headers[idx].1;
                    assert.equal(header.expose(), pair.1);
                    let printed = if (header.is_secret()) {
                        stdx.secret.REDACTED
                    } else {
                        pair.1
                    };
                    assert.equal(words[2 * idx], "--header");
                    assert.equal(words[2 * idx + 1], `${pair.0}=${printed}`);
                    idx += 1;
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "cookie_args_parse_back_redacted" {
        hegel_test.hegel(
            (tc) -> {
                let raw = tc.draw(hegel_test.lists(_cookie_raw_gen(), 1, 3)) catch (e) {
                    baml.errors.InvalidArgument => baml.sys.panic(e.message),
                };
                let cookies = parse_cookies(_secrets(raw)) catch (e) {
                    BrowserCliError => baml.sys.panic(e.to_string()),
                };
                let args = cookie_args(cookies);
                let words = _shell_words(args.join(" "));
                assert.equal(words.length(), 2 * raw.length());
                let idx = 0;
                while (idx < cookies.length()) {
                    let cookie = cookies[idx];
                    assert.equal(words[2 * idx], "--cookie");
                    let reparsed = bombadil_browser.cookie.BrowserCookie.parse(
                        words[2 * idx + 1],
                    ) catch (e) {
                        bombadil_browser.cookie.CookieParseError => baml.sys.panic(e.to_string()),
                    };
                    assert.equal(reparsed, bombadil_browser.cookie.BrowserCookie {
                        ...cookie,
                        name: bombadil_browser.cookie.CookieName.plain(cookie.name.to_string()),
                        value: stdx.secret.Secret.from(stdx.secret.REDACTED),
                    });
                    idx += 1;
                }
            },
            cases = 25,
        );
        assert.is_true(true)
    }

    test "header_placeholder_is_rejected_if_secret" {
        hegel_test.hegel(
            (tc) -> {
                let name = tc.draw(_header_name_gen());
                let is_secret = bombadil_browser.header.HeaderValue.new(name, "").is_secret();
                let failed = {
                    let _ = parse_headers(_secrets([`${name}=${stdx.secret.REDACTED}`]));
                    false
                } catch (_) {
                    BrowserCliError => true,
                };
                assert.equal(failed, is_secret);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "cookie_placeholder_is_rejected" {
        hegel_test.hegel(
            (tc) -> {
                let name = tc.draw(_cookie_name_gen());
                let raw = if (tc.draw(hegel_test.booleans())) {
                    `${name}="${stdx.secret.REDACTED}"; Secure`
                } else {
                    `${name}=${stdx.secret.REDACTED}`
                };
                let err = {
                    let _ = parse_cookies(_secrets([raw]));
                    ""
                } catch (e) {
                    let be: BrowserCliError => be.to_string(),
                };
                assert.contains(err, `--cookie \`${name}\``);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "rejected_credentials_are_not_in_the_error" {
        let check_header = (raw: string[]) -> string {
            let err = {
                let _ = parse_headers(_secrets(raw));
                baml.sys.panic("expected header error")
            } catch (e) {
                let be: BrowserCliError => be.to_string(),
            };
            assert.is_true(!err.includes("s3cr3t"));
            err
        };
        let check_cookie = (raw: string[]) -> string {
            let err = {
                let _ = parse_cookies(_secrets(raw));
                baml.sys.panic("expected cookie error")
            } catch (e) {
                let be: BrowserCliError => be.to_string(),
            };
            assert.is_true(!err.includes("s3cr3t"));
            err
        };

        assert.contains(check_header(["A=b", "Bearer s3cr3t"]), "--header #2");
        assert.contains(check_header(["A=b", "Cookie: id=s3cr3t"]), "--header #2");
        assert.contains(check_header(["s3cr3t =x", "A=b"]), "--header #1");
        assert.contains(check_cookie(["a=b", "s3cr3t"]), "--cookie #2");
        assert.contains(check_cookie(["a=b", "s3cr3t; Path=/"]), "--cookie #2");
        assert.contains(check_cookie(["id=s3cr3t; s3cr3t"]), "--cookie `id`");
        assert.contains(check_cookie(["id=s3cr3t; Expires=s3cr3t"]), "expires");
        assert.contains(check_cookie(["a=b", "s3cr3t=; Foo"]), "--cookie #2");
        assert.contains(check_cookie(["a=b", "s3cr3t==; Foo"]), "--cookie #2");
        for (let val in ["<redacted>", "x", ""]) {
            assert.contains(
                check_cookie(["a=b", `<redacted>=${val}; Path=/`]),
                "--cookie #2",
            );
        }
        assert.is_true(true)
    }

    test "coverage_components_takes_prefixes_and_leaves_the_origin" {
        hegel_test.hegel(
            (tc) -> {
                let prefixes = tc.draw(_script_prefixes_gen());
                let argument = if (prefixes.length() == 0) {
                    "--coverage-components"
                } else {
                    `--coverage-components=${prefixes.join(",")}`
                };
                let parsed = _parse_coverage_components_cli(argument) catch (e) {
                    clap.ParseError | BrowserCliError => baml.sys.panic(e.to_string()),
                };
                assert.equal(parsed, prefixes);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "coverage_components_rejects_an_empty_prefix" {
        hegel_test.hegel(
            (tc) -> {
                let prefixes = tc.draw(_script_prefixes_gen());
                let idx = tc.draw(hegel_test.integers(0, prefixes.length())) catch (e) {
                    baml.errors.InvalidArgument => baml.sys.panic(e.message),
                };
                let with_empty: string[] = [];
                let i = 0;
                while (i < idx) {
                    with_empty.push(prefixes[i]);
                    i += 1;
                }
                with_empty.push("");
                while (i < prefixes.length()) {
                    with_empty.push(prefixes[i]);
                    i += 1;
                }
                let argument = `--coverage-components=${with_empty.join(",")}`;
                let failed = {
                    let _ = _parse_coverage_components_cli(argument);
                    false
                } catch (_) {
                    clap.ParseError | BrowserCliError => true,
                };
                assert.is_true(failed);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "coverage_symbols_never_replace_a_file" {
        let dir = baml.fs.make_temp_dir("bombadil-cov-sym-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, "blocks.jsonl"]);
        let trace_path = baml.path.join([dir, "trace.bin"]);

        let (let blocks1, let syms1) = CoverageSymbols.create(path, trace_path, null);
        assert.is_true(syms1 != null);
        if let s: CoverageSymbols = syms1 {
            s.finish(blocks1);
        }

        // Refuses existing file.
        let exists_err = {
            let _ = CoverageSymbols.create(path, trace_path, null);
            false
        } catch (_) {
            BrowserCliError => true,
        };
        assert.is_true(exists_err);

        // Refuses missing parent dir.
        let missing_err = {
            let _ = CoverageSymbols.create(
                baml.path.join([dir, "missing/blocks.jsonl"]),
                trace_path,
                null,
            );
            false
        } catch (_) {
            BrowserCliError => true,
        };
        assert.is_true(missing_err);

        let check_same = (p: string) -> void {
            let err = {
                let _ = CoverageSymbols.create(p, trace_path, null);
                ""
            } catch (e) {
                let be: BrowserCliError => be.to_string(),
            };
            assert.contains(err, "name the same file");
        };
        let alias = baml.path.join([dir, ".", "trace.bin"]);
        check_same(trace_path);
        check_same(alias);
        assert.is_true(!baml.fs.exists(trace_path));

        baml.fs.write(trace_path, "trace");
        let link = baml.path.join([dir, "link.bin"]);
        let _ = baml.sys.run("ln", args = [trace_path, link], capture_output = true);
        check_same(alias);
        check_same(link);
        assert.equal(baml.fs.read(trace_path), "trace")
    }

    test "coverage_symbols_are_written_as_blocks_are_registered" {
        let dir = baml.fs.make_temp_dir("bombadil-cov-live-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, "blocks.jsonl"]);
        let (let blocks, let syms) = CoverageSymbols.create(path, "trace.bin", null);
        blocks.register([_test_block()]);

        // Wait up to 5 seconds for background writer to flush the block row to disk.
        let spins = 0;
        while (baml.fs.size(path) == 0 && spins < 500) {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(10));
            spins += 1;
        }
        assert.is_true(baml.fs.size(path) > 0);
        if let s: CoverageSymbols = syms {
            s.finish(blocks);
        }
        assert.equal(baml.fs.read(path), _BLOCK_ROW)
    }
}
