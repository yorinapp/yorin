//! The engine against a tiny local server that speaks the providers' shapes (no real keys, no real services):
//! request shape (path, headers, body), reply parsing, batching with context, caching, retry and partial results.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde_json::{json, Value};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use yorin_translate::{ContentKind, Format};
use yorin_translator::{Cache, Call, Config, Engine, FailureCode, Mode, NetTransport, Reply, Request, Transport};

#[derive(Debug, Clone)]
struct Seen {
    path: String,
    headers: Vec<(String, String)>,
    body: String,
}

type Handler = Arc<dyn Fn(&Seen) -> (u16, String) + Send + Sync>;

async fn serve(handler: Handler) -> (String, Arc<Mutex<Vec<Seen>>>) {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let seen = Arc::new(Mutex::new(Vec::new()));
    let log = seen.clone();
    tokio::spawn(async move {
        loop {
            let Ok((mut sock, _)) = listener.accept().await else {
                return;
            };
            let handler = handler.clone();
            let log = log.clone();
            tokio::spawn(async move {
                let mut buf = Vec::new();
                let mut tmp = [0u8; 4096];
                let (head_end, len) = loop {
                    let n = sock.read(&mut tmp).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    buf.extend_from_slice(&tmp[..n]);
                    if let Some(p) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                        let head = String::from_utf8_lossy(&buf[..p]).to_lowercase();
                        let len = head
                            .lines()
                            .find_map(|l| {
                                l.strip_prefix("content-length:")
                                    .map(|v| v.trim().parse::<usize>().unwrap_or(0))
                            })
                            .unwrap_or(0);
                        break (p + 4, len);
                    }
                };
                while buf.len() < head_end + len {
                    let n = sock.read(&mut tmp).await.unwrap_or(0);
                    if n == 0 {
                        break;
                    }
                    buf.extend_from_slice(&tmp[..n]);
                }
                let head = String::from_utf8_lossy(&buf[..head_end]).to_string();
                let mut lines = head.lines();
                let path = lines.next().unwrap_or("").split(' ').nth(1).unwrap_or("").to_string();
                let headers = lines
                    .filter_map(|l| l.split_once(": "))
                    .map(|(k, v)| (k.to_lowercase(), v.to_string()))
                    .collect();
                let body = String::from_utf8_lossy(&buf[head_end..]).to_string();
                let seen = Seen { path, headers, body };
                log.lock().unwrap().push(seen.clone());
                let (status, out) = handler(&seen);
                let resp = format!(
                    "HTTP/1.1 {status} X\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{out}",
                    out.len()
                );
                let _ = sock.write_all(resp.as_bytes()).await;
            });
        }
    });
    (format!("http://{addr}"), seen)
}

/// Sends every request to the local server whatever host it names, keeping the path.
struct Rewrite {
    inner: NetTransport,
    base: String,
}

impl Transport for Rewrite {
    fn send(&self, mut call: Call) -> yorin_translator_boxed::BoxFuture<'_, Result<Reply, String>> {
        let rest = call.url.splitn(4, '/').nth(3).unwrap_or("").to_string();
        call.url = format!("{}/{}", self.base, rest);
        self.inner.send(call)
    }
}

mod yorin_translator_boxed {
    pub use std::future::Future;
    pub use std::pin::Pin;
    pub type BoxFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;
}

fn engine(base: &str, cache: Option<Cache>) -> Engine {
    let t = Rewrite {
        inner: NetTransport::new().unwrap(),
        base: base.to_string(),
    };
    let mut e = Engine::new(Arc::new(t), cache, None);
    e.retry_delay = Duration::from_millis(10);
    e
}

fn cfg(provider: &str, model: &str, base_url: &str, key: &str) -> Config {
    Config {
        mode: Mode::Key,
        provider: provider.into(),
        model: model.into(),
        base_url: base_url.into(),
        key: key.into(),
        device_model: String::new(),
    }
}

fn req(texts: &[&str]) -> Request {
    Request {
        kind: ContentKind::Subtitles,
        format: Format::Srt,
        source: "ja".into(),
        target: "en".into(),
        texts: texts.iter().map(|s| s.to_string()).collect(),
        fresh: false,
    }
}

/// The model's reply for a user message: each text upper-cased, as JSON the way the prompt asks.
fn shout(user: &str) -> String {
    let v: Value = serde_json::from_str(user).unwrap();
    let t: Vec<Value> = v["t"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| json!({"id": e["id"], "text": e["text"].as_str().unwrap().to_uppercase()}))
        .collect();
    json!({"t": t}).to_string()
}

