//! The service: texts in, the same number of texts out. README (contracts/fixtures/translation), "Batches", "LLM
//! prompt and reply", "Google free" and "Providers" are the rules; this file only sends and retries.

use std::collections::HashMap;
use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use futures::stream::{self, StreamExt};
use serde_json::Value;
use yorin_translate::languages::{base_code, google_code, script_output, AUTO};
use yorin_translate::providers::{HttpRequest, KeyNeed};
use yorin_translate::small;
use yorin_translate::{
    batch, cache_key, deepl_request, extract_reply, google_parse, google_request, llm_request, parse_llm_reply,
    protect, provider, restore, system_prompt, user_message, BatchOptions, ContentKind, Extracted, Family, Format,
    GoogleError, Segment, SegmentText,
};

use crate::cache::Cache;
use crate::transport::{BoxFuture, Call, Transport};

/// Google batches in flight at once.
pub const ONLINE_PARALLEL: usize = 3;
/// Segments per on-device request.
pub const DEVICE_BATCH: usize = 40;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Online,
    Device,
    Key,
}

impl Mode {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "online" => Some(Self::Online),
            "device" => Some(Self::Device),
            "key" => Some(Self::Key),
            _ => None,
        }
    }
}

/// What to translate with. `key` is the user's own key (empty for none); it is never logged.
#[derive(Clone)]
pub struct Config {
    pub mode: Mode,
    /// A provider id with mode `key` (`openai`, `ollama`, ...).
    pub provider: String,
    pub model: String,
    pub base_url: String,
    pub key: String,
    /// The on-device engine or model id (`bergamot`, ...); empty = the default engine.
    pub device_model: String,
}

impl fmt::Debug for Config {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Config")
            .field("mode", &self.mode)
            .field("provider", &self.provider)
            .field("model", &self.model)
            .field("base_url", &self.base_url)
            .field("key", &if self.key.is_empty() { "" } else { "<hidden>" })
            .field("device_model", &self.device_model)
            .finish()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailureCode {
    Network,
    RateLimited,
    Unauthorized,
    NoKey,
    NoModel,
    BadReply,
    Unsupported,
    Device,
    Other,
}

impl FailureCode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Network => "network",
            Self::RateLimited => "rateLimited",
            Self::Unauthorized => "unauthorized",
            Self::NoKey => "noKey",
            Self::NoModel => "noModel",
            Self::BadReply => "badReply",
            Self::Unsupported => "unsupported",
            Self::Device => "device",
            Self::Other => "other",
        }
    }
    fn retryable(self) -> bool {
        matches!(
            self,
            Self::Network | Self::RateLimited | Self::BadReply | Self::Device | Self::Other
        )
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Failure {
    pub code: FailureCode,
    pub message: String,
}

impl Failure {
    fn new(code: FailureCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
        }
    }
}

/// An on-device engine (Bergamot in the web view, ...). Texts are plain text with `⟦n⟧` placeholders in them.
pub trait DeviceEngine: Send + Sync {
    fn translate(
        &self,
        engine: &str,
        source: &str,
        target: &str,
        texts: Vec<String>,
    ) -> BoxFuture<'_, Result<Vec<String>, String>>;

    /// Whether `engine` is a chat model (a local LLM) rather than a translator: it then gets one plain request per
    /// line through `chat` (`yorin_translate::small`), not the JSON batch prompt.
    fn is_chat(&self, _engine: &str) -> bool {
        false
    }

    /// One chat with a local model: the turns (`system`, then `user` / `assistant` pairs, the last one `user`) in,
    /// the model's text out. Greedy, with `small::REPEAT_PENALTY`, and at most `small::max_tokens` of new text.
    fn chat(&self, _engine: &str, _turns: Vec<(String, String)>) -> BoxFuture<'_, Result<String, String>> {
        Box::pin(async { Err("This engine can't chat".to_string()) })
    }
}

/// Batches for a local chat model (each line is its own request, so a batch only groups them).
pub const LOCAL_CHAT: BatchOptions = BatchOptions {
    max_chars: 1200,
    max_segments: 10,
    context_lines: 0,
    separator_cost: 0,
};

type BatchResult = Result<(Vec<String>, Option<String>), Failure>;

