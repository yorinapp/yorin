//! Cloud sync against a scripted server that keeps rows like `sync_push` / `sync_pull` do (merge rule, revs,
//! paging), with the desktop database in memory.

// The guards are dropped (`drop(s)`) before every await; the lint can't see explicit drops.
#![allow(clippy::await_holding_lock)]

use std::sync::{Arc, Mutex};

use serde_json::{json, Value};
use yorin_account::{
    engine::{self, PUSH_BATCH},
    http::{BoxFuture, HttpRequest, HttpResponse, MockHttp},
    merge::{incoming_wins, Table},
    setup::PlanRow,
    setup_sync::{self, SetupDevice, SetupLocal},
    store, time, Client,
};
use yorin_db::rusqlite::{params, Connection};

#[derive(Clone, Debug)]
struct ServerRow {
    table: Table,
    wire: Value,
    key: String,
    updated_at: i64,
    rev: i64,
}

#[derive(Default)]
struct Server {
    rows: Vec<ServerRow>,
    rev: i64,
    /// Rows per pull page (all tables together).
    page: usize,
    pushes: Vec<usize>,
    pulls: Vec<i64>,
    /// The `setup_items` migration is live: pulls carry `setup`, `setup_pull` exists.
    setup: bool,
    setup_pulls: usize,
    /// The server's clock (0: the constant `NOW`).
    clock: i64,
}

fn key_of(table: Table, w: &Value) -> String {
    match table {
        Table::Library => w["item_key"].as_str().unwrap().to_string(),
        Table::Progress => format!(
            "{}\n{}",
            w["item_key"].as_str().unwrap(),
            w["unit_key"].as_str().unwrap()
        ),
        Table::Categories => w["category_key"].as_str().unwrap().to_string(),
        Table::Setup => w["setup_key"].as_str().unwrap().to_string(),
    }
}

impl Server {
    fn put(&mut self, table: Table, wire: Value) {
        let key = key_of(table, &wire);
        let at = time::parse_iso(wire["updated_at"].as_str().unwrap()).unwrap();
        let existing = self.rows.iter().position(|r| r.table == table && r.key == key);
        let wins = incoming_wins(
            table,
            existing.map(|i| (self.rows[i].updated_at, &self.rows[i].wire["data"])),
            at,
            &wire["data"],
            false,
        ) || existing.is_none();
        if !wins {
            return;
        }
        self.rev += 1;
        let row = ServerRow {
            table,
            wire,
            key,
            updated_at: at,
            rev: self.rev,
        };
        match existing {
            Some(i) => self.rows[i] = row,
            None => self.rows.push(row),
        }
    }

    fn handle(&mut self, req: &HttpRequest) -> HttpResponse {
        assert_eq!(req.header_value("Authorization"), Some("Bearer tok"));
        let body = req.body_json();
        if req.url.ends_with("/rpc/sync_push") {
            let changes = &body["p_changes"];
            let mut n = 0;
            for table in Table::ALL {
                for w in changes[table.name()].as_array().unwrap() {
                    self.put(table, w.clone());
                    n += 1;
                }
            }
            for w in changes["setup"].as_array().into_iter().flatten() {
                self.put(Table::Setup, w.clone());
                n += 1;
            }
            assert!(n <= PUSH_BATCH, "a push of {n} rows");
            self.pushes.push(n);
            return HttpResponse::json(200, &json!(n));
        }
        if req.url.ends_with("/rpc/sync_pull") || req.url.ends_with("/rpc/setup_pull") {
            let only_setup = req.url.ends_with("/rpc/setup_pull");
            let cursor = body["p_cursor"].as_i64().unwrap();
            if only_setup {
                assert!(self.setup, "setup_pull on a server without it");
                self.setup_pulls += 1;
            } else {
                self.pulls.push(cursor);
            }
            let mut after: Vec<&ServerRow> = self
                .rows
                .iter()
                .filter(|r| {
                    r.rev > cursor
                        && (self.setup || r.table != Table::Setup)
                        && (!only_setup || r.table == Table::Setup)
                })
                .collect();
            after.sort_by_key(|r| r.rev);
            let page = self.page.max(1);
            let more = after.len() > page;
            after.truncate(page);
            let mut out = json!({ "library": [], "progress": [], "categories": [], "more": more,
                                  "server_time": time::iso(if self.clock == 0 { 1_000_000_000_000 } else { self.clock }) });
            if self.setup {
                out["setup"] = json!([]);
            }
            let mut top = cursor;
            for r in after {
                let mut w = r.wire.clone();
                w["rev"] = json!(r.rev);
                out[r.table.name()].as_array_mut().unwrap().push(w);
                top = top.max(r.rev);
            }
            out["cursor"] = json!(top);
            return HttpResponse::json(200, &out);
        }
        panic!("unexpected {}", req.url)
    }
}

fn setup(page: usize) -> (Client, Arc<Mutex<Server>>, Arc<MockHttp>) {
    let server = Arc::new(Mutex::new(Server {
        page,
        ..Default::default()
    }));
    let s = server.clone();
    let http = Arc::new(MockHttp::new(move |req| s.lock().unwrap().handle(req)));
    (
        Client::with_project(http.clone(), "https://x.supabase.co", "pk"),
        server,
        http,
    )
}

fn db() -> Arc<Mutex<Connection>> {
    let conn = yorin_db::open_in_memory().unwrap();
    conn.execute("UPDATE sync_flags SET clock = ?", [999_999_000_000i64])
        .unwrap();
    Arc::new(Mutex::new(conn))
}

/// Server clock = device clock (the test server answers 1_000_000_000_000 and `now` says the same).
const NOW: i64 = 1_000_000_000_000;
fn now() -> i64 {
    NOW
}

fn add_manga(conn: &Connection) -> i64 {
    conn.execute(
        "INSERT INTO mangas(source, url, title, status, thumbnail_url, favorite, initialized, viewer, hideTitle, chapter_flags, date_added) \
         VALUES (2, '/m', 'Berserk', 1, 'https://c/b.jpg', 1, 1, 0, 0, 0, 5)",
        [],
    )
    .unwrap();
    let id = conn.last_insert_rowid();
    for (i, read) in [(1, true), (2, false)] {
        conn.execute(
            "INSERT INTO chapters(manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, source_order, date_fetch, date_upload) \
             VALUES (?, ?, ?, ?, 0, ?, 0, ?, ?, 0, 0)",
            params![id, format!("/m/{i}"), format!("Chapter {i}"), read, if read { 20 } else { 0 }, i as f64, 10 - i],
        )
        .unwrap();
    }
    conn.execute(
        "INSERT INTO categories(name, sort, flags, manga_order) VALUES ('Reading', 1, 0, '')",
        [],
    )
    .unwrap();
    let cat = conn.last_insert_rowid();
    conn.execute(
        "INSERT INTO mangas_categories(manga_id, category_id) VALUES (?, ?)",
        params![id, cat],
    )
    .unwrap();
    id
}

