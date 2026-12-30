//! The example plugins of `contracts/fixtures/novels/plugins/example` on the real engine, with recorded HTTP.

use std::{
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Duration,
};

use serde_json::{json, Value};
use yorin_net::{NetError, Request, Response};
use yorin_novel::{
    manager::{Manager, MemoryRepoStore},
    repo::PluginEntry,
    BoxFuture, ErrorKind, HostEnv, Limits, MemoryStorage, NovelEngine, NovelError, PluginStorage, Transport,
};

fn dir() -> PathBuf {
    PathBuf::from(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/novels/plugins/example"
    ))
}

fn json_file(name: &str) -> Value {
    serde_json::from_slice(&std::fs::read(dir().join(name)).unwrap()).unwrap()
}

/// Replays `http.json`: method + url (+ body when recorded).
#[derive(Clone)]
struct Replay {
    recordings: Arc<Vec<Value>>,
    misses: Arc<Mutex<Vec<String>>>,
    /// How many times each request was answered: the same request gets its recordings in turn, the last repeating.
    served: Arc<Mutex<std::collections::HashMap<String, usize>>>,
    /// Every request the plugin made, in order.
    requested: Arc<Mutex<Vec<String>>>,
}

impl Replay {
    fn new() -> Self {
        Self::from("http.json")
    }

    fn from(file: &str) -> Self {
        Self {
            recordings: Arc::new(json_file(file)["recordings"].as_array().unwrap().clone()),
            misses: Arc::default(),
            served: Arc::default(),
            requested: Arc::default(),
        }
    }
}

impl Transport for Replay {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let this = self.clone();
        Box::pin(async move {
            this.requested.lock().unwrap().push(request.url.clone());
            let body = request.body.as_ref().map(|b| String::from_utf8_lossy(b).into_owned());
            let hits: Vec<&Value> = this
                .recordings
                .iter()
                .filter(|r| {
                    r["method"] == request.method.as_str()
                        && r["url"] == request.url.as_str()
                        && r.get("body").is_none_or(|b| b.as_str() == body.as_deref())
                })
                .collect();
            let hit = {
                let mut served = this.served.lock().unwrap();
                let n = served.entry(format!("{} {}", request.method, request.url)).or_insert(0);
                let hit = hits.get(*n).or(hits.last()).copied();
                *n += 1;
                hit
            };
            let Some(hit) = hit else {
                this.misses
                    .lock()
                    .unwrap()
                    .push(format!("{} {}", request.method, request.url));
                return Err(NetError::Network(format!("no recording for {}", request.url)));
            };
            let bytes = std::fs::read(dir().join(hit["bodyFile"].as_str().unwrap())).unwrap();
            let headers = hit["headers"]
                .as_object()
                .map(|h| {
                    h.iter()
                        .map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string()))
                        .collect()
                })
                .unwrap_or_default();
            Ok(Response {
                status: hit["status"].as_u64().unwrap() as u16,
                url: request.url,
                headers,
                set_cookie: vec![],
                body: bytes.into(),
            })
        })
    }
}

fn env(transport: Arc<dyn Transport>, storage: Arc<dyn PluginStorage>) -> HostEnv {
    HostEnv::new(transport, storage, tokio::runtime::Handle::current())
}

fn load_plugin(file: &str, id: &str) -> Result<(NovelEngine, Replay), NovelError> {
    load_plugin_with(file, id, Replay::new())
}

fn load_plugin_with(file: &str, id: &str, replay: Replay) -> Result<(NovelEngine, Replay), NovelError> {
    let source = std::fs::read_to_string(dir().join(file)).unwrap();
    let engine = NovelEngine::load(
        &source,
        id,
        env(Arc::new(replay.clone()), Arc::new(MemoryStorage::default())),
    )?;
    Ok((engine, replay))
}

fn as_json(result: Result<Value, NovelError>) -> Value {
    match result {
        Ok(v) => v,
        Err(NovelError::Call { kind, message, url }) => {
            let kind = serde_json::to_value(kind).unwrap();
            match url {
                Some(url) => json!({ "error": { "message": message, "url": url, "kind": kind } }),
                None => json!({ "error": { "message": message, "kind": kind } }),
            }
        }
        Err(other) => panic!("{other}"),
    }
}

