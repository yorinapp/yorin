//! Translation (`docs/translation-engine.md`): the engine's commands, the settings in `translation.json`, the API
//! keys in the OS keyring, the cache, and the bridge to on-device engines that run in the web view. The rules are in
//! `crates/yorin-translate`, the networking in `crates/yorin-translator`.

pub mod book;
pub mod device;
pub mod llm;
pub mod manga;
pub mod ocr;
pub mod settings;
pub mod subtitles;

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::Value;
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, State};
use tokio::sync::oneshot;
use yorin_translate::providers::{KeyNeed, PROVIDERS};
use yorin_translate::{app_target, provider, ContentKind, Family, Format, LANGUAGES};
use yorin_translator::{Cache, Config, DeviceEngine, Engine, Mode, NetTransport, Request};

use crate::commands::AppError;
use crate::media::{Keychain, Secrets};
use settings::{Store, TranslationSettings};

pub const EVENT_DEVICE: &str = "translation://device";

type DeviceReply = Result<Vec<String>, String>;

/// Sends texts to the web view's on-device engine (Bergamot in a worker) and waits for the answer.
pub struct DeviceBridge {
    app: AppHandle,
    llm: Arc<llm::LlmState>,
    next: AtomicU64,
    pending: Mutex<HashMap<u64, oneshot::Sender<DeviceReply>>>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct DeviceJob {
    pub id: f64,
    pub engine: String,
    pub source: String,
    pub target: String,
    pub texts: Vec<String>,
}

impl DeviceEngine for DeviceBridge {
    fn is_chat(&self, engine: &str) -> bool {
        yorin_llm::find(engine).is_some()
    }

    fn chat(
        &self,
        engine: &str,
        turns: Vec<(String, String)>,
    ) -> yorin_translator::BoxFuture<'_, Result<String, String>> {
        let (llm, id) = (self.llm.clone(), engine.to_string());
        Box::pin(async move { llm.chat(&id, turns).await })
    }

    fn translate(
        &self,
        engine: &str,
        source: &str,
        target: &str,
        texts: Vec<String>,
    ) -> yorin_translator::BoxFuture<'_, Result<Vec<String>, String>> {
        let id = self.next.fetch_add(1, Ordering::Relaxed);
        // A neural model would only mangle the `⟦n⟧` markers, so it sees plain text: the tags are dropped on the way
        // back (`restore` keeps prefix and suffix and leaves inner tags out when a marker is missing).
        let texts = texts.iter().map(|t| strip_markers(t)).collect();
        let (tx, rx) = oneshot::channel();
        self.pending.lock().unwrap_or_else(|e| e.into_inner()).insert(id, tx);
        let job = DeviceJob {
            id: id as f64,
            engine: engine.into(),
            source: source.into(),
            target: target.into(),
            texts,
        };
        let sent = self.app.emit(EVENT_DEVICE, job);
        Box::pin(async move {
            if sent.is_err() {
                return Err("The on-device engine is not available".into());
            }
            match tokio::time::timeout(Duration::from_secs(180), rx).await {
                Ok(Ok(r)) => r,
                _ => {
                    self.pending.lock().unwrap_or_else(|e| e.into_inner()).remove(&id);
                    Err("The on-device engine did not answer".into())
                }
            }
        })
    }
}

pub struct TranslationState {
    pub store: Store,
    pub engine: Engine,
    bridge: Arc<DeviceBridge>,
    pub llm: Arc<llm::LlmState>,
    secrets: Keychain,
}

impl TranslationState {
    pub fn new(app: &AppHandle) -> Result<Arc<Self>, AppError> {
        let data = app.path().app_data_dir().map_err(|e| AppError::Io(e.to_string()))?;
        let cache = app
            .path()
            .app_cache_dir()
            .map_err(|e| AppError::Io(e.to_string()))?
            .join("translation");
        let _ = std::fs::create_dir_all(&data);
        let llm = llm::LlmState::new(&data);
        let bridge = Arc::new(DeviceBridge {
            app: app.clone(),
            llm: llm.clone(),
            next: AtomicU64::new(1),
            pending: Mutex::new(HashMap::new()),
        });
        let transport = NetTransport::new().map_err(AppError::Network)?;
        Ok(Arc::new(Self {
            store: Store::load(data.join("translation.json")),
            engine: Engine::new(Arc::new(transport), Some(Cache::new(cache)), Some(bridge.clone())),
            bridge,
            llm,
            secrets: Keychain,
        }))
    }

    fn key_account(provider: &str) -> String {
        format!("translation/{provider}")
    }

    pub fn key(&self, provider: &str) -> String {
        self.secrets.get(&Self::key_account(provider)).unwrap_or_default()
    }

