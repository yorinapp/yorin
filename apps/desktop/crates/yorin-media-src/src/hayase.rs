//! Hayase extensions (`contracts/source-shims/README.md`, "Hayase"; `HayaseSources.swift`, `HayaseManager.swift`): a
//! manifest lists torrent, subtitle and web-seed extensions (and Usenet ones, which are listed and refused in words).
//! The shim parses the manifest and runs each extension in its own context beside the media prelude.

use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, RwLock},
};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::{
    media_source_id, setting_values, shims::Shim, HostEnv, LoadOptions, MediaError, MediaSource, SettingDef,
    SettingsStore,
};

const RUNTIME: &str = "__hayaseRuntime";

/// One manifest entry as `__hayaseShim.parseManifest` reports it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HayaseEntry {
    pub id: String,
    pub name: String,
    pub version: String,
    /// `torrent`, `subtitle`, `webseed`, `nzb` or `unknown`.
    pub kind: String,
    pub supported: bool,
    /// Why it cannot run, in words.
    pub reason: Option<String>,
    pub code: Option<String>,
    pub icon: Option<String>,
    pub settings: Vec<SettingDef>,
    /// `hayase`, or `seanime` for an anime torrent provider of that format (it runs on the same offers path).
    pub origin: String,
    /// The entry exactly as the shim reported it; `load` takes it back.
    pub json: Value,
}

impl HayaseEntry {
    /// An anime torrent provider of Seanime as a torrent entry (origin `seanime`), from the shim's manifest answer.
    pub fn seanime(manifest: &crate::seanime::SeanimeManifest) -> HayaseEntry {
        let mut json = manifest.raw.clone();
        if let Some(object) = json.as_object_mut() {
            object.insert("kind".into(), json!("torrent"));
            object.insert("origin".into(), json!("seanime"));
            object.insert("supported".into(), json!(manifest.supported));
        }
        HayaseEntry::from_json(json)
    }

    fn from_json(json: Value) -> HayaseEntry {
        let text = |k: &str| json[k].as_str().map(str::to_string);
        HayaseEntry {
            id: text("id").unwrap_or_default(),
            name: text("name").unwrap_or_default(),
            version: text("version").unwrap_or_default(),
            kind: text("kind").unwrap_or_else(|| "unknown".into()),
            supported: json["supported"].as_bool().unwrap_or(false),
            reason: text("reason").filter(|s| !s.is_empty()),
            code: text("code").filter(|s| !s.is_empty()),
            icon: text("icon").filter(|s| !s.is_empty()),
            settings: serde_json::from_value(json["settings"].clone()).unwrap_or_default(),
            origin: text("origin")
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "hayase".into()),
            json,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct HayaseManifest {
    pub url: String,
    pub version: i64,
    pub name: Option<String>,
    pub entries: Vec<HayaseEntry>,
}

/// Reads a manifest text with the shim (version 2 `{manifestVersion, extensions}` or version 1 bare array).
pub async fn parse_manifest(text: &str, url: &str, env: HostEnv) -> Result<HayaseManifest, MediaError> {
    let source = hayase_context("hayase-manifest", "hayase.manifest", Map::new(), env)?;
    let json = source
        .eval(
            "JSON.stringify(__hayaseShim.parseManifest(a0, a1))",
            &[text.to_string(), url.to_string()],
        )
        .await
        .map_err(|e| MediaError::Repository(format!("This is not a Hayase manifest: {e}")))?;
    let value: Value = serde_json::from_str(&json).map_err(|e| MediaError::Repository(e.to_string()))?;
    Ok(HayaseManifest {
        url: url.to_string(),
        version: value["manifestVersion"].as_i64().unwrap_or(2),
        name: value["name"].as_str().filter(|s| !s.is_empty()).map(str::to_string),
        entries: value["extensions"]
            .as_array()
            .map(|a| a.iter().cloned().map(HayaseEntry::from_json).collect())
            .unwrap_or_default(),
    })
}

fn hayase_context(
    name: &str,
    script_id: &str,
    settings: Map<String, Value>,
    env: HostEnv,
) -> Result<MediaSource, MediaError> {
    MediaSource::load_with(
        Shim::Hayase.source()?,
        name,
        script_id,
        settings,
        env,
        LoadOptions {
            shim: None,
            runtime: RUNTIME,
        },
    )
}

pub(crate) fn seanime_context(
    name: &str,
    script_id: &str,
    settings: Map<String, Value>,
    env: HostEnv,
) -> Result<MediaSource, MediaError> {
    MediaSource::load_with(
        &crate::shims::seanime_script()?,
        name,
        script_id,
        settings,
        env,
        LoadOptions {
            shim: None,
            runtime: "__seanimeRuntime",
        },
    )
}

/// What the app asks a Hayase extension.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct HayaseQuery {
    pub anilist_id: Option<i64>,
    pub titles: Vec<String>,
    pub episode: Option<i64>,
    pub episode_count: Option<i64>,
    /// "1080", "720" ...
    pub resolution: String,
    pub exclusions: Vec<String>,
    /// "movie" for a film.
    pub kind: Option<String>,
}

impl HayaseQuery {
    pub fn json(&self) -> Value {
        let mut o = json!({
            "titles": self.titles,
            "resolution": if self.resolution.is_empty() { "1080" } else { &self.resolution },
            "exclusions": self.exclusions,
        });
        let m = o.as_object_mut().expect("object");
        if let Some(v) = self.anilist_id {
            m.insert("anilistId".into(), json!(v));
        }
        if let Some(v) = self.episode {
            m.insert("episode".into(), json!(v));
        }
        if let Some(v) = self.episode_count {
            m.insert("episodeCount".into(), json!(v));
        }
        if let Some(v) = &self.kind {
            m.insert("type".into(), json!(v));
        }
        o
    }
}

/// One extension in its own context.
pub struct HayaseHost {
    pub entry: HayaseEntry,
    source: MediaSource,
}

impl HayaseHost {
    /// Loads `code` as `entry`. A refused entry (Usenet) loads and answers every call with its reason.
    pub async fn load(
        entry: HayaseEntry,
        code: &str,
        script_id: &str,
        settings: Map<String, Value>,
        env: HostEnv,
    ) -> Result<HayaseHost, MediaError> {
        Self::load_with(entry, code, script_id, settings, env, None).await
    }

