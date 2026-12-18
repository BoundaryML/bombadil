const ESC = "\u{001b}";
const BEL = "\u{0007}";

/// Drains a PTY into a GhosttyTerminal until EOF or a maximum number of quiet reads.
function drain_pty_into(
    pty: RawPty,
    term: GhosttyTerminal,
    timeout_ms: int = 500,
    max_chunks: int = 200,
) -> bool throws PtyError {
    let i = 0;
    while (i < max_chunks) {
        let res = pty.read_timeout(timeout_ms);
        match (res) {
            let chunk: PtyChunk => {
                term.feed(chunk.data);
            },
            PtyEmpty => {
                return false;
            },
            PtyEnded => {
                return true;
            },
        }
        i += 1;
    }
    false
}

/// Drains a PTY into a GhosttyTerminal until `needle` appears in the rendered plain text.
function wait_for_text(
    pty: RawPty,
    term: GhosttyTerminal,
    needle: string,
    max_reads: int = 40,
) -> bool throws PtyError | TerminalError {
    let i = 0;
    while (i < max_reads) {
        if (term.render_plain_text().includes(needle)) {
            return true;
        }
        let res = pty.read_timeout(150);
        match (res) {
            let chunk: PtyChunk => {
                term.feed(chunk.data);
            },
            PtyEmpty => {},
            PtyEnded => {
                return term.render_plain_text().includes(needle);
            },
        }
        i += 1;
    }
    term.render_plain_text().includes(needle)
}

function expect_occupied(cell: TerminalCell?) -> OccupiedCell {
    match (cell) {
        let occ: OccupiedCell => occ,
        _ => baml.sys.panic("expected OccupiedCell"),
    }
}

// ============================================================================
// RawPty tests (real OS processes via portable-pty)
// ============================================================================

