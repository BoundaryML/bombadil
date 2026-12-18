// Exploration boundary patterns using Chrome extension match pattern syntax.
// Port of `lib/bombadil-browser/src/match_pattern.rs`.

const ALL_URLS: string = "<all_urls>";

/// Error raised when parsing or constructing a `MatchPattern` fails.
class MatchPatternError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

enum SchemePattern {
    Http,
    Https,
    HttpOrHttps,
    File,
    Any,
}

class HostPatternAny {}

class HostPatternSubdomains {
    domain: string,
}

class HostPatternExact {
    host: string,
}

class HostPatternEmpty {}

type HostPattern = HostPatternAny | HostPatternSubdomains | HostPatternExact | HostPatternEmpty;

class PathPatternWildcards {
    literals: string[],
}

class PathPatternExactPath {
    path: string,
}

type PathPattern = PathPatternWildcards | PathPatternExactPath;

/// Exploration boundary pattern matching scheme, host, optional port, and path/query.
class MatchPattern {
    scheme: SchemePattern,
    host: HostPattern,
    port: int?,
    path: PathPattern,

    function parse(raw: string) -> MatchPattern throws MatchPatternError {
        let trimmed = raw.trim();
        if (!trimmed) {
            throw MatchPatternError {
                message: "allow-url must not be empty",
            };
        }
        if (trimmed == ALL_URLS) {
            return MatchPattern {
                scheme: SchemePattern.Any,
                host: HostPatternAny {},
                port: null,
                path: _all_paths(),
            };
        }

        let sep = trimmed.index_of("://");
        let scheme: SchemePattern = SchemePattern.HttpOrHttps;
        let rest = trimmed;
        if let idx: int = sep {
            scheme = _parse_scheme(trimmed.slice(0, idx), trimmed);
            rest = trimmed.slice(idx + 3, trimmed.length());
        }

        if (scheme == SchemePattern.File) {
            if (!rest.starts_with("/")) {
                throw MatchPatternError {
                    message: _invalid(trimmed, "file patterns have no host, as in file:///path/*"),
                };
            }
            return MatchPattern {
                scheme: scheme,
                host: HostPatternEmpty {},
                port: null,
                path: _canonical_path(rest),
            };
        }

        let (let authority, let path) = if let slash: int = rest.index_of("/") {
            (rest.slice(0, slash), rest.slice(slash, rest.length()))
        } else {
            (rest, "/*")
        };

        let (let host, let port) = _parse_authority(authority) catch (e) {
            let me: MatchPatternError => throw MatchPatternError {
                message: _invalid(trimmed, me.message),
            },
        };
        if (sep == null && host is HostPatternAny) {
            throw MatchPatternError {
                message: _invalid(trimmed, "to allow any host, use <all_urls> or *://*/*"),
            };
        }

        MatchPattern {
            scheme: scheme,
            host: host,
            port: port,
            path: _canonical_path(path),
        }
    }

    /// The match pattern used when no explicit patterns are given, based on the origin URL.
    function from_origin(origin: baml.url.Url) -> MatchPattern throws MatchPatternError {
        let scheme = origin.scheme();
        match (scheme) {
            "file" => MatchPattern {
                scheme: SchemePattern.File,
                host: HostPatternEmpty {},
                port: null,
                path: PathPatternExactPath {
                    path: origin.path(),
                },
            },
            "http" | "https" => {
                let host = origin.host_str()
                    ?? throw MatchPatternError {
                        message: `${scheme} origin is missing host`,
                    };
                MatchPattern {
                    scheme: if (scheme == "https") {
                        SchemePattern.Https
                    } else {
                        SchemePattern.Http
                    },
                    host: HostPatternExact { host: host },
                    port: origin.port_or_known_default(),
                    path: _all_paths(),
                }
            },
            _ => throw MatchPatternError {
                message: `invalid scheme for origin URL: ${bombadil.render.format_debug_string(
                    scheme,
                )}`,
            },
        }
    }

    function covers_scheme(url: baml.url.Url) -> bool throws never {
        _scheme_matches(SchemePattern.Any, url.scheme())
    }

    function matches(self, url: baml.url.Url) -> bool throws never {
        let port_ok = match (self.port) {
            null => true,
            let p: int => url.port_or_known_default() == p,
        };
        _scheme_matches(self.scheme, url.scheme())
            && _host_matches(self.host, url.host_str())
            && port_ok
            && _path_matches(self.path, url)
    }

