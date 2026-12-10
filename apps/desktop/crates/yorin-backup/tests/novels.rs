//! Novels in a backup (7701–7703, `ShioriExtras` 6): the golden fixture `novels_small.tachibk`, restore rules, and
//! that a library without novels writes the same bytes as before.
//!
//! The fixture comes from a small seeded library (`seeded()`); `YORIN_WRITE_FIXTURES=1 cargo test -p yorin-backup
//! --test novels` rewrites `novels_small.tachibk` and `novels_expected.json` from it.

mod common;

use common::{fixture_dir, sha256};
use serde_json::{json, Value};
use yorin_backup::*;
use yorin_db::rusqlite::{params, Connection};

const PLUGIN: i64 = 3_635_821_895_227_388_696; // lnreader|novelsexample
const LIGHT: i64 = 2_473_454_889_397_470_862; // lnreader|novels.example
const LOCAL: i64 = 7_561_669_353_597_394_509; // novel/local
const BOOK_URL: &str = "sha256:9f2b1c0d4e5a67788899aabbccddeeff00112233445566778899aabbccddeeff";

fn db() -> Connection {
    yorin_db::open_in_memory().unwrap()
}

fn count(conn: &Connection, sql: &str) -> i64 {
    conn.query_row(sql, [], |r| r.get(0)).unwrap()
}

fn context() -> ExportContext {
    ExportContext {
        source_names: vec![(5001, "Synthetic Manga".into())],
        novel_source_names: vec![
            (PLUGIN, "Novels Example".into()),
            (LIGHT, "Novels Example (light)".into()),
        ],
        ..Default::default()
    }
}

#[allow(clippy::too_many_arguments)]
fn novel(
    conn: &Connection,
    source: i64,
    url: &str,
    title: &str,
    kind: i64,
    added: i64,
    description: Option<&str>,
    sha: Option<&str>,
) -> i64 {
    conn.execute(
        "INSERT INTO novel (source_id, url, title, author, description, genre, status, cover_url, kind, favorite, \
         date_added, initialized, viewer_flags, file_path, file_sha256) \
         VALUES (?1, ?2, ?3, 'An Author', ?4, 'Fantasy, Slice of Life', 1, ?5, ?6, 1, ?7, 1, ?8, ?9, ?10)",
        params![
            source,
            url,
            title,
            description,
            if kind == 2 {
                Some("/Users/someone/Books/cover.png")
            } else {
                Some("https://novels.example/c.jpg")
            },
            kind,
            added,
            if kind == 1 { 3 } else { 0 },
            (kind == 2).then_some("/Users/someone/Books/book.epub"),
            sha,
        ],
    )
    .unwrap();
    conn.last_insert_rowid()
}

#[allow(clippy::too_many_arguments)]
fn chapter(
    conn: &Connection,
    novel: i64,
    url: &str,
    name: &str,
    number: f64,
    order: i64,
    read: bool,
    locator: Option<(&str, f64, i64)>,
) -> i64 {
    conn.execute(
        "INSERT INTO novel_chapter (novel_id, url, name, number, volume, source_order, date_upload, date_fetch, read, \
         locator, progress, last_read) VALUES (?1, ?2, ?3, ?4, ?5, ?6, 1700000000000, 1700000100000, ?7, ?8, ?9, ?10)",
        params![
            novel,
            url,
            name,
            number,
            if number >= 3.0 { 2.0 } else { -1.0 },
            order,
            read,
            locator.map(|l| l.0),
            locator.map_or(0.0, |l| l.1),
            locator.map_or(0, |l| l.2),
        ],
    )
    .unwrap();
    conn.last_insert_rowid()
}

