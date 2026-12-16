//! A real run against a running Yorin server (skipped unless asked for): set `YORIN_REAL_BASE` to
//! `http://127.0.0.1:<port>/<token>` and `YORIN_REAL_REPO` to the server's own example CloudStream repository
//! (made-up data from its test resources), then `cargo test -p yorin-server-host --test real_bridge -- --ignored`.

use yorin_server_host::bridge::Bridge;

#[tokio::test]
#[ignore = "needs a running Yorin server"]
async fn cloudstream_example_end_to_end() {
    let (Ok(base), Ok(repo)) = (std::env::var("YORIN_REAL_BASE"), std::env::var("YORIN_REAL_REPO")) else {
        return;
    };
    let origin = base.rsplit_once('/').unwrap().0.to_string();
    yorin_net::user::trust_origin(&origin);
    let b = Bridge::new(yorin_net::user::shared().expect("net"), base);

    let added = b.add_repo(&repo).await.expect("add repo");
    assert_eq!(added.family, "cloudstream");
    assert_eq!(added.extensions.len(), 1, "{added:?}");
    assert!(!added.extensions[0].installed);

    let listed = b.repos(true).await.expect("repos");
    assert!(listed.iter().any(|r| r.url == repo));

    let installed = b.extension("install", &repo, "ExampleProvider").await.expect("install");
    assert!(installed.installed && installed.error.is_none(), "{installed:?}");
    let addons = b.addons().await.expect("addons");
    assert!(
        addons
            .iter()
            .any(|a| a.internal_name == "ExampleProvider"
                && a.manifest_url.ends_with("/x/ExampleProvider/manifest.json")),
        "{addons:?}"
    );

    b.uninstall("ExampleProvider").await.expect("uninstall");
    assert!(b
        .addons()
        .await
        .unwrap()
        .iter()
        .all(|a| a.internal_name != "ExampleProvider"));
    b.remove_repo(&repo).await.expect("remove repo");
}

/// The server's example Mihon repository (made-up data from its demo site): `YORIN_REAL_MIHON_REPO` is its
/// `index.min.json`. Any other repository (`YORIN_REAL_MIHON_ANY`, an index_v2 `index.pb` for instance) is only listed
/// and its first extension tried, with the numbers printed.
#[tokio::test]
#[ignore = "needs a running Yorin server"]
async fn mihon_example_end_to_end() {
    use yorin_server_host::mihon::{Browse, HostManga};
    let (Ok(base), Ok(repo)) = (std::env::var("YORIN_REAL_BASE"), std::env::var("YORIN_REAL_MIHON_REPO")) else {
        return;
    };
    let origin = base.rsplit_once('/').unwrap().0.to_string();
    yorin_net::user::trust_origin(&origin);
    let b = Bridge::new(yorin_net::user::shared().expect("net"), base);

    let listed = b.mihon_repo(&repo).await.expect("repo");
    assert_eq!(listed.family, "mihon");
    assert_eq!(listed.extensions.len(), 1, "{listed:?}");
    let ext = &listed.extensions[0];
    assert!(ext.error.is_none(), "{ext:?}");
    b.host_install(&repo, &ext.id).await.expect("install");
    assert!(b.mihon_repo(&repo).await.unwrap().extensions[0].installed);

    let sources = b.mihon_sources().await.expect("sources");
    assert!(!sources.is_empty());
    let en = sources.iter().find(|s| s.lang == "en").unwrap_or(&sources[0]);
    let popular = b
        .mihon_browse(&en.id, Browse::Popular, 1, "", &serde_json::Value::Null)
        .await
        .expect("popular");
    assert!(!popular.mangas.is_empty());
    let first = &popular.mangas[0];
    println!("popular: {} titles, first {:?}", popular.mangas.len(), first.title);

    let cover = first.thumbnail_url.clone().expect("a cover address");
    let bytes = b
        .mihon_image(
            &en.id,
            &yorin_server_host::mihon::HostPage {
                image_url: Some(cover),
                ..Default::default()
            },
        )
        .await
        .expect("cover");
    assert!(
        bytes.starts_with(&[0x89, b'P', b'N', b'G']),
        "a PNG cover, got {} bytes",
        bytes.len()
    );

    let word = first
        .title
        .clone()
        .unwrap()
        .split_whitespace()
        .next()
        .unwrap()
        .to_string();
    let found = b
        .mihon_browse(&en.id, Browse::Search, 1, &word, &serde_json::Value::Null)
        .await
        .expect("search");
    assert!(!found.mangas.is_empty());
    let filters = b.mihon_filters(&en.id).await.expect("filters");
    println!("filters: {filters}");

    let manga = HostManga {
        url: first.url.clone(),
        title: first.title.clone(),
        ..Default::default()
    };
    let details = b.mihon_details(&en.id, &manga).await.expect("details");
    assert!(details.title.is_some());
    let chapters = b.mihon_chapters(&en.id, &manga).await.expect("chapters");
    assert!(!chapters.is_empty());
    let pages = b.mihon_pages(&en.id, &chapters[0]).await.expect("pages");
    assert!(!pages.is_empty());
    let image = b.mihon_image(&en.id, &pages[0]).await.expect("page image");
    assert!(image.starts_with(&[0x89, b'P', b'N', b'G']));
    println!(
        "chapters {}, pages {}, first page {} bytes",
        chapters.len(),
        pages.len(),
        image.len()
    );

    b.host_uninstall(&ext.id).await.expect("uninstall");
    assert!(b.mihon_sources().await.unwrap().is_empty());
}