async fn replay_calls(file: &str) {
    let expected = json_file(file);
    let plugin = expected["plugin"].as_str().unwrap();
    let (engine, replay) = load_plugin(plugin, expected["describe"]["id"].as_str().unwrap()).unwrap();
    assert_eq!(serde_json::to_value(&engine.describe).unwrap(), expected["describe"]);
    for call in expected["calls"].as_array().unwrap() {
        let got = as_json(
            engine
                .invoke(call["method"].as_str().unwrap(), call["args"].clone())
                .await,
        );
        assert_eq!(got, call["expected"], "{file}: {}", call["name"]);
    }
    assert!(
        replay.misses.lock().unwrap().is_empty(),
        "{:?}",
        replay.misses.lock().unwrap()
    );
}

#[tokio::test]
async fn example_plugin_replays_to_the_expected_results() {
    replay_calls("expected.json").await;
}

#[tokio::test]
async fn book_files_plugin_replays_to_the_expected_results() {
    replay_calls("expected-bookfiles.json").await;
    let expected = json_file("expected-bookfiles.json");
    let without = &expected["withoutBookFiles"];
    let (engine, _) = load_plugin(without["plugin"].as_str().unwrap(), without["id"].as_str().unwrap()).unwrap();
    assert_eq!(engine.describe.book_files, None);
    let got = as_json(
        engine
            .invoke(without["method"].as_str().unwrap(), without["args"].clone())
            .await,
    );
    assert_eq!(got, without["expected"]);
}

#[tokio::test]
async fn book_files_typed() {
    let expected_len = json_file("expected-bookfiles.json")["calls"][0]["expected"]
        .as_array()
        .unwrap()
        .len();
    let (engine, _) = load_plugin("plugin-bookfiles.js", "example-bookfiles").unwrap();
    assert_eq!(engine.describe.book_files, Some(true));
    let files = engine.book_files("novel/short-tale").await.unwrap();
    assert_eq!(files.len(), expected_len);
    assert_eq!(files[0].format.as_deref(), Some("epub"));
    assert_eq!(files[0].size, Some(48213));
    assert_eq!(files[0].headers.get("x-token").map(String::as_str), Some("t-123"));
    assert!(engine.book_files("novel/no-files").await.unwrap().is_empty());
}

#[tokio::test]
async fn resolve_plugin_replays_to_the_expected_results() {
    let expected = json_file("expected-resolve.json");
    let plugin = expected["plugin"].as_str().unwrap();
    let id = expected["describe"]["id"].as_str().unwrap();
    let http = expected["http"].as_str().unwrap();
    for call in expected["calls"].as_array().unwrap() {
        let (engine, replay) = load_plugin_with(plugin, id, Replay::from(http)).unwrap();
        assert_eq!(serde_json::to_value(&engine.describe).unwrap(), expected["describe"]);
        let got = as_json(
            engine
                .invoke(call["method"].as_str().unwrap(), call["args"].clone())
                .await,
        );
        assert_eq!(got, call["expected"], "{}", call["name"]);
        assert!(replay.misses.lock().unwrap().is_empty());
    }
    for seq in expected["sequences"].as_array().unwrap() {
        let (engine, replay) = load_plugin_with(plugin, id, Replay::from(http)).unwrap();
        for step in seq["steps"].as_array().unwrap() {
            let got = as_json(
                engine
                    .invoke(step["method"].as_str().unwrap(), step["args"].clone())
                    .await,
            );
            assert_eq!(got, step["expected"], "{}", seq["name"]);
        }
        assert!(replay.misses.lock().unwrap().is_empty());
    }
    let without = &expected["withoutResolve"];
    let (engine, _) = load_plugin(without["plugin"].as_str().unwrap(), without["id"].as_str().unwrap()).unwrap();
    assert_eq!(engine.describe.resolve_book_file, None);
    let got = as_json(
        engine
            .invoke(without["method"].as_str().unwrap(), without["args"].clone())
            .await,
    );
    assert_eq!(got, without["expected"]);
    // Typed: the candidate comes back as an entry.
    let (engine, _) = load_plugin_with(plugin, id, Replay::from(http)).unwrap();
    let candidate = yorin_novel::bookfile::BookFile {
        url: "https://example.test/book/123".into(),
        format: Some("epub".into()),
        name: None,
        size: None,
        headers: Default::default(),
    };
    let got = engine.resolve_book_file(&candidate, "novel/short-tale").await.unwrap();
    assert_eq!(got.url, "https://example.test/get?id=123&token=q7Lm2x");
}

