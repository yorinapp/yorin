//! Reading text off manga and comic pages in Japanese, Chinese and Korean (Latin text uses the app's own live-text
//! models, `live_text.rs`). Tesseract runs in the web view (`src/lib/translation/manga/ocr.ts`, WebAssembly, offline);
//! its language data (Tesseract's "fast" LSTM models, 2 to 4 MB a language) is downloaded here, once, into
//! `<app data>/ocr-models/tessdata/`, checked against a pinned SHA-256, and served to the web view by the `yorin://`
//! protocol (`tessdata/<language>.traineddata`), so the web view makes no request of its own.

use std::path::{Path, PathBuf};

use serde::Serialize;
use sha2::{Digest, Sha256};
use specta::Type;
use tauri::{AppHandle, Emitter, Manager};

use crate::commands::AppError;

pub const EVENT_PROGRESS: &str = "translation://ocr-progress";
/// tessdata_fast, release 4.1.0 (Apache-2.0).
const BASE: &str = "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/4.1.0/";

struct File {
    name: &'static str,
    bytes: u64,
    sha256: &'static str,
}

const JPN_VERT: File = File {
    name: "jpn_vert",
    bytes: 3_037_480,
    sha256: "bf1e2640954691797e2dc14f38533e601b59ee37958698ae0f0b81dc6f09c71b",
};
const JPN: File = File {
    name: "jpn",
    bytes: 2_471_260,
    sha256: "1f5de9236d2e85f5fdf4b3c500f2d4926f8d9449f28f5394472d9e8d83b91b4d",
};
const ENG: File = File {
    name: "eng",
    bytes: 4_113_088,
    sha256: "7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2",
};
const KOR: File = File {
    name: "kor",
    bytes: 1_677_415,
    sha256: "6b85e11d9bbf07863b97b3523b1b112844c43e713df8b66418a081fd1060b3b2",
};
const CHI_SIM: File = File {
    name: "chi_sim",
    bytes: 2_469_156,
    sha256: "a5fcb6f0db1e1d6d8522f39db4e848f05984669172e584e8d76b6b3141e1f730",
};
const CHI_TRA: File = File {
    name: "chi_tra",
    bytes: 2_366_642,
    sha256: "529c5b5797d64b126065cd55f2bb4c7fd7b15790798091b1ff259941a829330b",
};

struct Set {
    /// The source language it reads.
    id: &'static str,
    name: &'static str,
    files: &'static [&'static File],
}

const SETS: &[Set] = &[
    Set {
        id: "ja",
        name: "Japanese (vertical and horizontal) and English",
        files: &[&JPN_VERT, &JPN, &ENG],
    },
    Set {
        id: "zh-Hans",
        name: "Chinese, Simplified, and English",
        files: &[&CHI_SIM, &ENG],
    },
    Set {
        id: "zh-Hant",
        name: "Chinese, Traditional, and English",
        files: &[&CHI_TRA, &ENG],
    },
    Set {
        id: "ko",
        name: "Korean and English",
        files: &[&KOR, &ENG],
    },
];

pub fn tessdata_dir(data_dir: &Path) -> PathBuf {
    data_dir.join("ocr-models").join("tessdata")
}

fn path_of(dir: &Path, f: &File) -> PathBuf {
    dir.join(format!("{}.traineddata", f.name))
}

fn have(dir: &Path, f: &File) -> bool {
    std::fs::metadata(path_of(dir, f)).is_ok_and(|m| m.len() == f.bytes)
}

fn set_of(id: &str) -> Result<&'static Set, AppError> {
    SETS.iter()
        .find(|s| s.id == id)
        .ok_or_else(|| AppError::NotFound(format!("No text reading for {id}")))
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct OcrSet {
    /// The source language, `ja`, `zh-Hans`, `zh-Hant` or `ko`.
    pub id: String,
    pub name: String,
    /// What a download is, in bytes (files already there not counted).
    pub bytes: f64,
    pub installed: bool,
    /// Tesseract's language names, `jpn_vert+jpn+eng`.
    pub langs: String,
}

#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct OcrProgress {
    pub id: String,
    pub done: f64,
    pub total: f64,
}

fn data_dir(app: &AppHandle) -> Result<PathBuf, AppError> {
    app.path().app_data_dir().map_err(|e| AppError::Io(e.to_string()))
}

fn describe(dir: &Path, s: &Set) -> OcrSet {
    OcrSet {
        id: s.id.into(),
        name: s.name.into(),
        bytes: s.files.iter().filter(|f| !have(dir, f)).map(|f| f.bytes as f64).sum(),
        installed: s.files.iter().all(|f| have(dir, f)),
        langs: s.files.iter().map(|f| f.name).collect::<Vec<_>>().join("+"),
    }
}

