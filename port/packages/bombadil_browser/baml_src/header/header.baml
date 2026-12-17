// HTTP header values with automatic secret redaction for credential-like names.
// Port of `lib/bombadil-browser/src/header.rs`.

const SECRET_NAME_PARTS: string[] = [
    "auth",
    "bearer",
    "cookie",
    "credential",
    "csrf",
    "jwt",
    "key",
    "passwd",
    "password",
    "secret",
    "session",
    "signature",
    "token",
    "xsrf",
];

class HeaderValuePlain {
    value: string,
}

class HeaderValueSecret {
    secret: stdx.secret.Secret,
}

type HeaderValueKind = HeaderValuePlain | HeaderValueSecret;

/// An HTTP header value that redacts itself in string formatting when its
/// header name looks sensitive.
class HeaderValue {
    kind: HeaderValueKind,

    function new(name: string, value: string) -> HeaderValue throws never {
        if (is_secret_name(name)) {
            HeaderValue {
                kind: HeaderValueSecret {
                    secret: stdx.secret.Secret.from(value),
                },
            }
        } else {
            HeaderValue {
                kind: HeaderValuePlain { value: value },
            }
        }
    }

    function plain(value: string) -> HeaderValue throws never {
        HeaderValue {
            kind: HeaderValuePlain { value: value },
        }
    }

    function secret(secret: stdx.secret.Secret) -> HeaderValue throws never {
        HeaderValue {
            kind: HeaderValueSecret { secret: secret },
        }
    }

    function is_secret(self) -> bool throws never {
        self.kind is HeaderValueSecret
    }

    function expose(self) -> string throws never {
        match (self.kind) {
            let p: HeaderValuePlain => p.value,
            let s: HeaderValueSecret => s.secret.expose(),
        }
    }

    function debug_string(self) -> string throws never {
        match (self.kind) {
            let p: HeaderValuePlain => `Plain(${bombadil.render.format_debug_string(p.value)})`,
            let s: HeaderValueSecret => `Secret(${s.secret})`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            match (self.kind) {
                let p: HeaderValuePlain => p.value,
                let s: HeaderValueSecret => `${s.secret}`,
            }
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.kind == other.kind
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            match (self.kind) {
                let p: HeaderValuePlain => {
                    0.hash(state);
                    p.value.hash(state);
                },
                let s: HeaderValueSecret => {
                    1.hash(state);
                    s.secret.hash(state);
                },
            }
            null
        }
    }
}

/// Deliberately broad: missing one leaks a credential, while a false hit
/// only means retyping a value when reproducing.
function is_secret_name(name: string) -> bool throws never {
    let lower = name.to_lower_case();
    SECRET_NAME_PARTS.some((part) -> { lower.includes(part) })
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/header.rs)
// ============================================================================

const _TOKEN_CHARS: string =
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-.^_`|~";

function _secret_name_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let raw_part = tc.draw(hegel_test.sampled_from(SECRET_NAME_PARTS));
        let part = if (tc.draw(hegel_test.booleans())) {
            raw_part.to_upper_case()
        } else {
            raw_part
        };
        let around = hegel_test.strings(0, 12, charset = _TOKEN_CHARS);
        `${tc.draw(around)}${part}${tc.draw(around)}`
    })
}

/// Can't contain a secret keyword: the first letter of each is excluded.
function _plain_name_gen() -> hegel_test.Generator<string> throws never {
    let chars: string[] = [];
    let i = 0;
    while (i < _TOKEN_CHARS.length()) {
        if let ch: string = _TOKEN_CHARS.at(i) {
            let lower = ch.to_lower_case();
            let starts_secret = SECRET_NAME_PARTS.some((part) -> { part.starts_with(lower) });
            if (!starts_secret) {
                chars.push(ch);
            }
        }
        i += 1;
    }
    let safe_alphabet = chars.join("");
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        tc.draw(hegel_test.strings(0, 16, charset = safe_alphabet))
    })
}

testset "header" {
    test "value_of_secret_name_is_redacted" {
        hegel_test.hegel(
            (tc) -> {
                let value = tc.draw(hegel_test.text());
                let header = HeaderValue.new(tc.draw(_secret_name_gen()), value);
                assert.is_true(header.is_secret());
                assert.equal(header.to_string(), stdx.secret.REDACTED);
                assert.equal(header.debug_string(), `Secret(${stdx.secret.REDACTED})`);
                assert.equal(header.expose(), value);
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "value_of_plain_name_is_displayed" {
        hegel_test.hegel(
            (tc) -> {
                let value = tc.draw(hegel_test.text());
                let header = HeaderValue.new(tc.draw(_plain_name_gen()), value);
                assert.is_true(!header.is_secret());
                assert.equal(header.to_string(), value);
                assert.equal(header.expose(), value);
            },
            cases = 60,
        );
        assert.is_true(true)
    }

    test "common_header_names" {
        for (
            let name in [
                "Authorization",
                "Proxy-Authorization",
                "Cookie",
                "Set-Cookie",
                "X-Api-Key",
                "X-CSRF",
                "X-Hub-Signature",
            ]
        ) {
            assert.is_true(is_secret_name(name));
        }
        for (let name in ["Accept", "X-Flag", "User-Agent", "Keep-Alive", ""]) {
            assert.is_true(!is_secret_name(name));
        }
        assert.is_true(true)
    }
}
