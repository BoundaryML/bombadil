// Stable script source identifiers with build-hash masking and collision tracking.
// Port of `lib/bombadil-browser/src/instrumentation/source_id.rs`.

const HASH_LENGTH_MIN: int = 8;

/// A script's identity by origin and path, not content, so coverage IDs
/// survive reloads and new builds.
class SourceId {
    value: string,

    function new(value: string) -> SourceId throws never {
        SourceId { value: value }
    }

    function as_str(self) -> string throws never {
        self.value
    }

    /// Path and query of `url` with build hashes masked:
    /// `/assets/main.3f2a9c1b.js?v=9e8d7c6b` becomes `/assets/main.*.js?v=*`.
    /// The first token of a file name is kept, as `3f2a9c1b.js` has no other
    /// name. Scripts from another origin than `origin` get a `host[:port]`
    /// prefix: `cdn.example.com/lib/x.js`.
    function from_url(url: baml.url.Url, origin: baml.url.Url) -> SourceId throws never {
        let path = url.path();
        let split_pos = match (path.last_index_of("/")) {
            let idx: int => idx + 1,
            null => 0,
        };
        let directory = path.slice(0, split_pos);
        let file = path.slice(split_pos, path.length());
        let parts: string[] = [
            _key_with_host(url, origin),
            directory,
            _mask_tokens(file, false),
        ];

        if let query: string = url.query() {
            let sep = "?";
            for (let param in query.split("&")) {
                parts.push(sep);
                sep = "&";
                if let eq: int = param.index_of("=") {
                    if (eq > 0) {
                        parts.push(param.slice(0, eq));
                        parts.push("=");
                        parts.push(_mask_tokens(param.slice(eq + 1, param.length()), true));
                        continue;
                    }
                }
                parts.push(param);
            }
        }
        SourceId {
            value: parts.join(""),
        }
    }

    /// Like `SourceId.from_url`, without masking.
    function exact(url: baml.url.Url, origin: baml.url.Url) -> SourceId throws never {
        let host = _key_with_host(url, origin);
        let query_suffix = match (url.query()) {
            let q: string => `?${q}`,
            null => "",
        };
        SourceId {
            value: `${host}${url.path()}${query_suffix}`,
        }
    }

