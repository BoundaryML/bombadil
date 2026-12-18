// Source map parsing, lookup, source-key normalization, and sourceMappingURL resolution.
// Delegates native parsing & lookup to `oxc_instrument`.
// Port of `lib/bombadil-browser/src/instrumentation/source_map.rs`.

type SourceMap = oxc_instrument.SourceMap;

type Original = oxc_instrument.OriginalLocation;

type SourceMapError = oxc_instrument.SourceMapError;

type InlineLocation = oxc_instrument.InlineSourceMap;

type RemoteLocation = oxc_instrument.RemoteSourceMap;

type Location = oxc_instrument.SourceMapLocation;

/// Normalize a source map source entry by stripping scheme, authority, and leading `./`, `../`, `/`.
function source_key(source: string) -> string throws never {
    oxc_instrument.source_key(source)
}

/// Extract the last `//# sourceMappingURL=` directive from trailing comment lines of a script.
function source_mapping_url(source_text: string) -> string? throws never {
    oxc_instrument.source_mapping_url(source_text)
}

/// Resolve a `sourceMappingURL` against its script URL into an inline JSON payload or remote URL.
function locate(script_url: baml.url.Url, map_url: string) -> Location
    throws SourceMapError | baml.url.Error
{
    oxc_instrument.locate_source_map(script_url, map_url)
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/instrumentation/source_map.rs)
// ============================================================================

