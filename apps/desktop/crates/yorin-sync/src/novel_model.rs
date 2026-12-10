//! What one device tells the others about its novels, web novels, light novels and books (`docs/media-sync.md`,
//! "Novels"). The same envelope, rules and encoding as the media snapshot; the differences are the reading
//! position (an opaque locator with its progress, last writer wins, with the device behind it) and the chapter
//! details (name, number, volume).

use std::collections::BTreeMap;

use serde::Serialize;
use serde_json::Value;

use crate::json::{as_arr, as_obj, double, int, opt, opt_int, opt_string, req, string, DResult, Obj, J};
use crate::media_model::MediaSyncTrack;
use crate::model::{
    decode_list, put_unless_zero, Millis, Stamped, SyncCategory, SyncLibraryState, SyncPositionDevice, SyncValue,
};

/// Cross-device identity of a novel: its source and url (`novel_sync_changes.key`: `source_id \n url`). A local
/// book's source is `md5("novel/local")` and its url `sha256:<hex>`, so it matches across devices too.
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize)]
pub struct NovelSyncKey {
    pub source: i64,
    pub url: String,
}

impl NovelSyncKey {
    pub fn stored(&self) -> String {
        format!("{}\n{}", self.source, self.url)
    }
}

/// What a device needs to create a chapter it doesn't have yet.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct NovelSyncChapterInfo {
    pub name: String,
    /// -1 when unknown.
    pub number: f64,
    /// The volume name, "" when none.
    pub volume: String,
    pub date_upload: Millis,
}

impl NovelSyncChapterInfo {
    fn to_j(&self) -> J {
        let mut o = Obj::new();
        o.put("n", J::str(&self.name));
        o.put("no", J::Double(self.number));
        if !self.volume.is_empty() {
            o.put("vo", J::str(&self.volume));
        }
        o.put("d", J::Int(self.date_upload));
        o.done()
    }

    fn from_j(value: &Value) -> DResult<Self> {
        let o = as_obj(value, "chapter info")?;
        Ok(Self {
            name: string(req(o, "n")?, "n")?,
            number: double(req(o, "no")?, "no")?,
            volume: opt_string(o, "vo")?.unwrap_or_default(),
            date_upload: opt_int(o, "d")?.unwrap_or(0),
        })
    }
}

/// A reading position inside a chapter: the opaque locator and its progress 0...1, always together.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct NovelLocator {
    pub locator: String,
    pub progress: f64,
}

impl NovelLocator {
    pub fn none() -> Self {
        Self {
            locator: String::new(),
            progress: 0.0,
        }
    }
}

impl SyncValue for NovelLocator {
    fn to_j(&self) -> J {
        let mut o = Obj::new();
        o.put("l", J::str(&self.locator));
        o.put("p", J::Double(self.progress));
        o.done()
    }
    fn from_j(value: &Value) -> DResult<Self> {
        let o = as_obj(value, "locator")?;
        Ok(Self {
            locator: string(req(o, "l")?, "l")?,
            progress: double(req(o, "p")?, "p")?,
        })
    }
}

/// A chapter's read state, position and history.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct NovelSyncChapter {
    pub url: String,
    pub info: Option<NovelSyncChapterInfo>,
    /// Last writer wins; on a tie read beats unread.
    pub read: Stamped<bool>,
    pub bookmark: Stamped<bool>,
    /// Last writer wins, so reading a chapter again from the start lowers it everywhere.
    pub locator: Stamped<NovelLocator>,
    /// The device that set the locator; it travels with it.
    pub locator_device: Option<SyncPositionDevice>,
    pub last_read: Millis,
    pub read_ms: Millis,
    pub history_cleared: Millis,
}

impl NovelSyncChapter {
    pub fn new(url: &str) -> Self {
        Self {
            url: url.to_owned(),
            info: None,
            read: Stamped::unset(false),
            bookmark: Stamped::unset(false),
            locator: Stamped::unset(NovelLocator::none()),
            locator_device: None,
            last_read: 0,
            read_ms: 0,
            history_cleared: 0,
        }
    }

    /// The history the merged values leave: none if it was cleared after the last read.
    pub fn has_history(&self) -> bool {
        self.last_read > 0 && self.last_read > self.history_cleared
    }

    fn to_j(&self) -> J {
        let mut o = Obj::new();
        o.put("u", J::str(&self.url));
        o.put_opt("i", self.info.as_ref().map(NovelSyncChapterInfo::to_j));
        self.read.encode_unless(&mut o, "r", &false);
        self.bookmark.encode_unless(&mut o, "b", &false);
        self.locator.encode_unless(&mut o, "lo", &NovelLocator::none());
        o.put_opt("ld", self.locator_device.as_ref().map(device_to_j));
        put_unless_zero(&mut o, "h", self.last_read);
        put_unless_zero(&mut o, "ht", self.read_ms);
        put_unless_zero(&mut o, "hc", self.history_cleared);
        o.done()
    }

    fn from_j(value: &Value) -> DResult<Self> {
        let o = as_obj(value, "novel chapter")?;
        Ok(Self {
            url: string(req(o, "u")?, "u")?,
            info: opt(o, "i").map(NovelSyncChapterInfo::from_j).transpose()?,
            read: Stamped::decode_or(o, "r", false)?,
            bookmark: Stamped::decode_or(o, "b", false)?,
            locator: Stamped::decode_or(o, "lo", NovelLocator::none())?,
            locator_device: SyncPositionDevice::lenient(o.get("ld")),
            last_read: opt_int(o, "h")?.unwrap_or(0),
            read_ms: opt_int(o, "ht")?.unwrap_or(0),
            history_cleared: opt_int(o, "hc")?.unwrap_or(0),
        })
    }
}

