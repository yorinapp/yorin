//! One plugin engine: an rquickjs runtime + context on its own thread, an event loop over a channel, timers and the
//! `__novelHost` bridge of `shared/novel-runtime/README.md`.
//!
//! Adapted from `yorin-media-src/src/engine.rs` (the same loop): load order is `__novelHost` and `__PLUGIN_ID`, then
//! `prelude.js`, `vendor.js`, `runtime.js`, then the plugin through `__novelRuntime.load`, then `describe()`.

use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    rc::Rc,
    sync::mpsc,
    time::{Duration, Instant},
};

use base64::Engine as _;
use rquickjs::{
    function::{Func, This},
    prelude::Opt,
    Coerced, Context, Ctx, FromJs, Function, Object, Persistent, Runtime, Value,
};
use serde_json::{json, Map};
use tokio::sync::oneshot;
use yorin_net::NetError;

use crate::{
    check_runtime_pins, error_of, ireader::IReaderBundle, mana::ManaBundle, ChapterItem, Describe, HostEnv, Limits,
    NovelError, NovelItem, ProgressSink, ResolveProgress, SourceNovel, SourcePage, PRELUDE, RUNTIME, VENDOR,
};

type Reply = Result<String, NovelError>;
type ReplySlot = Rc<RefCell<Option<oneshot::Sender<Reply>>>>;

const FAR: Duration = Duration::from_secs(60 * 60 * 24 * 365);
/// A plugin request's default and largest timeouts.
const HTTP_TIMEOUT: Duration = Duration::from_secs(30);

enum Msg {
    Invoke {
        /// The caller's number for this call (a cancel names it).
        id: u64,
        method: String,
        args: String,
        timeout: Duration,
        reply: oneshot::Sender<Reply>,
        progress: Option<ProgressSink>,
    },
    /// Stops a call: its answer is dropped, and for `resolveBookFile` the runtime clears its timers.
    Cancel {
        id: u64,
    },
    HttpDone {
        id: u64,
        result: Result<String, String>,
    },
    Shutdown,
}

/// A loaded plugin. Dropping it stops its thread (timers and in-flight requests are dropped).
pub struct NovelEngine {
    tx: mpsc::Sender<Msg>,
    next_call: std::sync::atomic::AtomicU64,
    pub plugin_id: String,
    pub describe: Describe,
    limits: Limits,
}

impl Drop for NovelEngine {
    fn drop(&mut self) {
        let _ = self.tx.send(Msg::Shutdown);
    }
}

impl NovelEngine {
    /// Runs the load sequence on a new thread (blocking until `describe()` is back).
    pub fn load(source: &str, plugin_id: &str, env: HostEnv) -> Result<NovelEngine, NovelError> {
        check_runtime_pins().map_err(NovelError::Load)?;
        let (tx, rx) = mpsc::channel::<Msg>();
        let (ready_tx, ready_rx) = mpsc::channel::<Result<Describe, NovelError>>();
        let source = source.to_string();
        let id = plugin_id.to_string();
        let loop_tx = tx.clone();
        let limits = env.limits;
        std::thread::Builder::new()
            .name(format!("novel.{plugin_id}"))
            .stack_size(16 * 1024 * 1024)
            .spawn(move || run_thread(source, id, env, rx, loop_tx, ready_tx))
            .map_err(|e| NovelError::Load(e.to_string()))?;
        let describe = ready_rx
            .recv()
            .map_err(|_| NovelError::Load("the plugin thread stopped".into()))??;
        Ok(NovelEngine {
            tx,
            next_call: std::sync::atomic::AtomicU64::new(1),
            plugin_id: plugin_id.to_string(),
            describe,
            limits,
        })
    }

    /// `__novelRuntime.invoke(method, args)`: the plugin's value as JSON. A failure the runtime reports
    /// (`{"error":{kind,message}}`) is an `Err(NovelError::Call)`.
    pub async fn invoke(&self, method: &str, args: serde_json::Value) -> Result<serde_json::Value, NovelError> {
        self.invoke_with(method, args, None, None).await
    }