testset "source_map" {
    test "lookup_finds_the_last_token_at_or_before_a_position" {
        hegel_test.hegel<baml.errors.InvalidArgument | oxc_instrument.SourceMapError>(
            (tc) -> {
                let raw_positions = tc.draw(hegel_test.lists(
                    hegel_test.tuples2(hegel_test.integers(0, 4), hegel_test.integers(0, 100000)),
                    0,
                    12,
                ));
                raw_positions.sort_by((a, b) -> {
                    let lc = a.0.cmp(b.0);
                    if (lc != baml.ops.Ordering.Equal) {
                        lc
                    } else {
                        a.1.cmp(b.1)
                    }
                });
                let positions: (int, int)[] = [];
                for (let p in raw_positions) {
                    let prev = positions.at(positions.length() - 1);
                    if (prev == null || prev.0 != p.0 || prev.1 != p.1) {
                        positions.push(p);
                    }
                }

                let sm_tokens: oxc_instrument.SourceMapToken[] = [];
                let expected_tokens: (int, int, int?)[] = [];
                for (let p in positions) {
                    let orig_line = tc.draw(hegel_test.optional(hegel_test.integers(0, 100)));
                    let src_id: int? = match (orig_line) {
                        int => 0,
                        null => null,
                    };
                    sm_tokens.push(oxc_instrument.SourceMapToken {
                        dst_line: p.0,
                        dst_col: p.1,
                        src_line: orig_line ?? 0,
                        src_col: 0,
                        source_id: src_id,
                        name_id: null,
                    });
                    let orig_1based: int? = match (orig_line) {
                        let l: int => l + 1,
                        null => null,
                    };
                    expected_tokens.push((p.0 + 1, p.1, orig_1based));
                }

                let json = oxc_instrument.build_source_map_json(["a.js"], [], sm_tokens);
                let sm = oxc_instrument.SourceMap.parse(json);

                let (let q_line, let q_col) = if (
                    !expected_tokens || tc.draw(hegel_test.booleans())
                ) {
                    (
                        tc.draw(hegel_test.integers(0, 6)),
                        tc.draw(hegel_test.integers(0, 100000)),
                    )
                } else {
                    let picked = tc.draw(hegel_test.sampled_from(expected_tokens));
                    let after = tc.draw(hegel_test.integers(0, 1));
                    (picked.0, picked.1 + after)
                };

                let expected: int? = null;
                let idx = expected_tokens.length() - 1;
                while (idx >= 0) {
                    let t = expected_tokens[idx];
                    if (t.0 == q_line && t.1 <= q_col) {
                        expected = t.2;
                        break;
                    }
                    idx -= 1;
                }
                let found: int? = match (sm.lookup(q_line, q_col)) {
                    let orig: Original => orig.line,
                    null => null,
                };
                assert.equal(found, expected);
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "maps_that_are_not_maps_are_errors_not_panics" {
        hegel_test.hegel<baml.errors.InvalidArgument | baml.json.SerializationError>(
            (tc) -> {
                let mappings = if (tc.draw(hegel_test.booleans())) {
                    tc.draw(hegel_test.text(max_len = 16))
                } else {
                    tc.draw(hegel_test.strings(0, 16, charset = "ACDgkpz+/,;"))
                };
                let ignore_list = tc.draw(hegel_test.lists(hegel_test.integers(0, 1000), 0, 2));
                let payload: baml.json.json = {
                    "version": 3,
                    "sources": ["a.ts"],
                    "names": ["a"],
                    "mappings": mappings,
                    "ignoreList": baml.json.from(ignore_list),
                };
                let sm: SourceMap? = oxc_instrument.SourceMap.parse(
                    baml.json.stringify(payload),
                ) catch (_) {
                    SourceMapError => null,
                };
                if let parsed: SourceMap = sm {
                    let line = tc.draw(hegel_test.integers(0, 100));
                    let col = tc.draw(hegel_test.integers(0, 100));
                    if let orig: Original = parsed.lookup(line, col) {
                        assert.equal(orig.source, "a.ts");
                    }
                    if let name: string = parsed.name(line, col) {
                        assert.equal(name, "a");
                    }
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_source_keys" {
        let cases: (string, string)[] = [
            ("src/app.ts", "src/app.ts"),
            ("./src/app.ts", "src/app.ts"),
            ("../../src/app.ts", "src/app.ts"),
            ("/src/app.ts", "src/app.ts"),
            ("webpack://app/./src/app.ts", "src/app.ts"),
            ("webpack:///src/app.ts", "src/app.ts"),
            ("webpack://_N_E/../src/app.ts", "src/app.ts"),
            ("webpack://my app/src/app.ts", "src/app.ts"),
            (
                "file:///home/user/app/src/app.ts",
                "home/user/app/src/app.ts",
            ),
            ("https://example.com/static/app.ts", "static/app.ts"),
            ("node_modules/a:b/index.js", "node_modules/a:b/index.js"),
            ("webpack://app", ""),
            ("", ""),
        ];
        for (let pair in cases) {
            assert.equal(source_key(pair.0), pair.1);
        }
        assert.is_true(true)
    }

    test "source_keys_are_what_is_left_when_nothing_leads" {
        hegel_test.hegel(
            (tc) -> {
                let source = if (tc.draw(hegel_test.booleans())) {
                    tc.draw(hegel_test.text(max_len = 24))
                } else {
                    tc.draw(hegel_test.strings(0, 24, charset = "ab:/."))
                };
                let key = source_key(source);
                assert.is_true(source.ends_with(key));
                for (let prefix in ["/", "./", "../"]) {
                    assert.is_true(!key.starts_with(prefix));
                }
                assert.equal(source_key(key), key);
            },
            cases = 50,
        );
        assert.is_true(true)
    }

    test "test_source_mapping_urls" {
        let cases: (string, string?)[] = [
            ("x();\n//# sourceMappingURL=app.js.map", "app.js.map"),
            (
                "x();\r\n//# sourceMappingURL=app.js.map\r\n\r\n",
                "app.js.map",
            ),
            (
                "//# sourceMappingURL=a.map\n//# sourceMappingURL=b.map\n",
                "b.map",
            ),
            ("//# sourceMappingURL=a.map\n// a comment\n \t\n", "a.map"),
            ("//# sourceMappingURL=a.map\nx();\n", null),
            ("x(); //# sourceMappingURL=a.map", null),
            ("//# sourceMappingURL=\n", null),
            ("// sourceMappingURL=a.map", null),
            ("", null),
        ];
        for (let pair in cases) {
            assert.equal(source_mapping_url(pair.0), pair.1);
        }
        assert.is_true(true)
    }

    test "base64_data_urls_locate_the_map_inline" {
        let script_url = baml.url.parse("https://example.com/app.js");
        hegel_test
            .hegel<baml.errors.InvalidArgument | oxc_instrument.SourceMapError | baml.url.Error>(
                (tc) -> {
                    let json = tc.draw(hegel_test.text(max_len = 24));
                    let media_type = tc.draw(hegel_test.sampled_from([
                        "",
                        "application/json",
                        "application/json;charset=utf-8",
                    ]));
                    let base64 = tc.draw(hegel_test.sampled_from([";base64", ";BASE64"]));
                    let map_url = `data:${media_type}${base64},${json.to_utf8().to_base64()}`;
                    assert.equal(
                        locate(script_url, map_url),
                        oxc_instrument.InlineSourceMap { json: json },
                    );
                },
                cases = 40,
            );
        assert.is_true(true)
    }

    test "test_locate" {
        let script_url = baml.url.parse("https://example.com/static/app.js?v=1");
        let lines: string[] = [];
        for (
            let map_url in [
                "app.js.map",
                "/maps/app.map",
                "https://maps.example.com/app.map",
                "data:application/json;base64,e30=",
                "data:application/json,%7B%7D",
                "data:application/json;base64",
                "data:application/json;base64,e30",
            ]
        ) {
            let rendered = {
                match (locate(script_url, map_url)) {
                    let r: RemoteLocation => `remote ${r.url}`,
                    let i: InlineLocation => `inline ${i.json}`,
                }
            } catch (e) {
                let se: SourceMapError => `error: ${se}`,
                let ue: baml.url.Error => `error: ${ue}`,
            };
            lines.push(
                `${bombadil.render.format_debug_string(map_url)} => ${rendered}`,
            );
        }
        assert.equal(lines.join("\n"), `
            "app.js.map" => remote https://example.com/static/app.js.map
            "/maps/app.map" => remote https://example.com/maps/app.map
            "https://maps.example.com/app.map" => remote https://maps.example.com/app.map
            "data:application/json;base64,e30=" => inline {}
            "data:application/json,%7B%7D" => error: data URL is not base64
            "data:application/json;base64" => error: malformed data URL
            "data:application/json;base64,e30" => error: Invalid padding
        `)
    }
}
