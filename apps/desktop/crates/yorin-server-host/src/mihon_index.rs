//! Mihon's protobuf store index (`index.pb`, the `index_v2` of a `repo.json`; Mihon 0.20.1 and later): the store's
//! name, signing key and contact, and its extension list inline or at `extensionListUrl`. Many repositories publish
//! only this file now, with no `index.min.json` beside it.
//!
//! A small hand-written protobuf reader (varints and length-delimited fields; other fields skipped). Field numbers:
//! `contracts/fixtures/extension-host/README.md`, "The index_v2 schema"; golden cases in `repo-index-v2.json` there
//! (the ones Android's `ExtensionIndex` passes; MangaCore `MihonStoreIndex`, Flutter `mihon_store_index.dart`). The
//! extensions run in the extension host; the app reads this to recognise, name and count a repository before handing
//! it over.

use std::io::Read;

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Store {
    pub name: String,
    pub badge_label: String,
    pub signing_key: String,
    pub website: String,
    pub discord: Option<String>,
    pub icon_url: Option<String>,
    /// The extensions when the store carries them inline (field 101); `None` when they are at `extension_list_url`.
    pub extensions: Option<Vec<Extension>>,
    pub extension_list_url: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Extension {
    pub name: String,
    pub package_name: String,
    pub apk_url: String,
    pub icon_url: String,
    /// The extension library, `"1.4"` or `"1.6"`.
    pub extension_lib: String,
    pub version_code: i64,
    pub version_name: String,
    /// 0 unspecified, 1 safe, 2 mixed, 3 NSFW.
    pub content_warning: i32,
    pub sources: Vec<Source>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Source {
    pub id: i64,
    pub name: String,
    pub language: String,
    pub home_url: String,
}

impl Extension {
    /// The one language of its sources, else `all` (Mihon's `toAvailableExtensions`).
    pub fn language(&self) -> String {
        let mut languages: Vec<&str> = self.sources.iter().map(|s| s.language.as_str()).collect();
        languages.sort_unstable();
        languages.dedup();
        match languages.as_slice() {
            [one] => (*one).to_string(),
            _ => "all".to_string(),
        }
    }

    /// `SAFE`, `MIXED` or `NSFW`; an unspecified warning counts as safe, as in Mihon.
    pub fn content_warning_name(&self) -> &'static str {
        match self.content_warning {
            2 => "MIXED",
            3 => "NSFW",
            _ => "SAFE",
        }
    }
}

/// Why bytes are not a protobuf store index.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    /// The body starts like JSON: read it as JSON instead.
    Json,
    BrokenGzip,
    Malformed,
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Error::Json => "a JSON index, not protobuf",
            Error::BrokenGzip => "broken gzip body",
            Error::Malformed => "not a protobuf extension index",
        })
    }
}

impl std::error::Error for Error {}

/// A store index from the bytes an address answered: gunzipped when they start `1f 8b`, then protobuf.
pub fn decode(data: &[u8]) -> Result<Store, Error> {
    let body = gunzip(data)?;
    if looks_like_json(&body) {
        return Err(Error::Json);
    }
    let mut store = Store::default();
    let mut r = Reader::new(&body);
    while let Some((field, wire)) = r.key()? {
        match (field, wire) {
            (1, 2) => store.name = r.string()?,
            (2, 2) => store.badge_label = r.string()?,
            (3, 2) => store.signing_key = r.string()?,
            (4, 2) => {
                let mut c = Reader::new(r.bytes()?);
                while let Some((f, w)) = c.key()? {
                    match (f, w) {
                        (1, 2) => store.website = c.string()?,
                        (2, 2) => store.discord = Some(c.string()?),
                        _ => c.skip(f, w, &[1, 2])?,
                    }
                }
            }
            (5, 2) => store.icon_url = Some(r.string()?),
            (101, 2) => store.extensions = Some(extension_list(r.bytes()?)?),
            (102, 2) => store.extension_list_url = Some(r.string()?),
            _ => r.skip(field, wire, &[1, 2, 3, 4, 5, 101, 102])?,
        }
    }
    Ok(store)
}

/// A store's separate extension list in protobuf (`ExtensionList`), gzipped or not.
pub fn decode_list(data: &[u8]) -> Result<Vec<Extension>, Error> {
    let body = gunzip(data)?;
    if looks_like_json(&body) {
        return Err(Error::Json);
    }
    extension_list(&body)
}