    function inline(self, index: int) -> SourceId throws never {
        SourceId {
            value: `${self.value}#inline${index}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.value
        }
    }

    implements baml.ops.Equals {
        function eq(self, other: Self) -> bool {
            self.value == other.value
        }

        function hash(self, state: baml.hash.Hasher) -> null {
            self.value.hash(state);
            null
        }
    }

    implements baml.ops.Compare {
        function cmp(self, other: Self) -> baml.ops.Ordering {
            self.value.cmp(other.value)
        }
    }
}

/// `host[:port]` for other origins, empty for `origin`. Paths start with
/// `/`, so the two never collide.
function _key_with_host(url: baml.url.Url, origin: baml.url.Url) -> string throws never {
    let same_origin = url.scheme() == origin.scheme()
        && url.host() == origin.host()
        && url.port() == origin.port();
    if (same_origin) {
        return "";
    }
    let host = url.host_str() ?? return "";
    match (url.port()) {
        let port: int => `${host}:${port}`,
        null => host,
    }
}

function _is_token_delimiter(cp: int) -> bool throws never {
    cp is 0x2E | 0x2D | 0x5F // '.', '-', '_'
}

/// Returns `text` with build hashes replaced by `*`. Unless `named`, the
/// first non-empty token is kept as the name.
function _mask_tokens(text: string, initial_named: bool) -> string throws never {
    let named = initial_named;
    let parts: string[] = [];
    let start = 0;
    let i = 0;
    let n = text.length();

    while (i < n) {
        let cp = text.code_point_at(i) ?? 0;
        if (_is_token_delimiter(cp)) {
            let token = text.slice(start, i);
            let delim = text.slice(i, i + 1);
            if (named && _is_build_hash(token)) {
                parts.push("*");
                parts.push(delim);
            } else {
                parts.push(token);
                parts.push(delim);
                if (token) {
                    named = true;
                }
            }
            start = i + 1;
        }
        i += 1;
    }

    if (start < n) {
        let token = text.slice(start, n);
        if (named && _is_build_hash(token)) {
            parts.push("*");
        } else {
            parts.push(token);
        }
    }
    parts.join("")
}

/// At least 8 hex characters with both a digit and a letter (webpack,
/// Parcel). Excludes dates (`20240115`) and words (`deadbeef`).
function _is_build_hash(token: string) -> bool throws never {
    let bytes = token.to_utf8();
    if (bytes.length() < HASH_LENGTH_MIN) {
        return false;
    }
    let has_digit = false;
    let has_alpha = false;
    let i = 0;
    while (i < bytes.length()) {
        let b = bytes[i];
        if (b >= 0x30 && b <= 0x39) {
            has_digit = true;
        } else if ((b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)) {
            has_alpha = true;
        } else {
            return false;
        }
        i += 1;
    }
    has_digit && has_alpha
}

/// Keeps masked IDs unique per URL. esbuild's `chunk-<hash>.js` files
/// would otherwise all share one.
class SourceIds {
    urls: map<string, SourceId>,

    function new() -> SourceIds throws never {
        SourceIds { urls: {} }
    }

    /// `masked`, or `exact` if another URL already owns `masked`.
    function claim(self, masked: SourceId, exact: SourceId) -> SourceId throws never {
        if let existing: SourceId = self.urls.get(masked.value) {
            if (existing == exact) {
                masked
            } else {
                exact
            }
        } else {
            self.urls.set(masked.value, exact);
            masked
        }
    }
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/instrumentation/source_id.rs)
// ============================================================================

const _LOWER: string = "abcdefghijklmnopqrstuvwxyz";
const _UPPER: string = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
const _LETTERS: string = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
const _DIGITS: string = "0123456789";
const _ALPHANUMERIC: string = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
const _HEX: string = "0123456789abcdefABCDEF";
const _HEX_LETTERS: string = "abcdefABCDEF";
const _NOT_HEX: string = "ghijklmnopqrstuvwxyzGHIJKLMNOPQRSTUVWXYZ~";
const _DELIMS: string[] = [".", "-", "_"];
const _HOSTS: string[] = ["localhost", "example.com", "cafe.beef", "[::1]"];

class _TestAuthority {
    host: int,
    port: int?,

    implements baml.ToString {
        function to_string(self) -> string {
            let h = _HOSTS[self.host];
            match (self.port) {
                let p: int => `${h}:${p}`,
                null => h,
            }
        }
    }
}

class _TestName {
    name: string,
    tokens: (string, string?)[],

    function fill(
        self,
        hash_fn: () -> string throws hegel_test.Rejected | baml.errors.InvalidArgument,
    ) -> string throws hegel_test.Rejected | baml.errors.InvalidArgument {
        let parts: string[] = [self.name];
        for (let pair in self.tokens) {
            parts.push(pair.0);
            match (pair.1) {
                let word: string => parts.push(word),
                null => parts.push(hash_fn()),
            };
        }
        parts.join("")
    }

    function words_only(self, tc: hegel_test.TestCase) -> _TestName
        throws hegel_test.Rejected | baml.errors.InvalidArgument
    {
        let filled = self.tokens.map((pair) -> {
            let tok: string? = pair.1 ?? tc.draw_silent(_words_gen());
            (pair.0, tok)
        });
        _TestName {
            name: self.name,
            tokens: filled,
        }
    }
}

class _TestShape {
    directory: string,
    file: _TestName,
    query: _TestName[]?,

    function fill(
        self,
        hash_fn: () -> string throws hegel_test.Rejected | baml.errors.InvalidArgument,
    ) -> string throws hegel_test.Rejected | baml.errors.InvalidArgument {
        let base = `${self.directory}${self.file.fill(hash_fn)}`;
        let q = self.query ?? return base;
        let params = q.map((p) -> { p.fill(hash_fn) });
        `${base}?${params.join("&")}`
    }

    function words_only(self, tc: hegel_test.TestCase) -> _TestShape
        throws hegel_test.Rejected | baml.errors.InvalidArgument
    {
        let q: _TestName[]? = match (self.query) {
            let params: _TestName[] => params.map((p) -> { p.words_only(tc) }),
            null => null,
        };
        _TestShape {
            directory: self.directory,
            file: self.file.words_only(tc),
            query: q,
        }
    }
}

function _sid_ports_gen() -> hegel_test.Generator<int> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> int {
        let port = tc.draw_silent(hegel_test.integers(1, 65533));
        if (port >= 80) {
            port += 1;
        }
        if (port >= 443) {
            port += 1;
        }
        port
    })
}

function _authorities_gen() -> hegel_test.Generator<_TestAuthority> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> _TestAuthority {
        _TestAuthority {
            host: tc.draw_silent(hegel_test.integers(0, _HOSTS.length() - 1)),
            port: tc.draw_silent(hegel_test.optional(_sid_ports_gen())),
        }
    })
}

function _authority_other_than(tc: hegel_test.TestCase, other: _TestAuthority) -> _TestAuthority
    throws hegel_test.Rejected | baml.errors.InvalidArgument
{
    let offset = tc.draw_silent(hegel_test.integers(0, _HOSTS.length() - 1));
    let host = (other.host + offset) % _HOSTS.length();
    let port = tc.draw_silent(hegel_test.optional(_sid_ports_gen()));
    if (host != other.host || port != other.port) {
        return _TestAuthority {
            host: host,
            port: port,
        };
    }
    let flipped_port: int? = match (port) {
        int => null,
        null => tc.draw_silent(_sid_ports_gen()),
    };
    _TestAuthority {
        host: host,
        port: flipped_port,
    }
}

function _schemes_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        tc.draw_silent(hegel_test.sampled_from(["http", "https"]))
    })
}

function _origins_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        `${tc.draw_silent(_schemes_gen())}://${tc.draw_silent(_authorities_gen())}`
    })
}

