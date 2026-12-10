//! The kind of a novel account sync creates from another device's library row (`contracts/fixtures/sync/README.md`,
//! "library"): the row's own `novel_kind` (`web`, `light` or `book`) when it names one, else a book for a `sha256:`
//! url and for the source ids of imported books, Project Gutenberg and the OPDS servers this device knows, else the
//! kind this device's other novels of that source have, else a web novel.
//!
//! The app tells this module its OPDS servers ([`set_opds_servers`]) when it starts and whenever the list changes.

use std::collections::HashSet;
use std::sync::Mutex;

use md5::{Digest, Md5};
use yorin_db::novels::NovelKind;

static OPDS_SERVERS: Mutex<Option<HashSet<i64>>> = Mutex::new(None);

/// md5 of the key, the first 8 bytes big-endian, the sign bit cleared (`yorin-novel`'s `ids` computes the same).
fn source_id_from_key(key: &str) -> i64 {
    let digest = Md5::digest(key.as_bytes());
    let mut first = [0u8; 8];
    first.copy_from_slice(&digest[..8]);
    (u64::from_be_bytes(first) & 0x7FFF_FFFF_FFFF_FFFF) as i64
}

/// Imported EPUB/PDF books: `md5("novel/local")`.
pub fn local_source_id() -> i64 {
    source_id_from_key("novel/local")
}

/// Project Gutenberg: `md5("novel/gutenberg")`.
pub fn gutenberg_source_id() -> i64 {
    source_id_from_key("novel/gutenberg")
}

/// Replaces the source ids of this device's OPDS servers.
pub fn set_opds_servers(ids: impl IntoIterator<Item = i64>) {
    *OPDS_SERVERS.lock().unwrap_or_else(|e| e.into_inner()) = Some(ids.into_iter().collect());
}

/// Whether novels of this source are whole books (imported files, Project Gutenberg, an OPDS server).
pub fn is_book_source(source_id: i64) -> bool {
    source_id == local_source_id()
        || source_id == gutenberg_source_id()
        || OPDS_SERVERS
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .is_some_and(|ids| ids.contains(&source_id))
}

/// The kind as a library row's `novel_kind` carries it.
pub fn sync_name(kind: NovelKind) -> &'static str {
    match kind {
        NovelKind::Web => "web",
        NovelKind::Light => "light",
        NovelKind::Book => "book",
    }
}

/// A `novel_kind` value (any case); `None` for anything else.
pub fn from_sync_name(name: &str) -> Option<NovelKind> {
    match name.to_ascii_lowercase().as_str() {
        "web" => Some(NovelKind::Web),
        "light" => Some(NovelKind::Light),
        "book" => Some(NovelKind::Book),
        _ => None,
    }
}

/// The kind of a novel created from a cloud row (see the module docs). `sibling` is the kind of another novel of
/// the same source on this device, if there is one.
pub fn inferred_kind(declared: Option<&str>, source_id: i64, url: &str, sibling: Option<NovelKind>) -> NovelKind {
    if let Some(kind) = declared.and_then(from_sync_name) {
        return kind;
    }
    if url.starts_with("sha256:") || is_book_source(source_id) {
        return NovelKind::Book;
    }
    sibling.unwrap_or(NovelKind::Web)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn source_ids_match_the_novel_ids_fixture() {
        // contracts/fixtures/novels/ids.json
        assert_eq!(local_source_id(), 7_561_669_353_597_394_509);
        assert_eq!(gutenberg_source_id(), 750_274_390_528_843_723);
    }

    #[test]
    fn inference_rules() {
        assert_eq!(inferred_kind(Some("light"), 1, "sha256:ab", None), NovelKind::Light);
        assert_eq!(inferred_kind(Some("BOOK"), 1, "x", None), NovelKind::Book);
        assert_eq!(inferred_kind(Some("nonsense"), 1, "x", None), NovelKind::Web);
        assert_eq!(inferred_kind(None, 1, "sha256:ab", None), NovelKind::Book);
        assert_eq!(
            inferred_kind(None, gutenberg_source_id(), "1342", None),
            NovelKind::Book
        );
        assert_eq!(inferred_kind(None, 1, "x", Some(NovelKind::Light)), NovelKind::Light);
        assert_eq!(inferred_kind(None, 1, "x", None), NovelKind::Web);
    }

    #[test]
    fn opds_servers_are_book_sources() {
        let server = 4_242_000_111;
        assert!(!is_book_source(server));
        set_opds_servers([server]);
        assert_eq!(inferred_kind(None, server, "urn:uuid:1", None), NovelKind::Book);
        set_opds_servers([]);
        assert!(!is_book_source(server));
    }

    #[test]
    fn sync_names_round_trip() {
        for kind in [NovelKind::Web, NovelKind::Light, NovelKind::Book] {
            assert_eq!(from_sync_name(sync_name(kind)), Some(kind));
        }
    }
}
