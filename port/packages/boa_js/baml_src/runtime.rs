use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, OnceLock, mpsc};

use baml_boa_js::{
    Array, BamlStr, IntoBaml, Json, Ref, RustObject, Str, Throws, impls,
    root::{
        ConsoleEntry, ConsoleLevel, JsError, JsEvalResult, JsPropertyKey,
        LoadedSpec, StringKey, SymbolKey, ThunkEvalResult,
    },
};
use boa_engine::{
    Context, JsObject, JsValue, Module, NativeFunction, Source,
    context::ContextBuilder,
    js_string,
    object::ObjectInitializer,
    property::{Attribute, PropertyKey},
};

use crate::bombadil::{
    BombadilState, eval_thunk_tracked_inner, generate_actions_inner,
    load_bombadil_runtime_inner, load_bombadil_spec_inner,
    run_extractors_value_inner, terminal_frame_to_js, update_extractors_inner,
};
use crate::convert::{
    baml_json_array_to_serde, baml_json_ref_to_serde, boa_error_to_js_error,
    format_console_args, invalid_arg_error, js_value_to_eval_result,
    runtime_error, serde_to_baml_json, type_error, undefined_error,
};
use crate::surrogates::{
    json_parse_accept_lone_surrogates, to_json_lossy, to_string_lossy,
};

const WORKER_STACK_SIZE: usize = 8 * 1024 * 1024;
const WORKER_POOL_SIZE: usize = 4;

type Job = Box<dyn FnOnce(&mut RuntimeState) + Send>;

enum WorkerMsg {
    Create {
        id: u64,
        reply: mpsc::SyncSender<Result<(), JsError>>,
    },
    Run {
        id: u64,
        job: Job,
    },
    Destroy {
        id: u64,
    },
}

struct WorkerSlot {
    tx: OnceLock<mpsc::Sender<WorkerMsg>>,
}

impl WorkerSlot {
    const fn new() -> Self {
        Self {
            tx: OnceLock::new(),
        }
    }

    fn sender(
        &self,
        slot_idx: usize,
    ) -> Result<&mpsc::Sender<WorkerMsg>, JsError> {
        if let Some(tx) = self.tx.get() {
            return Ok(tx);
        }
        let (tx, rx) = mpsc::channel::<WorkerMsg>();
        std::thread::Builder::new()
            .name(format!("boa-js-worker-{slot_idx}"))
            .stack_size(WORKER_STACK_SIZE)
            .spawn(move || {
                let mut runtimes: HashMap<u64, RuntimeState> = HashMap::new();
                while let Ok(msg) = rx.recv() {
                    match msg {
                        WorkerMsg::Create { id, reply } => {
                            match RuntimeState::new() {
                                Ok(state) => {
                                    runtimes.insert(id, state);
                                    let _ = reply.send(Ok(()));
                                }
                                Err(err) => {
                                    let _ = reply.send(Err(err));
                                }
                            }
                        }
                        WorkerMsg::Run { id, job } => {
                            if let Some(state) = runtimes.get_mut(&id) {
                                job(state);
                            }
                        }
                        WorkerMsg::Destroy { id } => {
                            runtimes.remove(&id);
                        }
                    }
                }
            })
            .map_err(|e| {
                runtime_error(format!("failed to spawn JS worker thread: {e}"))
            })?;
        // If two threads raced to initialize the same slot, the second thread's
        // channel drops immediately so its extra worker thread exits cleanly.
        let _ = self.tx.set(tx);
        Ok(self.tx.get().expect("worker slot initialized"))
    }
}

static WORKER_POOL: [WorkerSlot; WORKER_POOL_SIZE] = [
    WorkerSlot::new(),
    WorkerSlot::new(),
    WorkerSlot::new(),
    WorkerSlot::new(),
];
static NEXT_RUNTIME_ID: AtomicU64 = AtomicU64::new(1);

pub struct HandleEntry {
    pub value: JsValue,
    pub refcount: usize,
}

pub struct HandleTable {
    handles: HashMap<i64, HandleEntry>,
    object_handles: HashMap<JsObject, i64>,
    next_handle: i64,
}

impl HandleTable {
    pub fn new() -> Self {
        Self {
            handles: HashMap::new(),
            object_handles: HashMap::new(),
            next_handle: 1,
        }
    }