#[tokio::test]
async fn openai_compatible_shape_and_tags() {
    let h: Handler = Arc::new(|s| {
        let b: Value = serde_json::from_str(&s.body).unwrap();
        let user = b["messages"][1]["content"].as_str().unwrap();
        (
            200,
            json!({"choices": [{"message": {"content": format!("```json\n{}\n```", shout(user))}}]}).to_string(),
        )
    });
    let (base, seen) = serve(h).await;
    let e = engine(&base, None);
    // `custom` takes any base URL; the key goes in a bearer header.
    let out = e
        .translate(
            &cfg("custom", "m1", &format!("{base}/v1"), "sk-test-1234"),
            &req(&["<i>hello</i> there", "a\nb"]),
        )
        .await;
    assert!(out.complete(), "{:?}", out.error);
    assert_eq!(out.results[0].as_deref(), Some("<i>HELLO</i> THERE"));
    let s = seen.lock().unwrap();
    assert_eq!(s[0].path, "/v1/chat/completions");
    assert!(s[0]
        .headers
        .contains(&("authorization".into(), "Bearer sk-test-1234".into())));
    let b: Value = serde_json::from_str(&s[0].body).unwrap();
    assert_eq!(b["model"], "m1");
    assert_eq!(b["messages"][0]["role"], "system");
    assert!(b["messages"][0]["content"].as_str().unwrap().contains("Japanese"));
    // The `<i>` tag travelled as a placeholder, not as markup.
    assert!(b["messages"][1]["content"].as_str().unwrap().contains("hello⟦1⟧ there"));
}

#[tokio::test]
async fn anthropic_gemini_deepl_shapes() {
    let h: Handler = Arc::new(|s| {
        let b: Value = serde_json::from_str(&s.body).unwrap();
        if s.path.starts_with("/v1/messages") {
            let user = b["messages"][0]["content"].as_str().unwrap();
            (
                200,
                json!({"content": [{"type": "text", "text": shout(user)}]}).to_string(),
            )
        } else if s.path.contains(":generateContent") {
            let user = b["contents"][0]["parts"][0]["text"].as_str().unwrap();
            (
                200,
                json!({"candidates": [{"content": {"parts": [{"text": shout(user)}]}}]}).to_string(),
            )
        } else {
            let t: Vec<Value> = b["text"]
                .as_array()
                .unwrap()
                .iter()
                .map(|x| json!({"text": x.as_str().unwrap().to_uppercase()}))
                .collect();
            (200, json!({"translations": t}).to_string())
        }
    });
    let (base, seen) = serve(h).await;
    let e = engine(&base, None);
    for (p, key) in [("anthropic", "ak"), ("gemini", "gk"), ("deepl", "dk:fx")] {
        let out = e.translate(&cfg(p, "", "", key), &req(&["one", "two"])).await;
        assert!(out.complete(), "{p}: {:?}", out.error);
        assert_eq!(out.results[1].as_deref(), Some("TWO"), "{p}");
    }
    let s = seen.lock().unwrap();
    assert_eq!(s[0].path, "/v1/messages");
    assert!(s[0].headers.contains(&("x-api-key".into(), "ak".into())));
    assert!(s[0]
        .headers
        .contains(&("anthropic-version".into(), "2023-06-01".into())));
    assert!(s[1].path.starts_with("/v1beta/models/gemini-2.5-flash:generateContent"));
    assert!(s[1].headers.contains(&("x-goog-api-key".into(), "gk".into())));
    assert_eq!(s[2].path, "/v2/translate");
    assert!(s[2]
        .headers
        .contains(&("authorization".into(), "DeepL-Auth-Key dk:fx".into())));
    let b: Value = serde_json::from_str(&s[2].body).unwrap();
    assert_eq!(b["target_lang"], "EN-US");
    assert_eq!(b["source_lang"], "JA");
}