/// Whether the first bytes of an answer can be a protobuf store index: gzip, or field 1 (the store's name).
pub fn looks_like_store(prefix: &[u8]) -> bool {
    matches!(prefix, [0x1f, 0x8b, ..] | [0x0a, _, ..])
}

fn extension_list(data: &[u8]) -> Result<Vec<Extension>, Error> {
    let mut list = Vec::new();
    let mut r = Reader::new(data);
    while let Some((field, wire)) = r.key()? {
        if (field, wire) == (1, 2) {
            list.push(extension(r.bytes()?)?);
        } else {
            r.skip(field, wire, &[1])?;
        }
    }
    Ok(list)
}

fn extension(data: &[u8]) -> Result<Extension, Error> {
    let mut e = Extension::default();
    let mut r = Reader::new(data);
    while let Some((field, wire)) = r.key()? {
        match (field, wire) {
            (1, 2) => e.name = r.string()?,
            (2, 2) => e.package_name = r.string()?,
            (3, 2) => {
                let mut res = Reader::new(r.bytes()?);
                while let Some((f, w)) = res.key()? {
                    match (f, w) {
                        (1, 2) => e.apk_url = res.string()?,
                        (2, 2) => e.icon_url = res.string()?,
                        _ => res.skip(f, w, &[1, 2])?,
                    }
                }
            }
            (4, 2) => e.extension_lib = r.string()?,
            (5, 0) => e.version_code = r.varint()? as i64,
            (6, 2) => e.version_name = r.string()?,
            (7, 0) => e.content_warning = r.varint()? as i32,
            (8, 2) => e.sources.push(source(r.bytes()?)?),
            _ => r.skip(field, wire, &[1, 2, 3, 4, 5, 6, 7, 8])?,
        }
    }
    Ok(e)
}

fn source(data: &[u8]) -> Result<Source, Error> {
    let mut s = Source::default();
    let mut r = Reader::new(data);
    while let Some((field, wire)) = r.key()? {
        match (field, wire) {
            (1, 0) => s.id = r.varint()? as i64,
            (2, 2) => s.name = r.string()?,
            (3, 2) => s.language = r.string()?,
            (4, 2) => s.home_url = r.string()?,
            // Mirrors (5) and the message (7) are not read here; field 6 is reserved upstream.
            _ => r.skip(field, wire, &[1, 2, 3, 4])?,
        }
    }
    Ok(s)
}

fn gunzip(data: &[u8]) -> Result<Vec<u8>, Error> {
    if !data.starts_with(&[0x1f, 0x8b]) {
        return Ok(data.to_vec());
    }
    let mut out = Vec::new();
    flate2::read::GzDecoder::new(data)
        .read_to_end(&mut out)
        .map_err(|_| Error::BrokenGzip)?;
    Ok(out)
}

fn looks_like_json(data: &[u8]) -> bool {
    let data = data.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(data);
    matches!(data.iter().find(|b| !b" \t\r\n".contains(b)), Some(b'[' | b'{'))
}

struct Reader<'a> {
    data: &'a [u8],
    index: usize,
}

impl<'a> Reader<'a> {
    fn new(data: &'a [u8]) -> Self {
        Reader { data, index: 0 }
    }

    /// The next field number and wire type; `None` at the end.
    fn key(&mut self) -> Result<Option<(u64, u64)>, Error> {
        if self.index >= self.data.len() {
            return Ok(None);
        }
        let key = self.varint()?;
        let field = key >> 3;
        if field == 0 {
            return Err(Error::Malformed);
        }
        Ok(Some((field, key & 7)))
    }

    fn varint(&mut self) -> Result<u64, Error> {
        let mut result = 0u64;
        let mut shift = 0u32;
        while self.index < self.data.len() && shift < 64 {
            let byte = self.data[self.index];
            self.index += 1;
            result |= u64::from(byte & 0x7f) << shift;
            if byte < 0x80 {
                return Ok(result);
            }
            shift += 7;
        }
        Err(Error::Malformed)
    }

