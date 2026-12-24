//! The model download: HTTP into the app's data folder (never the cache), resumable with `Range`, and checked
//! (size and SHA-256) before the file counts. A partial file stays after a dropped connection so Retry resumes;
//! cancel and a failed check delete it.

use std::collections::HashMap;
use std::future::Future;
use std::path::{Path, PathBuf};
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use sha2::{Digest, Sha256};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use crate::catalogue::Model;

pub type BoxFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

/// The body of a response, chunk by chunk.
pub trait Body: Send {
    fn next(&mut self) -> BoxFuture<'_, Result<Option<Vec<u8>>, String>>;
}

pub struct Opened {
    /// 200 (the whole file), 206 (from the offset), 416 (the offset is past the end).
    pub status: u16,
    pub body: Box<dyn Body>,
}

/// Where the bytes come from; the app's is HTTP, the tests' is a fake.
pub trait Source: Send + Sync {
    /// GET `url` with `Range: bytes=<offset>-` when `offset` is above 0.
    fn open<'a>(&'a self, url: &'a str, offset: u64) -> BoxFuture<'a, Result<Opened, String>>;
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum DownloadError {
    #[error("{0}")]
    Network(String),
    #[error("The server answered {0}.")]
    Status(u16),
    #[error("The downloaded file did not match its checksum.")]
    Integrity,
    #[error("Cancelled")]
    Cancelled,
    #[error("Not enough space")]
    NoSpace,
    #[error("{0}")]
    Io(String),
}

/// The disk (or quota) is full: `StorageFull`, or the raw ENOSPC (28) / Windows ERROR_DISK_FULL (112) /
/// ERROR_HANDLE_DISK_FULL (39).
pub fn is_disk_full(e: &std::io::Error) -> bool {
    e.kind() == std::io::ErrorKind::StorageFull || matches!(e.raw_os_error(), Some(28 | 39 | 112))
}

fn io(e: std::io::Error) -> DownloadError {
    DownloadError::Io(e.to_string())
}

pub fn final_path(dir: &Path, m: &Model) -> PathBuf {
    dir.join(m.file_name())
}

fn part_path(dir: &Path, m: &Model) -> PathBuf {
    dir.join(format!("{}.part", m.file_name()))
}

/// The model file, when it is fully downloaded (and was verified when it got its name).
pub fn installed(dir: &Path, m: &Model) -> Option<PathBuf> {
    let p = final_path(dir, m);
    (std::fs::metadata(&p).ok()?.len() == m.bytes).then_some(p)
}

/// Deletes the model and any partial download; an error when a file is still there (on Windows a file that is
/// still mapped by the model cannot be deleted).
pub fn remove(dir: &Path, m: &Model) -> std::io::Result<()> {
    let mut result = Ok(());
    for p in [final_path(dir, m), part_path(dir, m)] {
        match std::fs::remove_file(&p) {
            Ok(()) => {}
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(e) => result = Err(e),
        }
    }
    result
}

/// Downloads `m` into `dir` and returns its path. `progress(done, total)` is called per chunk.
pub async fn download(
    m: &Model,
    dir: &Path,
    source: &dyn Source,
    cancel: &AtomicBool,
    mut progress: impl FnMut(u64, u64) + Send,
) -> Result<PathBuf, DownloadError> {
    if let Some(p) = installed(dir, m) {
        return Ok(p);
    }
    tokio::fs::create_dir_all(dir).await.map_err(io)?;
    let (target, part) = (final_path(dir, m), part_path(dir, m));
    let _ = tokio::fs::remove_file(&target).await; // wrong size
    let mut have = tokio::fs::metadata(&part).await.map(|x| x.len()).unwrap_or(0);
    if have > m.bytes {
        let _ = tokio::fs::remove_file(&part).await;
        have = 0;
    }
    let mut opened = source.open(&m.url, have).await.map_err(DownloadError::Network)?;
    if opened.status == 416 && have > 0 {
        // The partial file is not a prefix of what the server has: start again.
        let _ = tokio::fs::remove_file(&part).await;
        have = 0;
        opened = source.open(&m.url, 0).await.map_err(DownloadError::Network)?;
    }
    let mut hash = Sha256::new();
    let mut out = match opened.status {
        206 if have > 0 => {
            let mut f = tokio::fs::File::open(&part).await.map_err(io)?;
            let mut buf = vec![0u8; 1 << 20];
            loop {
                let n = f.read(&mut buf).await.map_err(io)?;
                if n == 0 {
                    break;
                }
                hash.update(&buf[..n]);
            }
            tokio::fs::OpenOptions::new()
                .append(true)
                .open(&part)
                .await
                .map_err(io)?
        }
        200 | 206 => {
            have = 0;
            tokio::fs::File::create(&part).await.map_err(io)?
        }
        s => return Err(DownloadError::Status(s)),
    };
    let mut done = have;
    progress(done, m.bytes);
    loop {
        if cancel.load(Ordering::Relaxed) {
            drop(out);
            let _ = tokio::fs::remove_file(&part).await;
            return Err(DownloadError::Cancelled);
        }
        let chunk = match opened.body.next().await {
            Ok(Some(c)) => c,
            Ok(None) => break,
            Err(e) => {
                let _ = out.flush().await;
                return Err(DownloadError::Network(e));
            }
        };
        done += chunk.len() as u64;
        if done > m.bytes {
            drop(out);
            let _ = tokio::fs::remove_file(&part).await;
            return Err(DownloadError::Integrity);
        }
        hash.update(&chunk);
        if let Err(e) = out.write_all(&chunk).await {
            if is_disk_full(&e) {
                // Keeping a multi-GB part that cannot grow helps nobody.
                drop(out);
                let _ = tokio::fs::remove_file(&part).await;
                return Err(DownloadError::NoSpace);
            }
            return Err(io(e));
        }
        progress(done, m.bytes);
    }
    out.flush().await.map_err(io)?;
    drop(out);
    if done != m.bytes {
        // The connection ended early: keep the part, Retry resumes it.
        return Err(DownloadError::Network(
            "The connection closed before the download finished.".into(),
        ));
    }
    let got: String = hash.finalize().iter().map(|b| format!("{b:02x}")).collect();
    if !got.eq_ignore_ascii_case(&m.sha256) {
        let _ = tokio::fs::remove_file(&part).await;
        return Err(DownloadError::Integrity);
    }
    tokio::fs::rename(&part, &target).await.map_err(io)?;
    Ok(target)
}

/// The downloads in progress, for the list and for Cancel.
#[derive(Default)]
pub struct Downloads {
    active: Mutex<HashMap<String, Active>>,
}

struct Active {
    done: u64,
    total: u64,
    cancel: Arc<AtomicBool>,
}

impl Downloads {
    /// Starts tracking `id`; `None` when it is already downloading.
    pub fn begin(&self, id: &str, total: u64) -> Option<Arc<AtomicBool>> {
        let mut a = self.active.lock().unwrap_or_else(|e| e.into_inner());
        if a.contains_key(id) {
            return None;
        }
        let cancel = Arc::new(AtomicBool::new(false));
        a.insert(
            id.to_string(),
            Active {
                done: 0,
                total,
                cancel: cancel.clone(),
            },
        );
        Some(cancel)
    }

