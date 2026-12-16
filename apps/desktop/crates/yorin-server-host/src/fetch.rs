//! Downloads: `file://` (development manifests) and http(s) (release assets, which redirect to a CDN), with progress.

use std::{future::Future, path::Path, pin::Pin, time::Duration};

use tokio::io::AsyncWriteExt;

use crate::HostError;

pub type BoxFut<'a, T> = Pin<Box<dyn Future<Output = Result<T, HostError>> + Send + 'a>>;
/// Called with the bytes so far and the total, when known.
pub type Progress<'a> = &'a (dyn Fn(u64, Option<u64>) + Send + Sync);

pub trait Fetch: Send + Sync {
    /// A small document (the manifest) in memory.
    fn get<'a>(&'a self, url: &'a str) -> BoxFut<'a, Vec<u8>>;
    /// A big file straight to `dest`.
    fn download<'a>(&'a self, url: &'a str, dest: &'a Path, progress: Progress<'a>) -> BoxFut<'a, ()>;
}

pub struct DefaultFetch {
    http: reqwest::Client,
}

impl DefaultFetch {
    pub fn new() -> Result<Self, HostError> {
        yorin_net::install_crypto_provider();
        let http = reqwest::Client::builder()
            .no_proxy()
            .connect_timeout(Duration::from_secs(15))
            .read_timeout(Duration::from_secs(60))
            .user_agent("Yorin-Desktop")
            .build()
            .map_err(|e| HostError::Download(e.to_string()))?;
        Ok(Self { http })
    }
}

fn file_path(url: &str) -> Option<std::path::PathBuf> {
    url::Url::parse(url)
        .ok()
        .filter(|u| u.scheme() == "file")?
        .to_file_path()
        .ok()
}

impl Fetch for DefaultFetch {
    fn get<'a>(&'a self, url: &'a str) -> BoxFut<'a, Vec<u8>> {
        Box::pin(async move {
            if let Some(path) = file_path(url) {
                return tokio::fs::read(&path)
                    .await
                    .map_err(|e| HostError::Download(format!("{}: {e}", path.display())));
            }
            let resp = self
                .http
                .get(url)
                .send()
                .await
                .map_err(|e| HostError::Download(e.to_string()))?;
            if !resp.status().is_success() {
                return Err(HostError::Download(format!(
                    "{url} answered {}",
                    resp.status().as_u16()
                )));
            }
            resp.bytes()
                .await
                .map(|b| b.to_vec())
                .map_err(|e| HostError::Download(e.to_string()))
        })
    }

    fn download<'a>(&'a self, url: &'a str, dest: &'a Path, progress: Progress<'a>) -> BoxFut<'a, ()> {
        Box::pin(async move {
            if let Some(parent) = dest.parent() {
                tokio::fs::create_dir_all(parent).await?;
            }
            if let Some(path) = file_path(url) {
                let total = tokio::fs::metadata(&path)
                    .await
                    .map_err(|e| HostError::Download(format!("{}: {e}", path.display())))?
                    .len();
                progress(0, Some(total));
                tokio::fs::copy(&path, dest).await?;
                progress(total, Some(total));
                return Ok(());
            }
            let mut resp = self
                .http
                .get(url)
                .send()
                .await
                .map_err(|e| HostError::Download(e.to_string()))?;
            if !resp.status().is_success() {
                return Err(HostError::Download(format!(
                    "{url} answered {}",
                    resp.status().as_u16()
                )));
            }
            let total = resp.content_length();
            let mut file = tokio::fs::File::create(dest).await?;
            let mut done = 0u64;
            progress(0, total);
            while let Some(chunk) = resp.chunk().await.map_err(|e| HostError::Download(e.to_string()))? {
                file.write_all(&chunk).await?;
                done += chunk.len() as u64;
                progress(done, total);
            }
            file.flush().await?;
            Ok(())
        })
    }
}