function _fragments_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        match (
            tc.draw_silent(hegel_test.optional(
                hegel_test.strings(0, 12, charset = "abcdef0123456789xyz=&/"),
            ))
        ) {
            let f: string => `#${f}`,
            null => "",
        }
    })
}

function _token_with(
    tc: hegel_test.TestCase,
    alphabet: string,
    length: int,
    required: string[],
) -> string throws hegel_test.Rejected | baml.errors.InvalidArgument {
    let free = length - required.length();
    let base = tc.draw_silent(hegel_test.strings(free, free, charset = alphabet));
    let chars: string[] = [];
    let i = 0;
    while (i < base.length()) {
        if let ch: string = base.at(i) {
            chars.push(ch);
        }
        i += 1;
    }
    for (let req in required) {
        let pick_idx = tc.draw_silent(hegel_test.integers(0, req.length() - 1));
        let ch = req.at(pick_idx) ?? "a";
        let pos = tc.draw_silent(hegel_test.integers(0, chars.length()));
        let next: string[] = [
            ...chars.slice(0, pos),
            ch,
            ...chars.slice(pos, chars.length()),
        ];
        chars = next;
    }
    chars.join("")
}

function _hashes_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let length = tc.draw_silent(hegel_test.integers(8, 24));
        _token_with(tc, _HEX, length, [_HEX_LETTERS, _DIGITS])
    })
}

function _words_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        match (tc.draw_silent(hegel_test.integers(0, 7))) {
            0 => _token_with(tc, _LOWER, tc.draw_silent(hegel_test.integers(1, 16)), []),
            1 => _token_with(tc, _UPPER, tc.draw_silent(hegel_test.integers(1, 16)), []),
            2 => _token_with(tc, _LETTERS, tc.draw_silent(hegel_test.integers(2, 16)), [
                _LOWER,
                _UPPER,
            ]),
            3 => _token_with(tc, _DIGITS, tc.draw_silent(hegel_test.integers(1, 16)), []),
            4 => _token_with(
                tc,
                _HEX_LETTERS,
                tc.draw_silent(hegel_test.integers(1, 16)),
                [],
            ),
            5 => _token_with(tc, _HEX, tc.draw_silent(hegel_test.integers(2, 7)), [
                _HEX_LETTERS,
                _DIGITS,
            ]),
            6 => _token_with(tc, _ALPHANUMERIC, 8, [_NOT_HEX]),
            _ => _token_with(
                tc,
                _ALPHANUMERIC,
                tc.draw_silent(hegel_test.integers(1, 16)),
                [_NOT_HEX],
            ),
        }
    })
}

