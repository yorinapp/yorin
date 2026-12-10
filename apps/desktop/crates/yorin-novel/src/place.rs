//! The book takes the page's place (`docs/NOVELS_PLAN.md`, "Book files" > "Import"; fixture
//! `contracts/fixtures/novels/download/replace-cases.json`): after a book file is downloaded from a plugin entry that
//! has no chapters of its own, the book entry replaces it in the library (categories, date added, tracks, the
//! `details` link) and the entry leaves. A web novel with chapters keeps everything. The same rules run once at
//! startup over books downloaded before this existed.

use yorin_db::{novels as db, rusqlite, rusqlite::Connection};

use crate::details::LINK_PROVIDER;

/// What the rules look at in one `novel` row.
#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    pub id: i64,
    pub source_id: i64,
    pub url: String,
    /// The row holds a stored book file.
    pub downloaded: bool,
    pub chapter_count: usize,
    pub favorite: bool,
    pub date_added: i64,
    /// Sorted ascending.
    pub categories: Vec<i64>,
    /// Sorted by tracker.
    pub tracks: Vec<Track>,
    /// The `details` link row's value, if any.
    pub details: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Track {
    pub tracker: i64,
    pub remote_id: i64,
}

/// Where the title page goes after a download.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Navigate {
    /// The book opens in the entry's place in the navigation history.
    Replace,
    /// The entry's page stays.
    Stay,
}

/// No stored file and no chapters: a catalogue entry that only offers files (its page's reader is `none`).
pub fn files_only(e: &Entry) -> bool {
    !e.downloaded && e.chapter_count == 0
}

/// Whether `book` was downloaded from `web`: same source, a stored file, url `<web url>#file:...`.
pub fn is_file_of(web: &Entry, book: &Entry) -> bool {
    book.id != web.id
        && book.source_id == web.source_id
        && book.downloaded
        && book
            .url
            .strip_prefix(web.url.as_str())
            .is_some_and(|rest| rest.starts_with("#file:"))
}

/// The books take `web`'s place (see the fixture's `takePlace`).
pub fn take_place(web: &mut Entry, books: &mut [&mut Entry]) {
    books.sort_by_key(|b| b.id);
    for b in books.iter_mut() {
        b.favorite = true;
        if web.favorite {
            let mut all = b.categories.clone();
            all.extend(&web.categories);
            all.sort_unstable();
            all.dedup();
            b.categories = all;
            b.date_added = web.date_added;
        }
        if b.details.is_none() {
            b.details = web.details.clone();
        }
    }
    let mut kept = Vec::new();
    let mut tracks = std::mem::take(&mut web.tracks);
    tracks.sort_by_key(|t| t.tracker);
    for t in tracks {
        match books
            .iter_mut()
            .find(|b| b.tracks.iter().all(|x| x.tracker != t.tracker))
        {
            Some(b) => {
                b.tracks.push(t);
                b.tracks.sort_by_key(|x| x.tracker);
            }
            None => kept.push(t),
        }
    }
    web.tracks = kept;
    if web.favorite {
        web.favorite = false;
        web.categories.clear();
    }
}

/// After `book` was downloaded from `web`'s page at `now`: the book is in the library, and it takes a files-only
/// entry's place.
pub fn after_download(web: &mut Entry, book: &mut Entry, now: i64) -> Navigate {
    if !book.favorite {
        book.favorite = true;
        book.date_added = now;
    }
    if files_only(web) {
        take_place(web, &mut [book]);
        Navigate::Replace
    } else {
        Navigate::Stay
    }
}

/// The startup pass: every files-only entry in the library with downloaded books gives them its place.
pub fn cleanup(entries: &mut [Entry]) {
    entries.sort_by_key(|e| e.id);
    for i in 0..entries.len() {
        if !(entries[i].favorite && files_only(&entries[i])) {
            continue;
        }
        let (before, rest) = entries.split_at_mut(i);
        let (web, after) = rest.split_first_mut().expect("in range");
        let mut books: Vec<&mut Entry> = before
            .iter_mut()
            .chain(after.iter_mut())
            .filter(|b| is_file_of(web, b))
            .collect();
        if !books.is_empty() {
            take_place(web, &mut books);
        }
    }
}

// ── Over the database ─────────────────────────────────────────────────────────────────────────