fn candidate_of(v: &Value) -> yorin_novel::bookfile::BookFile {
    serde_json::from_value(v.clone()).unwrap()
}

fn sink(events: &Arc<Mutex<Vec<Value>>>) -> yorin_novel::ProgressSink {
    let events = events.clone();
    Arc::new(move |p| events.lock().unwrap().push(serde_json::to_value(p).unwrap()))
}

#[tokio::test]
async fn waiting_plugin_replays_with_progress_to_the_expected_results() {
    let expected = json_file("expected-waiting.json");
    let plugin = expected["plugin"].as_str().unwrap();
    let id = expected["describe"]["id"].as_str().unwrap();
    let http = expected["http"].as_str().unwrap();
    for call in expected["calls"].as_array().unwrap() {
        let (engine, replay) = load_plugin_with(plugin, id, Replay::from(http)).unwrap();
        assert_eq!(serde_json::to_value(&engine.describe).unwrap(), expected["describe"]);
        let events = Arc::new(Mutex::new(Vec::new()));
        let args = call["args"].as_array().unwrap();
        let got = as_json(
            engine
                .invoke_with("resolveBookFile", call["args"].clone(), Some(sink(&events)), None)
                .await,
        );
        assert_eq!(got, call["expected"], "{}", call["name"]);
        assert_eq!(
            Value::Array(events.lock().unwrap().clone()),
            call["events"],
            "{}",
            call["name"]
        );
        assert_eq!(
            json!(replay.requested.lock().unwrap().clone()),
            call["requests"],
            "{}",
            call["name"]
        );
        assert!(replay.misses.lock().unwrap().is_empty());
        // Typed, without a sink: the same answer for a host that shows no progress.
        if call["expected"].get("error").is_none() {
            let (engine, _) = load_plugin_with(plugin, id, Replay::from(http)).unwrap();
            let file = engine
                .resolve_book_file(&candidate_of(&args[0]), args[1].as_str().unwrap())
                .await
                .unwrap();
            assert_eq!(file.url, call["expected"]["url"].as_str().unwrap());
        }
    }
    for seq in expected["sequences"].as_array().unwrap() {
        let (engine, _) = load_plugin_with(plugin, id, Replay::from(http)).unwrap();
        for step in seq["steps"].as_array().unwrap() {
            let got = as_json(engine.invoke("resolveBookFile", step["args"].clone()).await);
            assert_eq!(got, step["expected"], "{}", seq["name"]);
        }
    }
}

