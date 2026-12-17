// Tests for `root.inspect_server` (port of all 22 tests in
// `lib/bombadil-cli/src/inspect_server.rs` plus live HTTP/1.1 + SSE tests).

function _end_record_len() -> int throws never {
    let buf = bombadil_trace.ByteBuffer.new();
    bombadil_trace.write_record(buf, bombadil_trace.tag.END, []) catch (_) {
        bombadil_trace.TraceError | baml.errors.Io => baml.sys.panic("write END record failed"),
    };
    buf.to_bytes().length()
}

function _metadata(url: string, format: string) -> string throws never {
    `{"timestamp":0,"action":null,"state":{"url":"${url}","screenshot":"${format}","resources":{"js_heap_used":0,"js_heap_total":0,"dom_nodes":0,"documents":0,"js_event_listeners":0,"layout_objects":0,"timestamp":0.0,"thread_time":0.0,"task_duration":0.0,"script_duration":0.0}},"snapshots":[],"violations":[]}`
}

function _build_trace(states: (string, uint8array?)[]) -> uint8array throws never {
    let buf = bombadil_trace.ByteBuffer.new();
    {
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        for (let pair in states) {
            let meta = pair.0;
            match (pair.1) {
                let payload: uint8array => {
                    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_WITH_PAYLOAD, [
                        meta.to_utf8(),
                    ]);
                    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE_PAYLOAD, [payload]);
                },
                null => {
                    bombadil_trace.write_record(buf, bombadil_trace.tag.STATE, [meta.to_utf8()]);
                },
            }
        }
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
    } catch (_) {
        bombadil_trace.TraceError | baml.errors.Io => baml.sys.panic("build trace failed"),
    };
    buf.to_bytes()
}

function _build_unfinished(states: (string, uint8array?)[]) -> uint8array throws never {
    let full = _build_trace(states);
    full.slice(0, full.length() - _end_record_len())
}

function _u32_le_repeated(index: int, times: int) -> uint8array throws never {
    let b0 = index & 0xff;
    let b1 = (index >> 8) & 0xff;
    let b2 = (index >> 16) & 0xff;
    let b3 = (index >> 24) & 0xff;
    let out: int[] = [];
    let i = 0;
    while (i < times) {
        out.push(b0);
        out.push(b1);
        out.push(b2);
        out.push(b3);
        i += 1;
    }
    uint8array.from_array(out) catch (_) {
        baml.errors.InvalidArgument => baml.sys.panic("u32 bytes"),
    }
}

function _large_trace(path: string) -> uint8array throws baml.errors.Io {
    let arr: int[] = [];
    let i = 0;
    while (i < 20_000) {
        arr.push(7);
        i += 1;
    }
    let image = uint8array.from_array(arr) catch (_) {
        baml.errors.InvalidArgument => baml.sys.panic("image"),
    };
    let states: (string, uint8array?)[] = [];
    let s = 0;
    while (s < 80) {
        states.push((_metadata("u", "jpeg"), image));
        s += 1;
    }
    baml.fs.write_bytes(path, _build_trace(states));
    image
}

function _parse_served(body: uint8array) -> bombadil_schema.browser.BrowserTraceEntry[]
    throws baml.json.ParseError | baml.json.DecodeError
{
    baml.json.decode<bombadil_schema.browser.BrowserTraceEntry[]>(body.to_string())
}

function _screenshot_urls(state: AppState) -> string[]
    throws InspectError | baml.json.ParseError | baml.json.DecodeError
{
    let served = trace_body(state);
    _parse_served(served.body).map((entry) -> { entry.state.screenshot })
}

function _screenshot_at(state: AppState, url: string) -> ScreenshotData? throws InspectError {
    let prefix = "/api/screenshots/";
    if (!url.starts_with(prefix)) {
        baml.sys.panic(`unexpected screenshot url: ${url}`);
    }
    let rest = url.slice(prefix.length(), url.length());
    let slash = rest.index_of("/") ?? baml.sys.panic(`missing slash in ${url}`);
    let generation = rest.slice(0, slash);
    let filename = rest.slice(slash + 1, rest.length());
    binary_screenshot(state, state.trace, generation, filename)
}