    /// [`load`](Self::load); a Seanime torrent provider (`entry.origin == "seanime"`) runs the Seanime shim, which
    /// answers on `__seanimeRuntime`, and `load_entry` is the `{manifest, manifestUrl}` that shim loads with.
    pub async fn load_with(
        entry: HayaseEntry,
        code: &str,
        script_id: &str,
        settings: Map<String, Value>,
        env: HostEnv,
        load_entry: Option<Value>,
    ) -> Result<HayaseHost, MediaError> {
        let seanime = entry.origin == "seanime";
        let source = if seanime {
            seanime_context(&format!("seanime.{}", entry.id), script_id, settings, env)?
        } else {
            hayase_context(&format!("hayase.{}", entry.id), script_id, settings, env)?
        };
        let (expression, entry_json) = if seanime {
            let load_entry = load_entry.unwrap_or_else(|| entry.json.clone());
            if crate::shims::seanime_is_typescript(&load_entry) {
                source
                    .eval(&format!("{}\n;'ok'", crate::shims::ts_strip()?), &[])
                    .await?;
            }
            ("(__seanimeShim.load(a0, a1), 'ok')", load_entry.to_string())
        } else {
            ("(__hayaseShim.load(a0, a1), 'ok')", entry.json.to_string())
        };
        source.eval(expression, &[entry_json, code.to_string()]).await?;
        Ok(HayaseHost { entry, source })
    }

    /// `__hayaseRuntime.describe()`.
    pub async fn describe(&self) -> Result<Value, MediaError> {
        let expression = if self.entry.origin == "seanime" {
            "__seanimeRuntime.describe()"
        } else {
            "__hayaseRuntime.describe()"
        };
        let text = self.source.eval(expression, &[]).await?;
        serde_json::from_str(&text).map_err(|e| MediaError::InvalidResult {
            method: "describe".into(),
            reason: e.to_string(),
        })
    }

    pub fn set_settings(&self, settings: Map<String, Value>) {
        self.source.set_settings(settings);
    }

    /// `test`, `single`, `batch`, `movie` or `subtitles`.
    pub async fn invoke(&self, method: &str, args: Value) -> Result<Value, MediaError> {
        self.source.invoke(method, args).await
    }
}

/// Offers from `{offers, skipped}` as the torrent engine takes them (`StremioTorrent` on iOS): the hash, the trackers,
/// seeders and size, and the HTTP-only ones apart.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HayaseOffers {
    pub torrents: Vec<Value>,
    pub direct: Vec<Value>,
    pub skipped: usize,
}