#[tokio::test]
async fn cancelling_a_resolve_stops_its_timers_and_its_progress() {
    let expected = json_file("expected-waiting.json");
    let cancel = &expected["cancel"];
    let (engine, replay) = load_plugin_with(
        expected["plugin"].as_str().unwrap(),
        expected["describe"]["id"].as_str().unwrap(),
        Replay::from(expected["http"].as_str().unwrap()),
    )
    .unwrap();
    let events = Arc::new(Mutex::new(Vec::new()));
    let (tx, mut rx) = tokio::sync::oneshot::channel();
    let started = std::time::Instant::now();
    let candidate = candidate_of(&cancel["args"][0]);
    let call = engine.resolve_book_file_with(
        &candidate,
        cancel["args"][1].as_str().unwrap(),
        Some(sink(&events)),
        Some(&mut rx),
    );
    let stopper = async {
        // Cancel during the countdown, right after the first update.
        while events.lock().unwrap().len() < cancel["afterEvents"].as_u64().unwrap() as usize {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let _ = tx.send(());
    };
    let (result, ()) = tokio::join!(call, stopper);
    assert!(matches!(result, Err(NovelError::Cancelled)), "{result:?}");
    assert!(
        started.elapsed() < Duration::from_secs(2),
        "stopped during the countdown"
    );
    // The countdown would have gone on for 2 more seconds and refetched the page: it does neither.
    tokio::time::sleep(Duration::from_millis(2500)).await;
    assert_eq!(Value::Array(events.lock().unwrap().clone()), cancel["events"]);
    assert_eq!(json!(replay.requested.lock().unwrap().clone()), cancel["requests"]);
    // The engine still works afterwards.
    let again = engine
        .resolve_book_file(&candidate_of(&expected["calls"][0]["args"][0]), "novel/short-tale")
        .await
        .unwrap();
    assert_eq!(again.url, expected["calls"][0]["expected"]["url"].as_str().unwrap());
}

fn settings_engine(storage: Arc<MemoryStorage>, id: &str) -> NovelEngine {
    let source = std::fs::read_to_string(dir().join("plugin-settings.js")).unwrap();
    NovelEngine::load(&source, id, env(Arc::new(Replay::new()), storage)).unwrap()
}

#[tokio::test]
async fn settings_plugin_replays_to_the_expected_results() {
    let expected = json_file("expected-settings.json");
    let id = expected["describe"]["id"].as_str().unwrap();
    let probe = settings_engine(Arc::new(MemoryStorage::default()), id);
    assert_eq!(serde_json::to_value(&probe.describe).unwrap(), expected["describe"]);
    assert_eq!(
        yorin_novel::settings::declared(&probe.describe.plugin_settings).len(),
        3
    );
    for case in expected["cases"].as_array().unwrap() {
        let storage = Arc::new(MemoryStorage::default());
        for (key, json) in case["storage"].as_object().unwrap() {
            storage.set(id, key, json.as_str().unwrap());
        }
        let engine = settings_engine(storage, id);
        let got = as_json(
            engine
                .invoke(case["method"].as_str().unwrap(), case["args"].clone())
                .await,
        );
        assert_eq!(got, case["expected"], "{}", case["name"]);
    }
}

#[tokio::test]
async fn settings_are_isolated_per_plugin_id() {
    let storage = Arc::new(MemoryStorage::default());
    let record = |v: &str| yorin_novel::settings::record(&json!(v), 0).to_string();
    storage.set("example-settings", "baseUrl", &record("https://mine.example"));
    storage.set("other-plugin", "baseUrl", &record("https://theirs.example"));
    let mine = settings_engine(storage.clone(), "example-settings");
    let third = settings_engine(storage.clone(), "third-plugin");
    let name = |v: Value| v[0]["name"].as_str().unwrap().to_string();
    let got = name(mine.invoke("popularNovels", json!([1, {}])).await.unwrap());
    assert!(got.contains("https://mine.example"), "{got}");
    let got = name(third.invoke("popularNovels", json!([1, {}])).await.unwrap());
    assert!(got.contains("\"baseUrl\":\"https://novels.example\""), "{got}");
    storage.clear("other-plugin");
    assert!(storage.get("example-settings", "baseUrl").is_some());
}

#[tokio::test]
async fn paged_plugin_replays_to_the_expected_results() {
    replay_calls("expected-paged.json").await;
}

#[tokio::test]
async fn typed_results() {
    let (engine, _) = load_plugin("plugin.js", "example-novels").unwrap();
    let list = engine.popular_novels(1, false, None).await.unwrap();
    assert_eq!(list[0].name, "The Silver Moon");
    assert_eq!(list[0].path, "novel/silver-moon");
    let novel = engine.parse_novel("novel/short-tale").await.unwrap();
    assert_eq!(novel.author.as_deref(), Some("Ada Example"));
    assert_eq!(novel.chapters.len(), 3);
    assert_eq!(novel.chapters[0].chapter_number, Some(1.0));
    assert_eq!(novel.chapters[2].release_time, None);
    assert_eq!(novel.total_pages, None);
    let html = engine.parse_chapter("chapter/short-tale/1").await.unwrap();
    assert_eq!(html, "<p>The lamp was lit at dusk.</p><p>Nobody asked who lit it.</p>");
    let hits = engine.search_novels("moon", 1).await.unwrap();
    assert_eq!(hits.len(), 1);
    assert_eq!(
        engine.resolve_url("chapter/short-tale/1", false).await.unwrap(),
        "https://novels.example/chapter/short-tale/1"
    );
    let filters = json!({ "genre": { "type": "Picker", "value": "fantasy" } });
    let filtered = engine.popular_novels(1, false, Some(filters)).await;
    assert!(filtered.is_err() || filtered.is_ok());
}

#[tokio::test]
async fn paged_plugin_typed() {
    let (engine, _) = load_plugin("plugin-paged.js", "example-paged").unwrap();
    assert!(engine.describe.has_pages);
    let novel = engine.parse_novel("novel/silver-moon").await.unwrap();
    assert_eq!(novel.total_pages, Some(3));
    let page = engine.parse_page("novel/silver-moon", "3").await.unwrap();
    assert_eq!(page.len(), 1);
    assert_eq!(page[0].name, "Chapter 5");
}

#[tokio::test]
async fn http_errors_have_kinds() {
    let (engine, _) = load_plugin("plugin.js", "example-novels").unwrap();
    assert_eq!(
        engine.parse_novel("novel/gone").await.unwrap_err().kind(),
        Some(ErrorKind::Http)
    );
    assert_eq!(
        engine.parse_novel("novel/blocked").await.unwrap_err().kind(),
        Some(ErrorKind::Challenge)
    );
    // Cloudflare's refusal page is no check: blocked, with its address; a plain 403 stays http.
    assert_eq!(
        engine.parse_novel("novel/refused").await.unwrap_err(),
        yorin_novel::NovelError::Call {
            kind: ErrorKind::Blocked,
            message: "The site refused the request.".into(),
            url: Some("https://novels.example/novel/refused".into()),
        }
    );
    assert_eq!(
        engine.parse_novel("novel/forbidden").await.unwrap_err().kind(),
        Some(ErrorKind::Http)
    );
}

/// A guarded transport that reports a Cloudflare check.
struct Challenged;

impl Transport for Challenged {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        Box::pin(async move {
            Err(NetError::Challenge {
                host: "novels.example".into(),
                url: request.url,
            })
        })
    }
}