    /// [`invoke`](Self::invoke) with a progress sink (what the call reports through `@libs/progress`) and a cancel
    /// receiver: when it fires, or when this future is dropped, the call is stopped on the plugin's thread (its
    /// timers are cleared, its answer and later progress are dropped) and the result is `Cancelled`.
    pub async fn invoke_with(
        &self,
        method: &str,
        args: serde_json::Value,
        progress: Option<ProgressSink>,
        cancel: Option<&mut oneshot::Receiver<()>>,
    ) -> Result<serde_json::Value, NovelError> {
        /// Cancels the call when the caller goes away before the answer.
        struct Stop<'a> {
            tx: &'a mpsc::Sender<Msg>,
            id: u64,
            armed: bool,
        }
        impl Drop for Stop<'_> {
            fn drop(&mut self) {
                if self.armed {
                    let _ = self.tx.send(Msg::Cancel { id: self.id });
                }
            }
        }
        let (reply, mut rx) = oneshot::channel();
        let id = self.next_call.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        self.tx
            .send(Msg::Invoke {
                id,
                method: method.to_string(),
                args: args.to_string(),
                timeout: self.limits.call_timeout,
                reply,
                progress,
            })
            .map_err(|_| NovelError::Closed)?;
        let mut stop = Stop {
            tx: &self.tx,
            id,
            armed: true,
        };
        let answered = match cancel {
            Some(cancel) => tokio::select! {
                r = &mut rx => r,
                _ = cancel => return Err(NovelError::Cancelled),
            },
            None => rx.await,
        };
        stop.armed = false;
        let json = answered.map_err(|_| NovelError::Closed)??;
        let value: serde_json::Value = serde_json::from_str(&json).map_err(|e| NovelError::InvalidResult {
            method: method.to_string(),
            reason: e.to_string(),
        })?;
        match error_of(&value) {
            Some(error) => Err(error),
            None => Ok(value),
        }
    }

    async fn typed<T: serde::de::DeserializeOwned>(
        &self,
        method: &str,
        args: serde_json::Value,
    ) -> Result<T, NovelError> {
        let value = self.invoke(method, args).await?;
        serde_json::from_value(value).map_err(|e| NovelError::InvalidResult {
            method: method.to_string(),
            reason: e.to_string(),
        })
    }

    /// `popularNovels(page, {showLatestNovels, filters})`; `filters` is `{key: {type, value}}`.
    pub async fn popular_novels(
        &self,
        page: u32,
        show_latest: bool,
        filters: Option<serde_json::Value>,
    ) -> Result<Vec<NovelItem>, NovelError> {
        let mut options = Map::new();
        options.insert("showLatestNovels".into(), show_latest.into());
        if let Some(filters) = filters {
            options.insert("filters".into(), filters);
        }
        self.typed("popularNovels", json!([page, options])).await
    }

    pub async fn search_novels(&self, term: &str, page: u32) -> Result<Vec<NovelItem>, NovelError> {
        self.typed("searchNovels", json!([term, page])).await
    }

    pub async fn parse_novel(&self, path: &str) -> Result<SourceNovel, NovelError> {
        self.typed("parseNovel", json!([path])).await
    }

    /// The chapters of one page of a paged plugin (`page` as the plugin counts it, a string).
    pub async fn parse_page(&self, path: &str, page: &str) -> Result<Vec<ChapterItem>, NovelError> {
        Ok(self
            .typed::<SourcePage>("parsePage", json!([path, page]))
            .await?
            .chapters)
    }

    /// The chapter's HTML.
    pub async fn parse_chapter(&self, path: &str) -> Result<String, NovelError> {
        self.typed("parseChapter", json!([path])).await
    }

    pub async fn filter_suggestions(&self, key: &str, query: &str) -> Result<serde_json::Value, NovelError> {
        self.invoke("getFilterSuggestions", json!([key, query])).await
    }

    /// `getBookFiles(novelPath)`: the whole-book files the plugin offers (checked by the runtime: at most 20).
    pub async fn book_files(&self, path: &str) -> Result<Vec<crate::bookfile::BookFile>, NovelError> {
        self.typed("getBookFiles", json!([path])).await
    }

    /// `resolveBookFile(candidate, novelPath)`: the entry to download, resolved right before the download (never
    /// cached). Checked by the runtime like a `getBookFiles` entry.
    pub async fn resolve_book_file(
        &self,
        candidate: &crate::bookfile::BookFile,
        path: &str,
    ) -> Result<crate::bookfile::BookFile, NovelError> {
        self.resolve_book_file_with(candidate, path, None, None).await
    }

    /// [`resolve_book_file`](Self::resolve_book_file) that reports the plugin's progress to `progress` and stops when
    /// `cancel` fires (see [`invoke_with`](Self::invoke_with)).
    pub async fn resolve_book_file_with(
        &self,
        candidate: &crate::bookfile::BookFile,
        path: &str,
        progress: Option<ProgressSink>,
        cancel: Option<&mut oneshot::Receiver<()>>,
    ) -> Result<crate::bookfile::BookFile, NovelError> {
        let value = self
            .invoke_with("resolveBookFile", json!([candidate, path]), progress, cancel)
            .await?;
        serde_json::from_value(value).map_err(|e| NovelError::InvalidResult {
            method: "resolveBookFile".into(),
            reason: e.to_string(),
        })
    }

    /// The plugin's own `resolveUrl`, or `site/path`.
    pub async fn resolve_url(&self, path: &str, is_novel: bool) -> Result<String, NovelError> {
        self.typed("resolveUrl", json!([path, is_novel])).await
    }
}

