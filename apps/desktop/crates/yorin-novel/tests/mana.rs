//! The Mana book-source cases of `contracts/fixtures/sources/mana/cases.json` (`context` novel and install) on the real
//! novel engine with the bundled Mana shim: the same cases `contracts/source-shims/test/run.mjs` and the iOS
//! `ManaNovelShimTests` run. Synthetic hosts only.

use std::{
    path::PathBuf,
    sync::{Arc, Mutex},
};

use serde_json::{json, Value};
use yorin_net::{NetError, Request, Response};
use yorin_novel::{
    mana::{is_document_source, ManaBundle},
    BoxFuture, HostEnv, MemoryStorage, NovelEngine, Transport,
};

fn root() -> PathBuf {
    PathBuf::from(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/sources/mana"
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
async fn mana_novel_cases() {
    let spec: Value = serde_json::from_str(&text("cases.json")).unwrap();
    let cases: Vec<&Value> = spec["cases"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|c| matches!(c["context"].as_str(), Some("novel" | "install")))
        .collect();
    assert_eq!(cases.len(), 13);
    let mut failures = Vec::new();
    for case in cases {
        let name = case["name"].as_str().unwrap_or_default().to_string();
        let expect = &case["expect"];
        let call = case["call"].as_str().unwrap_or_default();
        let source = &spec["sources"][case["source"].as_str().unwrap_or_default()];
        let code = text(source["code"].as_str().unwrap());
        if case["context"].as_str() == Some("install") {
            if json!(is_document_source(&code)) != expect["equals"] {
                failures.push(format!("{name}: the install rule differs"));
            }
            continue;
        }
        let list: Value = serde_json::from_str(&text(source["list"].as_str().unwrap())).unwrap();
        let entry = list["sources"]
            .as_array()
            .unwrap()
            .iter()
            .find(|e| e["id"] == source["id"])
            .unwrap();
        let bundle = ManaBundle {
            entry_json: json!({ "source": entry, "repoUrl": source["repoUrl"] }).to_string(),
            code,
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
        let id = format!("mana.{}", source["id"].as_str().unwrap());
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
            (Some(needle), Ok(v)) => failures.push(format!("{name}: expected an error with {needle:?}, got {v}")),
            (Some(needle), Err(e)) if !e.contains(needle) => failures.push(format!("{name}: {e:?} lacks {needle:?}")),
            (Some(_), _) => {}
            (None, Err(e)) => failures.push(format!("{name}: {e}")),
            (None, Ok(v)) => {
                let wanted = &expect["equals"];
                let same = if call == "describe" {
                    ["id", "name", "version", "site"].iter().all(|k| v[*k] == wanted[*k])
                } else {
                    &v == wanted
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
