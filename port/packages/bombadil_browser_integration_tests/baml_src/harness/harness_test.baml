// Unit tests for the integration test harness: Semaphore, DualTestServer routes
// (static files, 307 directory redirect, download, delay, redirect, secret auth,
// SSE streaming, WebSocket conversation), and chrome_variant.

testset "harness" {
    test "semaphore_limits_concurrency" {
        let sem = root.Semaphore.new(2);
        let active = bombadil.driver.AtomicInt.new(0);
        let peak = bombadil.driver.AtomicInt.new(0);

        let tasks = [1, 2, 3, 4, 5].map((_) -> {
            spawn {
                let guard = sem.acquire();
                defer {
                    guard.release();
                }
                let now_active = active.fetch_add(1) + 1;
                let cur_peak = peak.load();
                if (now_active > cur_peak) {
                    peak.store(now_active);
                }
                baml.sys.sleep(baml.time.Duration.from_milliseconds(30n));
                active.fetch_add(-1);
            }
        });
        await baml.future.all(tasks);
        assert.is_true(peak.load() <= 2);
        assert.equal(active.load(), 0)
    }

    test "http_server_static_files_and_directory_redirect" {
        let server = DualTestServer.start(fixtures_root());
        defer {
            server.stop();
        }
        // Directory without trailing slash redirects with 307 to trailing slash.
        let conn = baml.net.TcpStream.connect(`127.0.0.1:${server.port}`);
        defer {
            conn.close() catch (_) {
                baml.errors.Io => {},
            };
        }
        conn.write(
            "GET /console-error HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n",
        );
        let raw = conn.read(4096) ?? b"";
        let resp_text = string.from_utf8(raw).to_lower_case();
        assert.contains(resp_text, "307 temporary redirect");
        assert.contains(resp_text, "location: /console-error/");

        // Directory with trailing slash serves index.html on both primary and secondary ports.
        let r1 = baml.http.fetch(`http://127.0.0.1:${server.port}/console-error/`);
        assert.equal(r1.status_code, 200);
        assert.contains(r1.text(), "<html");

        let r2 = baml.http.fetch(`http://127.0.0.1:${server.port + 1}/source-map/app.js`);
        assert.equal(r2.status_code, 200);
        assert.contains(r2.text(), "function label");

        // Missing file returns 404.
        let r404 = baml.http.fetch(`http://127.0.0.1:${server.port}/links/`);
        assert.equal(r404.status_code, 404)
    }

    test "http_server_special_routes" {
        let server = DualTestServer.start(fixtures_root());
        defer {
            server.stop();
        }
        let base = `http://127.0.0.1:${server.port}`;

        // /test-file
        let dl = baml.http.fetch(`${base}/test-file`);
        assert.equal(dl.status_code, 200);
        assert.equal(dl.text(), "test file contents");

        // /delay/{millis}
        let delayed = baml.http.fetch(`${base}/delay/20`);
        assert.equal(delayed.status_code, 200);
        assert.equal(delayed.text(), "<p>delayed</p>");

        // /secret/app.js without and with Authorization
        let unauth = baml.http.fetch(`${base}/secret/app.js`);
        assert.equal(unauth.status_code, 401);

        let auth = baml.http.send(
            baml.http.Request.from_url(`${base}/secret/app.js`)
                .set_method("GET")
                .set_headers({ "Authorization": "Bearer bombadil" }),
        );
        assert.equal(auth.status_code, 200);
        assert.contains(auth.text(), "secret-loaded");

        // /redirect-to-port/{port}/{path}
        let conn = baml.net.TcpStream.connect(`127.0.0.1:${server.port}`);
        defer {
            conn.close() catch (_) {
                baml.errors.Io => {},
            };
        }
        conn.write(
            `GET /redirect-to-port/${server.port + 1}/blocked-navigation/outside.html HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n`,
        );
        let redir_text = string.from_utf8(conn.read(4096) ?? b"").to_lower_case();
        assert.contains(redir_text, "302 found");
        assert.contains(
            redir_text,
            `location: http://localhost:${server.port + 1}/blocked-navigation/outside.html`,
        )
    }

    test "http_server_sse_streams_events" {
        let server = DualTestServer.start(fixtures_root());
        defer {
            server.stop();
        }
        let sse = baml.http.send_sse(
            baml.http.Request.from_url(`http://127.0.0.1:${server.port}/sse`).set_method("GET"),
        );
        defer {
            sse.close();
        }
        assert.equal(sse.status_code, 200);
        let ev = sse.next() ?? "";
        assert.contains(ev, "\"data\":\"hi!\"")
    }

    test "http_server_ws_conversation" {
        let server = DualTestServer.start(fixtures_root());
        defer {
            server.stop();
        }
        let ws = baml.ws.connect(`ws://127.0.0.1:${server.port}/ws`, {});
        defer {
            ws.close(1000, "") catch (_) {
                baml.errors.InvalidArgument => {},
            };
        }
        assert.equal(ws.next(), "What's your name?: ");

        ws.send("My name is Alice");
        assert.equal(ws.next(), "Nice to meet you Alice");

        ws.send("hello");
        assert.equal(ws.next(), "Sorry, I did not understand that")
    }

    test "chrome_variant_respects_requires_full_browser" {
        assert.equal(
            chrome_variant(true),
            bombadil_browser.chromium.ChromeVariant.Full,
        );
        assert.equal(
            chrome_variant(false),
            bombadil_browser.chromium.ChromeVariant.Full,
        )
    }
}
