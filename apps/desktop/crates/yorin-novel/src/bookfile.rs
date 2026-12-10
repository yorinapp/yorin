//! Plugin book files (`docs/NOVELS_PLAN.md`, "Book files"): the entry the runtime lists, the signature check on a
//! downloaded file, and the library url such a file is imported under. The download itself is in `src-tauri`.

use std::{collections::BTreeMap, io::Read, path::Path};

use serde::{Deserialize, Serialize};

/// One entry of `getBookFiles`, as the runtime returns it (already checked and cleaned).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BookFile {
    pub url: String,
    /// The plugin's hint (`epub`, `pdf`, `mobi`, ...), when it gave a known one. The content decides.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub format: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub size: Option<u64>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub headers: BTreeMap<String, String>,
}

/// The largest book file a plugin may offer (500 MiB).
pub const MAX_BOOK_FILE: u64 = 524_288_000;

/// The library url of a downloaded book file: the novel's path, `#file:`, the entry's normalised url.
pub fn library_url(novel_path: &str, file_url: &str) -> String {
    format!("{novel_path}#file:{file_url}")
}

/// What the plugin novel knows, for whatever the file does not say.
#[derive(Debug, Clone, Default)]
pub struct NovelFallback {
    pub title: String,
    pub author: Option<String>,
    pub description: Option<String>,
    pub cover_url: Option<String>,
}

/// How a downloaded book file is imported: the plugin's source id, the `#file:` url, `own_entry`; the file's own
/// title and author (an EPUB's metadata) win, the plugin novel fills in what the file lacks. A file's own cover is
/// used by the import; the novel's cover stays for a file without one (a PDF).
pub fn origin_for(
    source_id: i64,
    novel_path: &str,
    file_url: &str,
    fallback: &NovelFallback,
    file: &Path,
    format: Format,
) -> crate::service::Origin {
    let meta = match format {
        Format::Epub => crate::epub::EpubFile::open(file).ok().map(|b| b.info.metadata),
        _ => None,
    };
    let non_empty = |s: Option<String>| s.filter(|s| !s.trim().is_empty());
    crate::service::Origin {
        source_id,
        url: library_url(novel_path, file_url),
        title: non_empty(meta.as_ref().and_then(|m| m.title.clone()))
            .or_else(|| non_empty(Some(fallback.title.clone()))),
        author: non_empty(meta.as_ref().and_then(|m| m.author.clone())).or_else(|| non_empty(fallback.author.clone())),
        description: non_empty(fallback.description.clone()),
        cover_url: fallback.cover_url.clone(),
        own_entry: true,
    }
}

const MIMETYPE: &str = "application/epub+zip";

/// What a finished download is, by its content (`docs/NOVELS_PLAN.md`, "Formats"): the plugin's hint never counts.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Format {
    Epub,
    Pdf,
    Mobi,
    Azw,
    Djvu,
    Rtf,
    Cbr,
    Cbz,
    Docx,
    Fb2Zip,
    Fb2,
    Txt,
}

impl Format {
    /// The contract's name (`fb2.zip` for a zipped FictionBook).
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Epub => "epub",
            Self::Pdf => "pdf",
            Self::Mobi => "mobi",
            Self::Azw => "azw",
            Self::Djvu => "djvu",
            Self::Rtf => "rtf",
            Self::Cbr => "cbr",
            Self::Cbz => "cbz",
            Self::Docx => "docx",
            Self::Fb2Zip => "fb2.zip",
            Self::Fb2 => "fb2",
            Self::Txt => "txt",
        }
    }

    pub fn from_name(s: &str) -> Option<Self> {
        Some(match s {
            "epub" => Self::Epub,
            "pdf" => Self::Pdf,
            "mobi" | "azw3" => Self::Mobi,
            "azw" => Self::Azw,
            "djvu" => Self::Djvu,
            "rtf" => Self::Rtf,
            "cbr" => Self::Cbr,
            "cbz" => Self::Cbz,
            "docx" => Self::Docx,
            "fb2.zip" => Self::Fb2Zip,
            "fb2" => Self::Fb2,
            "txt" => Self::Txt,
            _ => return None,
        })
    }

    /// Yorin's own readers open it (the others go to another app).
    pub fn reads_in_app(self) -> bool {
        matches!(self, Self::Epub | Self::Pdf)
    }
}