    /// The engine's settings with the key for the provider in use.
    pub fn config(&self) -> Config {
        let s = self.store.all();
        Config {
            mode: Mode::parse(&s.mode).unwrap_or(Mode::Online),
            key: if s.mode == "key" {
                self.key(&s.provider)
            } else {
                String::new()
            },
            provider: s.provider,
            model: s.model,
            base_url: s.base_url,
            device_model: s.device_model,
        }
    }

    /// The target to use when the caller names none: the setting, else the app language.
    pub fn target(&self, locale: Option<&str>) -> String {
        let t = self.store.all().target;
        if t.is_empty() {
            app_target(locale.unwrap_or("en")).to_string()
        } else {
            t
        }
    }

    /// One call for the commands and for subtitle, book and page jobs.
    pub async fn run(
        &self,
        kind: ContentKind,
        format: Format,
        source: &str,
        target: &str,
        texts: Vec<String>,
    ) -> Outcome {
        self.run_with(kind, format, source, target, texts, false).await
    }

    /// As `run`; `fresh` asks again even where the cache has an answer (Retranslate).
    pub async fn run_with(
        &self,
        kind: ContentKind,
        format: Format,
        source: &str,
        target: &str,
        texts: Vec<String>,
        fresh: bool,
    ) -> Outcome {
        let out = self
            .engine
            .translate(
                &self.config(),
                &Request {
                    kind,
                    format,
                    source: source.into(),
                    target: target.into(),
                    texts,
                    fresh,
                },
            )
            .await;
        Outcome::from(out)
    }
}

// ---- DTOs -----------------------------------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct Failure {
    /// `network`, `rateLimited`, `unauthorized`, `noKey`, `noModel`, `badReply`, `unsupported`, `device`, `other`.
    pub code: String,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct Outcome {
    /// One entry per input text, in order; `None` where its batch failed.
    pub results: Vec<Option<String>>,
    /// How many texts from the start are translated ("Translated up to ...").
    pub done: i32,
    pub error: Option<Failure>,
    pub from_cache: i32,
    pub detected: Option<String>,
}