/// The row as the rules see it.
pub fn load(conn: &Connection, id: i64) -> yorin_db::Result<Option<Entry>> {
    let Some(n) = db::novel(conn, id)? else {
        return Ok(None);
    };
    let chapter_count: i64 = conn.query_row("SELECT COUNT(*) FROM novel_chapter WHERE novel_id = ?", [id], |r| {
        r.get(0)
    })?;
    let details = db::external_ids(conn, id)?
        .into_iter()
        .find(|(p, _)| p == LINK_PROVIDER)
        .map(|(_, v)| v);
    Ok(Some(Entry {
        id,
        source_id: n.source_id,
        url: n.url,
        downloaded: n.file_path.is_some(),
        chapter_count: chapter_count as usize,
        favorite: n.favorite,
        date_added: n.date_added,
        categories: db::category_ids(conn, id)?,
        tracks: db::tracks(conn, id)?
            .into_iter()
            .map(|t| Track {
                tracker: t.tracker_id,
                remote_id: t.remote_id,
            })
            .collect(),
        details,
    }))
}

/// Writes what the rules changed: library state, categories, the `details` link, and the tracks that moved (deleted
/// from `web`, inserted on the book, so sync sees both).
fn store(conn: &Connection, web: &Entry, before: &[Entry], after: &[Entry]) -> yorin_db::Result<()> {
    let web_tracks = db::tracks(conn, web.id)?;
    for new in after {
        let Some(old) = before.iter().find(|o| o.id == new.id) else {
            continue;
        };
        if old.favorite != new.favorite || old.date_added != new.date_added {
            conn.execute(
                "UPDATE novel SET favorite = ?, date_added = ? WHERE _id = ?",
                rusqlite::params![new.favorite as i64, new.date_added, new.id],
            )?;
        }
        if old.categories != new.categories {
            db::set_categories(conn, &[new.id], &new.categories)?;
        }
        if old.details != new.details {
            if let Some(v) = &new.details {
                db::set_external_ids(conn, new.id, &[(LINK_PROVIDER, v)])?;
            }
        }
        if new.id == web.id {
            continue;
        }
        for t in &new.tracks {
            if old.tracks.iter().any(|o| o.tracker == t.tracker) {
                continue;
            }
            if let Some(row) = web_tracks.iter().find(|w| w.tracker_id == t.tracker) {
                db::delete_track(conn, web.id, t.tracker)?;
                db::save_track(
                    conn,
                    &db::TrackRow {
                        novel_id: new.id,
                        ..row.clone()
                    },
                )?;
            }
        }
    }
    Ok(())
}

/// [`after_download`] over the database, in one transaction.
pub fn after_download_in(conn: &mut Connection, web_id: i64, book_id: i64, now: i64) -> yorin_db::Result<Navigate> {
    let tx = conn.transaction()?;
    let (Some(mut web), Some(mut book)) = (load(&tx, web_id)?, load(&tx, book_id)?) else {
        return Ok(Navigate::Stay);
    };
    let before = vec![web.clone(), book.clone()];
    let navigate = after_download(&mut web, &mut book, now);
    let w = web.clone();
    store(&tx, &w, &before, &[web, book])?;
    tx.commit()?;
    Ok(navigate)
}

