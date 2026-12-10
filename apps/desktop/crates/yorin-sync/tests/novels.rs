//! Novels sync (`docs/media-sync.md`, "Novels"): the file, the engine through `novels/<installID>.json.gz`, and
//! the merge rules (`merge_novels`): per-field last writer wins, the locator with the device behind it, read
//! beating unread on a tie, categories by `sync_uuid`, trackers per field, tombstones.

mod common;

use common::{TempFolder, TestDevice};
use yorin_db::rusqlite::params;
use yorin_sync::media_model::{MediaSyncTrack, MediaSyncTrackLink};
use yorin_sync::model::{Stamped, SyncCategory, SyncLibraryState, SyncPositionDevice};
use yorin_sync::novel_model::{
    NovelLocator, NovelSyncChapter, NovelSyncChapterInfo, NovelSyncEntry, NovelSyncKey, NovelSyncSnapshot,
};
use yorin_sync::{merge, FileError, NovelSyncFile};

const SOURCE: i64 = 3_635_821_895_227_388_696;
const URL: &str = "/novel/the-quiet-tower/";

fn device(id: &str, name: &str) -> SyncPositionDevice {
    SyncPositionDevice {
        id: id.into(),
        name: name.into(),
    }
}

fn entry() -> NovelSyncEntry {
    NovelSyncEntry::new(NovelSyncKey {
        source: SOURCE,
        url: URL.into(),
    })
}

fn chapter_with(url: &str, locator: &str, progress: f64, at: i64, by: SyncPositionDevice) -> NovelSyncChapter {
    let mut c = NovelSyncChapter::new(url);
    c.locator = Stamped::new(
        NovelLocator {
            locator: locator.into(),
            progress,
        },
        at,
    );
    c.locator_device = Some(by);
    c
}

fn snapshot(entries: Vec<NovelSyncEntry>) -> NovelSyncSnapshot {
    NovelSyncSnapshot {
        categories: Vec::new(),
        novels: entries,
    }
}

const DOC_FILE: &str = r#"{"at":1764500000000,"d":{"b":"Yorin","id":"IPAD","m":"iPad","n":"iPad","v":"1.60"},"fv":1,"mr":1,"s":{"c":[{"f":[0,0],"id":"cat-1","n":["Reading",1764],"o":[0,0],"x":[false,0]}],"n":[{"c":[["cat-1"],1764],"ch":[{"h":1764,"ht":600000,"i":{"d":0,"n":"Chapter 48","no":48,"vo":"Volume 2"},"ld":{"i":"IPAD","n":"iPad"},"lo":[{"l":"loc-48","p":0.4213},1764],"r":[false,1764],"u":"/novel/the-quiet-tower/chapter-48/"}],"ids":{"anilist":"100001"},"l":[{"a":1764400000000,"f":true},1764400000000],"s":3635821895227388696,"t":"The Quiet Tower","th":"https://novels.example/c.jpg","tr":[{"d":[[1764,0],1764],"id":7702,"l":[{"n":0,"p":false,"r":12345,"t":"Quiet","u":"https://hardcover.example/b/1"},1764],"p":[48,1764],"s":[1,1764],"sc":[8,1764],"x":[false,1764]}],"u":"/novel/the-quiet-tower/"}]}}"#;

#[test]
fn the_documented_file_reads_and_reencodes() {
    let file = NovelSyncFile::decode(DOC_FILE.as_bytes()).unwrap();
    assert_eq!(file.device.name, "iPad");
    let novel = &file.snapshot.novels[0];
    assert_eq!(novel.key.source, SOURCE);
    assert_eq!(novel.external_ids["anilist"], "100001");
    assert_eq!(novel.tracks[0].tracker_id, 7702);
    let chapter = &novel.chapters[0];
    assert_eq!(chapter.info.as_ref().unwrap().volume, "Volume 2");
    assert_eq!(chapter.locator.value.progress, 0.4213);
    assert_eq!(chapter.locator_device.as_ref().unwrap().name, "iPad");
    assert_eq!(chapter.read_ms, 600_000);
    assert_eq!(String::from_utf8(file.json()).unwrap(), DOC_FILE);
    let gz = file.encoded();
    assert_eq!(&gz[..2], &[0x1F, 0x8B]);
    assert_eq!(NovelSyncFile::decode(&gz).unwrap(), file);
}

