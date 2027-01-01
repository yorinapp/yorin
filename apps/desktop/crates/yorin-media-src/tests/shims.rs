//! `contracts/fixtures/sources/{sora,hayase}/cases.json` through QuickJS with the embedded prelude and shims: the same
//! cases `contracts/source-shims/test/run.mjs` and the iOS `SourceShimFixtureTests` run (routes, `before`, `equals`,
//! `error.contains`, `requests`). Synthetic hosts only; HTTP is answered from the case file's routes.

use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

use serde_json::{json, Map, Value};
use yorin_media_core::anime_match::AnimeIdentity;
use yorin_media_src::{
    hayase::{parse_manifest, HayaseEntry, HayaseHost},
    seanime::{self, SeanimeStream},
    shims::Shim,
    sora::SoraModule,
    BoxFuture, CallOptions, HostEnv, LoadOptions, MediaSource, Transport,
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

struct Routes {
    spec: Value,
    dir: PathBuf,
    log: Arc<Mutex<Vec<String>>>,
}

impl Transport for Routes {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let url = request.url.split('#').next().unwrap_or_default().to_string();
        self.log.lock().unwrap().push(format!("{} {url}", request.method));
        let route = self.spec["routes"].as_array().and_then(|routes| {
            routes.iter().find(|r| {
                let target = r["url"].as_str().unwrap_or_default();
                let hit = if r["match"].as_str() == Some("prefix") {
                    url.starts_with(target)
                } else {
                    url == target
                };
                hit && r["method"].as_str().is_none_or(|m| m == request.method)
            })
        });
        let response = match route {
            Some(r) => {
                let body = match r["file"].as_str() {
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
                    body: body.into(),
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

fn env(spec: &Value, dir: &Path) -> (HostEnv, Arc<Mutex<Vec<String>>>) {
    let log = Arc::new(Mutex::new(Vec::new()));
    let transport = Routes {
        spec: spec.clone(),
        dir: dir.to_path_buf(),
        log: log.clone(),
    };
    (
        HostEnv::new(Arc::new(transport), tokio::runtime::Handle::current()),
        log,
    )
}

fn settings(case: &Value) -> Map<String, Value> {
    case["settings"].as_object().cloned().unwrap_or_default()
}

/// `expect`: `equals` (exact JSON), `error.contains`, `requests`. Returns the failures.
fn check(name: &str, expect: &Value, got: Result<Value, String>, requests: &[String], failures: &mut Vec<String>) {
    if let Some(needle) = expect["error"]["contains"].as_str() {
        match got {
            Ok(v) => failures.push(format!("{name}: expected an error with {needle:?}, got {v}")),
            // The host maps "<Source> <method> failed: <message>" to the message (`MediaError::from_invoke`).
            Err(e) if !e.contains(needle) && !e.contains(needle.rsplit(" failed: ").next().unwrap_or(needle)) => {
                failures.push(format!("{name}: expected an error with {needle:?}, got {e:?}"))
            }
            Err(_) => {}
        }
        return;
    }
    match got {
        Err(e) => failures.push(format!("{name}: {e}")),
        Ok(v) => {
            if expect.get("equals").is_some_and(|want| *want != v) {
                failures.push(format!(
                    "{name}: result differs\n  expected {}\n  actual   {v}",
                    expect["equals"]
                ));
            }
        }
    }
    if let Some(want) = expect["requests"].as_array() {
        let want: Vec<&str> = want.iter().filter_map(Value::as_str).collect();
        if want != requests.iter().map(String::as_str).collect::<Vec<_>>() {
            failures.push(format!(
                "{name}: requests differ\n  expected {want:?}\n  actual   {requests:?}"
            ));
        }
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn sora_cases() {
    let dir = fixtures().join("sora");
    let spec = read_json(&dir.join("cases.json"));
    let cases = spec["cases"].as_array().unwrap();
    assert_eq!(cases.len(), 13);
    let mut failures = Vec::new();
    for case in cases {
        let name = format!("sora: {}", case["name"].as_str().unwrap());
        let module = &spec["modules"][case["module"].as_str().unwrap()];
        let (env, log) = env(&spec, &dir);
        let manifest = read(&dir.join(module["manifest"].as_str().unwrap()));
        let parsed = SoraModule::parse(manifest.as_bytes(), "https://sora.example.test/module.json").unwrap();
        let script = read(&dir.join(module["script"].as_str().unwrap()));
        let bundled = String::from_utf8(parsed.bundle(script.as_bytes()).unwrap()).unwrap();
        let source = MediaSource::load_with(
            &bundled,
            "sora",
            module["sourceId"].as_str().unwrap(),
            settings(case),
            env,
            LoadOptions {
                shim: Some(Shim::Sora.source().unwrap().to_string()),
                ..LoadOptions::default()
            },
        )
        .unwrap();
        if case["call"] == "describe" {
            let want = &case["expect"]["equals"];
            let info = &source.description.info;
            for key in ["name", "lang", "baseUrl", "type", "version", "shim"] {
                if info[key] != want["info"][key] {
                    failures.push(format!("{name}: info.{key} {} != {}", info[key], want["info"][key]));
                }
            }
            if source.description.methods
                != want["methods"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|m| m.as_str().unwrap().to_string())
                    .collect::<Vec<_>>()
            {
                failures.push(format!("{name}: methods {:?}", source.description.methods));
            }
            continue;
        }
        for before in case["before"].as_array().unwrap_or(&vec![]) {
            let _ = source
                .invoke(before["call"].as_str().unwrap(), before["args"].clone())
                .await;
        }
        let got = source
            .invoke(case["call"].as_str().unwrap(), case["args"].clone())
            .await
            .map_err(|e| e.to_string());
        let requests = log.lock().unwrap().clone();
        check(&name, &case["expect"], got, &requests, &mut failures);
    }
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}

#[tokio::test(flavor = "multi_thread")]
async fn hayase_cases() {
    let dir = fixtures().join("hayase");
    let spec = read_json(&dir.join("cases.json"));
    let cases = spec["cases"].as_array().unwrap();
    assert_eq!(cases.len(), 18);
    let mut failures = Vec::new();
    for case in cases {
        let name = format!("hayase: {}", case["name"].as_str().unwrap());
        let (env, log) = env(&spec, &dir);
        let call = case["call"].as_str().unwrap();
        if call == "parseManifest" {
            let text = read(&dir.join(case["manifest"].as_str().unwrap()));
            let manifest = parse_manifest(&text, case["manifestUrl"].as_str().unwrap(), env)
                .await
                .unwrap();
            let want = &case["expect"]["equals"];
            let got = json!({
                "manifestVersion": manifest.version,
                "name": manifest.name,
                "extensions": manifest.entries.iter().map(|e| e.json.clone()).collect::<Vec<_>>(),
            });
            check(&name, &json!({ "equals": want }), Ok(got), &[], &mut failures);
            continue;
        }
        let manifest_text = read(&dir.join(spec["manifest"]["file"].as_str().unwrap()));
        let manifest = parse_manifest(&manifest_text, spec["manifest"]["url"].as_str().unwrap(), env.clone())
            .await
            .unwrap();
        let id = case["extension"].as_str().unwrap();
        let entry = manifest.entries.into_iter().find(|e| e.id == id).unwrap();
        let code = spec["code"][id]
            .as_str()
            .map(|f| read(&dir.join(f)))
            .unwrap_or_default();
        let source_id = case["sourceId"].as_str().unwrap_or("hayase.example");
        let host = HayaseHost::load(entry, &code, source_id, settings(case), env)
            .await
            .unwrap();
        let got = if call == "describe" {
            host.describe().await.map_err(|e| e.to_string())
        } else {
            host.invoke(call, case["args"].clone()).await.map_err(|e| e.to_string())
        };
        let requests = log.lock().unwrap().clone();
        check(&name, &case["expect"], got, &requests, &mut failures);
    }
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}

/// A provider that looks titles up by AniList id finds the one the app is matching: the options the desktop matcher
/// passes (`AnimeIdentity::media_object`) reach `opts.media`; without them it finds nothing.
#[tokio::test(flavor = "multi_thread")]
async fn a_seanime_search_carries_the_anilist_entry() {
    let dir = fixtures().join("seanime");
    let spec = read_json(&dir.join("cases.json"));
    let (env, _) = env(&spec, &dir);
    let stream = SeanimeStream::parse(
        &read(&dir.join("stream.json")),
        "https://example.test/seanime/stream.json",
        env.clone(),
    )
    .await
    .unwrap();
    let script = stream.bundle(&read(&dir.join("by-id.js")));
    let media = MediaSource::load_with(
        &script,
        "seanime",
        "seanime.example-stream",
        Map::new(),
        env,
        LoadOptions {
            shim: Some(yorin_media_src::shims::seanime_stream_shim_for(&script).unwrap()),
            ..LoadOptions::default()
        },
    )
    .unwrap();
    let bare = media.search("example show", 1, &CallOptions::default()).await.unwrap();
    assert_eq!(bare, json!([]));
    let identity = AnimeIdentity {
        anilist_id: 4242,
        mal_id: Some(77),
        romaji: Some("Example Show".into()),
        year: Some(2023),
        ..Default::default()
    };
    let options = CallOptions {
        media: Some(identity.media_object()),
        ..Default::default()
    };
    let found = media.search("example show", 1, &options).await.unwrap();
    assert_eq!(found[0]["title"], "Example Show");
    // Its ids are the provider's keys, never paths of the site: no page to open unless an id is a link.
    assert_eq!(stream.entry.page_url("ani:4242|mal:77|eps:12|aud:sub"), None);
    assert_eq!(
        stream
            .entry
            .page_url("https://stream.seanime.example.test/a/ex-show")
            .as_deref(),
        Some("https://stream.seanime.example.test/a/ex-show")
    );
}

/// Seanime: the media-context cases (an online-streaming provider on the media prelude, an anime torrent provider on
/// the Hayase-shaped runtime) and the manifest cases; the manga cases run in `yorin-js`.
#[tokio::test(flavor = "multi_thread")]
async fn seanime_cases() {
    let dir = fixtures().join("seanime");
    let spec = read_json(&dir.join("cases.json"));
    let cases: Vec<&Value> = spec["cases"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|c| matches!(c["context"].as_str(), Some("media" | "manifest")))
        .collect();
    assert_eq!(cases.len(), 22);
    let mut failures = Vec::new();
    for case in cases {
        let name = format!("seanime: {}", case["name"].as_str().unwrap());
        let (env, log) = env(&spec, &dir);
        if case["context"] == "manifest" {
            let text = read(&dir.join(case["manifest"].as_str().unwrap()));
            let parsed = seanime::parse_manifest(&text, case["manifestUrl"].as_str().unwrap(), env)
                .await
                .unwrap();
            check(
                &name,
                &json!({ "equals": case["expect"]["equals"] }),
                Ok(parsed.raw),
                &[],
                &mut failures,
            );
            continue;
        }
        let source = &spec["sources"][case["source"].as_str().unwrap()];
        let manifest_text = read(&dir.join(source["manifest"].as_str().unwrap()));
        let manifest_url = source["manifestUrl"].as_str().unwrap();
        let code = source["code"].as_str().map(|f| read(&dir.join(f))).unwrap_or_default();
        let source_id = source["sourceId"].as_str().unwrap_or("seanime.example");
        let call = case["call"].as_str().unwrap();
        let got: Result<Value, String> = if case["runtime"] == "torrent" {
            let parsed = seanime::parse_manifest(&manifest_text, manifest_url, env.clone())
                .await
                .unwrap();
            let load_entry = json!({ "manifest": parsed.manifest, "manifestUrl": manifest_url });
            let entry = HayaseEntry::seanime(&parsed);
            let host = HayaseHost::load_with(entry, &code, source_id, settings(case), env, Some(load_entry))
                .await
                .unwrap();
            for before in case["before"].as_array().unwrap_or(&vec![]) {
                // A `settings` step replaces the stored values, as the app does when the user changes one.
                if let Some(values) = before["settings"].as_object() {
                    host.set_settings(values.clone());
                    continue;
                }
                let _ = host
                    .invoke(before["call"].as_str().unwrap(), before["args"].clone())
                    .await;
            }
            if call == "describe" {
                host.describe().await.map_err(|e| e.to_string())
            } else {
                host.invoke(call, case["args"].clone()).await.map_err(|e| e.to_string())
            }
        } else {
            let stream = SeanimeStream::parse(&manifest_text, manifest_url, env.clone())
                .await
                .unwrap();
            let script = stream.bundle(&code);
            let media = MediaSource::load_with(
                &script,
                "seanime",
                source_id,
                settings(case),
                env,
                LoadOptions {
                    shim: Some(yorin_media_src::shims::seanime_stream_shim_for(&script).unwrap()),
                    ..LoadOptions::default()
                },
            )
            .unwrap();
            if call == "describe" {
                let want = &case["expect"]["equals"];
                let info = &media.description.info;
                for key in ["name", "lang", "baseUrl"] {
                    if info[key] != want["info"][key] {
                        failures.push(format!("{name}: info.{key} {} != {}", info[key], want["info"][key]));
                    }
                }
                if media.description.methods
                    != want["methods"]
                        .as_array()
                        .unwrap()
                        .iter()
                        .map(|m| m.as_str().unwrap().to_string())
                        .collect::<Vec<_>>()
                {
                    failures.push(format!("{name}: methods {:?}", media.description.methods));
                }
                continue;
            }
            for before in case["before"].as_array().unwrap_or(&vec![]) {
                // A `settings` step replaces the stored values, as the app does when the user changes one.
                if let Some(values) = before["settings"].as_object() {
                    media.set_settings(values.clone());
                    continue;
                }
                let _ = media
                    .invoke(before["call"].as_str().unwrap(), before["args"].clone())
                    .await;
            }
            media
                .invoke(call, case["args"].clone())
                .await
                .map_err(|e| e.to_string())
        };
        let requests = log.lock().unwrap().clone();
        check(&name, &case["expect"], got, &requests, &mut failures);
    }
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}