impl HayaseOffers {
    pub fn read(value: &Value, source_name: &str) -> HayaseOffers {
        let mut out = HayaseOffers {
            skipped: value["skipped"].as_array().map_or(0, Vec::len),
            ..HayaseOffers::default()
        };
        for offer in value["offers"].as_array().map(Vec::as_slice).unwrap_or_default() {
            let title = offer["title"].as_str().unwrap_or_default();
            if let Some(hash) = offer["infoHash"].as_str().filter(|h| !h.is_empty()) {
                out.torrents.push(json!({
                    "infoHash": hash.to_lowercase(),
                    "fileIdx": offer["fileIdx"],
                    "sources": offer["sources"],
                    "title": title,
                    "size": offer["size"],
                    "quality": quality(title),
                    "seeders": offer["seeders"],
                    "sourceName": source_name,
                }));
            } else if offer["direct"].as_bool() == Some(true) && offer["url"].as_str().is_some() {
                out.direct.push(json!({
                    "url": offer["url"],
                    "title": title,
                    "size": offer["size"],
                    "quality": quality(title),
                    "sourceName": source_name,
                }));
            } else {
                out.skipped += 1;
            }
        }
        out
    }
}

fn quality(title: &str) -> Option<String> {
    ["2160", "1440", "1080", "720", "576", "480", "360"]
        .iter()
        .find(|p| title.contains(**p))
        .map(|p| format!("{p}p"))
}

#[derive(Serialize, Deserialize, Default)]
struct State {
    manifests: Vec<String>,
    sources: Vec<Record>,
}

#[derive(Serialize, Deserialize, Clone)]
struct Record {
    manifest: String,
    entry: Value,
    code: String,
    /// Seanime torrent providers: the `{manifest, manifestUrl}` the Seanime shim loads with.
    #[serde(default)]
    load_entry: Option<Value>,
}

/// An installed extension.
pub struct Installed {
    pub id: i64,
    pub entry: HayaseEntry,
    pub manifest_url: String,
    pub host: Option<HayaseHost>,
    /// Set when the code could not be loaded.
    pub problem: Option<String>,
}

/// Installed Hayase extensions: one JSON file (`hayase.json`) in `dir`; settings through the media settings store,
/// keyed by `md5(manifest|id)`.
pub struct HayaseManager {
    file: PathBuf,
    settings: Arc<dyn SettingsStore>,
    env: HostEnv,
    state: RwLock<State>,
    loaded: RwLock<HashMap<i64, Arc<Installed>>>,
}

impl HayaseManager {
    pub fn new(dir: PathBuf, settings: Arc<dyn SettingsStore>, env: HostEnv) -> Self {
        Self {
            file: dir.join("hayase.json"),
            settings,
            env,
            state: RwLock::new(State::default()),
            loaded: RwLock::new(HashMap::new()),
        }
    }

    pub fn source_id(manifest: &str, entry_id: &str) -> i64 {
        media_source_id(manifest, entry_id)
    }

    /// Loads every installed extension. Call once at launch.
    pub async fn load_installed(&self) {
        let state: State = std::fs::read(&self.file)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        let mut loaded = HashMap::new();
        for record in &state.sources {
            let installed = self.load(record).await;
            loaded.insert(installed.id, Arc::new(installed));
        }
        if let Ok(mut s) = self.state.write() {
            *s = state;
        }
        if let Ok(mut l) = self.loaded.write() {
            *l = loaded;
        }
    }

    async fn load(&self, record: &Record) -> Installed {
        let entry = HayaseEntry::from_json(record.entry.clone());
        let id = Self::source_id(&record.manifest, &entry.id);
        let values = setting_values(self.settings.as_ref(), id, &entry.settings);
        match HayaseHost::load_with(
            entry.clone(),
            &record.code,
            &format!("{}.{}", entry.origin, entry.id),
            values,
            self.env.clone(),
            record.load_entry.clone(),
        )
        .await
        {
            Ok(host) => Installed {
                id,
                entry,
                manifest_url: record.manifest.clone(),
                host: Some(host),
                problem: None,
            },
            Err(e) => Installed {
                id,
                entry,
                manifest_url: record.manifest.clone(),
                host: None,
                problem: Some(e.to_string()),
            },
        }
    }

    pub fn manifests(&self) -> Vec<String> {
        self.state.read().map(|s| s.manifests.clone()).unwrap_or_default()
    }

