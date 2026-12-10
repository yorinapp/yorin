//! Novel identities (`contracts/fixtures/novels/ids.json`): source ids, local book urls, item and unit keys.

use md5::{Digest, Md5};
use sha2::Sha256;

/// md5 of the UTF-8 key, the first 8 bytes read big-endian, the sign bit cleared (the Stremio rule).
pub fn source_id_from_key(key: &str) -> i64 {
    let digest = Md5::digest(key.as_bytes());
    let mut first = [0u8; 8];
    first.copy_from_slice(&digest[..8]);
    (u64::from_be_bytes(first) & 0x7FFF_FFFF_FFFF_FFFF) as i64
}

/// An LNReader plugin: `md5("lnreader|" + pluginId)`.
pub fn lnreader_source_id(plugin_id: &str) -> i64 {
    source_id_from_key(&format!("lnreader|{plugin_id}"))
}

/// Local EPUB/PDF books.
pub fn local_source_id() -> i64 {
    source_id_from_key("novel/local")
}

/// Project Gutenberg.
pub fn gutenberg_source_id() -> i64 {
    source_id_from_key("novel/gutenberg")
}

/// A novel imported from an AniList/MAL list before it is matched to a source: `md5("novel/tracker")`.
pub fn tracker_source_id() -> i64 {
    source_id_from_key("novel/tracker")
}

/// An OPDS server: `md5("opds/" + serverURL + "/" + user)`. The URL is trimmed and loses a trailing slash.
pub fn opds_source_id(server_url: &str, user: &str) -> i64 {
    let url = server_url.trim().trim_end_matches('/');
    source_id_from_key(&format!("opds/{url}/{user}"))
}

/// A local book's entry url: `sha256:<lowercase hex of the whole file>`.
pub fn local_book_url(bytes: &[u8]) -> String {
    format!("sha256:{}", hex(&Sha256::digest(bytes)))
}

pub(crate) fn hex(bytes: &[u8]) -> String {
    use std::fmt::Write;
    bytes.iter().fold(String::with_capacity(bytes.len() * 2), |mut s, b| {
        let _ = write!(s, "{b:02x}");
        s
    })
}

/// The library key of an entry: `novel:<sourceId>:<url>`.
pub fn item_key(source_id: i64, url: &str) -> String {
    format!("novel:{source_id}:{url}")
}

/// Splits an item key on its first two colons only (the url may hold more).
pub fn parse_item_key(key: &str) -> Option<(i64, &str)> {
    let rest = key.strip_prefix("novel:")?;
    let (id, url) = rest.split_once(':')?;
    Some((id.parse().ok()?, url))
}

/// The account-sync key of a chapter: `ch:<chapter url>`.
pub fn unit_key(chapter_url: &str) -> String {
    format!("ch:{chapter_url}")
}

#[cfg(test)]
mod tests {
    /// The web UI compares `Novel.sourceId` with this literal (`GUTENBERG_SOURCE_ID` in `src/lib/novels/api.ts`).
    #[test]
    fn gutenberg_id_matches_the_ui_constant() {
        assert_eq!(super::gutenberg_source_id().to_string(), "750274390528843723");
    }

    use super::*;
    use serde_json::Value;

    fn fixture() -> Value {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/novels/ids.json"
        );
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
    }

    #[test]
    fn source_ids_match_the_fixture() {
        let fixture = fixture();
        let cases = fixture["sourceIds"].as_array().unwrap();
        assert!(cases.len() >= 10);
        for case in cases {
            let expected = case["sourceId"].as_str().unwrap();
            let inputs = &case["inputs"];
            let text = |k: &str| inputs[k].as_str().unwrap_or_default().to_string();
            let id = match case["kind"].as_str().unwrap() {
                "check" => source_id_from_key(case["key"].as_str().unwrap()),
                "lnreader" => lnreader_source_id(&text("pluginId")),
                "local" => local_source_id(),
                "gutenberg" => gutenberg_source_id(),
                "tracker" => tracker_source_id(),
                "opds" => opds_source_id(&text("serverURL"), &text("user")),
                other => panic!("unknown kind {other}"),
            };
            assert_eq!(id.to_string(), expected, "{}", case["name"]);
            assert_eq!(source_id_from_key(case["key"].as_str().unwrap()).to_string(), expected);
        }
    }

    #[test]
    fn opds_url_is_normalised() {
        assert_eq!(
            opds_source_id(" https://books.example/opds/ ", "reader"),
            opds_source_id("https://books.example/opds", "reader")
        );
    }

    #[test]
    fn local_book_urls_match_the_fixture() {
        let fixture = fixture();
        let root = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../../contracts/fixtures/novels/");
        for case in fixture["localBookUrls"].as_array().unwrap() {
            let bytes = match case.get("file").and_then(Value::as_str) {
                Some(file) => std::fs::read(format!("{root}{file}")).unwrap(),
                None => case["bytesUtf8"].as_str().unwrap().as_bytes().to_vec(),
            };
            assert_eq!(
                local_book_url(&bytes),
                case["url"].as_str().unwrap(),
                "{}",
                case["name"]
            );
        }
    }

    #[test]
    fn keys_match_the_fixture() {
        let fixture = fixture();
        for case in fixture["itemKeys"].as_array().unwrap() {
            let id: i64 = case["sourceId"].as_str().unwrap().parse().unwrap();
            let url = case["url"].as_str().unwrap();
            let key = item_key(id, url);
            assert_eq!(key, case["itemKey"].as_str().unwrap());
            assert_eq!(parse_item_key(&key), Some((id, url)));
        }
        for case in fixture["unitKeys"].as_array().unwrap() {
            assert_eq!(
                unit_key(case["chapterUrl"].as_str().unwrap()),
                case["unitKey"].as_str().unwrap()
            );
        }
    }
}