    implements baml.ToString {
        function to_string(self) -> string {
            let scheme = match (self.scheme) {
                SchemePattern.Any => return ALL_URLS,
                SchemePattern.Http => "http",
                SchemePattern.Https => "https",
                SchemePattern.HttpOrHttps => "*",
                SchemePattern.File => "file",
            };
            let host = match (self.host) {
                HostPatternAny => "*",
                let sub: HostPatternSubdomains => `*.${sub.domain}`,
                let exact: HostPatternExact => exact.host,
                HostPatternEmpty => "",
            };
            let port = match (self.port) {
                null => "",
                let p: int => `:${p}`,
            };
            let path = _path_to_string(self.path);
            `${scheme}://${host}${port}${path}`
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.scheme == other.scheme
                && self.host == other.host
                && self.port == other.port
                && self.path == other.path
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.to_string().hash(state);
            null
        }
    }
}

function _scheme_matches(pattern: SchemePattern, scheme: string) -> bool throws never {
    match (pattern) {
        SchemePattern.Http => scheme == "http",
        SchemePattern.Https => scheme == "https",
        SchemePattern.HttpOrHttps => scheme is "http" | "https",
        SchemePattern.File => scheme == "file",
        SchemePattern.Any => scheme is "http" | "https" | "file",
    }
}

function _host_matches(pattern: HostPattern, host: string?) -> bool throws never {
    match (pattern) {
        HostPatternAny => true,
        let sub: HostPatternSubdomains => {
            let h = host ?? return false;
            h == sub.domain || h.ends_with(`.${sub.domain}`)
        },
        let exact: HostPatternExact => host == exact.host,
        HostPatternEmpty => {
            let h = host ?? return true;
            h.length() == 0
        },
    }
}

function _parse_path_pattern(path: string) -> PathPattern throws never {
    PathPatternWildcards {
        literals: path.split("*"),
    }
}

function _all_paths() -> PathPattern throws never {
    _parse_path_pattern("/*")
}

function _path_to_string(path: PathPattern) -> string throws never {
    match (path) {
        let w: PathPatternWildcards => w.literals.join("*"),
        let e: PathPatternExactPath => e.path,
    }
}

function _path_matches(pattern: PathPattern, url: baml.url.Url) -> bool throws never {
    match (pattern) {
        let w: PathPatternWildcards => {
            let text = _path_and_query(url);
            let n = w.literals.length();
            if (n == 0) {
                baml.sys.panic("a path pattern must have at least one literal");
            }
            let first = w.literals[0];
            if (!text.starts_with(first)) {
                return false;
            }
            let rest_text = text.slice(first.length(), text.length());
            if (n == 1) {
                return rest_text.length() == 0;
            }
            let i = 1;
            let last_idx = n - 1;
            while (i < last_idx) {
                let lit = w.literals[i];
                let found = rest_text.index_of(lit) ?? return false;
                rest_text = rest_text.slice(found + lit.length(), rest_text.length());
                i += 1;
            }
            rest_text.ends_with(w.literals[last_idx])
        },
        let e: PathPatternExactPath => url.path() == e.path,
    }
}

function _invalid(raw: string, error: string) -> string throws never {
    `invalid match pattern ${bombadil.render.format_debug_string(raw)}: ${error}`
}

function _parse_scheme(scheme: string, raw: string) -> SchemePattern throws MatchPatternError {
    let lower = scheme.to_lower_case();
    match (lower) {
        "http" => SchemePattern.Http,
        "https" => SchemePattern.Https,
        "*" => SchemePattern.HttpOrHttps,
        "file" => SchemePattern.File,
        _ => throw MatchPatternError {
            message: _invalid(
                raw,
                `unsupported scheme ${bombadil.render.format_debug_string(lower)}`,
            ),
        },
    }
}

function _canonical_path(path: string) -> PathPattern throws never {
    if (path == "/") {
        _all_paths()
    } else {
        _parse_path_pattern(path)
    }
}