    /// Fetches and reads a manifest, and remembers it.
    pub async fn add_manifest(&self, url: &str) -> Result<HayaseManifest, MediaError> {
        let manifest = self.fetch_manifest(url).await?;
        let changed = self.state.write().is_ok_and(|mut s| {
            let new = !s.manifests.iter().any(|m| m == url);
            if new {
                s.manifests.push(url.to_string());
            }
            new
        });
        if changed {
            self.save()?;
        }
        Ok(manifest)
    }

    pub async fn fetch_manifest(&self, url: &str) -> Result<HayaseManifest, MediaError> {
        let body = self.download(url).await?;
        parse_manifest(&String::from_utf8_lossy(&body), url, self.env.clone()).await
    }

    pub fn remove_manifest(&self, url: &str) -> Result<(), MediaError> {
        if let Ok(mut s) = self.state.write() {
            s.manifests.retain(|m| m != url);
        }
        self.save()
    }

    pub fn installed(&self) -> Vec<Arc<Installed>> {
        let mut list: Vec<_> = self
            .loaded
            .read()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default();
        list.sort_by_key(|i: &Arc<Installed>| i.entry.name.to_lowercase());
        list
    }

    /// Downloads `entry`'s code and loads it. A Usenet or code-less entry is refused with its reason.
    pub async fn install(&self, entry: &HayaseEntry, manifest: &str) -> Result<Arc<Installed>, MediaError> {
        let code_url = match (&entry.code, entry.supported) {
            (Some(code), true) => code.clone(),
            _ => {
                return Err(MediaError::Repository(
                    entry
                        .reason
                        .clone()
                        .unwrap_or_else(|| format!("{} cannot run in Yorin.", entry.name)),
                ))
            }
        };
        let code = self.download(&code_url).await?;
        self.install_code(entry, &String::from_utf8_lossy(&code), manifest)
            .await
    }

    pub async fn install_code(
        &self,
        entry: &HayaseEntry,
        code: &str,
        manifest: &str,
    ) -> Result<Arc<Installed>, MediaError> {
        if !entry.supported {
            return Err(MediaError::Repository(
                entry
                    .reason
                    .clone()
                    .unwrap_or_else(|| format!("{} cannot run in Yorin.", entry.name)),
            ));
        }
        let record = Record {
            manifest: manifest.to_string(),
            entry: entry.json.clone(),
            code: code.to_string(),
            load_entry: None,
        };
        let installed = self.load(&record).await;
        if let Some(problem) = &installed.problem {
            return Err(MediaError::Load(problem.clone()));
        }
        if let Ok(mut s) = self.state.write() {
            s.sources
                .retain(|r| !(r.manifest == manifest && r.entry["id"].as_str() == Some(entry.id.as_str())));
            s.sources.push(record);
        }
        self.save()?;
        let installed = Arc::new(installed);
        if let Ok(mut l) = self.loaded.write() {
            l.insert(installed.id, installed.clone());
        }
        Ok(installed)
    }

    /// Installs one Seanime anime torrent provider: the manifest (read by the Seanime shim) and its payload. It shows
    /// up beside the Hayase sources and answers the same way.
    pub async fn install_seanime_torrent(
        &self,
        manifest_text: &str,
        address: &str,
        payload: Option<String>,
    ) -> Result<Arc<Installed>, MediaError> {
        let manifest = crate::seanime::parse_manifest(manifest_text, address, self.env.clone()).await?;
        if manifest.kind != "torrent" {
            return Err(MediaError::Repository(
                "This Seanime extension is not an anime torrent provider.".into(),
            ));
        }
        if !manifest.supported {
            return Err(MediaError::Repository(
                manifest
                    .reason
                    .clone()
                    .unwrap_or_else(|| "This Seanime extension is not supported in Yorin.".into()),
            ));
        }
        let code = match payload.or_else(|| manifest.payload.clone()) {
            Some(code) => code,
            None => match &manifest.payload_url {
                Some(url) => String::from_utf8_lossy(&self.download(url).await?).to_string(),
                None => String::new(),
            },
        };
        let entry = HayaseEntry::seanime(&manifest);
        let load_entry = json!({ "manifest": manifest.manifest, "manifestUrl": address });
        let record = Record {
            manifest: address.to_string(),
            entry: entry.json.clone(),
            code,
            load_entry: Some(load_entry),
        };
        let installed = self.load(&record).await;
        if let Some(problem) = &installed.problem {
            return Err(MediaError::Load(problem.clone()));
        }
        if let Ok(mut s) = self.state.write() {
            s.sources
                .retain(|r| !(r.manifest == address && r.entry["id"].as_str() == Some(entry.id.as_str())));
            s.sources.push(record);
        }
        self.save()?;
        let installed = Arc::new(installed);
        if let Ok(mut l) = self.loaded.write() {
            l.insert(installed.id, installed.clone());
        }
        Ok(installed)
    }

