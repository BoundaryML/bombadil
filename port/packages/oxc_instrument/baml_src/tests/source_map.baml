testset "block ids and source maps" {
    test "block ids are pinned and fit in 31 bits" {
        let ids = [
            root.block_id("/app.js", "<top>", 0),
            root.block_id("/app.js", "<top>", 1),
            root.block_id("/app.js", "Store.add", 0),
            root.block_id("/index.html#inline0", "<top>", 0),
        ];
        assert.equal(ids, [1867318743, 1920295287, 1224737941, 1840500283]);
        for (let id in ids) {
            assert.is_true(id >= 0 && id < 2147483648);
        }
    }

    test "source_key normalizes bundler paths and is idempotent" {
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
            let key = root.source_key(pair.0);
            assert.equal(key, pair.1);
            assert.equal(root.source_key(key), key);
        }
    }

    test "source_mapping_url extracts trailing directive" {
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
            assert.equal(root.source_mapping_url(pair.0), pair.1);
        }
    }

    test "locate_source_map resolves remote and inline base64 URLs" {
        let script_url = baml.url.parse("https://example.com/static/app.js?v=1");
        let inputs = [
            "app.js.map",
            "/maps/app.map",
            "https://maps.example.com/app.map",
            "data:application/json;base64,e30=",
            "data:application/json;charset=utf-8;BASE64,e30=",
            "data:application/json,%7B%7D",
            "data:application/json;base64",
            "data:application/json;base64,e30",
        ];
        let results = inputs.map((map_url) -> {
            let located = root.locate_source_map(script_url, map_url) catch (e) {
                let err: root.SourceMapError => {
                    return `error: ${err.message}`;
                },
                let err: baml.url.Error => {
                    return `url_error: ${err}`;
                },
            };
            match (located) {
                let r: root.RemoteSourceMap => `remote ${r.url}`,
                let i: root.InlineSourceMap => `inline ${i.json}`,
            }
        });
        assert.equal(results, [
            "remote https://example.com/static/app.js.map",
            "remote https://example.com/maps/app.map",
            "remote https://maps.example.com/app.map",
            "inline {}",
            "inline {}",
            "error: data URL is not base64",
            "error: malformed data URL",
            "error: Invalid padding",
        ])
    }

    test "SourceMap lookup finds last token at or before column and handles errors" {
        let map_json = root.build_source_map_json(["webpack://app/./src/a.ts"], ["origName"], [
            root.SourceMapToken {
                dst_line: 0,
                dst_col: 4,
                src_line: 10,
                src_col: 0,
                source_id: 0,
                name_id: 0,
            },
            root.SourceMapToken {
                dst_line: 0,
                dst_col: 12,
                src_line: 20,
                src_col: 0,
                source_id: 0,
                name_id: null,
            },
            root.SourceMapToken {
                dst_line: 2,
                dst_col: 0,
                src_line: 30,
                src_col: 0,
                source_id: null,
                name_id: null,
            },
        ]);
        let sm = root.SourceMap.parse(map_json);
        assert.equal(sm.sources_count(), 1);
        assert.is_true(sm.has_names());

        // Before first token on line 1
        assert.equal(sm.lookup(1, 3), null);
        // Exact match on line 1 col 4
        assert.equal(sm.lookup(1, 4), root.OriginalLocation {
            source: "src/a.ts",
            source_index: 0,
            line: 11,
            vendor: false,
        });
        assert.equal(sm.name(1, 4), "origName");
        // Between col 4 and col 12 resolves to col 4 token, but name requires exact col
        assert.equal(sm.lookup(1, 10)?.line, 11);
        assert.equal(sm.name(1, 10), null);
        // At or after col 12 resolves to line 21
        assert.equal(sm.lookup(1, 12)?.line, 21);
        assert.equal(sm.lookup(1, 99)?.line, 21);
        // Empty line 2 and unmapped line 3
        assert.equal(sm.lookup(2, 0), null);
        assert.equal(sm.lookup(3, 0), null);
        // Line 0 (invalid 1-based) and out-of-range line
        assert.equal(sm.lookup(0, 0), null);
        assert.equal(sm.lookup(99, 0), null);

        // Malformed JSON throws SourceMapError cleanly
        let threw = false;
        let _ = root.SourceMap.parse("{not valid json") catch (e) {
            root.SourceMapError => {
                threw = true;
                sm
            },
        };
        assert.is_true(threw)
    }
}
