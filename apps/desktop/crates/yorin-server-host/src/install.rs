//! Download, verify and unpack the server into `<app data>/yorin-server/`:
//!
//! ```text
//! installed.json            { "version", "exe" }  (exe relative to versions/<version>)
//! versions/<version>/...    the unpacked archive
//! downloads/                the archive while it downloads; deleted after unpacking or on a bad checksum
//! ```
//!
//! A download that fails its SHA-256 is deleted, never unpacked. Only one version is kept.

use std::{
    fs,
    io::{Read, Write},
    path::{Component, Path, PathBuf},
};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::{
    fetch::{Fetch, Progress},
    manifest::{Asset, Manifest},
    HostError,
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Installed {
    pub version: String,
    pub exe: PathBuf,
}

#[derive(Serialize, Deserialize)]
struct Record {
    version: String,
    exe: String,
}

/// The server installed under `root`, when its launcher is still there.
pub fn installed(root: &Path) -> Option<Installed> {
    let record: Record = serde_json::from_slice(&fs::read(root.join("installed.json")).ok()?).ok()?;
    let exe = root.join("versions").join(&record.version).join(&record.exe);
    exe.is_file().then_some(Installed {
        version: record.version,
        exe,
    })
}

/// Reads and parses the manifest at `manifest_url`.
pub async fn read_manifest(fetch: &dyn Fetch, manifest_url: &str) -> Result<Manifest, HostError> {
    Manifest::parse(&fetch.get(manifest_url).await?)
}

/// Downloads `asset`, checks its checksum, unpacks it and records it. Returns the installed server.
pub async fn install(
    fetch: &dyn Fetch,
    root: &Path,
    manifest_url: &str,
    manifest: &Manifest,
    asset: &Asset,
    progress: Progress<'_>,
) -> Result<Installed, HostError> {
    let url = Manifest::asset_url(manifest_url, asset)?;
    let name = url
        .rsplit('/')
        .next()
        .unwrap_or("server")
        .split('?')
        .next()
        .unwrap_or("server");
    let downloads = root.join("downloads");
    let archive = downloads.join(name);
    let _ = fs::remove_file(&archive);
    let result = download_and_unpack(fetch, root, &url, &archive, manifest, asset, progress).await;
    let _ = fs::remove_file(&archive);
    result
}

async fn download_and_unpack(
    fetch: &dyn Fetch,
    root: &Path,
    url: &str,
    archive: &Path,
    manifest: &Manifest,
    asset: &Asset,
    progress: Progress<'_>,
) -> Result<Installed, HostError> {
    fetch.download(url, archive, progress).await?;
    let (archive_owned, expected) = (archive.to_path_buf(), asset.sha256.trim().to_ascii_lowercase());
    let (root, version) = (root.to_path_buf(), manifest.version.clone());
    tokio::task::spawn_blocking(move || {
        let actual = sha256_file(&archive_owned)?;
        if actual != expected {
            return Err(HostError::Checksum { expected, actual });
        }
        unpack_into(&root, &version, &archive_owned)
    })
    .await
    .map_err(|e| HostError::Unpack(e.to_string()))?
}

pub fn sha256_file(path: &Path) -> Result<String, HostError> {
    let mut file = fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hasher.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

fn unpack_into(root: &Path, version: &str, archive: &Path) -> Result<Installed, HostError> {
    if version.is_empty() || version.contains(['/', '\\']) || version.starts_with('.') {
        return Err(HostError::Unpack(format!("bad version {version}")));
    }
    let versions = root.join("versions");
    let staging = versions.join(format!(".{version}.tmp"));
    let target = versions.join(version);
    let _ = fs::remove_dir_all(&staging);
    fs::create_dir_all(&staging)?;
    let unpacked = unpack_archive(archive, &staging).and_then(|_| {
        find_launcher(&staging).ok_or_else(|| HostError::Unpack("the archive has no bin/yorin-server launcher".into()))
    });
    let relative = match unpacked {
        Ok(rel) => rel,
        Err(e) => {
            let _ = fs::remove_dir_all(&staging);
            return Err(e);
        }
    };
    let _ = fs::remove_dir_all(&target);
    fs::rename(&staging, &target)?;
    let exe = target.join(&relative);
    let record = serde_json::to_vec(&Record {
        version: version.into(),
        exe: relative.to_string_lossy().replace('\\', "/"),
    })
    .map_err(|e| HostError::Io(e.to_string()))?;
    let tmp = root.join("installed.json.tmp");
    fs::File::create(&tmp)?.write_all(&record)?;
    fs::rename(&tmp, root.join("installed.json"))?;
    // One version only: the previous ones are not needed any more.
    if let Ok(entries) = fs::read_dir(&versions) {
        for e in entries.flatten() {
            if e.file_name() != std::ffi::OsStr::new(version) {
                let _ = fs::remove_dir_all(e.path());
            }
        }
    }
    Ok(Installed {
        version: version.into(),
        exe,
    })
}

fn unpack_archive(archive: &Path, dest: &Path) -> Result<(), HostError> {
    let mut magic = [0u8; 4];
    let n = fs::File::open(archive)?.read(&mut magic)?;
    let err = |e: &dyn std::fmt::Display| HostError::Unpack(e.to_string());
    if n >= 2 && &magic[..2] == b"PK" {
        let mut zip = zip::ZipArchive::new(fs::File::open(archive)?).map_err(|e| err(&e))?;
        for i in 0..zip.len() {
            let mut entry = zip.by_index(i).map_err(|e| err(&e))?;
            // `enclosed_name` is None for an entry that climbs out of the folder (zip-slip).
            let Some(rel) = entry.enclosed_name() else {
                return Err(HostError::Unpack(format!("unsafe path {:?}", entry.name())));
            };
            let out = dest.join(rel);
            if entry.is_dir() {
                fs::create_dir_all(&out)?;
                continue;
            }
            if let Some(parent) = out.parent() {
                fs::create_dir_all(parent)?;
            }
            let mut file = fs::File::create(&out)?;
            std::io::copy(&mut entry, &mut file)?;
            #[cfg(unix)]
            if let Some(mode) = entry.unix_mode() {
                use std::os::unix::fs::PermissionsExt;
                fs::set_permissions(&out, fs::Permissions::from_mode(mode & 0o777))?;
            }
        }
        Ok(())
    } else if n >= 2 && magic[..2] == [0x1f, 0x8b] {
        let gz = flate2::read::GzDecoder::new(fs::File::open(archive)?);
        let mut tar = tar::Archive::new(gz);
        tar.set_preserve_permissions(true);
        for entry in tar.entries().map_err(|e| err(&e))? {
            let mut entry = entry.map_err(|e| err(&e))?;
            // `unpack_in` refuses paths that leave `dest` and says so with `false`.
            if !entry.unpack_in(dest).map_err(|e| err(&e))? {
                return Err(HostError::Unpack("unsafe path in the archive".into()));
            }
        }
        Ok(())
    } else {
        Err(HostError::Unpack("it is neither a zip nor a tar.gz".into()))
    }
}

/// `bin/yorin-server`, `bin/yorin-server.bat` or `.exe` under `dir` (at most four levels down), relative to it.
fn find_launcher(dir: &Path) -> Option<PathBuf> {
    fn walk(base: &Path, dir: &Path, depth: u32) -> Option<PathBuf> {
        let mut subdirs = vec![];
        for e in fs::read_dir(dir).ok()?.flatten() {
            let path = e.path();
            if path.is_dir() {
                subdirs.push(path);
                continue;
            }
            let name = e.file_name().to_string_lossy().to_ascii_lowercase();
            let in_bin = dir.file_name().is_some_and(|n| n == "bin");
            if in_bin && matches!(name.as_str(), "yorin-server" | "yorin-server.bat" | "yorin-server.exe") {
                #[cfg(unix)]
                if name == "yorin-server" {
                    use std::os::unix::fs::PermissionsExt;
                    let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o755));
                }
                return path.strip_prefix(base).ok().map(Path::to_path_buf);
            }
        }
        if depth == 0 {
            return None;
        }
        subdirs.sort();
        subdirs.into_iter().find_map(|d| walk(base, &d, depth - 1))
    }
    let found = walk(dir, dir, 4)?;
    // Never a path that leaves the folder.
    found
        .components()
        .all(|c| matches!(c, Component::Normal(_)))
        .then_some(found)
}