struct PendingInvoke {
    /// Whether the runtime has a call to cancel (resolveBookFile with its timers).
    resolves: bool,
    deadline: Instant,
    method: String,
    timeout: Duration,
    reply: ReplySlot,
}

/// State the bridge shares with the loop (all on the plugin thread).
struct Shared {
    plugin_id: String,
    env: HostEnv,
    tx: mpsc::Sender<Msg>,
    next_id: Cell<u64>,
    http_callbacks: RefCell<HashMap<u64, Persistent<Function<'static>>>>,
    /// Timer id (the runtime's) to when it is due.
    timers: RefCell<HashMap<u64, Instant>>,
    /// Where the running resolveBookFile's progress goes (call id, sink).
    progress: RefCell<Option<(u64, ProgressSink)>>,
}

fn run_thread(
    source: String,
    plugin_id: String,
    env: HostEnv,
    rx: mpsc::Receiver<Msg>,
    tx: mpsc::Sender<Msg>,
    ready: mpsc::Sender<Result<Describe, NovelError>>,
) {
    let setup = || -> Result<(Runtime, Context), NovelError> {
        let rt = Runtime::new().map_err(|e| NovelError::Load(e.to_string()))?;
        rt.set_memory_limit(env.limits.memory_bytes);
        rt.set_max_stack_size(8 * 1024 * 1024);
        let ctx = Context::full(&rt).map_err(|e| NovelError::Load(e.to_string()))?;
        Ok((rt, ctx))
    };
    let (rt, context) = match setup() {
        Ok(v) => v,
        Err(e) => {
            let _ = ready.send(Err(e));
            return;
        }
    };
    let deadline = Rc::new(Cell::new(Instant::now() + FAR));
    {
        let deadline = deadline.clone();
        rt.set_interrupt_handler(Some(Box::new(move || Instant::now() > deadline.get())));
    }
    let shared = Rc::new(Shared {
        plugin_id: plugin_id.clone(),
        env: env.clone(),
        tx,
        next_id: Cell::new(1),
        http_callbacks: RefCell::new(HashMap::new()),
        timers: RefCell::new(HashMap::new()),
        progress: RefCell::new(None),
    });

    deadline.set(Instant::now() + env.limits.call_timeout);
    let loaded = context.with(|ctx| load(&ctx, &shared, &source));
    deadline.set(Instant::now() + FAR);
    match loaded {
        Ok(describe) => {
            let _ = ready.send(Ok(describe));
        }
        Err(e) => {
            let _ = ready.send(Err(e));
            return;
        }
    }

    let mut pending: HashMap<u64, PendingInvoke> = HashMap::new();
    loop {
        let now = Instant::now();
        let next_timer = shared.timers.borrow().values().copied().min();
        let next_deadline = pending.values().map(|p| p.deadline).min();
        let wait = [next_timer, next_deadline]
            .into_iter()
            .flatten()
            .min()
            .map(|at| at.saturating_duration_since(now))
            .unwrap_or(Duration::from_secs(3600));
        let msg = if wait.is_zero() {
            match rx.try_recv() {
                Ok(m) => Some(m),
                Err(mpsc::TryRecvError::Empty) => None,
                Err(mpsc::TryRecvError::Disconnected) => break,
            }
        } else {
            match rx.recv_timeout(wait) {
                Ok(m) => Some(m),
                Err(mpsc::RecvTimeoutError::Timeout) => None,
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            }
        };
        match msg {
            Some(Msg::Shutdown) => break,
            Some(Msg::Cancel { id }) => {
                if let Some(call) = pending.remove(&id) {
                    finish(&call.reply, Err(NovelError::Cancelled));
                    if call.resolves {
                        cancel_resolve(&context, &shared, &deadline, env.limits.call_timeout, id);
                    }
                }
            }
            Some(Msg::Invoke {
                id,
                method,
                args,
                timeout,
                reply,
                progress,
            }) => {
                let slot: ReplySlot = Rc::new(RefCell::new(Some(reply)));
                let resolves = method == "resolveBookFile";
                if resolves {
                    *shared.progress.borrow_mut() = progress.map(|sink| (id, sink));
                }
                pending.insert(
                    id,
                    PendingInvoke {
                        resolves,
                        deadline: Instant::now() + timeout,
                        method: method.clone(),
                        timeout,
                        reply: slot.clone(),
                    },
                );
                deadline.set(Instant::now() + timeout);
                let started = context.with(|ctx| start_invoke(&ctx, &method, &args, slot.clone()));
                deadline.set(Instant::now() + FAR);
                if let Err(message) = started {
                    finish(
                        &slot,
                        Err(NovelError::Call {
                            kind: crate::ErrorKind::Plugin,
                            message,
                            url: None,
                        }),
                    );
                }
            }
            Some(Msg::HttpDone { id, result }) => {
                let callback = shared.http_callbacks.borrow_mut().remove(&id);
                if let Some(callback) = callback {
                    deadline.set(Instant::now() + env.limits.call_timeout);
                    context.with(|ctx| call_back(&ctx, &shared, callback, result));
                    deadline.set(Instant::now() + FAR);
                }
            }
            None => {}
        }
        // Timers that are due, oldest first.
        loop {
            let now = Instant::now();
            let due = {
                let timers = shared.timers.borrow();
                timers
                    .iter()
                    .filter(|(_, at)| **at <= now)
                    .min_by_key(|(id, at)| (**at, **id))
                    .map(|(id, _)| *id)
            };
            let Some(id) = due else { break };
            shared.timers.borrow_mut().remove(&id);
            deadline.set(Instant::now() + env.limits.call_timeout);
            context.with(|ctx| {
                let fire: Result<Function, _> = ctx.globals().get("__fireTimer");
                if let Ok(fire) = fire {
                    if fire.call::<_, ()>((id as f64,)).is_err() {
                        let message = describe_exception(&ctx);
                        (shared.env.log)(&shared.plugin_id, "error", &format!("timer: {message}"));
                    }
                }
            });
            deadline.set(Instant::now() + FAR);
            drain(&context, &shared, &deadline, env.limits.call_timeout);
        }
        drain(&context, &shared, &deadline, env.limits.call_timeout);
        // Settle finished and timed-out calls.
        let now = Instant::now();
        let mut ended: Vec<(u64, bool, bool)> = Vec::new();
        pending.retain(|id, p| {
            if p.reply.borrow().is_none() {
                ended.push((*id, p.resolves, false));
                return false;
            }
            if now >= p.deadline {
                finish(
                    &p.reply,
                    Err(NovelError::Timeout {
                        method: p.method.clone(),
                        seconds: p.timeout.as_secs(),
                    }),
                );
                ended.push((*id, p.resolves, true));
                return false;
            }
            true
        });
        for (id, resolves, timed_out) in ended {
            if timed_out && resolves {
                cancel_resolve(&context, &shared, &deadline, env.limits.call_timeout, id);
            } else if shared.progress.borrow().as_ref().is_some_and(|(p, _)| *p == id) {
                *shared.progress.borrow_mut() = None;
            }
        }
    }
    shared.http_callbacks.borrow_mut().clear();
    shared.timers.borrow_mut().clear();
    drop(context);
    drop(rt);
}

