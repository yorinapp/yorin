//! `contracts/fixtures/sources/ireader/cases.json` on the real novel engine with the bundled IReader shim: the same
//! cases `contracts/source-shims/test/run.mjs` and the iOS `IReaderShimTests` run. Synthetic hosts only.

use std::{
    path::PathBuf,
    sync::{Arc, Mutex},
};

use serde_json::{json, Value};
use yorin_net::{NetError, Request, Response};
use yorin_novel::{
    ireader::{parse_index, IReaderBundle},
    BoxFuture, HostEnv, MemoryStorage, NovelEngine, Transport,
};

fn root() -> PathBuf {
    PathBuf::from(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/sources/ireader"
    ))
}

fn text(path: &str) -> String {
    std::fs::read_to_string(root().join(path)).unwrap_or_else(|e| panic!("{path}: {e}"))
}

struct Routes {
    spec: Value,
    log: Arc<Mutex<Vec<String>>>,
}

impl Transport for Routes {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let mut line = format!("{} {}", request.method, request.url);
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
        self.log.lock().unwrap().push(line);
        let route = self.spec["routes"].as_array().and_then(|routes| {
            routes.iter().find(|r| {
                let target = r["url"].as_str().unwrap_or_default();
                let hit = if r["match"].as_str() == Some("prefix") {
                    request.url.starts_with(target)
                } else {
                    request.url == target
                };
                hit && r["method"].as_str().is_none_or(|m| m == request.method)
            })
        });
        let response = match route {
            Some(r) => Response {
                status: r["status"].as_u64().unwrap_or(200) as u16,
                url: request.url.clone(),
                headers: r["headers"]
                    .as_object()
                    .map(|h| {
                        h.iter()
                            .map(|(k, v)| (k.to_lowercase(), v.as_str().unwrap_or_default().to_string()))
                            .collect()
                    })
                    .unwrap_or_default(),
                set_cookie: vec![],
                body: match r["file"].as_str() {
                    Some(file) => std::fs::read(root().join(file)).unwrap(),
                    None => r["body"]
                        .as_str()
                        .map(|s| s.as_bytes().to_vec())
                        .unwrap_or_else(|| r["body"].to_string().into_bytes()),
                }
                .into(),
            },
            None => Response {
                status: 404,
                url: request.url.clone(),
                headers: vec![],
                set_cookie: vec![],
                body: b"not found".to_vec().into(),
            },
        };
        Box::pin(async move { Ok(response) })
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn ireader_cases() {
    let spec: Value = serde_json::from_str(&text("cases.json")).unwrap();
    let cases = spec["cases"].as_array().unwrap();
    assert_eq!(cases.len(), 8);
    let mut failures = Vec::new();
    for case in cases {
        let name = case["name"].as_str().unwrap_or_default().to_string();
        let expect = &case["expect"];
        let call = case["call"].as_str().unwrap_or_default();
        if call == "parseIndex" {
            // The shim's own answer, through the same context the app uses.
            let url = case["indexUrl"].as_str().unwrap();
            let (index, skipped) = parse_index(text(case["index"].as_str().unwrap()).as_bytes(), url).unwrap();
            let wanted = expect["equals"].as_array().unwrap();
            let runnable = wanted.iter().filter(|e| e["supported"] == json!(true)).count();
            if index.entries.len() != runnable || skipped != wanted.len() - runnable {
                failures.push(format!("{name}: {} runnable, {skipped} skipped", index.entries.len()));
            }
            for (entry, want) in index
                .entries
                .iter()
                .zip(wanted.iter().filter(|e| e["supported"] == json!(true)))
            {
                let got: Value = serde_json::from_str(entry.ireader_entry.as_deref().unwrap()).unwrap();
                if &got != want {
                    failures.push(format!("{name}: entry differs\n  expected {want}\n  actual   {got}"));
                }
            }
            continue;
        }
        let source = &spec["sources"][case["source"].as_str().unwrap_or_default()];
        let (index, _) = parse_index(
            text(source["index"].as_str().unwrap()).as_bytes(),
            source["indexUrl"].as_str().unwrap(),
        )
        .unwrap();
        let entry = index
            .entries
            .iter()
            .find(|e| e.id == format!("ireader.{}", source["id"].as_str().unwrap()))
            .unwrap();
        let bundle = IReaderBundle {
            entry_json: entry.ireader_entry.clone().unwrap(),
            runtime: source["runtime"].as_str().map(text).unwrap_or_default(),
            code: text(source["code"].as_str().unwrap()),
        };
        let log = Arc::new(Mutex::new(Vec::new()));
        let env = HostEnv::new(
            Arc::new(Routes {
                spec: spec.clone(),
                log: log.clone(),
            }),
            Arc::new(MemoryStorage::default()),
            tokio::runtime::Handle::current(),
        );
        let script = bundle.script();
        let id = entry.id.clone();
        let engine = tokio::task::spawn_blocking(move || NovelEngine::load(&script, &id, env))
            .await
            .unwrap();
        let outcome: Result<Value, String> = match engine {
            Err(e) => Err(e.to_string()),
            Ok(engine) => match call {
                "load" => Ok(json!({ "ok": true })),
                "describe" => Ok(json!({
                    "id": engine.describe.id, "name": engine.describe.name,
                    "version": engine.describe.version, "site": engine.describe.site,
                })),
                _ => engine
                    .invoke(call, case["args"].clone())
                    .await
                    .map_err(|e| e.to_string()),
            },
        };
        match (expect["error"]["contains"].as_str(), outcome) {
            (Some(needle), Ok(v)) if !v.to_string().contains(needle) => {
                failures.push(format!("{name}: expected an error with {needle:?}, got {v}"))
            }
            (Some(needle), Err(e)) if !e.contains(needle) => failures.push(format!("{name}: {e:?} lacks {needle:?}")),
            (Some(_), _) => {}
            (None, Err(e)) => failures.push(format!("{name}: {e}")),
            (None, Ok(v)) => {
                let wanted = &expect["equals"];
                let same = if call == "describe" {
                    ["id", "name", "version", "site"].iter().all(|k| v[*k] == wanted[*k])
                } else {
                    wanted.is_null() || &v == wanted
                };
                if !same {
                    failures.push(format!("{name}: differs\n  expected {wanted}\n  actual   {v}"));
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
    assert!(
        failures.is_empty(),
        "{} failed:\n{}",
        failures.len(),
        failures.join("\n")
    );
}

/// `contracts/fixtures/backup/repo_layout_cases.json`, `novelIndex`: a repo restored from an older backup's field 6
/// becomes kind `ireader` when its index is an IReader index (`Manager::fetch_index` saves the kind).
#[test]
fn restored_novel_repos_that_are_ireader_indexes() {
    let path = root().join("../../backup/repo_layout_cases.json");
    let cases: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    for case in cases["novelIndex"].as_array().unwrap() {
        let body = case["body"].as_str().unwrap();
        let ireader = yorin_novel::ireader::looks_like_index(body.as_bytes());
        assert_eq!(ireader, case["expect"] == "ireader", "{}", case["name"]);
        let index = yorin_novel::repo::parse(body.as_bytes(), "https://example.org/index.min.json").unwrap();
        assert_eq!(index.ireader, ireader, "{}", case["name"]);
    }
}