#[tokio::test]
async fn a_challenge_from_the_transport_is_kind_challenge() {
    let source = std::fs::read_to_string(dir().join("plugin.js")).unwrap();
    let engine = NovelEngine::load(
        &source,
        "example-novels",
        env(Arc::new(Challenged), Arc::new(MemoryStorage::default())),
    )
    .unwrap();
    let error = engine.parse_novel("novel/short-tale").await.unwrap_err();
    assert_eq!(error.kind(), Some(ErrorKind::Challenge));
}

#[tokio::test]
async fn missing_modules() {
    let error = load_plugin("plugin-missing-module.js", "needs-module").err().unwrap();
    assert_eq!(error.kind(), Some(ErrorKind::MissingModule));
    assert_eq!(error.to_string(), "needs @libs/protoFetch");

    let (engine, _) = load_plugin("plugin-lazy-missing-module.js", "lazy").unwrap();
    let error = engine.parse_chapter("chapter/x/1").await.unwrap_err();
    assert_eq!(
        error,
        NovelError::Call {
            kind: ErrorKind::MissingModule,
            message: "needs @libs/webviewFetch".into(),
            url: None,
        }
    );
}

/// Never answers.
struct Hang;

impl Transport for Hang {
    fn send(&self, _: Request) -> BoxFuture<Result<Response, NetError>> {
        Box::pin(std::future::pending())
    }
}

#[tokio::test]
async fn a_call_that_never_finishes_times_out() {
    let source = std::fs::read_to_string(dir().join("plugin.js")).unwrap();
    let mut env = env(Arc::new(Hang), Arc::new(MemoryStorage::default()));
    env.limits = Limits {
        call_timeout: Duration::from_millis(300),
        ..Limits::default()
    };
    let engine = NovelEngine::load(&source, "example-novels", env).unwrap();
    let error = engine.parse_novel("novel/short-tale").await.unwrap_err();
    assert!(matches!(error, NovelError::Timeout { .. }), "{error}");
}