/// Stops the runtime's running resolveBookFile (timers, late answers) and its progress.
fn cancel_resolve(context: &Context, shared: &Shared, deadline: &Cell<Instant>, limit: Duration, id: u64) {
    if shared.progress.borrow().as_ref().is_some_and(|(p, _)| *p == id) {
        *shared.progress.borrow_mut() = None;
    }
    deadline.set(Instant::now() + limit);
    context.with(|ctx| {
        let cancel: Result<Function, _> = ctx
            .globals()
            .get::<_, Object>("__novelRuntime")
            .and_then(|r| r.get("cancel"));
        if let Ok(cancel) = cancel {
            let _ = cancel.call::<_, ()>(());
        }
    });
    deadline.set(Instant::now() + FAR);
}

/// Runs promise jobs until none are left (a job that throws is logged; the rest continue).
fn drain(context: &Context, shared: &Shared, deadline: &Cell<Instant>, limit: Duration) {
    deadline.set(Instant::now() + limit);
    context.with(|ctx| loop {
        match ctx.drain_jobs() {
            Ok(()) => break,
            Err(_) => {
                let message = describe_exception(&ctx);
                (shared.env.log)(&shared.plugin_id, "error", &format!("unhandled job error: {message}"));
            }
        }
    });
    deadline.set(Instant::now() + FAR);
}

