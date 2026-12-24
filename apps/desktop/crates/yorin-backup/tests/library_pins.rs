//! Pinned titles and media category sections (`contracts/fixtures/library/README.md`): the golden fixture
//! `library_pins_small.tachibk` (made by iOS), the field bytes, restore merges and export.

mod common;

use common::{fixture_dir, raw, sha256, top_level_fields};
use serde_json::Value;
use yorin_backup::*;
use yorin_db::library_pins::{self, PinKind};
use yorin_db::rusqlite::Connection;

fn expected() -> Value {
    let text = std::fs::read_to_string(fixture_dir().join("library_pins_expected.json")).unwrap();
    serde_json::from_str::<Value>(&text).unwrap()["library_pins_small"].clone()
}

fn pins(list: &Value) -> Vec<(String, i64)> {
    list.as_array()
        .unwrap()
        .iter()
        .map(|e| {
            (
                e["title"].as_str().unwrap().to_string(),
                e["pinnedAt"].as_i64().unwrap(),
            )
        })
        .collect()
}

fn sections(list: &Value) -> Vec<(String, Option<String>)> {
    list.as_array()
        .unwrap()
        .iter()
        .map(|c| {
            (
                c["name"].as_str().unwrap().to_string(),
                c["section"].as_str().map(str::to_string),
            )
        })
        .collect()
}

#[test]
fn fixture_decodes_and_writes_the_same_bytes() {
    let bytes = raw("library_pins_small");
    let expected = expected();
    assert_eq!(sha256(&bytes), expected["protobufSha256"].as_str().unwrap());
    let backup = Backup::from_protobuf(&bytes).unwrap();
    let manga: Vec<(String, i64)> = backup.manga.iter().map(|m| (m.title.clone(), m.pinned_at)).collect();
    assert_eq!(manga, pins(&expected["manga"]));
    let media: Vec<(String, i64)> = backup.anime.iter().map(|m| (m.title.clone(), m.pinned_at)).collect();
    assert_eq!(media, pins(&expected["media"]));
    let novels: Vec<(String, i64)> = backup.novels.iter().map(|m| (m.title.clone(), m.pinned_at)).collect();
    assert_eq!(novels, pins(&expected["novels"]));
    let categories: Vec<(String, Option<String>)> = backup
        .anime_categories
        .iter()
        .map(|c| (c.name.clone(), c.section.clone()))
        .collect();
    assert_eq!(categories, sections(&expected["mediaCategories"]));
    assert!(backup.categories.iter().all(|c| c.section.is_none()));
    assert!(backup.novel_categories.iter().all(|c| c.section.is_none()));
    assert_eq!(backup.to_protobuf(), bytes, "re-encoding changes the bytes");
    let fields: Vec<u64> = expected["topLevelFields"]
        .as_array()
        .unwrap()
        .iter()
        .map(|f| f.as_u64().unwrap())
        .collect();
    assert_eq!(top_level_fields(&bytes), fields);
}

#[test]
fn restore_then_export_keeps_pins_and_sections() {
    let backup = Backup::from_protobuf(&raw("library_pins_small")).unwrap();
    let mut conn = yorin_db::open_in_memory().unwrap();
    restore(&mut conn, &backup, &RestoreOptions::default()).unwrap();
    let mut manga: Vec<i64> = library_pins::pins(&conn, PinKind::Manga)
        .unwrap()
        .into_values()
        .collect();
    manga.sort_unstable();
    assert_eq!(manga, [1_700_000_300_000]);
    assert_eq!(
        library_pins::pins(&conn, PinKind::Media)
            .unwrap()
            .into_values()
            .collect::<Vec<_>>(),
        [1_700_000_400_000]
    );
    assert_eq!(
        library_pins::pins(&conn, PinKind::Novel)
            .unwrap()
            .into_values()
            .collect::<Vec<_>>(),
        [1_700_000_500_000]
    );
    let names = |s: &str| -> Vec<String> {
        yorin_db::media::categories_in(&conn, s)
            .unwrap()
            .into_iter()
            .map(|c| c.name)
            .collect()
    };
    assert_eq!(names("anime"), ["Seasonal", "Favourites"]);
    assert_eq!(names("movies"), ["Films", "Favourites"]);

    let again = decode(&export(&conn, &ExportOptions::default()).unwrap()).unwrap();
    let mut pins: Vec<i64> = again.manga.iter().map(|m| m.pinned_at).collect();
    pins.sort_unstable();
    assert_eq!(pins, [0, 1_700_000_300_000]);
    assert_eq!(
        again
            .anime_categories
            .iter()
            .map(|c| c.section.as_deref())
            .collect::<Vec<_>>(),
        [Some("anime"), Some("movies"), None]
    );
    assert_eq!(
        again.novels.iter().map(|n| n.pinned_at).collect::<Vec<_>>(),
        [1_700_000_500_000]
    );
}

/// The later pin wins; a local section stays; a shared one takes the backup's.
#[test]
fn restore_merges() {
    let backup = Backup::from_protobuf(&raw("library_pins_small")).unwrap();
    let mut conn: Connection = yorin_db::open_in_memory().unwrap();
    restore(&mut conn, &backup, &RestoreOptions::default()).unwrap();
    let (id, _) = library_pins::pins(&conn, PinKind::Manga)
        .unwrap()
        .into_iter()
        .next()
        .unwrap();
    library_pins::set_pinned(&conn, PinKind::Manga, &[id], true, 1_800_000_000_000).unwrap();
    let films: i64 = conn
        .query_row("SELECT _id FROM media_category WHERE name = 'Films'", [], |r| r.get(0))
        .unwrap();
    yorin_db::media::set_category_section(&conn, films, Some("anime")).unwrap();
    let mut changed = backup.clone();
    changed.anime_categories[2].section = Some("movies".into());
    restore(&mut conn, &changed, &RestoreOptions::default()).unwrap();
    assert_eq!(
        library_pins::pin_of(&conn, PinKind::Manga, id).unwrap(),
        1_800_000_000_000
    );
    let section = |name: &str| -> Option<String> {
        conn.query_row("SELECT section FROM media_category WHERE name = ?", [name], |r| {
            r.get(0)
        })
        .unwrap()
    };
    assert_eq!(section("Films").as_deref(), Some("anime"));
    assert_eq!(section("Favourites").as_deref(), Some("movies"));
}

#[test]
fn field_bytes() {
    let mut manga = BackupManga::new(1, "u");
    manga.pinned_at = 1;
    let bytes = Backup {
        manga: vec![manga],
        ..Default::default()
    }
    .to_protobuf();
    assert!(bytes.windows(4).any(|w| w == [0xA0, 0xE1, 0x03, 0x01]));
    let mut anime = BackupAnime::new(1, "u");
    anime.pinned_at = 1;
    let mut category = BackupCategory::new("c", 0);
    category.section = Some("anime".into());
    let mut manga_category = BackupCategory::new("m", 0);
    manga_category.section = Some("anime".into());
    let bytes = Backup {
        anime: vec![anime],
        anime_categories: vec![category],
        categories: vec![manga_category],
        ..Default::default()
    }
    .to_protobuf();
    assert!(bytes.windows(4).any(|w| w == [0xC0, 0xE1, 0x03, 0x01]));
    let tag: Vec<u8> = [0xA2, 0xE1, 0x03, 0x05].into_iter().chain(*b"anime").collect();
    assert_eq!(bytes.windows(tag.len()).filter(|w| *w == tag.as_slice()).count(), 1);
}
