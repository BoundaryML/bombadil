use baml_boa_js::{
    Array, Json, JsonRef, Ref,
    root::{
        JsError, JsErrorKind, JsEvalResult, JsUndefined, JsValue as BamlJsValue,
    },
};
use boa_engine::{
    Context, JsError as BoaError, JsNativeErrorKind, JsValue, js_string,
};

use crate::surrogates::{to_json_lossy, to_string_lossy};

pub fn make_error(
    kind: JsErrorKind,
    name: impl Into<String>,
    message: impl Into<String>,
    stack: impl Into<String>,
) -> JsError {
    JsError {
        kind,
        name: name.into().into(),
        message: message.into().into(),
        stack: stack.into().into(),
    }
}

pub fn spec_error(message: impl Into<String>) -> JsError {
    make_error(
        JsErrorKind::Specification,
        "SpecificationError",
        message,
        "",
    )
}

pub fn invalid_arg_error(message: impl Into<String>) -> JsError {
    make_error(JsErrorKind::InvalidArgument, "InvalidArgument", message, "")
}

pub fn type_error(message: impl Into<String>) -> JsError {
    make_error(JsErrorKind::Type, "TypeError", message, "")
}

pub fn undefined_error(message: impl Into<String>) -> JsError {
    make_error(JsErrorKind::UndefinedValue, "UndefinedValue", message, "")
}

pub fn runtime_error(message: impl Into<String>) -> JsError {
    make_error(JsErrorKind::Runtime, "RuntimeError", message, "")
}

pub fn boa_error_to_js_error(
    error: BoaError,
    context: &mut Context,
) -> JsError {
    let fallback_display = error.to_string();
    let kind_from_native =
        error.as_native().map(|native| match native.kind() {
            JsNativeErrorKind::Syntax => JsErrorKind::Syntax,
            JsNativeErrorKind::Type => JsErrorKind::Type,
            _ => JsErrorKind::Runtime,
        });
    let native_info = error.as_native().map(|native| {
        let name = match native.kind() {
            JsNativeErrorKind::Syntax => "SyntaxError",
            JsNativeErrorKind::Type => "TypeError",
            JsNativeErrorKind::Reference => "ReferenceError",
            JsNativeErrorKind::Range => "RangeError",
            JsNativeErrorKind::Eval => "EvalError",
            JsNativeErrorKind::Uri => "URIError",
            JsNativeErrorKind::Aggregate(_) => "AggregateError",
            _ => "Error",
        };
        (name.to_string(), native.message().to_string())
    });

    if let Ok(opaque) = error.into_opaque(context) {
        if let Some(obj) = opaque.as_object() {
            let name = obj
                .get(js_string!("name"), context)
                .ok()
                .and_then(|v| (!v.is_undefined()).then_some(v))
                .and_then(|v| v.to_string(context).ok())
                .map(|s| to_string_lossy(&s))
                .unwrap_or_else(|| {
                    native_info
                        .as_ref()
                        .map(|(n, _)| n.clone())
                        .unwrap_or_else(|| "Error".to_string())
                });

            let message = obj
                .get(js_string!("message"), context)
                .ok()
                .and_then(|v| (!v.is_undefined()).then_some(v))
                .and_then(|v| v.to_string(context).ok())
                .map(|s| to_string_lossy(&s))
                .unwrap_or_else(|| {
                    native_info
                        .as_ref()
                        .map(|(_, m)| m.clone())
                        .unwrap_or_else(|| fallback_display.clone())
                });

            let stack = obj
                .get(js_string!("stack"), context)
                .ok()
                .and_then(|v| (!v.is_undefined()).then_some(v))
                .and_then(|v| v.to_string(context).ok())
                .map(|s| to_string_lossy(&s))
                .unwrap_or_default();

            let kind = kind_from_native.unwrap_or(match name.as_str() {
                "SyntaxError" => JsErrorKind::Syntax,
                "TypeError" => JsErrorKind::Type,
                _ => JsErrorKind::Runtime,
            });

            return make_error(kind, name, message, stack);
        }

        let message = match opaque.as_string() {
            Some(s) => to_string_lossy(&s),
            None => fallback_display,
        };
        let kind = kind_from_native.unwrap_or(JsErrorKind::Runtime);
        return make_error(kind, "Uncaught", message, "");
    }

    let (name, message) =
        native_info.unwrap_or_else(|| ("Error".to_string(), fallback_display));
    make_error(
        kind_from_native.unwrap_or(JsErrorKind::Runtime),
        name,
        message,
        "",
    )
}

