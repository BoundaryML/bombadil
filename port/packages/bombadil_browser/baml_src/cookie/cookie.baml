// Browser cookie parsing, formatting (with secret redaction), and CDP parameter construction.
// Port of `lib/bombadil-browser/src/cookie.rs`.

/// Error raised when parsing a `--cookie` specification fails.
class CookieParseError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Error raised when converting a `BrowserCookie` into a CDP `CookieParam`.
class CookieParamError {
    message: string,

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

class CookieNamePlain {
    name: string,
}

class CookieNameSecret {
    secret: stdx.secret.Secret,
}

type CookieNameKind = CookieNamePlain | CookieNameSecret;

/// With an empty or `=`-only value, the "name" is probably a value someone
/// passed without a name (like `--cookie dG9rZW4==`), so it's kept secret.
class CookieName {
    kind: CookieNameKind,

    function plain(name: string) -> CookieName throws never {
        CookieName {
            kind: CookieNamePlain { name: name },
        }
    }

    function secret(secret: stdx.secret.Secret) -> CookieName throws never {
        CookieName {
            kind: CookieNameSecret { secret: secret },
        }
    }

    function expose(self) -> string throws never {
        match (self.kind) {
            let p: CookieNamePlain => p.name,
            let s: CookieNameSecret => s.secret.expose(),
        }
    }

    function debug_string(self) -> string throws never {
        match (self.kind) {
            let p: CookieNamePlain => `Plain(${bombadil.render.format_debug_string(p.name)})`,
            let s: CookieNameSecret => `Secret(${s.secret})`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            match (self.kind) {
                let p: CookieNamePlain => p.name,
                let s: CookieNameSecret => `${s.secret}`,
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let p: CookieNamePlain => {
                    0.hash(state);
                    p.name.hash(state);
                },
                let s: CookieNameSecret => {
                    1.hash(state);
                    s.secret.hash(state);
                },
            }
            null
        }
    }
}

class BrowserCookie {
    name: CookieName,
    value: stdx.secret.Secret,
    domain: string?,
    path: string?,
    secure: bool,
    http_only: bool,

    function parse(raw: string) -> BrowserCookie throws CookieParseError {
        let trimmed = raw.trim();
        if (!trimmed) {
            throw CookieParseError {
                message: "cookie must not be empty",
            };
        }

        let segments = trimmed.split(";").map((s) -> { s.trim() });
        let name_value = segments.at(0)
            ?? throw CookieParseError {
                message: "cookie must start with NAME=VALUE",
            };
        let eq_idx = name_value.index_of("=")
            ?? throw CookieParseError {
                message: "cookie must start with NAME=VALUE",
            };
        let name_raw = name_value.slice(0, eq_idx);
        let value_raw = name_value.slice(eq_idx + 1, name_value.length());
        if (!name_raw) {
            throw CookieParseError {
                message: "cookie name must not be empty",
            };
        }

        let value = _unquote(value_raw);
        let cookie_name = if (_all_equals(value)) {
            CookieName.secret(stdx.secret.Secret.from(name_raw))
        } else {
            CookieName.plain(name_raw)
        };

        let cookie = BrowserCookie {
            name: cookie_name,
            value: stdx.secret.Secret.from(value),
            domain: null,
            path: null,
            secure: false,
            http_only: false,
        };

        let i = 1;
        while (i < segments.length()) {
            let segment = segments[i];
            if (segment) {
                _apply_attribute(cookie, segment);
            }
            i += 1;
        }

        cookie
    }

