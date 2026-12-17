use std::collections::HashSet;

use boa_engine::{
    Context, JsArgs, JsNativeError, JsObject, JsResult, JsString, JsValue,
    JsVariant, NativeFunction, js_string, object::FunctionObjectBuilder,
    property::PropertyKey,
};

const TRAILING_FIRST: u16 = 0xDC00;

static HEX: [u8; 256] = {
    let mut values = [0xFF; 256];
    let mut byte = 0;
    while byte < 256 {
        if let Some(value) = (byte as u8 as char).to_digit(16) {
            values[byte] = value as u8;
        }
        byte += 1;
    }
    values
};

/// The surrogate whose escape is `\ud` and these three hex digits.
#[inline]
fn surrogate(a: u8, b: u8, c: u8) -> Option<u16> {
    let (a, b, c) = (
        HEX[usize::from(a)],
        HEX[usize::from(b)],
        HEX[usize::from(c)],
    );
    if a | b | c == 0xFF || a < 8 {
        return None;
    }
    Some(0xD000 | u16::from(a) << 8 | u16::from(b) << 4 | u16::from(c))
}

/// JSON text with the escape of each lone UTF-16 surrogate replaced by
/// `\ufffd`, which is as long, or `None` if there is none.
///
/// Object keys can become equal, so a map decoder such as
/// `serde_json::Value` keeps only the last of their members.
pub fn replace_lone_surrogates(json: &str) -> Option<String> {
    let bytes = json.as_bytes();
    let mut at = bytes.iter().position(|&b| b == b'\\')?;
    let mut replaced: Option<String> = None;
    let mut copied = 0;
    while let Some(offset) = find_backslash_u(&bytes[at..]) {
        at += offset;
        let found = at;
        // After an odd number of backslashes this one is itself escaped.
        // Later escapes in a run follow a hex digit, so only the first can be.
        let backslashes = bytes[..at]
            .iter()
            .rev()
            .take_while(|&&byte| byte == b'\\')
            .count();
        while backslashes % 2 == 0
            && let Some(&[b'\\', b'u', first, a, b, c]) =
                bytes.get(at..at + 6).and_then(<[u8]>::as_array)
        {
            if first != b'd' && first != b'D' {
                // Not a surrogate, and nothing can start inside it.
                if first == b'\\' || a == b'\\' || b == b'\\' || c == b'\\' {
                    break;
                }
                at += 6;
                continue;
            }
            let Some(unit) = surrogate(a, b, c) else {
                break;
            };
            let escape = at;
            at += 6;
            if unit < TRAILING_FIRST
                && let Some(&[b'\\', b'u', b'd' | b'D', a, b, c]) =
                    bytes.get(at..at + 6).and_then(<[u8]>::as_array)
                && surrogate(a, b, c).is_some_and(|next| next >= TRAILING_FIRST)
            {
                at += 6;
                continue;
            }
            let replaced = replaced
                .get_or_insert_with(|| String::with_capacity(json.len()));
            replaced.push_str(&json[copied..escape]);
            replaced.push_str("\\ufffd");
            copied = at;
        }
        if at == found {
            at += 2;
        }
    }
    let mut replaced = replaced?;
    replaced.push_str(&json[copied..]);
    Some(replaced)
}

#[inline]
fn find_backslash_u(bytes: &[u8]) -> Option<usize> {
    bytes.windows(2).position(|w| w == b"\\u")
}

/// Make `JSON.parse` read lone surrogates as U+FFFD. Boa 0.22's rejects them,
/// though `JSON.stringify` writes them.
pub fn json_parse_accept_lone_surrogates(
    context: &mut Context,
) -> JsResult<()> {
    let json = context
        .global_object()
        .get(js_string!("JSON"), context)?
        .as_object()
        .ok_or_else(|| JsNativeError::typ().with_message("no JSON object"))?;
    let parse = json
        .get(js_string!("parse"), context)?
        .as_object()
        .ok_or_else(|| JsNativeError::typ().with_message("no JSON.parse"))?;
    let lossy = NativeFunction::from_copy_closure_with_captures(
        |this, arguments, parse: &JsObject, context| {
            let text = arguments.get_or_undefined(0).to_string(context)?;
            let mut arguments =
                [text.clone().into(), arguments.get_or_undefined(1).clone()];
            let error = match parse.call(this, &arguments, context) {
                Ok(value) => return Ok(value),
                Err(error) => error,
            };
            // Text that changes was rejected before any reviver was called,
            // so parsing it again calls a reviver once.
            let (text, changed) = match text.to_std_string() {
                Ok(text) => (text, false),
                Err(_) => (text.to_std_string_lossy(), true),
            };
            let text = match replace_lone_surrogates(&text) {
                Some(replaced) => replaced,
                None if changed => text,
                None => return Err(error),
            };
            arguments[0] = JsString::from(text).into();
            parse.call(this, &arguments, context)
        },
        parse,
    );
    let lossy = FunctionObjectBuilder::new(context.realm(), lossy)
        .name(js_string!("parse"))
        .length(2)
        .build();
    json.set(js_string!("parse"), lossy, true, context)?;
    Ok(())
}