function _tokens_gen() -> hegel_test.Generator<(string, string?)[]> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> (string, string?)[] {
        let count = tc.draw_silent(hegel_test.integers(0, 4));
        let out: (string, string?)[] = [];
        let i = 0;
        while (i < count) {
            let tok: string? = match (tc.draw_silent(hegel_test.integers(0, 4))) {
                0 => "",
                1 | 2 => tc.draw_silent(_words_gen()),
                _ => null,
            };
            let delim = tc.draw_silent(hegel_test.sampled_from(_DELIMS));
            out.push((delim, tok));
            i += 1;
        }
        out
    })
}

function _files_gen() -> hegel_test.Generator<_TestName> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> _TestName {
        _TestName {
            name: tc.draw_silent(_words_gen()),
            tokens: tc.draw_silent(_tokens_gen()),
        }
    })
}

function _params_gen() -> hegel_test.Generator<_TestName> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> _TestName {
        let val: string? = if (tc.draw_silent(hegel_test.booleans())) {
            tc.draw_silent(_words_gen())
        } else {
            null
        };
        let toks: (string, string?)[] = [("=", val), ...tc.draw_silent(_tokens_gen())];
        _TestName {
            name: tc.draw_silent(_words_gen()),
            tokens: toks,
        }
    })
}

function _directories_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        let count = tc.draw_silent(hegel_test.integers(0, 3));
        let parts: string[] = ["/"];
        let i = 0;
        while (i < count) {
            parts.push(tc.draw_silent(_hashes_gen()));
            let f = tc.draw_silent(_files_gen());
            parts.push(f.fill(() -> { tc.draw_silent(_hashes_gen()) }));
            parts.push("/");
            i += 1;
        }
        parts.join("")
    })
}

function _shapes_gen() -> hegel_test.Generator<_TestShape> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> _TestShape {
        _TestShape {
            directory: tc.draw_silent(_directories_gen()),
            file: tc.draw_silent(_files_gen()),
            query: tc.draw_silent(hegel_test.optional(hegel_test.lists(_params_gen(), 1, 3))),
        }
    })
}

function _sid_url(origin: string, path: string) -> baml.url.Url throws baml.url.Error {
    baml.url.parse(`${origin}${path}`)
}

function _same_origin_id(origin: string, path: string) -> SourceId throws baml.url.Error {
    SourceId.from_url(_sid_url(origin, path), _sid_url(origin, "/"))
}

function _loads(tc: hegel_test.TestCase) -> (baml.url.Url, baml.url.Url[])
    throws hegel_test.Rejected | baml.errors.InvalidArgument | baml.url.Error
{
    let scheme = tc.draw(_schemes_gen());
    let tested = tc.draw(_authorities_gen());
    let other = _authority_other_than(tc, tested);
    let origins = [`${scheme}://${tested}`, `${scheme}://${other}`];
    let shapes = tc.draw(hegel_test.lists(_shapes_gen(), 1, 3));
    let pool = tc.draw(hegel_test.lists(_hashes_gen(), 1, 3));
    let count = tc.draw(hegel_test.integers(1, 8));
    let urls: baml.url.Url[] = [];
    let i = 0;
    while (i < count) {
        let org = tc.draw_silent(hegel_test.sampled_from(origins));
        let sh = tc.draw_silent(hegel_test.sampled_from(shapes));
        let path = sh.fill(() -> { tc.draw_silent(hegel_test.sampled_from(pool)) });
        urls.push(_sid_url(org, path));
        i += 1;
    }
    (_sid_url(origins[0], "/"), urls)
}

