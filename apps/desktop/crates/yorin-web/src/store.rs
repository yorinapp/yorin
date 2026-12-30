//! Repos, flags and source settings as JSON files in the data folder.

use std::{
    collections::BTreeMap,
    io::Write,
    path::{Path, PathBuf},
    sync::Mutex,
};

use serde::{de::DeserializeOwned, Deserialize, Serialize};
use serde_json::Value;
use yorin_media_src::{
    manager::{RepoRecord, RepoStore},
    SettingsStore,
};

/// Writes `data` owner-readable only, through a temporary file.
pub fn write_private(path: &Path, data: &[u8]) -> std::io::Result<()> {
    let tmp = path.with_extension("tmp");
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    options.open(&tmp)?.write_all(data)?;
    std::fs::rename(tmp, path)
}

#[derive(Default, Serialize, Deserialize)]
struct State {
    #[serde(default)]
    repos: Vec<RepoRecord>,
    #[serde(default)]
    flags: Vec<String>,
    #[serde(default)]
    settings: BTreeMap<String, Value>,
}

fn read<T: DeserializeOwned + Default>(path: &Path) -> T {
    match std::fs::read(path) {
        Ok(data) => serde_json::from_slice(&data).unwrap_or_else(|e| {
            eprintln!("{}: {e}; starting empty", path.display());
            T::default()
        }),
        Err(_) => T::default(),
    }
}

pub struct FileStore {
    path: PathBuf,
    state: Mutex<State>,
}

impl FileStore {
    pub fn open(dir: &Path) -> Self {
        let path = dir.join("state.json");
        let state = Mutex::new(read(&path));
        Self { path, state }
    }

    fn with<T>(&self, f: impl FnOnce(&mut State) -> T, save: bool) -> T {
        let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
        let out = f(&mut state);
        if save {
            let written = serde_json::to_vec_pretty(&*state)
                .map_err(std::io::Error::other)
                .and_then(|data| write_private(&self.path, &data));
            if let Err(e) = written {
                eprintln!("{}: {e}", self.path.display());
            }
        }
        out
    }
}

impl RepoStore for FileStore {
    fn repos(&self) -> Vec<RepoRecord> {
        self.with(|s| s.repos.clone(), false)
    }
    fn save_repo(&self, repo: &RepoRecord) {
        self.with(
            |s| {
                s.repos.retain(|r| r.url != repo.url);
                s.repos.push(repo.clone());
            },
            true,
        );
    }
    fn remove_repo(&self, url: &str) {
        self.with(|s| s.repos.retain(|r| r.url != url), true);
    }
    fn flag(&self, key: &str) -> bool {
        self.with(|s| s.flags.iter().any(|f| f == key), false)
    }
    fn set_flag(&self, key: &str) {
        self.with(|s| s.flags.push(key.to_string()), true);
    }
}

impl SettingsStore for FileStore {
    fn get(&self, source_id: i64, key: &str, _secret: bool) -> Option<Value> {
        self.with(|s| s.settings.get(&format!("{source_id}/{key}")).cloned(), false)
    }
    fn set(&self, source_id: i64, key: &str, _secret: bool, value: Option<&Value>) {
        let name = format!("{source_id}/{key}");
        self.with(
            |s| match value {
                Some(v) => {
                    s.settings.insert(name, v.clone());
                }
                None => {
                    s.settings.remove(&name);
                }
            },
            true,
        );
    }
}
