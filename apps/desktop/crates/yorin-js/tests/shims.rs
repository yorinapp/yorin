//! The manga shim cases of `contracts/fixtures/sources/{paperback,mana,suwatte,seanime}/cases.json` through QuickJS with
//! the bundled novel runtime scripts and shims: the same cases `contracts/source-shims/test/run.mjs` and the iOS
//! `ShimFixtureTests` run (routes, `before`, `equals`, `error.contains`, `requests`). Synthetic hosts only; HTTP is
//! answered from the case file's routes.

use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

use serde_json::{json, Value};
use yorin_js::{
    shims::{ShimBundle, ShimFormat},
    BoxFuture, Extension, HostEnv, JsError, MemoryPrefs, Prefs, Transport, WebViewRunner,
};
use yorin_net::{NetError, Request, Response};

fn fixtures() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../../contracts/fixtures/sources")
}

fn read(path: &Path) -> String {
    std::fs::read_to_string(path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
}

fn read_json(path: &Path) -> Value {
    serde_json::from_str(&read(path)).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
}

type Log = Arc<Mutex<Vec<String>>>;

struct Routes {
    spec: Value,
    dir: PathBuf,
    log: Log,
}

impl Transport for Routes {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let url = request.url.split('#').next().unwrap_or_default().to_string();
        let body = request.body.as_ref().map(|b| String::from_utf8_lossy(b).to_string());
        let mut line = format!("{} {url}", request.method);
        for name in self.spec["logHeaders"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            if let Some((_, v)) = request.headers.iter().find(|(k, _)| k.eq_ignore_ascii_case(name)) {
                line.push_str(&format!(" {name}={v}"));
            }
        }
        if let Some(body) = body.as_deref().filter(|b| !b.is_empty()) {
            line.push_str(&format!(" body={body}"));
        }
        self.log.lock().unwrap().push(line);
        let route = self.spec["routes"].as_array().and_then(|routes| {
            routes.iter().find(|r| {
                let target = r["url"].as_str().unwrap_or_default();
                let hit = if r["match"].as_str() == Some("prefix") {
                    url.starts_with(target)
                } else {
                    url == target
                };
                hit && r["method"].as_str().is_none_or(|m| m == request.method)
                    && r["requestBody"].as_str().is_none_or(|b| Some(b) == body.as_deref())
            })
        });
        let response = match route {
            Some(r) => {
                let data = match r["file"].as_str() {
                    Some(file) => std::fs::read(self.dir.join(file)).expect("route file"),
                    None => r["body"]
                        .as_str()
                        .map(|s| s.as_bytes().to_vec())
                        .unwrap_or_else(|| r["body"].to_string().into_bytes()),
                };
                Response {
                    status: r["status"].as_u64().unwrap_or(200) as u16,
                    url: url.clone(),
                    headers: r["headers"]
                        .as_object()
                        .map(|h| {
                            h.iter()
                                .map(|(k, v)| (k.to_lowercase(), v.as_str().unwrap_or_default().to_string()))
                                .collect()
                        })
                        .unwrap_or_default(),
                    set_cookie: vec![],
                    body: data.into(),
                }
            }
            None => Response {
                status: 404,
                url: url.clone(),
                headers: vec![],
                set_cookie: vec![],
                body: b"not found".to_vec().into(),
            },
        };
        Box::pin(async move { Ok(response) })
    }
}

/// The reference runner's fake WebView: the poll script runs in its own context until it answers.
struct FakeWebView {
    log: Log,
}

impl WebViewRunner for FakeWebView {
    fn run(&self, payload_json: String) -> BoxFuture<Result<String, String>> {
        let payload: Value = serde_json::from_str(&payload_json).unwrap_or_default();
        let url = payload["url"].as_str().unwrap_or_default().to_string();
        let html = payload["html"].as_str().map(str::to_string);
        self.log
            .lock()
            .unwrap()
            .push(format!("WEBVIEW {url}{}", if html.is_some() { " (html)" } else { "" }));
        let poll = payload["pollScript"].as_str().map(str::to_string);
        Box::pin(async move {
            let result = poll.and_then(|script| {
                let rt = rquickjs::Runtime::new().ok()?;
                let ctx = rquickjs::Context::full(&rt).ok()?;
                ctx.with(|ctx| {
                    let _ = ctx.eval::<(), _>("var window = this; var self = this;");
                    (0..=20).find_map(|_| {
                        let answer = ctx
                            .eval::<rquickjs::Value, _>(script.as_bytes().to_vec())
                            .ok()
                            .and_then(|v| v.as_string().and_then(|s| s.to_string().ok()))
                            .filter(|s| !s.is_empty());
                        // The page's promises settle between polls, like the reference runner's setImmediate.
                        while ctx.drain_jobs().is_err() {}
                        answer
                    })
                })
            });
            Ok(json!({
                "payloads": [],
                "result": result,
                "html": html.clone().unwrap_or_default(),
                "url": url,
                "timedOut": result.is_none(),
            })
            .to_string())
        })
    }
}