#[tokio::test]
async fn batches_context_cache_and_retry() {
    let calls = Arc::new(Mutex::new(0usize));
    let c2 = calls.clone();
    let h: Handler = Arc::new(move |s| {
        let b: Value = serde_json::from_str(&s.body).unwrap();
        let user = b["messages"][1]["content"].as_str().unwrap();
        let mut n = c2.lock().unwrap();
        *n += 1;
        if *n == 1 {
            return (503, "{}".into()); // the first try of the first batch fails; the retry works
        }
        (
            200,
            json!({"choices": [{"message": {"content": shout(user)}}]}).to_string(),
        )
    });
    let (base, seen) = serve(h).await;
    let dir = std::env::temp_dir().join(format!("yorin-tr-eng-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let e = engine(&base, Some(Cache::new(&dir)));
    let texts: Vec<String> = (0..45).map(|i| format!("line {i}")).collect();
    let r = Request {
        texts: texts.clone(),
        ..req(&[])
    };
    let c = cfg("ollama", "qwen", &format!("{base}/v1"), "");
    let out = e.translate(&c, &r).await;
    assert!(out.complete(), "{:?}", out.error);
    assert_eq!(out.results[44].as_deref(), Some("LINE 44"));
    {
        let s = seen.lock().unwrap();
        // 45 segments = batches of 40 and 5, plus one retry; no key means no Authorization header.
        assert_eq!(s.len(), 3);
        assert!(!s[0].headers.iter().any(|(k, _)| k == "authorization"));
        let second: Value = serde_json::from_str(&s[2].body).unwrap();
        let user: Value = serde_json::from_str(second["messages"][1]["content"].as_str().unwrap()).unwrap();
        assert_eq!(user["context"], json!(["line 37", "line 38", "line 39"]));
        assert_eq!(user["t"][0]["id"], 1);
    }
    // The second run is all cache: no request.
    let again = e.translate(&c, &r).await;
    assert!(again.complete());
    assert_eq!(again.from_cache, 45);
    assert_eq!(seen.lock().unwrap().len(), 3);
    assert!(e.cache().unwrap().size() > 0);
    e.cache().unwrap().clear();
}

#[tokio::test]
async fn partial_result_stops_at_the_failed_batch() {
    let h: Handler = Arc::new(|s| {
        let b: Value = serde_json::from_str(&s.body).unwrap();
        let user = b["messages"][1]["content"].as_str().unwrap();
        if user.contains("line 41") {
            return (500, json!({"error": {"message": "overloaded"}}).to_string());
        }
        (
            200,
            json!({"choices": [{"message": {"content": shout(user)}}]}).to_string(),
        )
    });
    let (base, _) = serve(h).await;
    let e = engine(&base, None);
    let texts: Vec<String> = (0..45).map(|i| format!("line {i}")).collect();
    let out = e
        .translate(
            &cfg("ollama", "m", &format!("{base}/v1"), ""),
            &Request { texts, ..req(&[]) },
        )
        .await;
    assert!(!out.complete());
    assert_eq!(out.done_prefix(), 40);
    let f = out.error.unwrap();
    assert_eq!(f.code, FailureCode::Other);
    assert!(f.message.contains("overloaded"));
}

#[tokio::test]
async fn bad_replies_and_missing_key() {
    let h: Handler = Arc::new(|_| {
        (
            200,
            json!({"choices": [{"message": {"content": "{\"t\":[{\"id\":1,\"text\":\"x\"}]}"}}]}).to_string(),
        )
    });
    let (base, _) = serve(h).await;
    let e = engine(&base, None);
    // A reply with a missing id fails the batch (twice, with the retry).
    let out = e
        .translate(&cfg("ollama", "m", &format!("{base}/v1"), ""), &req(&["a", "b"]))
        .await;
    assert_eq!(out.error.as_ref().unwrap().code, FailureCode::BadReply);
    assert_eq!(out.done_prefix(), 0);
    // A required key is checked before any request.
    let out = e.translate(&cfg("openai", "", "", ""), &req(&["a"])).await;
    assert_eq!(out.error.unwrap().code, FailureCode::NoKey);
    // Local servers with no default model ask for one.
    let out = e.translate(&cfg("ollama", "", "", ""), &req(&["a"])).await;
    assert_eq!(out.error.unwrap().code, FailureCode::NoModel);
}

#[tokio::test]
async fn google_free_shape_and_separator_split() {
    // Google's answer: sentence chunks whose first element is the translation; the lines are joined with `\n|||\n`.
    let h: Handler = Arc::new(|s| {
        let q = s.body.strip_prefix("q=").unwrap_or("");
        let decoded: String = {
            let bytes = q.as_bytes();
            let mut out = Vec::new();
            let mut i = 0;
            while i < bytes.len() {
                if bytes[i] == b'%' {
                    out.push(u8::from_str_radix(&q[i + 1..i + 3], 16).unwrap());
                    i += 3;
                } else {
                    out.push(bytes[i]);
                    i += 1;
                }
            }
            String::from_utf8(out).unwrap()
        };
        let t = decoded.to_uppercase();
        (200, json!([[[t, decoded, null, null, 1]], null, "ja"]).to_string())
    });
    let (base, seen) = serve(h).await;
    let e = engine(&base, None);
    let out = e
        .translate(
            &Config {
                mode: Mode::Online,
                ..cfg("openai", "", "", "")
            },
            &req(&["konnichiwa", "<b>sayonara</b>"]),
        )
        .await;
    assert!(out.complete(), "{:?}", out.error);
    assert_eq!(out.results[1].as_deref(), Some("<b>SAYONARA</b>"));
    assert_eq!(out.detected.as_deref(), Some("ja"));
    let s = seen.lock().unwrap();
    assert!(s[0].path.contains("/translate_a/single"));
    assert!(s[0].path.contains("sl=ja") && s[0].path.contains("tl=en"));
    assert!(s[0].headers.contains(&(
        "content-type".into(),
        "application/x-www-form-urlencoded;charset=UTF-8".into()
    )));
}

#[tokio::test]
async fn serbian_latin_asks_google_for_serbian_and_writes_latin() {
    let h: Handler = Arc::new(|_| {
        (
            200,
            json!([[["Здраво, Љубо!", "x", null, null, 1]], null, "en"]).to_string(),
        )
    });
    let (base, seen) = serve(h).await;
    let e = engine(&base, None);
    let mut r = req(&["Hello, Ljubo!"]);
    r.target = "sr-Latn".into();
    let out = e
        .translate(
            &Config {
                mode: Mode::Online,
                ..cfg("openai", "", "", "")
            },
            &r,
        )
        .await;
    assert!(out.complete(), "{:?}", out.error);
    assert_eq!(out.results[0].as_deref(), Some("Zdravo, Ljubo!"));
    let s = seen.lock().unwrap();
    assert!(
        s[0].path.contains("tl=sr&") || s[0].path.ends_with("tl=sr"),
        "{}",
        s[0].path
    );
}