testset "source_id" {
    test "from_url_ignores_fragment_and_the_origin_under_test" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let first = `${path}${tc.draw(_fragments_gen())}`;
                let second = `${path}${tc.draw(_fragments_gen())}`;
                assert.equal(
                    _same_origin_id(tc.draw(_origins_gen()), first),
                    _same_origin_id(tc.draw(_origins_gen()), second),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_puts_the_host_of_another_origin_first" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let scheme = tc.draw(_schemes_gen());
                let tested_auth = tc.draw(_authorities_gen());
                let other = _authority_other_than(tc, tested_auth);
                let tested = `${scheme}://${tested_auth}`;
                let script = _sid_url(`${tc.draw(_schemes_gen())}://${other}`, path);
                assert.equal(
                    SourceId.from_url(script, _sid_url(tested, "/")).value,
                    `${other}${_same_origin_id(tested, path).value}`,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_puts_the_host_of_another_scheme_first" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let authority = tc.draw(_authorities_gen());
                let flip = tc.draw(hegel_test.booleans());
                let tested_scheme = if (flip) { "http" } else { "https" };
                let other_scheme = if (flip) { "https" } else { "http" };
                let tested = `${tested_scheme}://${authority}`;
                let script = _sid_url(`${other_scheme}://${authority}`, path);
                assert.equal(
                    SourceId.from_url(script, _sid_url(tested, "/")).value,
                    `${authority}${_same_origin_id(tested, path).value}`,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_keeps_origins_apart" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let scheme = tc.draw(_schemes_gen());
                let first = tc.draw(_authorities_gen());
                let second = _authority_other_than(tc, first);
                let tested = _sid_url(`${scheme}://${tc.draw(_authorities_gen())}`, "/");
                let k1 = SourceId.from_url(_sid_url(`${scheme}://${first}`, path), tested);
                let k2 = SourceId.from_url(_sid_url(`${scheme}://${second}`, path), tested);
                assert.is_true(k1 != k2);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_takes_the_origin_of_the_url_under_test_only" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let script = _sid_url(tc.draw(_origins_gen()), path);
                let scheme = tc.draw(_schemes_gen());
                let authority = tc.draw(_authorities_gen());
                let page = `${shape.fill(() -> { tc.draw(_hashes_gen()) })}${tc.draw(
                    _fragments_gen(),
                )}`;
                assert.equal(
                    SourceId.from_url(script, _sid_url(`${scheme}://user@${authority}`, page)),
                    SourceId.from_url(script, _sid_url(`${scheme}://${authority}`, "/")),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_takes_a_default_port_for_none" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let pair = tc.draw(hegel_test.sampled_from([("http", 80), ("https", 443)]));
                let scheme = pair.0;
                let port = pair.1;
                let authority = _TestAuthority {
                    host: tc.draw(hegel_test.integers(0, _HOSTS.length() - 1)),
                    port: null,
                };
                let without = `${scheme}://${authority}`;
                let with_port = `${scheme}://${authority}:${port}`;
                let key = _same_origin_id(without, path);
                assert.equal(
                    SourceId.from_url(_sid_url(with_port, path), _sid_url(without, "/")),
                    key,
                );
                assert.equal(
                    SourceId.from_url(_sid_url(without, path), _sid_url(with_port, "/")),
                    key,
                );
                let tested = _sid_url(`${scheme}://${_authority_other_than(tc, authority)}`, "/");
                assert.equal(
                    SourceId.from_url(_sid_url(with_port, path), tested),
                    SourceId.from_url(_sid_url(without, path), tested),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_keeps_the_default_port_of_another_scheme" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let path = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let flip = tc.draw(hegel_test.booleans());
                let scheme = if (flip) { "http" } else { "https" };
                let port = if (flip) { 443 } else { 80 };
                let host = tc.draw(hegel_test.sampled_from(_HOSTS));
                let tested = `${scheme}://${host}`;
                let script = _sid_url(`${scheme}://${host}:${port}`, path);
                assert.equal(
                    SourceId.from_url(script, _sid_url(tested, "/")).value,
                    `${host}:${port}${_same_origin_id(tested, path).value}`,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_masks_hashes_after_a_name" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let origin = tc.draw(_origins_gen());
                let first = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let second = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let masked = shape.fill(() -> { "*" });
                let key = _same_origin_id(origin, first);
                assert.equal(key.value, masked);
                assert.equal(key, _same_origin_id(origin, second));
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_keeps_what_is_not_a_hash" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen()).words_only(tc);
                let path = shape.fill(() -> { baml.sys.panic("unreachable") });
                assert.equal(_same_origin_id(tc.draw(_origins_gen()), path).value, path);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_keeps_files_of_different_names_apart" {
        hegel_test.hegel(
            (tc) -> {
                let draw_name = () -> string {
                    if (tc.draw(hegel_test.booleans())) {
                        tc.draw(_hashes_gen())
                    } else {
                        tc.draw(_words_gen())
                    }
                };
                let first_name = draw_name();
                let second_name = draw_name();
                tc.assume(first_name != second_name);
                let dir = tc.draw(_directories_gen());
                let origin = tc.draw(_origins_gen());
                let make_path = (n: string) -> string {
                    let f = _TestName {
                        name: n,
                        tokens: tc.draw(_tokens_gen()),
                    };
                    `${dir}${f.fill(() -> { tc.draw(_hashes_gen()) })}`
                };
                assert.is_true(
                    _same_origin_id(origin, make_path(first_name))
                        != _same_origin_id(origin, make_path(second_name)),
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "from_url_keeps_a_hash_that_is_the_name" {
        hegel_test.hegel(
            (tc) -> {
                let leading = tc
                    .draw(hegel_test.lists(hegel_test.sampled_from(_DELIMS), 0, 2))
                    .join("");
                let file = _TestName {
                    name: `${leading}${tc.draw(_hashes_gen())}`,
                    tokens: tc.draw(_tokens_gen()),
                }
                .words_only(tc);
                let path = `${tc.draw(_directories_gen())}${file.fill(() -> {
                    baml.sys.panic("unreachable")
                })}`;
                if let d: string = tc.draw(
                    hegel_test.optional(hegel_test.sampled_from(["", "="])),
                ) {
                    path = `${path}?${d}${tc.draw(_hashes_gen())}`;
                }
                assert.equal(_same_origin_id(tc.draw(_origins_gen()), path).value, path);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "registry_gives_each_url_one_id_of_its_own" {
        hegel_test.hegel(
            (tc) -> {
                let (let origin, let loads) = _loads(tc);
                let registry = BlockRegistry.default();
                let ids: map<string, SourceId> = {};
                let urls: map<string, string> = {};
                for (let u in loads) {
                    let id = registry.source_id(u, origin);
                    let u_str = u.as_str();
                    if let prev_url: string = urls.get(id.value) {
                        assert.equal(prev_url, u_str);
                    } else {
                        urls.set(id.value, u_str);
                    }
                    if let prev_id: SourceId = ids.get(u_str) {
                        assert.equal(prev_id, id);
                    } else {
                        ids.set(u_str, id);
                    }
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "registry_masks_the_first_url_of_each_masked_id" {
        hegel_test.hegel(
            (tc) -> {
                let (let origin, let loads) = _loads(tc);
                let registry = BlockRegistry.default();
                let seen: map<string, bool> = {};
                for (let u in loads) {
                    let masked = SourceId.from_url(u, origin);
                    if (!seen.has(masked.value)) {
                        assert.equal(registry.source_id(u, origin), masked);
                        seen.set(masked.value, true);
                    } else {
                        registry.source_id(u, origin);
                    }
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "inline_ids_are_not_url_ids" {
        hegel_test.hegel(
            (tc) -> {
                let shape = tc.draw(_shapes_gen());
                let origin = tc.draw(_origins_gen());
                let page = shape.fill(() -> { tc.draw(_hashes_gen()) });
                let index = tc.draw(hegel_test.integers(0, 10000));
                let inline = _same_origin_id(origin, page).inline(index);
                assert.is_true(_same_origin_id(origin, inline.value) != inline);
            },
            cases = 40,
        );
        assert.is_true(true)
    }
}