pub struct Request {
    pub kind: ContentKind,
    pub format: Format,
    /// `auto` or a language code.
    pub source: String,
    pub target: String,
    /// Raw cue / block / balloon texts.
    pub texts: Vec<String>,
    /// Ask again even where the cache has an answer ("Retranslate"); the new answer replaces the old.
    pub fresh: bool,
}

/// The result. `results[i]` is the restored translation of `texts[i]`, or `None` when its batch failed; the first
/// `None` is where "Translated up to ..." stops. A partial result is never complete: check `error`.
#[derive(Debug, Clone, Default)]
pub struct Outcome {
    pub results: Vec<Option<String>>,
    pub error: Option<Failure>,
    pub from_cache: usize,
    pub detected: Option<String>,
}

impl Outcome {
    /// How many texts from the start are translated.
    pub fn done_prefix(&self) -> usize {
        self.results.iter().take_while(|r| r.is_some()).count()
    }
    pub fn complete(&self) -> bool {
        self.error.is_none() && self.results.iter().all(Option::is_some)
    }
}

pub struct Engine {
    transport: Arc<dyn Transport>,
    cache: Option<Cache>,
    device: Option<Arc<dyn DeviceEngine>>,
    pub retry_delay: Duration,
    pub timeout: Duration,
}

struct Resolved {
    engine_id: String,
    model: String,
    family: Option<Family>,
    parallel: usize,
    opts: BatchOptions,
    /// A local chat model (`DeviceEngine::is_chat`).
    chat: bool,
}

impl Engine {
    pub fn new(transport: Arc<dyn Transport>, cache: Option<Cache>, device: Option<Arc<dyn DeviceEngine>>) -> Self {
        Self {
            transport,
            cache,
            device,
            retry_delay: Duration::from_millis(700),
            timeout: Duration::from_secs(120),
        }
    }

    /// A GET for model lists and the like (short timeout). Headers carry the key; nothing is logged.
    pub async fn get(
        &self,
        url: String,
        headers: Vec<(String, String)>,
        timeout: Duration,
    ) -> Result<crate::Reply, String> {
        self.transport
            .send(Call {
                method: "GET",
                url,
                headers,
                body: Vec::new(),
                timeout,
            })
            .await
    }

    pub fn cache(&self) -> Option<&Cache> {
        self.cache.as_ref()
    }

    fn resolve(&self, cfg: &Config) -> Result<Resolved, Failure> {
        match cfg.mode {
            Mode::Online => Ok(Resolved {
                engine_id: "google".into(),
                model: String::new(),
                family: Some(Family::GoogleFree),
                parallel: ONLINE_PARALLEL,
                opts: BatchOptions::ONLINE,
                chat: false,
            }),
            Mode::Device => {
                let id = if cfg.device_model.is_empty() {
                    "bergamot"
                } else {
                    &cfg.device_model
                };
                if self.device.as_ref().is_some_and(|d| d.is_chat(id)) {
                    return Ok(Resolved {
                        engine_id: id.into(),
                        model: String::new(),
                        family: None,
                        parallel: 1,
                        opts: LOCAL_CHAT,
                        chat: true,
                    });
                }
                Ok(Resolved {
                    engine_id: id.into(),
                    model: String::new(),
                    family: None,
                    parallel: 1,
                    opts: BatchOptions {
                        max_chars: 4000,
                        max_segments: DEVICE_BATCH,
                        context_lines: 0,
                        separator_cost: 0,
                    },
                    chat: false,
                })
            }
            Mode::Key => {
                let p = provider(&cfg.provider)
                    .filter(|p| p.mode == "key")
                    .ok_or_else(|| Failure::new(FailureCode::Other, "Unknown provider"))?;
                if p.key == KeyNeed::Required && cfg.key.trim().is_empty() {
                    return Err(Failure::new(
                        FailureCode::NoKey,
                        format!("Add your {} key first", p.name),
                    ));
                }
                let model = if cfg.model.trim().is_empty() {
                    p.default_model.to_string()
                } else {
                    cfg.model.trim().to_string()
                };
                if model.is_empty() && p.family != Family::DeepL {
                    return Err(Failure::new(
                        FailureCode::NoModel,
                        format!("Pick a {} model first", p.name),
                    ));
                }
                let local = p.base_url_editable;
                Ok(Resolved {
                    engine_id: p.id.into(),
                    model: if p.family == Family::DeepL {
                        String::new()
                    } else {
                        model
                    },
                    family: Some(p.family),
                    parallel: if local { 1 } else { 2 },
                    opts: BatchOptions::preset(p.batch).unwrap_or(BatchOptions::LLM),
                    chat: false,
                })
            }
        }
    }

