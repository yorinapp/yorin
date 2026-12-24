//! The Novels backup messages (`docs/media-backup-format.md`, "Novels"): `BackupNovel` (top-level 7701) and its
//! chapter, plus `ShioriExtras.novelRepos`. History, tracks, categories and sources reuse the manga/anime messages
//! that have the same layout (`BackupHistory`, `BackupTracking`, `BackupCategory`, `BackupSource`).

use crate::model::{BackupExternalId, BackupHistory, BackupTracking};
use crate::proto::{fields, Writer};
use crate::Error;

/// `BackupNovelAnnotation` (`BackupNovel.19`): a bookmark with a location or a highlight. The struct is the database
/// crate's, so restore and export share its merge rule.
pub use yorin_db::novel_annotations::BackupAnnotation as BackupNovelAnnotation;

pub(crate) fn decode_annotation(data: &[u8]) -> Result<BackupNovelAnnotation, Error> {
    let mut a = BackupNovelAnnotation::default();
    fields(data, |field, v| {
        match field {
            1 => a.chapter_url = v.string(),
            2 => a.locator = v.string(),
            3 => a.kind = v.int64(),
            4 => a.color = v.int64(),
            5 => a.text = v.string(),
            6 => a.note = v.string(),
            7 => a.created_at = v.int64(),
            8 => a.updated_at = v.int64(),
            _ => {}
        }
        Ok(())
    })?;
    Ok(a)
}

pub(crate) fn encode_annotation(a: &BackupNovelAnnotation) -> Vec<u8> {
    let mut w = Writer::new();
    w.string(1, &a.chapter_url, true);
    w.string(2, &a.locator, true);
    w.int(3, a.kind, false);
    w.int(4, a.color, false);
    w.string(5, &a.text, false);
    w.string(6, &a.note, false);
    w.int(7, a.created_at, false);
    w.int(8, a.updated_at, false);
    w.data
}

/// `BackupNovelChapter`.
#[derive(Debug, Clone, PartialEq)]
pub struct BackupNovelChapter {
    pub url: String,
    pub name: String,
    /// -1 when unknown.
    pub number: f32,
    /// The volume name; empty when none.
    pub volume: String,
    pub read: bool,
    pub bookmark: bool,
    /// Opaque, made by the reader; written as stored.
    pub locator: Option<String>,
    /// 0...1 through the chapter.
    pub progress: f64,
    pub date_fetch: i64,
    pub date_upload: i64,
    /// When the locator was last set; decides which locator wins on restore.
    pub last_read: i64,
}

impl BackupNovelChapter {
    pub fn new(url: impl Into<String>, name: impl Into<String>) -> Self {
        BackupNovelChapter {
            url: url.into(),
            name: name.into(),
            number: -1.0,
            volume: String::new(),
            read: false,
            bookmark: false,
            locator: None,
            progress: 0.0,
            date_fetch: 0,
            date_upload: 0,
            last_read: 0,
        }
    }

    pub(crate) fn decode(data: &[u8]) -> Result<Self, Error> {
        let mut c = BackupNovelChapter::new("", "");
        fields(data, |field, v| {
            match field {
                1 => c.url = v.string(),
                2 => c.name = v.string(),
                3 => c.number = v.float(),
                4 => c.volume = v.string(),
                5 => c.read = v.bool(),
                6 => c.bookmark = v.bool(),
                7 => c.locator = Some(v.string()),
                8 => c.progress = v.double(),
                9 => c.date_fetch = v.int64(),
                10 => c.date_upload = v.int64(),
                11 => c.last_read = v.int64(),
                _ => {}
            }
            Ok(())
        })?;
        Ok(c)
    }

    pub(crate) fn encode(&self) -> Vec<u8> {
        let mut w = Writer::new();
        w.string(1, &self.url, true);
        w.string(2, &self.name, true);
        // -1 is "unknown" and is always written; the float writer skips only 0.
        w.float(3, self.number);
        w.string(4, &self.volume, false);
        w.bool(5, self.read, false);
        w.bool(6, self.bookmark, false);
        w.opt_string(7, self.locator.as_deref());
        w.double(8, self.progress, false);
        w.int(9, self.date_fetch, false);
        w.int(10, self.date_upload, false);
        w.int(11, self.last_read, false);
        w.data
    }
}

/// `BackupNovel` (top-level 7701).
#[derive(Debug, Clone, PartialEq)]
pub struct BackupNovel {
    pub source: i64,
    pub url: String,
    pub title: String,
    pub author: Option<String>,
    pub artist: Option<String>,
    pub description: Option<String>,
    pub genres: Vec<String>,
    pub status: i64,
    pub cover_url: Option<String>,
    /// 0 web novel, 1 light novel, 2 book.
    pub kind: i64,
    pub date_added: i64,
    pub favorite: bool,
    /// Novel category `order` values.
    pub categories: Vec<i64>,
    pub chapters: Vec<BackupNovelChapter>,
    pub history: Vec<BackupHistory>,
    pub tracks: Vec<BackupTracking>,
    pub external_ids: Vec<BackupExternalId>,
    pub viewer_flags: i64,
    pub annotations: Vec<BackupNovelAnnotation>,
    /// 7700: when the novel was pinned to the top of the library (ms); 0 = not pinned, not written.
    pub pinned_at: i64,
}