    fn bytes(&mut self) -> Result<&'a [u8], Error> {
        let length = usize::try_from(self.varint()?).map_err(|_| Error::Malformed)?;
        if length > self.data.len() - self.index {
            return Err(Error::Malformed);
        }
        let out = &self.data[self.index..self.index + length];
        self.index += length;
        Ok(out)
    }

    fn string(&mut self) -> Result<String, Error> {
        String::from_utf8(self.bytes()?.to_vec()).map_err(|_| Error::Malformed)
    }

    /// Skips a field this reader doesn't read; a known field of the wrong wire type is an error.
    fn skip(&mut self, field: u64, wire: u64, known: &[u64]) -> Result<(), Error> {
        if known.contains(&field) {
            return Err(Error::Malformed);
        }
        match wire {
            0 => self.varint().map(|_| ()),
            1 => self.advance(8),
            2 => self.bytes().map(|_| ()),
            5 => self.advance(4),
            _ => Err(Error::Malformed),
        }
    }

    fn advance(&mut self, count: usize) -> Result<(), Error> {
        if count > self.data.len() - self.index {
            return Err(Error::Malformed);
        }
        self.index += count;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};
    use std::path::PathBuf;

    fn folder() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../../contracts/fixtures/extension-host")
    }

    fn file(name: &str) -> Vec<u8> {
        std::fs::read(folder().join("index-v2").join(name)).expect("fixture file")
    }

    fn as_json(e: &Extension) -> Value {
        json!({
            "name": e.name, "pkg": e.package_name, "apkUrl": e.apk_url, "iconUrl": e.icon_url,
            "libVersion": e.extension_lib.parse::<f64>().ok(), "versionCode": e.version_code,
            "versionName": e.version_name, "lang": e.language(), "contentWarning": e.content_warning_name(),
            "sources": e.sources.iter().map(|s| json!({
                "id": s.id.to_string(), "name": s.name, "lang": s.language, "baseUrl": s.home_url,
            })).collect::<Vec<_>>(),
        })
    }

    fn fixture() -> Value {
        serde_json::from_str(&std::fs::read_to_string(folder().join("repo-index-v2.json")).unwrap()).unwrap()
    }

    #[test]
    fn index_cases() {
        let spec = fixture();
        let cases = spec["index"].as_array().unwrap();
        assert!(cases.len() >= 4);
        for case in cases {
            let name = case["name"].as_str().unwrap();
            let file_name = case["file"].as_str().unwrap();
            let expect = &case["expect"];
            let got = decode(&file(file_name));
            if file_name.ends_with(".gz") || expect["kind"] == "error" {
                // A gzipped JSON store index is read as JSON, not protobuf; a truncated one is refused.
                assert!(got.is_err(), "{name}");
                continue;
            }
            let store = got.unwrap_or_else(|e| panic!("{name}: {e}"));
            let want = &expect["store"];
            assert_eq!(store.name, want["name"].as_str().unwrap(), "{name}");
            assert_eq!(store.badge_label, want["badgeLabel"].as_str().unwrap(), "{name}");
            assert_eq!(store.signing_key, want["signingKey"].as_str().unwrap(), "{name}");
            assert_eq!(store.website, want["website"].as_str().unwrap(), "{name}");
            assert_eq!(store.discord.as_deref(), want["discord"].as_str(), "{name}");
            assert_eq!(
                store.extension_list_url.as_deref(),
                want["extensionListUrl"].as_str(),
                "{name}"
            );
            match expect.get("extensions") {
                Some(list) => {
                    let got: Vec<Value> = store.extensions.as_ref().expect(name).iter().map(as_json).collect();
                    assert_eq!(&Value::Array(got), list, "{name}");
                }
                None => assert!(store.extensions.is_none(), "{name}"),
            }
        }
    }

    #[test]
    fn separate_list_cases() {
        let spec = fixture();
        for case in spec["extensions"].as_array().unwrap() {
            let got: Vec<Value> = decode_list(&file(case["file"].as_str().unwrap()))
                .unwrap()
                .iter()
                .map(as_json)
                .collect();
            assert_eq!(Value::Array(got), case["expect"], "{}", case["name"]);
        }
    }

    #[test]
    fn first_bytes() {
        assert!(looks_like_store(&file("index.pb")));
        assert!(looks_like_store(&file("store-remote.pb")));
        assert!(!looks_like_store(b"[{}]"));
        assert!(!looks_like_store(b"<html>"));
    }
}