#[test]
fn a_newer_novels_format_is_refused() {
    let json = br#"{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"n":[]}}"#;
    assert_eq!(
        NovelSyncFile::decode(json).unwrap_err(),
        FileError::NewerFormat {
            device: "Mac".into(),
            format: 9
        }
    );
}

#[test]
fn the_locator_is_last_writer_wins_with_its_device() {
    let mut a = entry();
    a.chapters
        .push(chapter_with("/c/1", "far", 0.9, 2000, device("P", "iPhone")));
    let mut b = entry();
    // Later and lower: reading the chapter again from the start lowers it everywhere.
    b.chapters
        .push(chapter_with("/c/1", "start", 0.0, 3000, device("T", "iPad")));
    let (sa, sb) = (snapshot(vec![a]), snapshot(vec![b]));
    let merged = merge::merge_novels(&[&sa, &sb]).snapshot;
    let chapter = &merged.novels[0].chapters[0];
    assert_eq!(chapter.locator.value.locator, "start");
    assert_eq!(chapter.locator_device.as_ref().unwrap().id, "T");
    // The order of the snapshots does not matter, and merging a result again changes nothing.
    assert_eq!(merge::merge_novels(&[&sb, &sa]).snapshot, merged);
    assert_eq!(merge::merge_novels(&[&merged]).snapshot, merged);
}

#[test]
fn read_beats_unread_on_a_tie_and_a_later_unread_wins() {
    let mut a = entry();
    let mut c = NovelSyncChapter::new("/c/1");
    c.read = Stamped::new(true, 1000);
    a.chapters.push(c);
    let mut b = entry();
    let mut c = NovelSyncChapter::new("/c/1");
    c.read = Stamped::new(false, 1000);
    b.chapters.push(c);
    let mut later = entry();
    let mut c = NovelSyncChapter::new("/c/1");
    c.read = Stamped::new(false, 2000);
    later.chapters.push(c);
    let (sa, sb, sl) = (snapshot(vec![a]), snapshot(vec![b]), snapshot(vec![later]));
    assert!(
        merge::merge_novels(&[&sa, &sb]).snapshot.novels[0].chapters[0]
            .read
            .value
    );
    assert!(
        merge::merge_novels(&[&sb, &sa]).snapshot.novels[0].chapters[0]
            .read
            .value
    );
    assert!(
        !merge::merge_novels(&[&sa, &sl]).snapshot.novels[0].chapters[0]
            .read
            .value
    );
}

#[test]
fn library_tombstones_ids_history_and_categories() {
    let mut a = entry();
    a.title = "A".into();
    a.library = Stamped::new(
        SyncLibraryState {
            favorite: true,
            date_added: 10,
        },
        1000,
    );
    a.external_ids.insert("anilist".into(), "1".into());
    a.categories = Stamped::new(vec!["c-a".into()], 1000);
    let mut ch = NovelSyncChapter::new("/c/1");
    ch.last_read = 500;
    ch.read_ms = 100;
    a.chapters.push(ch);
    let mut b = entry();
    b.title = "B".into();
    b.library = Stamped::new(
        SyncLibraryState {
            favorite: false,
            date_added: 10,
        },
        2000,
    );
    b.external_ids.insert("mal".into(), "2".into());
    b.categories = Stamped::new(vec!["c-b".into()], 1500);
    let mut ch = NovelSyncChapter::new("/c/1");
    ch.last_read = 900;
    ch.read_ms = 50;
    ch.history_cleared = 950;
    b.chapters.push(ch);
    let mut sa = snapshot(vec![a]);
    let mut sb = snapshot(vec![b]);
    // The same category made on two devices under one name is one.
    sa.categories
        .push(SyncCategory::new("c-a", Stamped::new("Reading".into(), 10)));
    sb.categories
        .push(SyncCategory::new("c-b", Stamped::new("reading ".into(), 20)));
    let result = merge::merge_novels(&[&sa, &sb]);
    let novel = &result.snapshot.novels[0];
    assert!(!novel.library.value.favorite, "the newer tombstone wins");
    assert_eq!(novel.external_ids.len(), 2, "external ids are a union");
    assert_eq!(result.snapshot.categories.len(), 1);
    assert_eq!(result.category_aliases["c-b"], "c-a");
    assert_eq!(novel.categories.value, ["c-a"]);
    let chapter = &novel.chapters[0];
    assert_eq!(
        (chapter.last_read, chapter.read_ms, chapter.history_cleared),
        (900, 100, 950)
    );
    assert!(!chapter.has_history(), "cleared after the last read");
}