    implements baml.ToString {
        function to_string(self) -> string {
            let parts: string[] = [`${self.name}=${self.value}`];
            if let domain: string = self.domain {
                parts.push(`Domain=${domain}`);
            }
            if (self.http_only) {
                parts.push("HttpOnly");
            }
            if let path: string = self.path {
                parts.push(`Path=${path}`);
            }
            if (self.secure) {
                parts.push("Secure");
            }
            parts.join("; ")
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.name == other.name
                && self.value == other.value
                && self.domain == other.domain
                && self.path == other.path
                && self.secure == other.secure
                && self.http_only == other.http_only
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.name.hash(state);
            self.value.hash(state);
            (self.domain ?? "").hash(state);
            (self.path ?? "").hash(state);
            self.secure.hash(state);
            self.http_only.hash(state);
            null
        }
    }
}

function _apply_attribute(cookie: BrowserCookie, segment: string) -> void throws CookieParseError {
    if let eq: int = segment.index_of("=") {
        let attr = segment.slice(0, eq).trim().to_lower_case();
        let attr_val = segment.slice(eq + 1, segment.length()).trim();
        match (attr) {
            "domain" => {
                cookie.domain = _unquote(attr_val);
            },
            "path" => {
                cookie.path = _unquote(attr_val);
            },
            _ => throw CookieParseError {
                message: _unknown_attribute(attr),
            },
        }
    } else {
        let attr = segment.to_lower_case();
        match (attr) {
            "secure" => {
                cookie.secure = true;
            },
            "httponly" => {
                cookie.http_only = true;
            },
            _ => throw CookieParseError {
                message: _unknown_attribute(attr),
            },
        }
    }
}

/// Only echoes the attribute if it's a real Set-Cookie one. Anything else
/// could be the rest of a secret value containing a `;`.
function _unknown_attribute(attribute: string) -> string throws never {
    let supported = "supported are Domain, Path, Secure and HttpOnly";
    if (attribute is "expires" | "max-age" | "samesite" | "partitioned" | "priority") {
        `unsupported cookie attribute ${bombadil.render.format_debug_string(attribute)}, ${supported}`
    } else {
        `unknown cookie attribute, ${supported}`
    }
}

function _all_equals(s: string) -> bool throws never {
    let bytes = s.to_utf8();
    let i = 0;
    while (i < bytes.length()) {
        if (bytes[i] != 0x3D) {
            return false;
        }
        i += 1;
    }
    true
}

function _unquote(value: string) -> string throws never {
    if (value.length() >= 2 && value.starts_with("\"") && value.ends_with("\"")) {
        value.slice(1, value.length() - 1)
    } else {
        value
    }
}

/// Builds a CDP `network.CookieParam` for setting `cookie` against `origin`.
function build_cookie_param(
    cookie: BrowserCookie,
    origin: baml.url.Url,
) -> cdp_protocol.browser_protocol.network.CookieParam throws CookieParamError {
    if (cookie.domain != null || cookie.path != null) {
        let domain = cookie.domain
            ?? origin.host_str()
            ?? throw CookieParamError {
                message: "origin URL has no host",
            };
        return cdp_protocol.browser_protocol.network.CookieParam {
            name: cookie.name.expose(),
            value: cookie.value.expose(),
            domain: domain,
            path: cookie.path ?? "/",
            secure: cookie.secure || origin.scheme() == "https",
            http_only: if (cookie.http_only) { true } else { null },
        };
    }

    cdp_protocol.browser_protocol.network.CookieParam {
        name: cookie.name.expose(),
        value: cookie.value.expose(),
        url: origin.as_str(),
        secure: if (cookie.secure) { true } else { null },
        http_only: if (cookie.http_only) { true } else { null },
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/cookie.rs)
// ============================================================================

function _cookie_charset(excluded: string) -> string throws never {
    let chars: string[] = [];
    let cp = 0x21;
    while (cp <= 0x7E) {
        let ch = string.from_code_points([cp]) catch (_) {
            baml.errors.InvalidArgument => "",
        };
        if (ch && !excluded.includes(ch)) {
            chars.push(ch);
        }
        cp += 1;
    }
    chars.join("")
}

function _cookie_name_gen() -> hegel_test.Generator<string> throws never {
    let alphabet = _cookie_charset("()<>@,;:\\\"/[]?={}");
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        tc.draw(hegel_test.strings(1, 16, charset = alphabet))
    })
}

function _cookie_value_gen() -> hegel_test.Generator<string> throws never {
    let alphabet = _cookie_charset("\",;\\");
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        tc.draw(hegel_test.strings(0, 16, charset = alphabet))
    })
}

