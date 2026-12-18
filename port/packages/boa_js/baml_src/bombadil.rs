use std::collections::HashMap;
use std::sync::Arc;

use baml_boa_js::root::{
    ActionGeneratorRef, FormulaAlways, FormulaAnd, FormulaEventually,
    FormulaImplies, FormulaNext, FormulaNot, FormulaOr, FormulaPure,
    FormulaThunk, JsError, JsFormula, LoadedSpec, NamedFormula,
    ThunkEvalResult,
};
use boa_engine::{
    Context, JsObject, JsResult, JsString, JsValue, NativeFunction, Source,
    gc::{Finalize, Trace, empty_trace},
    js_string,
    object::{ObjectInitializer, builtins::JsArray},
    property::{Attribute, PropertyKey},
    value::TryFromJs,
};

use pty_ghostty::grid::{
    GridSnapshot, NativeCell, NativeCellKind, NativeColor, NativeCursor,
    NativeGrid, NativeStyle,
};

use crate::convert::{boa_error_to_js_error, invalid_arg_error, spec_error};
use crate::runtime::RuntimeState;
use crate::surrogates::{to_json_lossy, to_string_lossy};

const IGNORED_STRING_EXPORTS: &[&str] = &["__esModule"];

pub struct FormulaPrototypes {
    pub pure: JsObject,
    pub thunk: JsObject,
    pub not: JsObject,
    pub and: JsObject,
    pub or: JsObject,
    pub implies: JsObject,
    pub next: JsObject,
    pub always: JsObject,
    pub eventually: JsObject,
}

pub struct BombadilExports {
    pub formula: JsValue,
    pub runtime: JsObject,
    pub action_generator: JsValue,
    pub prototypes: FormulaPrototypes,
}

pub struct ActionGeneratorEntry {
    pub name: String,
    pub this: JsValue,
    pub function: JsObject,
}

pub struct BombadilState {
    pub runtime: JsObject,
    pub exports: Option<BombadilExports>,
    pub extractors: Vec<JsObject>,
    pub action_generators: HashMap<i64, ActionGeneratorEntry>,
}

fn prototype_of(
    class: &JsValue,
    context: &mut Context,
) -> Result<JsObject, JsError> {
    class
        .as_object()
        .ok_or_else(|| {
            spec_error(format!(
                "formula class is not an object: {}",
                class.display()
            ))
        })?
        .get(js_string!("prototype"), context)
        .map_err(|e| boa_error_to_js_error(e, context))?
        .as_object()
        .ok_or_else(|| {
            spec_error(format!(
                "formula class has no prototype object: {}",
                class.display()
            ))
        })
}

impl BombadilExports {
    pub fn from_object(
        obj: &JsObject,
        context: &mut Context,
    ) -> Result<Self, JsError> {
        let mut get_export = |name: &str| -> Result<JsValue, JsError> {
            obj.get(js_string!(name), context)
                .map_err(|e| spec_error(format!("Failed to get {name}: {e}")))
        };
        let formula = get_export("Formula")?;
        let pure = get_export("Pure")?;
        let thunk = get_export("Thunk")?;
        let not = get_export("Not")?;
        let and = get_export("And")?;
        let or = get_export("Or")?;
        let implies = get_export("Implies")?;
        let next = get_export("Next")?;
        let always = get_export("Always")?;
        let eventually = get_export("Eventually")?;
        let runtime = get_export("runtime")?
            .as_object()
            .ok_or_else(|| spec_error("runtime is not an object"))?;
        let action_generator = get_export("ActionGenerator")?;

        let prototypes = FormulaPrototypes {
            pure: prototype_of(&pure, context)?,
            thunk: prototype_of(&thunk, context)?,
            not: prototype_of(&not, context)?,
            and: prototype_of(&and, context)?,
            or: prototype_of(&or, context)?,
            implies: prototype_of(&implies, context)?,
            next: prototype_of(&next, context)?,
            always: prototype_of(&always, context)?,
            eventually: prototype_of(&eventually, context)?,
        };

        Ok(Self {
            formula,
            runtime,
            action_generator,
            prototypes,
        })
    }
}