#[test]
fn trackers_merge_per_field() {
    let link = |title: &str| MediaSyncTrackLink {
        remote_id: 1,
        library_id: None,
        title: title.into(),
        url: String::new(),
        total_episodes: 0,
        is_private: false,
    };
    let track = |status: (i64, i64), progress: (f64, i64), deleted: (bool, i64)| MediaSyncTrack {
        tracker_id: 7702,
        link: Stamped::new(link("T"), 100),
        status: Stamped::new(status.0, status.1),
        score: Stamped::unset(0.0),
        progress: Stamped::new(progress.0, progress.1),
        dates: Stamped::unset(vec![0, 0]),
        deleted: Stamped::new(deleted.0, deleted.1),
    };
    let mut a = entry();
    a.tracks.push(track((1, 300), (10.0, 100), (false, 0)));
    let mut b = entry();
    b.tracks.push(track((2, 200), (20.0, 400), (false, 0)));
    let (sa, sb) = (snapshot(vec![a.clone()]), snapshot(vec![b]));
    let merged = merge::merge_novels(&[&sa, &sb]).snapshot;
    let t = &merged.novels[0].tracks[0];
    assert_eq!((t.status.value, t.progress.value), (1, 20.0));
    // A tombstone newer than the link removes it.
    let mut gone = entry();
    gone.tracks.push(track((0, 0), (0.0, 0), (true, 500)));
    let sg = snapshot(vec![gone]);
    assert!(
        merge::merge_novels(&[&sa, &sg]).snapshot.novels[0].tracks[0]
            .deleted
            .value
    );
}

fn add_novel(d: &TestDevice, url: &str, chapters: i64, favorite: bool) -> i64 {
    d.exec(
        "INSERT INTO novel (source_id, url, title, kind) VALUES (?, ?, ?, 1)",
        params![SOURCE, url, format!("Novel {url}")],
    );
    let id = d.conn.last_insert_rowid();
    for n in 1..=chapters {
        d.exec(
            "INSERT INTO novel_chapter (novel_id, url, name, number, source_order) VALUES (?, ?, ?, ?, ?)",
            params![id, format!("{url}c/{n}"), format!("Chapter {n}"), n as f64, n - 1],
        );
    }
    if favorite {
        d.exec("UPDATE novel SET favorite = 1, date_added = 1000 WHERE _id = ?", [id]);
    }
    id
}

fn read_to(d: &TestDevice, chapter_url: &str, locator: &str, progress: f64, at: i64) {
    let id: i64 = d.q("SELECT _id FROM novel_chapter WHERE url = ?", [chapter_url]);
    d.exec(
        "UPDATE novel_chapter SET locator = ?, progress = ?, last_read = ? WHERE _id = ?",
        params![locator, progress, at, id],
    );
    d.exec(
        "INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?, ?, 60000) \
         ON CONFLICT(chapter_id) DO UPDATE SET last_read = excluded.last_read",
        params![id, at],
    );
}

fn sync_novels(to: &mut TestDevice, others: &[&TestDevice]) -> yorin_sync::NovelSyncApplyReport {
    let snapshots: Vec<_> = others
        .iter()
        .map(|o| yorin_sync::novel_snapshot(&o.conn, Some(&o.position())).unwrap())
        .collect();
    let refs: Vec<_> = snapshots.iter().collect();
    let me = to.position();
    yorin_sync::apply_novels(&mut to.conn, &refs, Some(&me)).unwrap().0
}