function _sample_url_gen() -> hegel_test.Generator<baml.url.Url> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.url.Url {
        let scheme = tc.draw(hegel_test.sampled_from(["http", "https"]));
        let domain = tc.draw(hegel_test.sampled_from([
            "example.com",
            "app.example.org",
            "localhost",
            "sub.domain.test",
        ]));
        let path_segs = tc.draw(
            hegel_test.lists(hegel_test.strings(1, 6, charset = "abcdef0123"), 0, 3),
        );
        let path = if (path_segs) {
            `/${path_segs.join("/")}`
        } else {
            "/"
        };
        baml.url.parse(`${scheme}://${domain}${path}`) catch (_) {
            baml.url.Error => throw hegel_test.Rejected {},
        }
    })
}

testset "cookie" {
    test "parse_name_value_only" {
        let cookie = BrowserCookie.parse("session=abc");
        assert.equal(cookie.name.expose(), "session");
        assert.equal(cookie.value.expose(), "abc");
        assert.equal(cookie.domain, null);
        assert.equal(cookie.path, null);
        assert.is_true(!cookie.secure);
        assert.is_true(!cookie.http_only)
    }

    test "parse_value_with_equals_sign" {
        let cookie = BrowserCookie.parse("token=a=b=c");
        assert.equal(cookie.name.expose(), "token");
        assert.equal(cookie.value.expose(), "a=b=c")
    }

    test "parse_set_cookie_attributes" {
        let cookie = BrowserCookie.parse(
            "session=abc; Domain=.example.com; Path=/app; Secure; HttpOnly",
        );
        assert.equal(cookie.name.expose(), "session");
        assert.equal(cookie.value.expose(), "abc");
        assert.equal(cookie.domain, ".example.com");
        assert.equal(cookie.path, "/app");
        assert.is_true(cookie.secure);
        assert.is_true(cookie.http_only)
    }

    test "parse_domain_is_case_insensitive" {
        let cookie = BrowserCookie.parse("session=abc; domain=localhost");
        assert.equal(cookie.domain, "localhost")
    }

    test "rejects_unknown_attribute" {
        let err = {
            BrowserCookie.parse("session=abc; Expires=Wed");
            ""
        } catch (e) {
            let ce: CookieParseError => ce.message,
        };
        assert.contains(err, "unsupported cookie attribute \"expires\"")
    }

    test "name_without_a_value_is_secret" {
        let origin = baml.url.parse("https://example.com");
        hegel_test.hegel(
            (tc) -> {
                let name = tc.draw(_cookie_name_gen());
                let value = tc.draw(hegel_test.sampled_from(["", "=", "==", "\"\""]));
                let cookie = BrowserCookie.parse(`${name}=${value}`);
                assert.equal(
                    cookie.to_string(),
                    `${stdx.secret.REDACTED}=${stdx.secret.REDACTED}`,
                );
                assert.equal(
                    cookie.name.debug_string(),
                    `Secret(${stdx.secret.REDACTED})`,
                );
                let param = build_cookie_param(cookie, origin);
                assert.equal(param.name, name);
                assert.equal(param.value, _unquote(value));
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "roundtrip_display_parse" {
        hegel_test.hegel(
            (tc) -> {
                let name = tc.draw(_cookie_name_gen());
                let value = tc.draw(_cookie_value_gen());
                let url = tc.draw(_sample_url_gen());
                let domain = url.domain();
                let http_only = tc.draw(hegel_test.booleans());
                let path = if (url.path() == "/") {
                    null
                } else {
                    url.path()
                };
                let secure = tc.draw(hegel_test.booleans());
                let cookie = BrowserCookie {
                    name: CookieName.plain(name),
                    value: stdx.secret.Secret.from(value),
                    domain: domain,
                    http_only: http_only,
                    path: path,
                    secure: secure,
                };
                let formatted = `${cookie}`;
                let parsed = BrowserCookie.parse(formatted);
                let expected = BrowserCookie {
                    ...cookie,
                    value: stdx.secret.Secret.from(stdx.secret.REDACTED),
                };
                assert.equal(parsed, expected);
            },
            cases = 60,
        );
        assert.is_true(true)
    }
}