impl From<yorin_translator::Outcome> for Outcome {
    fn from(o: yorin_translator::Outcome) -> Self {
        Self {
            done: o.done_prefix() as i32,
            error: o.error.map(|f| Failure {
                code: f.code.as_str().into(),
                message: f.message,
            }),
            from_cache: o.from_cache as i32,
            detected: o.detected,
            results: o.results,
        }
    }
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct LanguageInfo {
    pub code: String,
    pub name: String,
    pub rtl: bool,
    pub deepl: bool,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct ProviderInfo {
    pub id: String,
    pub name: String,
    pub mode: String,
    /// `required`, `optional` or `none`.
    pub key: String,
    pub base_url: String,
    pub base_url_editable: bool,
    pub default_model: String,
    pub has_model_list: bool,
    pub free_tier: bool,
    pub key_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct KeyStatus {
    pub has_key: bool,
    /// The last four characters, for "••••7c2Q".
    pub last4: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct LocalServer {
    /// `ollama` or `lmstudio`.
    pub provider: String,
    pub base_url: String,
    pub models: Vec<String>,
}

#[derive(Debug, Clone, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct TranslateArgs {
    pub texts: Vec<String>,
    /// `subtitles`, `book` or `manga`.
    pub kind: String,
    /// `srt`, `vtt`, `ass`, `html` or `plain`.
    pub format: String,
    pub source: Option<String>,
    pub target: Option<String>,
    /// The web view's language, for the default target.
    pub locale: Option<String>,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct CacheInfo {
    pub bytes: f64,
}

// ---- commands -------------------------------------------------------------------------------------------------

#[tauri::command]
#[specta::specta]
pub fn translation_settings_get(state: State<'_, Arc<TranslationState>>) -> TranslationSettings {
    state.store.all()
}

#[tauri::command]
#[specta::specta]
pub fn translation_settings_set(
    state: State<'_, Arc<TranslationState>>,
    settings: TranslationSettings,
) -> TranslationSettings {
    state.store.set_all(&settings)
}

#[tauri::command]
#[specta::specta]
pub fn translation_languages() -> Vec<LanguageInfo> {
    LANGUAGES
        .iter()
        .map(|l| LanguageInfo {
            code: l.code.into(),
            name: l.name.into(),
            rtl: l.rtl,
            deepl: l.deepl_target.is_some(),
        })
        .collect()
}

#[tauri::command]
#[specta::specta]
pub fn translation_app_target(locale: String) -> String {
    app_target(&locale).to_string()
}

#[tauri::command]
#[specta::specta]
pub fn translation_providers() -> Vec<ProviderInfo> {
    PROVIDERS
        .iter()
        .filter(|p| p.mode == "key")
        .map(|p| ProviderInfo {
            id: p.id.into(),
            name: p.name.into(),
            mode: p.mode.into(),
            key: p.key.as_str().into(),
            base_url: p.base_url.into(),
            base_url_editable: p.base_url_editable,
            default_model: p.default_model.into(),
            has_model_list: p.models_path.is_some(),
            free_tier: p.free_tier,
            key_url: p.key_url.map(Into::into),
        })
        .collect()
}

#[tauri::command]
#[specta::specta]
pub fn translation_key_status(state: State<'_, Arc<TranslationState>>, provider: String) -> KeyStatus {
    let key = state.key(&provider);
    KeyStatus {
        has_key: !key.is_empty(),
        last4: key
            .chars()
            .rev()
            .take(4)
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .collect(),
    }
}

#[tauri::command]
#[specta::specta]
pub fn translation_key_set(
    state: State<'_, Arc<TranslationState>>,
    provider: String,
    key: String,
) -> Result<KeyStatus, AppError> {
    if yorin_translate::provider(&provider).is_none_or(|p| p.mode != "key") {
        return Err(AppError::Settings("Unknown provider".into()));
    }
    let key = key.trim().to_string();
    state.secrets.set(
        &TranslationState::key_account(&provider),
        (!key.is_empty()).then_some(key.as_str()),
    );
    Ok(translation_key_status(state, provider))
}

/// What the provider lists as models (needs the key where one is required).
#[tauri::command]
#[specta::specta]
pub async fn translation_models(
    state: State<'_, Arc<TranslationState>>,
    provider: String,
    base_url: String,
) -> Result<Vec<String>, AppError> {
    let p = yorin_translate::provider(&provider)
        .filter(|p| p.mode == "key")
        .ok_or_else(|| AppError::Settings("Unknown provider".into()))?;
    let path = p
        .models_path
        .ok_or_else(|| AppError::NotFound("This provider has no model list".into()))?;
    let key = state.key(&provider);
    if p.key == KeyNeed::Required && key.is_empty() {
        return Err(AppError::Settings(format!("Add your {} key first", p.name)));
    }
    let base = yorin_translate::providers::base_url(p, &base_url);
    if base.is_empty() {
        return Err(AppError::Settings("Enter the server address first".into()));
    }
    list_models(&state.engine, p.family, &base, path, &key).await
}

async fn list_models(
    engine: &Engine,
    family: Family,
    base: &str,
    path: &str,
    key: &str,
) -> Result<Vec<String>, AppError> {
    let mut headers = Vec::new();
    let mut url = format!("{base}{path}");
    match family {
        Family::AnthropicMessages => {
            headers.push(("x-api-key".to_string(), key.to_string()));
            headers.push(("anthropic-version".into(), "2023-06-01".into()));
            url.push_str("?limit=100");
        }
        Family::Gemini => {
            headers.push(("x-goog-api-key".to_string(), key.to_string()));
            url.push_str("?pageSize=200");
        }
        _ => {
            if !key.is_empty() {
                headers.push(("Authorization".to_string(), format!("Bearer {key}")));
            }
        }
    }
    let reply = engine
        .get(url, headers, Duration::from_secs(10))
        .await
        .map_err(AppError::Network)?;
    if reply.status == 401 || reply.status == 403 {
        return Err(AppError::Settings("The key was refused".into()));
    }
    if !(200..300).contains(&reply.status) {
        return Err(AppError::Network(format!("HTTP {}", reply.status)));
    }
    let v: Value = serde_json::from_str(&reply.body).map_err(|_| AppError::Network("Unexpected answer".into()))?;
    Ok(parse_models(family, &v))
}

/// Model ids from a provider's list answer.
pub fn parse_models(family: Family, v: &Value) -> Vec<String> {
    let mut out: Vec<String> = match family {
        Family::Gemini => v
            .get("models")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter(|m| {
                        m.get("supportedGenerationMethods")
                            .and_then(Value::as_array)
                            .is_none_or(|g| g.iter().any(|x| x == "generateContent"))
                    })
                    .filter_map(|m| m.get("name").and_then(Value::as_str))
                    .map(|n| n.trim_start_matches("models/").to_string())
                    .collect()
            })
            .unwrap_or_default(),
        _ => v
            .get("data")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter_map(|m| m.get("id").and_then(Value::as_str))
                    .map(str::to_string)
                    .collect()
            })
            .unwrap_or_default(),
    };
    out.sort();
    out.dedup();
    out
}

/// Ollama on port 11434 and LM Studio on port 1234, when they are running on this computer.
#[tauri::command]
#[specta::specta]
pub async fn translation_detect_local(state: State<'_, Arc<TranslationState>>) -> Result<Vec<LocalServer>, AppError> {
    let mut out = Vec::new();
    for id in ["ollama", "lmstudio"] {
        let Some(p) = provider(id) else { continue };
        let probe = tokio::time::timeout(
            Duration::from_millis(1500),
            list_models(
                &state.engine,
                p.family,
                p.base_url,
                p.models_path.unwrap_or("/models"),
                "",
            ),
        )
        .await;
        if let Ok(Ok(models)) = probe {
            out.push(LocalServer {
                provider: id.into(),
                base_url: p.base_url.into(),
                models,
            });
        }
    }
    Ok(out)
}