#[cfg(test)]
mod tests {
    use std::io::Write;

    use super::*;
    use crate::fetch::DefaultFetch;

    fn zip_with(files: &[(&str, &[u8], u32)]) -> Vec<u8> {
        let mut buf = std::io::Cursor::new(Vec::new());
        {
            let mut w = zip::ZipWriter::new(&mut buf);
            for (name, data, mode) in files {
                let opts = zip::write::SimpleFileOptions::default().unix_permissions(*mode);
                w.start_file(*name, opts).unwrap();
                w.write_all(data).unwrap();
            }
            w.finish().unwrap();
        }
        buf.into_inner()
    }

    fn tar_gz_with(files: &[(&str, &[u8])]) -> Vec<u8> {
        let gz = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::fast());
        let mut b = tar::Builder::new(gz);
        for (name, data) in files {
            let mut h = tar::Header::new_gnu();
            h.set_size(data.len() as u64);
            h.set_mode(0o755);
            h.set_cksum();
            b.append_data(&mut h, name, *data).unwrap();
        }
        b.into_inner().unwrap().finish().unwrap()
    }

    fn sha(bytes: &[u8]) -> String {
        Sha256::digest(bytes).iter().map(|b| format!("{b:02x}")).collect()
    }

    struct Release {
        dir: tempfile::TempDir,
        manifest_url: String,
        manifest: Manifest,
    }

    fn release(archive_name: &str, bytes: &[u8], sha256: &str) -> Release {
        let dir = tempfile::tempdir().unwrap();
        fs::write(dir.path().join(archive_name), bytes).unwrap();
        let manifest = Manifest {
            version: "1.0.0".into(),
            suwayomi_bytes: None,
            assets: vec![Asset {
                os: "macos".into(),
                arch: "aarch64".into(),
                url: archive_name.into(),
                sha256: sha256.into(),
                size: bytes.len() as u64,
            }],
        };
        let manifest_url = format!("file://{}/manifest.json", dir.path().display());
        Release {
            dir,
            manifest_url,
            manifest,
        }
    }

    #[tokio::test]
    async fn installs_a_zip_and_finds_the_launcher() {
        let bytes = zip_with(&[
            ("yorin-server/bin/yorin-server", b"#!/bin/sh\nexit 0\n", 0o644),
            ("yorin-server/lib/a.jar", b"jar", 0o644),
        ]);
        let r = release("s.zip", &bytes, &sha(&bytes));
        let root = tempfile::tempdir().unwrap();
        let progress = |_: u64, _: Option<u64>| {};
        let asset = r.manifest.assets[0].clone();
        let got = install(
            &DefaultFetch::new().unwrap(),
            root.path(),
            &r.manifest_url,
            &r.manifest,
            &asset,
            &progress,
        )
        .await
        .unwrap();
        assert_eq!(got.version, "1.0.0");
        assert!(got.exe.ends_with("versions/1.0.0/yorin-server/bin/yorin-server"));
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_ne!(
                fs::metadata(&got.exe).unwrap().permissions().mode() & 0o100,
                0,
                "launcher is executable"
            );
        }
        assert_eq!(installed(root.path()), Some(got));
        assert!(!root.path().join("downloads/s.zip").exists(), "the archive is deleted");
        drop(r.dir);
    }

    #[tokio::test]
    async fn installs_a_tar_gz() {
        let bytes = tar_gz_with(&[("yorin-server/bin/yorin-server", b"#!/bin/sh\n")]);
        let r = release("s.tar.gz", &bytes, &sha(&bytes));
        let root = tempfile::tempdir().unwrap();
        let asset = r.manifest.assets[0].clone();
        let got = install(
            &DefaultFetch::new().unwrap(),
            root.path(),
            &r.manifest_url,
            &r.manifest,
            &asset,
            &|_, _| {},
        )
        .await
        .unwrap();
        assert!(got.exe.is_file());
    }

    #[tokio::test]
    async fn a_wrong_checksum_deletes_the_download_and_installs_nothing() {
        let bytes = zip_with(&[("bin/yorin-server", b"x", 0o755)]);
        let r = release("s.zip", &bytes, &"0".repeat(64));
        let root = tempfile::tempdir().unwrap();
        let asset = r.manifest.assets[0].clone();
        let err = install(
            &DefaultFetch::new().unwrap(),
            root.path(),
            &r.manifest_url,
            &r.manifest,
            &asset,
            &|_, _| {},
        )
        .await
        .unwrap_err();
        assert!(matches!(err, HostError::Checksum { .. }), "{err:?}");
        assert!(installed(root.path()).is_none());
        assert!(!root.path().join("downloads/s.zip").exists());
        assert!(!root.path().join("versions/1.0.0").exists());
    }

    #[tokio::test]
    async fn an_entry_that_climbs_out_of_the_folder_is_refused() {
        let bytes = zip_with(&[("../evil", b"x", 0o755), ("bin/yorin-server", b"x", 0o755)]);
        let r = release("s.zip", &bytes, &sha(&bytes));
        let root = tempfile::tempdir().unwrap();
        let asset = r.manifest.assets[0].clone();
        let err = install(
            &DefaultFetch::new().unwrap(),
            root.path(),
            &r.manifest_url,
            &r.manifest,
            &asset,
            &|_, _| {},
        )
        .await
        .unwrap_err();
        assert!(matches!(err, HostError::Unpack(_)), "{err:?}");
        assert!(installed(root.path()).is_none());
        assert!(!root.path().join("versions/evil").exists());
    }

    #[tokio::test]
    async fn an_archive_without_a_launcher_is_refused() {
        let bytes = zip_with(&[("readme.txt", b"x", 0o644)]);
        let r = release("s.zip", &bytes, &sha(&bytes));
        let root = tempfile::tempdir().unwrap();
        let asset = r.manifest.assets[0].clone();
        let err = install(
            &DefaultFetch::new().unwrap(),
            root.path(),
            &r.manifest_url,
            &r.manifest,
            &asset,
            &|_, _| {},
        )
        .await
        .unwrap_err();
        assert!(matches!(err, HostError::Unpack(_)));
        assert!(
            !root.path().join("versions/.1.0.0.tmp").exists(),
            "staging is cleaned up"
        );
    }

    #[tokio::test]
    async fn a_missing_download_is_a_download_error() {
        let r = release("s.zip", b"x", "00");
        let root = tempfile::tempdir().unwrap();
        let mut asset = r.manifest.assets[0].clone();
        asset.url = "missing.zip".into();
        let err = install(
            &DefaultFetch::new().unwrap(),
            root.path(),
            &r.manifest_url,
            &r.manifest,
            &asset,
            &|_, _| {},
        )
        .await
        .unwrap_err();
        assert!(matches!(err, HostError::Download(_)), "{err:?}");
    }

    #[tokio::test]
    async fn reading_the_manifest_through_file_urls() {
        let r = release("s.zip", b"x", "00");
        fs::write(
            r.dir.path().join("manifest.json"),
            serde_json::to_vec(&r.manifest).unwrap(),
        )
        .unwrap();
        let m = read_manifest(&DefaultFetch::new().unwrap(), &r.manifest_url)
            .await
            .unwrap();
        assert_eq!(m, r.manifest);
    }
}