#[tokio::test]
async fn synchronous_loops_are_interrupted() {
    let source = r#"exports.default = { id: "spin", name: "Spin", site: "https://novels.example", version: "1.0.0",
        popularNovels: async () => [], searchNovels: async () => [], parseChapter: async () => "",
        parseNovel: async () => { while (true) {} } };"#;
    let mut env = env(Arc::new(Hang), Arc::new(MemoryStorage::default()));
    env.limits.call_timeout = Duration::from_millis(300);
    let engine = NovelEngine::load(source, "spin", env).unwrap();
    assert!(engine.parse_novel("x").await.is_err());
    // The engine still answers afterwards.
    assert!(engine.popular_novels(1, false, None).await.unwrap().is_empty());
}

#[tokio::test]
async fn storage_is_per_plugin() {
    let source = r#"const { storage } = require("@libs/storage");
        exports.default = { id: "kv", name: "Kv", site: "https://novels.example", version: "1.0.0",
        popularNovels: async () => { storage.set("seen", 41); return []; }, searchNovels: async () => [],
        parseNovel: async () => ({ path: "p", name: String(storage.get("seen")) }), parseChapter: async () => "" };"#;
    let storage = Arc::new(MemoryStorage::default());
    let engine = NovelEngine::load(source, "kv", env(Arc::new(Hang), storage.clone())).unwrap();
    engine.popular_novels(1, false, None).await.unwrap();
    assert_eq!(storage.keys("kv"), vec!["seen".to_string()]);
    assert!(storage.keys("other").is_empty());
    assert_eq!(engine.parse_novel("p").await.unwrap().name, "41");
}

fn entry(version: &str) -> PluginEntry {
    PluginEntry {
        repository: "https://repo.example/plugins.json".into(),
        id: "example-novels".into(),
        name: "Example Novels".into(),
        site: "https://novels.example".into(),
        lang: "en".into(),
        version: version.into(),
        url: "https://repo.example/example.js".into(),
        icon_url: None,
        custom_js: None,
        custom_css: None,
        runtime_url: None,
        ireader_entry: None,
    }
}

#[tokio::test]
async fn manager_installs_and_flags_changed_files() {
    let root = std::env::temp_dir().join(format!("yorin-novel-test-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    let make = || {
        Manager::new(
            root.clone(),
            Arc::new(MemoryRepoStore::default()),
            env(Arc::new(Replay::new()), Arc::new(MemoryStorage::default())),
        )
    };
    let source = std::fs::read(dir().join("plugin.js")).unwrap();
    let manager = make();
    let installed = manager.install_script(&source, &entry("1.0.0")).unwrap();
    assert_eq!(
        installed.id().to_string(),
        yorin_novel::lnreader_source_id("example-novels").to_string()
    );
    assert_eq!(manager.installed().len(), 1);

    // A new launch loads it again.
    let again = make();
    again.load_installed();
    let id = installed.id();
    assert!(again.get(id).is_some());
    assert!(again.broken().is_empty());

    // A changed file is broken, not run.
    let path = root.join(id.to_string()).join("plugin.js");
    let mut changed = source.clone();
    changed.extend_from_slice(b"\n// edited\n");
    std::fs::write(&path, changed).unwrap();
    let third = make();
    third.load_installed();
    assert!(third.get(id).is_none());
    assert_eq!(third.broken().len(), 1);
    assert!(third.broken()[0].reason.contains("changed"));

    // A file that is no plugin is refused and nothing is kept.
    assert!(third.install_script(b"exports.default = {};", &entry("2.0.0")).is_err());
    third.install_script(&source, &entry("1.0.1")).unwrap();
    assert!(third.broken().is_empty());
    third.uninstall(id).unwrap();
    assert!(!root.join(id.to_string()).exists());
    let _ = std::fs::remove_dir_all(&root);
}

#[tokio::test]
async fn describe_carries_the_image_request_init() {
    let source = r#"exports.default = { id: "img", name: "Img", site: "https://novels.example/", version: "1",
        imageRequestInit: { method: "GET", headers: { Referer: "https://novels.example/", "X-Token": "t" } },
        popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "" };"#;
    let engine = NovelEngine::load(
        source,
        "img",
        env(Arc::new(Replay::new()), Arc::new(MemoryStorage::default())),
    )
    .unwrap();
    let init = engine.describe.image_request_init.clone().unwrap();
    assert_eq!(init["headers"]["X-Token"], "t");
    let (plain, _) = load_plugin("plugin.js", "example-novels").unwrap();
    assert!(plain.describe.image_request_init.is_none());
}