#[test]
fn library_and_reading_state_reach_another_device() {
    let phone = TestDevice::new("P", "iPhone");
    let mut mac = TestDevice::new("M", "Mac");
    phone.at(1000);
    let id = add_novel(&phone, URL, 3, true);
    phone.exec(
        "INSERT INTO novel_external_id (novel_id, provider, value) VALUES (?, 'anilist', '100001')",
        [id],
    );
    phone.exec("INSERT INTO novel_category (name, sort) VALUES ('Reading', 0)", []);
    phone.exec(
        "INSERT INTO novel_categories (novel_id, category_id) SELECT ?, _id FROM novel_category",
        [id],
    );
    phone.at(2000);
    phone.exec(
        "UPDATE novel_chapter SET read = 1 WHERE url = '/novel/the-quiet-tower/c/1'",
        [],
    );
    read_to(&phone, "/novel/the-quiet-tower/c/2", "{\"o\":42}", 0.4213, 2000);
    let report = sync_novels(&mut mac, &[&phone]);
    assert_eq!(report.novels_added, 1);
    let mac_id: i64 = mac.q("SELECT _id FROM novel WHERE url = ?", [URL]);
    assert!(mac.q::<bool>("SELECT favorite FROM novel WHERE _id = ?", [mac_id]));
    assert_eq!(mac.q::<i64>("SELECT kind FROM novel WHERE _id = ?", [mac_id]), 1);
    assert_eq!(
        mac.q::<String>("SELECT value FROM novel_external_id WHERE provider = 'anilist'", []),
        "100001"
    );
    assert_eq!(mac.q::<String>("SELECT name FROM novel_category", []), "Reading");
    assert_eq!(mac.q::<i64>("SELECT COUNT(*) FROM novel_categories", []), 1);
    assert!(mac.q::<bool>(
        "SELECT read FROM novel_chapter WHERE url = '/novel/the-quiet-tower/c/1'",
        []
    ));
    assert_eq!(
        mac.q::<String>(
            "SELECT locator FROM novel_chapter WHERE url = '/novel/the-quiet-tower/c/2'",
            []
        ),
        "{\"o\":42}"
    );
    assert_eq!(mac.q::<i64>("SELECT COUNT(*) FROM novel_history", []), 1);
    let hint = yorin_sync::novel_position_hint(&mac.conn, mac_id, "M")
        .unwrap()
        .unwrap();
    assert_eq!(hint.label, "Continue on iPhone · Ch. 2");
    assert_eq!(hint.position, 421);
    assert_eq!(hint.device_id, "P");
    // On the phone itself the position is its own.
    assert!(yorin_sync::novel_position_hint(&phone.conn, id, "P").unwrap().is_none());
}

#[test]
fn a_later_lower_locator_wins_on_the_other_device() {
    let mut phone = TestDevice::new("P", "iPhone");
    let mut mac = TestDevice::new("M", "Mac");
    phone.at(1000);
    add_novel(&phone, URL, 2, true);
    sync_novels(&mut mac, &[&phone]);
    phone.at(2000);
    read_to(&phone, "/novel/the-quiet-tower/c/1", "far", 0.9, 2000);
    sync_novels(&mut mac, &[&phone]);
    mac.at(3000);
    read_to(&mac, "/novel/the-quiet-tower/c/1", "start", 0.0, 3000);
    sync_novels(&mut phone, &[&mac]);
    assert_eq!(
        phone.q::<String>(
            "SELECT locator FROM novel_chapter WHERE url = '/novel/the-quiet-tower/c/1'",
            []
        ),
        "start"
    );
    let id: i64 = phone.q("SELECT _id FROM novel", []);
    let hint = yorin_sync::novel_position_hint(&phone.conn, id, "P").unwrap();
    // Progress 0 with a locator is still a position set on the iPad.
    assert_eq!(hint.unwrap().device_name, "Mac");
}

#[test]
fn removing_from_the_library_travels_and_a_local_book_keeps_its_hash() {
    let phone = TestDevice::new("P", "iPhone");
    let mut mac = TestDevice::new("M", "Mac");
    phone.at(1000);
    let book_url = "sha256:00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff";
    phone.exec(
        "INSERT INTO novel (source_id, url, title, kind, favorite, date_added, file_path, file_sha256) \
         VALUES (7561669353597394509, ?, 'A Book', 2, 1, 1000, '/Users/x/book.epub', ?)",
        params![book_url, &book_url[7..]],
    );
    sync_novels(&mut mac, &[&phone]);
    assert_eq!(
        mac.q::<Option<String>>("SELECT file_path FROM novel", []),
        None,
        "the file never syncs"
    );
    assert_eq!(mac.q::<String>("SELECT file_sha256 FROM novel", []), &book_url[7..]);
    phone.at(2000);
    phone.exec("UPDATE novel SET favorite = 0", []);
    let report = sync_novels(&mut mac, &[&phone]);
    assert_eq!(report.novels_changed, 1);
    assert!(!mac.q::<bool>("SELECT favorite FROM novel", []));
}