fn add_anime(conn: &Connection) -> i64 {
    conn.execute(
        "INSERT INTO media(kind, source_id, url, title, favorite, date_added) VALUES (0, 7, '/a', 'Frieren', 1, 9)",
        [],
    )
    .unwrap();
    let id = conn.last_insert_rowid();
    // Sub and dub of episode 1 share a key; episode 2 is half watched.
    for (url, number, seen, pos) in [
        ("/a/1-sub", 1.0, true, 0),
        ("/a/1-dub", 1.0, false, 0),
        ("/a/2", 2.0, false, 600_000),
    ] {
        conn.execute(
            "INSERT INTO media_episode(media_id, url, name, episode_number, season_number, seen, position_ms, duration_ms) \
             VALUES (?, ?, 'Ep', ?, -1, ?, ?, 1400000)",
            params![id, url, number, seen, pos],
        )
        .unwrap();
    }
    conn.execute(
        "INSERT INTO media_external_id(media_id, provider, value) VALUES (?, 'anilist', '154587')",
        [id],
    )
    .unwrap();
    id
}

#[tokio::test]
async fn first_sign_in_pushes_everything_with_contract_keys() {
    let (client, server, _) = setup(1000);
    let db = db();
    add_manga(&db.lock().unwrap());
    add_anime(&db.lock().unwrap());
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    let s = server.lock().unwrap();
    let keys: Vec<(Table, String)> = s.rows.iter().map(|r| (r.table, r.key.clone())).collect();
    for want in [
        (Table::Library, "manga:2:/m".to_string()),
        (Table::Library, "media:7:/a".into()),
        (Table::Progress, "manga:2:/m\nch:/m/1".into()),
        (Table::Progress, "media:7:/a\nep:1:1".into()),
        (Table::Progress, "media:7:/a\nep:1:2".into()),
        (Table::Categories, "manga:reading".into()),
    ] {
        assert!(keys.contains(&want), "missing {want:?} in {keys:?}");
    }
    // The unread chapter is not a row.
    assert!(!keys.iter().any(|(_, k)| k.ends_with("ch:/m/2")));
    assert_eq!(report.pushed as usize, s.rows.len());
    let lib = s.rows.iter().find(|r| r.key == "manga:2:/m").unwrap();
    assert_eq!(lib.wire["kind"], "manga");
    assert_eq!(lib.wire["data"]["categories"], json!(["manga:reading"]));
    assert_eq!(lib.wire["data"]["source_id"], "2");
    let anime = s.rows.iter().find(|r| r.key == "media:7:/a").unwrap();
    assert_eq!(
        (
            anime.wire["kind"].as_str(),
            anime.wire["data"]["external_ids"]["anilist"].as_str()
        ),
        (Some("anime"), Some("154587"))
    );
    let ep1 = s.rows.iter().find(|r| r.key == "media:7:/a\nep:1:1").unwrap();
    assert_eq!(ep1.wire["data"]["watched"], true);
    let ep2 = s.rows.iter().find(|r| r.key == "media:7:/a\nep:1:2").unwrap();
    assert_eq!(ep2.wire["data"]["position_ms"], 600_000);
    // Stamped rows carry the trigger time; the cursor moved to the end.
    assert_eq!(ep2.updated_at, 999_999_000_000);
    drop(s);

    // A second sync has nothing to push.
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(again.pushed, 0);
    assert_eq!(again.applied, 0);
    assert_eq!(store::counts(&db.lock().unwrap()).unwrap().library, 2);
}