    pub fn progress(&self, id: &str, done: u64, total: u64) {
        if let Some(x) = self.active.lock().unwrap_or_else(|e| e.into_inner()).get_mut(id) {
            x.done = done;
            x.total = total;
        }
    }

    /// `(done, total)` while `id` downloads.
    pub fn get(&self, id: &str) -> Option<(u64, u64)> {
        self.active
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(id)
            .map(|x| (x.done, x.total))
    }

    pub fn cancel(&self, id: &str) -> bool {
        match self.active.lock().unwrap_or_else(|e| e.into_inner()).get(id) {
            Some(x) => {
                x.cancel.store(true, Ordering::Relaxed);
                true
            }
            None => false,
        }
    }

    pub fn finish(&self, id: &str) {
        self.active.lock().unwrap_or_else(|e| e.into_inner()).remove(id);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A fake server for `data`: honours Range unless `ignore_range`, can drop the connection after `cut` bytes.
    struct Fake {
        data: Vec<u8>,
        ignore_range: bool,
        cut: Option<usize>,
        calls: Mutex<Vec<u64>>,
    }

    struct FakeBody {
        chunks: Vec<Vec<u8>>,
        fail_at_end: bool,
    }

    impl Body for FakeBody {
        fn next(&mut self) -> BoxFuture<'_, Result<Option<Vec<u8>>, String>> {
            Box::pin(async move {
                if self.chunks.is_empty() {
                    return if self.fail_at_end {
                        Err("connection reset".into())
                    } else {
                        Ok(None)
                    };
                }
                Ok(Some(self.chunks.remove(0)))
            })
        }
    }