testset "RawPty" {
    test "spawn echo, drain output to EOF, and wait for exit status 0" {
        let pty = spawn_pty(
            "/bin/echo",
            args = ["hello", "from", "pty"],
            rows = 24,
            cols = 80,
        );
        let term = GhosttyTerminal.new(24, 80);
        let ended = drain_pty_into(pty, term, timeout_ms = 2000);
        assert.is_true(ended);
        let status = pty.wait();
        assert.equal(status.code, 0);
        assert.equal(status.signal, null);
        assert.is_true(status.is_success());
        assert.is_true(!pty.is_alive());
        assert.contains(term.render_plain_text(), "hello from pty")
    }

    test "non-zero exit code reported by wait and cached by try_wait" {
        let pty = spawn_pty("/bin/sh", args = ["-c", "exit 42"]);
        let status = pty.wait();
        assert.equal(status.code, 42);
        assert.is_true(!status.is_success());
        let cached = pty.try_wait();
        assert.not_null(cached);
        assert.equal(cached?.code, 42);
        assert.is_true(!pty.is_alive())
    }

    test "custom env variables and cwd are passed to child process" {
        let pty = spawn_pty(
            "/bin/sh",
            args = [
                "-c",
                `printf '%s|%s|%s\n' "$BOMBADIL_TEST_ENV" "$TERM" "$(pwd -P)"`,
            ],
            rows = 10,
            cols = 120,
            env = { "BOMBADIL_TEST_ENV": "env_value_ok" },
            cwd = "/tmp",
        );
        let term = GhosttyTerminal.new(10, 120);
        let _ = drain_pty_into(pty, term, timeout_ms = 2000);
        let status = pty.wait();
        assert.equal(status.code, 0);
        let text = term.render_plain_text();
        assert.contains(text, "env_value_ok|xterm-256color|");
        assert.contains(text, "tmp")
    }

    test "interactive write and write_text roundtrip through cat" {
        let pty = spawn_pty("/bin/cat", rows = 12, cols = 80);
        defer {
            pty.kill();
        }
        let term = GhosttyTerminal.new(12, 80);
        assert.is_true(pty.write_text("alpha-line\n"));
        assert.is_true(wait_for_text(pty, term, "alpha-line"));

        // Write raw bytes "OK\n" via uint8array.
        let raw_bytes = baml.Uint8Array.from_array([79, 75, 10]);
        assert.is_true(pty.write(raw_bytes));
        assert.is_true(wait_for_text(pty, term, "OK"));

        // Send Ctrl-D (EOT = 0x04) to close stdin on cat and wait for exit.
        let _ = pty.write(baml.Uint8Array.from_array([4]));
        let status = pty.wait();
        assert.equal(status.code, 0);
        assert.equal(pty.dropped_input_count(), 0);
        assert.equal(pty.last_input_dropped_ms(), null);
        assert.is_true(pty.elapsed_ms() >= 0)
    }

    test "read_timeout returns PtyEmpty when child produces no output" {
        let pty = spawn_pty("/bin/sleep", args = ["10"]);
        defer {
            pty.kill();
        }
        assert.is_true(pty.is_alive());
        assert.equal(pty.try_wait(), null);
        let res = pty.read_timeout(40);
        assert.is_true(res is PtyEmpty);
        let non_blocking = pty.try_read();
        assert.is_true(non_blocking is PtyEmpty);
        pty.kill();
        assert.is_true(!pty.is_alive())
    }

    test "resize updates PTY window size observed by child" {
        let pty = spawn_pty(
            "/bin/sh",
            args = ["-c", "stty size; read _line; stty size"],
            rows = 24,
            cols = 80,
        );
        defer {
            pty.kill();
        }
        let term = GhosttyTerminal.new(24, 80);
        assert.is_true(wait_for_text(pty, term, "24 80"));

        pty.resize(40, 120);
        term.resize(40, 120);
        assert.is_true(pty.write_text("\n"));
        assert.is_true(wait_for_text(pty, term, "40 120"));
        let status = pty.wait();
        assert.equal(status.code, 0)
    }

    test "kill terminates running child, is idempotent, and rejects further writes" {
        let pty = spawn_pty("/bin/sleep", args = ["30"]);
        assert.is_true(pty.is_alive());
        pty.kill();
        pty.kill();
        assert.is_true(!pty.is_alive());

        let write_failed = false;
        let _ = pty.write_text("after kill") catch (e) {
            PtyError => {
                write_failed = true;
                false
            },
        };
        assert.is_true(write_failed)
    }

    test "invalid PTY spawn arguments and negative timeouts throw PtyError" {
        let bad_cmd = false;
        let _ = spawn_pty("") catch (e) {
            let err: PtyError => {
                bad_cmd = err.to_string().includes("PtyError:");
                null
            },
        };
        assert.is_true(bad_cmd);

        let bad_rows = false;
        let _ = spawn_pty("/bin/true", rows = 0, cols = 80) catch (e) {
            PtyError => {
                bad_rows = true;
                null
            },
        };
        assert.is_true(bad_rows);

        let missing_bin = false;
        let _ = spawn_pty("/nonexistent_bombadil_binary_12345") catch (e) {
            PtyError => {
                missing_bin = true;
                null
            },
        };
        assert.is_true(missing_bin);

        let pty = spawn_pty("/bin/sleep", args = ["5"]);
        defer {
            pty.kill();
        }
        let neg_timeout = false;
        let _ = pty.read_timeout(-1) catch (e) {
            PtyError => {
                neg_timeout = true;
                PtyEmpty {}
            },
        };
        assert.is_true(neg_timeout)
    }

    test "end-to-end PTY ANSI colorized output parsed by GhosttyTerminal" {
        let pty = spawn_pty(
            "/bin/sh",
            args = [
                "-c",
                `printf '${ESC}[1;31mFAIL${ESC}[0m ${ESC}[38;2;10;20;30mRGB${ESC}[0m\r\n'`,
            ],
            rows = 5,
            cols = 40,
        );
        let term = GhosttyTerminal.new(5, 40);
        let _ = drain_pty_into(pty, term, timeout_ms = 2000);
        let status = pty.wait();
        assert.equal(status.code, 0);

        let snap = term.snapshot();
        assert.equal(snap.grid.plain_lines().at(0), "FAIL RGB");

        let f_cell = expect_occupied(snap.grid.cell_at(0, 0));
        assert.equal(f_cell.text, "F");
        assert.is_true(f_cell.style.attributes.bold);
        assert.equal(f_cell.style.foreground, ColorPalette { index: 1 });

        let r_cell = expect_occupied(snap.grid.cell_at(0, 5));
        assert.equal(r_cell.text, "R");
        assert.is_true(!r_cell.style.attributes.bold);
        assert.equal(r_cell.style.foreground, ColorRgb {
            r: 10,
            g: 20,
            b: 30,
        })
    }
}