function _parse_authority(authority: string) -> (HostPattern, int?) throws MatchPatternError {
    // A colon inside brackets belongs to an IPv6 literal, not a port.
    let host_str = authority;
    let port_str: string? = null;
    if let idx: int = authority.last_index_of(":") {
        let after = authority.slice(idx, authority.length());
        if (!after.includes("]")) {
            host_str = authority.slice(0, idx);
            port_str = authority.slice(idx + 1, authority.length());
        }
    }

    let port: int? = match (port_str) {
        null => null,
        "*" => null,
        let p: string => {
            let parsed = _parse_u16_port(p)
                ?? throw MatchPatternError {
                    message: `invalid port ${bombadil.render.format_debug_string(p)}`,
                };
            parsed
        },
    };
    (_parse_host(host_str), port)
}

function _parse_u16_port(text: string) -> int? throws never {
    if (!text) {
        return null;
    }
    let bytes = text.to_utf8();
    let i = 0;
    while (i < bytes.length()) {
        if (bytes[i] < 0x30 || bytes[i] > 0x39) {
            return null;
        }
        i += 1;
    }
    let val = int.parse(text) catch (_) {
        baml.errors.ParseError => return null,
    };
    if (val < 0 || val > 65535) {
        return null;
    }
    val
}

function _parse_host_as_url(input: string) -> string throws MatchPatternError {
    let host: baml.url.Host = baml.url.parse_host(input) catch (e) {
        let ue: baml.url.Error => throw MatchPatternError {
            message: `invalid hostname: ${ue}`,
        },
    };
    match (host) {
        let d: baml.url.Domain => d.to_string(),
        let v4: baml.url.Ipv4 => v4.to_string(),
        let v6: baml.url.Ipv6 => v6.to_string(),
    }
}

function _parse_host(host: string) -> HostPattern throws MatchPatternError {
    if (host == "*") {
        return HostPatternAny {};
    }
    if (host.starts_with("*.")) {
        let domain = host.slice(2, host.length());
        if (!domain || domain.includes("*")) {
            throw MatchPatternError {
                message: `invalid host ${bombadil.render.format_debug_string(host)}`,
            };
        }
        return HostPatternSubdomains {
            domain: _parse_host_as_url(domain),
        };
    }
    if (!host || host.includes("*")) {
        throw MatchPatternError {
            message: `invalid host ${bombadil.render.format_debug_string(
                host,
            )}: a host wildcard must be the whole host, or a leading "*."`,
        };
    }
    HostPatternExact {
        host: _parse_host_as_url(host),
    }
}

function _path_and_query(url: baml.url.Url) -> string throws never {
    match (url.query()) {
        let q: string => `${url.path()}?${q}`,
        null => url.path(),
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/match_pattern.rs)
// ============================================================================

const _SEGMENT_ALPHABET: string = "abc[]*";
const _LITERAL_SEGMENT_ALPHABET: string = "abc[]";

function _test_url(s: string) -> baml.url.Url throws baml.url.Error {
    baml.url.parse(s)
}

function _test_pattern(raw: string) -> MatchPattern throws MatchPatternError {
    MatchPattern.parse(raw)
}

function _test_allows(raw: string, url_str: string) -> bool
    throws MatchPatternError | baml.url.Error
{
    _test_pattern(raw).matches(_test_url(url_str))
}

function _labels_gen(first: string) -> hegel_test.Generator<string> throws never {
    let edge = "ab12點看";
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let label = tc.draw_silent(hegel_test.strings(1, 1, charset = first));
        if (tc.draw_silent(hegel_test.booleans())) {
            let mid = tc.draw_silent(hegel_test.strings(0, 2, charset = "ab12-點看"));
            let end = tc.draw_silent(hegel_test.strings(1, 1, charset = edge));
            `${label}${mid}${end}`
        } else {
            label
        }
    })
}

function _hostnames_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let host = tc.draw_silent(hegel_test.lists(_labels_gen("ab12點看"), 1, 2));
        host.push(tc.draw_silent(_labels_gen("ab")));
        host.join(".")
    })
}

function _segments_gen(alphabet: string) -> hegel_test.Generator<string[]> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string[] {
        let seg = hegel_test.strings(1, 3, charset = alphabet);
        tc.draw_silent(hegel_test.lists(seg, 0, 3))
    })
}

function _ports_gen() -> hegel_test.Generator<int> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> int {
        tc.draw_silent(hegel_test.integers(1024, 65535))
    })
}

