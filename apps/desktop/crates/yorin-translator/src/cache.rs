//! The translation cache: one small file per translated segment, named by its cache key (so a second play or
//! reread costs nothing). Lives under the app cache folder; never backed up.

use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub struct Cache {
    dir: PathBuf,
}

impl Cache {
    pub fn new(dir: impl Into<PathBuf>) -> Self {
        Self { dir: dir.into() }
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    fn path(&self, key: &str) -> PathBuf {
        let (a, _) = key.split_at(2.min(key.len()));
        self.dir.join(a).join(key)
    }

    pub fn get(&self, key: &str) -> Option<String> {
        fs::read_to_string(self.path(key)).ok()
    }

    pub fn put(&self, key: &str, value: &str) {
        let p = self.path(key);
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let tmp = p.with_extension("tmp");
        if fs::write(&tmp, value).is_ok() {
            let _ = fs::rename(&tmp, &p);
        }
    }

    /// Bytes on disk.
    pub fn size(&self) -> u64 {
        fn walk(dir: &Path) -> u64 {
            let Ok(rd) = fs::read_dir(dir) else { return 0 };
            rd.flatten()
                .map(|e| match e.metadata() {
                    Ok(m) if m.is_dir() => walk(&e.path()),
                    Ok(m) => m.len(),
                    Err(_) => 0,
                })
                .sum()
        }
        walk(&self.dir)
    }

    pub fn clear(&self) {
        let _ = fs::remove_dir_all(&self.dir);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn put_get_size_clear() {
        let dir = std::env::temp_dir().join(format!("yorin-tr-cache-{}", std::process::id()));
        let c = Cache::new(&dir);
        assert_eq!(c.get("abcdef"), None);
        c.put("abcdef", "hello");
        assert_eq!(c.get("abcdef").as_deref(), Some("hello"));
        assert_eq!(c.size(), 5);
        c.clear();
        assert_eq!(c.get("abcdef"), None);
        assert_eq!(c.size(), 0);
    }
}
