//! llama.cpp inference: one model loaded at a time, a chat in (system and user text), the reply out. Blocking:
//! call it from `spawn_blocking`.

use std::num::NonZeroU32;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use llama_cpp_2::context::params::LlamaContextParams;
use llama_cpp_2::llama_backend::LlamaBackend;
use llama_cpp_2::llama_batch::LlamaBatch;
use llama_cpp_2::model::params::LlamaModelParams;
use llama_cpp_2::model::{LlamaChatMessage, LlamaChatTemplate, LlamaModel};
use llama_cpp_2::sampling::LlamaSampler;

use crate::catalogue::Model;
use crate::prompt::{max_new_tokens, strip_think, system_for};

static BACKEND: OnceLock<Result<LlamaBackend, String>> = OnceLock::new();

fn backend() -> Result<&'static LlamaBackend, String> {
    BACKEND
        .get_or_init(|| {
            LlamaBackend::init()
                .map(|mut b| {
                    b.void_logs();
                    b
                })
                .map_err(|e| e.to_string())
        })
        .as_ref()
        .map_err(Clone::clone)
}

struct Loaded {
    id: String,
    model: LlamaModel,
    used: Instant,
}

/// Sampling options for `chat_turns`.
#[derive(Default, Clone, Debug)]
pub struct ChatOpts {
    /// Always take the most likely token (no randomness).
    pub greedy: bool,
    /// Upper limit for the answer's tokens (on top of the context limit).
    pub max_tokens: Option<usize>,
    /// Penalty for tokens among the last 64 generated ones (1.0 or less: off). Without it Gemma 3 1B can loop on a word.
    pub repeat_penalty: f32,
}

impl ChatOpts {
    /// For translating one line: greedy, with the repeat penalty of `yorin_translate::small`, at most `max_tokens`.
    pub fn line(max_tokens: usize) -> Self {
        Self {
            greedy: true,
            max_tokens: Some(max_tokens),
            repeat_penalty: yorin_translate::small::REPEAT_PENALTY,
        }
    }
}

/// The loaded model, shared by every translation job; chats run one after the other.
#[derive(Default)]
pub struct Runtime {
    loaded: Mutex<Option<Loaded>>,
}

impl Runtime {
    pub fn new() -> Self {
        Self::default()
    }

    /// Whether a model is in memory.
    pub fn is_loaded(&self) -> bool {
        self.loaded.lock().is_ok_and(|l| l.is_some())
    }

    /// Frees the model when it has not been used for `idle` (and no chat is running). Returns whether it did.
    pub fn unload_if_idle(&self, idle: Duration) -> bool {
        match self.loaded.try_lock() {
            Ok(mut l) if l.as_ref().is_some_and(|x| x.used.elapsed() >= idle) => {
                *l = None;
                true
            }
            _ => false,
        }
    }

    /// Frees the model now, unless a chat is running.
    pub fn unload(&self) {
        if let Ok(mut l) = self.loaded.try_lock() {
            *l = None;
        }
    }

    /// Frees the model, waiting up to `timeout` for a running chat to end (the caller has signalled it to cancel).
    /// Returns whether the model is free.
    pub fn unload_wait(&self, timeout: Duration) -> bool {
        let start = Instant::now();
        loop {
            match self.loaded.try_lock() {
                Ok(mut l) => {
                    *l = None;
                    return true;
                }
                Err(std::sync::TryLockError::Poisoned(e)) => {
                    *e.into_inner() = None;
                    return true;
                }
                Err(std::sync::TryLockError::WouldBlock) => {
                    if start.elapsed() >= timeout {
                        return false;
                    }
                    std::thread::sleep(Duration::from_millis(25));
                }
            }
        }
    }

    /// Runs one chat with `model` (its file at `path`): the system and user text through the model's own chat
    /// template, a low temperature, until the model ends its turn, `cancel` is set or the token budget is used.
    pub fn chat(
        &self,
        model: &Model,
        path: &Path,
        system: &str,
        user: &str,
        cancel: &AtomicBool,
    ) -> Result<String, String> {
        self.chat_turns(
            model,
            path,
            &[("system", system), ("user", user)],
            &ChatOpts::default(),
            cancel,
        )
    }