/// Any Mihon repository the maintainer chose (`YORIN_REAL_MIHON_ANY`, never written down in code): how many extensions
/// it lists, and whether the first few supported ones install, browse, search and give a cover. Prints the numbers.
#[tokio::test]
#[ignore = "needs a running Yorin server and a repository address"]
async fn mihon_any_repository_report() {
    use yorin_server_host::mihon::Browse;
    let (Ok(base), Ok(repo)) = (std::env::var("YORIN_REAL_BASE"), std::env::var("YORIN_REAL_MIHON_ANY")) else {
        return;
    };
    let origin = base.rsplit_once('/').unwrap().0.to_string();
    yorin_net::user::trust_origin(&origin);
    let b = Bridge::new(yorin_net::user::shared().expect("net"), base);
    let listed = b.mihon_repo(&repo).await.expect("repo");
    let unsupported = listed.extensions.iter().filter(|e| e.error.is_some()).count();
    println!(
        "listed {} extensions ({} marked not supported), repository name {:?}",
        listed.extensions.len(),
        unsupported,
        listed.name
    );
    let wanted: Vec<_> = std::env::var("YORIN_REAL_MIHON_PICK")
        .map(|v| v.split(',').map(str::to_string).collect())
        .unwrap_or_default();
    let picks: Vec<_> = listed
        .extensions
        .iter()
        .filter(|e| e.error.is_none() && (wanted.is_empty() || wanted.iter().any(|w| e.name.contains(w.as_str()))))
        .take(if wanted.is_empty() { 3 } else { 10 })
        .collect();
    for e in picks {
        match b.host_install(&repo, &e.id).await {
            Err(err) => {
                println!("INSTALL FAILED {}: {err}", e.name);
                continue;
            }
            Ok(_) => println!("installed {}", e.name),
        }
        let sources = b.mihon_sources().await.expect("sources");
        for s in sources.iter().filter(|s| s.pkg_name == e.id).take(1) {
            let r = b
                .mihon_browse(&s.id, Browse::Popular, 1, "", &serde_json::Value::Null)
                .await;
            match r {
                Err(err) => println!("  popular failed for {}: {err}", s.name),
                Ok(p) => {
                    println!("  {} popular: {} titles", s.name, p.mangas.len());
                    if let Some(m) = p.mangas.first() {
                        if let Some(cover) = m.thumbnail_url.clone() {
                            let img = b
                                .mihon_image(
                                    &s.id,
                                    &yorin_server_host::mihon::HostPage {
                                        image_url: Some(cover),
                                        ..Default::default()
                                    },
                                )
                                .await;
                            println!(
                                "  cover: {}",
                                img.map(|x| format!("{} bytes", x.len()))
                                    .unwrap_or_else(|e| e.to_string())
                            );
                        }
                        let word = m
                            .title
                            .clone()
                            .unwrap_or_default()
                            .split_whitespace()
                            .next()
                            .unwrap_or("a")
                            .to_string();
                        let f = b
                            .mihon_browse(&s.id, Browse::Search, 1, &word, &serde_json::Value::Null)
                            .await;
                        println!(
                            "  search {word:?}: {}",
                            f.map(|x| format!("{} titles", x.mangas.len()))
                                .unwrap_or_else(|e| e.to_string())
                        );
                    }
                }
            }
        }
        let _ = b.host_uninstall(&e.id).await;
    }
}