    pub async fn translate(&self, cfg: &Config, req: &Request) -> Outcome {
        let n = req.texts.len();
        let mut out = Outcome {
            results: vec![None; n],
            ..Outcome::default()
        };
        let r = match self.resolve(cfg) {
            Ok(r) => r,
            Err(f) => {
                out.error = Some(f);
                return out;
            }
        };
        let segs: Vec<Segment> = req.texts.iter().map(|t| protect(t, req.format)).collect();
        // The ids sent, in order, for the context lines.
        let mut order: Vec<usize> = Vec::new();
        let mut misses: Vec<SegmentText> = Vec::new();
        for (i, s) in segs.iter().enumerate() {
            if s.text.is_empty() || req.source == req.target && req.source != AUTO {
                out.results[i] = Some(restore(s, &s.text, req.format));
                continue;
            }
            order.push(i);
            let key = cache_key(&s.text, &req.source, &req.target, &r.engine_id, &r.model);
            if let Some(hit) = self.cache.as_ref().filter(|_| !req.fresh).and_then(|c| c.get(&key)) {
                out.results[i] = Some(restore(s, &hit, req.format));
                out.from_cache += 1;
                continue;
            }
            misses.push(SegmentText {
                id: i as i64,
                text: s.text.clone(),
            });
        }
        if misses.is_empty() {
            return out;
        }
        let batches = batch(&misses, r.opts);
        let by_id: HashMap<usize, &SegmentText> = misses.iter().map(|m| (m.id as usize, m)).collect();
        let mut jobs: Vec<BoxFuture<'_, (Vec<usize>, BatchResult)>> = Vec::new();
        for b in &batches {
            let ids: Vec<usize> = b.ids.iter().map(|&i| i as usize).collect();
            let texts: Vec<String> = ids.iter().map(|i| by_id[i].text.clone()).collect();
            let context: Vec<String> = if r.opts.context_lines == 0 {
                vec![]
            } else {
                let first = ids[0];
                let pos = order.iter().position(|&o| o == first).unwrap_or(0);
                order[pos.saturating_sub(r.opts.context_lines)..pos]
                    .iter()
                    .map(|&o| segs[o].text.clone())
                    .collect()
            };
            let (r, cfg) = (&r, cfg);
            jobs.push(Box::pin(async move {
                let res = self.run_batch(cfg, r, req, &texts, &context).await;
                (ids, res)
            }));
        }
        let mut results = stream::iter(jobs).buffered(r.parallel);
        while let Some((ids, res)) = results.next().await {
            match res {
                Ok((texts, detected)) => {
                    if out.detected.is_none() {
                        out.detected = detected;
                    }
                    for (id, t) in ids.iter().zip(texts) {
                        let s = &segs[*id];
                        // A line a local model could not translate came back as it was: asked again next time.
                        let unchanged = r.chat && t == s.text;
                        if let Some(c) = self.cache.as_ref().filter(|_| !unchanged) {
                            c.put(
                                &cache_key(&s.text, &req.source, &req.target, &r.engine_id, &r.model),
                                &t,
                            );
                        }
                        out.results[*id] = Some(restore(s, &t, req.format));
                    }
                }
                Err(f) => {
                    if out.error.is_none() {
                        out.error = Some(f);
                    }
                }
            }
        }
        out
    }

    /// A batch with its one retry.
    async fn run_batch(
        &self,
        cfg: &Config,
        r: &Resolved,
        req: &Request,
        texts: &[String],
        context: &[String],
    ) -> Result<(Vec<String>, Option<String>), Failure> {
        let first = self.try_batch(cfg, r, req, texts, context).await;
        match first {
            Err(f) if f.code.retryable() => {
                tokio::time::sleep(self.retry_delay).await;
                self.try_batch(cfg, r, req, texts, context).await
            }
            other => other,
        }
    }