fn optional_duration_from_js(value: JsValue) -> Result<Option<i64>, JsError> {
    if value.is_null_or_undefined() {
        return Ok(None);
    }
    let millis = value.as_number().ok_or_else(|| {
        spec_error(format!("milliseconds is not a number: {}", value.display()))
    })?;
    if millis < 0.0 {
        return Err(spec_error(format!(
            "milliseconds is negative: {}",
            value.display()
        )));
    }
    if millis.is_nan() || millis.is_infinite() {
        return Err(spec_error(format!("milliseconds is {}", value.display())));
    }
    Ok(Some(millis as u64 as i64))
}

pub fn syntax_from_value(
    value: &JsValue,
    prototypes: &FormulaPrototypes,
    context: &mut Context,
    insert_handle: &mut dyn FnMut(JsValue) -> i64,
) -> Result<JsFormula, JsError> {
    let object = value.as_object().ok_or_else(|| {
        spec_error(format!("formula is not an object: {}", value.display()))
    })?;

    let prototype = object.prototype();
    let is_instance = |class_prototype: &JsObject| {
        prototype
            .as_ref()
            .is_some_and(|proto| JsObject::equals(proto, class_prototype))
    };

    if is_instance(&prototypes.pure) {
        let bool_val = object
            .get(js_string!("value"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?
            .as_boolean()
            .ok_or_else(|| spec_error("Pure.value is not a boolean"))?;
        let pretty_js = object
            .get(js_string!("pretty"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let pretty = to_string_lossy(
            &pretty_js
                .as_string()
                .ok_or_else(|| spec_error("Pure.pretty is not a string"))?,
        );
        return Ok(JsFormula::FormulaPure(FormulaPure {
            value: bool_val,
            pretty: pretty.into(),
        }));
    }

    if is_instance(&prototypes.thunk) {
        let apply_object = object
            .get(js_string!("apply"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?
            .as_callable()
            .ok_or_else(|| spec_error("Thunk.apply is not callable"))?;
        let pretty_value = object
            .get(js_string!("pretty"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let pretty =
            to_string_lossy(&pretty_value.as_string().ok_or_else(|| {
                spec_error(format!(
                    "Thunk.pretty is not a string: {}",
                    pretty_value.display()
                ))
            })?);
        let func_id = insert_handle(JsValue::from(apply_object));
        return Ok(JsFormula::FormulaThunk(FormulaThunk {
            func_id,
            pretty: pretty.into(),
        }));
    }

    if is_instance(&prototypes.not) {
        let sub_val = object
            .get(js_string!("subformula"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let subformula =
            syntax_from_value(&sub_val, prototypes, context, insert_handle)?;
        return Ok(JsFormula::FormulaNot(FormulaNot {
            subformula: Box::new(subformula),
        }));
    }

    if is_instance(&prototypes.and) {
        let left_val = object
            .get(js_string!("left"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let right_val = object
            .get(js_string!("right"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let left =
            syntax_from_value(&left_val, prototypes, context, insert_handle)?;
        let right =
            syntax_from_value(&right_val, prototypes, context, insert_handle)?;
        return Ok(JsFormula::FormulaAnd(FormulaAnd {
            left: Box::new(left),
            right: Box::new(right),
        }));
    }

    if is_instance(&prototypes.or) {
        let left_val = object
            .get(js_string!("left"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let right_val = object
            .get(js_string!("right"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let left =
            syntax_from_value(&left_val, prototypes, context, insert_handle)?;
        let right =
            syntax_from_value(&right_val, prototypes, context, insert_handle)?;
        return Ok(JsFormula::FormulaOr(FormulaOr {
            left: Box::new(left),
            right: Box::new(right),
        }));
    }

    if is_instance(&prototypes.implies) {
        let left_val = object
            .get(js_string!("left"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let right_val = object
            .get(js_string!("right"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let left =
            syntax_from_value(&left_val, prototypes, context, insert_handle)?;
        let right =
            syntax_from_value(&right_val, prototypes, context, insert_handle)?;
        return Ok(JsFormula::FormulaImplies(FormulaImplies {
            left: Box::new(left),
            right: Box::new(right),
        }));
    }

    if is_instance(&prototypes.next) {
        let sub_val = object
            .get(js_string!("subformula"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let subformula =
            syntax_from_value(&sub_val, prototypes, context, insert_handle)?;
        return Ok(JsFormula::FormulaNext(FormulaNext {
            subformula: Box::new(subformula),
        }));
    }

    if is_instance(&prototypes.always) {
        let sub_val = object
            .get(js_string!("subformula"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let subformula =
            syntax_from_value(&sub_val, prototypes, context, insert_handle)?;
        let bound_millis = optional_duration_from_js(
            object
                .get(js_string!("boundMillis"), context)
                .map_err(|e| boa_error_to_js_error(e, context))?,
        )?;
        return Ok(JsFormula::FormulaAlways(FormulaAlways {
            subformula: Box::new(subformula),
            bound_millis,
        }));
    }

    if is_instance(&prototypes.eventually) {
        let sub_val = object
            .get(js_string!("subformula"), context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        let subformula =
            syntax_from_value(&sub_val, prototypes, context, insert_handle)?;
        let bound_millis = optional_duration_from_js(
            object
                .get(js_string!("boundMillis"), context)
                .map_err(|e| boa_error_to_js_error(e, context))?,
        )?;
        return Ok(JsFormula::FormulaEventually(FormulaEventually {
            subformula: Box::new(subformula),
            bound_millis,
        }));
    }

    Err(spec_error(format!(
        "can't convert to formula: {}",
        value.display()
    )))
}

fn resolve_bombadil_module(context: &mut Context) -> Result<JsObject, JsError> {
    let require_fn = context
        .global_object()
        .get(js_string!("__bombadilRequire"), context)
        .map_err(|e| boa_error_to_js_error(e, context))?
        .as_callable()
        .ok_or_else(|| spec_error("__bombadilRequire is not a function"))?;

    let bombadil_exports_value = require_fn
        .call(
            &JsValue::undefined(),
            &[js_string!("@antithesishq/bombadil").into()],
            context,
        )
        .map_err(|e| boa_error_to_js_error(e, context))?;

    bombadil_exports_value
        .as_object()
        .ok_or_else(|| spec_error("bombadil exports is not an object"))
}

fn collect_extractors(
    runtime: &JsObject,
    context: &mut Context,
) -> Result<Vec<JsObject>, JsError> {
    let extractors_value = runtime
        .get(js_string!("extractors"), context)
        .map_err(|e| boa_error_to_js_error(e, context))?;
    let extractors_obj = extractors_value.as_object().ok_or_else(|| {
        spec_error(format!(
            "extractors is not an object, it is {}",
            extractors_value.type_of()
        ))
    })?;
    let extractors_array = JsArray::from_object(extractors_obj)
        .map_err(|e| boa_error_to_js_error(e, context))?;
    let length = extractors_array
        .length(context)
        .map_err(|e| boa_error_to_js_error(e, context))?;
    let mut extractors = Vec::with_capacity(length as usize);
    for i in 0..length {
        let obj = extractors_array
            .at(i as i64, context)
            .map_err(|e| boa_error_to_js_error(e, context))?
            .as_object()
            .ok_or_else(|| spec_error("extractor is not an object"))?;
        extractors.push(obj);
    }
    Ok(extractors)
}

pub fn load_bombadil_spec_inner(
    state: &mut RuntimeState,
    bundle_code: &str,
) -> Result<LoadedSpec, JsError> {
    let specification_exports_value = state
        .context
        .eval(Source::from_bytes(bundle_code))
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
    let specification_exports_obj = specification_exports_value
        .as_object()
        .ok_or_else(|| spec_error("specification exports is not an object"))?;

    let bombadil_exports_obj = resolve_bombadil_module(&mut state.context)?;
    let bombadil_exports = BombadilExports::from_object(
        &bombadil_exports_obj,
        &mut state.context,
    )?;

    let export_keys = specification_exports_obj
        .own_property_keys(&mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

    let mut properties: Vec<NamedFormula> = Vec::new();
    let mut action_generator_refs: Vec<ActionGeneratorRef> = Vec::new();
    let mut action_generators: HashMap<i64, ActionGeneratorEntry> =
        HashMap::new();
    let mut next_generator_id: i64 = 1;
    let mut inserted_handles: Vec<i64> = Vec::new();

    let load_result: Result<Vec<JsObject>, JsError> = (|| {
        for key in export_keys {
            let value = specification_exports_obj
                .get(key.clone(), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

            let is_formula = value
                .instance_of(&bombadil_exports.formula, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            if is_formula {
                let mut insert_handle = |val: JsValue| {
                    let id = state.handle_table.insert(val);
                    inserted_handles.push(id);
                    id
                };
                let formula = syntax_from_value(
                    &value,
                    &bombadil_exports.prototypes,
                    &mut state.context,
                    &mut insert_handle,
                )?;
                properties.push(NamedFormula {
                    name: key.to_string().into(),
                    formula,
                });
                continue;
            }

            let is_action_gen = value
                .instance_of(
                    &bombadil_exports.action_generator,
                    &mut state.context,
                )
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            if is_action_gen {
                let key_str = key.to_string();
                let object = value.as_object().ok_or_else(|| {
                    spec_error(format!(
                        "action generator {key_str} is not an object, it is {}",
                        value.type_of()
                    ))
                })?;
                let function = object
                    .get(js_string!("generate"), &mut state.context)
                    .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                    .as_object()
                    .ok_or_else(|| {
                        spec_error(format!(
                            "action {key_str} is not a function, it is {}",
                            value.type_of()
                        ))
                    })?;
                let id = next_generator_id;
                next_generator_id += 1;
                action_generators.insert(
                    id,
                    ActionGeneratorEntry {
                        name: key_str.clone(),
                        this: value.clone(),
                        function,
                    },
                );
                action_generator_refs.push(ActionGeneratorRef {
                    name: key_str.into(),
                    id,
                });
                continue;
            }

            if let PropertyKey::Symbol(ref symbol) = key
                && let Some(description) = symbol.description()
                && description == js_string!("Symbol.toStringTag")
            {
                continue;
            }
            if IGNORED_STRING_EXPORTS.contains(&key.to_string().as_str()) {
                continue;
            }

            return Err(spec_error(format!(
                "export {:?} is of unknown type ({}): {}",
                key.to_string(),
                value.type_of(),
                value.display()
            )));
        }

        collect_extractors(&bombadil_exports.runtime, &mut state.context)
    })();

    let extractors = match load_result {
        Ok(extractors) => extractors,
        Err(err) => {
            for id in inserted_handles {
                state.handle_table.release(id);
            }
            return Err(err);
        }
    };
    let extractor_count = extractors.len() as i64;
    let runtime = bombadil_exports.runtime.clone();

    state.bombadil = Some(BombadilState {
        runtime,
        exports: Some(bombadil_exports),
        extractors,
        action_generators,
    });

    Ok(LoadedSpec {
        properties,
        action_generators: action_generator_refs,
        extractor_count,
    })
}

pub fn load_bombadil_runtime_inner(
    state: &mut RuntimeState,
    bundle_code: &str,
) -> Result<i64, JsError> {
    state
        .context
        .eval(Source::from_bytes(bundle_code))
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

    let bombadil_exports_obj = resolve_bombadil_module(&mut state.context)?;
    let runtime = bombadil_exports_obj
        .get(js_string!("runtime"), &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
        .as_object()
        .ok_or_else(|| spec_error("runtime is not an object"))?;

    let extractors =
        collect_extractors(&runtime, &mut state.context).unwrap_or_default();
    let extractor_count = extractors.len() as i64;

    state.bombadil = Some(BombadilState {
        runtime,
        exports: None,
        extractors,
        action_generators: HashMap::new(),
    });

    Ok(extractor_count)
}

pub fn update_extractors_inner(
    state: &mut RuntimeState,
    values: &[serde_json::Value],
) -> Result<(), JsError> {
    let extractors: Vec<JsObject> = state
        .bombadil
        .as_ref()
        .ok_or_else(|| spec_error("no Bombadil specification loaded"))?
        .extractors
        .clone();

    for (index, value) in values.iter().enumerate() {
        if let Some(extractor) = extractors.get(index) {
            let js_value = JsValue::from_json(value, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let method = extractor
                .get(js_string!("update"), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .as_callable()
                .ok_or_else(|| spec_error("update is not callable"))?;
            method
                .call(
                    &JsValue::from(extractor.clone()),
                    &[js_value],
                    &mut state.context,
                )
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
        }
    }
    Ok(())
}

pub fn eval_thunk_tracked_inner(
    state: &mut RuntimeState,
    thunk_id: i64,
) -> Result<ThunkEvalResult, JsError> {
    let thunk_fn = state
        .handle_table
        .get(thunk_id)
        .map_err(|_| {
            invalid_arg_error(format!("invalid thunk handle: {thunk_id}"))
        })?
        .clone()
        .as_callable()
        .ok_or_else(|| {
            spec_error(format!("thunk handle {thunk_id} is not callable"))
        })?;

    let runtime = state
        .bombadil
        .as_ref()
        .ok_or_else(|| spec_error("no Bombadil specification loaded"))?
        .runtime
        .clone();

    let start = runtime
        .get(js_string!("startTracking"), &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
        .as_callable()
        .ok_or_else(|| spec_error("startTracking is not callable"))?;

    let stop = runtime
        .get(js_string!("stopTracking"), &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
        .as_callable()
        .ok_or_else(|| spec_error("stopTracking is not callable"))?;

    start
        .call(&JsValue::from(runtime.clone()), &[], &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

    let call_result = thunk_fn
        .call(&JsValue::undefined(), &[], &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context));

    let accesses_js = stop
        .call(&JsValue::from(runtime), &[], &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

    let indices_array = JsArray::try_from_js(&accesses_js, &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
    let indices_len = indices_array
        .length(&mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
    let mut accessed_indices = Vec::with_capacity(indices_len as usize);
    for i in 0..indices_len {
        let item = indices_array
            .at(i as i64, &mut state.context)
            .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
        let index = usize::try_from_js(&item, &mut state.context)
            .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
        accessed_indices.push(index as i64);
    }

    let returned_value = call_result?;

    let mut inserted_handles: Vec<i64> = Vec::new();
    let formula_res = {
        let exports = state
            .bombadil
            .as_ref()
            .and_then(|b| b.exports.as_ref())
            .ok_or_else(|| {
                spec_error("no Bombadil specification exports loaded")
            })?;
        let mut insert_handle = |val: JsValue| {
            let id = state.handle_table.insert(val);
            inserted_handles.push(id);
            id
        };
        syntax_from_value(
            &returned_value,
            &exports.prototypes,
            &mut state.context,
            &mut insert_handle,
        )
    };
    let formula = match formula_res {
        Ok(formula) => formula,
        Err(err) => {
            for id in inserted_handles {
                state.handle_table.release(id);
            }
            return Err(err);
        }
    };

    Ok(ThunkEvalResult {
        accessed_indices,
        formula,
    })
}

pub fn generate_actions_inner(
    state: &mut RuntimeState,
    generator_id: i64,
) -> Result<serde_json::Value, JsError> {
    let (name, this_val, func) =
        {
            let bombadil = state.bombadil.as_ref().ok_or_else(|| {
                spec_error("no Bombadil specification loaded")
            })?;
            let entry = bombadil
                .action_generators
                .get(&generator_id)
                .ok_or_else(|| {
                    invalid_arg_error(format!(
                        "invalid action generator id: {generator_id}"
                    ))
                })?;
            (
                entry.name.clone(),
                entry.this.clone(),
                entry.function.clone(),
            )
        };

    let value = func
        .call(&this_val, &[], &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

    to_json_lossy(&value, &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
        .ok_or_else(|| {
            spec_error(format!("action generator {name} returned undefined"))
        })
}

pub fn run_extractors_value_inner(
    state: &mut RuntimeState,
    state_value: JsValue,
) -> Result<serde_json::Value, JsError> {
    let runtime = state
        .bombadil
        .as_ref()
        .ok_or_else(|| spec_error("no Bombadil runtime loaded"))?
        .runtime
        .clone();

    let run_extractors_fn = runtime
        .get(js_string!("runExtractors"), &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
        .as_callable()
        .ok_or_else(|| spec_error("runExtractors is not callable"))?;

    let result = run_extractors_fn
        .call(&JsValue::from(runtime), &[state_value], &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;

    to_json_lossy(&result, &mut state.context)
        .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
        .ok_or_else(|| spec_error("runExtractors returned undefined"))
}

// ── Terminal state JS builder (zero-copy Arc<GridSnapshot> from pty_ghostty) ─

#[derive(Clone, Copy)]
enum GridKind {
    Screen,
    Scrollback,
}

/// Captured by `row`/`rowText` JS closures so Boa reads directly out of the
/// shared `Arc<pty_ghostty::grid::GridSnapshot>` without copying the grid.
struct NativeGridCapture {
    frame: Arc<GridSnapshot>,
    kind: GridKind,
}

impl Finalize for NativeGridCapture {}

unsafe impl Trace for NativeGridCapture {
    empty_trace!();
}

impl NativeGridCapture {
    fn grid(&self) -> &NativeGrid {
        match self.kind {
            GridKind::Screen => &self.frame.screen,
            GridKind::Scrollback => &self.frame.scrollback,
        }
    }
}

fn row_index_arg(
    args: &[JsValue],
    rows_count: u16,
    context: &mut Context,
) -> JsResult<Option<usize>> {
    let index = match args.first() {
        Some(value) => value.to_u32(context)?,
        None => return Ok(None),
    };
    if index >= u32::from(rows_count) {
        return Ok(None);
    }
    Ok(Some(index as usize))
}

fn native_grid_row_text_at(
    _this: &JsValue,
    args: &[JsValue],
    capture: &NativeGridCapture,
    context: &mut Context,
) -> JsResult<JsValue> {
    let grid = capture.grid();
    let Some(row_index) = row_index_arg(args, grid.rows, context)? else {
        return Ok(JsValue::undefined());
    };
    let text = grid.row_text(row_index).unwrap_or_default();
    Ok(JsString::from(text.as_str()).into())
}

fn native_grid_row_at(
    _this: &JsValue,
    args: &[JsValue],
    capture: &NativeGridCapture,
    context: &mut Context,
) -> JsResult<JsValue> {
    let grid = capture.grid();
    let Some(row_index) = row_index_arg(args, grid.rows, context)? else {
        return Ok(JsValue::undefined());
    };
    let Some(slice) = grid.row_slice(row_index) else {
        return Ok(JsValue::undefined());
    };
    let row = JsArray::new(context)?;
    for cell in slice {
        let js_cell = native_cell_to_js(cell, context);
        row.push(js_cell, context)?;
    }
    Ok(row.into())
}

fn native_color_to_js(color: NativeColor, context: &mut Context) -> JsValue {
    match color {
        NativeColor::None => js_string!("None").into(),
        NativeColor::Palette(index) => ObjectInitializer::new(context)
            .property(
                js_string!("Palette"),
                JsValue::from(i32::from(index)),
                Attribute::all(),
            )
            .build()
            .into(),
        NativeColor::Rgb { r, g, b } => {
            let rgb = ObjectInitializer::new(context)
                .property(
                    js_string!("r"),
                    JsValue::from(i32::from(r)),
                    Attribute::all(),
                )
                .property(
                    js_string!("g"),
                    JsValue::from(i32::from(g)),
                    Attribute::all(),
                )
                .property(
                    js_string!("b"),
                    JsValue::from(i32::from(b)),
                    Attribute::all(),
                )
                .build();
            ObjectInitializer::new(context)
                .property(js_string!("RGB"), rgb, Attribute::all())
                .build()
                .into()
        }
    }
}

fn native_style_to_js(style: NativeStyle, context: &mut Context) -> JsValue {
    let fg = native_color_to_js(style.fg, context);
    let bg = native_color_to_js(style.bg, context);
    let ul_color = native_color_to_js(style.underline_color, context);
    let ul: JsValue = JsString::from(style.underline.as_js_name()).into();
    ObjectInitializer::new(context)
        .property(js_string!("foregroundColor"), fg, Attribute::all())
        .property(js_string!("backgroundColor"), bg, Attribute::all())
        .property(js_string!("underlineColor"), ul_color, Attribute::all())
        .property(js_string!("underline"), ul, Attribute::all())
        .property(
            js_string!("attributes"),
            JsValue::from(i32::from(style.attributes)),
            Attribute::all(),
        )
        .build()
        .into()
}

fn native_cell_to_js(cell: &NativeCell, context: &mut Context) -> JsValue {
    let (contents, wide) = match &cell.kind {
        NativeCellKind::Empty => (" ", false),
        NativeCellKind::Continuation => ("", false),
        NativeCellKind::Occupied { text, wide } => (text.as_str(), *wide),
    };
    let style = native_style_to_js(cell.style, context);
    ObjectInitializer::new(context)
        .property(
            js_string!("contents"),
            JsString::from(contents),
            Attribute::all(),
        )
        .property(js_string!("wide"), JsValue::from(wide), Attribute::all())
        .property(js_string!("style"), style, Attribute::all())
        .build()
        .into()
}

fn native_cursor_to_js(cursor: NativeCursor, context: &mut Context) -> JsValue {
    let position = ObjectInitializer::new(context)
        .property(
            js_string!("column"),
            JsValue::from(i32::from(cursor.col)),
            Attribute::all(),
        )
        .property(
            js_string!("row"),
            JsValue::from(i32::from(cursor.row)),
            Attribute::all(),
        )
        .build();
    let color = native_color_to_js(cursor.color, context);
    ObjectInitializer::new(context)
        .property(js_string!("position"), position, Attribute::all())
        .property(
            js_string!("visible"),
            JsValue::from(cursor.visible),
            Attribute::all(),
        )
        .property(
            js_string!("blinking"),
            JsValue::from(cursor.blinking),
            Attribute::all(),
        )
        .property(
            js_string!("visualStyle"),
            JsString::from(cursor.visual_style.as_js_name()),
            Attribute::all(),
        )
        .property(js_string!("color"), color, Attribute::all())
        .build()
        .into()
}

fn build_native_js_grid(
    frame: &Arc<GridSnapshot>,
    kind: GridKind,
    context: &mut Context,
) -> JsValue {
    let grid = match kind {
        GridKind::Screen => &frame.screen,
        GridKind::Scrollback => &frame.scrollback,
    };
    let size = ObjectInitializer::new(context)
        .property(
            js_string!("columns"),
            JsValue::from(i32::from(grid.cols)),
            Attribute::all(),
        )
        .property(
            js_string!("rows"),
            JsValue::from(i32::from(grid.rows)),
            Attribute::all(),
        )
        .build();
    // SAFETY: `NativeGridCapture` holds no Boa GC pointers (empty `Trace`).
    let row_fn = unsafe {
        NativeFunction::from_closure_with_captures(
            native_grid_row_at,
            NativeGridCapture {
                frame: Arc::clone(frame),
                kind,
            },
        )
    };
    let row_text_fn = unsafe {
        NativeFunction::from_closure_with_captures(
            native_grid_row_text_at,
            NativeGridCapture {
                frame: Arc::clone(frame),
                kind,
            },
        )
    };
    ObjectInitializer::new(context)
        .property(js_string!("size"), size, Attribute::all())
        .function(row_fn, js_string!("row"), 1)
        .function(row_text_fn, js_string!("rowText"), 1)
        .build()
        .into()
}

/// Builds the JS `TerminalState` object directly over a shared `Arc<GridSnapshot>`,
/// matching upstream `lib/bombadil-terminal/src/js.rs`.
pub fn terminal_frame_to_js(
    frame: Arc<GridSnapshot>,
    exit_status: &serde_json::Value,
    last_action: &serde_json::Value,
    context: &mut Context,
) -> Result<JsValue, JsError> {
    let grid = build_native_js_grid(&frame, GridKind::Screen, context);
    let scrollback =
        build_native_js_grid(&frame, GridKind::Scrollback, context);
    let cursor = native_cursor_to_js(frame.cursor, context);
    let exit_status_js = JsValue::from_json(exit_status, context)
        .map_err(|e| boa_error_to_js_error(e, context))?;
    let last_action_js = JsValue::from_json(last_action, context)
        .map_err(|e| boa_error_to_js_error(e, context))?;
    Ok(ObjectInitializer::new(context)
        .property(js_string!("grid"), grid, Attribute::all())
        .property(js_string!("scrollback"), scrollback, Attribute::all())
        .property(
            js_string!("scrollOffset"),
            i32::try_from(frame.scroll_offset)
                .map(JsValue::from)
                .unwrap_or_else(|_| JsValue::from(frame.scroll_offset as f64)),
            Attribute::all(),
        )
        .property(js_string!("cursor"), cursor, Attribute::all())
        .property(js_string!("exitStatus"), exit_status_js, Attribute::all())
        .property(js_string!("lastAction"), last_action_js, Attribute::all())
        .build()
        .into())
}