fn dump(value: Value) -> String {
    value.to_string()
}

/// What the host hands `load`: the entry of the repository file, as the app reads it.
fn entry_json(format: &str, source: &Value, dir: &Path) -> String {
    let id = source["id"].as_str().unwrap_or_default();
    match format {
        "paperback" => {
            let repo = read_json(&dir.join(source["versioning"].as_str().unwrap()));
            let entry = repo["sources"]
                .as_array()
                .unwrap()
                .iter()
                .find(|s| s["id"] == id)
                .cloned();
            dump(json!({ "source": entry, "builtWith": repo["builtWith"], "repoUrl": source["repoUrl"] }))
        }
        "mana" => {
            let list = read_json(&dir.join(source["list"].as_str().unwrap()));
            let entry = list["sources"]
                .as_array()
                .unwrap()
                .iter()
                .find(|s| s["id"] == id)
                .cloned();
            dump(json!({ "source": entry, "repoUrl": source["repoUrl"] }))
        }
        "suwatte" => {
            let list = read_json(&dir.join(source["list"].as_str().unwrap()));
            let entry = list["runners"]
                .as_array()
                .unwrap()
                .iter()
                .find(|s| s["id"] == id)
                .cloned();
            dump(json!({ "runner": entry, "listUrl": source["repoUrl"] }))
        }
        _ => {
            let mut entry = json!({
                "manifest": read_json(&dir.join(source["manifest"].as_str().unwrap())),
                "manifestUrl": source["manifestUrl"],
            });
            if source["transpiled"].as_bool() == Some(true) {
                entry["transpiled"] = json!(true);
            }
            dump(entry)
        }
    }
}

async fn run_case(format: &str, spec: &Value, case: &Value, failures: &mut Vec<String>) {
    let dir = fixtures().join(format);
    let name = format!("{format}: {}", case["name"].as_str().unwrap_or_default());
    let log: Log = Arc::new(Mutex::new(Vec::new()));
    let prefs = Arc::new(MemoryPrefs::default());
    let mut env = HostEnv::new(
        Arc::new(Routes {
            spec: spec.clone(),
            dir: dir.clone(),
            log: log.clone(),
        }),
        tokio::runtime::Handle::current(),
    );
    env.prefs = prefs.clone();
    env.webview = Some(Arc::new(FakeWebView { log: log.clone() }));
    let source = &spec["sources"][case["source"].as_str().unwrap_or_default()];
    let code = source["code"].as_str().map(|f| read(&dir.join(f))).unwrap_or_default();
    let bundle = ShimBundle::new(
        ShimFormat::parse(format).unwrap(),
        entry_json(format, source, &dir),
        code,
    );
    let call = case["call"].as_str().unwrap_or_default();
    let expect = &case["expect"];
    let got: Result<Value, String> = async {
        let extension = tokio::task::spawn_blocking(move || Extension::load(&bundle.script(), "shim", env))
            .await
            .map_err(|e| e.to_string())?
            .map_err(|e: JsError| e.to_string())?;
        if let Some(stored) = case["prefs"].as_object() {
            let id = extension.sources[0].id;
            for (key, value) in stored {
                let text = serde_json::to_string(value).unwrap();
                prefs.set(id, key, Some(&serde_json::to_string(&text).unwrap()));
            }
        }
        match call {
            "load" => Ok(json!(true)),
            "describe" => serde_json::from_str(&extension.sources[0].raw).map_err(|e| e.to_string()),
            _ => {
                for before in case["before"].as_array().into_iter().flatten() {
                    let result = extension
                        .invoke(0, before["call"].as_str().unwrap_or_default(), &before["args"])
                        .await;
                    if before["expectError"].as_bool() == Some(true) && result.is_ok() {
                        return Err(format!("before {} should have failed", before["call"]));
                    }
                }
                let args = if case["args"].is_null() {
                    json!([])
                } else {
                    case["args"].clone()
                };
                let text = extension.invoke(0, call, &args).await.map_err(|e| e.to_string())?;
                serde_json::from_str(&text).map_err(|e| e.to_string())
            }
        }
    }
    .await;
    match (expect["error"]["contains"].as_str(), got) {
        (Some(needle), Ok(v)) => failures.push(format!("{name}: expected an error with {needle:?}, got {v}")),
        (Some(needle), Err(e)) if !e.contains(needle) => {
            failures.push(format!("{name}: expected an error with {needle:?}, got {e:?}"))
        }
        (Some(_), Err(_)) => {}
        (None, Err(e)) => failures.push(format!("{name}: {e}")),
        (None, Ok(v)) => {
            if !expect["equals"].is_null() && v != expect["equals"] {
                failures.push(format!(
                    "{name}: result differs\n  expected {}\n  actual   {v}",
                    expect["equals"]
                ));
            }
        }
    }
    if let Some(requests) = expect["requests"].as_array() {
        let wanted: Vec<String> = requests.iter().filter_map(|r| r.as_str().map(str::to_string)).collect();
        let actual = log.lock().unwrap().clone();
        if wanted != actual {
            failures.push(format!(
                "{name}: requests differ\n  expected {wanted:?}\n  actual   {actual:?}"
            ));
        }
    }
}

