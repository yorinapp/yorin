//! The service layer over the real database, the example plugins (recorded HTTP) and the example EPUBs.

use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

use serde_json::Value;
use yorin_db::novels as db;
use yorin_net::{NetError, Request, Response};
use yorin_novel::{
    manager::Manager,
    repo::PluginEntry,
    service::{self, Db, DbRepoStore, DbStorage, TextSource},
    BoxFuture, HostEnv, Transport,
};

fn fixtures() -> PathBuf {
    PathBuf::from(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../../contracts/fixtures/novels"
    ))
}

struct Replay(Vec<Value>);

impl Replay {
    fn new() -> Self {
        let file = std::fs::read(fixtures().join("plugins/example/http.json")).unwrap();
        Self(
            serde_json::from_slice::<Value>(&file).unwrap()["recordings"]
                .as_array()
                .unwrap()
                .clone(),
        )
    }
}

impl Transport for Replay {
    fn send(&self, request: Request) -> BoxFuture<Result<Response, NetError>> {
        let hit = self
            .0
            .iter()
            .find(|r| r["method"] == request.method.as_str() && r["url"] == request.url.as_str())
            .cloned();
        Box::pin(async move {
            let Some(hit) = hit else {
                return Err(NetError::Network(format!("no recording for {}", request.url)));
            };
            let body = std::fs::read(
                fixtures()
                    .join("plugins/example")
                    .join(hit["bodyFile"].as_str().unwrap()),
            )
            .unwrap();
            Ok(Response {
                status: hit["status"].as_u64().unwrap() as u16,
                url: request.url,
                headers: vec![],
                set_cookie: vec![],
                body: body.into(),
            })
        })
    }
}

fn entry(id: &str) -> PluginEntry {
    PluginEntry {
        repository: String::new(),
        id: id.into(),
        name: id.into(),
        site: "https://novels.example".into(),
        lang: "en".into(),
        version: "1.0.0".into(),
        url: String::new(),
        icon_url: None,
        custom_js: None,
        custom_css: None,
        runtime_url: None,
        ireader_entry: None,
    }
}

struct Setup {
    db: Db,
    manager: Manager,
    dir: PathBuf,
}