#[test]
fn installs_exchange_novels_through_their_own_files() {
    let folder = TempFolder::new();
    let mut phone = TestDevice::new("AAA", "iPhone");
    let mut mac = TestDevice::new("BBB", "Mac");
    add_novel(&phone, URL, 2, true);
    phone.at(5000);
    read_to(&phone, "/novel/the-quiet-tower/c/1", "{\"o\":1}", 0.3, 5000);
    assert!(phone.run(&folder, 10_000).wrote_novels);
    let second = mac.run(&folder, 10_000);
    assert_eq!(second.novels.novels_added, 1);
    assert!(second.wrote_novels);
    assert!(second.changed_local);
    let mut files: Vec<_> = std::fs::read_dir(folder.novels())
        .unwrap()
        .map(|e| e.unwrap().file_name().into_string().unwrap())
        .collect();
    files.sort();
    assert_eq!(files, ["AAA.json.gz", "BBB.json.gz"]);
    // Nothing changed: no rewrite until the heartbeat.
    assert!(!mac.run(&folder, 10_000 + 60_000).wrote_novels);
    assert!(mac.run(&folder, 10_000 + 7 * 3600 * 1000).wrote_novels);
    // The manga file never holds a novel.
    let raw = std::fs::read_to_string(folder.devices().join("BBB.json")).unwrap();
    assert!(!raw.contains("quiet-tower"));
}

#[test]
fn a_device_without_novels_writes_no_novels_file_and_older_folders_still_read() {
    let folder = TempFolder::new();
    let mut mac = TestDevice::new("AAA", "Mac");
    mac.add_show("/show", 1, true);
    let report = mac.run(&folder, 1000);
    assert!(!report.wrote_novels);
    assert!(!folder.novels().exists());
    assert!(report.wrote_media, "media is unaffected");
    assert!(report.errors.is_empty());
}

#[test]
fn newer_novel_formats_are_skipped_with_a_reason() {
    let json = br#"{"fv":9,"mr":9,"d":{"id":"Z","n":"Mac","b":"Yorin","m":"","v":""},"at":1,"s":{"c":[],"n":[]}}"#;
    let folder = TempFolder::new();
    std::fs::create_dir_all(folder.novels()).unwrap();
    std::fs::write(folder.novels().join("Z.json.gz"), json).unwrap();
    let mut mac = TestDevice::new("AAA", "Mac");
    let report = mac.run(&folder, 1000);
    assert_eq!(report.skipped_newer.len(), 1);
    assert!(report.skipped_newer[0].starts_with("novels/Z.json.gz: Mac uses a newer sync format"));
}

#[test]
fn chapter_details_create_missing_chapters() {
    let mut other = entry();
    other.title = "Remote".into();
    other.library = Stamped::new(
        SyncLibraryState {
            favorite: true,
            date_added: 5,
        },
        100,
    );
    let mut ch = chapter_with("/c/9", "loc", 0.5, 100, device("P", "iPhone"));
    ch.info = Some(NovelSyncChapterInfo {
        name: "Chapter 9".into(),
        number: 9.0,
        volume: "Volume 2".into(),
        date_upload: 7,
    });
    other.chapters.push(ch);
    let remote = snapshot(vec![other]);
    let mut mac = TestDevice::new("M", "Mac");
    let me = mac.position();
    let (report, published) = yorin_sync::apply_novels(&mut mac.conn, &[&remote], Some(&me)).unwrap();
    assert_eq!((report.novels_added, report.chapters_changed), (1, 1));
    assert_eq!(mac.q::<f64>("SELECT volume FROM novel_chapter", []), 2.0);
    assert_eq!(mac.q::<String>("SELECT name FROM novel_chapter", []), "Chapter 9");
    assert_eq!(published.novels[0].chapters[0].locator.value.locator, "loc");
    // Applying again changes nothing.
    let (again, _) = yorin_sync::apply_novels(&mut mac.conn, &[&remote], Some(&me)).unwrap();
    assert_eq!(again.total(), 0);
}
