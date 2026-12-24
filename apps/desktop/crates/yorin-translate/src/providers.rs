//! Provider presets, request shapes and reply extraction. README, "Providers". No keys are stored here: the caller
//! passes the user's key in, and the fixtures use the literal `KEY`.

use serde_json::{json, Map, Value};

use crate::languages::{language, AUTO};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Family {
    GoogleFree,
    OpenAiChat,
    AnthropicMessages,
    Gemini,
    DeepL,
}

impl Family {
    pub fn parse(s: &str) -> Option<Self> {
        Some(match s {
            "google-free" => Self::GoogleFree,
            "openai-chat" => Self::OpenAiChat,
            "anthropic-messages" => Self::AnthropicMessages,
            "gemini" => Self::Gemini,
            "deepl" => Self::DeepL,
            _ => return None,
        })
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::GoogleFree => "google-free",
            Self::OpenAiChat => "openai-chat",
            Self::AnthropicMessages => "anthropic-messages",
            Self::Gemini => "gemini",
            Self::DeepL => "deepl",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyNeed {
    Required,
    Optional,
    None,
}

impl KeyNeed {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Required => "required",
            Self::Optional => "optional",
            Self::None => "none",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Provider {
    pub id: &'static str,
    pub name: &'static str,
    /// `online` or `key`.
    pub mode: &'static str,
    pub family: Family,
    pub base_url: &'static str,
    pub base_url_editable: bool,
    pub key: KeyNeed,
    pub default_model: &'static str,
    pub models_path: Option<&'static str>,
    pub json_mode: bool,
    pub free_tier: bool,
    pub key_url: Option<&'static str>,
    /// The batch preset name (`online`, `llm`, `deepl`).
    pub batch: &'static str,
}

pub const DEEPL_FREE_BASE_URL: &str = "https://api-free.deepl.com";

macro_rules! p {
    ($id:expr, $name:expr, $mode:expr, $fam:ident, $base:expr, $edit:expr, $key:ident, $model:expr, $mp:expr, $json:expr, $free:expr, $ku:expr, $batch:expr) => {
        Provider {
            id: $id,
            name: $name,
            mode: $mode,
            family: Family::$fam,
            base_url: $base,
            base_url_editable: $edit,
            key: KeyNeed::$key,
            default_model: $model,
            models_path: $mp,
            json_mode: $json,
            free_tier: $free,
            key_url: $ku,
            batch: $batch,
        }
    };
}

pub const PROVIDERS: &[Provider] = &[
    p!(
        "google",
        "Google (free)",
        "online",
        GoogleFree,
        "https://translate.googleapis.com",
        false,
        None,
        "",
        None,
        false,
        true,
        None,
        "online"
    ),
    p!(
        "openai",
        "OpenAI (ChatGPT)",
        "key",
        OpenAiChat,
        "https://api.openai.com/v1",
        false,
        Required,
        "gpt-4.1-mini",
        Some("/models"),
        true,
        false,
        Some("https://platform.openai.com/api-keys"),
        "llm"
    ),
    p!(
        "anthropic",
        "Anthropic (Claude)",
        "key",
        AnthropicMessages,
        "https://api.anthropic.com/v1",
        false,
        Required,
        "claude-haiku-4-5",
        Some("/models"),
        false,
        false,
        Some("https://console.anthropic.com/settings/keys"),
        "llm"
    ),
    p!(
        "gemini",
        "Google Gemini",
        "key",
        Gemini,
        "https://generativelanguage.googleapis.com/v1beta",
        false,
        Required,
        "gemini-2.5-flash",
        Some("/models"),
        true,
        true,
        Some("https://aistudio.google.com/apikey"),
        "llm"
    ),
    p!(
        "deepl",
        "DeepL",
        "key",
        DeepL,
        "https://api.deepl.com",
        false,
        Required,
        "",
        None,
        false,
        true,
        Some("https://www.deepl.com/your-account/keys"),
        "deepl"
    ),
    p!(
        "groq",
        "Groq",
        "key",
        OpenAiChat,
        "https://api.groq.com/openai/v1",
        false,
        Required,
        "llama-3.3-70b-versatile",
        Some("/models"),
        true,
        true,
        Some("https://console.groq.com/keys"),
        "llm"
    ),
    p!(
        "openrouter",
        "OpenRouter",
        "key",
        OpenAiChat,
        "https://openrouter.ai/api/v1",
        false,
        Required,
        "google/gemini-2.5-flash",
        Some("/models"),
        false,
        true,
        Some("https://openrouter.ai/keys"),
        "llm"
    ),
    p!(
        "deepseek",
        "DeepSeek",
        "key",
        OpenAiChat,
        "https://api.deepseek.com/v1",
        false,
        Required,
        "deepseek-chat",
        Some("/models"),
        true,
        false,
        Some("https://platform.deepseek.com/api_keys"),
        "llm"
    ),
    p!(
        "ollama",
        "Ollama",
        "key",
        OpenAiChat,
        "http://localhost:11434/v1",
        true,
        None,
        "",
        Some("/models"),
        false,
        true,
        None,
        "llm"
    ),
    p!(
        "lmstudio",
        "LM Studio",
        "key",
        OpenAiChat,
        "http://localhost:1234/v1",
        true,
        None,
        "",
        Some("/models"),
        false,
        true,
        None,
        "llm"
    ),
    p!(
        "custom",
        "Other (OpenAI-compatible)",
        "key",
        OpenAiChat,
        "",
        true,
        Optional,
        "",
        Some("/models"),
        false,
        false,
        None,
        "llm"
    ),
];

pub fn provider(id: &str) -> Option<&'static Provider> {
    PROVIDERS.iter().find(|p| p.id == id)
}

#[derive(Debug, Clone, PartialEq)]
pub struct HttpRequest {
    pub method: &'static str,
    pub url: String,
    pub headers: Vec<(String, String)>,
    pub body: Value,
}

/// The base URL in use: the user's when the preset allows it and it isn't empty, without trailing `/`.
pub fn base_url(p: &Provider, user_base_url: &str) -> String {
    let b = if p.base_url_editable && !user_base_url.is_empty() {
        user_base_url
    } else {
        p.base_url
    };
    b.trim_end_matches('/').to_string()
}

/// A chat request for an LLM provider (`openai-chat`, `anthropic-messages`, `gemini`); `None` for the others.
pub fn llm_request(
    p: &Provider,
    user_base_url: &str,
    model: &str,
    key: &str,
    system: &str,
    user: &str,
) -> Option<HttpRequest> {
    let b = base_url(p, user_base_url);
    let m = if model.is_empty() { p.default_model } else { model };
    let ct = ("Content-Type".to_string(), "application/json".to_string());
    match p.family {
        Family::OpenAiChat => {
            let mut headers = vec![ct];
            if !key.is_empty() {
                headers.push(("Authorization".into(), format!("Bearer {key}")));
            }
            let mut body = json!({
                "model": m,
                "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
            });
            if p.json_mode {
                body["response_format"] = json!({"type": "json_object"});
            }
            Some(HttpRequest {
                method: "POST",
                url: format!("{b}/chat/completions"),
                headers,
                body,
            })
        }
        Family::AnthropicMessages => Some(HttpRequest {
            method: "POST",
            url: format!("{b}/messages"),
            headers: vec![
                ct,
                ("anthropic-version".into(), "2023-06-01".into()),
                ("x-api-key".into(), key.to_string()),
            ],
            body: json!({
                "model": m,
                "max_tokens": 8192,
                "temperature": 0,
                "system": system,
                "messages": [{"role": "user", "content": user}],
            }),
        }),
        Family::Gemini => Some(HttpRequest {
            method: "POST",
            url: format!("{b}/models/{m}:generateContent"),
            headers: vec![ct, ("x-goog-api-key".into(), key.to_string())],
            body: json!({
                "systemInstruction": {"parts": [{"text": system}]},
                "contents": [{"role": "user", "parts": [{"text": user}]}],
                "generationConfig": {"temperature": 0, "responseMimeType": "application/json"},
            }),
        }),
        Family::GoogleFree | Family::DeepL => None,
    }
}

/// A DeepL request; `None` when DeepL doesn't offer one of the languages.
pub fn deepl_request(key: &str, texts: &[String], source: &str, target: &str) -> Option<HttpRequest> {
    let base = if key.ends_with(":fx") {
        DEEPL_FREE_BASE_URL
    } else {
        provider("deepl")?.base_url
    };
    let mut body = Map::new();
    body.insert("text".into(), json!(texts));
    body.insert("target_lang".into(), json!(language(target)?.deepl_target?));
    if source != AUTO {
        body.insert("source_lang".into(), json!(language(source)?.deepl_source?));
    }
    Some(HttpRequest {
        method: "POST",
        url: format!("{base}/v2/translate"),
        headers: vec![
            ("Content-Type".into(), "application/json".into()),
            ("Authorization".into(), format!("DeepL-Auth-Key {key}")),
        ],
        body: Value::Object(body),
    })
}

/// What the model or DeepL answered.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Extracted {
    Text(String),
    Texts(Vec<String>),
}

fn concat_texts(items: &[Value], filter_type: bool) -> Option<String> {
    let mut out = String::new();
    let mut any = false;
    for it in items {
        if filter_type && it.get("type").and_then(Value::as_str) != Some("text") {
            continue;
        }
        if let Some(t) = it.get("text").and_then(Value::as_str) {
            out.push_str(t);
            any = true;
        }
    }
    any.then_some(out)
}

pub fn extract_reply(family: Family, response: &Value) -> Option<Extracted> {
    match family {
        Family::OpenAiChat => response
            .pointer("/choices/0/message/content")
            .and_then(Value::as_str)
            .map(|s| Extracted::Text(s.to_string())),
        Family::AnthropicMessages => concat_texts(response.get("content")?.as_array()?, true).map(Extracted::Text),
        Family::Gemini => {
            concat_texts(response.pointer("/candidates/0/content/parts")?.as_array()?, false).map(Extracted::Text)
        }
        Family::DeepL => {
            let list = response.get("translations")?.as_array()?;
            list.iter()
                .map(|t| t.get("text").and_then(Value::as_str).map(str::to_string))
                .collect::<Option<Vec<_>>>()
                .map(Extracted::Texts)
        }
        Family::GoogleFree => None,
    }
}