    pub fn uninstall(&self, id: i64) -> Result<(), MediaError> {
        let Some(installed) = self.loaded.write().ok().and_then(|mut l| l.remove(&id)) else {
            return Ok(());
        };
        if let Ok(mut s) = self.state.write() {
            s.sources.retain(|r| {
                !(r.manifest == installed.manifest_url && r.entry["id"].as_str() == Some(installed.entry.id.as_str()))
            });
        }
        for d in &installed.entry.settings {
            self.settings.set(id, &d.key, d.is_secret(), None);
        }
        self.save()
    }

    pub fn set_setting(&self, id: i64, key: &str, value: Option<&Value>) {
        let Some(installed) = self.loaded.read().ok().and_then(|l| l.get(&id).cloned()) else {
            return;
        };
        let secret = installed
            .entry
            .settings
            .iter()
            .find(|d| d.key == key)
            .is_some_and(SettingDef::is_secret);
        self.settings.set(id, key, secret, value);
        if let Some(host) = &installed.host {
            host.set_settings(setting_values(self.settings.as_ref(), id, &installed.entry.settings));
        }
    }

    /// Offers from every installed torrent and web-seed extension (`methods`: `single`, `batch`, `movie`); a failing
    /// source adds its message to the problems and the others still answer.
    pub async fn offers(&self, query: &HayaseQuery, methods: &[&str]) -> (HayaseOffers, Vec<String>) {
        let mut merged = HayaseOffers::default();
        let mut problems = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let sources: Vec<_> = self
            .installed()
            .into_iter()
            .filter(|i| i.entry.kind == "torrent" || i.entry.kind == "webseed")
            .collect();
        let args = json!([query.json()]);
        for source in &sources {
            let Some(host) = &source.host else {
                problems.push(format!(
                    "{}: {}",
                    source.entry.name,
                    source.problem.clone().unwrap_or_default()
                ));
                continue;
            };
            let calls = methods.iter().map(|m| host.invoke(m, args.clone()));
            for result in futures_util::future::join_all(calls).await {
                match result {
                    Ok(value) => {
                        let offers = HayaseOffers::read(&value, &source.entry.name);
                        merged.torrents.extend(
                            offers
                                .torrents
                                .into_iter()
                                .filter(|t| seen.insert(t["infoHash"].to_string())),
                        );
                        merged.direct.extend(offers.direct);
                        merged.skipped += offers.skipped;
                    }
                    Err(e) => problems.push(format!("{}: {e}", source.entry.name)),
                }
            }
        }
        (merged, problems)
    }

    /// Subtitle tracks from every installed subtitle extension (the prelude's `{url, lang, label, format, default}`).
    pub async fn subtitles(&self, query: &HayaseQuery) -> Vec<Value> {
        let mut tracks = Vec::new();
        for source in self.installed().iter().filter(|i| i.entry.kind == "subtitle") {
            if let Some(host) = &source.host {
                if let Ok(Value::Array(found)) = host.invoke("subtitles", json!([query.json()])).await {
                    tracks.extend(found);
                }
            }
        }
        tracks
    }

    async fn download(&self, url: &str) -> Result<Vec<u8>, MediaError> {
        let mut request = yorin_net::Request::get(url);
        request.timeout = Some(std::time::Duration::from_secs(30));
        let response = self
            .env
            .transport
            .send(request)
            .await
            .map_err(|e| MediaError::Repository(format!("{url}: {e}")))?;
        if !(200..300).contains(&response.status) {
            return Err(MediaError::Repository(format!(
                "{url} answered HTTP {}.",
                response.status
            )));
        }
        Ok(response.body.to_vec())
    }

    fn save(&self) -> Result<(), MediaError> {
        let state = self.state.read().map_err(|_| MediaError::Closed)?;
        let bytes = serde_json::to_vec(&*state).map_err(|e| MediaError::Load(e.to_string()))?;
        if let Some(dir) = self.file.parent() {
            std::fs::create_dir_all(dir).map_err(|e| MediaError::Load(e.to_string()))?;
        }
        let tmp = self.file.with_extension("json.tmp");
        std::fs::write(&tmp, bytes).map_err(|e| MediaError::Load(e.to_string()))?;
        std::fs::rename(&tmp, &self.file).map_err(|e| MediaError::Load(e.to_string()))
    }
}