/// The seeded library: a manga (so the manga part can be checked), a plugin web novel with read chapters and a
/// locator, a light novel with a track and categories, and a local book.
fn seeded() -> Connection {
    let mut conn = db();
    let mut manga = BackupManga::new(5001, "/manga/1");
    manga.title = "Synthetic Manga".into();
    manga.chapters.push(BackupChapter::new("/manga/1/c1", "Chapter 1"));
    let seed = Backup {
        manga: vec![manga],
        sources: vec![BackupSource::new("Synthetic Manga", 5001)],
        ..Default::default()
    };
    restore_at(&mut conn, &seed, &RestoreOptions::default(), 1_700_000_000_000).unwrap();

    conn.execute(
        "INSERT INTO novel_category (name, sort, flags) VALUES ('Reading', 0, 0), ('Light novels', 1, 4)",
        [],
    )
    .unwrap();

    let web = novel(
        &conn,
        PLUGIN,
        "/novel/the-quiet-tower/",
        "The Quiet Tower",
        0,
        1_700_000_000_000,
        Some("A tower."),
        None,
    );
    chapter(
        &conn,
        web,
        "/novel/the-quiet-tower/chapter-1/",
        "Chapter 1",
        1.0,
        0,
        true,
        None,
    );
    chapter(
        &conn,
        web,
        "/novel/the-quiet-tower/chapter-2/",
        "Chapter 2",
        2.0,
        1,
        true,
        None,
    );
    let c3 = chapter(
        &conn,
        web,
        "/novel/the-quiet-tower/chapter-3/",
        "Chapter 3",
        3.0,
        2,
        false,
        Some(("{\"v\":1,\"b\":12,\"o\":340}", 0.25, 1_700_000_500_000)),
    );
    chapter(
        &conn,
        web,
        "/novel/the-quiet-tower/chapter-4/",
        "Chapter 4",
        4.0,
        3,
        false,
        None,
    );
    conn.execute(
        "INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?1, 1700000500000, 600000)",
        [c3],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO novel_external_id (novel_id, provider, value) VALUES (?1, 'anilist', '100001')",
        [web],
    )
    .unwrap();

    let light = novel(
        &conn,
        LIGHT,
        "/novel/paper-lanterns/",
        "Paper Lanterns",
        1,
        1_700_000_100_000,
        None,
        None,
    );
    chapter(
        &conn,
        light,
        "/novel/paper-lanterns/vol-1/",
        "Volume 1",
        1.0,
        0,
        true,
        None,
    );
    conn.execute(
        "INSERT INTO novel_categories (novel_id, category_id) SELECT ?1, _id FROM novel_category",
        [light],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO novel_track (novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, \
         total_chapters, status, score, remote_url, start_date, finish_date, private) \
         VALUES (?1, 1, 20001, 7, 'Paper Lanterns', 1, 5, 1, 8, 'https://anilist.example/manga/20001', \
         1700000000000, 0, 0)",
        [light],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO novel_external_id (novel_id, provider, value) VALUES (?1, 'mal', '30002')",
        [light],
    )
    .unwrap();

    let book = novel(
        &conn,
        LOCAL,
        BOOK_URL,
        "A Short Book",
        2,
        1_700_000_200_000,
        None,
        Some(&BOOK_URL[7..]),
    );
    let b1 = chapter(
        &conn,
        book,
        "OEBPS/ch1.xhtml",
        "Chapter One",
        1.0,
        0,
        false,
        Some(("{\"v\":1,\"b\":2,\"o\":10}", 0.5, 1_700_000_600_000)),
    );
    conn.execute("UPDATE novel_chapter SET bookmark = 1 WHERE _id = ?1", [b1])
        .unwrap();
    chapter(&conn, book, "OEBPS/ch2.xhtml", "Chapter Two", 2.0, 1, false, None);

    conn.execute(
        "INSERT INTO novel_source_repo (url, name, kind, added_at, position) VALUES \
         ('https://novels.example/index.json', 'Example repo', 'lnreader', 1700000000000, 0)",
        [],
    )
    .unwrap();
    conn
}

fn seeded_backup() -> Backup {
    build_backup(&seeded(), &ExportOptions::default(), &context()).unwrap()
}