    /// Like `chat`, with any number of turns (`("system"|"user"|"assistant", text)`, the first is the system
    /// prompt; earlier user/assistant pairs act as few-shot examples) and sampling options.
    pub fn chat_turns(
        &self,
        model: &Model,
        path: &Path,
        turns: &[(&str, &str)],
        opts: &ChatOpts,
        cancel: &AtomicBool,
    ) -> Result<String, String> {
        let backend = backend()?;
        let mut guard = self.loaded.lock().unwrap_or_else(|e| e.into_inner());
        if guard.as_ref().is_none_or(|l| l.id != model.id) {
            *guard = None; // free the old one before the new one takes its memory
            #[allow(unused_mut)]
            let mut params = LlamaModelParams::default();
            #[cfg(target_os = "macos")]
            {
                params = params.with_n_gpu_layers(999);
            }
            let m = LlamaModel::load_from_file(backend, path, &params)
                .map_err(|e| format!("The model could not be loaded ({e})."))?;
            *guard = Some(Loaded {
                id: model.id.clone(),
                model: m,
                used: Instant::now(),
            });
        }
        let loaded = guard.as_mut().ok_or("The model is not loaded")?;
        loaded.used = Instant::now();
        let out = generate(backend, &loaded.model, model, turns, opts, cancel);
        loaded.used = Instant::now();
        out
    }
}

fn generate(
    backend: &LlamaBackend,
    llm: &LlamaModel,
    model: &Model,
    turns: &[(&str, &str)],
    opts: &ChatOpts,
    cancel: &AtomicBool,
) -> Result<String, String> {
    let tmpl = llm
        .chat_template(None)
        .or_else(|_| LlamaChatTemplate::new("chatml"))
        .map_err(|e| e.to_string())?;
    let mut messages = Vec::with_capacity(turns.len());
    for (i, (role, text)) in turns.iter().enumerate() {
        let text = if i == 0 && *role == "system" {
            system_for(model, text)
        } else {
            (*text).to_string()
        };
        messages.push(LlamaChatMessage::new((*role).into(), text).map_err(|e| e.to_string())?);
    }
    let user = turns.iter().rev().find(|t| t.0 == "user").map_or("", |t| t.1);
    let prompt = llm
        .apply_chat_template(&tmpl, &messages, true)
        .map_err(|e| format!("The chat template failed ({e})."))?;
    let vocab = llm.vocab();
    let tokens = vocab.tokenize(prompt.as_bytes(), true, true);
    let n_ctx = model.context as usize;
    let user_tokens = vocab.tokenize(user.as_bytes(), false, false).len();
    let mut budget = max_new_tokens(user_tokens, tokens.len(), n_ctx);
    if let Some(m) = opts.max_tokens {
        budget = budget.min(m);
    }
    if budget < 8 {
        return Err("The text is too long for the model's context.".into());
    }
    let threads = std::thread::available_parallelism().map_or(4, |n| n.get().min(8)) as i32;
    let mut ctx = llm
        .new_context(
            backend,
            LlamaContextParams::default()
                .with_n_ctx(NonZeroU32::new(model.context))
                .with_n_batch(model.context)
                .with_n_threads(threads)
                .with_n_threads_batch(threads),
        )
        .map_err(|e| format!("Not enough memory to run the model ({e})."))?;
    let mut batch = LlamaBatch::new(n_ctx, 1);
    let last = tokens.len() - 1;
    for (i, t) in tokens.iter().enumerate() {
        batch.add(*t, i as i32, &[0], i == last).map_err(|e| e.to_string())?;
    }
    ctx.decode(&mut batch).map_err(|e| format!("The model failed ({e})."))?;
    let mut chain = Vec::new();
    if opts.repeat_penalty > 1.0 {
        chain.push(LlamaSampler::penalties(
            llm.n_vocab(),
            yorin_translate::small::PENALTY_WINDOW as i32,
            opts.repeat_penalty,
            0.0,
            0.0,
        ));
    }
    if opts.greedy {
        chain.push(LlamaSampler::greedy());
    } else {
        chain.extend([
            LlamaSampler::top_k(40),
            LlamaSampler::temp(0.2),
            LlamaSampler::dist(1234),
        ]);
    }
    let mut sampler = LlamaSampler::chain_simple(chain);
    let mut bytes: Vec<u8> = Vec::new();
    for pos in (tokens.len() as i32..).take(budget) {
        if cancel.load(Ordering::Relaxed) {
            return Err("Cancelled".into());
        }
        let tok = sampler.sample(&ctx, batch.n_tokens() - 1);
        if vocab.is_eog(tok) {
            break;
        }
        bytes.extend(vocab.token_to_piece(tok, false, None));
        batch.clear();
        batch.add(tok, pos, &[0], true).map_err(|e| e.to_string())?;
        ctx.decode(&mut batch).map_err(|e| format!("The model failed ({e})."))?;
    }
    let raw = String::from_utf8_lossy(&bytes);
    Ok(strip_think(&raw))
}