#[tauri::command]
#[specta::specta]
pub fn translation_ocr_sets(app: AppHandle) -> Result<Vec<OcrSet>, AppError> {
    let dir = tessdata_dir(&data_dir(&app)?);
    Ok(SETS.iter().map(|s| describe(&dir, s)).collect())
}

#[tauri::command]
#[specta::specta]
pub async fn translation_ocr_download(app: AppHandle, id: String) -> Result<(), AppError> {
    let set = set_of(&id)?;
    let dir = tessdata_dir(&data_dir(&app)?);
    tokio::fs::create_dir_all(&dir).await?;
    let net = yorin_net::user::shared().ok_or_else(|| AppError::Network("No network".into()))?;
    let total: f64 = set
        .files
        .iter()
        .filter(|f| !have(&dir, f))
        .map(|f| f.bytes as f64)
        .sum();
    let mut done = 0.0;
    let emit = |done: f64| {
        let _ = app.emit(
            EVENT_PROGRESS,
            OcrProgress {
                id: id.clone(),
                done,
                total,
            },
        );
    };
    for f in set.files.iter().filter(|f| !have(&dir, f)) {
        let mut stream = net
            .open(yorin_net::Request::get(format!("{BASE}{}.traineddata", f.name)))
            .await?;
        if stream.status != 200 {
            return Err(AppError::Network(format!(
                "The text download failed ({}).",
                stream.status
            )));
        }
        let mut hash = Sha256::new();
        let mut bytes = Vec::with_capacity(f.bytes as usize);
        while let Some(chunk) = stream.chunk().await? {
            hash.update(&chunk);
            bytes.extend_from_slice(&chunk);
            emit(done + bytes.len() as f64);
        }
        let got: String = hash.finalize().iter().map(|b| format!("{b:02x}")).collect();
        if got != f.sha256 {
            return Err(AppError::Integrity(format!(
                "The downloaded text data {} did not match its checksum.",
                f.name
            )));
        }
        let target = path_of(&dir, f);
        let tmp = target.with_extension("part");
        tokio::fs::write(&tmp, &bytes).await?;
        tokio::fs::rename(&tmp, &target).await?;
        done += f.bytes as f64;
    }
    emit(total);
    Ok(())
}

/// Deletes a set's data; a file another installed set still needs (English) stays.
#[tauri::command]
#[specta::specta]
pub fn translation_ocr_delete(app: AppHandle, id: String) -> Result<(), AppError> {
    let set = set_of(&id)?;
    let dir = tessdata_dir(&data_dir(&app)?);
    for f in set.files {
        let shared = SETS
            .iter()
            .filter(|s| s.id != id && s.files.iter().all(|x| have(&dir, x)))
            .any(|s| s.files.iter().any(|x| x.name == f.name));
        if !shared {
            let _ = std::fs::remove_file(path_of(&dir, f));
        }
    }
    Ok(())
}

/// A language file for the `yorin://tessdata/<name>.traineddata` route.
pub async fn serve(data_dir: &Path, file: &str) -> Result<Vec<u8>, AppError> {
    let name = file.strip_suffix(".traineddata").unwrap_or(file);
    let known = SETS.iter().flat_map(|s| s.files.iter()).find(|f| f.name == name);
    let Some(f) = known else {
        return Err(AppError::NotFound(file.into()));
    };
    tokio::fs::read(path_of(&tessdata_dir(data_dir), f))
        .await
        .map_err(|_| AppError::NotFound(file.into()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sets_describe_what_is_missing() {
        let dir = std::env::temp_dir().join(format!("yorin-ocr-sets-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let ja = describe(&dir, set_of("ja").unwrap());
        assert!(!ja.installed);
        assert_eq!(ja.langs, "jpn_vert+jpn+eng");
        assert_eq!(ja.bytes as u64, 3_037_480 + 2_471_260 + 4_113_088);
        // English is shared: a Korean download after it only needs Korean.
        std::fs::write(path_of(&dir, &ENG), vec![0u8; ENG.bytes as usize]).unwrap();
        assert_eq!(describe(&dir, set_of("ko").unwrap()).bytes as u64, 1_677_415);
        assert!(set_of("xx").is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn only_known_files_are_served() {
        let dir = std::env::temp_dir().join(format!("yorin-ocr-serve-{}", std::process::id()));
        assert!(serve(&dir, "../../etc/passwd").await.is_err());
        assert!(serve(&dir, "eng.traineddata").await.is_err());
    }
}