#[tokio::test]
async fn newer_cloud_rows_apply_and_older_ones_lose() {
    let (client, server, _) = setup(1000);
    let db = db();
    let manga = add_manga(&db.lock().unwrap());
    let anime = add_anime(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    {
        let mut s = server.lock().unwrap();
        let later = time::iso(999_999_500_000);
        let earlier = time::iso(999_000_000_000);
        // Another device read chapter 2, watched episode 2 and dropped the manga from a category;
        // an offline device's older un-watch of episode 1 must lose.
        s.put(Table::Progress, json!({ "item_key": "manga:2:/m", "unit_key": "ch:/m/2", "data": { "read": true, "last_page": 18 }, "updated_at": later, "deleted": false }));
        s.put(Table::Progress, json!({ "item_key": "media:7:/a", "unit_key": "ep:1:2", "data": { "watched": true, "position_ms": 1400000, "duration_ms": 1400000 }, "updated_at": later, "deleted": false }));
        s.put(Table::Progress, json!({ "item_key": "media:7:/a", "unit_key": "ep:1:1", "data": { "watched": false, "position_ms": 0 }, "updated_at": earlier, "deleted": false }));
        s.put(Table::Library, json!({ "item_key": "manga:2:/m", "kind": "manga", "data": { "title": "Berserk", "favorite": true, "categories": [], "extra": 1 }, "updated_at": later, "deleted": false }));
        // A title only the cloud has, in a category only the cloud has.
        s.put(Table::Categories, json!({ "category_key": "anime:airing", "data": { "name": "Airing", "order": 3, "kind": "anime" }, "updated_at": later, "deleted": false }));
        s.put(Table::Library, json!({ "item_key": "media:8:/x", "kind": "tv", "data": { "title": "Severance", "favorite": true, "categories": ["anime:airing"], "external_ids": { "imdb": "tt11280740" } }, "updated_at": later, "deleted": false }));
    }
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert!(report.applied >= 4, "{report:?}");
    let conn = db.lock().unwrap();
    let read: bool = conn
        .query_row("SELECT read FROM chapters WHERE url = '/m/2'", [], |r| r.get(0))
        .unwrap();
    assert!(read);
    let (seen, pos): (bool, i64) = conn
        .query_row(
            "SELECT seen, position_ms FROM media_episode WHERE url = '/a/2'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap();
    assert!(seen && pos == 1_400_000);
    let sub_seen: bool = conn
        .query_row("SELECT seen FROM media_episode WHERE url = '/a/1-sub'", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert!(sub_seen, "an older un-watch is ignored");
    let cats: i64 = conn
        .query_row(
            "SELECT count(*) FROM mangas_categories WHERE manga_id = ?",
            [manga],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(cats, 0);
    let (title, kind, fav): (String, i64, bool) = conn
        .query_row(
            "SELECT title, kind, favorite FROM media WHERE source_id = 8 AND url = '/x'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .unwrap();
    assert_eq!((title.as_str(), kind, fav), ("Severance", 1, true));
    let in_airing: i64 = conn
        .query_row(
            "SELECT count(*) FROM media_categories mc JOIN media_category c ON c._id = mc.category_id \
             JOIN media m ON m._id = mc.media_id WHERE c.name = 'Airing' AND m.url = '/x'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(in_airing, 1);
    // The applied changes were stamped with the cloud's time, not sent back as local edits.
    let stamped: i64 = conn
        .query_row("SELECT updated_at FROM media_sync_changes WHERE entity = 'episode' AND key = '7\n/a\n/a/2' AND field = 'seen'", [], |r| r.get(0))
        .unwrap();
    assert_eq!(stamped, 999_999_500_000);
    let _ = anime;
    drop(conn);
    let s = server.lock().unwrap();
    // The offline device's row was overwritten by this device's newer watched mark.
    let ep1 = s.rows.iter().find(|r| r.key == "media:7:/a\nep:1:1").unwrap();
    assert_eq!(ep1.wire["data"]["watched"], true);
    // The cloud's "anime:airing" is the local "Airing": no "media:airing" copy, and nothing was deleted.
    assert!(!s.rows.iter().any(|r| r.key == "media:airing"));
    assert!(!s.rows.iter().any(|r| r.wire["deleted"] == true));
    drop(s);

    // Nothing left to do.
    let revs = server.lock().unwrap().rev;
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    let s = server.lock().unwrap();
    let changed: Vec<_> = s.rows.iter().filter(|r| r.rev > revs).map(|r| &r.wire).collect();
    assert_eq!((again.pushed, again.applied), (0, 0), "{changed:?}");
}

#[tokio::test]
async fn local_changes_after_a_sync_are_pushed() {
    let (client, server, _) = setup(1000);
    let db = db();
    let manga = add_manga(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    {
        let conn = db.lock().unwrap();
        conn.execute("UPDATE sync_flags SET clock = ?", [999_999_900_000i64])
            .unwrap();
        conn.execute(
            "UPDATE chapters SET read = 1, last_page_read = 5 WHERE url = '/m/2'",
            [],
        )
        .unwrap();
        conn.execute("UPDATE mangas SET favorite = 0 WHERE _id = ?", [manga])
            .unwrap();
        conn.execute("DELETE FROM categories WHERE name = 'Reading'", [])
            .unwrap();
    }
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(report.pushed, 3, "{report:?}");
    let s = server.lock().unwrap();
    let ch = s.rows.iter().find(|r| r.key == "manga:2:/m\nch:/m/2").unwrap();
    assert_eq!(
        (ch.wire["data"]["read"].as_bool(), ch.updated_at),
        (Some(true), 999_999_900_000)
    );
    let lib = s.rows.iter().find(|r| r.key == "manga:2:/m").unwrap();
    assert_eq!(lib.wire["data"]["favorite"], false);
    let cat = s.rows.iter().find(|r| r.key == "manga:reading").unwrap();
    assert_eq!(cat.wire["deleted"], true);
}

#[tokio::test]
async fn pushes_are_batched_and_pulls_page_with_more() {
    let (client, server, http) = setup(7);
    let db = db();
    {
        let conn = db.lock().unwrap();
        let id = add_manga(&conn);
        let tx = conn.unchecked_transaction().unwrap();
        for i in 0..(PUSH_BATCH + 500) {
            tx.execute(
                "INSERT INTO chapters(manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, source_order, date_fetch, date_upload) \
                 VALUES (?, ?, 'c', 1, 0, 0, 0, ?, 0, 0, 0)",
                params![id, format!("/bulk/{i}"), i as f64],
            )
            .unwrap();
        }
        tx.commit().unwrap();
    }
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    {
        let s = server.lock().unwrap();
        assert_eq!(s.pushes.len(), 2);
        assert!(s.pushes.iter().all(|n| *n <= PUSH_BATCH));
        assert_eq!(s.pushes.iter().sum::<usize>(), report.pushed as usize);
        assert!(s.rows.len() > PUSH_BATCH);
    }

    // A fresh device pulls it all, 7 rows a page, following the cursor.
    let other = Arc::new(Mutex::new(yorin_db::open_in_memory().unwrap()));
    let before = http.requests().len();
    engine::pull_all(&client, "tok", &other, &now, false).await.unwrap();
    let s = server.lock().unwrap();
    let pages = http.requests().len() - before;
    assert_eq!(pages, s.rows.len().div_ceil(7));
    let cursors = &s.pulls[s.pulls.len() - pages..];
    assert!(cursors.windows(2).all(|w| w[1] > w[0]), "cursor moves forward");
    let conn = other.lock().unwrap();
    let stored: i64 = conn
        .query_row("SELECT count(*) FROM desktop_cloud_row", [], |r| r.get(0))
        .unwrap();
    assert_eq!(stored as usize, s.rows.len());
    assert_eq!(store::meta_i64(&conn, store::META_CURSOR).unwrap(), s.rev);
}

#[tokio::test]
async fn another_account_starts_from_scratch() {
    let (client, _, _) = setup(1000);
    let db = db();
    add_manga(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert!(store::meta_i64(&db.lock().unwrap(), store::META_CURSOR).unwrap() > 0);
    store::bind_user(&db.lock().unwrap(), "u2").unwrap();
    let conn = db.lock().unwrap();
    assert_eq!(store::meta_i64(&conn, store::META_CURSOR).unwrap(), 0);
    let n: i64 = conn
        .query_row("SELECT count(*) FROM desktop_cloud_row", [], |r| r.get(0))
        .unwrap();
    assert_eq!(n, 0);
    // Local data stays.
    let m: i64 = conn.query_row("SELECT count(*) FROM mangas", [], |r| r.get(0)).unwrap();
    assert_eq!(m, 1);
}

// ── history (contract § Row data: `read_at` / `seen_at`) ───────────────────────────────────────

fn set_history(conn: &Connection, chapter_url: &str, at: i64) {
    conn.execute(
        "INSERT INTO history(history_chapter_id, history_last_read, history_time_read) \
         VALUES ((SELECT _id FROM chapters WHERE url = ?), ?, 0) \
         ON CONFLICT(history_chapter_id) DO UPDATE SET history_last_read = excluded.history_last_read",
        params![chapter_url, at],
    )
    .unwrap();
}

fn history(conn: &Connection, chapter_url: &str) -> Option<i64> {
    conn.query_row(
        "SELECT h.history_last_read FROM history h JOIN chapters c ON c._id = h.history_chapter_id WHERE c.url = ?",
        [chapter_url],
        |r| r.get(0),
    )
    .ok()
}

fn chapter_row(chapter: &str, read_at: Option<i64>, updated_at: i64) -> Value {
    let mut data = json!({ "read": true, "last_page": 20, "chapter_number": 1.0, "name": "Chapter" });
    if let Some(t) = read_at {
        data["read_at"] = json!(t);
    }
    json!({ "item_key": "manga:2:/m", "unit_key": format!("ch:{chapter}"), "data": data,
            "updated_at": time::iso(updated_at), "deleted": false })
}

fn server_row(server: &Arc<Mutex<Server>>, key: &str) -> Value {
    server
        .lock()
        .unwrap()
        .rows
        .iter()
        .find(|r| r.key == key)
        .unwrap()
        .wire
        .clone()
}

#[tokio::test]
async fn read_at_is_pushed_and_a_reread_alone_is_pushed_again() {
    let (client, server, _) = setup(1000);
    let db = db();
    add_manga(&db.lock().unwrap());
    set_history(&db.lock().unwrap(), "/m/1", 999_999_500_000);
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    let key = "manga:2:/m\nch:/m/1";
    assert_eq!(server_row(&server, key)["data"]["read_at"], 999_999_500_000i64);

    // Read again later: only the history time moves (the chapter was already read), and that alone is pushed.
    set_history(&db.lock().unwrap(), "/m/1", 999_999_900_000);
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(report.pushed, 1, "{report:?}");
    let row = server_row(&server, key);
    assert_eq!(
        (row["data"]["read_at"].as_i64(), row["data"]["read"].as_bool()),
        (Some(999_999_900_000), Some(true))
    );
    assert_eq!(
        time::parse_iso(row["updated_at"].as_str().unwrap()),
        Some(999_999_900_000)
    );
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(again.pushed, 0);
}

#[tokio::test]
async fn seen_at_is_pushed_from_the_episodes_history() {
    let (client, server, _) = setup(1000);
    let db = db();
    {
        let conn = db.lock().unwrap();
        add_anime(&conn);
        // The dub copy of episode 1 was watched last.
        for (url, at) in [("/a/1-sub", 999_999_100_000i64), ("/a/1-dub", 999_999_700_000)] {
            conn.execute(
                "INSERT INTO media_history(episode_id, last_seen) VALUES ((SELECT _id FROM media_episode WHERE url = ?), ?)",
                params![url, at],
            )
            .unwrap();
        }
    }
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(
        server_row(&server, "media:7:/a\nep:1:1")["data"]["seen_at"],
        999_999_700_000i64
    );
    // No history, no field.
    assert!(server_row(&server, "media:7:/a\nep:1:2")["data"]
        .get("seen_at")
        .is_none());
}

#[tokio::test]
async fn a_title_only_in_history_is_synced() {
    let (client, server, _) = setup(1000);
    let db = db();
    {
        let conn = db.lock().unwrap();
        conn.execute(
            "INSERT INTO mangas(source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags) \
             VALUES (3, '/h', 'Opened once', 1, 0, 1, 0, 0, 0)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO chapters(manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, source_order, date_fetch, date_upload) \
             VALUES (?, '/h/1', 'Chapter 1', 0, 0, 0, 0, 1, 0, 0, 0)",
            [conn.last_insert_rowid()],
        )
        .unwrap();
        set_history(&conn, "/h/1", 999_999_400_000);
    }
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(server_row(&server, "manga:3:/h")["data"]["favorite"], false);
    let row = server_row(&server, "manga:3:/h\nch:/h/1");
    assert_eq!(
        (row["data"]["read"].as_bool(), row["data"]["read_at"].as_i64()),
        (Some(false), Some(999_999_400_000))
    );
}

#[tokio::test]
async fn incoming_read_at_fills_history_without_moving_a_later_one_back_or_echoing() {
    let (client, server, _) = setup(1000);
    let db = db();
    add_manga(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    // Chapter 2 was read here later than the other device's read of it.
    set_history(&db.lock().unwrap(), "/m/2", 999_999_600_000);
    {
        let mut s = server.lock().unwrap();
        // The sender's history time is a little after the server's time (clock skew): still nothing goes back.
        s.put(
            Table::Progress,
            chapter_row("/m/1", Some(999_999_800_500), 999_999_800_000),
        );
        s.put(
            Table::Progress,
            chapter_row("/m/2", Some(999_000_000_000), 999_999_900_000),
        );
    }
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert!(report.manga_changed && report.applied >= 2, "{report:?}");
    {
        let conn = db.lock().unwrap();
        assert_eq!(history(&conn, "/m/1"), Some(999_999_800_500));
        assert_eq!(history(&conn, "/m/2"), Some(999_999_600_000), "never moved back");
        let read: bool = conn
            .query_row("SELECT read FROM chapters WHERE url = '/m/2'", [], |r| r.get(0))
            .unwrap();
        assert!(read, "the newer row's read mark applied");
    }
    // Applying is not a local change: nothing goes back to the server.
    let revs = server.lock().unwrap().rev;
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!((again.pushed, again.applied), (0, 0));
    assert_eq!(server.lock().unwrap().rev, revs);

    // A row without read_at (an older app) leaves history alone.
    set_history(&db.lock().unwrap(), "/m/1", 999_000_000_000);
    server
        .lock()
        .unwrap()
        .put(Table::Progress, chapter_row("/m/1", None, 999_999_950_000));
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(history(&db.lock().unwrap(), "/m/1"), Some(999_000_000_000));
}

#[tokio::test]
async fn a_reread_on_another_device_moves_history_and_a_removed_entry_stays_removed() {
    let (client, server, _) = setup(1000);
    let db = db();
    add_manga(&db.lock().unwrap());
    set_history(&db.lock().unwrap(), "/m/1", 999_999_100_000);
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();

    // The phone read chapter 1 again: read and page are the same, only read_at moved.
    server.lock().unwrap().put(
        Table::Progress,
        chapter_row("/m/1", Some(999_999_500_000), 999_999_500_000),
    );
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!((report.applied, report.pushed), (1, 0), "{report:?}");
    assert!(report.manga_changed);
    assert_eq!(history(&db.lock().unwrap(), "/m/1"), Some(999_999_500_000));

    // Removed from History here: the cloud's copy doesn't bring it back, and nothing is pushed.
    db.lock().unwrap().execute("DELETE FROM history", []).unwrap();
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!((report.applied, report.pushed), (0, 0));
    assert_eq!(history(&db.lock().unwrap(), "/m/1"), None);

    // A later read on the phone comes in again.
    server.lock().unwrap().put(
        Table::Progress,
        chapter_row("/m/1", Some(999_999_800_000), 999_999_800_000),
    );
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(history(&db.lock().unwrap(), "/m/1"), Some(999_999_800_000));
}

#[tokio::test]
async fn incoming_seen_at_fills_one_history_entry_per_episode() {
    let (client, server, _) = setup(1000);
    let db = db();
    add_anime(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    server.lock().unwrap().put(
        Table::Progress,
        json!({ "item_key": "media:7:/a", "unit_key": "ep:1:1",
                "data": { "watched": true, "position_ms": 0, "seen_at": 999_999_600_000i64 },
                "updated_at": time::iso(999_999_600_000), "deleted": false }),
    );
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert!(report.media_changed, "{report:?}");
    {
        let conn = db.lock().unwrap();
        let seen: Vec<i64> = conn
            .prepare("SELECT last_seen FROM media_history")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<Result<_, _>>()
            .unwrap();
        assert_eq!(seen, vec![999_999_600_000]);
    }
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(again.pushed, 0);
}

// MARK: Novels

const NOVEL_SOURCE: i64 = 3_635_821_895_227_388_696;
const BOOK_SOURCE: i64 = 7_561_669_353_597_394_509;

fn add_novel(conn: &Connection) -> i64 {
    conn.execute(
        "INSERT INTO novel(source_id, url, title, cover_url, kind, favorite, date_added) \
         VALUES (?, '/novel/the-quiet-tower/', 'The Quiet Tower', NULL, 0, 1, 1764500000000)",
        [NOVEL_SOURCE],
    )
    .unwrap();
    let id = conn.last_insert_rowid();
    for (n, read, locator, progress) in [
        (47, true, Some("opaque:block=31;offset=0"), 1.0),
        (48, false, Some("opaque:block=12;offset=40"), 0.4213),
        (49, false, None, 0.0),
    ] {
        conn.execute(
            "INSERT INTO novel_chapter(novel_id, url, name, number, source_order, read, locator, progress) \
             VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            params![
                id,
                format!("/novel/the-quiet-tower/chapter-{n}/"),
                format!("Chapter {n}"),
                n as f64,
                n,
                read,
                locator,
                progress
            ],
        )
        .unwrap();
    }
    conn.execute("INSERT INTO novel_category(name, sort) VALUES ('Reading', 0)", [])
        .unwrap();
    conn.execute(
        "INSERT INTO novel_categories(novel_id, category_id) SELECT ?, _id FROM novel_category",
        [id],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO novel_external_id(novel_id, provider, value) VALUES (?, 'anilist', '100001')",
        [id],
    )
    .unwrap();
    id
}

#[tokio::test]
async fn novels_push_with_contract_keys_and_progress_data() {
    let (client, server, _) = setup(1000);
    let db = db();
    add_manga(&db.lock().unwrap());
    add_novel(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    let s = server.lock().unwrap();
    let lib_key = format!("novel:{NOVEL_SOURCE}:/novel/the-quiet-tower/");
    let lib = s
        .rows
        .iter()
        .find(|r| r.key == lib_key)
        .expect("the novel's library row");
    assert_eq!(lib.wire["kind"], "novel");
    assert_eq!(lib.wire["data"]["categories"], json!(["novel:reading"]));
    assert_eq!(lib.wire["data"]["external_ids"]["anilist"], "100001");
    assert_eq!(lib.wire["data"]["source_id"], NOVEL_SOURCE.to_string());
    assert_eq!(lib.wire["data"]["novel_kind"], "web");
    let p48 = s
        .rows
        .iter()
        .find(|r| r.key == format!("{lib_key}\nch:/novel/the-quiet-tower/chapter-48/"))
        .expect("chapter 48 has a locator");
    assert_eq!(p48.wire["data"]["locator"], "opaque:block=12;offset=40");
    assert_eq!(p48.wire["data"]["progress"], 0.4213);
    assert_eq!(p48.wire["data"]["position_ms"], 421_300);
    assert_eq!(p48.wire["data"]["read"], false);
    assert_eq!(p48.wire["unit_key"], "ch:/novel/the-quiet-tower/chapter-48/");
    // A chapter nobody touched is not a row.
    assert!(!s.rows.iter().any(|r| r.key.ends_with("chapter-49/")));
    let cat = s.rows.iter().find(|r| r.key == "novel:reading").unwrap();
    assert_eq!(cat.wire["data"]["kind"], "novel");
    // Manga rows are untouched by it.
    assert!(s.rows.iter().any(|r| r.key == "manga:2:/m"));
    drop(s);
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!((again.pushed, again.applied), (0, 0));
}

#[tokio::test]
async fn novel_rows_apply_here_and_unknown_prefixes_stay_skipped() {
    let (client, server, _) = setup(1000);
    let db = db();
    let id = add_novel(&db.lock().unwrap());
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    let lib_key = format!("novel:{NOVEL_SOURCE}:/novel/the-quiet-tower/");
    let book_hash = "d9cb246e72c95cdc369e86d03c25f0f29d2eb26a8bd6868c206392435410eff4";
    {
        let mut s = server.lock().unwrap();
        let later = time::iso(999_999_500_000);
        let earlier = time::iso(999_000_000_000);
        // Another device read chapter 48 again from the start (later, lower), and finished 49.
        s.put(Table::Progress, json!({ "item_key": lib_key, "unit_key": "ch:/novel/the-quiet-tower/chapter-48/", "data": { "read": false, "locator": "opaque:block=0;offset=0", "progress": 0.0, "position_ms": 0, "read_at": 999_999_400_000i64 }, "updated_at": later, "deleted": false }));
        s.put(Table::Progress, json!({ "item_key": lib_key, "unit_key": "ch:/novel/the-quiet-tower/chapter-49/", "data": { "read": true, "locator": "opaque:block=40;offset=9", "progress": 1.0, "position_ms": 1_000_000 }, "updated_at": later, "deleted": false }));
        // An offline device's older row loses.
        s.put(Table::Progress, json!({ "item_key": lib_key, "unit_key": "ch:/novel/the-quiet-tower/chapter-47/", "data": { "read": false, "locator": "old", "progress": 0.1, "position_ms": 100_000 }, "updated_at": earlier, "deleted": false }));
        // A local book only the cloud has: it comes without its file but keeps its hash.
        s.put(Table::Library, json!({ "item_key": format!("novel:{BOOK_SOURCE}:sha256:{book_hash}"), "kind": "novel", "data": { "title": "Two Harbours", "favorite": true, "categories": ["novel:shelf"], "external_ids": { "isbn": "9780000000002" } }, "updated_at": later, "deleted": false }));
        s.put(Table::Categories, json!({ "category_key": "novel:shelf", "data": { "name": "Shelf", "order": 2, "kind": "novel" }, "updated_at": later, "deleted": false }));
        // Rows this build doesn't know.
        s.put(Table::Library, json!({ "item_key": "audiobook:5:/x", "kind": "audiobook", "data": { "title": "Nope", "favorite": true }, "updated_at": later, "deleted": false }));
        s.put(Table::Progress, json!({ "item_key": "audiobook:5:/x", "unit_key": "ch:/x/1", "data": { "read": true }, "updated_at": later, "deleted": false }));
    }
    let report = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert!(
        report.novel_changed && !report.manga_changed && !report.media_changed,
        "{report:?}"
    );
    let conn = db.lock().unwrap();
    let chapter = |n: i64| -> (bool, Option<String>, f64) {
        conn.query_row(
            "SELECT read, locator, progress FROM novel_chapter WHERE novel_id = ? AND number = ?",
            params![id, n as f64],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .unwrap()
    };
    // The newer, lower locator won, with its progress.
    assert_eq!(chapter(48), (false, Some("opaque:block=0;offset=0".into()), 0.0));
    assert_eq!(chapter(49), (true, Some("opaque:block=40;offset=9".into()), 1.0));
    assert_eq!(
        chapter(47),
        (true, Some("opaque:block=31;offset=0".into()), 1.0),
        "an older row loses"
    );
    // The cloud's history time became this device's history entry.
    let read_at: i64 = conn
        .query_row(
            "SELECT h.last_read FROM novel_history h JOIN novel_chapter c ON c._id = h.chapter_id WHERE c.number = 48",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(read_at, 999_999_400_000);
    // Applied changes carry the cloud's time, so they are not pushed back.
    let stamped: i64 = conn
        .query_row(
            &format!(
                "SELECT updated_at FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'locator' \
                 AND key = '{NOVEL_SOURCE}\n/novel/the-quiet-tower/\n/novel/the-quiet-tower/chapter-49/'"
            ),
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(stamped, 999_999_500_000);
    let (title, kind, sha, path): (String, i64, Option<String>, Option<String>) = conn
        .query_row(
            "SELECT title, kind, file_sha256, file_path FROM novel WHERE source_id = ?",
            [BOOK_SOURCE],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        )
        .unwrap();
    assert_eq!(
        (title.as_str(), kind, sha.as_deref(), path),
        ("Two Harbours", 2, Some(book_hash), None)
    );
    let shelf: i64 = conn
        .query_row(
            "SELECT count(*) FROM novel_categories nc JOIN novel_category c ON c._id = nc.category_id \
             JOIN novel n ON n._id = nc.novel_id WHERE c.name = 'Shelf' AND n.source_id = ?",
            [BOOK_SOURCE],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(shelf, 1);
    assert_eq!(
        conn.query_row("SELECT value FROM novel_external_id WHERE provider = 'isbn'", [], |r| r
            .get::<_, String>(0))
            .unwrap(),
        "9780000000002"
    );
    // Nothing of the unknown prefix landed in manga or media.
    for table in ["mangas", "media"] {
        let n: i64 = conn
            .query_row(&format!("SELECT count(*) FROM {table} WHERE title = 'Nope'"), [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(n, 0);
    }
    drop(conn);
    let pushed_before = server.lock().unwrap().rows.len();
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(again.pushed, 0, "nothing is sent back");
    let s = server.lock().unwrap();
    assert_eq!(s.rows.len(), pushed_before);
    assert!(s
        .rows
        .iter()
        .filter(|r| r.key.starts_with("audiobook:"))
        .all(|r| r.wire["data"]["title"].is_null() || r.wire["data"]["title"] == "Nope"));
}

#[tokio::test]
async fn a_created_novel_takes_the_rows_kind_or_infers_it() {
    let (client, server, _) = setup(1000);
    let db = db();
    // A light novel of source 21 this device already has (not in the library, so not a row).
    db.lock()
        .unwrap()
        .execute(
            "INSERT INTO novel(source_id, url, title, kind, favorite) VALUES (21, '/other', 'Other', 1, 0)",
            [],
        )
        .unwrap();
    let gutenberg = yorin_account::book_sources::gutenberg_source_id();
    {
        let mut s = server.lock().unwrap();
        let at = time::iso(999_999_500_000);
        let lib = |source: i64, url: &str, kind: Option<&str>| {
            let mut data = json!({ "title": "A novel", "favorite": true });
            if let Some(kind) = kind {
                data["novel_kind"] = json!(kind);
            }
            json!({ "item_key": format!("novel:{source}:{url}"), "kind": "novel", "data": data, "updated_at": at, "deleted": false })
        };
        s.put(Table::Library, lib(11, "/declared-light", Some("light")));
        s.put(Table::Library, lib(11, "/declared-book", Some("book")));
        s.put(Table::Library, lib(21, "/sibling", None));
        s.put(Table::Library, lib(22, "/unknown-source", None));
        s.put(Table::Library, lib(gutenberg, "1342", None));
        s.put(Table::Library, lib(23, "sha256:ab", Some("web")));
    }
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    let conn = db.lock().unwrap();
    let kind = |source: i64, url: &str| -> (i64, Option<String>) {
        conn.query_row(
            "SELECT kind, file_sha256 FROM novel WHERE source_id = ? AND url = ?",
            params![source, url],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap()
    };
    assert_eq!(kind(11, "/declared-light").0, 1);
    assert_eq!(kind(11, "/declared-book").0, 2);
    assert_eq!(kind(21, "/sibling").0, 1, "the kind of the source's other novels");
    assert_eq!(kind(22, "/unknown-source").0, 0);
    assert_eq!(kind(gutenberg, "1342").0, 2);
    assert_eq!(kind(23, "sha256:ab"), (0, None), "the row's own kind wins over the url");
    drop(conn);
    // The kind goes out with the row; nothing changed, so nothing is pushed back.
    let again = engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    assert_eq!(again.pushed, 0);
}

/// The app's single SQLite connection sits behind a std mutex that every command locks on a runtime worker. A sync
/// must neither hold it across an await nor park workers on it for long, or all workers end up waiting and nothing
/// answers (the "content area is dead" hang). Two workers, many other database users, several syncs at once.
#[test]
fn sync_runs_beside_other_database_users_on_a_small_runtime() {
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_time()
        .build()
        .unwrap();
    rt.block_on(async {
        let (client, server, _) = setup(5);
        let db = db();
        {
            let conn = db.lock().unwrap();
            add_manga(&conn);
            add_anime(&conn);
        }
        {
            let mut s = server.lock().unwrap();
            for i in 0..40 {
                s.put(
                    Table::Categories,
                    json!({ "category_key": format!("cat{i}"), "data": { "name": format!("C{i}"), "sort": i },
                            "updated_at": time::iso(NOW - 10_000 - i), "deleted": false }),
                );
            }
        }
        let client = Arc::new(client);
        let mut tasks = Vec::new();
        // Other users of the connection, locking it the way commands do, between yields.
        for _ in 0..8 {
            let db = db.clone();
            tasks.push(tokio::spawn(async move {
                for _ in 0..200 {
                    let n: i64 = db
                        .lock()
                        .unwrap()
                        .query_row("SELECT COUNT(*) FROM mangas", [], |r| r.get(0))
                        .unwrap();
                    assert!(n >= 0);
                    tokio::task::yield_now().await;
                }
            }));
        }
        for _ in 0..3 {
            let (db, client) = (db.clone(), client.clone());
            tasks.push(tokio::spawn(async move {
                for _ in 0..3 {
                    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
                }
            }));
        }
        let all = async {
            for t in tasks {
                t.await.unwrap();
            }
        };
        tokio::time::timeout(std::time::Duration::from_secs(60), all)
            .await
            .expect("sync and the other database users finish: nothing waits on a guard that is held across an await");
    });
}

// ── setup rows ──────────────────────────────────────────────────────────────────────────────

/// A computer's setup, in memory: installing adds the row's item, removing drops it.
#[derive(Default)]
struct Device {
    items: Mutex<Vec<SetupLocal>>,
    installs: Mutex<Vec<String>>,
    removes: Mutex<Vec<String>>,
}

impl Device {
    fn with(items: &[(&str, Value)]) -> Arc<Self> {
        let d = Device::default();
        for (key, data) in items {
            d.items.lock().unwrap().push(SetupLocal {
                key: key.to_string(),
                kind: key.split(':').next().unwrap().to_string(),
                data: data.clone(),
            });
        }
        Arc::new(d)
    }

    fn keys(&self) -> Vec<String> {
        let mut k: Vec<String> = self.items.lock().unwrap().iter().map(|l| l.key.clone()).collect();
        k.sort();
        k
    }
}

impl SetupDevice for Device {
    fn collect(&self) -> BoxFuture<'_, yorin_account::Result<Vec<SetupLocal>>> {
        Box::pin(async move { Ok(self.items.lock().unwrap().clone()) })
    }
    fn source_ids(&self) -> BoxFuture<'_, yorin_account::Result<std::collections::BTreeSet<String>>> {
        Box::pin(async move { Ok(Default::default()) })
    }
    fn install<'a>(&'a self, row: &'a PlanRow) -> BoxFuture<'a, Option<String>> {
        Box::pin(async move {
            if row.data["name"] == "Broken" || row.data["name"] == "Broken repo" {
                return Some("checksum mismatch".to_string());
            }
            self.installs.lock().unwrap().push(row.key.clone());
            self.items.lock().unwrap().push(SetupLocal {
                key: row.key.clone(),
                kind: row.kind.clone(),
                data: row.data.clone(),
            });
            None
        })
    }
    fn update<'a>(&'a self, _row: &'a PlanRow) -> BoxFuture<'a, Option<String>> {
        Box::pin(async move { None })
    }
    fn remove<'a>(&'a self, key: &'a str) -> BoxFuture<'a, Option<String>> {
        Box::pin(async move {
            self.removes.lock().unwrap().push(key.to_string());
            self.items.lock().unwrap().retain(|l| l.key != key);
            None
        })
    }
}

const REPO: &str = "repo:yorin-js:https://example.org/yorin/index.json";
const EXT: &str = "ext:yorin-js:en.example";
const MAC: &str = "ext:mihon-apk:eu.kanade.tachiyomi.extension.en.example";

fn repo_data() -> Value {
    json!({ "url": "https://example.org/yorin/index.json", "name": "Example JS", "kind": "manga" })
}

fn ext_data() -> Value {
    json!({ "repo_url": "https://example.org/yorin/index.json", "name": "Example", "lang": "en", "version": "1.4.0" })
}

fn setup_server(page: usize) -> (Client, Arc<Mutex<Server>>) {
    let (client, server, _) = setup(page);
    server.lock().unwrap().setup = true;
    (client, server)
}

fn server_setup(server: &Arc<Mutex<Server>>) -> Vec<(String, bool)> {
    let s = server.lock().unwrap();
    let mut rows: Vec<(String, bool)> = s
        .rows
        .iter()
        .filter(|r| r.table == Table::Setup)
        .map(|r| (r.key.clone(), r.wire["deleted"].as_bool().unwrap()))
        .collect();
    rows.sort();
    rows
}

#[tokio::test]
async fn setup_rows_travel_between_two_computers() {
    let (client, server) = setup_server(1000);
    let (a, b) = (db(), db());
    let dev_a = Device::with(&[(REPO, repo_data()), (EXT, ext_data())]);
    engine::run_with(&client, "tok", "u1", &a, &now, Some(dev_a.as_ref()))
        .await
        .unwrap();
    assert_eq!(
        server_setup(&server),
        vec![(EXT.to_string(), false), (REPO.to_string(), false)]
    );

    let dev_b = Device::with(&[]);
    let report = engine::run_with(&client, "tok", "u1", &b, &now, Some(dev_b.as_ref()))
        .await
        .unwrap();
    // The repo before what comes from it.
    assert_eq!(*dev_b.installs.lock().unwrap(), vec![REPO.to_string(), EXT.to_string()]);
    assert_eq!(report.setup_changed, 2);
    let result = setup_sync::result(&b).await.unwrap().unwrap();
    assert_eq!(result.ready.len(), 2);
    assert_eq!(result.changed, 2);
    assert!(result.failed.is_empty());

    // Another sync changes nothing and pushes nothing back.
    let pushes = server.lock().unwrap().pushes.len();
    let again = engine::run_with(&client, "tok", "u1", &b, &now, Some(dev_b.as_ref()))
        .await
        .unwrap();
    assert_eq!(again.setup_changed, 0);
    assert_eq!(
        server.lock().unwrap().pushes.len(),
        pushes,
        "applied rows aren't pushed back"
    );
}

#[tokio::test]
async fn setup_waits_for_a_server_without_it() {
    let (client, server, _) = setup(1000);
    let db = db();
    let dev = Device::with(&[(REPO, repo_data())]);
    engine::run_with(&client, "tok", "u1", &db, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    assert!(
        server_setup(&server).is_empty(),
        "nothing is pushed to a server that doesn't answer with setup"
    );
    assert!(setup_sync::result(&db).await.unwrap().is_none());

    // The migration goes live: the next sync pushes.
    server.lock().unwrap().setup = true;
    engine::run_with(&client, "tok", "u1", &db, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    assert_eq!(server_setup(&server), vec![(REPO.to_string(), false)]);
}

#[tokio::test]
async fn setup_off_neither_pushes_nor_applies() {
    let (client, server) = setup_server(1000);
    let (a, b) = (db(), db());
    let dev_a = Device::with(&[(REPO, repo_data())]);
    engine::run_with(&client, "tok", "u1", &a, &now, Some(dev_a.as_ref()))
        .await
        .unwrap();
    // B has the setting off: it passes no device, and keeps no setup rows.
    engine::run(&client, "tok", "u1", &b, &now).await.unwrap();
    let n: i64 = b
        .lock()
        .unwrap()
        .query_row("SELECT count(*) FROM desktop_cloud_row WHERE tbl = 'setup'", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(n, 0);
    assert_eq!(server_setup(&server).len(), 1);
}

#[tokio::test]
async fn setup_removals_sync_but_the_first_merge_removes_nothing() {
    let (client, server) = setup_server(1000);
    let (a, b) = (db(), db());
    let dev_a = Device::with(&[(REPO, repo_data()), (EXT, ext_data())]);
    engine::run_with(&client, "tok", "u1", &a, &now, Some(dev_a.as_ref()))
        .await
        .unwrap();

    // B signs in with its own setup (it has the extension) while A uninstalls it.
    dev_a.items.lock().unwrap().retain(|l| l.key != EXT);
    server.lock().unwrap().clock = NOW + 10_000;
    engine::run_with(&client, "tok", "u1", &a, &|| NOW + 10_000, Some(dev_a.as_ref()))
        .await
        .unwrap();
    assert_eq!(
        server_setup(&server),
        vec![(EXT.to_string(), true), (REPO.to_string(), false)]
    );

    let dev_b = Device::with(&[(EXT, ext_data())]);
    server.lock().unwrap().clock = NOW + 20_000;
    engine::run_with(&client, "tok", "u1", &b, &|| NOW + 20_000, Some(dev_b.as_ref()))
        .await
        .unwrap();
    assert!(
        dev_b.removes.lock().unwrap().is_empty(),
        "the first merge never removes"
    );
    assert_eq!(dev_b.keys(), vec![EXT.to_string(), REPO.to_string()]);
    assert!(
        server_setup(&server).contains(&(EXT.to_string(), false)),
        "B's extension is back in the account"
    );

    // A later removal on B does reach A, which still has it.
    dev_b.items.lock().unwrap().retain(|l| l.key != REPO);
    server.lock().unwrap().clock = NOW + 30_000;
    engine::run_with(&client, "tok", "u1", &b, &|| NOW + 30_000, Some(dev_b.as_ref()))
        .await
        .unwrap();
    assert!(server_setup(&server).contains(&(REPO.to_string(), true)));
    server.lock().unwrap().clock = NOW + 40_000;
    engine::run_with(&client, "tok", "u1", &a, &|| NOW + 40_000, Some(dev_a.as_ref()))
        .await
        .unwrap();
    assert_eq!(*dev_a.removes.lock().unwrap(), vec![REPO.to_string()]);
    assert!(!dev_a.keys().contains(&REPO.to_string()));
}

#[tokio::test]
async fn setup_failures_and_formats_this_computer_cannot_run_are_listed() {
    let (client, server) = setup_server(1000);
    let (a, b) = (db(), db());
    {
        let mut s = server.lock().unwrap();
        let at = time::iso(NOW - 5_000);
        for (key, data) in [
            (
                MAC,
                json!({ "repo_url": "https://example.org/mihon-repo", "name": "Example APK" }),
            ),
            (
                EXT,
                json!({ "repo_url": "https://example.org/yorin/index.json", "name": "Broken" }),
            ),
            (
                "addon:stremio:stremio-secret://secret.example.org/0123456789abcdef",
                json!({ "transport_url": "stremio-secret://secret.example.org/0123456789abcdef", "name": "Configured", "needs_secret": true }),
            ),
        ] {
            s.put(Table::Setup, json!({ "setup_key": key, "kind": key.split(':').next().unwrap(), "data": data, "updated_at": at, "deleted": false }));
        }
    }
    let dev = Device::with(&[]);
    engine::run_with(&client, "tok", "u1", &b, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert_eq!(
        r.unavailable.iter().map(|e| e.key.as_str()).collect::<Vec<_>>(),
        vec![MAC]
    );
    assert_eq!(r.unavailable[0].reason.as_deref(), Some("platform"));
    assert_eq!(r.failed.len(), 1);
    assert_eq!(r.failed[0].message.as_deref(), Some("checksum mismatch"));
    assert_eq!(r.needs_you.len(), 1);
    assert_eq!(r.needs_you[0].reason.as_deref(), Some("secret"));
    assert!(dev.keys().is_empty());
    // Rows this device can't run stay in the account untouched, never tombstoned.
    engine::run_with(&client, "tok", "u1", &b, &|| NOW + 10_000, Some(dev.as_ref()))
        .await
        .unwrap();
    assert!(server_setup(&server).iter().all(|(_, deleted)| !deleted));
    drop(a);
}

#[tokio::test]
async fn what_waits_on_a_failed_repository_is_one_entry_under_it() {
    let (client, server) = setup_server(1000);
    let b = db();
    {
        let mut s = server.lock().unwrap();
        let at = time::iso(NOW - 5_000);
        let mut rows = vec![(
            REPO.to_string(),
            json!({ "url": "https://example.org/yorin/index.json", "name": "Broken repo" }),
        )];
        for i in 0..3 {
            rows.push((
                format!("ext:yorin-js:en.example{i}"),
                json!({ "repo_url": "https://example.org/yorin/index.json", "name": format!("Example {i}") }),
            ));
        }
        for (key, data) in rows {
            s.put(Table::Setup, json!({ "setup_key": key, "kind": key.split(':').next().unwrap(), "data": data, "updated_at": at, "deleted": false }));
        }
    }
    let dev = Device::with(&[]);
    engine::run_with(&client, "tok", "u1", &b, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert_eq!(r.failed.len(), 1);
    assert_eq!(r.failed[0].key, REPO);
    assert_eq!(r.failed[0].dependents, 3);
    assert_eq!(r.total(), 1);
    assert!(dev.installs.lock().unwrap().is_empty());
}

#[tokio::test]
async fn setup_catches_up_on_an_account_already_syncing() {
    let (client, server, _) = setup(1000);
    let db = db();
    // The account syncs the library; setup rows land while this build doesn't know setup.
    engine::run(&client, "tok", "u1", &db, &now).await.unwrap();
    {
        let mut s = server.lock().unwrap();
        s.setup = true;
        s.put(Table::Setup, json!({ "setup_key": REPO, "kind": "repo", "data": repo_data(), "updated_at": time::iso(NOW - 1000), "deleted": false }));
    }
    // Move the cursor past that row, as an older pull would have.
    let rev = server.lock().unwrap().rev;
    db.lock()
        .unwrap()
        .execute(
            "UPDATE desktop_cloud_meta SET value = ? WHERE key = 'cursor'",
            [rev.to_string()],
        )
        .unwrap();
    let dev = Device::with(&[]);
    engine::run_with(&client, "tok", "u1", &db, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    assert_eq!(dev.keys(), vec![REPO.to_string()]);
    assert_eq!(server.lock().unwrap().setup_pulls, 1);
    engine::run_with(&client, "tok", "u1", &db, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    assert_eq!(server.lock().unwrap().setup_pulls, 1, "the catch-up walks once");
}

const REPO2: &str = "repo:yorin-js:https://example.org/second/index.json";
const EXT2: &str = "ext:yorin-js:en.second";

fn put_setup(server: &Arc<Mutex<Server>>, rows: &[(&str, Value)]) {
    let mut s = server.lock().unwrap();
    let at = time::iso(NOW - 5_000);
    for (key, data) in rows {
        s.put(Table::Setup, json!({ "setup_key": key, "kind": key.split(':').next().unwrap(), "data": data, "updated_at": at, "deleted": false }));
    }
}

fn skipped_meta(db: &Arc<Mutex<Connection>>) -> String {
    store::meta_get(&db.lock().unwrap(), setup_sync::META_SKIPPED)
        .unwrap()
        .unwrap_or_default()
}

#[tokio::test]
async fn a_skipped_row_still_gets_its_deletion_and_the_skip_goes() {
    let (client, server) = setup_server(1000);
    let (a, b) = (db(), db());
    let dev_a = Device::with(&[(REPO, repo_data()), (EXT, ext_data())]);
    engine::run_with(&client, "tok", "u1", &a, &now, Some(dev_a.as_ref()))
        .await
        .unwrap();
    let dev_b = Device::with(&[]);
    engine::run_with(&client, "tok", "u1", &b, &now, Some(dev_b.as_ref()))
        .await
        .unwrap();
    setup_sync::set_skipped(&b, EXT.to_string(), true, false).await.unwrap();
    assert!(skipped_meta(&b).contains(EXT));

    dev_a.items.lock().unwrap().retain(|l| l.key != EXT);
    server.lock().unwrap().clock = NOW + 10_000;
    engine::run_with(&client, "tok", "u1", &a, &|| NOW + 10_000, Some(dev_a.as_ref()))
        .await
        .unwrap();
    server.lock().unwrap().clock = NOW + 20_000;
    engine::run_with(&client, "tok", "u1", &b, &|| NOW + 20_000, Some(dev_b.as_ref()))
        .await
        .unwrap();
    assert_eq!(*dev_b.removes.lock().unwrap(), vec![EXT.to_string()]);
    assert!(!skipped_meta(&b).contains(EXT), "the skip of a deleted row is pruned");
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert!(r.skipped.is_empty());
}

#[tokio::test]
async fn setting_up_one_row_applies_only_it_and_keeps_the_rest_of_the_plan() {
    let (client, server) = setup_server(1000);
    let b = db();
    put_setup(
        &server,
        &[
            (REPO, repo_data()),
            (EXT, ext_data()),
            (
                REPO2,
                json!({ "url": "https://example.org/second/index.json", "name": "Second", "kind": "manga" }),
            ),
            (
                EXT2,
                json!({ "repo_url": "https://example.org/second/index.json", "name": "Second ext", "lang": "en", "version": "1.0.0" }),
            ),
            (
                MAC,
                json!({ "repo_url": "https://example.org/mihon-repo", "name": "Example APK" }),
            ),
        ],
    );
    // The account is known here (setup off), then the user skips the two repositories.
    engine::run(&client, "tok", "u1", &b, &now).await.unwrap();
    setup_sync::set_skipped(&b, REPO.to_string(), true, false)
        .await
        .unwrap();
    setup_sync::set_skipped(&b, REPO2.to_string(), true, false)
        .await
        .unwrap();
    let dev = Device::with(&[]);
    engine::run_with(&client, "tok", "u1", &b, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    assert!(
        dev.keys().is_empty(),
        "skipped repos and what waits on them install nothing: {:?} {}",
        dev.keys(),
        skipped_meta(&b)
    );
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert_eq!(r.unavailable.len(), 1);

    // Set up the first repository: it and its extension, nothing else, and the other rows keep their place.
    setup_sync::set_skipped(&b, REPO.to_string(), false, false)
        .await
        .unwrap();
    let only = std::collections::BTreeSet::from([REPO.to_string()]);
    setup_sync::apply(dev.as_ref(), &b, Some(&only), true, NOW)
        .await
        .unwrap();
    assert_eq!(dev.keys(), vec![EXT.to_string(), REPO.to_string()]);
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert_eq!(
        r.unavailable.len(),
        1,
        "the row this action didn't touch stays in its group"
    );
    assert_eq!(
        r.skipped.iter().map(|e| e.key.as_str()).collect::<Vec<_>>(),
        vec![REPO2]
    );
    assert!(r.ready.iter().any(|e| e.key == REPO));
}

#[tokio::test]
async fn setting_up_with_setup_sync_off_returns_the_row_to_its_group() {
    let (client, server) = setup_server(1000);
    let b = db();
    put_setup(
        &server,
        &[(
            EXT,
            json!({ "repo_url": "https://example.org/yorin/index.json", "name": "Broken" }),
        )],
    );
    let dev = Device::with(&[]);
    engine::run_with(&client, "tok", "u1", &b, &now, Some(dev.as_ref()))
        .await
        .unwrap();
    assert_eq!(setup_sync::result(&b).await.unwrap().unwrap().failed.len(), 1);
    setup_sync::set_skipped(&b, EXT.to_string(), true, false).await.unwrap();
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert!(r.failed.is_empty() && r.skipped.len() == 1);
    setup_sync::set_skipped(&b, EXT.to_string(), false, true).await.unwrap();
    let r = setup_sync::result(&b).await.unwrap().unwrap();
    assert!(r.skipped.is_empty());
    assert_eq!(r.failed.len(), 1);
    assert_eq!(r.failed[0].message.as_deref(), Some("checksum mismatch"));
    assert!(dev.keys().is_empty(), "nothing is installed");
}