    async fn try_batch(
        &self,
        cfg: &Config,
        r: &Resolved,
        req: &Request,
        texts: &[String],
        context: &[String],
    ) -> Result<(Vec<String>, Option<String>), Failure> {
        let out = match cfg.mode {
            Mode::Online => self.google(texts, &req.source, &req.target).await?,
            Mode::Device => {
                let dev = self
                    .device
                    .as_ref()
                    .ok_or_else(|| Failure::new(FailureCode::Device, "No on-device engine is available"))?;
                if r.chat {
                    let mut got = Vec::with_capacity(texts.len());
                    for t in texts {
                        got.push(self.chat_line(dev.as_ref(), r, req, t).await?);
                    }
                    (got, None)
                } else {
                    // On-device engines know languages, not scripts: `sr-Latn` asks for Serbian.
                    let got = dev
                        .translate(
                            &r.engine_id,
                            base_code(&req.source),
                            base_code(&req.target),
                            texts.to_vec(),
                        )
                        .await
                        .map_err(|e| Failure::new(FailureCode::Device, e))?;
                    (got, None)
                }
            }
            Mode::Key => match r.family {
                Some(Family::DeepL) => (self.deepl(cfg, texts, &req.source, &req.target).await?, None),
                _ => (self.llm(cfg, r, req, texts, context).await?, None),
            },
        };
        if out.0.len() != texts.len() {
            return Err(Failure::new(
                FailureCode::BadReply,
                "The translator returned the wrong number of lines",
            ));
        }
        let (texts, detected) = out;
        Ok((texts.iter().map(|t| script_output(t, &req.target)).collect(), detected))
    }

    /// One line through a local chat model: a plain request, and when its answer fails `small::validate` one more
    /// with the alphabet line and examples. A line that still fails stays as it was (and is not cached, see `translate`).
    async fn chat_line(
        &self,
        dev: &dyn DeviceEngine,
        r: &Resolved,
        req: &Request,
        text: &str,
    ) -> Result<String, Failure> {
        if !small::needs_model(text) {
            return Ok(text.to_string());
        }
        let mut transliterated = None;
        for attempt in 1..=2u8 {
            let turns = small::turns(attempt, &req.source, &req.target, text)
                .into_iter()
                .map(|(role, t)| (role.to_string(), t))
                .collect();
            let reply = dev
                .chat(&r.engine_id, turns)
                .await
                .map_err(|e| Failure::new(FailureCode::Device, e))?;
            match small::validate(text, &reply, &req.source, &req.target) {
                Ok(t) => return Ok(t),
                // A Cyrillic Serbian answer is still a translation: kept as the last resort.
                Err(small::Reject::WrongScript) if transliterated.is_none() => {
                    let t = script_output(&small::clean_line(&reply), &req.target);
                    if small::validate(text, &t, &req.source, &req.target).is_ok() {
                        transliterated = Some(t);
                    }
                }
                Err(_) => {}
            }
        }
        Ok(transliterated.unwrap_or_else(|| text.to_string()))
    }

    async fn send(&self, req: HttpRequest) -> Result<Value, Failure> {
        let body = serde_json::to_vec(&req.body).unwrap_or_default();
        let reply = self
            .transport
            .send(Call {
                method: req.method,
                url: req.url,
                headers: req.headers,
                body,
                timeout: self.timeout,
            })
            .await
            .map_err(|e| Failure::new(FailureCode::Network, e))?;
        check_status(reply.status, &reply.body)?;
        serde_json::from_str(&reply.body)
            .map_err(|_| Failure::new(FailureCode::BadReply, "The service didn't answer with JSON"))
    }

    async fn google(
        &self,
        texts: &[String],
        source: &str,
        target: &str,
    ) -> Result<(Vec<String>, Option<String>), Failure> {
        match self.google_once(texts, source, target).await {
            Err((GoogleFail::Mismatch, _)) if texts.len() > 1 => {
                let mut out = Vec::new();
                let mut detected = None;
                for t in texts {
                    let (mut v, d) = self
                        .google_once(std::slice::from_ref(t), source, target)
                        .await
                        .map_err(|e| e.1)?;
                    detected = detected.or(d);
                    out.append(&mut v);
                }
                Ok((out, detected))
            }
            Ok(v) => Ok(v),
            Err((_, f)) => Err(f),
        }
    }

