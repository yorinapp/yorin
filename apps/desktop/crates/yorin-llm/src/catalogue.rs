//! The on-device AI models: `contracts/fixtures/translation/device-models.json`, embedded at build time so the app,
//! iOS, Android and the tests read the same list.

use serde::Deserialize;

const FIXTURE: &str = include_str!("../../../../../contracts/fixtures/translation/device-models.json");

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Model {
    pub id: String,
    pub name: String,
    pub blurb: String,
    pub url: String,
    pub bytes: u64,
    pub sha256: String,
    pub licence: String,
    #[serde(rename = "minMemoryGB")]
    pub min_memory_gb: u64,
    pub context: u32,
    /// Qwen 3 thinks first unless told not to (`/no_think`).
    pub no_think: bool,
}

impl Model {
    /// Whether a computer with `total_memory` bytes of RAM can run this model.
    pub fn supported(&self, total_memory: u64) -> bool {
        total_memory >= self.min_memory_gb * 1024 * 1024 * 1024
    }

    /// The file name in the models folder.
    pub fn file_name(&self) -> String {
        format!("{}.gguf", self.id)
    }
}

#[derive(Deserialize)]
struct File {
    models: Vec<Model>,
}

/// Every model, in the contract's order.
pub fn models() -> Vec<Model> {
    serde_json::from_str::<File>(FIXTURE)
        .map(|f| f.models)
        .unwrap_or_default()
}

pub fn find(id: &str) -> Option<Model> {
    models().into_iter().find(|m| m.id == id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalogue_is_the_contract() {
        // The app embeds the fixture file itself; check it also against the file on disk and the known entries.
        let disk = std::fs::read_to_string(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../../contracts/fixtures/translation/device-models.json"
        ))
        .unwrap();
        let from_disk: File = serde_json::from_str(&disk).unwrap();
        assert_eq!(models(), from_disk.models);
        let ids: Vec<String> = models().into_iter().map(|m| m.id).collect();
        assert_eq!(ids, ["gemma-3-1b", "qwen3-1.7b", "gemma-3-4b", "qwen3-4b"]);
        for m in models() {
            assert_eq!(m.sha256.len(), 64, "{}", m.id);
            assert!(m.sha256.bytes().all(|b| b.is_ascii_hexdigit()));
            assert!(m.url.starts_with("https://"));
            assert!(m.bytes > 100_000_000);
        }
        assert!(find("qwen3-1.7b").unwrap().no_think);
        assert!(find("gemma-3-270m").is_none() && find("qwen3-0.6b").is_none());
        assert_eq!(find("qwen3-4b").unwrap().min_memory_gb, 6);
        assert!(!find("gemma-3-1b").unwrap().no_think);
        assert!(find("nope").is_none());
    }

    #[test]
    fn memory_gate() {
        let m = find("gemma-3-1b").unwrap();
        let gib = 1024u64 * 1024 * 1024;
        assert!(m.supported(8 * gib));
        assert!(m.supported(4 * gib));
        assert!(!m.supported(3 * gib));
        assert!(find("gemma-3-4b").unwrap().supported(6 * gib));
        assert!(!find("gemma-3-4b").unwrap().supported(4 * gib));
    }
}