async fn run_format(format: &str) -> usize {
    let spec = read_json(&fixtures().join(format).join("cases.json"));
    let mut failures = Vec::new();
    let mut count = 0;
    for case in spec["cases"].as_array().unwrap() {
        if case["context"].as_str().unwrap_or("manga") != "manga" {
            continue;
        }
        count += 1;
        run_case(format, &spec, case, &mut failures).await;
    }
    assert!(
        failures.is_empty(),
        "{} of {count} cases failed:\n{}",
        failures.len(),
        failures.join("\n")
    );
    count
}

#[tokio::test(flavor = "multi_thread")]
async fn paperback_cases() {
    assert_eq!(run_format("paperback").await, 36);
}

#[tokio::test(flavor = "multi_thread")]
async fn mana_cases() {
    assert_eq!(run_format("mana").await, 20);
}

#[tokio::test(flavor = "multi_thread")]
async fn suwatte_cases() {
    assert_eq!(run_format("suwatte").await, 22);
}

#[tokio::test(flavor = "multi_thread")]
async fn seanime_manga_cases() {
    assert_eq!(run_format("seanime").await, 14);
}

#[test]
fn repositories_read_like_the_fixtures() {
    let read_repo = |format: ShimFormat, file: &str, url: &str| {
        yorin_js::repo::parse(format, &read(&fixtures().join(file)), url).unwrap()
    };
    let paperback = read_repo(
        ShimFormat::Paperback,
        "paperback/v09/versioning.json",
        "https://example.test/paperback/0.9/stable/versioning.json",
    );
    assert_eq!(paperback.entries.len(), 1);
    assert_eq!(
        paperback.entries[0].code_url.as_deref(),
        Some("https://example.test/paperback/0.9/stable/ExampleExtension/index.js")
    );
    let mana = read_repo(
        ShimFormat::Mana,
        "mana/sources.json",
        "https://example.test/mana/sources.json",
    );
    assert_eq!(mana.entries.len(), 2);
    assert_eq!(
        mana.entries[0].code_url.as_deref(),
        Some("https://example.test/mana/sources/Example%20Mana.mana")
    );
    assert!(!mana.entries[1].supported);
    let suwatte = read_repo(
        ShimFormat::Suwatte,
        "suwatte/runners.json",
        "https://example.test/suwatte/runners.json",
    );
    assert_eq!(
        suwatte.entries[0].code_url.as_deref(),
        Some("https://example.test/suwatte/runners/example.stt")
    );
    let seanime = read_repo(
        ShimFormat::Seanime,
        "seanime/manga.json",
        "https://example.test/seanime/manga.json",
    );
    assert_eq!(seanime.entries[0].seanime_kind.as_deref(), Some("manga"));
    assert_eq!(
        seanime.entries[0].code_url.as_deref(),
        Some("https://example.test/seanime/manga.js")
    );
    assert!(yorin_js::repo::parse(ShimFormat::Paperback, "{}", "https://x.test").is_err());
}