fn call_back(ctx: &Ctx<'_>, shared: &Shared, callback: Persistent<Function<'static>>, result: Result<String, String>) {
    let Ok(f) = callback.restore(ctx) else { return };
    // The shim accepts the response as a JSON string; a failure is `{"error": "..."}`.
    let text = result.unwrap_or_else(|e| json!({ "error": e }).to_string());
    if f.call::<_, ()>((text,)).is_err() {
        let message = describe_exception(ctx);
        (shared.env.log)(&shared.plugin_id, "error", &message);
    }
}

fn finish(slot: &ReplySlot, result: Reply) {
    if let Some(reply) = slot.borrow_mut().take() {
        let _ = reply.send(result);
    }
}

fn describe_exception(ctx: &Ctx<'_>) -> String {
    let value = ctx.catch();
    if let Some(ex) = value.as_exception() {
        let mut message = ex.message().unwrap_or_default();
        if let Some(stack) = ex.stack().filter(|s| !s.is_empty()) {
            message = format!("{message}\n{stack}");
        }
        if message.is_empty() {
            return "Unknown JavaScript error".into();
        }
        return message;
    }
    if value.is_undefined() || value.is_null() {
        return "The script was interrupted (time or memory limit)".into();
    }
    Coerced::<String>::from_js(ctx, value)
        .map(|c| c.0)
        .unwrap_or_else(|_| "Unknown JavaScript error".into())
}