    pub fn insert(&mut self, value: JsValue) -> i64 {
        if let Some(obj) = value.as_object() {
            if let Some(&id) = self.object_handles.get(&obj)
                && let Some(entry) = self.handles.get_mut(&id)
            {
                entry.refcount += 1;
                return id;
            }
            let id = self.next_handle;
            self.next_handle += 1;
            self.handles.insert(id, HandleEntry { value, refcount: 1 });
            self.object_handles.insert(obj, id);
            return id;
        }
        let id = self.next_handle;
        self.next_handle += 1;
        self.handles.insert(id, HandleEntry { value, refcount: 1 });
        id
    }

    pub fn get(&self, handle: i64) -> Result<&JsValue, JsError> {
        self.handles
            .get(&handle)
            .map(|entry| &entry.value)
            .ok_or_else(|| {
                invalid_arg_error(format!("invalid JS handle: {handle}"))
            })
    }

    pub fn get_object(&self, handle: i64) -> Result<JsObject, JsError> {
        let val = self.get(handle)?;
        val.as_object().ok_or_else(|| {
            type_error(format!(
                "handle {handle} is not an object (type is {})",
                val.type_of()
            ))
        })
    }

    pub fn release(&mut self, handle: i64) -> bool {
        let Some(entry) = self.handles.get_mut(&handle) else {
            return false;
        };
        if entry.refcount > 1 {
            entry.refcount -= 1;
            return true;
        }
        if let Some(removed) = self.handles.remove(&handle)
            && let Some(obj) = removed.value.as_object()
        {
            self.object_handles.remove(&obj);
        }
        true
    }

    pub fn len(&self) -> usize {
        self.handles.len()
    }
}

pub struct RuntimeState {
    pub context: Context,
    pub handle_table: HandleTable,
    pub console_logs: Rc<RefCell<Vec<ConsoleEntry>>>,
    pub bombadil: Option<BombadilState>,
}

impl RuntimeState {
    fn new() -> Result<Self, JsError> {
        let mut context = ContextBuilder::default().build().map_err(|e| {
            runtime_error(format!("failed to build Boa context: {e}"))
        })?;
        json_parse_accept_lone_surrogates(&mut context)
            .map_err(|e| boa_error_to_js_error(e, &mut context))?;

        let console_logs: Rc<RefCell<Vec<ConsoleEntry>>> =
            Rc::new(RefCell::new(Vec::new()));
        install_console(&mut context, &console_logs)?;

        Ok(Self {
            context,
            handle_table: HandleTable::new(),
            console_logs,
            bombadil: None,
        })
    }

    pub fn insert_handle(&mut self, value: JsValue) -> i64 {
        self.handle_table.insert(value)
    }

    pub fn get_handle(&self, handle: i64) -> Result<&JsValue, JsError> {
        self.handle_table.get(handle)
    }

    pub fn get_object_handle(&self, handle: i64) -> Result<JsObject, JsError> {
        self.handle_table.get_object(handle)
    }
}

fn install_console(
    context: &mut Context,
    logs: &Rc<RefCell<Vec<ConsoleEntry>>>,
) -> Result<(), JsError> {
    let make_logger =
        |level: ConsoleLevel, logs: Rc<RefCell<Vec<ConsoleEntry>>>| {
            // SAFETY: `Rc<RefCell<Vec<ConsoleEntry>>>` holds no Boa GC pointers.
            unsafe {
                NativeFunction::from_closure(move |_this, args, _context| {
                    let message = format_console_args(args);
                    logs.borrow_mut().push(ConsoleEntry {
                        level,
                        message: message.into(),
                    });
                    Ok(JsValue::undefined())
                })
            }
        };

    let console_obj = ObjectInitializer::new(context)
        .function(
            make_logger(ConsoleLevel::Log, Rc::clone(logs)),
            js_string!("log"),
            0,
        )
        .function(
            make_logger(ConsoleLevel::Warn, Rc::clone(logs)),
            js_string!("warn"),
            0,
        )
        .function(
            make_logger(ConsoleLevel::Error, Rc::clone(logs)),
            js_string!("error"),
            0,
        )
        .build();

    context
        .register_global_property(
            js_string!("console"),
            console_obj,
            Attribute::all(),
        )
        .map_err(|e| boa_error_to_js_error(e, context))?;
    Ok(())
}