/// A readable summary of the novels part (the contract `novels_expected.json`, read by every platform).
fn summary(backup: &Backup) -> Value {
    let track = |t: &BackupTracking| {
        json!({
            "syncId": t.sync_id, "libraryId": t.library_id, "remoteId": t.media_id, "trackingUrl": t.tracking_url,
            "title": t.title, "lastChapterRead": t.last_chapter_read, "totalChapters": t.total_chapters,
            "score": t.score, "status": t.status, "startedReadingDate": t.started_date,
            "finishedReadingDate": t.finished_date, "private": t.is_private,
        })
    };
    let novels: Vec<Value> = backup
        .novels
        .iter()
        .map(|n| {
            json!({
                "source": n.source.to_string(), "url": n.url, "title": n.title, "author": n.author,
                "artist": n.artist, "description": n.description, "genres": n.genres, "status": n.status,
                "coverUrl": n.cover_url, "kind": n.kind, "dateAdded": n.date_added, "favorite": n.favorite,
                "categories": n.categories, "viewerFlags": n.viewer_flags,
                "chapters": n.chapters.iter().map(|c| json!({
                    "url": c.url, "name": c.name, "number": c.number, "volume": c.volume, "read": c.read,
                    "bookmark": c.bookmark, "locator": c.locator, "progress": c.progress,
                    "dateFetch": c.date_fetch, "dateUpload": c.date_upload, "lastRead": c.last_read,
                })).collect::<Vec<_>>(),
                "history": n.history.iter().map(|h| json!({
                    "url": h.url, "lastRead": h.last_read, "readDuration": h.read_duration,
                })).collect::<Vec<_>>(),
                "tracks": n.tracks.iter().map(track).collect::<Vec<_>>(),
                "externalIds": n.external_ids.iter().map(|x| json!({"provider": x.provider, "value": x.value})).collect::<Vec<_>>(),
            })
        })
        .collect();
    let extras = backup.extras.as_ref().unwrap();
    json!({
        "mangaOnlySha256": sha256(&backup.manga_protobuf()),
        "mangaCount": backup.manga.len(),
        "mangaTitles": backup.manga.iter().map(|m| m.title.clone()).collect::<Vec<_>>(),
        "novels": novels,
        "novelCategories": backup.novel_categories.iter().map(|c| json!({
            "name": c.name, "order": c.order, "id": c.id, "flags": c.flags,
        })).collect::<Vec<_>>(),
        "novelSources": backup.novel_sources.iter().map(|s| json!({"id": s.source_id.to_string(), "name": s.name})).collect::<Vec<_>>(),
        "extras": {
            "appId": extras.app_id, "formatVersion": extras.format_version,
            "novelRepos": extras.novel_repos.iter().map(|r| json!({"url": r.url, "name": r.name})).collect::<Vec<_>>(),
            "mediaSourceRepos": extras.media_source_repos.len(),
        },
    })
}

fn write_requested() -> bool {
    std::env::var_os("YORIN_WRITE_FIXTURES").is_some()
}

#[test]
fn fixture_is_the_seeded_library() {
    let backup = seeded_backup();
    let path = fixture_dir().join("novels_small.tachibk");
    let expected_path = fixture_dir().join("novels_expected.json");
    if write_requested() {
        std::fs::write(&path, backup.encode().unwrap()).unwrap();
        let mut text = serde_json::to_string_pretty(&json!({ "novels_small": summary(&backup) })).unwrap();
        text.push('\n');
        std::fs::write(&expected_path, text).unwrap();
    }
    let bytes = std::fs::read(&path).expect("novels_small.tachibk (YORIN_WRITE_FIXTURES=1 writes it)");
    // Gzip bytes differ between zlib builds: compare the protobuf.
    assert_eq!(decompress(&bytes).unwrap().as_ref(), backup.to_protobuf().as_slice());
}

#[test]
fn fixture_decodes_to_the_expected_json() {
    let decoded = decode(&std::fs::read(fixture_dir().join("novels_small.tachibk")).unwrap()).unwrap();
    let expected: Value =
        serde_json::from_str(&std::fs::read_to_string(fixture_dir().join("novels_expected.json")).unwrap()).unwrap();
    assert_eq!(summary(&decoded), expected["novels_small"]);
    // Re-encoding is byte-identical.
    let bytes = std::fs::read(fixture_dir().join("novels_small.tachibk")).unwrap();
    let raw = decompress(&bytes).unwrap();
    assert_eq!(decoded.to_protobuf(), raw.as_ref());
}

