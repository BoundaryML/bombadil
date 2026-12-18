// Browser URL helpers wrapping `baml.url`.
// Port of `lib/bombadil-browser/src/url.rs`.

type Url = baml.url.Url;

type Host = baml.url.Host;

type Origin = baml.url.Origin;

type UrlParseError = baml.url.Error;

/// Resolves `input` against `context`, matching browser relative-URL resolution.
function parse_browser_url(input: string, context: Url) -> Url throws UrlParseError {
    context.join(input)
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/url.rs + IDNA/origin coverage)
// ============================================================================

testset "url" {
    test "test_parse_browser_url_file_name" {
        let url = parse_browser_url("foo.html", baml.url.parse("https://example.com"));
        assert.equal(url.to_string(), "https://example.com/foo.html")
    }

    test "test_parse_browser_url_absolute_path" {
        let url = parse_browser_url("/foo/bar.html", baml.url.parse("https://example.com"));
        assert.equal(url.to_string(), "https://example.com/foo/bar.html")
    }

    test "test_parse_browser_url_blank_scheme" {
        let url = parse_browser_url(
            "//other.example.com/foo/bar.html",
            baml.url.parse("https://example.com"),
        );
        assert.equal(url.to_string(), "https://other.example.com/foo/bar.html")
    }

    test "test_parse_browser_url_query_and_fragment" {
        let url = parse_browser_url(
            "/foo/bar.html?foo=bar#baz",
            baml.url.parse("https://example.com"),
        );
        assert.equal(
            url.to_string(),
            "https://example.com/foo/bar.html?foo=bar#baz",
        )
    }

    test "test_parse_browser_url_relative" {
        let url = parse_browser_url(
            "../baz.html",
            baml.url.parse("https://example.com/foo/bar/baz/"),
        );
        assert.equal(url.to_string(), "https://example.com/foo/bar/baz.html")
    }

    test "test_parse_browser_url_mailto" {
        let url = parse_browser_url(
            "mailto:me@example.com",
            baml.url.parse("https://example.com"),
        );
        assert.equal(url.to_string(), "mailto:me@example.com")
    }

    test "test_idna_punycode_and_origin" {
        let idn = baml.url.parse("https://點看.example.com:8443/app");
        assert.equal(idn.host_str(), "xn--c1yn36f.example.com");
        let origin = idn.origin();
        assert.is_true(origin.is_tuple());
        assert.equal(origin.scheme(), "https");
        assert.equal(origin.host_str(), "xn--c1yn36f.example.com");
        assert.equal(origin.port(), 8443);

        let opaque = baml.url.parse("about:blank").origin();
        assert.is_true(opaque.is_opaque());
        assert.equal(opaque.to_string(), "null")
    }
}
