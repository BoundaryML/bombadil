const KEY_NAMES: map<int, string> = {
    8: "Backspace",
    9: "Tab",
    13: "Enter",
    16: "Shift",
    17: "Control",
    18: "Alt",
    19: "Pause",
    20: "CapsLock",
    27: "Escape",
    32: " ",
    33: "PageUp",
    34: "PageDown",
    35: "End",
    36: "Home",
    37: "ArrowLeft",
    38: "ArrowUp",
    39: "ArrowRight",
    40: "ArrowDown",
    45: "Insert",
    46: "Delete",
    48: "0",
    49: "1",
    50: "2",
    51: "3",
    52: "4",
    53: "5",
    54: "6",
    55: "7",
    56: "8",
    57: "9",
    65: "a",
    66: "b",
    67: "c",
    68: "d",
    69: "e",
    70: "f",
    71: "g",
    72: "h",
    73: "i",
    74: "j",
    75: "k",
    76: "l",
    77: "m",
    78: "n",
    79: "o",
    80: "p",
    81: "q",
    82: "r",
    83: "s",
    84: "t",
    85: "u",
    86: "v",
    87: "w",
    88: "x",
    89: "y",
    90: "z",
    91: "Meta",
    93: "ContextMenu",
    112: "F1",
    113: "F2",
    114: "F3",
    115: "F4",
    116: "F5",
    117: "F6",
    118: "F7",
    119: "F8",
    120: "F9",
    121: "F10",
    122: "F11",
    123: "F12",
    144: "NumLock",
    145: "ScrollLock",
    186: ";",
    187: "=",
    188: ",",
    189: "-",
    190: ".",
    191: "/",
    192: "`",
    219: "[",
    220: "\\",
    221: "]",
    222: "'",
};

/// Returns the text a key produces when pressed, or `null` if it produces none.
///
/// Control and navigation keys — `Backspace`, `Tab`, `Escape`, the arrows, the
/// function keys, and so on — produce no text.
function key_text(code: int) -> string? throws never {
    match (code) {
        13 => "\r",
        32 => " ",
        let c if (c >= 48 && c <= 57)
            || (c >= 65 && c <= 90)
            || (c >= 186 && c <= 192)
            || (c >= 219 && c <= 222) =>
            key_name(c),
        _ => null,
    }
}

/// Returns the DOM `key` value for a keyboard event, e.g. `"c"`, `"Enter"`, or
/// `"Backspace"`, or `null` for an unrecognized key code.
function key_name(code: int) -> string? throws never {
    KEY_NAMES.get(code)
}