    impl Source for Fake {
        fn open<'a>(&'a self, _url: &'a str, offset: u64) -> BoxFuture<'a, Result<Opened, String>> {
            Box::pin(async move {
                self.calls.lock().unwrap().push(offset);
                if offset > self.data.len() as u64 {
                    return Ok(Opened {
                        status: 416,
                        body: Box::new(FakeBody {
                            chunks: vec![],
                            fail_at_end: false,
                        }),
                    });
                }
                let (status, from) = if offset > 0 && !self.ignore_range {
                    (206, offset as usize)
                } else {
                    (200, 0)
                };
                let mut bytes = self.data[from..].to_vec();
                let cut = self.cut.is_some_and(|c| c < bytes.len());
                if let Some(c) = self.cut {
                    bytes.truncate(c);
                }
                Ok(Opened {
                    status,
                    body: Box::new(FakeBody {
                        chunks: bytes.chunks(7).map(<[u8]>::to_vec).collect(),
                        fail_at_end: cut,
                    }),
                })
            })
        }
    }

    fn model_for(data: &[u8]) -> Model {
        let sha: String = Sha256::digest(data).iter().map(|b| format!("{b:02x}")).collect();
        Model {
            id: "t".into(),
            name: "T".into(),
            blurb: String::new(),
            url: "https://example.invalid/t.gguf".into(),
            bytes: data.len() as u64,
            sha256: sha,
            licence: String::new(),
            min_memory_gb: 1,
            context: 1024,
            no_think: false,
        }
    }

    fn fake(data: &[u8]) -> Fake {
        Fake {
            data: data.to_vec(),
            ignore_range: false,
            cut: None,
            calls: Mutex::new(vec![]),
        }
    }