impl BackupNovel {
    pub fn new(source: i64, url: impl Into<String>) -> Self {
        BackupNovel {
            source,
            url: url.into(),
            title: String::new(),
            author: None,
            artist: None,
            description: None,
            genres: Vec::new(),
            status: 0,
            cover_url: None,
            kind: 0,
            date_added: 0,
            favorite: true,
            categories: Vec::new(),
            chapters: Vec::new(),
            history: Vec::new(),
            tracks: Vec::new(),
            external_ids: Vec::new(),
            viewer_flags: 0,
            annotations: Vec::new(),
            pinned_at: 0,
        }
    }

    pub(crate) fn decode(data: &[u8]) -> Result<Self, Error> {
        let mut n = BackupNovel::new(0, "");
        fields(data, |field, v| {
            match field {
                1 => n.source = v.int64(),
                2 => n.url = v.string(),
                3 => n.title = v.string(),
                4 => n.author = Some(v.string()),
                5 => n.artist = Some(v.string()),
                6 => n.description = Some(v.string()),
                7 => n.genres.push(v.string()),
                8 => n.status = v.int64(),
                9 => n.cover_url = Some(v.string()),
                10 => n.kind = v.int64(),
                11 => n.date_added = v.int64(),
                12 => n.favorite = v.bool(),
                13 => n.categories.extend(v.packed_varints().into_iter().map(|c| c as i64)),
                14 => n.chapters.push(BackupNovelChapter::decode(v.data())?),
                15 => n.history.push(BackupHistory::decode(v.data(), 1, 2, 3)?),
                16 => n.tracks.push(BackupTracking::decode(v.data())?),
                17 => n.external_ids.push(BackupExternalId::decode(v.data())?),
                18 => n.viewer_flags = v.int64(),
                19 => n.annotations.push(decode_annotation(v.data())?),
                7700 => n.pinned_at = v.int64(),
                _ => {}
            }
            Ok(())
        })?;
        Ok(n)
    }

    pub(crate) fn encode(&self) -> Vec<u8> {
        let mut w = Writer::new();
        w.int(1, self.source, true);
        w.string(2, &self.url, true);
        w.string(3, &self.title, false);
        w.opt_string(4, self.author.as_deref());
        w.opt_string(5, self.artist.as_deref());
        w.opt_string(6, self.description.as_deref());
        for genre in &self.genres {
            w.string(7, genre, true);
        }
        w.int(8, self.status, false);
        w.opt_string(9, self.cover_url.as_deref());
        w.int(10, self.kind, false);
        w.int(11, self.date_added, false);
        w.bool(12, self.favorite, true);
        for category in &self.categories {
            w.int(13, *category, true);
        }
        for chapter in &self.chapters {
            w.bytes(14, &chapter.encode());
        }
        for history in &self.history {
            w.bytes(15, &history.encode());
        }
        for track in &self.tracks {
            w.bytes(16, &track.encode());
        }
        for external in &self.external_ids {
            w.bytes(17, &external.encode());
        }
        w.int(18, self.viewer_flags, false);
        for annotation in &self.annotations {
            w.bytes(19, &encode_annotation(annotation));
        }
        if self.pinned_at > 0 {
            w.int(7700, self.pinned_at, true);
        }
        w.data
    }
}

/// `ShioriExtras.novelRepos`: an LNReader plugin repo.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct BackupNovelRepo {
    pub url: String,
    pub name: String,
}

impl BackupNovelRepo {
    pub(crate) fn decode(data: &[u8]) -> Result<Self, Error> {
        let mut r = BackupNovelRepo::default();
        fields(data, |field, v| {
            match field {
                1 => r.url = v.string(),
                2 => r.name = v.string(),
                _ => {}
            }
            Ok(())
        })?;
        Ok(r)
    }

    pub(crate) fn encode(&self) -> Vec<u8> {
        let mut w = Writer::new();
        w.string(1, &self.url, true);
        w.string(2, &self.name, false);
        w.data
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn hex(s: &str) -> Vec<u8> {
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    }

    fn annotation(v: &Value) -> BackupNovelAnnotation {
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

    /// `contracts/fixtures/novels/annotations/backup-cases.json`: `BackupNovelAnnotation` and `BackupNovel.19` bytes.
    #[test]
    fn annotation_backup_cases() {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/novels/annotations/backup-cases.json"
        );
        let fixture: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for case in fixture["annotations"].as_array().unwrap() {
            let want = annotation(&case["annotation"]);
            let bytes = hex(case["hex"].as_str().unwrap());
            assert_eq!(encode_annotation(&want), bytes, "{}", case["name"]);
            assert_eq!(decode_annotation(&bytes).unwrap(), want, "{}", case["name"]);
        }
        let n = &fixture["novel"];
        let mut novel = BackupNovel::new(
            n["source"].as_str().unwrap().parse().unwrap(),
            n["url"].as_str().unwrap(),
        );
        novel.title = n["title"].as_str().unwrap().into();
        novel.annotations = n["annotations"].as_array().unwrap().iter().map(annotation).collect();
        let bytes = hex(n["hex"].as_str().unwrap());
        assert_eq!(novel.encode(), bytes);
        assert_eq!(BackupNovel::decode(&bytes).unwrap(), novel);
    }
}