pub fn baml_json_ref_to_serde(value: Ref<'_, Json>) -> serde_json::Value {
    match value.kind() {
        JsonRef::Null => serde_json::Value::Null,
        JsonRef::Bool(b) => serde_json::Value::Bool(b),
        JsonRef::Int(i) => serde_json::Value::from(i),
        JsonRef::Float(f) => serde_json::Value::from(f),
        JsonRef::BigInt(bi) => {
            if let Some(v) = bi.to_i128() {
                if let Ok(i) = i64::try_from(v) {
                    serde_json::Value::from(i)
                } else if let Ok(u) = u64::try_from(v) {
                    serde_json::Value::from(u)
                } else {
                    serde_json::Value::from(v as f64)
                }
            } else {
                serde_json::Value::Null
            }
        }
        JsonRef::String(s) => serde_json::Value::String(s.to_string()),
        JsonRef::List(list) => {
            let mut items = Vec::with_capacity(list.len());
            for item in list.iter() {
                items.push(baml_json_ref_to_serde(item));
            }
            serde_json::Value::Array(items)
        }
        JsonRef::Map(map) => {
            let mut obj = serde_json::Map::with_capacity(map.len());
            for (k, v) in map.iter() {
                obj.insert(k.to_string(), baml_json_ref_to_serde(v));
            }
            serde_json::Value::Object(obj)
        }
    }
}

pub fn baml_json_array_to_serde(
    values: Ref<'_, Array<Json>>,
) -> Vec<serde_json::Value> {
    let mut out = Vec::with_capacity(values.len());
    for item in values.iter() {
        out.push(baml_json_ref_to_serde(item));
    }
    out
}

pub fn serde_to_baml_json(value: serde_json::Value) -> Json {
    match value {
        serde_json::Value::Null => Json::Null,
        serde_json::Value::Bool(b) => Json::Bool(b),
        serde_json::Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                Json::Int(i)
            } else if let Some(u) = n.as_u64() {
                Json::BigInt(i128::from(u).into())
            } else if let Some(f) = n.as_f64() {
                Json::Float(f)
            } else {
                Json::Null
            }
        }
        serde_json::Value::String(s) => Json::String(s.into()),
        serde_json::Value::Array(items) => {
            Json::List(items.into_iter().map(serde_to_baml_json).collect())
        }
        serde_json::Value::Object(entries) => Json::Map(
            entries
                .into_iter()
                .map(|(k, v)| (k.into(), serde_to_baml_json(v)))
                .collect(),
        ),
    }
}

pub fn js_value_to_eval_result(
    value: &JsValue,
    context: &mut Context,
) -> Result<JsEvalResult, JsError> {
    match to_json_lossy(value, context)
        .map_err(|e| boa_error_to_js_error(e, context))?
    {
        None => Ok(JsEvalResult::JsUndefined(JsUndefined {})),
        Some(json_val) => Ok(JsEvalResult::JsValue(BamlJsValue {
            value: serde_to_baml_json(json_val),
        })),
    }
}

pub fn format_console_args(args: &[JsValue]) -> String {
    args.iter()
        .map(|v| match v.as_string() {
            Some(s) => to_string_lossy(&s),
            None => v.display().to_string(),
        })
        .collect::<Vec<_>>()
        .join(" ")
}