#[test]
fn the_manga_part_still_reads_the_mihon_way() {
    let raw = decompress(&std::fs::read(fixture_dir().join("novels_small.tachibk")).unwrap())
        .unwrap()
        .into_owned();
    let decoded = Backup::from_protobuf(&raw).unwrap();
    // Stock Mihon sees fields 1, 2 and 101 only; everything else is skipped.
    let mihon = Backup::from_protobuf(&decoded.manga_protobuf()).unwrap();
    assert_eq!(mihon.manga.len(), 1);
    assert_eq!(mihon.manga[0].title, "Synthetic Manga");
    assert_eq!(mihon.manga[0].chapters.len(), 1);
    assert_eq!(mihon.sources, vec![BackupSource::new("Synthetic Manga", 5001)]);
    assert!(mihon.novels.is_empty() && mihon.anime.is_empty());
    // The novel fields are the ones the plan says, and add no media fields.
    let fields = common::top_level_fields(&raw);
    assert_eq!(fields, vec![1, 101, 7700, 7701, 7702, 7703]);
}

#[test]
fn lean_export_and_what_never_travels() {
    let backup = seeded_backup();
    let web = &backup.novels[0];
    // Chapter 4 has no state: not written. Chapter 3 has a locator and a history row.
    assert_eq!(web.chapters.len(), 3);
    assert_eq!(web.chapters[2].locator.as_deref(), Some("{\"v\":1,\"b\":12,\"o\":340}"));
    assert_eq!(web.chapters[2].volume, "2");
    // No file path or local cover path anywhere.
    let book = &backup.novels[2];
    assert_eq!(book.kind, 2);
    assert_eq!(book.cover_url, None);
    let raw = backup.to_protobuf();
    assert!(!raw.windows(8).any(|w| w == b"book.epu"));
    // The full list option writes every chapter.
    let full = build_backup(
        &seeded(),
        &ExportOptions {
            full_chapter_lists: true,
            ..Default::default()
        },
        &context(),
    )
    .unwrap();
    assert_eq!(full.novels[0].chapters.len(), 4);
}

#[test]
fn without_novels_the_bytes_are_unchanged() {
    let conn = db();
    let backup = build_backup(&conn, &ExportOptions::default(), &ExportContext::default()).unwrap();
    assert!(backup.to_protobuf().is_empty());
    let off = build_backup(
        &seeded(),
        &ExportOptions {
            novels: false,
            ..Default::default()
        },
        &context(),
    )
    .unwrap();
    assert!(off.novels.is_empty() && off.extras.is_none());
    assert_eq!(off.to_protobuf(), off.manga_protobuf());
}

#[test]
fn restore_into_a_fresh_library_round_trips() {
    let backup = seeded_backup();
    let mut fresh = db();
    let summary = restore_at(&mut fresh, &backup, &RestoreOptions::default(), 1_800_000_000_000).unwrap();
    assert!(summary.errors.is_empty(), "{:?}", summary.errors);
    assert_eq!(
        (summary.novels, summary.novel_chapters_added, summary.novel_tracks),
        (3, 5, 1)
    );
    assert_eq!((summary.novel_categories_created, summary.novel_repos_added), (2, 1));
    // The book is back without its file, findable by its hash.
    assert_eq!(
        count(&fresh, "SELECT COUNT(*) FROM novel WHERE kind = 2 AND file_path IS NULL AND file_sha256 = '9f2b1c0d4e5a67788899aabbccddeeff00112233445566778899aabbccddeeff'"),
        1
    );
    let again = build_backup(&fresh, &ExportOptions::default(), &context()).unwrap();
    assert_eq!(again.novels, backup.novels);
    assert_eq!(again.novel_categories.len(), 2);
    assert_eq!(again.novel_sources, backup.novel_sources);
    assert_eq!(again.extras.unwrap().novel_repos, backup.extras.unwrap().novel_repos);
}