fn load(ctx: &Ctx<'_>, shared: &Rc<Shared>, source: &str) -> Result<Describe, NovelError> {
    let fail = |what: &str, ctx: &Ctx<'_>| NovelError::Load(format!("{what}: {}", describe_exception(ctx)));
    install_bridge(ctx, shared).map_err(|e| NovelError::Load(format!("bridge: {e}")))?;
    ctx.globals()
        .set("__PLUGIN_ID", shared.plugin_id.as_str())
        .map_err(|e| NovelError::Load(e.to_string()))?;
    for (name, code) in [("prelude.js", PRELUDE), ("vendor.js", VENDOR), ("runtime.js", RUNTIME)] {
        ctx.eval::<(), _>(code).map_err(|_| fail(name, ctx))?;
    }
    let runtime: Object = ctx
        .globals()
        .get("__novelRuntime")
        .map_err(|_| NovelError::Load("the runtime did not load".into()))?;
    // An IReader JS source or a Mana book source: the bundled shim runs the source, then loads the plugin it builds
    // into `__novelRuntime`.
    let shim = if let Some(bundle) = IReaderBundle::parse(source) {
        Some((
            "ireader",
            crate::ireader::scripts()?,
            bundle.entry_json,
            bundle.runtime,
            bundle.code,
            "__ireaderShim.load(__shimEntry, __shimRuntime, __shimCode)",
        ))
    } else if let Some(bundle) = ManaBundle::parse(source) {
        Some((
            "mana",
            crate::mana::scripts()?,
            bundle.entry_json,
            String::new(),
            bundle.code,
            "__manaShim.loadNovel(__shimEntry, __shimCode)",
        ))
    } else {
        None
    };
    if let Some((format, scripts, entry_json, shared_runtime, code, loader)) = shim {
        for script in scripts {
            ctx.eval::<(), _>(script.as_bytes().to_vec())
                .map_err(|_| fail(&format!("{format}-shim.js"), ctx))?;
        }
        ctx.globals()
            .set("__shimEntry", entry_json.as_str())
            .and_then(|()| ctx.globals().set("__shimRuntime", shared_runtime.as_str()))
            .and_then(|()| ctx.globals().set("__shimCode", code.as_str()))
            .map_err(|e| NovelError::Load(e.to_string()))?;
        let loaded: String = ctx
            .eval(format!(
                "(function(){{var r = {loader}; \
                 delete globalThis.__shimEntry; delete globalThis.__shimRuntime; delete globalThis.__shimCode; \
                 return typeof r === 'string' ? r : JSON.stringify(r);}})()"
            ))
            .map_err(|_| fail(&format!("{format} load"), ctx))?;
        let loaded: serde_json::Value = serde_json::from_str(&loaded).unwrap_or(serde_json::Value::Null);
        if let Some(error) = error_of(&loaded) {
            return Err(error);
        }
        let described = {
            let f: Function = runtime
                .get("describe")
                .map_err(|_| NovelError::Load("the runtime has no describe()".into()))?;
            let json: String = f.call((This(runtime.clone()),)).map_err(|_| fail("describe", ctx))?;
            serde_json::from_str::<serde_json::Value>(&json)
                .map_err(|e| NovelError::Load(format!("describe() returned unexpected data: {e}")))?
        };
        if let Some(error) = error_of(&described) {
            return Err(NovelError::Load(error.to_string()));
        }
        return serde_json::from_value(described)
            .map_err(|e| NovelError::Load(format!("describe() returned unexpected data: {e}")));
    }
    let call = |name: &str, args: Vec<String>| -> Result<serde_json::Value, NovelError> {
        let f: Function = runtime
            .get(name)
            .map_err(|_| NovelError::Load(format!("the runtime has no {name}()")))?;
        let result: Result<String, _> = match args.as_slice() {
            [] => f.call((This(runtime.clone()),)),
            [a, b] => f.call((This(runtime.clone()), a.as_str(), b.as_str())),
            _ => unreachable!(),
        };
        let json = result.map_err(|_| fail(name, ctx))?;
        serde_json::from_str(&json).map_err(|e| NovelError::Load(format!("{name}() returned unexpected data: {e}")))
    };
    let loaded = call("load", vec![source.to_string(), shared.plugin_id.clone()])?;
    // The kind survives (a `missingModule` plugin is reported as such).
    if let Some(error) = error_of(&loaded) {
        return Err(error);
    }
    let described = call("describe", vec![])?;
    if let Some(error) = error_of(&described) {
        return Err(NovelError::Load(error.to_string()));
    }
    serde_json::from_value(described).map_err(|e| NovelError::Load(format!("describe() returned unexpected data: {e}")))
}