fn setup(tag: &str) -> Setup {
    let dir = std::env::temp_dir().join(format!("yorin-novel-service-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let db: Db = Arc::new(Mutex::new(yorin_db::open_in_memory().unwrap()));
    let env = HostEnv::new(
        Arc::new(Replay::new()),
        Arc::new(DbStorage(db.clone())),
        tokio::runtime::Handle::current(),
    );
    let manager = Manager::new(dir.join("plugins"), Arc::new(DbRepoStore(db.clone())), env);
    Setup { db, manager, dir }
}

fn install(s: &Setup, file: &str, id: &str) -> i64 {
    let script = std::fs::read(fixtures().join("plugins/example").join(file)).unwrap();
    s.manager.install_script(&script, &entry(id)).unwrap().id()
}

fn add(db: &Db, source: i64, url: &str, title: &str) -> i64 {
    let conn = db.lock().unwrap();
    db::network_to_local(
        &conn,
        &db::NewNovel {
            kind: db::NovelKind::Web,
            source_id: source,
            url: url.into(),
            title: title.into(),
            cover_url: None,
        },
    )
    .unwrap()
    .id
}

#[tokio::test(flavor = "multi_thread")]
async fn refresh_stores_details_and_chapters_and_counts_new_ones() {
    let s = setup("refresh");
    let source = install(&s, "plugin.js", "example-novels");
    let id = add(&s.db, source, "novel/short-tale", "A Short Tale");
    let first = service::refresh(&s.db, &s.manager, id, 1_000).await.unwrap();
    assert_eq!(first.added, 0);
    assert!(first.novel.initialized);
    assert_eq!(first.novel.author.as_deref(), Some("Ada Example"));
    let chapters = db::chapters(&s.db.lock().unwrap(), id).unwrap();
    assert_eq!(chapters.len(), 3);
    assert_eq!(chapters[0].url, "chapter/short-tale/1");
    assert_eq!(chapters[0].number, 1.0);
    assert!(chapters.iter().all(|c| c.date_fetch == 0));
    // A second refresh with the same list adds nothing and keeps order.
    let again = service::refresh(&s.db, &s.manager, id, 2_000).await.unwrap();
    assert_eq!(again.added, 0);
}

#[tokio::test(flavor = "multi_thread")]
async fn paged_plugins_get_every_page() {
    let s = setup("paged");
    let source = install(&s, "plugin-paged.js", "example-paged");
    let id = add(&s.db, source, "novel/silver-moon", "The Silver Moon");
    service::refresh(&s.db, &s.manager, id, 1).await.unwrap();
    let names: Vec<String> = db::chapters(&s.db.lock().unwrap(), id)
        .unwrap()
        .into_iter()
        .map(|c| c.name)
        .collect();
    assert_eq!(names, ["Chapter 1", "Chapter 2", "Chapter 3", "Chapter 4", "Chapter 5"]);
}

#[tokio::test(flavor = "multi_thread")]
async fn refresh_of_a_missing_plugin_and_of_a_challenge_say_what_happened() {
    let s = setup("errors");
    let id = add(&s.db, 12345, "novel/a", "A");
    let err = service::refresh(&s.db, &s.manager, id, 1).await.unwrap_err();
    assert!(err.to_string().contains("not installed"), "{err}");
    let source = install(&s, "plugin.js", "example-novels");
    let blocked = add(&s.db, source, "novel/blocked", "Blocked");
    let err = service::refresh(&s.db, &s.manager, blocked, 1).await.unwrap_err();
    assert_eq!(err.kind(), Some(yorin_novel::ErrorKind::Challenge));
}

#[tokio::test(flavor = "multi_thread")]
async fn chapter_text_prefers_the_download_and_downloads_delete() {
    let s = setup("text");
    let source = install(&s, "plugin.js", "example-novels");
    let id = add(&s.db, source, "novel/short-tale", "A Short Tale");
    service::refresh(&s.db, &s.manager, id, 1).await.unwrap();
    let chapter = db::chapters(&s.db.lock().unwrap(), id).unwrap()[0].id;
    let downloads = s.dir.join("downloads");

    let live = service::chapter_text(&s.db, &s.manager, &downloads, chapter)
        .await
        .unwrap();
    assert_eq!(live.source, TextSource::Plugin);
    assert_eq!(
        live.html,
        "<p>The lamp was lit at dusk.</p><p>Nobody asked who lit it.</p>"
    );
    assert_eq!(
        live.page_url.as_deref(),
        Some("https://novels.example/chapter/short-tale/1")
    );

    let saved = service::download_chapter(&s.db, &s.manager, &downloads, chapter)
        .await
        .unwrap();
    assert_eq!(saved.bytes, live.html.len() as u64);
    assert!(downloads.join(&saved.relative).is_file());
    assert!(db::chapter(&s.db.lock().unwrap(), chapter).unwrap().unwrap().downloaded);
    let local = service::chapter_text(&s.db, &s.manager, &downloads, chapter)
        .await
        .unwrap();
    assert_eq!(local.source, TextSource::Download);
    assert_eq!(local.html, live.html);

    service::delete_download(&s.db, &downloads, chapter).unwrap();
    assert!(!downloads.join(&saved.relative).exists());
    assert!(!db::chapter(&s.db.lock().unwrap(), chapter).unwrap().unwrap().downloaded);
    // Deleting again is fine.
    service::delete_download(&s.db, &downloads, chapter).unwrap();
}

fn epub(name: &str) -> PathBuf {
    fixtures().join("epub").join(name)
}

#[tokio::test(flavor = "multi_thread")]
async fn books_import_read_and_match_again_by_hash() {
    let s = setup("books");
    let books = s.dir.join("books");
    let first = service::import_book(&s.db, &books, &epub("epub3-nav.epub"), 5_000).unwrap();
    assert!(!first.already);
    assert_eq!(first.chapters, 5);
    let novel = &first.novel;
    assert_eq!(novel.title, "Two Harbours");
    assert_eq!(novel.author.as_deref(), Some("Kai Fixture"));
    assert_eq!(novel.kind, db::NovelKind::Book);
    assert_eq!(novel.source_id, yorin_novel::local_source_id());
    assert!(novel.url.starts_with("sha256:"));
    assert!(novel.favorite);
    assert!(novel.cover_url.is_some());
    let file = PathBuf::from(novel.file_path.clone().unwrap());
    assert!(file.is_file() && file.starts_with(&books));
    assert_eq!(
        Some(file.file_stem().unwrap().to_str().unwrap()),
        novel.url.strip_prefix("sha256:")
    );

    let chapters = db::chapters(&s.db.lock().unwrap(), novel.id).unwrap();
    assert_eq!(chapters[1].url, "EPUB/text/v1c1.xhtml");
    assert_eq!(chapters[1].name, "Chapter 1: Salt");
    assert_eq!(chapters[1].volume, 1.0);
    assert_eq!(chapters[4].volume, 2.0);

    let text = service::chapter_text(&s.db, &s.manager, &s.dir.join("d"), chapters[1].id)
        .await
        .unwrap();
    assert_eq!(
        text.source,
        TextSource::Epub {
            dir: "EPUB/text".into()
        }
    );
    assert!(text.html.contains("Salt"));
    assert!(service::is_local(novel));

    // Importing the same file again is the same row.
    let again = service::import_book(&s.db, &books, &epub("epub3-nav.epub"), 6_000).unwrap();
    assert!(again.already);
    assert_eq!(again.novel.id, novel.id);

    // The file goes missing: reading says so, and an import puts it back on the same row (and its progress stays).
    db::set_chapters_read(&s.db.lock().unwrap(), &[chapters[1].id], true).unwrap();
    std::fs::remove_file(&file).unwrap();
    let err = service::chapter_text(&s.db, &s.manager, &s.dir.join("d"), chapters[1].id)
        .await
        .unwrap_err();
    assert!(err.to_string().contains("File missing"), "{err}");
    let restored = service::import_book(&s.db, &books, &epub("epub3-nav.epub"), 7_000).unwrap();
    assert_eq!(restored.novel.id, novel.id);
    assert!(file.is_file());
    assert!(
        db::chapter(&s.db.lock().unwrap(), chapters[1].id)
            .unwrap()
            .unwrap()
            .read
    );

    // A second book is its own row; removing the first takes its file.
    let second = service::import_book(&s.db, &books, &epub("epub2-ncx.epub"), 8_000).unwrap();
    assert_ne!(second.novel.id, novel.id);
    service::remove_book(&s.db, novel.id).unwrap();
    assert!(!file.exists());
    assert!(db::novel(&s.db.lock().unwrap(), novel.id).unwrap().is_none());
    assert!(Path::new(&second.novel.file_path.clone().unwrap()).is_file());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_books_contents_follow_its_toc_and_its_read_state() {
    use yorin_novel::contents::ReadState;
    let s = setup("contents");
    let books = s.dir.join("books");
    let book = service::import_book(&s.db, &books, &epub("epub3-nav.epub"), 5_000).unwrap();
    let chapters = db::chapters(&s.db.lock().unwrap(), book.novel.id).unwrap();
    let flat = |nodes: &[yorin_novel::contents::Node]| -> Vec<(String, Option<i64>)> {
        fn walk(n: &[yorin_novel::contents::Node], out: &mut Vec<(String, Option<i64>)>) {
            for x in n {
                out.push((x.title.clone(), x.chapter_id));
                walk(&x.children, out);
            }
        }
        let mut out = vec![];
        walk(nodes, &mut out);
        out
    };
    let tree = service::book_contents(&s.db, book.novel.id).await.unwrap().unwrap();
    let all = flat(&tree);
    assert!(!all.is_empty());
    // Every entry that opens something points at one of the book's own chapters.
    for (_, id) in &all {
        if let Some(id) = id {
            assert!(chapters.iter().any(|c| c.id == *id));
        }
    }
    assert!(tree.iter().all(|n| n.read_state == ReadState::Unread));
    assert!(tree
        .iter()
        .any(|n| n.words > 0 || n.children.iter().any(|c| c.words > 0)));

    // Reading a chapter shows up in its entry.
    {
        let conn = s.db.lock().unwrap();
        db::set_chapters_read(&conn, &[chapters[1].id], true).unwrap();
    }
    let tree = service::book_contents(&s.db, book.novel.id).await.unwrap().unwrap();
    let mut read = 0;
    fn count(n: &[yorin_novel::contents::Node], read: &mut usize, id: i64) {
        for x in n {
            if x.chapter_id == Some(id) && x.read_state == ReadState::Read {
                *read += 1;
            }
            count(&x.children, read, id);
        }
    }
    count(&tree, &mut read, chapters[1].id);
    assert!(read >= 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_file_that_is_not_an_epub_is_refused_and_leaves_nothing() {
    let s = setup("notepub");
    let books = s.dir.join("books");
    let bad = s.dir.join("bad.epub");
    std::fs::write(&bad, b"not a zip").unwrap();
    let err = service::import_book(&s.db, &books, &bad, 1).unwrap_err();
    assert!(err.to_string().contains("Not an EPUB"), "{err}");
    assert!(!books.exists() || std::fs::read_dir(&books).unwrap().next().is_none());
    assert!(db::library(&s.db.lock().unwrap(), None).unwrap().is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn plugin_storage_lives_in_the_database() {
    let s = setup("storage");
    use yorin_novel::PluginStorage;
    let storage = DbStorage(s.db.clone());
    storage.set("p", "k", "\"v\"");
    assert_eq!(storage.get("p", "k").as_deref(), Some("\"v\""));
    assert_eq!(storage.keys("p"), ["k"]);
    storage.clear("p");
    assert_eq!(storage.get("p", "k"), None);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_pdf_is_one_chapter_and_a_catalog_origin_names_the_row() {
    let s = setup("pdf");
    let books = s.dir.join("books");
    let pdf = s.dir.join("Field Notes.pdf");
    std::fs::write(&pdf, b"%PDF-1.4\n% a stand-in, never rendered here\n").unwrap();

    // From a catalog: the entry's id is the url, the listing names it, the hash is kept.
    let origin = service::Origin {
        source_id: yorin_novel::ids::opds_source_id("https://books.example/opds", "reader"),
        url: "urn:uuid:7d3a0000-0000-4000-8000-000000000103".into(),
        title: Some("Field Notes on Salt".into()),
        author: Some("Rae Fixture".into()),
        description: Some("Notes.".into()),
        cover_url: Some("https://books.example/covers/103.jpg".into()),
        own_entry: false,
    };
    let first = service::import_with(&s.db, &books, &pdf, 1_000, Some(&origin)).unwrap();
    let novel = &first.novel;
    assert!(!first.already);
    assert_eq!(novel.source_id, origin.source_id);
    assert_eq!(novel.url, origin.url);
    assert_eq!(novel.title, "Field Notes on Salt");
    assert_eq!(novel.author.as_deref(), Some("Rae Fixture"));
    assert_eq!(novel.description.as_deref(), Some("Notes."));
    assert_eq!(novel.kind, db::NovelKind::Book);
    assert!(novel.favorite);
    assert_eq!(novel.cover_url.as_deref(), Some("https://books.example/covers/103.jpg"));
    assert!(novel.file_sha256.is_some());
    let file = PathBuf::from(novel.file_path.clone().unwrap());
    assert!(file.extension().unwrap() == "pdf" && file.starts_with(&books));
    assert!(service::is_pdf(novel) && service::is_local(novel));
    let chapters = db::chapters(&s.db.lock().unwrap(), novel.id).unwrap();
    assert_eq!(chapters.len(), 1);
    assert_eq!(chapters[0].url, service::PDF_CHAPTER_URL);
    assert_eq!(chapters[0].name, "Field Notes on Salt");

    // The same entry again, and the same file imported by hand, are the same row.
    let again = service::import_with(&s.db, &books, &pdf, 2_000, Some(&origin)).unwrap();
    assert!(again.already && again.novel.id == novel.id);
    let by_hand = service::import_book(&s.db, &books, &pdf, 3_000).unwrap();
    assert!(by_hand.already && by_hand.novel.id == novel.id);

    // A PDF on its own is a local book named after the file.
    let other = s.dir.join("Almanac.pdf");
    std::fs::write(&other, b"%PDF-1.7\nsomething else\n").unwrap();
    let local = service::import_book(&s.db, &books, &other, 4_000).unwrap();
    assert_eq!(local.novel.title, "Almanac");
    assert_eq!(local.novel.source_id, yorin_novel::local_source_id());
    assert_eq!(local.chapters, 1);
    service::remove_book(&s.db, novel.id).unwrap();
    assert!(!file.exists());
}

#[tokio::test(flavor = "multi_thread")]
async fn an_epub_from_a_catalog_keeps_its_own_cover_and_chapters() {
    let s = setup("origin-epub");
    let books = s.dir.join("books");
    let origin = service::Origin {
        source_id: yorin_novel::ids::gutenberg_source_id(),
        url: "1001".into(),
        title: None,
        author: None,
        description: None,
        cover_url: None,
        own_entry: false,
    };
    let done = service::import_with(&s.db, &books, &epub("epub3-nav.epub"), 5_000, Some(&origin)).unwrap();
    assert_eq!(done.novel.source_id, origin.source_id);
    assert_eq!(done.novel.url, "1001");
    assert_eq!(done.novel.title, "Two Harbours");
    assert_eq!(done.chapters, 5);
    assert!(done.novel.cover_url.is_some());
    assert!(!service::is_pdf(&done.novel));
}

#[tokio::test]
async fn a_plugin_book_file_is_its_own_entry_and_a_new_download_replaces_its_file() {
    let s = setup("plugin-book-file");
    let books = s.dir.join("books");
    let first = s.dir.join("one.pdf");
    std::fs::write(&first, b"%PDF-1.4\n% one\n").unwrap();
    let source = yorin_novel::lnreader_source_id("example-bookfiles");
    let origin = service::Origin {
        source_id: source,
        url: "novel/short-tale#file:https://files.example.org/a.pdf".into(),
        title: Some("A Short Tale".into()),
        author: None,
        description: None,
        cover_url: None,
        own_entry: true,
    };
    // The same bytes were imported as a local book before: the plugin's file is still an entry of its own.
    let local = service::import_book(&s.db, &books, &first, 500).unwrap();
    let a = service::import_with(&s.db, &books, &first, 1_000, Some(&origin)).unwrap();
    assert!(!a.already);
    assert_ne!(a.novel.id, local.novel.id);
    assert_eq!(a.novel.source_id, source);
    assert_eq!(a.novel.url, origin.url);

    let second = s.dir.join("two.pdf");
    std::fs::write(&second, b"%PDF-1.4\n% two, newer\n").unwrap();
    let b = service::import_with(&s.db, &books, &second, 2_000, Some(&origin)).unwrap();
    assert!(b.already);
    assert_eq!(b.novel.id, a.novel.id);
    let new_file = b.novel.file_path.clone().unwrap();
    assert_ne!(Some(new_file.clone()), a.novel.file_path);
    assert!(std::path::Path::new(&new_file).is_file());
    // The local book's file (the same bytes as the first download) is still there.
    assert!(std::path::Path::new(&local.novel.file_path.unwrap()).is_file());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_format_yorin_does_not_read_is_a_book_with_its_file_and_no_chapters() {
    let s = setup("other");
    let books = s.dir.join("books");
    let file = s.dir.join("tale.fb2.zip");
    std::fs::copy(fixtures().join("bookfiles/sample.fb2.zip"), &file).unwrap();
    let origin = service::Origin {
        source_id: yorin_novel::lnreader_source_id("example-bookfiles"),
        url: "novel/short-tale#file:https://example.test/book".into(),
        title: Some("A Short Tale".into()),
        author: None,
        description: None,
        cover_url: None,
        own_entry: true,
    };
    let first = service::import_other(&s.db, &books, &file, "fb2.zip", 1_000, &origin).unwrap();
    assert!(!first.already && first.chapters == 0);
    assert_eq!(first.novel.kind, db::NovelKind::Book);
    assert!(first.novel.favorite);
    assert_eq!(service::file_format(&first.novel).as_deref(), Some("fb2.zip"));
    assert!(PathBuf::from(first.novel.file_path.clone().unwrap()).is_file());
    assert!(db::chapters(&s.db.lock().unwrap(), first.novel.id).unwrap().is_empty());
    let again = service::import_other(&s.db, &books, &file, "fb2.zip", 2_000, &origin).unwrap();
    assert!(again.already && again.novel.id == first.novel.id);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_downloaded_file_is_a_separate_book_and_the_web_novel_stays_as_it_was() {
    let s = setup("together");
    let books = s.dir.join("books");
    let source = yorin_novel::lnreader_source_id("example-bookfiles");
    let web_id = add(&s.db, source, "novel/short-tale", "A Short Tale");
    {
        let mut conn = s.db.lock().unwrap();
        let chapters: Vec<db::NewChapter> = (1..=3)
            .map(|n| db::NewChapter {
                url: format!("novel/short-tale/{n}"),
                name: format!("Chapter {n}"),
                number: f64::from(n),
                volume: -1.0,
                date_upload: 0,
            })
            .collect();
        db::sync_chapters(&mut conn, web_id, &chapters, 100).unwrap();
    }
    // The plugin said "pdf" (the file is named so); the bytes are an EPUB, and the bytes win.
    let hinted = s.dir.join("download.pdf");
    std::fs::copy(epub("epub3-nav.epub"), &hinted).unwrap();
    let format = yorin_novel::bookfile::detect_book(&hinted).unwrap();
    assert_eq!(format.as_str(), "epub");
    let origin = service::Origin {
        source_id: source,
        url: "novel/short-tale#file:https://files.example.org/tale.pdf".into(),
        title: Some("A Short Tale".into()),
        author: None,
        description: None,
        cover_url: None,
        own_entry: true,
    };
    let book = service::import_with(&s.db, &books, &hinted, 1_000, Some(&origin)).unwrap();
    assert_ne!(book.novel.id, web_id);
    assert_eq!(service::file_format(&book.novel).as_deref(), Some("epub"));
    let url = service::page_url(&book.novel);
    assert!(url.starts_with("sha256:") && url.len() == "sha256:".len() + 64);

    let conn = s.db.lock().unwrap();
    let web = db::novel(&conn, web_id).unwrap().unwrap();
    assert_eq!(web.url, "novel/short-tale");
    assert_eq!(web.kind, db::NovelKind::Web);
    assert!(web.file_path.is_none() && web.file_sha256.is_none());
    assert_eq!(service::file_format(&web), None);
    assert_eq!(service::page_url(&web), "novel/short-tale");
    assert_eq!(db::chapters(&conn, web_id).unwrap().len(), 3);
}

#[tokio::test(flavor = "multi_thread")]
async fn search_results_store_their_covers_and_a_later_search_fixes_a_missing_or_invalid_one() {
    let s = setup("covers");
    let source = 77;
    let item = |cover: Option<&str>| yorin_novel::NovelItem {
        name: "Far Cover".into(),
        path: "book/1".into(),
        cover: cover.map(Into::into),
    };
    // An absolute CDN address stays as it is; a relative one is made absolute against the (effective) site.
    let cdn = service::new_novel(
        &item(Some("https://img.cdn-host.org/c/1.jpg")),
        source,
        "https://real-site.org",
    );
    assert_eq!(cdn.cover_url.as_deref(), Some("https://img.cdn-host.org/c/1.jpg"));
    let near = service::new_novel(&item(Some("/covers/1.jpg")), source, "https://real-site.org/");
    assert_eq!(near.cover_url.as_deref(), Some("https://real-site.org/covers/1.jpg"));
    assert_eq!(
        service::new_novel(&item(None), source, "https://real-site.org").cover_url,
        None
    );

    let conn = s.db.lock().unwrap();
    // No cover at first, then a later search brings one.
    let first = db::network_to_local(&conn, &service::new_novel(&item(None), source, "https://real-site.org")).unwrap();
    assert_eq!(first.cover_url, None);
    let second = db::network_to_local(&conn, &cdn).unwrap();
    assert_eq!(second.id, first.id);
    assert_eq!(second.cover_url.as_deref(), Some("https://img.cdn-host.org/c/1.jpg"));
    // A cover stored from a placeholder site is replaced, even for a novel in the library.
    conn.execute(
        "UPDATE novel SET cover_url = 'https://novels.example/covers/1.jpg', favorite = 1 WHERE _id = ?",
        [first.id],
    )
    .unwrap();
    let fixed = db::network_to_local(&conn, &cdn).unwrap();
    assert_eq!(fixed.cover_url.as_deref(), Some("https://img.cdn-host.org/c/1.jpg"));
}

/// `contracts/fixtures/novels/download/replace-cases.json` through the database: each case's rows are written, the
/// download step or the startup cleanup runs, and the rows read back as the case expects.
#[test]
fn download_replace_cases_through_the_database() {
    use yorin_novel::place;
    let fixture: Value =
        serde_json::from_slice(&std::fs::read(fixtures().join("download/replace-cases.json")).unwrap()).unwrap();
    for c in fixture["cases"].as_array().unwrap() {
        let name = c["name"].as_str().unwrap();
        let mut conn = yorin_db::open_in_memory().unwrap();
        for cat in 1..=3 {
            conn.execute(
                "INSERT INTO novel_category(_id, name, sort) VALUES (?, ?, ?)",
                yorin_db::rusqlite::params![cat, format!("C{cat}"), cat],
            )
            .unwrap();
        }
        for e in c["entries"].as_array().unwrap() {
            let id = e["id"].as_i64().unwrap();
            let source: i64 = e["sourceId"].as_str().unwrap().parse().unwrap();
            let downloaded = e["downloaded"].as_bool().unwrap();
            conn.execute(
                "INSERT INTO novel(_id, source_id, url, title, kind, favorite, date_added, file_path, file_sha256) \
                 VALUES (?, ?, ?, 'T', ?, ?, ?, ?, ?)",
                yorin_db::rusqlite::params![
                    id,
                    source,
                    e["url"].as_str().unwrap(),
                    if downloaded { 2 } else { 0 },
                    e["favorite"].as_bool().unwrap() as i64,
                    e["dateAdded"].as_i64().unwrap(),
                    downloaded.then(|| format!("/books/{id}.epub")),
                    downloaded.then(|| format!("{id:064}")),
                ],
            )
            .unwrap();
            let chapters: Vec<db::NewChapter> = (0..e["chapterCount"].as_u64().unwrap())
                .map(|n| db::NewChapter {
                    url: format!("c/{n}"),
                    name: format!("C{n}"),
                    number: n as f64,
                    volume: -1.0,
                    date_upload: 0,
                })
                .collect();
            db::sync_chapters(&mut conn, id, &chapters, 0).unwrap();
            let cats: Vec<i64> = e["categories"]
                .as_array()
                .unwrap()
                .iter()
                .map(|v| v.as_i64().unwrap())
                .collect();
            db::set_categories(&conn, &[id], &cats).unwrap();
            for t in e["tracks"].as_array().unwrap() {
                db::save_track(
                    &conn,
                    &db::TrackRow {
                        id: 0,
                        novel_id: id,
                        tracker_id: t["tracker"].as_i64().unwrap(),
                        remote_id: t["remoteId"].as_i64().unwrap(),
                        library_id: None,
                        title: "T".into(),
                        last_chapter_read: 3.0,
                        total_chapters: 10,
                        status: 1,
                        score: 7.0,
                        remote_url: String::new(),
                        start_date: 0,
                        finish_date: 0,
                        private: false,
                    },
                )
                .unwrap();
            }
            if let Some(v) = e["details"].as_str() {
                db::set_external_ids(&conn, id, &[("details", v)]).unwrap();
            }
        }
        let navigate = if c["op"] == "download" {
            let n = place::after_download_in(
                &mut conn,
                c["web"].as_i64().unwrap(),
                c["book"].as_i64().unwrap(),
                c["now"].as_i64().unwrap(),
            )
            .unwrap();
            Some(if n == place::Navigate::Replace {
                "replace"
            } else {
                "stay"
            })
        } else {
            place::cleanup_in(&mut conn).unwrap();
            assert_eq!(
                place::cleanup_in(&mut conn).unwrap(),
                0,
                "{name}: a second run changes nothing"
            );
            None
        };
        assert_eq!(navigate, c["expected"]["navigate"].as_str(), "{name}");
        for want in c["expected"]["entries"].as_array().unwrap() {
            let id = want["id"].as_i64().unwrap();
            let e = place::load(&conn, id).unwrap().unwrap();
            assert_eq!(e.favorite, want["favorite"].as_bool().unwrap(), "{name} #{id} favorite");
            assert_eq!(
                e.date_added,
                want["dateAdded"].as_i64().unwrap(),
                "{name} #{id} dateAdded"
            );
            let cats: Vec<i64> = want["categories"]
                .as_array()
                .unwrap()
                .iter()
                .map(|v| v.as_i64().unwrap())
                .collect();
            assert_eq!(e.categories, cats, "{name} #{id} categories");
            let tracks: Vec<(i64, i64)> = want["tracks"]
                .as_array()
                .unwrap()
                .iter()
                .map(|t| (t["tracker"].as_i64().unwrap(), t["remoteId"].as_i64().unwrap()))
                .collect();
            let got: Vec<(i64, i64)> = e.tracks.iter().map(|t| (t.tracker, t.remote_id)).collect();
            assert_eq!(got, tracks, "{name} #{id} tracks");
            assert_eq!(e.details.as_deref(), want["details"].as_str(), "{name} #{id} details");
            // A moved track keeps its whole row.
            for t in db::tracks(&conn, id).unwrap() {
                assert_eq!((t.last_chapter_read, t.status, t.score), (3.0, 1, 7.0), "{name} #{id}");
            }
        }
        // The library no longer lists an entry that left it.
        let library: Vec<i64> = db::library(&conn, None).unwrap().iter().map(|l| l.novel.id).collect();
        for want in c["expected"]["entries"].as_array().unwrap() {
            let id = want["id"].as_i64().unwrap();
            assert_eq!(
                library.contains(&id),
                want["favorite"].as_bool().unwrap(),
                "{name} #{id} in library"
            );
        }
    }
}

/// The whole flow: a files-only entry in the library, its file downloaded and imported, then the download step.
#[tokio::test(flavor = "multi_thread")]
async fn a_downloaded_file_takes_a_files_only_entrys_place_in_the_library() {
    use yorin_novel::place;
    let s = setup("place");
    let books = s.dir.join("books");
    let source = yorin_novel::lnreader_source_id("example-bookfiles");
    let web_id = add(&s.db, source, "book/7", "Seven");
    let category = {
        let conn = s.db.lock().unwrap();
        let c = db::create_category(&conn, "Shelf").unwrap();
        db::set_favorite(&conn, web_id, true, &[c.id], 500).unwrap();
        db::set_external_ids(&conn, web_id, &[("details", "openlibrary:OL1W:manual")]).unwrap();
        c.id
    };
    let origin = service::Origin {
        source_id: source,
        url: "book/7#file:https://files.novels.example/7.epub".into(),
        title: Some("Seven".into()),
        author: None,
        description: None,
        cover_url: None,
        own_entry: true,
    };
    let book = service::import_with(&s.db, &books, &epub("epub3-nav.epub"), 1_000, Some(&origin)).unwrap();
    let mut conn = s.db.lock().unwrap();
    let n = place::after_download_in(&mut conn, web_id, book.novel.id, 1_000).unwrap();
    assert_eq!(n, place::Navigate::Replace);
    let web = db::novel(&conn, web_id).unwrap().unwrap();
    assert!(!web.favorite, "the entry left the library");
    assert_eq!(web.url, "book/7", "its row stays");
    let b = db::novel(&conn, book.novel.id).unwrap().unwrap();
    assert!(b.favorite);
    assert_eq!(b.date_added, 500);
    assert_eq!(db::category_ids(&conn, b.id).unwrap(), vec![category]);
    assert_eq!(
        db::external_ids(&conn, b.id).unwrap(),
        vec![("details".to_string(), "openlibrary:OL1W:manual".to_string())]
    );
    let library: Vec<i64> = db::library(&conn, None).unwrap().iter().map(|l| l.novel.id).collect();
    assert_eq!(library, vec![b.id]);
}