fn device_to_j(device: &SyncPositionDevice) -> J {
    device.to_j()
}

/// One novel.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct NovelSyncEntry {
    pub key: NovelSyncKey,
    /// 0 web novel, 1 light novel, 2 book.
    pub kind: i64,
    pub title: String,
    pub author: Option<String>,
    pub thumbnail_url: Option<String>,
    /// `novel_external_id` (anilist, mal, hardcover, openlibrary, isbn), merged as a union.
    pub external_ids: BTreeMap<String, String>,
    pub library: Stamped<SyncLibraryState>,
    pub chapter_flags: Stamped<i64>,
    pub viewer_flags: Stamped<i64>,
    /// Novel category ids (`novel_category.sync_uuid`), sorted.
    pub categories: Stamped<Vec<String>>,
    /// Trackers, as media ones (`novel_track`, including Hardcover 7702).
    pub tracks: Vec<MediaSyncTrack>,
    pub chapters: Vec<NovelSyncChapter>,
}

impl NovelSyncEntry {
    pub fn new(key: NovelSyncKey) -> Self {
        Self {
            key,
            kind: 0,
            title: String::new(),
            author: None,
            thumbnail_url: None,
            external_ids: BTreeMap::new(),
            library: SyncLibraryState::none(),
            chapter_flags: Stamped::unset(0),
            viewer_flags: Stamped::unset(0),
            categories: Stamped::unset(Vec::new()),
            tracks: Vec::new(),
            chapters: Vec::new(),
        }
    }

    fn to_j(&self) -> J {
        let mut o = Obj::new();
        o.put("s", J::Int(self.key.source));
        o.put("u", J::str(&self.key.url));
        if self.kind != 0 {
            o.put("k", J::Int(self.kind));
        }
        o.put("t", J::str(&self.title));
        o.put_opt("a", self.author.as_deref().map(J::str));
        o.put_opt("th", self.thumbnail_url.as_deref().map(J::str));
        if !self.external_ids.is_empty() {
            o.put(
                "ids",
                J::Obj(self.external_ids.iter().map(|(k, v)| (k.clone(), J::str(v))).collect()),
            );
        }
        o.put("l", self.library.to_j());
        self.chapter_flags.encode_unless(&mut o, "cf", &0);
        self.viewer_flags.encode_unless(&mut o, "v", &0);
        self.categories.encode_unless(&mut o, "c", &Vec::new());
        if !self.tracks.is_empty() {
            o.put("tr", J::Arr(self.tracks.iter().map(MediaSyncTrack::to_j).collect()));
        }
        if !self.chapters.is_empty() {
            o.put("ch", J::Arr(self.chapters.iter().map(NovelSyncChapter::to_j).collect()));
        }
        o.done()
    }

    fn from_j(value: &Value) -> DResult<Self> {
        let o = as_obj(value, "novel")?;
        let mut external_ids = BTreeMap::new();
        if let Some(ids) = opt(o, "ids") {
            for (k, v) in as_obj(ids, "ids")? {
                external_ids.insert(k.clone(), string(v, "ids")?);
            }
        }
        Ok(Self {
            key: NovelSyncKey {
                source: int(req(o, "s")?, "s")?,
                url: string(req(o, "u")?, "u")?,
            },
            kind: opt_int(o, "k")?.unwrap_or(0),
            title: opt_string(o, "t")?.unwrap_or_default(),
            author: opt_string(o, "a")?,
            thumbnail_url: opt_string(o, "th")?,
            external_ids,
            library: Stamped::decode_or(o, "l", SyncLibraryState::none().value)?,
            chapter_flags: Stamped::decode_or(o, "cf", 0)?,
            viewer_flags: Stamped::decode_or(o, "v", 0)?,
            categories: Stamped::decode_or(o, "c", Vec::new())?,
            tracks: decode_list(o, "tr", MediaSyncTrack::from_j)?,
            chapters: decode_list(o, "ch", NovelSyncChapter::from_j)?,
        })
    }
}

/// One device's novel categories and novels.
#[derive(Debug, Clone, PartialEq, Default, Serialize)]
pub struct NovelSyncSnapshot {
    pub categories: Vec<SyncCategory>,
    pub novels: Vec<NovelSyncEntry>,
}

impl NovelSyncSnapshot {
    pub fn is_empty(&self) -> bool {
        self.categories.is_empty() && self.novels.is_empty()
    }

    pub(crate) fn to_j(&self) -> J {
        let mut o = Obj::new();
        o.put("c", J::Arr(self.categories.iter().map(SyncCategory::to_j).collect()));
        o.put("n", J::Arr(self.novels.iter().map(NovelSyncEntry::to_j).collect()));
        o.done()
    }

    pub(crate) fn from_j(value: &Value) -> DResult<Self> {
        let o = as_obj(value, "novel snapshot")?;
        Ok(Self {
            categories: as_arr(req(o, "c")?, "c")?
                .iter()
                .map(SyncCategory::from_j)
                .collect::<DResult<_>>()?,
            novels: as_arr(req(o, "n")?, "n")?
                .iter()
                .map(NovelSyncEntry::from_j)
                .collect::<DResult<_>>()?,
        })
    }
}