/// Persistent, thread-safe Boa JavaScript runtime pinned to one worker in
/// [`WORKER_POOL`] so `boa_gc`'s thread-local GC heap stays bound to a single
/// OS thread without spawning an 8 MB thread per runtime or blocking on `Drop`.
pub struct JsRuntime {
    id: u64,
    slot: usize,
}

impl Drop for JsRuntime {
    fn drop(&mut self) {
        if let Some(tx) = WORKER_POOL[self.slot].tx.get() {
            let _ = tx.send(WorkerMsg::Destroy { id: self.id });
        }
    }
}

impl JsRuntime {
    fn dispatch<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut RuntimeState) -> Result<T, JsError> + Send + 'static,
    ) -> Result<T, Throws<JsError>> {
        let (reply_tx, reply_rx) = mpsc::sync_channel::<Result<T, JsError>>(1);
        let job: Job = Box::new(move |state: &mut RuntimeState| {
            let result = f(state);
            let _ = reply_tx.send(result);
        });
        let tx = WORKER_POOL[self.slot].sender(self.slot)?;
        tx.send(WorkerMsg::Run { id: self.id, job })
            .map_err(|_| runtime_error("JS runtime worker stopped"))?;
        let result = reply_rx.recv().map_err(|_| {
            runtime_error("JS runtime worker terminated unexpectedly")
        })?;
        result.map_err(Throws::from)
    }

    fn dispatch_infallible<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut RuntimeState) -> T + Send + 'static,
        default: T,
    ) -> T {
        let (reply_tx, reply_rx) = mpsc::sync_channel::<T>(1);
        let job: Job = Box::new(move |state: &mut RuntimeState| {
            let _ = reply_tx.send(f(state));
        });
        let sent = WORKER_POOL[self.slot].tx.get().is_some_and(|tx| {
            tx.send(WorkerMsg::Run { id: self.id, job }).is_ok()
        });
        if !sent {
            return default;
        }
        reply_rx.recv().unwrap_or(default)
    }
}

fn json_args_to_js(
    args: &[serde_json::Value],
    context: &mut Context,
) -> Result<Vec<JsValue>, JsError> {
    let mut js_args = Vec::with_capacity(args.len());
    for arg in args {
        let val = JsValue::from_json(arg, context)
            .map_err(|e| boa_error_to_js_error(e, context))?;
        js_args.push(val);
    }
    Ok(js_args)
}

impl impls::root::JsRuntime for JsRuntime {
    fn new() -> Result<Arc<Self>, Throws<JsError>> {
        let id = NEXT_RUNTIME_ID.fetch_add(1, Ordering::Relaxed);
        let slot = (id as usize) % WORKER_POOL_SIZE;
        let tx = WORKER_POOL[slot].sender(slot)?;
        let (init_tx, init_rx) = mpsc::sync_channel::<Result<(), JsError>>(1);
        tx.send(WorkerMsg::Create { id, reply: init_tx })
            .map_err(|_| {
                runtime_error("JS worker thread stopped during init")
            })?;
        match init_rx.recv() {
            Ok(Ok(())) => Ok(Arc::new(Self { id, slot })),
            Ok(Err(err)) => Err(err.into()),
            Err(_) => {
                Err(runtime_error("JS worker thread exited during init").into())
            }
        }
    }

    fn eval(self: Arc<Self>, code: BamlStr) -> Result<(), Throws<JsError>> {
        let code = code.to_string();
        self.dispatch(move |state| {
            state
                .context
                .eval(Source::from_bytes(&code))
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(())
        })
    }