/// [`cleanup`] over the database, in one transaction: the files-only entries in the library and their downloaded
/// books. Returns how many entries left the library.
pub fn cleanup_in(conn: &mut Connection) -> yorin_db::Result<usize> {
    let tx = conn.transaction()?;
    let webs: Vec<i64> = {
        let mut stmt = tx.prepare(
            "SELECT _id FROM novel n WHERE favorite = 1 AND file_path IS NULL \
             AND NOT EXISTS (SELECT 1 FROM novel_chapter c WHERE c.novel_id = n._id) ORDER BY _id",
        )?;
        let rows = stmt
            .query_map([], |r| r.get(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        rows
    };
    let mut moved = 0;
    for web_id in webs {
        let Some(web) = load(&tx, web_id)? else { continue };
        if !(web.favorite && files_only(&web)) {
            continue;
        }
        let ids: Vec<i64> = {
            let mut stmt = tx.prepare(
                "SELECT _id FROM novel WHERE source_id = ? AND file_path IS NOT NULL \
                 AND substr(url, 1, ?) = ? ORDER BY _id",
            )?;
            let prefix = format!("{}#file:", web.url);
            let rows = stmt
                .query_map(
                    rusqlite::params![web.source_id, prefix.chars().count() as i64, prefix],
                    |r| r.get(0),
                )?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            rows
        };
        let mut books = Vec::new();
        for id in ids {
            if let Some(b) = load(&tx, id)? {
                if is_file_of(&web, &b) {
                    books.push(b);
                }
            }
        }
        if books.is_empty() {
            continue;
        }
        let mut before = vec![web.clone()];
        before.extend(books.iter().cloned());
        let mut web_after = web.clone();
        let mut refs: Vec<&mut Entry> = books.iter_mut().collect();
        take_place(&mut web_after, &mut refs);
        let mut after = vec![web_after];
        after.extend(books);
        store(&tx, &web, &before, &after)?;
        moved += 1;
    }
    tx.commit()?;
    Ok(moved)
}

#[cfg(test)]
mod tests {
    use serde_json::Value;

    use super::*;

    pub(crate) fn fixture() -> Value {
        let file = std::fs::read(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/novels/download/replace-cases.json"
        ))
        .unwrap();
        serde_json::from_slice(&file).unwrap()
    }

    fn entry(v: &Value) -> Entry {
        Entry {
            id: v["id"].as_i64().unwrap(),
            source_id: v["sourceId"].as_str().unwrap().parse().unwrap(),
            url: v["url"].as_str().unwrap().into(),
            downloaded: v["downloaded"].as_bool().unwrap(),
            chapter_count: v["chapterCount"].as_u64().unwrap() as usize,
            favorite: v["favorite"].as_bool().unwrap(),
            date_added: v["dateAdded"].as_i64().unwrap(),
            categories: v["categories"]
                .as_array()
                .unwrap()
                .iter()
                .map(|c| c.as_i64().unwrap())
                .collect(),
            tracks: v["tracks"]
                .as_array()
                .unwrap()
                .iter()
                .map(|t| Track {
                    tracker: t["tracker"].as_i64().unwrap(),
                    remote_id: t["remoteId"].as_i64().unwrap(),
                })
                .collect(),
            details: v["details"].as_str().map(str::to_string),
        }
    }

    fn outcome(e: &Entry) -> Value {
        serde_json::json!({
            "id": e.id,
            "favorite": e.favorite,
            "dateAdded": e.date_added,
            "categories": e.categories,
            "tracks": e.tracks.iter().map(|t| serde_json::json!({"tracker": t.tracker, "remoteId": t.remote_id})).collect::<Vec<_>>(),
            "details": e.details,
        })
    }

    #[test]
    fn book_place_cases() {
        let fixture = fixture();
        let cases = fixture["cases"].as_array().unwrap();
        assert!(cases.len() >= 8);
        for c in cases {
            let name = c["name"].as_str().unwrap();
            let mut entries: Vec<Entry> = c["entries"].as_array().unwrap().iter().map(entry).collect();
            let navigate = if c["op"] == "download" {
                let web = c["web"].as_i64().unwrap();
                let book = c["book"].as_i64().unwrap();
                let wi = entries.iter().position(|e| e.id == web).unwrap();
                let bi = entries.iter().position(|e| e.id == book).unwrap();
                let (mut w, mut b) = (entries[wi].clone(), entries[bi].clone());
                let n = after_download(&mut w, &mut b, c["now"].as_i64().unwrap());
                entries[wi] = w;
                entries[bi] = b;
                Some(n)
            } else {
                cleanup(&mut entries);
                let mut again = entries.clone();
                cleanup(&mut again);
                assert_eq!(again, entries, "{name}: cleanup twice");
                None
            };
            entries.sort_by_key(|e| e.id);
            let got: Vec<Value> = entries.iter().map(outcome).collect();
            assert_eq!(&Value::from(got), &c["expected"]["entries"], "{name}");
            let want = c["expected"]["navigate"].as_str();
            let got = navigate.map(|n| match n {
                Navigate::Replace => "replace",
                Navigate::Stay => "stay",
            });
            assert_eq!(got, want, "{name}");
        }
    }

    #[test]
    fn only_an_exact_path_prefix_is_a_file_of_the_entry() {
        let web = Entry {
            id: 1,
            source_id: 5,
            url: "book/7".into(),
            downloaded: false,
            chapter_count: 0,
            favorite: true,
            date_added: 0,
            categories: vec![],
            tracks: vec![],
            details: None,
        };
        let book = |url: &str, downloaded: bool, source: i64| Entry {
            id: 2,
            url: url.into(),
            downloaded,
            source_id: source,
            ..web.clone()
        };
        assert!(is_file_of(&web, &book("book/7#file:https://f.example/a.epub", true, 5)));
        assert!(!is_file_of(
            &web,
            &book("book/77#file:https://f.example/a.epub", true, 5)
        ));
        assert!(!is_file_of(
            &web,
            &book("book/7#file:https://f.example/a.epub", false, 5)
        ));
        assert!(!is_file_of(
            &web,
            &book("book/7#file:https://f.example/a.epub", true, 6)
        ));
        assert!(!is_file_of(&web, &book("book/7", true, 5)));
    }
}
