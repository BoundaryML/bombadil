function _is_word_boundary(prev: string?, ch: string, next: string?) -> bool {
    if (prev == null || !ch.is_uppercase()) {
        return false;
    }
    let after_lower_or_digit = !prev.is_uppercase();
    let acronym_end = prev.is_uppercase() && next != null && next.is_lowercase();
    after_lower_or_digit || acronym_end
}

/// Split an identifier into words using `heck`'s word boundary rules.
///
/// - Non-alphanumeric characters separate words and are discarded.
/// - Lowercase/digit followed by uppercase starts a new word (`nodeId` -> `["node", "Id"]`,
///   `base64Encoded` -> `["base64", "Encoded"]`).
/// - An uppercase acronym followed by an uppercase+lowercase word splits before the
///   last uppercase letter (`CSSRule` -> `["CSS", "Rule"]`, `DOMStorage` -> `["DOM", "Storage"]`).
function split_words(input: string) -> string[] {
    let chars = input.chars();
    let n = chars.length();
    let words: string[] = [];
    let current: string[] = [];

    let i = 0;
    while (i < n) {
        let ch = chars[i];
        if (!ch.is_alphanumeric()) {
            if (current) {
                words.push(current.join(""));
                current = [];
            }
            i += 1;
            continue;
        }
        if (_is_word_boundary(current.at(-1), ch, chars.at(i + 1))) {
            words.push(current.join(""));
            current = [ch];
        } else {
            current.push(ch);
        }
        i += 1;
    }

    if (current) {
        words.push(current.join(""));
    }
    words
}

/// Convert `input` to `snake_case` (matching `heck::ToSnakeCase`).
function to_snake_case(input: string) -> string {
    split_words(input)
        .map((w) -> { w.to_lower_case() })
        .join("_")
}

/// Capitalize the first character of a word and lowercase the remainder.
function _capitalize(word: string) -> string {
    if (!word) {
        return "";
    }
    let first = word.slice(0, 1).to_upper_case();
    let rest = word.slice(1, word.length()).to_lower_case();
    `${first}${rest}`
}

/// Convert `input` to `UpperCamelCase` (matching `heck::ToUpperCamelCase`).
function to_upper_camel_case(input: string) -> string {
    split_words(input).map((w) -> { _capitalize(w) }).join("")
}

/// Escape a string as a double-quoted Rust / BAML string literal.
function quote_string_literal(s: string) -> string {
    let escaped = s
        .replace_all("\\", "\\\\")
        .replace_all("\"", "\\\"")
        .replace_all("\n", "\\n")
        .replace_all("\r", "\\r")
        .replace_all("\t", "\\t");
    `"${escaped}"`
}
