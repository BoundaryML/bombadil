// Unit tests for the integration test harness: Semaphore, DualTestServer routes
// (static files, 307 directory redirect, download, delay, redirect, secret auth,
// SSE streaming, WebSocket conversation), and chrome_variant.

function _ws_client_send_masked(stream: baml.net.TcpStream, text: string) -> void
    throws baml.errors.Io
{
    let payload = text.to_utf8();
    let mask = uint8array.from_array([0x37, 0xFA, 0x21, 0x3D]) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let header = uint8array.from_array([0x81, 0x80 | payload.length()]) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let masked = uint8array.zeroes(payload.length()) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let i = 0;
    while (i < payload.length()) {
        masked[i] = payload[i] ^ mask[i & 3];
        i += 1;
    }
    stream.write(header);
    stream.write(mask);
    stream.write(masked);
}

function _ws_client_read_text(stream: baml.net.TcpStream) -> string throws baml.errors.Io {
    let buf = uint8array.zeroes(0) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    while (buf.length() < 2) {
        let chunk = stream.read(256)
            ?? throw baml.errors.Io {
                message: "EOF reading ws frame header",
            };
        buf = buf.concat(chunk);
    }
    let len = buf[1] & 0x7F;
    while (buf.length() < 2 + len) {
        let chunk = stream.read(256)
            ?? throw baml.errors.Io {
                message: "EOF reading ws frame payload",
            };
        buf = buf.concat(chunk);
    }
    string.from_utf8(buf.slice(2, 2 + len)) catch (e) {
        baml.errors.InvalidArgument => throw baml.errors.Io { message: e.message },
    }
}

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
        conn.write("GET /console-error HTTP/1.1\r\nHost: localhost\r\n\r\n");
        let raw = conn.read(4096) ?? b"";
        let resp_text = string.from_utf8(raw);
        assert.contains(resp_text, "307 Temporary Redirect");
        assert.contains(resp_text, "Location: /console-error/");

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
            `GET /redirect-to-port/${server.port + 1}/blocked-navigation/outside.html HTTP/1.1\r\nHost: localhost\r\n\r\n`,
        );
        let redir_text = string.from_utf8(conn.read(4096) ?? b"");
        assert.contains(redir_text, "302 Found");
        assert.contains(
            redir_text,
            `Location: http://localhost:${server.port + 1}/blocked-navigation/outside.html`,
        )
    }

    test "http_server_sse_streams_events" {
        let server = DualTestServer.start(fixtures_root());
        defer {
            server.stop();
        }
        let conn = baml.net.TcpStream.connect(`127.0.0.1:${server.port}`);
        defer {
            conn.close() catch (_) {
                baml.errors.Io => {},
            };
        }
        conn.write("GET /sse HTTP/1.1\r\nHost: localhost\r\n\r\n");
        let received = "";
        let attempts = 0;
        while (!received.includes("data: hi!") && attempts < 10) {
            let chunk = conn.read(4096) ?? break;
            received = `${received}${string.from_utf8(chunk)}`;
            attempts += 1;
        }
        assert.contains(received, "text/event-stream");
        assert.contains(received, "data: hi!")
    }

    test "http_server_ws_conversation" {
        let server = DualTestServer.start(fixtures_root());
        defer {
            server.stop();
        }
        let conn = baml.net.TcpStream.connect(`127.0.0.1:${server.port}`);
        defer {
            conn.close() catch (_) {
                baml.errors.Io => {},
            };
        }
        conn.write(
            "GET /ws HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n",
        );
        // Read 101 response + possible coalesced first frame
        let raw = uint8array.zeroes(0);
        let end = -1;
        while (end < 0) {
            let chunk = conn.read(4096) ?? break;
            raw = raw.concat(chunk);
            end = _find_header_end(raw);
        }
        let head = string.from_utf8(raw.slice(0, end));
        assert.contains(head, "101 Switching Protocols");
        assert.contains(head, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");

        let leftover = raw.slice(end + 4, raw.length());
        let greeting = if (leftover.length() >= 2) {
            let len = leftover[1] & 0x7F;
            string.from_utf8(leftover.slice(2, 2 + len))
        } else {
            _ws_client_read_text(conn)
        };
        assert.equal(greeting, "What's your name?: ");

        _ws_client_send_masked(conn, "My name is Alice");
        assert.equal(_ws_client_read_text(conn), "Nice to meet you Alice");

        _ws_client_send_masked(conn, "hello");
        assert.equal(
            _ws_client_read_text(conn),
            "Sorry, I did not understand that",
        )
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