    fn tmp(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("yorin-llm-test-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        d
    }

    fn data() -> Vec<u8> {
        (0..1000u32).map(|i| (i * 31 % 251) as u8).collect()
    }

    #[test]
    fn a_full_disk_is_recognised() {
        assert!(is_disk_full(&std::io::Error::from(std::io::ErrorKind::StorageFull)));
        assert!(is_disk_full(&std::io::Error::from_raw_os_error(if cfg!(windows) {
            112
        } else {
            28
        })));
        assert!(!is_disk_full(&std::io::Error::from(
            std::io::ErrorKind::PermissionDenied
        )));
    }

    #[test]
    fn remove_reports_what_stays() {
        let d = data();
        let (m, dir) = (model_for(&d), tmp("remove"));
        std::fs::create_dir_all(&dir).unwrap();
        assert!(remove(&dir, &m).is_ok()); // nothing there
        std::fs::write(part_path(&dir, &m), b"x").unwrap();
        assert!(remove(&dir, &m).is_ok());
        assert!(!part_path(&dir, &m).exists());
        // A directory in the file's place cannot be removed as a file.
        std::fs::create_dir_all(final_path(&dir, &m)).unwrap();
        assert!(remove(&dir, &m).is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn downloads_and_verifies() {
        let d = data();
        let (m, dir) = (model_for(&d), tmp("ok"));
        let seen = Mutex::new(vec![]);
        let p = download(&m, &dir, &fake(&d), &AtomicBool::new(false), |done, total| {
            seen.lock().unwrap().push((done, total));
        })
        .await
        .unwrap();
        assert_eq!(std::fs::read(&p).unwrap(), d);
        assert!(!part_path(&dir, &m).exists());
        assert_eq!(seen.lock().unwrap().last(), Some(&(1000, 1000)));
        assert!(installed(&dir, &m).is_some());
        // Already there: no request at all.
        let f = fake(&d);
        download(&m, &dir, &f, &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap();
        assert!(f.calls.lock().unwrap().is_empty());
        let _ = remove(&dir, &m);
        assert!(installed(&dir, &m).is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn resumes_after_a_dropped_connection() {
        let d = data();
        let (m, dir) = (model_for(&d), tmp("resume"));
        let mut f = fake(&d);
        f.cut = Some(400);
        let e = download(&m, &dir, &f, &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap_err();
        assert!(matches!(e, DownloadError::Network(_)));
        assert_eq!(
            std::fs::metadata(part_path(&dir, &m)).unwrap().len(),
            400,
            "partial kept for Retry"
        );
        let f = fake(&d);
        let p = download(&m, &dir, &f, &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap();
        assert_eq!(*f.calls.lock().unwrap(), vec![400]);
        assert_eq!(std::fs::read(p).unwrap(), d);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn restarts_when_the_server_ignores_range_or_the_part_is_wrong() {
        let d = data();
        let (m, dir) = (model_for(&d), tmp("range"));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(part_path(&dir, &m), vec![9u8; 300]).unwrap();
        let mut f = fake(&d);
        f.ignore_range = true;
        let p = download(&m, &dir, &f, &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap();
        assert_eq!(std::fs::read(p).unwrap(), d);
        // A part longer than the file (416 on the server): start from zero.
        let _ = remove(&dir, &m);
        std::fs::write(part_path(&dir, &m), vec![9u8; 5000]).unwrap();
        let p = download(&m, &dir, &fake(&d), &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap();
        assert_eq!(std::fs::read(p).unwrap(), d);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn a_wrong_checksum_deletes_the_file() {
        let d = data();
        let (mut m, dir) = (model_for(&d), tmp("sha"));
        m.sha256 = "0".repeat(64);
        let e = download(&m, &dir, &fake(&d), &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap_err();
        assert_eq!(e, DownloadError::Integrity);
        assert!(!part_path(&dir, &m).exists());
        assert!(!final_path(&dir, &m).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn a_resumed_file_is_verified_as_a_whole() {
        let d = data();
        let (m, dir) = (model_for(&d), tmp("resume-bad"));
        std::fs::create_dir_all(&dir).unwrap();
        // A part that is not the file's beginning: size fits, the hash does not.
        std::fs::write(part_path(&dir, &m), vec![1u8; 200]).unwrap();
        let e = download(&m, &dir, &fake(&d), &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap_err();
        assert_eq!(e, DownloadError::Integrity);
        assert!(!part_path(&dir, &m).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn cancel_deletes_the_part() {
        let d = data();
        let (m, dir) = (model_for(&d), tmp("cancel"));
        let cancel = AtomicBool::new(false);
        let e = download(&m, &dir, &fake(&d), &cancel, |done, _| {
            if done > 100 {
                cancel.store(true, Ordering::Relaxed);
            }
        })
        .await
        .unwrap_err();
        assert_eq!(e, DownloadError::Cancelled);
        assert!(!part_path(&dir, &m).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn other_statuses_fail() {
        struct Bad;
        impl Source for Bad {
            fn open<'a>(&'a self, _: &'a str, _: u64) -> BoxFuture<'a, Result<Opened, String>> {
                Box::pin(async {
                    Ok(Opened {
                        status: 404,
                        body: Box::new(FakeBody {
                            chunks: vec![],
                            fail_at_end: false,
                        }),
                    })
                })
            }
        }
        let d = data();
        let (m, dir) = (model_for(&d), tmp("404"));
        let e = download(&m, &dir, &Bad, &AtomicBool::new(false), |_, _| {})
            .await
            .unwrap_err();
        assert_eq!(e, DownloadError::Status(404));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn tracker() {
        let t = Downloads::default();
        let c = t.begin("a", 10).unwrap();
        assert!(t.begin("a", 10).is_none(), "one download per model");
        t.progress("a", 4, 10);
        assert_eq!(t.get("a"), Some((4, 10)));
        assert!(t.cancel("a") && c.load(Ordering::Relaxed));
        t.finish("a");
        assert_eq!(t.get("a"), None);
        assert!(!t.cancel("a"));
    }
}