/// The string with lone surrogates as U+FFFD.
pub fn to_string_lossy(string: &JsString) -> String {
    string
        .to_std_string()
        .unwrap_or_else(|_| string.to_std_string_lossy())
}

/// [`JsValue::to_json`], but with lone surrogates in strings and keys as
/// U+FFFD rather than as the text of their escapes. Keys can become equal,
/// and then the last of their members with a JSON value is kept.
pub fn to_json_lossy(
    value: &JsValue,
    context: &mut Context,
) -> JsResult<Option<serde_json::Value>> {
    use serde_json::Value;

    enum Members {
        Array {
            values: Vec<Value>,
            indices: std::ops::Range<u32>,
        },
        Object {
            members: serde_json::Map<String, Value>,
            keys: std::vec::IntoIter<PropertyKey>,
            key: String,
        },
    }

    let mut stack: Vec<(JsObject, Members)> = Vec::new();
    let mut open: HashSet<JsObject> = HashSet::new();
    let mut current = value.clone();
    loop {
        // `None` after descending into an object.
        let mut converted = match current.variant() {
            JsVariant::Null => Some(Some(Value::Null)),
            JsVariant::Undefined => Some(None),
            JsVariant::Boolean(boolean) => Some(Some(Value::from(boolean))),
            JsVariant::String(string) => {
                Some(Some(Value::from(to_string_lossy(&string))))
            }
            JsVariant::Float64(number) => Some(Some(Value::from(number))),
            JsVariant::Integer32(number) => Some(Some(Value::from(number))),
            JsVariant::BigInt(_) => {
                return Err(JsNativeError::typ()
                    .with_message("cannot convert bigint to JSON")
                    .into());
            }
            JsVariant::Symbol(_) => {
                return Err(JsNativeError::typ()
                    .with_message("cannot convert Symbol to JSON")
                    .into());
            }
            JsVariant::Object(object) => {
                if !open.insert(object.clone()) {
                    return Err(JsNativeError::typ()
                        .with_message("cyclic object value")
                        .into());
                }
                let members = if object.is_array() {
                    let length = object
                        .get(js_string!("length"), context)?
                        .to_length(context)?
                        as u32;
                    Members::Array {
                        values: Vec::with_capacity(length as usize),
                        indices: 0..length,
                    }
                } else {
                    // The keys boa's own conversion walks, in its order.
                    let object = object.borrow();
                    let mut keys: Vec<PropertyKey> = object
                        .properties()
                        .index_property_keys()
                        .map(PropertyKey::from)
                        .collect();
                    keys.extend(object.shape().keys());
                    Members::Object {
                        members: serde_json::Map::new(),
                        keys: keys.into_iter(),
                        key: String::new(),
                    }
                };
                stack.push((object, members));
                None
            }
        };
        current = loop {
            let Some((object, members)) = stack.last_mut() else {
                return Ok(converted.flatten());
            };
            let next = match members {
                Members::Array { values, indices } => {
                    if let Some(value) = converted.take() {
                        values.push(value.unwrap_or(Value::Null));
                    }
                    indices.next().map(PropertyKey::from)
                }
                Members::Object { members, keys, key } => {
                    if let Some(Some(value)) = converted.take() {
                        members.insert(std::mem::take(key), value);
                    }
                    let next = keys.next();
                    match &next {
                        Some(PropertyKey::String(string)) => {
                            *key = to_string_lossy(string)
                        }
                        Some(PropertyKey::Index(index)) => {
                            *key = index.get().to_string()
                        }
                        Some(PropertyKey::Symbol(_)) => {
                            return Err(JsNativeError::typ()
                                .with_message("cannot convert Symbol to JSON")
                                .into());
                        }
                        None => {}
                    }
                    next
                }
            };
            let Some(key) = next else {
                converted = stack.pop().map(|(object, members)| {
                    open.remove(&object);
                    Some(match members {
                        Members::Array { values, .. } => Value::Array(values),
                        Members::Object { members, .. } => {
                            Value::Object(members)
                        }
                    })
                });
                continue;
            };
            // As in boa, a member without a value of its own is null.
            break object
                .borrow()
                .properties()
                .get(&key)
                .and_then(|property| property.value().cloned())
                .unwrap_or(JsValue::null());
        };
    }
}
