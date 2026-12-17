test "enter_produces_carriage_return" {
    assert.equal(key_text(13), "\r")
}

test "printable_keys_produce_their_character" {
    assert.equal(key_text(67), "c");
    assert.equal(key_text(48), "0");
    assert.equal(key_text(32), " ");
    assert.equal(key_text(188), ",");
    assert.equal(key_text(222), "'")
}

test "control_and_navigation_keys_produce_no_text" {
    for (let code in [8, 9, 16, 27, 37, 38, 39, 40, 46, 112]) {
        assert.equal(key_text(code), null);
    }
}

test "key_name_covers_all_dom_keys" {
    let expected: (int, string)[] = [
        (8, "Backspace"),
        (9, "Tab"),
        (13, "Enter"),
        (16, "Shift"),
        (17, "Control"),
        (18, "Alt"),
        (19, "Pause"),
        (20, "CapsLock"),
        (27, "Escape"),
        (32, " "),
        (33, "PageUp"),
        (34, "PageDown"),
        (35, "End"),
        (36, "Home"),
        (37, "ArrowLeft"),
        (38, "ArrowUp"),
        (39, "ArrowRight"),
        (40, "ArrowDown"),
        (45, "Insert"),
        (46, "Delete"),
        (48, "0"),
        (49, "1"),
        (50, "2"),
        (51, "3"),
        (52, "4"),
        (53, "5"),
        (54, "6"),
        (55, "7"),
        (56, "8"),
        (57, "9"),
        (65, "a"),
        (66, "b"),
        (67, "c"),
        (68, "d"),
        (69, "e"),
        (70, "f"),
        (71, "g"),
        (72, "h"),
        (73, "i"),
        (74, "j"),
        (75, "k"),
        (76, "l"),
        (77, "m"),
        (78, "n"),
        (79, "o"),
        (80, "p"),
        (81, "q"),
        (82, "r"),
        (83, "s"),
        (84, "t"),
        (85, "u"),
        (86, "v"),
        (87, "w"),
        (88, "x"),
        (89, "y"),
        (90, "z"),
        (91, "Meta"),
        (93, "ContextMenu"),
        (112, "F1"),
        (113, "F2"),
        (114, "F3"),
        (115, "F4"),
        (116, "F5"),
        (117, "F6"),
        (118, "F7"),
        (119, "F8"),
        (120, "F9"),
        (121, "F10"),
        (122, "F11"),
        (123, "F12"),
        (144, "NumLock"),
        (145, "ScrollLock"),
        (186, ";"),
        (187, "="),
        (188, ","),
        (189, "-"),
        (190, "."),
        (191, "/"),
        (192, "`"),
        (219, "["),
        (220, "\\"),
        (221, "]"),
        (222, "'"),
    ];
    assert.equal(expected.length(), KEY_NAMES.length());
    for (let entry in expected) {
        let (let code, let name) = entry;
        assert.equal(key_name(code), name);
    }
}

test "key_text_covers_all_printable_ranges" {
    assert.equal(key_text(13), "\r");
    assert.equal(key_text(32), " ");

    let digits = "0123456789".split("");
    for (let i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]) {
        assert.equal(key_text(48 + i), digits[i]);
    }

    let letters = "abcdefghijklmnopqrstuvwxyz".split("");
    let i = 0;
    while (i < letters.length()) {
        assert.equal(key_text(65 + i), letters[i]);
        i += 1;
    }

    let punct_a = [";", "=", ",", "-", ".", "/", "`"];
    let j = 0;
    while (j < punct_a.length()) {
        assert.equal(key_text(186 + j), punct_a[j]);
        j += 1;
    }

    let punct_b = ["[", "\\", "]", "'"];
    let k = 0;
    while (k < punct_b.length()) {
        assert.equal(key_text(219 + k), punct_b[k]);
        k += 1;
    }
}

test "key_text_is_null_for_all_non_printable_named_keys" {
    let non_printable = [
        8,
        9,
        16,
        17,
        18,
        19,
        20,
        27,
        33,
        34,
        35,
        36,
        37,
        38,
        39,
        40,
        45,
        46,
        91,
        93,
        112,
        113,
        114,
        115,
        116,
        117,
        118,
        119,
        120,
        121,
        122,
        123,
        144,
        145,
    ];
    for (let code in non_printable) {
        assert.not_null(key_name(code));
        assert.equal(key_text(code), null);
    }
}

test "unrecognized_and_out_of_range_codes_return_null" {
    let unknown = [
        -1,
        0,
        1,
        7,
        10,
        14,
        31,
        47,
        58,
        64,
        92,
        111,
        124,
        143,
        146,
        185,
        193,
        218,
        223,
        255,
        256,
    ];
    for (let code in unknown) {
        assert.equal(key_name(code), null);
        assert.equal(key_text(code), null);
    }
}