fn start_invoke(ctx: &Ctx<'_>, method: &str, args: &str, slot: ReplySlot) -> Result<(), String> {
    let runtime: Object = ctx
        .globals()
        .get("__novelRuntime")
        .map_err(|_| "the runtime did not load".to_string())?;
    let invoke: Function = runtime.get("invoke").map_err(|_| "no invoke()".to_string())?;
    let callback = Function::new(ctx.clone(), move |result: Opt<Value<'_>>| {
        let text = result
            .0
            .and_then(|v| v.as_string().and_then(|s| s.to_string().ok()))
            .unwrap_or_else(|| "null".into());
        finish(&slot, Ok(text));
    })
    .map_err(|e| e.to_string())?;
    invoke
        .call::<_, ()>((This(runtime), method, args, callback))
        .map_err(|_| describe_exception(ctx))
}

/// `__novelHost`: http, setTimer, clearTimer, storage*, log.
fn install_bridge(ctx: &Ctx<'_>, shared: &Rc<Shared>) -> rquickjs::Result<()> {
    let host = Object::new(ctx.clone())?;
    {
        let s = shared.clone();
        host.set(
            "http",
            Func::from(move |json: String, callback: Persistent<Function<'static>>| {
                let id = s.next_id.get();
                s.next_id.set(id + 1);
                s.http_callbacks.borrow_mut().insert(id, callback);
                start_http(&s, id, &json);
            }),
        )?;
    }
    {
        let s = shared.clone();
        host.set(
            "setTimer",
            Func::from(move |id: f64, ms: Opt<f64>| {
                let ms = ms.0.filter(|m| m.is_finite()).unwrap_or(0.0).max(0.0);
                let at = Instant::now() + Duration::from_micros((ms * 1000.0) as u64);
                s.timers.borrow_mut().insert(id as u64, at);
            }),
        )?;
    }
    {
        let s = shared.clone();
        host.set(
            "clearTimer",
            Func::from(move |id: f64| {
                s.timers.borrow_mut().remove(&(id as u64));
            }),
        )?;
    }
    {
        let s = shared.clone();
        host.set(
            "progress",
            Func::from(move |json: Coerced<String>| {
                let sink = s.progress.borrow().as_ref().map(|(_, sink)| sink.clone());
                if let (Some(sink), Ok(update)) = (sink, serde_json::from_str::<ResolveProgress>(&json.0)) {
                    sink(update);
                }
            }),
        )?;
    }
    {
        let s = shared.clone();
        host.set(
            "storageGet",
            Func::from(move |key: Coerced<String>| -> Option<String> { s.env.storage.get(&s.plugin_id, &key.0) }),
        )?;
    }
    {
        let s = shared.clone();
        host.set(
            "storageSet",
            Func::from(move |key: Coerced<String>, json: Coerced<String>| {
                if json.0.is_empty() {
                    s.env.storage.remove(&s.plugin_id, &key.0);
                } else {
                    s.env.storage.set(&s.plugin_id, &key.0, &json.0);
                }
            }),
        )?;
    }
    {
        let s = shared.clone();
        host.set(
            "storageKeys",
            Func::from(move || -> Vec<String> { s.env.storage.keys(&s.plugin_id) }),
        )?;
    }
    {
        let s = shared.clone();
        host.set("storageClear", Func::from(move || s.env.storage.clear(&s.plugin_id)))?;
    }
    {
        let s = shared.clone();
        host.set(
            "log",
            Func::from(move |level: Coerced<String>, message: Coerced<String>| {
                (s.env.log)(&s.plugin_id, &level.0, &message.0)
            }),
        )?;
    }
    ctx.globals().set("__novelHost", host)?;
    Ok(())
}