#[tauri::command]
#[specta::specta]
pub async fn translation_translate(
    state: State<'_, Arc<TranslationState>>,
    args: TranslateArgs,
) -> Result<Outcome, AppError> {
    let kind = ContentKind::parse(&args.kind).ok_or_else(|| AppError::Settings("Unknown kind".into()))?;
    let format = Format::parse(&args.format).ok_or_else(|| AppError::Settings("Unknown format".into()))?;
    let source = args.source.unwrap_or_else(|| state.store.all().source);
    let target = args.target.unwrap_or_else(|| state.target(args.locale.as_deref()));
    Ok(state.run(kind, format, &source, &target, args.texts).await)
}

/// A quick check of the chosen engine ("Test" in Settings): translates a short sentence.
#[tauri::command]
#[specta::specta]
pub async fn translation_test(
    state: State<'_, Arc<TranslationState>>,
    locale: Option<String>,
) -> Result<Outcome, AppError> {
    let target = state.target(locale.as_deref());
    let target = if target == "en" { "es".to_string() } else { target };
    Ok(state
        .run(
            ContentKind::Subtitles,
            Format::Plain,
            "en",
            &target,
            vec!["Good morning. Where are you going?".into()],
        )
        .await)
}

#[tauri::command]
#[specta::specta]
pub fn translation_cache_info(state: State<'_, Arc<TranslationState>>) -> CacheInfo {
    CacheInfo {
        bytes: state.engine.cache().map_or(0, |c| c.size()) as f64,
    }
}

#[tauri::command]
#[specta::specta]
pub fn translation_cache_clear(state: State<'_, Arc<TranslationState>>) -> CacheInfo {
    if let Some(c) = state.engine.cache() {
        c.clear();
    }
    translation_cache_info(state)
}

/// The web view's answer to a `translation://device` job: the texts, or why not.
#[tauri::command]
#[specta::specta]
pub fn translation_device_reply(
    state: State<'_, Arc<TranslationState>>,
    id: f64,
    texts: Option<Vec<String>>,
    error: Option<String>,
) {
    let tx = state
        .bridge
        .pending
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(&(id as u64));
    if let Some(tx) = tx {
        let _ = tx.send(match texts {
            Some(t) => Ok(t),
            None => Err(error.unwrap_or_else(|| "The on-device engine failed".into())),
        });
    }
}

/// Backup: the `translation.*` settings.
pub fn backup_settings<R: tauri::Runtime>(app: &AppHandle<R>) -> Vec<yorin_backup::BackupSetting> {
    app.try_state::<Arc<TranslationState>>()
        .map(|s| s.store.export())
        .unwrap_or_default()
}

/// Restore: the `translation.*` settings of a backup.
pub fn restore_settings<R: tauri::Runtime>(app: &AppHandle<R>, settings: &[yorin_backup::RestoredSetting]) {
    if let Some(s) = app.try_state::<Arc<TranslationState>>() {
        if s.store.restore(settings) {
            let _ = app.emit("translation-settings-changed", ());
        }
    }
}

/// `a⟦1⟧ b` → `a b`: placeholders out, spaces collapsed.
pub fn strip_markers(t: &str) -> String {
    let mut out = String::with_capacity(t.len());
    let mut chars = t.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\u{27E6}' {
            let mut rest = String::new();
            let mut closed = false;
            for n in chars.by_ref() {
                if n == '\u{27E7}' {
                    closed = true;
                    break;
                }
                rest.push(n);
                if rest.len() > 8 {
                    break;
                }
            }
            if closed && rest.trim().chars().all(|d| d.is_ascii_digit()) {
                out.push(' ');
            } else {
                out.push(c);
                out.push_str(&rest);
                if closed {
                    out.push('\u{27E7}');
                }
            }
        } else {
            out.push(c);
        }
    }
    let mut collapsed = String::with_capacity(out.len());
    let mut space = false;
    for c in out.chars() {
        if c == ' ' {
            if !space {
                collapsed.push(c);
            }
            space = true;
        } else {
            space = false;
            collapsed.push(c);
        }
    }
    collapsed.trim().to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn markers_are_dropped() {
        assert_eq!(strip_markers("hello⟦1⟧ there"), "hello there");
        assert_eq!(strip_markers("⟦ 2 ⟧a⟦3⟧b"), "a b");
        assert_eq!(strip_markers("keep ⟦x⟧ this"), "keep ⟦x⟧ this");
        assert_eq!(strip_markers("line1\nline2"), "line1\nline2");
    }
}