    fn eval_value(
        self: Arc<Self>,
        code: BamlStr,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let code = code.to_string();
        self.dispatch(move |state| {
            let value = state
                .context
                .eval(Source::from_bytes(&code))
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&value, &mut state.context)
        })
    }

    fn eval_json(
        self: Arc<Self>,
        code: BamlStr,
    ) -> Result<impl IntoBaml<Json>, Throws<JsError>> {
        let code = code.to_string();
        self.dispatch(move |state| {
            let value = state
                .context
                .eval(Source::from_bytes(&code))
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let json = to_json_lossy(&value, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .ok_or_else(|| {
                    undefined_error("evaluated expression returned undefined")
                })?;
            Ok(serde_to_baml_json(json))
        })
    }

    fn eval_string(
        self: Arc<Self>,
        code: BamlStr,
    ) -> Result<BamlStr, Throws<JsError>> {
        let code = code.to_string();
        self.dispatch(move |state| {
            let value = state
                .context
                .eval(Source::from_bytes(&code))
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let js_str = value
                .to_string(&mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(to_string_lossy(&js_str).into())
        })
    }

    fn eval_handle(
        self: Arc<Self>,
        code: BamlStr,
    ) -> Result<i64, Throws<JsError>> {
        let code = code.to_string();
        self.dispatch(move |state| {
            let value = state
                .context
                .eval(Source::from_bytes(&code))
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(state.insert_handle(value))
        })
    }

    fn eval_module(
        self: Arc<Self>,
        code: BamlStr,
    ) -> Result<i64, Throws<JsError>> {
        let code = code.to_string();
        self.dispatch(move |state| {
            let module = Module::parse(
                Source::from_bytes(&code),
                None,
                &mut state.context,
            )
            .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let promise = module.load_link_evaluate(&mut state.context);
            state
                .context
                .run_jobs()
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            if let boa_engine::builtins::promise::PromiseState::Rejected(
                reason,
            ) = promise.state()
            {
                let err = boa_engine::JsError::from_opaque(reason);
                return Err(boa_error_to_js_error(err, &mut state.context));
            }
            let namespace = module.namespace(&mut state.context);
            Ok(state.insert_handle(JsValue::from(namespace)))
        })
    }

    fn set_global_json(
        self: Arc<Self>,
        name: BamlStr,
        value: Ref<'_, Json>,
    ) -> Result<(), Throws<JsError>> {
        let name = name.to_string();
        let json_val = baml_json_ref_to_serde(value);
        self.dispatch(move |state| {
            let js_val = JsValue::from_json(&json_val, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            state
                .context
                .register_global_property(
                    js_string!(name.as_str()),
                    js_val,
                    Attribute::all(),
                )
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(())
        })
    }

    fn get_global_value(
        self: Arc<Self>,
        name: BamlStr,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let name = name.to_string();
        self.dispatch(move |state| {
            let val = state
                .context
                .global_object()
                .get(js_string!(name.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&val, &mut state.context)
        })
    }

    fn get_global_json(
        self: Arc<Self>,
        name: BamlStr,
    ) -> Result<impl IntoBaml<Json>, Throws<JsError>> {
        let name = name.to_string();
        self.dispatch(move |state| {
            let val = state
                .context
                .global_object()
                .get(js_string!(name.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let json = to_json_lossy(&val, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .ok_or_else(|| {
                    undefined_error(format!("global `{name}` is undefined"))
                })?;
            Ok(serde_to_baml_json(json))
        })
    }

    fn has_global(
        self: Arc<Self>,
        name: BamlStr,
    ) -> Result<bool, Throws<JsError>> {
        let name = name.to_string();
        self.dispatch(move |state| {
            state
                .context
                .global_object()
                .has_property(js_string!(name.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))
        })
    }

    fn delete_global(
        self: Arc<Self>,
        name: BamlStr,
    ) -> Result<bool, Throws<JsError>> {
        let name = name.to_string();
        self.dispatch(move |state| {
            state
                .context
                .global_object()
                .delete_property_or_throw(
                    js_string!(name.as_str()),
                    &mut state.context,
                )
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))
        })
    }

    fn set_global_handle(
        self: Arc<Self>,
        name: BamlStr,
        handle: i64,
    ) -> Result<(), Throws<JsError>> {
        let name = name.to_string();
        self.dispatch(move |state| {
            let val = state.get_handle(handle)?.clone();
            state
                .context
                .register_global_property(
                    js_string!(name.as_str()),
                    val,
                    Attribute::all(),
                )
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(())
        })
    }

    fn get_global_handle(
        self: Arc<Self>,
        name: BamlStr,
    ) -> Result<i64, Throws<JsError>> {
        let name = name.to_string();
        self.dispatch(move |state| {
            let val = state
                .context
                .global_object()
                .get(js_string!(name.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(state.insert_handle(val))
        })
    }

    fn call_global<'a>(
        self: Arc<Self>,
        name: BamlStr,
        args: Ref<'a, Array<Json>>,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let name = name.to_string();
        let args_serde = baml_json_array_to_serde(args);
        self.dispatch(move |state| {
            let func = state
                .context
                .global_object()
                .get(js_string!(name.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .as_callable()
                .ok_or_else(|| {
                    type_error(format!("global `{name}` is not callable"))
                })?;
            let js_args = json_args_to_js(&args_serde, &mut state.context)?;
            let result = func
                .call(&JsValue::undefined(), &js_args, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&result, &mut state.context)
        })
    }

    fn call_path<'a>(
        self: Arc<Self>,
        path: Ref<'a, Array<Str>>,
        args: Ref<'a, Array<Json>>,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let segments: Vec<String> =
            path.iter().map(|s| s.to_string()).collect();
        let args_serde = baml_json_array_to_serde(args);
        self.dispatch(move |state| {
            let Some((last, parents)) = segments.split_last() else {
                return Err(invalid_arg_error(
                    "call_path requires a non-empty path",
                ));
            };
            let mut receiver = state.context.global_object();
            for segment in parents {
                let next = receiver
                    .get(js_string!(segment.as_str()), &mut state.context)
                    .map_err(|e| {
                        boa_error_to_js_error(e, &mut state.context)
                    })?;
                receiver = next.as_object().ok_or_else(|| {
                    type_error(format!(
                        "path segment `{segment}` is not an object"
                    ))
                })?;
            }
            let func = receiver
                .get(js_string!(last.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .as_callable()
                .ok_or_else(|| {
                    type_error(format!(
                        "`{}` is not callable",
                        segments.join(".")
                    ))
                })?;
            let this_val = if parents.is_empty() {
                JsValue::undefined()
            } else {
                JsValue::from(receiver)
            };
            let js_args = json_args_to_js(&args_serde, &mut state.context)?;
            let result = func
                .call(&this_val, &js_args, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&result, &mut state.context)
        })
    }

    fn handle_to_value(
        self: Arc<Self>,
        handle: i64,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        self.dispatch(move |state| {
            let val = state.get_handle(handle)?.clone();
            js_value_to_eval_result(&val, &mut state.context)
        })
    }

    fn handle_type_of(
        self: Arc<Self>,
        handle: i64,
    ) -> Result<BamlStr, Throws<JsError>> {
        self.dispatch(move |state| {
            let val = state.get_handle(handle)?;
            Ok(val.type_of().into())
        })
    }

    fn handle_display(
        self: Arc<Self>,
        handle: i64,
    ) -> Result<BamlStr, Throws<JsError>> {
        self.dispatch(move |state| {
            let val = state.get_handle(handle)?;
            Ok(val.display().to_string().into())
        })
    }

    fn get_property_handle(
        self: Arc<Self>,
        handle: i64,
        key: BamlStr,
    ) -> Result<i64, Throws<JsError>> {
        let key = key.to_string();
        self.dispatch(move |state| {
            let obj = state.get_object_handle(handle)?;
            let val = obj
                .get(js_string!(key.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(state.insert_handle(val))
        })
    }

    fn get_property_value(
        self: Arc<Self>,
        handle: i64,
        key: BamlStr,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let key = key.to_string();
        self.dispatch(move |state| {
            let obj = state.get_object_handle(handle)?;
            let val = obj
                .get(js_string!(key.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&val, &mut state.context)
        })
    }

    fn set_property_json(
        self: Arc<Self>,
        handle: i64,
        key: BamlStr,
        value: Ref<'_, Json>,
    ) -> Result<(), Throws<JsError>> {
        let key = key.to_string();
        let json_val = baml_json_ref_to_serde(value);
        self.dispatch(move |state| {
            let obj = state.get_object_handle(handle)?;
            let js_val = JsValue::from_json(&json_val, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            obj.set(js_string!(key.as_str()), js_val, true, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(())
        })
    }

    fn set_property_handle(
        self: Arc<Self>,
        handle: i64,
        key: BamlStr,
        value_handle: i64,
    ) -> Result<(), Throws<JsError>> {
        let key = key.to_string();
        self.dispatch(move |state| {
            let obj = state.get_object_handle(handle)?;
            let val = state.get_handle(value_handle)?.clone();
            obj.set(js_string!(key.as_str()), val, true, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(())
        })
    }

    fn own_property_keys(
        self: Arc<Self>,
        handle: i64,
    ) -> Result<impl IntoBaml<Array<JsPropertyKey>>, Throws<JsError>> {
        self.dispatch(move |state| {
            let obj = state.get_object_handle(handle)?;
            let keys = obj
                .own_property_keys(&mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let out = keys
                .into_iter()
                .map(|key| match key {
                    PropertyKey::String(s) => {
                        JsPropertyKey::StringKey(StringKey {
                            name: to_string_lossy(&s).into(),
                        })
                    }
                    PropertyKey::Index(i) => {
                        JsPropertyKey::StringKey(StringKey {
                            name: i.get().to_string().into(),
                        })
                    }
                    PropertyKey::Symbol(sym) => {
                        JsPropertyKey::SymbolKey(SymbolKey {
                            description: sym
                                .description()
                                .map(|d| to_string_lossy(&d).into()),
                        })
                    }
                })
                .collect::<Vec<_>>();
            Ok(out)
        })
    }

    fn instance_of(
        self: Arc<Self>,
        handle: i64,
        constructor_handle: i64,
    ) -> Result<bool, Throws<JsError>> {
        self.dispatch(move |state| {
            let val = state.get_handle(handle)?.clone();
            let ctor = state.get_handle(constructor_handle)?.clone();
            val.instance_of(&ctor, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))
        })
    }

    fn has_prototype_of(
        self: Arc<Self>,
        handle: i64,
        constructor_handle: i64,
    ) -> Result<bool, Throws<JsError>> {
        self.dispatch(move |state| {
            let obj = state.get_object_handle(handle)?;
            let ctor = state.get_object_handle(constructor_handle)?;
            let ctor_proto = ctor
                .get(js_string!("prototype"), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .as_object()
                .ok_or_else(|| {
                    type_error("constructor has no prototype object")
                })?;
            Ok(obj
                .prototype()
                .as_ref()
                .is_some_and(|p| JsObject::equals(p, &ctor_proto)))
        })
    }

    fn call_handle<'a>(
        self: Arc<Self>,
        fn_handle: i64,
        this_handle: Option<i64>,
        args: Ref<'a, Array<Json>>,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let args_serde = baml_json_array_to_serde(args);
        self.dispatch(move |state| {
            let func = state.get_handle(fn_handle)?.as_callable().ok_or_else(
                || type_error(format!("handle {fn_handle} is not callable")),
            )?;
            let this_val = match this_handle {
                Some(id) => state.get_handle(id)?.clone(),
                None => JsValue::undefined(),
            };
            let js_args = json_args_to_js(&args_serde, &mut state.context)?;
            let result = func
                .call(&this_val, &js_args, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&result, &mut state.context)
        })
    }

    fn call_handle_raw(
        self: Arc<Self>,
        fn_handle: i64,
        this_handle: Option<i64>,
        arg_handles: Ref<'_, Array<i64>>,
    ) -> Result<i64, Throws<JsError>> {
        let arg_ids: Vec<i64> = arg_handles.iter().collect();
        self.dispatch(move |state| {
            let func = state.get_handle(fn_handle)?.as_callable().ok_or_else(
                || type_error(format!("handle {fn_handle} is not callable")),
            )?;
            let this_val = match this_handle {
                Some(id) => state.get_handle(id)?.clone(),
                None => JsValue::undefined(),
            };
            let mut js_args = Vec::with_capacity(arg_ids.len());
            for id in arg_ids {
                js_args.push(state.get_handle(id)?.clone());
            }
            let result = func
                .call(&this_val, &js_args, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            Ok(state.insert_handle(result))
        })
    }

    fn call_method<'a>(
        self: Arc<Self>,
        obj_handle: i64,
        method: BamlStr,
        args: Ref<'a, Array<Json>>,
    ) -> Result<impl IntoBaml<JsEvalResult>, Throws<JsError>> {
        let method = method.to_string();
        let args_serde = baml_json_array_to_serde(args);
        self.dispatch(move |state| {
            let obj = state.get_object_handle(obj_handle)?;
            let func = obj
                .get(js_string!(method.as_str()), &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?
                .as_callable()
                .ok_or_else(|| {
                    type_error(format!("method `{method}` is not callable"))
                })?;
            let js_args = json_args_to_js(&args_serde, &mut state.context)?;
            let result = func
                .call(&JsValue::from(obj), &js_args, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            js_value_to_eval_result(&result, &mut state.context)
        })
    }

    fn release_handle(self: Arc<Self>, handle: i64) -> bool {
        self.dispatch_infallible(
            move |state| state.handle_table.release(handle),
            false,
        )
    }

    fn handle_count(self: Arc<Self>) -> i64 {
        self.dispatch_infallible(|state| state.handle_table.len() as i64, 0)
    }

    fn drain_console_logs(
        self: Arc<Self>,
    ) -> impl IntoBaml<Array<ConsoleEntry>> {
        self.dispatch_infallible(
            |state| std::mem::take(&mut *state.console_logs.borrow_mut()),
            Vec::new(),
        )
    }

    fn console_logs(self: Arc<Self>) -> impl IntoBaml<Array<ConsoleEntry>> {
        self.dispatch_infallible(
            |state| state.console_logs.borrow().clone(),
            Vec::new(),
        )
    }

    fn load_bombadil_spec(
        self: Arc<Self>,
        bundle_code: BamlStr,
    ) -> Result<impl IntoBaml<LoadedSpec>, Throws<JsError>> {
        let bundle_code = bundle_code.to_string();
        self.dispatch(move |state| {
            load_bombadil_spec_inner(state, &bundle_code)
        })
    }

    fn load_bombadil_runtime(
        self: Arc<Self>,
        bundle_code: BamlStr,
    ) -> Result<i64, Throws<JsError>> {
        let bundle_code = bundle_code.to_string();
        self.dispatch(move |state| {
            load_bombadil_runtime_inner(state, &bundle_code)
        })
    }

    fn update_extractors(
        self: Arc<Self>,
        values: Ref<'_, Array<Json>>,
    ) -> Result<(), Throws<JsError>> {
        let values_serde = baml_json_array_to_serde(values);
        self.dispatch(move |state| {
            update_extractors_inner(state, &values_serde)
        })
    }

    fn eval_thunk_tracked(
        self: Arc<Self>,
        thunk_id: i64,
    ) -> Result<impl IntoBaml<ThunkEvalResult>, Throws<JsError>> {
        self.dispatch(move |state| eval_thunk_tracked_inner(state, thunk_id))
    }

    fn generate_actions(
        self: Arc<Self>,
        generator_id: i64,
    ) -> Result<impl IntoBaml<Json>, Throws<JsError>> {
        self.dispatch(move |state| {
            let val = generate_actions_inner(state, generator_id)?;
            Ok(serde_to_baml_json(val))
        })
    }

    fn run_extractors<'a>(
        self: Arc<Self>,
        state_json: Ref<'a, Json>,
    ) -> Result<impl IntoBaml<Json>, Throws<JsError>> {
        let state_serde = baml_json_ref_to_serde(state_json);
        self.dispatch(move |state| {
            let js_state = JsValue::from_json(&state_serde, &mut state.context)
                .map_err(|e| boa_error_to_js_error(e, &mut state.context))?;
            let result = run_extractors_value_inner(state, js_state)?;
            Ok(serde_to_baml_json(result))
        })
    }

    fn run_extractors_with_handle(
        self: Arc<Self>,
        state_handle: i64,
    ) -> Result<impl IntoBaml<Json>, Throws<JsError>> {
        self.dispatch(move |state| {
            let js_state = state.get_handle(state_handle)?.clone();
            let result = run_extractors_value_inner(state, js_state)?;
            Ok(serde_to_baml_json(result))
        })
    }

    fn run_terminal_extractors<'a>(
        self: Arc<Self>,
        frame: RustObject,
        exit_status: Ref<'a, Json>,
        last_action: Ref<'a, Json>,
    ) -> Result<impl IntoBaml<Json>, Throws<JsError>> {
        let frame = frame.get::<pty_ghostty::grid::GridSnapshot>().ok_or_else(
            || invalid_arg_error("expected pty_ghostty.GridSnapshot"),
        )?;
        let exit_serde = baml_json_ref_to_serde(exit_status);
        let action_serde = baml_json_ref_to_serde(last_action);
        self.dispatch(move |state| {
            let js_state = terminal_frame_to_js(
                frame,
                &exit_serde,
                &action_serde,
                &mut state.context,
            )?;
            let result = run_extractors_value_inner(state, js_state)?;
            Ok(serde_to_baml_json(result))
        })
    }
}