#[test]
fn restore_merges_by_the_rules() {
    let backup = seeded_backup();
    let mut conn = db();
    restore_at(&mut conn, &backup, &RestoreOptions::default(), 0).unwrap();

    // Local: chapter 1 unread-marked is OR-ed; chapter 3 has a later locator; a category is renamed in case.
    conn.execute("UPDATE novel_chapter SET read = 0 WHERE url LIKE '%chapter-1/'", [])
        .unwrap();
    conn.execute(
        "UPDATE novel_chapter SET locator = 'local', progress = 0.9, last_read = 1800000000000 WHERE url LIKE '%chapter-3/'",
        [],
    )
    .unwrap();
    conn.execute("UPDATE novel_category SET name = 'READING' WHERE name = 'Reading'", [])
        .unwrap();
    conn.execute("UPDATE novel_track SET last_chapter_read = 9 WHERE tracker_id = 1", [])
        .unwrap();
    conn.execute("INSERT INTO novel_source_repo (url, name, added_at, position) VALUES ('https://other.example/i.json', 'Other', 0, 1)", []).unwrap();

    let mut update = backup.clone();
    update.novels[0].chapters[0].read = true; // read OR
    update.novels[0].chapters[2].locator = Some("backup".into());
    update.novels[0].chapters[2].progress = 0.1;
    update.novels[0].chapters[2].last_read = 1_700_000_999_000; // older than the local one: local stays
    update.novels[1].tracks[0].last_chapter_read = 3.0;
    let summary = restore_at(&mut conn, &update, &RestoreOptions::default(), 0).unwrap();
    assert!(summary.errors.is_empty(), "{:?}", summary.errors);
    assert_eq!(
        (
            summary.novel_categories_created,
            summary.novel_repos_added,
            summary.novel_chapters_added
        ),
        (0, 0, 0)
    );

    let locator: (String, f64) = conn
        .query_row(
            "SELECT locator, progress FROM novel_chapter WHERE url LIKE '%chapter-3/'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap();
    assert_eq!(locator, ("local".into(), 0.9));
    assert_eq!(
        count(&conn, "SELECT read FROM novel_chapter WHERE url LIKE '%chapter-1/'"),
        1
    );
    assert_eq!(count(&conn, "SELECT COUNT(*) FROM novel_category"), 2);
    assert_eq!(count(&conn, "SELECT COUNT(*) FROM novel_source_repo"), 2);
    assert_eq!(count(&conn, "SELECT COUNT(*) FROM novel_track"), 1);
    assert_eq!(
        count(&conn, "SELECT CAST(last_chapter_read AS INTEGER) FROM novel_track"),
        3
    );

    // Now the backup's locator is later: it wins, together with its progress.
    update.novels[0].chapters[2].last_read = 1_900_000_000_000;
    restore_at(&mut conn, &update, &RestoreOptions::default(), 0).unwrap();
    let locator: (String, f64, i64) = conn
        .query_row(
            "SELECT locator, progress, last_read FROM novel_chapter WHERE url LIKE '%chapter-3/'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .unwrap();
    assert_eq!(locator, ("backup".into(), 0.1, 1_900_000_000_000));
    // History: the longest read time wins.
    assert_eq!(count(&conn, "SELECT read_duration_ms FROM novel_history"), 600_000);
}

#[test]
fn novels_option_off_leaves_them_out() {
    let mut conn = db();
    let summary = restore_at(
        &mut conn,
        &seeded_backup(),
        &RestoreOptions {
            novels: false,
            ..Default::default()
        },
        0,
    )
    .unwrap();
    assert_eq!(summary.novels, 0);
    assert_eq!(count(&conn, "SELECT COUNT(*) FROM novel"), 0);
    assert_eq!(count(&conn, "SELECT COUNT(*) FROM mangas"), 1);
}

fn annotations_fixture(name: &str) -> Value {
    let path = fixture_dir().join("../novels/annotations").join(name);
    serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
}

fn backup_annotation(v: &Value) -> BackupNovelAnnotation {
    BackupNovelAnnotation {
        chapter_url: v["chapterUrl"].as_str().unwrap().into(),
        locator: v["locator"].as_str().unwrap().into(),
        kind: v["kind"].as_i64().unwrap(),
        color: v["color"].as_i64().unwrap(),
        text: v["text"].as_str().unwrap().into(),
        note: v["note"].as_str().unwrap().into(),
        created_at: v["createdAt"].as_i64().unwrap(),
        updated_at: v["updatedAt"].as_i64().unwrap(),
    }
}

fn stored_annotations(conn: &Connection, novel_id: i64) -> Vec<BackupNovelAnnotation> {
    let mut stmt = conn
        .prepare(
            "SELECT chapter_url, locator, kind, color, text, note, created_at, updated_at FROM novel_annotation \
             WHERE novel_id = ?1 ORDER BY chapter_url, locator, kind",
        )
        .unwrap();
    stmt.query_map([novel_id], |r| {
        Ok(BackupNovelAnnotation {
            chapter_url: r.get(0)?,
            locator: r.get(1)?,
            kind: r.get(2)?,
            color: r.get(3)?,
            text: r.get(4)?,
            note: r.get(5)?,
            created_at: r.get(6)?,
            updated_at: r.get(7)?,
        })
    })
    .unwrap()
    .collect::<Result<_, _>>()
    .unwrap()
}

/// `contracts/fixtures/novels/annotations/merge-cases.json`, through `yorin_db::novel_annotations::restore`.
#[test]
fn annotation_merge_cases() {
    let fixture = annotations_fixture("merge-cases.json");
    for case in fixture["cases"].as_array().unwrap() {
        let name = case["name"].as_str().unwrap();
        let conn = db();
        let id = novel(&conn, PLUGIN, "/novel/quiet-tower", "The Quiet Tower", 0, 1, None, None);
        for v in case["local"].as_array().unwrap() {
            let a = backup_annotation(v);
            conn.execute(
                "INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, created_at, \
                 updated_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    id,
                    a.chapter_url,
                    a.locator,
                    a.kind,
                    a.color,
                    a.text,
                    a.note,
                    a.created_at,
                    a.updated_at
                ],
            )
            .unwrap();
        }
        let backup: Vec<_> = case["backup"]
            .as_array()
            .unwrap()
            .iter()
            .map(backup_annotation)
            .collect();
        let added = yorin_db::novel_annotations::restore(&conn, id, &backup).unwrap();
        assert_eq!(added as u64, case["added"].as_u64().unwrap(), "{name}");
        let expected: Vec<_> = case["expected"]
            .as_array()
            .unwrap()
            .iter()
            .map(backup_annotation)
            .collect();
        assert_eq!(stored_annotations(&conn, id), expected, "{name}");
    }
}

/// Annotations travel in `BackupNovel.19` and come back through a full export and restore.
#[test]
fn annotations_round_trip_through_a_backup() {
    let fixture = annotations_fixture("backup-cases.json");
    let wanted: Vec<_> = fixture["novel"]["annotations"]
        .as_array()
        .unwrap()
        .iter()
        .map(backup_annotation)
        .collect();
    let conn = db();
    let id = novel(&conn, PLUGIN, "/novel/quiet-tower", "The Quiet Tower", 0, 1, None, None);
    assert_eq!(yorin_db::novel_annotations::restore(&conn, id, &wanted).unwrap(), 2);
    let backup = build_backup(&conn, &ExportOptions::default(), &context()).unwrap();
    let entry = backup.novels.iter().find(|n| n.url == "/novel/quiet-tower").unwrap();
    assert_eq!(entry.annotations, wanted);
    let decoded = decode(&backup.encode().unwrap()).unwrap();
    assert_eq!(decoded.novels, backup.novels);
    let mut fresh = db();
    let summary = restore_at(&mut fresh, &decoded, &RestoreOptions::default(), 1_800_000_000_000).unwrap();
    assert!(summary.errors.is_empty(), "{:?}", summary.errors);
    let restored: i64 = fresh
        .query_row("SELECT _id FROM novel WHERE url = '/novel/quiet-tower'", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(stored_annotations(&fresh, restored), wanted);
}