function _append_bytes(path: string, data: uint8array) -> void
    throws baml.errors.Io | baml.errors.InvalidArgument
{
    let f = baml.fs.open(path, "a");
    defer {
        f.close() catch (_) {
            baml.errors.Io => {},
        };
    }
    let _ = f.write(data);
    f.flush();
}

function _find_subslice(haystack: uint8array, needle: uint8array) -> int? throws never {
    let hlen = haystack.length();
    let nlen = needle.length();
    let i = 0;
    while (i + nlen <= hlen) {
        if (haystack.slice(i, i + nlen) == needle) {
            return i;
        }
        i += 1;
    }
    null
}

testset "inspect_server" {
    test "serves_screenshots_from_compressed_chunks" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-chunks-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let buf = bombadil_trace.ByteBuffer.new();
        bombadil_trace.write_envelope(buf, bombadil_trace.TraceDriverBrowser {});
        let dummy_ch: baml.sync.Channel<int> = baml.sync.Channel.unbounded();
        dummy_ch.close();
        let chunks = bombadil_trace.chunk.ChunkWriter.new(buf, dummy_ch);
        let now = baml.time.Instant.now();
        let idx = 0;
        while (idx < 70) {
            let entry = _metadata(`https://a/${idx}`, "jpeg").to_utf8();
            chunks.write_state(entry, _u32_le_repeated(idx, 31), now);
            idx += 1;
        }
        chunks.flush();
        bombadil_trace.write_record(buf, bombadil_trace.tag.END, []);
        baml.fs.write_bytes(path, buf.to_bytes());
        let state = AppState.new(path);
        let urls = _screenshot_urls(state);
        assert.equal(urls.length(), 70);
        for (let i in [69, 0, 33, 31, 32]) {
            assert.equal(_screenshot_at(state, urls[i]), ScreenshotData {
                media_type: "image/jpeg",
                data: _u32_le_repeated(i, 31),
            });
        }
        assert.is_true(true)
    }

    test "locates_screenshots_by_their_exact_names" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-names-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(
            path,
            _build_trace([
                (_metadata("u", "jpeg"), b"image"),
                (_metadata("u", "png"), b"png image"),
            ]),
        );
        let state = AppState.new(path);
        // Before the trace was requested.
        assert.equal(
            binary_screenshot(state, path, "1", "0.jpeg"),
            ScreenshotData {
                media_type: "image/jpeg",
                data: b"image",
            },
        );
        assert.equal(_screenshot_urls(state), [
            "/api/screenshots/1/0.jpeg",
            "/api/screenshots/1/1.png",
        ]);
        assert.equal(
            _screenshot_at(state, "/api/screenshots/1/1.png"),
            ScreenshotData {
                media_type: "image/png",
                data: b"png image",
            },
        );
        let invalid_pairs: (string, string)[] = [
            ("1", "0.html"),
            ("1", "00.jpeg"),
            ("1", "+0.jpeg"),
            ("1", "0.jpeg.html"),
            ("1", "2.jpeg"),
            ("1", "0"),
            ("2", "0.jpeg"),
            ("01", "0.jpeg"),
        ];
        for (let pair in invalid_pairs) {
            assert.equal(binary_screenshot(state, path, pair.0, pair.1), null);
        }
        assert.is_true(true)
    }

    test "screenshots_that_cant_be_served_are_not_found" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-notfound-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(
            path,
            _build_trace([
                (_metadata("u", "jpeg"), null),
                (_metadata("u", "html"), b"<script>"),
                (_metadata("u", ""), b"image"),
            ]),
        );
        let state = AppState.new(path);
        assert.equal(_screenshot_urls(state), [
            "/api/screenshots/1/0",
            "/api/screenshots/1/1",
            "/api/screenshots/1/2",
        ]);
        for (let name in ["0", "0.jpeg", "1", "1.html", "2", "2."]) {
            assert.equal(binary_screenshot(state, path, "1", name), null);
        }
        assert.is_true(true)
    }

    test "scans_the_trace_once" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-once-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let image = _large_trace(path);
        let state = AppState.new(path);
        let indices = [0, 1, 2, 3, 4, 5, 6, 7];
        let futures = indices.map((idx) -> {
            spawn {
                binary_screenshot(state, path, "1", `${idx}.jpeg`)
            }
        });
        for (let fut in futures) {
            let shot = await fut;
            assert.equal(shot, ScreenshotData {
                media_type: "image/jpeg",
                data: image,
            });
        }
        assert.equal(_screenshot_urls(state).length(), 80);
        assert.equal(state.scans, 1)
    }

    test "a_cancelled_request_leaves_its_scan_running" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-cancel-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let image = _large_trace(path);
        let state = AppState.new(path);
        let token = baml.spawn.CancelToken.new();
        let cancelled = spawn with token { binary_screenshot(state, path, "1", "0.jpeg") };
        let spins = 0;
        while (baml.sync.atomic(state, () -> int { state.scans }) == 0 && spins < 500) {
            baml.sys.sleep(baml.time.Duration.from_milliseconds(1));
            spins += 1;
        }
        token.cancel();
        let _ = (await cancelled) catch (_) {
            baml.panics.Cancelled => null,
        };
        let indices = [0, 1, 2, 3, 4, 5, 6, 7];
        let futures = indices.map((idx) -> {
            spawn {
                binary_screenshot(state, path, "1", `${idx}.jpeg`)
            }
        });
        for (let fut in futures) {
            let shot = await fut;
            assert.equal(shot, ScreenshotData {
                media_type: "image/jpeg",
                data: image,
            });
        }
        assert.equal(state.scans, 1)
    }

    test "serves_the_states_before_a_bad_record" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-badrec-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let file = _build_trace([
            (_metadata("https://a/", "jpeg"), b"a"),
            (_metadata("https://b/", "jpeg"), b"bad"),
            (_metadata("https://c/", "jpeg"), b"c"),
        ]);
        let offset = _find_subslice(file, b"bad") ?? baml.sys.panic("missing needle");
        file[offset] = 0x78; // 'x'
        baml.fs.write_bytes(path, file);

        let state = AppState.new(path);
        let response = trace_handler(state);
        assert.equal(response.status, 200);
        let err_hdr = response.headers.get(TRACE_ERROR_HEADER) ?? "";
        assert.contains(err_hdr, "trace record 3");
        let served = trace_body(state);
        let entries = _parse_served(served.body);
        assert.equal(entries.length(), 1);
        assert.equal(entries[0].state.url, "https://a/");
        assert.contains(served.error ?? "", "checksum");
        assert.equal(
            _screenshot_at(state, entries[0].state.screenshot),
            ScreenshotData {
                media_type: "image/jpeg",
                data: b"a",
            },
        )
    }

    test "cuts_long_errors_short" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-longerr-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let long = "é".repeat(5_000);
        let bad = _metadata("u", "jpeg").replace(`"timestamp":0,`, `"timestamp":"${long}",`);
        baml.fs.write_bytes(
            path,
            _build_trace([(_metadata("u", "jpeg"), b"a"), (bad, null)]),
        );
        let state = AppState.new(path);
        let served = trace_body(state);
        assert.equal(_parse_served(served.body).length(), 1);
        let err = served.error ?? "";
        assert.is_true(err.starts_with("invalid state 1: "));
        assert.is_true(err.length() <= ERROR_MESSAGE_CHARS_MAX + 1);
        let response = trace_handler(state);
        let header = response.headers.get(TRACE_ERROR_HEADER) ?? "";
        assert.is_true(header.length() < 2_000);
        assert.is_true(_is_valid_header_value(header));
        assert.equal(truncated("short"), "short");
        assert.equal(truncated(`${"é".repeat(250)}`), `${"é".repeat(200)}…`);
        assert.is_true(
            escaped(truncated(`${"é".repeat(250)}`)).ends_with("\\u{e9}\\u{2026}"),
        )
    }

    test "serves_metadata_as_recorded" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-asrec-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let snapshot =
            `{"index":0,"name":"x","value":{"n":1.50,"big":18446744073709551616},"time":0}`;
        let recorded = _metadata("u", "jpeg").replace(
            `"snapshots":[]`,
            `"snapshots":[${snapshot}],"extra":{"n":1.50}`,
        );
        baml.fs.write_bytes(path, _build_trace([(recorded, b"a")]));
        let state = AppState.new(path);
        let served = trace_body(state);
        let body = served.body.to_string();
        assert.equal(
            body,
            `[${recorded.replace(`"screenshot":"jpeg"`, `"screenshot":"/api/screenshots/1/0.jpeg"`)}]`,
        )
    }

    test "ends_the_trace_at_a_state_the_page_cant_read" {
        let good = _metadata("https://a/", "jpeg");
        // Nesting: 124 nested arrays => depth 127 standalone (ok), 128 in [entry] (fail).
        let deep_val = `${"[".repeat(124)}${"]".repeat(124)}`;
        let deep_entry = good.replace(
            `"snapshots":[]`,
            `"snapshots":[{"index":0,"name":"x","value":${deep_val},"time":0}]`,
        );
        let _ok_deep = _parse_and_validate_entry(deep_entry);

        // Deep as read, through the RawValue token.
        let inner100 = `${"[".repeat(100)}${"]".repeat(100)}`;
        let rv_val =
            `${"[".repeat(100)}{"$serde_json::private::RawValue":"${inner100}"}${"]".repeat(100)}`;
        let rv_deep = good.replace(
            `"snapshots":[]`,
            `"snapshots":[{"index":0,"name":"x","value":${rv_val},"time":0}]`,
        );
        check_served(rv_deep);

        // Deep as recorded, through a duplicate key.
        let dup_val = `{"a":${"[".repeat(123)}${"]".repeat(123)},"a":1}`;
        let dup_deep = good.replace(
            `"snapshots":[]`,
            `"snapshots":[{"index":0,"name":"x","value":${dup_val},"time":0}]`,
        );
        let (_, let dup_json) = _parse_and_validate_entry(dup_deep);
        _check_expanded_json_depth(dup_json, 1, _SERDE_JSON_MAX_DEPTH);

        let cases: (string, string)[] = [
            (
                "unknown action",
                good.replace(`"action":null`, `"action":{"Teleport":1}`),
            ),
            (
                "RawValue token",
                good.replace(
                    `"snapshots":[]`,
                    `"snapshots":[{"index":0,"name":"x","value":{"$serde_json::private::RawValue":5},"time":0}]`,
                ),
            ),
            (
                "violation",
                good.replace(`"violations":[]`, `"violations":[{"bogus":1}]`),
            ),
            (
                "snapshot",
                good.replace(`"snapshots":[]`, `"snapshots":[1]`),
            ),
            ("nesting", deep_entry),
            ("deep as read, through the RawValue token", rv_deep),
            ("deep as recorded, through a duplicate key", dup_deep),
        ];

        for (let c in cases) {
            let bad = c.1;
            assert.is_true(bad != good);
            let dir = baml.fs.make_temp_dir("bombadil-insp-cantread-");
            defer {
                baml.fs.remove_dir_all(dir) catch (_) {
                    baml.errors.Io => {},
                };
            }
            let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
            baml.fs.write_bytes(
                path,
                _build_trace([(good, b"a"), (bad, b"b"), (good, b"c")]),
            );
            let state = AppState.new(path);
            let response = trace_handler(state);
            assert.equal(response.status, 200);
            let err_hdr = response.headers.get(TRACE_ERROR_HEADER) ?? "";
            assert.is_true(err_hdr.starts_with("invalid state 1: "));
            assert.is_true(!response.headers.has(TRACE_UNFINISHED_HEADER));
            let served = trace_body(state);
            let entries = _parse_served(served.body);
            assert.equal(entries.length(), 1);
            assert.equal(entries[0].state.url, "https://a/");
        }
        assert.is_true(true)
    }

    test "serves_snapshot_indices_above_u32" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-u64-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let entry = _metadata("u", "jpeg").replace(
            `"snapshots":[]`,
            `"snapshots":[{"index":4294967296,"name":"x","value":1,"time":0}]`,
        );
        baml.fs.write_bytes(path, _build_trace([(entry, b"a")]));
        let served = trace_body(AppState.new(path));
        assert.equal(served.error, null);
        let parsed = _parse_served(served.body);
        assert.equal(parsed[0].snapshots[0].index, 4294967296)
    }

    test "cuts_a_trace_too_large_for_the_page" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-large-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let one: (string, uint8array?) = (_metadata("u", "jpeg"), b"a");
        baml.fs.write_bytes(path, _build_trace([one, one, one]));
        let whole_len = trace_body(AppState.new(path)).body.length();

        let state_fit = AppState.with_body_bytes_max(path, whole_len);
        let resp_fit = trace_handler(state_fit);
        assert.equal(resp_fit.headers.get(TRACE_ERROR_HEADER), null);
        assert.equal(_parse_served(trace_body(state_fit).body).length(), 3);

        let state_cut = AppState.with_body_bytes_max(path, whole_len - 1);
        let resp_cut = trace_handler(state_cut);
        assert.equal(
            resp_cut.headers.get(TRACE_ERROR_HEADER),
            "trace too large for the page; showing the first 2 states",
        );
        let served_cut = trace_body(state_cut);
        assert.is_true(served_cut.body.length() <= whole_len - 1);
        assert.equal(_parse_served(served_cut.body).length(), 2)
    }

    test "cuts_a_trace_too_large_at_the_first_state_that_doesnt_fit" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-firstcut-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let large_url = `https://${"x".repeat(1000)}/`;
        baml.fs.write_bytes(
            path,
            _build_trace([
                (_metadata("u", "jpeg"), b"a"),
                (_metadata(large_url, "jpeg"), b"b"),
                (_metadata("u", "jpeg"), b"c"),
            ]),
        );
        let whole_len = trace_body(AppState.new(path)).body.length();
        let longer = large_url.length() - 1;
        let small = (whole_len - longer - 4) / 3;
        let bytes_max = 2 * small + 3;

        let state = AppState.with_body_bytes_max(path, bytes_max);
        let resp = trace_handler(state);
        assert.equal(
            resp.headers.get(TRACE_ERROR_HEADER),
            "trace too large for the page; showing the first 1 states",
        );
        let entries = _parse_served(trace_body(state).body);
        assert.equal(entries.length(), 1);
        assert.equal(_screenshot_at(state, "/api/screenshots/1/1.jpeg"), null);
        assert.equal(_screenshot_at(state, "/api/screenshots/1/2.jpeg"), null);
        assert.is_true(_screenshot_at(state, entries[0].state.screenshot) != null)
    }

    test "escapes_error_text" {
        assert.equal(
            escaped("a\u{001b}[31m\u{202e}\"\\"),
            "a\\u{1b}[31m\\u{202e}\\\"\\\\",
        )
    }

    test "marks_unfinished_traces" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-unfin-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let finished = _build_trace([(_metadata("u", "jpeg"), b"a")]);
        let unfinished = finished.slice(0, finished.length() - _end_record_len());
        baml.fs.write_bytes(path, unfinished);

        let state = AppState.new(path);
        let resp1 = trace_handler(state);
        assert.equal(resp1.headers.get(TRACE_UNFINISHED_HEADER), "1");
        assert.is_true(!resp1.headers.has(TRACE_ERROR_HEADER));

        baml.fs.write_bytes(path, finished);
        let resp2 = trace_handler(state);
        assert.is_true(!resp2.headers.has(TRACE_UNFINISHED_HEADER))
    }

    test "stamps_a_scan_with_the_file_read" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-stamp-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let one: (string, uint8array?) = (_metadata("u", "jpeg"), b"a");
        baml.fs.write_bytes(path, _build_trace([one]));
        let a_stamp = FileStamp.of_path(path);

        let replacement = baml.path.join([dir, "replacement"]);
        baml.fs.write_bytes(replacement, _build_trace([one, one]));
        baml.fs.rename(replacement, path);
        let b_stamp = FileStamp.of_path(path);

        let result = scan_trace(path, a_stamp, 1, PAGE_BODY_BYTES_MAX);
        assert.is_true(result.is_ok());
        assert.equal(result.stamp, b_stamp);
        assert.is_true(!a_stamp.appended_to(result.stamp))
    }

    test "remembers_a_failure_for_screenshots" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-fail-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, b"not a trace");
        let state = AppState.new(path);
        for (let _ in [0, 1, 2]) {
            let failed = {
                let _ = binary_screenshot(state, path, "1", "0.jpeg");
                false
            } catch (_) {
                InspectError => true,
            };
            assert.is_true(failed);
        }
        assert.equal(state.scans, 1);
        let resp = trace_handler(state);
        assert.equal(resp.status, 500);
        assert.equal(state.scans, 2);

        // Unreadable file permissions test on Unix.
        let unreadable = baml.path.join([dir, "unreadable"]);
        baml.fs.write_bytes(unreadable, b"not a trace");
        let _ = baml.sys.run("chmod", args = ["000", unreadable], capture_output = true) catch (_) {
            baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => null,
        };
        defer {
            let _ = baml.sys
                .run("chmod", args = ["644", unreadable], capture_output = true) catch (_) {
                    baml.errors.Io | baml.errors.Timeout | baml.errors.InvalidArgument => null,
                };
        }
        let can_open = {
            let f = baml.fs.open(unreadable, "r");
            f.close() catch (_) {
                baml.errors.Io => {},
            };
            true
        } catch (_) {
            baml.errors.Io | baml.errors.InvalidArgument => false,
        };
        if (!can_open) {
            let ustate = AppState.new(unreadable);
            for (let _ in [0, 1, 2]) {
                let failed = {
                    let _ = binary_screenshot(ustate, unreadable, "1", "0.jpeg");
                    false
                } catch (_) {
                    InspectError => true,
                };
                assert.is_true(failed);
            }
            assert.equal(ustate.scans, 1);
            let uresp = trace_handler(ustate);
            assert.equal(uresp.status, 500);
            assert.equal(ustate.scans, 2);
        }
        assert.is_true(true)
    }

    test "reloading_reads_a_trace_that_grew" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-grew-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let one: (string, uint8array?) = (_metadata("u", "jpeg"), b"a");
        baml.fs.write_bytes(path, _build_trace([one]));
        let state = AppState.new(path);
        assert.equal(_screenshot_urls(state).length(), 1);
        baml.fs.write_bytes(path, _build_trace([one, one]));
        assert.equal(_screenshot_urls(state), [
            "/api/screenshots/2/0.jpeg",
            "/api/screenshots/2/1.jpeg",
        ])
    }

    test "reads_a_replaced_trace_again" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-repl-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(path, _build_trace([(_metadata("u", "jpeg"), b"old image")]));
        let state = AppState.new(path);
        let old = _screenshot_urls(state)[0];
        assert.equal(_screenshot_at(state, old), ScreenshotData {
            media_type: "image/jpeg",
            data: b"old image",
        });
        let replacement = baml.path.join([dir, "replacement"]);
        baml.fs.write_bytes(
            replacement,
            _build_trace([(_metadata("u", "jpeg"), b"new image")]),
        );
        baml.fs.rename(replacement, path);
        assert.equal(_screenshot_at(state, old), null);
        let new_url = _screenshot_urls(state)[0];
        assert.is_true(new_url != old);
        assert.equal(_screenshot_at(state, new_url), ScreenshotData {
            media_type: "image/jpeg",
            data: b"new image",
        });
        assert.equal(state.scans, 2)
    }

    test "serves_screenshots_of_a_trace_being_written" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-writing-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let first: (string, uint8array?) = (_metadata("u", "jpeg"), b"first");
        let second: (string, uint8array?) = (_metadata("u", "jpeg"), b"second");
        let initial = _build_unfinished([first]);
        baml.fs.write_bytes(path, initial);
        let app = AppState.new(path);
        let urls = _screenshot_urls(app);
        assert.equal(urls, ["/api/screenshots/1/0.jpeg"]);

        let grown = _build_unfinished([first, second]);
        _append_bytes(path, grown.slice(initial.length(), grown.length()));

        for (let _ in [0, 1, 2]) {
            assert.equal(_screenshot_at(app, urls[0]), ScreenshotData {
                media_type: "image/jpeg",
                data: b"first",
            });
        }
        assert.equal(app.scans, 1);
        assert.equal(_screenshot_urls(app), [
            "/api/screenshots/2/0.jpeg",
            "/api/screenshots/2/1.jpeg",
        ]);
        assert.equal(
            _screenshot_at(app, "/api/screenshots/2/1.jpeg"),
            ScreenshotData {
                media_type: "image/jpeg",
                data: b"second",
            },
        );
        assert.equal(app.scans, 2)
    }

    test "reads_a_recreated_trace_again" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-recreate-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let old: (string, uint8array?) = (_metadata("u", "jpeg"), b"old image");
        baml.fs.write_bytes(path, _build_trace([old]));
        let state = AppState.new(path);
        let urls = _screenshot_urls(state);
        baml.fs.remove(path);
        let new_state: (string, uint8array?) = (_metadata("u", "jpeg"), b"NEW image");
        baml.fs.write_bytes(path, _build_trace([new_state, new_state]));
        assert.equal(_screenshot_at(state, urls[0]), null);
        let new_urls = _screenshot_urls(state);
        assert.equal(_screenshot_at(state, new_urls[0]), ScreenshotData {
            media_type: "image/jpeg",
            data: b"NEW image",
        })
    }

    test "keeps_serving_earlier_urls_of_a_trace_being_written" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-earlier-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let first: (string, uint8array?) = (_metadata("u", "jpeg"), b"first");
        let second: (string, uint8array?) = (_metadata("u", "jpeg"), b"second");
        let third: (string, uint8array?) = (_metadata("u", "jpeg"), b"third");

        let init = _build_unfinished([first]);
        baml.fs.write_bytes(path, init);
        let app = AppState.new(path);
        let urls = _screenshot_urls(app);

        let grown = _build_unfinished([first, second]);
        _append_bytes(path, grown.slice(init.length(), grown.length()));
        let reloaded = _screenshot_urls(app);
        assert.equal(app.scans, 2);
        assert.equal(reloaded[0], "/api/screenshots/2/0.jpeg");
        assert.equal(_screenshot_at(app, urls[0]), ScreenshotData {
            media_type: "image/jpeg",
            data: b"first",
        });
        assert.equal(
            _screenshot_at(app, "/api/screenshots/1/1.jpeg"),
            ScreenshotData {
                media_type: "image/jpeg",
                data: b"second",
            },
        );

        let grown_again = _build_unfinished([first, second, third]);
        _append_bytes(
            path,
            grown_again.slice(grown.length(), grown_again.length()),
        );
        let reloaded_again = _screenshot_urls(app);
        assert.equal(app.scans, 3);
        assert.equal(reloaded_again[2], "/api/screenshots/3/2.jpeg");
        assert.equal(_screenshot_at(app, urls[0]), ScreenshotData {
            media_type: "image/jpeg",
            data: b"first",
        });

        let replacement = baml.path.join([dir, "replacement"]);
        baml.fs.write_bytes(replacement, _build_trace([first, second]));
        baml.fs.rename(replacement, path);
        let replaced = _screenshot_urls(app);
        for (let url in [urls[0], reloaded[0], reloaded[1]]) {
            assert.equal(_screenshot_at(app, url), null);
        }
        assert.equal(_screenshot_at(app, replaced[0]), ScreenshotData {
            media_type: "image/jpeg",
            data: b"first",
        })
    }

    test "reads_a_truncated_trace_again" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-trunc-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        let one: (string, uint8array?) = (_metadata("u", "jpeg"), b"image");
        baml.fs.write_bytes(path, _build_trace([one, one]));
        let app = AppState.new(path);
        assert.is_true(_screenshot_at(app, "/api/screenshots/1/1.jpeg") != null);
        baml.fs.write_bytes(path, _build_trace([one]));
        assert.equal(_screenshot_at(app, "/api/screenshots/1/1.jpeg"), null);
        assert.equal(app.scans, 2)
    }

    test "serves_http_endpoints_and_sse_over_tcp" {
        let dir = baml.fs.make_temp_dir("bombadil-insp-tcp-");
        defer {
            baml.fs.remove_dir_all(dir) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([dir, bombadil_trace.TRACE_FILE_NAME]);
        baml.fs.write_bytes(
            path,
            _build_trace([(_metadata("https://example.com/", "jpeg"), b"imgbytes")]),
        );

        let stop = baml.spawn.CancelToken.new();
        let addr_ch = baml.sync.Channel.bounded<string>(1);
        let server = spawn { serve_with_cancel(path, 0, false, stop, addr_ch) };
        defer {
            stop.cancel();
            let _ = (await server) catch (_) {
                InspectError => {},
            };
        }
        let addr = addr_ch.recv();
        let connect_addr = addr.replace("0.0.0.0:", "127.0.0.1:");

        // 1. GET /api/trace
        let trace_resp = _raw_http_get(connect_addr, "/api/trace");
        assert.is_true(trace_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(trace_resp, "application/json");
        assert.contains(trace_resp, "/api/screenshots/1/0.jpeg");

        // 2. GET /api/screenshots/1/0.jpeg
        let shot_resp = _raw_http_get(connect_addr, "/api/screenshots/1/0.jpeg");
        assert.is_true(shot_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(shot_resp, "image/jpeg");
        assert.is_true(shot_resp.ends_with("imgbytes"));

        // 3. GET /api/trace/stream (SSE)
        let sse_resp = _raw_http_get(connect_addr, "/api/trace/stream");
        assert.is_true(sse_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(sse_resp, "text/event-stream");
        assert.contains(sse_resp, "data: {");

        // 4. GET /, /style.css, /inspect.js, /inspect_wasm.mjs (embedded client-side WASM UI)
        let idx_resp = _raw_http_get(connect_addr, "/");
        assert.is_true(idx_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(idx_resp, "text/html");
        assert.contains(
            idx_resp,
            `<script type="module" src="/inspect.js"></script>`,
        );

        let css_resp = _raw_http_get(connect_addr, "/style.css");
        assert.is_true(css_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(css_resp, "text/css");
        assert.contains(css_resp, "--color-heritage-purple");

        let js_resp = _raw_http_get(connect_addr, "/inspect.js");
        assert.is_true(js_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(js_resp, "application/javascript");
        assert.contains(js_resp, "/inspect_wasm.mjs");
        assert.is_true(!js_resp.includes("/api/ui/action"));
        assert.is_true(!js_resp.includes("KEY_NAMES"));

        let wasm_resp = _raw_http_get(connect_addr, "/inspect_wasm.mjs");
        assert.is_true(wasm_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert.contains(wasm_resp, "application/javascript");
        assert.contains(wasm_resp, "export async function instantiate");

        // 5. POST is rejected (all UI runs client-side in WebAssembly)
        let post_resp = _raw_http_request(connect_addr, "POST", "/api/trace", "");
        assert.is_true(post_resp.starts_with("HTTP/1.1 405 Method Not Allowed\r\n"));

        // 6. HEAD /api/trace preserves exact content-length with an empty body
        let head_resp = _raw_http_request(connect_addr, "HEAD", "/api/trace", "");
        assert.is_true(head_resp.starts_with("HTTP/1.1 200 OK\r\n"));
        let sep = head_resp.index_of("\r\n\r\n") ?? baml.sys.panic("missing header sep");
        let head_headers = head_resp.slice(0, sep);
        let head_body = head_resp.slice(sep + 4, head_resp.length());
        assert.equal(head_body, "");
        let get_sep = trace_resp.index_of("\r\n\r\n") ?? baml.sys.panic("missing get sep");
        let expected_len = trace_resp
            .slice(get_sep + 4, trace_resp.length())
            .to_utf8()
            .length();
        assert.is_true(expected_len > 0);
        assert.contains(head_headers, `content-length: ${expected_len}`);
        assert.equal(head_headers.split("content-length:").length(), 2)
    }
}

function _raw_http_get(addr: string, path: string) -> string
    throws baml.errors.Io | baml.errors.Timeout
{
    _raw_http_request(addr, "GET", path, "")
}

function _raw_http_request(addr: string, method: string, path: string, body: string) -> string
    throws baml.errors.Io | baml.errors.Timeout
{
    let conn = baml.net.TcpStream.connect(addr, timeout = baml.time.Duration.from_seconds(5));
    defer {
        conn.close() catch (_) {
            baml.errors.Io => {},
        };
    }
    let body_bytes = body.to_utf8();
    let req = if (body_bytes.length() > 0) {
        `${method} ${path} HTTP/1.1\r\nHost: ${addr}\r\nContent-Type: application/json\r\nContent-Length: ${body_bytes.length()}\r\nConnection: close\r\n\r\n`
            .to_utf8()
            .concat(body_bytes)
    } else {
        `${method} ${path} HTTP/1.1\r\nHost: ${addr}\r\nConnection: close\r\n\r\n`.to_utf8()
    };
    let _ = _write_all(conn, req);
    let chunks: string[] = [];
    while (true) {
        let buf = conn.read(8192);
        let bytes = buf ?? break;
        if (bytes.length() == 0) {
            break;
        }
        chunks.push(bytes.to_string());
    }
    chunks.join("")
}