#[derive(serde::Deserialize)]
struct HttpRequest {
    url: String,
    #[serde(default)]
    method: Option<String>,
    #[serde(default)]
    headers: Map<String, serde_json::Value>,
    #[serde(default)]
    body: Option<String>,
    #[serde(default, rename = "bodyBase64")]
    body_base64: Option<String>,
    #[serde(default)]
    encoding: Option<String>,
}

fn start_http(shared: &Rc<Shared>, id: u64, json: &str) {
    let tx = shared.tx.clone();
    let request: HttpRequest = match serde_json::from_str(json) {
        Ok(r) => r,
        Err(e) => {
            let _ = tx.send(Msg::HttpDone {
                id,
                result: Err(format!("Invalid HTTP request: {e}")),
            });
            return;
        }
    };
    let body = match (request.body_base64, request.body) {
        (Some(b64), _) => base64::engine::general_purpose::STANDARD.decode(b64).ok(),
        (None, body) => body.map(String::into_bytes),
    };
    let encoding = request.encoding;
    let timeout = HTTP_TIMEOUT;
    let net_request = yorin_net::Request {
        url: request.url,
        method: request.method.unwrap_or_else(|| "GET".into()).to_ascii_uppercase(),
        headers: request
            .headers
            .into_iter()
            .map(|(k, v)| {
                let v = match v {
                    serde_json::Value::String(s) => s,
                    other => other.to_string(),
                };
                (k, v)
            })
            .collect(),
        body,
        fetch: None,
        initiator: None,
        site: None,
        cookies: vec![],
        follow_redirects: true,
        timeout: Some(timeout),
        ensure_success: false,
        max_redirects: None,
        cookie_scope: None,
        patient: false,
    };
    let transport = shared.env.transport.clone();
    let plugin_id = shared.plugin_id.clone();
    shared.env.runtime.spawn(async move {
        let sent = tokio::time::timeout(timeout, transport.send_for(&plugin_id, net_request)).await;
        let result = match sent {
            Err(_) | Ok(Err(NetError::Timeout)) => Err(format!("timeout after {} ms", timeout.as_millis())),
            Ok(Ok(response)) => Ok(response_json(&response, encoding.as_deref())),
            // The shim recognises the check from the page itself; nothing is solved or bypassed here.
            Ok(Err(NetError::Challenge { url, .. } | NetError::ChallengeDismissed { url, .. })) => Ok(json!({
                "status": 403,
                "url": url,
                "headers": { "cf-mitigated": "challenge", "content-type": "text/html" },
                "body": "<title>Just a moment...</title>",
            })
            .to_string()),
            Ok(Err(NetError::Blocked(host))) => Err(format!("refused: {host} is a local or private address")),
            Ok(Err(NetError::TooLarge)) => Err("response too large".into()),
            Ok(Err(e)) => Err(e.to_string()),
        };
        let _ = tx.send(Msg::HttpDone { id, result });
    });
}

fn response_json(response: &yorin_net::Response, encoding: Option<&str>) -> String {
    let headers: Map<String, serde_json::Value> = response
        .headers
        .iter()
        .map(|(k, v)| (k.to_ascii_lowercase(), serde_json::Value::String(v.clone())))
        .collect();
    let mut out = json!({ "status": response.status, "url": response.url, "headers": headers });
    // A page in another charset is decoded here (the request's `encoding`, or the declared one); the rest goes as bytes.
    let forced = encoding.and_then(|label| encoding_rs::Encoding::for_label(label.as_bytes()));
    let declared = response
        .header("content-type")
        .is_some_and(|c| c.to_ascii_lowercase().contains("charset=") && !c.to_ascii_lowercase().contains("utf-8"));
    if let Some(enc) = forced {
        out["body"] = enc.decode(&response.body).0.into_owned().into();
    } else if declared {
        out["body"] = response.text().into();
    } else {
        out["bodyBase64"] = base64::engine::general_purpose::STANDARD.encode(&response.body).into();
    }
    out.to_string()
}