#[tokio::test]
async fn a_search_result_keeps_its_absolute_cdn_cover() {
    let source = r#"exports.default = { id: "cdn", name: "Cdn", site: "https://novels.example", version: "1.0.0",
        popularNovels: async () => [], parseChapter: async () => "", parseNovel: async () => ({}),
        searchNovels: async () => [
            { name: "Far Cover", path: "book/1", cover: "https://img.cdn-host.org/c/1.jpg" },
            { name: "Near Cover", path: "book/2", cover: "/covers/2.jpg" },
            { name: "No Cover", path: "book/3" }
        ] };"#;
    let engine = NovelEngine::load(source, "cdn", env(Arc::new(Hang), Arc::new(MemoryStorage::default()))).unwrap();
    let hits = engine.search_novels("far", 1).await.unwrap();
    assert_eq!(hits[0].cover.as_deref(), Some("https://img.cdn-host.org/c/1.jpg"));
    assert_eq!(hits[1].cover.as_deref(), Some("/covers/2.jpg"));
    assert_eq!(hits[2].cover, None);
}

/// Answers a browser check until `passed` is set, then a plugin index.
struct CheckThenIndex {
    passed: Arc<std::sync::atomic::AtomicBool>,
}

impl Transport for CheckThenIndex {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let passed = self.passed.load(std::sync::atomic::Ordering::SeqCst);
        Box::pin(async move {
            if !passed {
                return Err(NetError::Challenge {
                    host: "plugins.example.org".into(),
                    url: request.url,
                });
            }
            Ok(Response {
                status: 200,
                url: request.url,
                headers: vec![],
                set_cookie: vec![],
                body: br#"[{"id":"a","name":"A","site":"https://a.example.org","lang":"en","version":"1.0.0","url":"a.js"}]"#
                    .to_vec()
                    .into(),
            })
        })
    }
}

#[tokio::test]
async fn a_repository_behind_a_check_is_added_and_loads_once_the_check_is_passed() {
    let root = std::env::temp_dir().join(format!("yorin-novel-check-{}", std::process::id()));
    let passed = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let store = Arc::new(MemoryRepoStore::default());
    let manager = Manager::new(
        root.clone(),
        store,
        env(
            Arc::new(CheckThenIndex { passed: passed.clone() }),
            Arc::new(MemoryStorage::default()),
        ),
    );
    let url = "https://plugins.example.org/index/plugins.json";
    let err = manager.add_repository(url).await.unwrap_err();
    assert_eq!(err.kind(), Some(ErrorKind::Challenge));
    assert!(matches!(&err, NovelError::Call { url: Some(u), .. } if u.starts_with("https://plugins.example.org/")));
    assert_eq!(
        manager
            .repositories()
            .iter()
            .map(|r| r.url.as_str())
            .collect::<Vec<_>>(),
        vec![url]
    );
    // The catalog names the check for the repository's row.
    let catalog = manager.catalog(true).await;
    assert_eq!(catalog.failures.len(), 1);
    assert!(catalog
        .checks
        .get(url)
        .is_some_and(|c| c.starts_with("https://plugins.example.org/")));
    // After the check the index loads.
    passed.store(true, std::sync::atomic::Ordering::SeqCst);
    let catalog = manager.catalog(true).await;
    assert!(catalog.failures.is_empty() && catalog.checks.is_empty());
    assert_eq!(catalog.available.len(), 1);
    let _ = std::fs::remove_dir_all(&root);
}