function _http_urls_of_gen(alphabet: string) -> hegel_test.Generator<baml.url.Url> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.url.Url {
        let scheme = tc.draw_silent(hegel_test.sampled_from(["http", "https"]));
        let host = tc.draw(_hostnames_gen());
        let port = tc.draw(hegel_test.optional(_ports_gen()));
        let path = tc.draw(_segments_gen(alphabet)).join("/");
        let query = tc.draw(hegel_test.optional(_segments_gen(alphabet)));
        let fragment = tc.draw(hegel_test.optional(_segments_gen(alphabet)));
        let authority = match (port) {
            let p: int => `${host}:${p}`,
            null => host,
        };
        let q_part = match (query) {
            let qs: string[] => `?q=${qs.join("+")}`,
            null => "",
        };
        let f_part = match (fragment) {
            let fs: string[] => `#${fs.join("-")}`,
            null => "",
        };
        baml.url.parse(`${scheme}://${authority}/${path}${q_part}${f_part}`) catch (_) {
            baml.url.Error => throw hegel_test.Rejected {},
        }
    })
}

function _http_urls_gen() -> hegel_test.Generator<baml.url.Url> throws never {
    _http_urls_of_gen(_SEGMENT_ALPHABET)
}

function _file_urls_in_gen(dir_alphabet: string) -> hegel_test.Generator<baml.url.Url>
    throws never
{
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.url.Url {
        let dir = hegel_test.strings(1, 3, charset = dir_alphabet);
        let segs = tc.draw_silent(hegel_test.lists(dir, 0, 2));
        let name = tc.draw_silent(hegel_test.one_of([
            hegel_test.strings(1, 3, charset = _SEGMENT_ALPHABET),
            hegel_test.just("index.html"),
        ]));
        segs.push(name);
        let u = baml.url.parse(`file:///${segs.join("/")}`) catch (_) {
            baml.url.Error => throw hegel_test.Rejected {},
        };
        if let q: string[] = tc.draw(hegel_test.optional(_segments_gen(_SEGMENT_ALPHABET))) {
            u.with_query(`q=${q.join("+")}`)
        } else {
            u
        }
    })
}

function _all_urls_gen() -> hegel_test.Generator<baml.url.Url> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.url.Url {
        tc.draw(
            hegel_test.one_of([_http_urls_gen(), _file_urls_in_gen(_SEGMENT_ALPHABET)]),
        )
    })
}

function _pattern_strings_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let scheme = tc.draw_silent(
            hegel_test.sampled_from(["http", "https", "*", "file", ALL_URLS]),
        );
        if (scheme == ALL_URLS) {
            return ALL_URLS;
        }
        let segs = tc.draw_silent(_segments_gen(_SEGMENT_ALPHABET));
        let suffix = if (tc.draw_silent(hegel_test.booleans())) {
            "*"
        } else {
            ""
        };
        let path = `/${segs.join("/")}${suffix}`;
        if (scheme == "file") {
            return `file://${path}`;
        }
        let raw_host = tc.draw_silent(_hostnames_gen());
        let host = match (tc.draw_silent(hegel_test.sampled_from(["any", "sub", "exact"]))) {
            "any" => "*",
            "sub" => `*.${raw_host}`,
            _ => raw_host,
        };
        let port = match (tc.draw_silent(hegel_test.optional(_ports_gen()))) {
            let p: int => `:${p}`,
            null => "",
        };
        if (tc.draw_silent(hegel_test.booleans())) {
            `${scheme}://${host}${port}`
        } else {
            `${scheme}://${host}${port}${path}`
        }
    })
}

function _match_patterns_gen() -> hegel_test.Generator<MatchPattern> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> MatchPattern {
        let raw = tc.draw_silent(_pattern_strings_gen());
        MatchPattern.parse(raw) catch (e) {
            let me: MatchPatternError => baml.sys.panic(`generated pattern should parse: ${me}`),
        }
    })
}