/// Why a finished download is not a book.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reject {
    Html,
    Archive,
    Unknown,
}

impl Reject {
    /// The contract's name (`reject:html`, ...).
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Html => "reject:html",
            Self::Archive => "reject:archive",
            Self::Unknown => "reject:unknown",
        }
    }
}

impl std::fmt::Display for Reject {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::Html => "The site sent a web page instead of the book.",
            Self::Archive => "The file is an archive that is not a book.",
            Self::Unknown => "Unknown file type.",
        })
    }
}

/// The message for a web page sent instead of the book.
pub fn html_message(host: &str, status: u16) -> String {
    format!(
        "The site sent a web page instead of the book ({host}, HTTP {status}). It may be a waiting page, a sign-in \
         or a check: open the novel's page in the browser and try again."
    )
}

const HEAD: u64 = 65_536;

fn starts_with_at(bytes: &[u8], sig: &[u8], at: usize) -> bool {
    bytes.len() >= at + sig.len() && &bytes[at..at + sig.len()] == sig
}

fn is_html(head: &[u8]) -> bool {
    let mut i = if head.starts_with(b"\xef\xbb\xbf") { 3 } else { 0 };
    while i < head.len() && matches!(head[i], 0x20 | 0x09 | 0x0a | 0x0d | 0x0c) {
        i += 1;
    }
    let lower: Vec<u8> = head[i..].iter().take(16).map(u8::to_ascii_lowercase).collect();
    [&b"<!doctype html"[..], b"<html", b"<head", b"<body"]
        .iter()
        .any(|s| lower.starts_with(s))
}

fn is_text(head: &[u8]) -> bool {
    let head = &head[..head.len().min(4096)];
    if head.is_empty() || head.contains(&0) {
        return false;
    }
    match std::str::from_utf8(head) {
        Ok(_) => true,
        // A character cut by the limit still counts.
        Err(e) => e.error_len().is_none(),
    }
}

fn detect_zip(path: &Path) -> Result<Format, Reject> {
    let file = std::fs::File::open(path).map_err(|_| Reject::Archive)?;
    let mut zip = zip::ZipArchive::new(file).map_err(|_| Reject::Archive)?;
    if let Ok(entry) = zip.by_name("mimetype") {
        let mut content = Vec::new();
        if entry.take(256).read_to_end(&mut content).is_ok() && content.trim_ascii() == MIMETYPE.as_bytes() {
            return Ok(Format::Epub);
        }
    }
    let names: Vec<String> = (0..zip.len())
        .filter_map(|i| {
            zip.by_index_raw(i)
                .ok()
                .map(|f| String::from_utf8_lossy(f.name_raw()).into_owned())
        })
        .collect();
    let lower = |n: &String| n.to_ascii_lowercase();
    if names.iter().any(|n| lower(n).ends_with(".fb2")) {
        return Ok(Format::Fb2Zip);
    }
    if names.iter().any(|n| n == "word/document.xml") {
        return Ok(Format::Docx);
    }
    let files: Vec<&String> = names.iter().filter(|n| !n.ends_with('/')).collect();
    let images = files
        .iter()
        .filter(|n| {
            let l = lower(n);
            [".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif"]
                .iter()
                .any(|x| l.ends_with(x))
        })
        .count();
    if !files.is_empty() && images * 2 >= files.len() {
        return Ok(Format::Cbz);
    }
    Err(Reject::Archive)
}

