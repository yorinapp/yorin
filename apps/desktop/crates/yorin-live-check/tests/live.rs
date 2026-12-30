//! Opt-in live check: every repository of a list kept outside the repo is resolved like the Add dialog resolves it,
//! then a source of it is installed and read down to a page image, a chapter's text or a stream that answers.
//!
//! `YORIN_LIVE_SOURCES` is a TSV of `format<TAB>link`. `YORIN_LIVE_SERVER` (`http://127.0.0.1:<port>/<token>`) is a
//! running Yorin server for the formats it hosts. `YORIN_LIVE_ONLY` limits the run to the rows whose format or link
//! contains it (comma separated). Run from `apps/desktop`:
//!
//! `YORIN_LIVE_SOURCES=… cargo test -p yorin-live-check --test live -- --ignored --nocapture`

#[path = "live/common.rs"]
mod common;
#[path = "live/hosted.rs"]
mod hosted;
#[path = "live/local.rs"]
mod local;

use std::{path::PathBuf, time::Duration};

use common::{host_of, Ctx, Failure, Row};

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
#[ignore = "live: needs YORIN_LIVE_SOURCES and the network"]
async fn every_repository_installs_and_reads() {
    let Ok(list) = std::env::var("YORIN_LIVE_SOURCES") else {
        eprintln!("set YORIN_LIVE_SOURCES to a TSV of format<TAB>link");
        return;
    };
    let rows = resolve(&list);
    let only: Vec<String> = std::env::var("YORIN_LIVE_ONLY")
        .map(|v| v.split(',').map(str::to_string).collect())
        .unwrap_or_default();
    let dir = std::env::temp_dir().join(format!("yorin-live-{}", std::process::id()));
    let ctx = Ctx::new(dir.clone());
    for row in &rows {
        if !only.is_empty() && !only.iter().any(|o| row.format == *o || row.link.contains(o.as_str())) {
            continue;
        }
        let shown = host_of(row.url.as_deref().unwrap_or(&row.link));
        let outcome = match (&row.family, &row.url) {
            (Some(family), Some(url)) => {
                let run = async {
                    match family.as_str() {
                        "mihon" | "tsundoku" | "aniyomi" | "cloudstream" | "kotatsu" | "shosetsu" => {
                            hosted::check(&ctx, family, url).await
                        }
                        // An IReader index may hold only JVM entries, which the server runs.
                        "ireader" => match local::check(&ctx, family, url, false).await {
                            Err(_) => hosted::check(&ctx, family, url).await,
                            done => done,
                        },
                        _ => local::check(&ctx, family, url, row.format.ends_with("-nowebsite")).await,
                    }
                };
                tokio::time::timeout(Duration::from_secs(600), run)
                    .await
                    .unwrap_or_else(|_| Err(Failure::new("repo", "took longer than 600 s")))
            }
            _ => Err(Failure::new("resolve", row.error.clone().unwrap_or_default())),
        };
        let family = row.family.as_deref().unwrap_or("-");
        match outcome {
            Ok(detail) => println!("LIVE\t{}\t{family}\t{shown}\tok\t-\t{detail}\t{}", row.format, row.link),
            Err(f) => {
                let status = if f.needs_webview() { "webview" } else { "fail" };
                let error: String = f.error.replace(['\n', '\t'], " ").chars().take(300).collect();
                println!(
                    "LIVE\t{}\t{family}\t{shown}\t{status}\t{}\t{error}\t{}",
                    row.format, f.step, row.link
                );
            }
        }
        tokio::time::sleep(Duration::from_millis(1500)).await;
    }
    let _ = std::fs::remove_dir_all(dir);
}

/// Runs the Add dialog's resolution (`src/lib/sources/live.test.ts`) over the list.
fn resolve(list: &str) -> Vec<Row> {
    let desktop = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
    let out = std::env::temp_dir().join(format!("yorin-live-resolved-{}.json", std::process::id()));
    let cached = std::env::var("YORIN_LIVE_RESOLVED").ok().map(PathBuf::from);
    let path = cached.clone().unwrap_or(out);
    if cached.is_none() || !path.exists() {
        let status = std::process::Command::new("corepack")
            .args(["pnpm", "exec", "vitest", "run", "src/lib/sources/live.test.ts"])
            .current_dir(&desktop)
            .env("YORIN_LIVE_SOURCES", list)
            .env("YORIN_LIVE_RESOLVED", &path)
            .stdout(std::process::Stdio::null())
            .status()
            .expect("corepack pnpm exec vitest");
        assert!(status.success(), "resolving the list failed");
    }
    let body = std::fs::read(&path).expect("resolved list");
    serde_json::from_slice(&body).expect("resolved list is JSON")
}