// ============================================================================
// GhosttyTerminal tests (libghostty-vt emulation, snapshots, rendering)
// ============================================================================

testset "GhosttyTerminal" {
    test "basic text, carriage return/newline, grid indexing, and plain rendering" {
        let term = GhosttyTerminal.new(4, 12);
        term.feed_text("hello\r\nworld");

        let sz = term.size();
        assert.equal(sz.rows, 4);
        assert.equal(sz.cols, 12);
        assert.equal(sz.cell_count(), 48);

        assert.equal(term.render_plain_lines(), ["hello", "world", "", ""]);
        assert.equal(term.render_plain_text(), "hello\nworld\n\n");

        let snap = term.snapshot();
        assert.equal(snap.grid.plain_lines(), ["hello", "world", "", ""]);
        assert.equal(snap.grid.cell_at(-1, 0), null);
        assert.equal(snap.grid.cell_at(4, 0), null);
        assert.equal(expect_occupied(snap.grid.cell_at(0, 0)).text, "h");
        assert.equal(expect_occupied(snap.grid.cell_at(1, 4)).text, "d")
    }

    test "ANSI 16-color, 256-color, truecolor RGB, underline styles, and all attributes" {
        let term = GhosttyTerminal.new(4, 40);
        // Row 0: bold + italic + dim + red fg (1) + green bg (2) + single underline
        term.feed_text(`${ESC}[1;2;3;4;31;42mA${ESC}[0m`);
        // Row 0 col 1: 256-color fg (208) + curly underline + strikethrough + inverse + blink
        term.feed_text(`${ESC}[5;7;9;4:3;38;5;208mB${ESC}[0m`);
        // Row 0 col 2: truecolor RGB fg/bg/underline + overline + invisible + dashed underline
        term.feed_text(
            `${ESC}[8;53;4:5;38;2;12;34;56;48;2;90;80;70;58;2;1;2;3mC${ESC}[0m`,
        );
        // Row 0 col 3: double underline, col 4: dotted underline, col 5: plain
        term.feed_text(`${ESC}[4:2mD${ESC}[4:4mE${ESC}[0mF`);

        let snap = term.snapshot();

        let a = expect_occupied(snap.grid.cell_at(0, 0));
        assert.equal(a.text, "A");
        assert.equal(a.style.foreground, ColorPalette { index: 1 });
        assert.equal(a.style.background, ColorPalette { index: 2 });
        assert.equal(a.style.underline, UnderlineStyle.Single);
        assert.is_true(a.style.attributes.bold);
        assert.is_true(a.style.attributes.dim);
        assert.is_true(a.style.attributes.italic);
        assert.is_true(!a.style.attributes.is_empty());
        // bold(1) + italic(2) + dim(32) = 35
        assert.equal(a.style.attributes.to_bitmask(), 35);

        let b = expect_occupied(snap.grid.cell_at(0, 1));
        assert.equal(b.text, "B");
        assert.equal(b.style.foreground, ColorPalette { index: 208 });
        assert.equal(b.style.underline, UnderlineStyle.Curly);
        assert.is_true(b.style.attributes.blink);
        assert.is_true(b.style.attributes.inverse);
        assert.is_true(b.style.attributes.strikethrough);

        let c = expect_occupied(snap.grid.cell_at(0, 2));
        assert.equal(c.text, "C");
        assert.equal(c.style.foreground, ColorRgb {
            r: 12,
            g: 34,
            b: 56,
        });
        assert.equal(c.style.background, ColorRgb {
            r: 90,
            g: 80,
            b: 70,
        });
        assert.equal(c.style.underline_color, ColorRgb { r: 1, g: 2, b: 3 });
        assert.equal(c.style.underline, UnderlineStyle.Dashed);
        assert.is_true(c.style.attributes.invisible);
        assert.is_true(c.style.attributes.overline);

        let d = expect_occupied(snap.grid.cell_at(0, 3));
        assert.equal(d.style.underline, UnderlineStyle.Double);

        let e = expect_occupied(snap.grid.cell_at(0, 4));
        assert.equal(e.style.underline, UnderlineStyle.Dotted);

        let f = expect_occupied(snap.grid.cell_at(0, 5));
        assert.equal(f.style.foreground, ColorNone {});
        assert.equal(f.style.underline, UnderlineStyle.None);
        assert.is_true(f.style.attributes.is_empty());
        assert.equal(f.style.attributes.to_bitmask(), 0)
    }

    test "cursor positioning, visibility, blinking, visual styles, and OSC 12 color" {
        let term = GhosttyTerminal.new(10, 20);
        // Move cursor to 1-based row 3, col 6 => 0-based (2, 5).
        term.feed_text(`${ESC}[3;6H`);
        let cur = term.cursor();
        assert.equal(cur.row, 2);
        assert.equal(cur.col, 5);
        assert.is_true(cur.visible);
        assert.equal(cur.visual_style, CursorVisualStyle.Block);

        // Hide cursor (DECTCEM).
        term.feed_text(`${ESC}[?25l`);
        assert.is_true(!term.cursor().visible);

        // Show cursor + blinking bar (DECSCUSR 5) + OSC 12 cursor color.
        term.feed_text(`${ESC}[?25h${ESC}[5 q${ESC}]12;#ff8800${BEL}`);
        let styled = term.cursor();
        assert.is_true(styled.visible);
        assert.is_true(styled.blinking);
        assert.equal(styled.visual_style, CursorVisualStyle.Bar);
        assert.equal(styled.color, ColorRgb {
            r: 255,
            g: 136,
            b: 0,
        });

        // Steady underline (DECSCUSR 4).
        term.feed_text(`${ESC}[4 q`);
        let underlined = term.cursor();
        assert.is_true(!underlined.blinking);
        assert.equal(underlined.visual_style, CursorVisualStyle.Underline)
    }

    test "alternate screen buffer switches cleanly and restores primary screen" {
        let term = GhosttyTerminal.new(4, 20);
        term.feed_text("primary-line");
        assert.is_true(!term.is_alt_screen());

        term.feed_text(`${ESC}[?1049h${ESC}[H`);
        assert.is_true(term.is_alt_screen());
        assert.is_true(term.snapshot().is_alt_screen);
        term.feed_text("alt-screen-content");
        assert.equal(term.render_plain_lines().at(0), "alt-screen-content");

        term.feed_text(`${ESC}[?1049l`);
        assert.is_true(!term.is_alt_screen());
        assert.equal(term.render_plain_lines().at(0), "primary-line")
    }

    test "OSC 2 window title and OSC 7 current working directory" {
        let term = GhosttyTerminal.new(4, 20);
        assert.equal(term.title(), "");
        term.feed_text(
            `${ESC}]2;Bombadil TUI${BEL}${ESC}]7;file://localhost/tmp/work${BEL}`,
        );
        assert.equal(term.title(), "Bombadil TUI");
        assert.contains(term.pwd(), "/tmp/work");

        let snap = term.snapshot();
        assert.equal(snap.title, "Bombadil TUI");
        assert.contains(snap.pwd, "/tmp/work")
    }

    test "synchronized output (DEC 2026) and render progress across split chunks" {
        let term = GhosttyTerminal.new(2, 10);
        assert.is_true(!term.is_synchronized_output());
        assert.equal(term.render_progress(), RenderProgress {
            held: false,
            completed: 0,
        });

        // Open sync output hold.
        term.feed_text(`${ESC}[?2026hFRAME1`);
        assert.is_true(term.is_synchronized_output());
        assert.equal(term.render_progress(), RenderProgress {
            held: true,
            completed: 0,
        });

        // Release sync output hold -> completed increments to 1.
        term.feed_text(`${ESC}[?2026l`);
        assert.is_true(!term.is_synchronized_output());
        assert.equal(term.render_progress(), RenderProgress {
            held: false,
            completed: 1,
        });
        assert.equal(term.render_plain_lines().at(0), "FRAME1");

        // Second frame split across chunks mid-escape-sequence.
        term.feed_text(`${ESC}[?20`);
        term.feed_text(`26h\rFRAME2${ESC}[?202`);
        assert.is_true(term.is_synchronized_output());
        term.feed_text("6l");
        assert.is_true(!term.is_synchronized_output());
        assert.equal(term.render_progress(), RenderProgress {
            held: false,
            completed: 2,
        });
        assert.equal(term.render_plain_lines().at(0), "FRAME2")
    }

    test "mouse tracking modes and SGR / SGR-Pixels encoding formats" {
        let term = GhosttyTerminal.new(4, 20);
        let initial = term.mouse_mode();
        assert.is_true(!initial.enabled);
        assert.equal(initial.tracking, MouseTracking.None);
        assert.equal(initial.format, MouseFormat.X10);

        // Enable normal tracking (1000) + SGR format (1006).
        term.feed_text(`${ESC}[?1000h${ESC}[?1006h`);
        let normal_sgr = term.mouse_mode();
        assert.is_true(normal_sgr.enabled);
        assert.equal(normal_sgr.tracking, MouseTracking.Normal);
        assert.equal(normal_sgr.format, MouseFormat.Sgr);

        // Switch to button-event tracking (1002).
        term.feed_text(`${ESC}[?1002h`);
        assert.equal(term.mouse_mode().tracking, MouseTracking.Button);

        // Switch to any-event tracking (1003) + SGR-Pixels (1016).
        term.feed_text(`${ESC}[?1003h${ESC}[?1016h`);
        let any_pixels = term.mouse_mode();
        assert.is_true(any_pixels.enabled);
        assert.equal(any_pixels.tracking, MouseTracking.Any);
        assert.equal(any_pixels.format, MouseFormat.SgrPixels);

        // Disable all mouse tracking & formats.
        term.feed_text(
            `${ESC}[?1003l${ESC}[?1002l${ESC}[?1000l${ESC}[?1016l${ESC}[?1006l`,
        );
        let disabled = term.mouse_mode();
        assert.is_true(!disabled.enabled);
        assert.equal(disabled.tracking, MouseTracking.None)
    }

    test "arbitrary DEC and ANSI mode query and set_mode" {
        let term = GhosttyTerminal.new(4, 20);
        // DEC mode 2004 (bracketed paste) starts disabled.
        assert.is_true(!term.mode(2004, true));
        term.feed_text(`${ESC}[?2004h`);
        assert.is_true(term.mode(2004, true));
        term.set_mode(2004, true, false);
        assert.is_true(!term.mode(2004, true));

        // ANSI mode 4 (insert mode).
        assert.is_true(!term.mode(4, false));
        term.set_mode(4, false, true);
        assert.is_true(term.mode(4, false))
    }

    test "scrollback, scroll_top, scroll_delta, scroll_to_row, scroll_bottom, and scrollbar" {
        let term = GhosttyTerminal.new(2, 10);
        term.set_scrollback_max_lines(100);
        term.feed_text("one\r\ntwo\r\nthree\r\nfour");

        let bar = term.scrollbar();
        assert.equal(bar.scrollback_rows, 2);
        assert.equal(bar.total_rows, 4);
        assert.equal(bar.offset, 2);
        assert.is_true(bar.viewport_active);
        assert.equal(term.render_plain_lines(), ["three", "four"]);

        term.scroll_top();
        assert.equal(term.render_plain_lines(), ["one", "two"]);
        assert.equal(term.scrollbar().offset, 0);
        assert.is_true(!term.scrollbar().viewport_active);

        term.scroll_delta(1);
        assert.equal(term.render_plain_lines(), ["two", "three"]);
        assert.equal(term.scrollbar().offset, 1);

        term.scroll_to_row(0);
        assert.equal(term.render_plain_lines(), ["one", "two"]);

        term.scroll_bottom();
        assert.equal(term.render_plain_lines(), ["three", "four"]);
        assert.is_true(term.scrollbar().viewport_active)
    }

    test "resize updates grid dimensions and reset clears terminal state" {
        let term = GhosttyTerminal.new(4, 10);
        term.feed_text("abcdef");
        term.resize(8, 20);
        let sz = term.size();
        assert.equal(sz.rows, 8);
        assert.equal(sz.cols, 20);
        assert.equal(term.snapshot().grid.cells.length(), 160);
        assert.equal(term.render_plain_lines().at(0), "abcdef");

        term.reset();
        assert.equal(term.render_plain_lines().at(0), "");
        let cur = term.cursor();
        assert.equal(cur.row, 0);
        assert.equal(cur.col, 0)
    }

    test "wide CJK characters and grapheme clusters on cells" {
        let term = GhosttyTerminal.new(3, 12);
        term.feed_text("A中B\r\nB: \u{0301}|");

        let snap = term.snapshot();
        let c0 = expect_occupied(snap.grid.cell_at(0, 0));
        assert.equal(c0.text, "A");
        assert.is_true(!c0.wide);

        let c1 = expect_occupied(snap.grid.cell_at(0, 1));
        assert.equal(c1.text, "中");
        assert.is_true(c1.wide);

        let c2 = snap.grid.cell_at(0, 2);
        assert.is_true(c2 is ContinuationCell);

        let c3 = expect_occupied(snap.grid.cell_at(0, 3));
        assert.equal(c3.text, "B");

        // Combining mark on blank cell is preserved in plain rendering.
        assert.equal(term.render_plain_lines(), ["A中B", "B: \u{0301}|", ""])
    }

    test "PTY write callback captures DSR cursor position report" {
        let term = GhosttyTerminal.new(5, 20);
        term.feed_text(`hello${ESC}[6n`);
        let writes = term.take_pty_writes();
        assert.equal(writes.length(), 1);
        assert.equal(writes.at(0)?.to_string(), `${ESC}[1;6R`);
        // Queue is drained after take_pty_writes().
        assert.equal(term.take_pty_writes().length(), 0)
    }

    test "binary snapshot roundtrip mid-escape-sequence and render_snapshot_screen" {
        let term = GhosttyTerminal.new(2, 10);
        term.set_continuation_max_bytes(1024);
        // End mid-SGR sequence so the snapshot must preserve parser continuation state.
        term.feed_text(`hello${ESC}[3`);
        let encoded = term.encode_snapshot();
        assert.is_true(encoded.length() > 0);

        let restored = GhosttyTerminal.from_snapshot(encoded);
        assert.equal(restored.cursor().col, 5);
        restored.feed_text("1mX");
        assert.equal(restored.cursor().col, 6);
        let x_cell = expect_occupied(restored.snapshot().grid.cell_at(0, 5));
        assert.equal(x_cell.text, "X");
        assert.equal(x_cell.style.foreground, ColorPalette { index: 1 });

        // Render scrollback & ANSI colors & OSC 8 hyperlink stripping.
        let t2 = GhosttyTerminal.new(2, 20);
        t2.feed_text(
            `one\r\ntwo\r\n${ESC}[31mred${ESC}[0m\r\n${ESC}]8;;https://example.com${ESC}\\link${ESC}]8;;${ESC}\\`,
        );
        let snap2 = t2.encode_snapshot();

        // Active bottom viewport when scroll_offset is null.
        assert.equal(render_snapshot_screen(snap2, null, false), ["red", "link"]);
        // Top of scrollback at offset 0.
        assert.equal(render_snapshot_screen(snap2, 0, false), ["one", "two"]);
        // ANSI rendering preserves escape sequences and strips OSC 8 hyperlinks.
        let ansi = render_snapshot_screen(snap2, null, true);
        assert.equal(ansi.length(), 2);
        assert.contains(ansi.at(0) ?? "", "red");
        assert.contains(ansi.at(0) ?? "", `${ESC}[`);
        assert.equal(ansi.at(1), "link");
        assert.contains(t2.render_ansi_text(), `${ESC}[`)
    }

    test "invalid terminal dimensions, corrupt snapshot, and negative scroll offset throw TerminalError" {
        let bad_dims = false;
        let _ = GhosttyTerminal.new(0, 80) catch (e) {
            let err: TerminalError => {
                bad_dims = err.to_string().includes("TerminalError:");
                null
            },
        };
        assert.is_true(bad_dims);

        let bad_snap = false;
        let _ = GhosttyTerminal.from_snapshot(baml.Uint8Array.from_array([1, 2, 3, 4])) catch (e) {
            TerminalError => {
                bad_snap = true;
                null
            },
        };
        assert.is_true(bad_snap);

        let term = GhosttyTerminal.new(4, 10);
        let bad_scroll = false;
        let _ = term.scroll_to_row(-5) catch (e) {
            TerminalError => {
                bad_scroll = true;
                null
            },
        };
        assert.is_true(bad_scroll);

        let bad_mode = false;
        let _ = term.mode(-1, true) catch (e) {
            TerminalError => {
                bad_mode = true;
                false
            },
        };
        assert.is_true(bad_mode)
    }
}