/// Detects the format of a finished download from its bytes, in the contract's order; the content wins over any hint.
pub fn detect_book(path: &Path) -> Result<Format, Reject> {
    let mut head = Vec::new();
    std::fs::File::open(path)
        .and_then(|f| f.take(HEAD).read_to_end(&mut head))
        .map_err(|_| Reject::Unknown)?;
    if is_html(&head) {
        return Err(Reject::Html);
    }
    if head[..head.len().min(1024)].windows(5).any(|w| w == b"%PDF-") {
        return Ok(Format::Pdf);
    }
    if starts_with_at(&head, b"BOOKMOBI", 60) {
        return Ok(Format::Mobi);
    }
    if starts_with_at(&head, b"TPZ0", 0) || starts_with_at(&head, b"TPZ3", 0) {
        return Ok(Format::Azw);
    }
    if starts_with_at(&head, b"AT&TFORM", 0) {
        return Ok(Format::Djvu);
    }
    if starts_with_at(&head, b"{\\rtf", 0) {
        return Ok(Format::Rtf);
    }
    if starts_with_at(&head, b"Rar!\x1a\x07", 0) {
        return Ok(Format::Cbr);
    }
    if starts_with_at(&head, b"PK\x03\x04", 0) {
        return detect_zip(path);
    }
    if head[..head.len().min(4096)].windows(12).any(|w| w == b"<FictionBook") {
        return Ok(Format::Fb2);
    }
    if is_text(&head) {
        return Ok(Format::Txt);
    }
    Err(Reject::Unknown)
}

// ── Downloading ─────────────────────────────────────────────────────────────────────────────

/// Redirects followed by hand at most (a sixth is refused).
pub const MAX_REDIRECTS: usize = 5;

/// One answer of the server: the status, lower-case header names, and a body the caller reads (or not).
pub struct Hop<B> {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: B,
}

impl<B> Hop<B> {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(name))
            .map(|(_, v)| v.as_str())
    }
}

/// Why following the link stopped before an answer to read.
#[derive(Debug)]
pub enum Failure {
    /// The start address or a redirect target is local or private (refused before it is requested).
    PrivateAddress(String),
    /// A redirect target that is not http or https.
    BadScheme(String),
    TooManyRedirects,
    Fetch(yorin_net::NetError),
}

/// Follows redirects by hand from `start` (the entry's `headers`, lower or any case): http(s) only, the guard on
/// every hop before it is requested, at most [`MAX_REDIRECTS`], `authorization` dropped on a hop to another origin.
/// `fetch` makes one request without following redirects. Returns the final url and answer (any status that is not a
/// redirect with a `Location`).
pub async fn follow<B, F, Fut>(
    start: &str,
    headers: &[(String, String)],
    mut fetch: F,
) -> Result<(url::Url, Hop<B>), Failure>
where
    F: FnMut(url::Url, Vec<(String, String)>) -> Fut,
    Fut: std::future::Future<Output = Result<Hop<B>, yorin_net::NetError>>,
{
    let mut url = url::Url::parse(start).map_err(|_| Failure::BadScheme(start.to_string()))?;
    let start_origin = url.origin();
    let mut redirects = 0;
    loop {
        if !matches!(url.scheme(), "http" | "https") {
            return Err(Failure::BadScheme(url.scheme().to_string()));
        }
        if yorin_net::guard::check_url(&url).is_err() {
            return Err(Failure::PrivateAddress(url.host_str().unwrap_or_default().to_string()));
        }
        let mut sent = headers.to_vec();
        if url.origin() != start_origin {
            sent.retain(|(k, _)| !k.eq_ignore_ascii_case("authorization"));
        }
        let hop = fetch(url.clone(), sent).await.map_err(Failure::Fetch)?;
        let location = hop.header("location").map(str::to_string);
        if (300..400).contains(&hop.status) {
            if let Some(loc) = location {
                redirects += 1;
                if redirects > MAX_REDIRECTS {
                    return Err(Failure::TooManyRedirects);
                }
                url = url.join(&loc).map_err(|_| Failure::BadScheme(loc.clone()))?;
                continue;
            }
        }
        return Ok((url, hop));
    }
}

/// What a non-2xx final answer is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Refusal {
    /// It looks like a browser check: the user opens the check window.
    Challenge,
    /// The site's own block page (Cloudflare's "Sorry, you have been blocked"): no check passes it.
    Blocked,
    Http,
}