testset "match_pattern" {
    test "test_spec_examples_match" {
        assert.is_true(
            _test_allows("https://*/*", "https://example.com/foo/bar.html"),
        );
        assert.is_true(!_test_allows("https://*/*", "http://example.com/"));

        assert.is_true(
            _test_allows("https://*/foo*", "https://example.com/foo/bar.html"),
        );
        assert.is_true(_test_allows("https://*/foo*", "https://www.google.com/foo"));
        assert.is_true(!_test_allows("https://*/foo*", "https://example.com/bar"));

        let google = "https://*.google.com/foo*bar";
        assert.is_true(_test_allows(google, "https://www.google.com/foo/baz/bar"));
        assert.is_true(_test_allows(google, "https://docs.google.com/foobar"));
        assert.is_true(!_test_allows(google, "https://www.google.com/foo/baz"));
        assert.is_true(!_test_allows(google, "https://www.googleX.com/foobar"));

        assert.is_true(_test_allows("file:///foo*", "file:///foo/bar.html"));
        assert.is_true(_test_allows("file:///foo*", "file:///foo"));
        assert.is_true(!_test_allows("file:///foo*", "file:///bar"));

        assert.is_true(_test_allows("http://127.0.0.1/*", "http://127.0.0.1/"));
        assert.is_true(
            _test_allows("http://127.0.0.1/*", "http://127.0.0.1/foo/bar.html"),
        );

        assert.is_true(
            _test_allows("http://localhost/*", "http://localhost:8080/foo"),
        );
        assert.is_true(_test_allows("http://localhost/*", "http://localhost/foo"));

        assert.is_true(
            _test_allows("*://mail.google.com/*", "http://mail.google.com/foo"),
        );
        assert.is_true(
            _test_allows("*://mail.google.com/*", "https://mail.google.com/"),
        );
        assert.is_true(
            !_test_allows("*://mail.google.com/*", "ftp://mail.google.com/"),
        );

        assert.is_true(
            _test_allows("https://*/", "https://example.com/foo/bar.html"),
        );
        assert.is_true(
            _test_allows("*://mail.google.com/", "https://mail.google.com/foo"),
        );

        assert.is_true(_test_allows(ALL_URLS, "http://example.com/x"));
        assert.is_true(_test_allows(ALL_URLS, "https://example.com/x"));
        assert.is_true(_test_allows(ALL_URLS, "file:///tmp/index.html"))
    }

    test "test_explicit_ports_match_the_effective_port" {
        assert.is_true(
            _test_allows("http://example.com:80/*", "http://example.com/"),
        );
        assert.is_true(
            _test_allows("https://example.com:443/*", "https://example.com/"),
        );
        assert.is_true(
            !_test_allows("http://example.com:8080/*", "http://example.com/"),
        );
        assert.is_true(
            _test_allows("*://example.com:*/*", "http://example.com:9090/"),
        )
    }

    test "test_from_origin_uses_effective_port" {
        let implicit = MatchPattern.from_origin(_test_url("https://example.com/"));
        assert.equal(implicit, MatchPattern.parse("https://example.com:443/*"));
        assert.is_true(implicit.matches(_test_url("https://example.com/app")));
        assert.is_true(!implicit.matches(_test_url("https://example.com:8443/app")));
        assert.is_true(!implicit.matches(_test_url("http://example.com/app")));

        let explicit = MatchPattern.from_origin(_test_url("http://localhost:3000/"));
        assert.is_true(explicit.matches(_test_url("http://localhost:3000/app")));
        assert.is_true(!explicit.matches(_test_url("http://localhost/app")))
    }

    test "test_patterns_print_canonically" {
        assert.equal(
            _test_pattern("example.com").to_string(),
            "*://example.com/*",
        );
        assert.equal(_test_pattern("file:///").to_string(), "file:///*");
        assert.equal(_test_pattern(ALL_URLS).to_string(), ALL_URLS)
    }

    test "test_unsupported_schemes_are_out_of_bounds" {
        for (let url_str in ["about:blank", "about:srcdoc", "data:text/html,x"]) {
            assert.is_true(!_test_allows(ALL_URLS, url_str));
            assert.is_true(!_test_allows("*://*/*", url_str));
        }
        assert.is_true(true)
    }

    test "test_parse_rejects_malformed_patterns" {
        for (
            let raw in [
                "",
                "*",
                "*/*",
                "https://*foo/bar",
                "https://foo.*.bar/baz",
                "https://*./baz",
                "ftp://example.com/*",
                "file://localhost/foo",
                "https://example.com:abc/*",
                "//example.com/foo",
            ]
        ) {
            let failed = {
                MatchPattern.parse(raw);
                false
            } catch (_) {
                MatchPatternError => true,
            };
            assert.is_true(failed);
        }
        assert.is_true(true)
    }

    test "test_wildcards_at_the_edges" {
        assert.is_true(
            _test_allows("https://example.com/*foo", "https://example.com/a/foo"),
        );
        assert.is_true(
            !_test_allows("https://example.com/*foo", "https://example.com/foot"),
        );
        assert.is_true(
            _test_allows("https://example.com/foo*", "https://example.com/foot"),
        );
        assert.is_true(
            !_test_allows("https://example.com/foo*", "https://example.com/afoo"),
        );
        assert.is_true(
            _test_allows("https://example.com/*foo*", "https://example.com/a/foot"),
        );
        assert.is_true(
            _test_allows("https://example.com/foo", "https://example.com/foo"),
        );
        assert.is_true(
            !_test_allows("https://example.com/foo", "https://example.com/foot"),
        )
    }

    test "test_wildcards_do_not_reuse_an_overlapping_end" {
        assert.is_true(
            !_test_allows("https://example.com/a*a", "https://example.com/a"),
        );
        assert.is_true(
            _test_allows("https://example.com/a*a", "https://example.com/aa"),
        );
        assert.is_true(
            _test_allows("https://example.com/a*a", "https://example.com/aba"),
        )
    }

    test "test_a_file_origin_keeps_its_own_query_string_in_bounds" {
        let origin = _test_url("file:///app/index.html?route=home");
        let pat = MatchPattern.from_origin(origin);
        assert.is_true(pat.matches(origin));
        assert.is_true(pat.matches(_test_url("file:///app/index.html")));
        assert.is_true(pat.matches(_test_url("file:///app/index.html?route=away")));
        assert.is_true(!pat.matches(_test_url("file:///app/index.html.bak")));
        assert.is_true(!pat.matches(_test_url("file:///app/other.html")))
    }

    test "test_origin_patterns_match_their_origin" {
        hegel_test.hegel(
            (tc) -> {
                let origin = tc.draw(_all_urls_gen());
                let from_origin = MatchPattern.from_origin(origin);
                tc.note(`pattern: ${from_origin}`);
                assert.is_true(from_origin.matches(origin));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_http_origin_patterns_round_trip" {
        hegel_test.hegel(
            (tc) -> {
                let origin = tc.draw(_http_urls_gen());
                let from_origin = MatchPattern.from_origin(origin);
                assert.equal(_test_pattern(`${from_origin}`), from_origin);
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_roundtrip_display_parse" {
        hegel_test.hegel(
            (tc) -> {
                let pat = tc.draw(_match_patterns_gen());
                assert.equal(MatchPattern.parse(`${pat}`), pat);
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_pattern_built_from_url_matches_it" {
        hegel_test.hegel(
            (tc) -> {
                let url = tc.draw(_http_urls_gen());
                let port = match (url.port()) {
                    let p: int => `:${p}`,
                    null => "",
                };
                let host = url.host_str() ?? "";
                let raw = `${url.scheme()}://${host}${port}${_path_and_query(url)}`;
                assert.is_true(_test_pattern(raw).matches(url));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_all_urls_matches_every_supported_url" {
        hegel_test.hegel(
            (tc) -> {
                let url = tc.draw(_all_urls_gen());
                assert.is_true(_test_pattern(ALL_URLS).matches(url));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_scheme_patterns_are_honoured" {
        hegel_test.hegel(
            (tc) -> {
                let url = tc.draw(_http_urls_gen());
                let host = url.host_str() ?? "";
                let other_scheme = if (url.scheme() == "http") {
                    "https"
                } else {
                    "http"
                };
                let other = url.with_scheme(other_scheme) catch (_) {
                    baml.url.Error => throw hegel_test.Rejected {},
                };
                let either = _test_pattern(`*://${host}/*`);
                assert.is_true(either.matches(url));
                assert.is_true(either.matches(other));
                let same = _test_pattern(`${url.scheme()}://${host}/*`);
                assert.is_true(same.matches(url));
                assert.is_true(!same.matches(other));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_default_boundary_covers_the_origin_host" {
        hegel_test.hegel(
            (tc) -> {
                let origin = tc.draw(_http_urls_gen());
                let segs = tc.draw(_segments_gen(_SEGMENT_ALPHABET));
                let pat = MatchPattern.from_origin(origin);
                assert.is_true(pat.matches(origin));
                let elsewhere = origin.with_path(`/${segs.join("/")}`).with_query("q=1");
                assert.is_true(pat.matches(elsewhere));
                if let dom: baml.url.Domain = origin.host() {
                    let with_sub = _test_url(`https://sub.${dom}/`);
                    assert.is_true(!pat.matches(with_sub));
                }
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_file_patterns_match_paths" {
        hegel_test.hegel(
            (tc) -> {
                let file_url = tc.draw(_file_urls_in_gen(_LITERAL_SEGMENT_ALPHABET));
                let suffix = tc.draw(hegel_test.strings(1, 3, charset = "abc"));
                let only_this = MatchPattern.from_origin(file_url);
                assert.is_true(only_this.matches(file_url));
                let with_suffix = file_url.with_path(`${file_url.path()}/${suffix}`);
                assert.is_true(!only_this.matches(with_suffix));

                let p = file_url.path();
                let slash = p.last_index_of("/") ?? 0;
                let dir = p.slice(0, slash + 1);
                let whole_dir = _test_pattern(`file://${dir}*`);
                assert.is_true(whole_dir.matches(file_url));
                assert.is_true(whole_dir.matches(_test_url(`${file_url}${suffix}`)));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_host_wildcard_matches_subdomains" {
        hegel_test.hegel(
            (tc) -> {
                let host = tc.draw(_hostnames_gen());
                let name = tc.draw(hegel_test.strings(1, 3, charset = "abc"));
                let wildcard = _test_pattern(`*://*.${host}/*`);
                assert.is_true(wildcard.matches(_test_url(`http://${host}/`)));
                assert.is_true(wildcard.matches(_test_url(`http://${name}.${host}/`)));
                assert.is_true(!wildcard.matches(_test_url(`http://${name}${host}/`)));
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_path_globs_match_suffixes" {
        hegel_test.hegel(
            (tc) -> {
                let http_url = tc.draw(_http_urls_of_gen(_LITERAL_SEGMENT_ALPHABET));
                let suffix = tc.draw(hegel_test.strings(1, 3, charset = "abc[]*?/"));
                let host = http_url.host_str() ?? "";
                let target = _path_and_query(http_url);
                let prefixed = _test_pattern(`*://${host}${target}*`);
                let longer = _test_url(`${http_url.scheme()}://${host}${target}${suffix}`);
                assert.is_true(prefixed.matches(http_url));
                assert.is_true(prefixed.matches(longer));
                if (target != "/") {
                    let exact = _test_pattern(`*://${host}${target}`);
                    assert.is_true(exact.matches(http_url));
                    assert.is_true(!exact.matches(longer));
                }
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_port_patterns" {
        hegel_test.hegel(
            (tc) -> {
                let host = tc.draw(_hostnames_gen());
                let port = tc.draw(_ports_gen());
                let other_port = tc.draw(_ports_gen());
                let http_url = _test_url(`http://${host}:${port}/app`);
                assert.is_true(_test_pattern(`*://${host}/*`).matches(http_url));
                let pinned = _test_pattern(`*://${host}:${port}/*`);
                assert.is_true(pinned.matches(http_url));
                let elsewhere = _test_url(`http://${host}:${other_port}/app`);
                assert.equal(pinned.matches(elsewhere), other_port == port);
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_shorthand_spellings_agree" {
        hegel_test.hegel(
            (tc) -> {
                let url = tc.draw(_http_urls_gen());
                let port = match (url.port()) {
                    let p: int => `:${p}`,
                    null => "",
                };
                let host = url.host_str() ?? "";
                let authority = `${host}${port}`;
                let canonical = _test_pattern(`*://${authority}/*`);
                assert.equal(_test_pattern(authority), canonical);
                assert.equal(_test_pattern(`*://${authority}`), canonical);
                assert.equal(_test_pattern(`*://${authority}/`), canonical);
                assert.is_true(canonical.matches(url));

                assert.equal(_test_pattern(`*.${host}`), _test_pattern(`*://*.${host}/*`));
                assert.equal(
                    _test_pattern(`${authority}/app*`),
                    _test_pattern(`*://${authority}/app*`),
                );
                assert.equal(
                    _test_pattern(`https://${authority}`),
                    _test_pattern(`https://${authority}/*`),
                );
            },
            cases = 50,
        );
        assert.is_true(true)
    }
}