    async fn google_once(
        &self,
        texts: &[String],
        source: &str,
        target: &str,
    ) -> Result<(Vec<String>, Option<String>), (GoogleFail, Failure)> {
        let g = google_request(texts, google_code(source), google_code(target));
        let reply = self
            .transport
            .send(Call {
                method: "POST",
                url: g.url,
                headers: vec![("Content-Type".into(), g.content_type.into())],
                body: g.body.into_bytes(),
                timeout: Duration::from_secs(30),
            })
            .await
            .map_err(|e| (GoogleFail::Other, Failure::new(FailureCode::Network, e)))?;
        check_status(reply.status, &reply.body).map_err(|f| (GoogleFail::Other, f))?;
        match google_parse(&reply.body, texts.len()) {
            Ok(r) => Ok((r.texts, r.detected)),
            Err(GoogleError::SeparatorMismatch) => Err((
                GoogleFail::Mismatch,
                Failure::new(FailureCode::BadReply, "Google merged some lines"),
            )),
            Err(GoogleError::InvalidResponse) => Err((
                GoogleFail::Other,
                Failure::new(FailureCode::BadReply, "Google answered in an unexpected way"),
            )),
        }
    }

    async fn deepl(&self, cfg: &Config, texts: &[String], source: &str, target: &str) -> Result<Vec<String>, Failure> {
        let req = deepl_request(&cfg.key, texts, source, target)
            .ok_or_else(|| Failure::new(FailureCode::Unsupported, "DeepL doesn't offer this language"))?;
        let v = self.send(req).await?;
        match extract_reply(Family::DeepL, &v) {
            Some(Extracted::Texts(t)) => Ok(t),
            _ => Err(Failure::new(
                FailureCode::BadReply,
                "DeepL answered in an unexpected way",
            )),
        }
    }

    async fn llm(
        &self,
        cfg: &Config,
        r: &Resolved,
        req: &Request,
        texts: &[String],
        context: &[String],
    ) -> Result<Vec<String>, Failure> {
        let p = provider(&cfg.provider).ok_or_else(|| Failure::new(FailureCode::Other, "Unknown provider"))?;
        let system = system_prompt(req.kind, &req.source, &req.target);
        let user = user_message(texts, context);
        let http = llm_request(p, &cfg.base_url, &r.model, cfg.key.trim(), &system, &user)
            .ok_or_else(|| Failure::new(FailureCode::Other, "This provider can't chat"))?;
        let v = self.send(http).await?;
        let Some(Extracted::Text(reply)) = extract_reply(p.family, &v) else {
            return Err(Failure::new(FailureCode::BadReply, "The model sent no text"));
        };
        parse_llm_reply(&reply, texts.len()).map_err(|e| {
            Failure::new(
                FailureCode::BadReply,
                format!("The model's answer was unusable ({})", e.code()),
            )
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum GoogleFail {
    Mismatch,
    Other,
}

/// The provider's own message, when its error body has one.
fn error_message(body: &str) -> Option<String> {
    let v: Value = serde_json::from_str(body).ok()?;
    let m = v
        .pointer("/error/message")
        .or_else(|| v.get("message"))
        .or_else(|| v.get("error"))?;
    m.as_str().map(|s| s.chars().take(300).collect())
}

fn check_status(status: u16, body: &str) -> Result<(), Failure> {
    match status {
        200..=299 => Ok(()),
        401 | 403 => Err(Failure::new(
            FailureCode::Unauthorized,
            error_message(body).unwrap_or_else(|| "The key was refused".into()),
        )),
        429 => Err(Failure::new(
            FailureCode::RateLimited,
            error_message(body).unwrap_or_else(|| "Too many requests; try again in a moment".into()),
        )),
        s => Err(Failure::new(
            FailureCode::Other,
            format!("HTTP {s}: {}", error_message(body).unwrap_or_default()),
        )),
    }
}