/// The runtime's browser-check test for a non-2xx answer (`looksLikeChallenge`); `text` is the start of the body.
pub fn classify_refusal(status: u16, headers: &[(String, String)], text: &str) -> Refusal {
    if !matches!(status, 403 | 429 | 503) {
        return Refusal::Http;
    }
    let header = |n: &str| {
        headers
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(n))
            .map(|(_, v)| v.as_str())
    };
    if header("cf-mitigated").is_some_and(|v| !v.is_empty()) {
        return Refusal::Challenge;
    }
    if yorin_net::is_block_page(headers, text.as_bytes()) {
        return Refusal::Blocked;
    }
    let server = header("server").unwrap_or_default().to_ascii_lowercase();
    let head: String = text.chars().take(4000).collect::<String>().to_lowercase();
    let marked = [
        "just a moment",
        "cf-chl",
        "challenge-platform",
        "attention required",
        "captcha",
        "ddos-guard",
        "enable javascript and cookies",
    ]
    .iter()
    .any(|m| head.contains(m));
    if marked || (server.contains("cloudflare") && status != 429) {
        Refusal::Challenge
    } else {
        Refusal::Http
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir() -> std::path::PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../../contracts/fixtures/novels/bookfiles")
    }

    #[test]
    fn signature_cases_match_the_contract() {
        let cases: serde_json::Value =
            serde_json::from_slice(&std::fs::read(dir().join("signature-cases.json")).unwrap()).unwrap();
        let cases = cases["cases"].as_array().unwrap();
        assert!(!cases.is_empty());
        for c in cases {
            let file = c["file"].as_str().unwrap();
            let got = match detect_book(&dir().join(file)) {
                Ok(f) => f.as_str(),
                Err(r) => r.as_str(),
            };
            assert_eq!(got, c["expected"].as_str().unwrap(), "{file} (hint {})", c["hint"]);
        }
    }

    #[test]
    fn a_missing_file_is_unknown() {
        assert_eq!(detect_book(&dir().join("missing.pdf")), Err(Reject::Unknown));
    }

    #[test]
    fn the_file_names_the_book_and_the_novel_fills_the_gaps() {
        let fallback = NovelFallback {
            title: "Novel Title".into(),
            author: Some("Novel Author".into()),
            description: Some("About.".into()),
            cover_url: Some("https://novels.example/c.jpg".into()),
        };
        let o = origin_for(
            7,
            "novel/a",
            "https://f.example/a.pdf",
            &fallback,
            &dir().join("valid.pdf"),
            Format::Pdf,
        );
        assert_eq!(o.url, "novel/a#file:https://f.example/a.pdf");
        assert_eq!(o.title.as_deref(), Some("Novel Title"));
        assert_eq!(o.author.as_deref(), Some("Novel Author"));
        assert!(o.own_entry);
        let e = origin_for(
            7,
            "novel/a",
            "https://f.example/a.epub",
            &fallback,
            &dir().join("valid.epub"),
            Format::Epub,
        );
        assert!(e.title.is_some());
        assert_eq!(e.description.as_deref(), Some("About."));
    }

    /// The contract's download cases on a fake server: the same `follow`, refusal and detection steps the app runs.
    #[tokio::test]
    async fn download_cases_match_the_contract() {
        use std::sync::{Arc, Mutex};
        let doc: serde_json::Value =
            serde_json::from_slice(&std::fs::read(dir().join("download-cases.json")).unwrap()).unwrap();
        let cases = doc["cases"].as_array().unwrap();
        assert!(cases.len() >= 15);
        for c in cases {
            let name = c["name"].as_str().unwrap();
            let responses = c["responses"].as_array().unwrap().clone();
            type Sent = Vec<(String, Vec<(String, String)>)>;
            let seen: Arc<Mutex<Sent>> = Arc::default();
            let log = seen.clone();
            let entry: Vec<(String, String)> = c["headers"]
                .as_object()
                .map(|h| {
                    h.iter()
                        .map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string()))
                        .collect()
                })
                .unwrap_or_default();
            let fetch = move |url: url::Url, headers: Vec<(String, String)>| {
                let responses = responses.clone();
                let log = log.clone();
                async move {
                    log.lock().unwrap().push((url.to_string(), headers));
                    let r = responses
                        .iter()
                        .find(|r| r["url"] == url.as_str())
                        .ok_or_else(|| yorin_net::NetError::Network(format!("no response for {url}")))?;
                    let body = match r["bodyFile"].as_str() {
                        Some(f) => std::fs::read(dir().join(f)).unwrap(),
                        None => r["body"].as_str().unwrap_or_default().as_bytes().to_vec(),
                    };
                    let headers = r["headers"]
                        .as_object()
                        .unwrap()
                        .iter()
                        .map(|(k, v)| (k.to_ascii_lowercase(), v.as_str().unwrap().to_string()))
                        .collect();
                    Ok(Hop {
                        status: r["status"].as_u64().unwrap() as u16,
                        headers,
                        body,
                    })
                }
            };
            let mut final_seen = None;
            let got = match follow(c["start"].as_str().unwrap(), &entry, fetch).await {
                Err(Failure::PrivateAddress(_)) => "reject:private-address".to_string(),
                Err(Failure::BadScheme(_)) => "reject:bad-scheme".to_string(),
                Err(Failure::TooManyRedirects) => "reject:too-many-redirects".to_string(),
                Err(Failure::Fetch(e)) => panic!("{name}: {e}"),
                Ok((url, hop)) => {
                    final_seen = Some((url.host_str().unwrap().to_string(), hop.status));
                    if !(200..300).contains(&hop.status) {
                        let text = String::from_utf8_lossy(&hop.body).into_owned();
                        match classify_refusal(hop.status, &hop.headers, &text) {
                            Refusal::Challenge => "reject:challenge".to_string(),
                            Refusal::Blocked => "reject:blocked".to_string(),
                            Refusal::Http => "reject:http".to_string(),
                        }
                    } else if hop
                        .header("content-length")
                        .and_then(|l| l.parse::<u64>().ok())
                        .is_some_and(|n| n > MAX_BOOK_FILE)
                        || hop.body.len() as u64 > MAX_BOOK_FILE
                    {
                        "reject:too-large".to_string()
                    } else {
                        let tmp = std::env::temp_dir().join(format!("yorin-dl-case-{}", std::process::id()));
                        std::fs::write(&tmp, &hop.body).unwrap();
                        let r = detect_book(&tmp);
                        let _ = std::fs::remove_file(&tmp);
                        match r {
                            Ok(f) => f.as_str().to_string(),
                            Err(r) => r.as_str().to_string(),
                        }
                    }
                }
            };
            assert_eq!(got, c["expected"].as_str().unwrap(), "{name}");
            if let Some(f) = c.get("final") {
                let (host, status) = final_seen.clone().unwrap();
                assert_eq!(
                    (host.as_str(), status as u64),
                    (f["host"].as_str().unwrap(), f["status"].as_u64().unwrap()),
                    "{name}"
                );
            }
            let seen = seen.lock().unwrap();
            let want = c["requests"].as_array().unwrap();
            assert_eq!(
                seen.iter().map(|(u, _)| u.as_str()).collect::<Vec<_>>(),
                want.iter().map(|r| r["url"].as_str().unwrap()).collect::<Vec<_>>(),
                "{name}: requests"
            );
            for (r, (_, sent)) in want.iter().zip(seen.iter()) {
                for (k, v) in r.get("headers").and_then(|h| h.as_object()).into_iter().flatten() {
                    let have = sent
                        .iter()
                        .find(|(n, _)| n.eq_ignore_ascii_case(k))
                        .map(|(_, v)| v.as_str());
                    assert_eq!(have, v.as_str(), "{name}: header {k}");
                }
            }
        }
    }

    #[test]
    fn the_web_page_message_names_host_and_status() {
        assert!(html_message("example.test", 200)
            .starts_with("The site sent a web page instead of the book (example.test, HTTP 200)."));
    }

    #[test]
    fn urls_name_the_file_after_the_novel() {
        assert_eq!(
            library_url("novel/short-tale", "https://files.example.org/a.epub"),
            "novel/short-tale#file:https://files.example.org/a.epub"
        );
    }
}
