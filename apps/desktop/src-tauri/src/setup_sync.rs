//! Setup sync on the desktop (`docs/setup-sync.md`): what this computer *has* (repos, extensions, media sources,
//! novel plugins, Nuvio providers, Stremio add-ons, servers, languages), in the contract's setup rows, and how it
//! carries out the rows the account holds. The rules, keys and the plan are `yorin_account::setup`; the sync
//! itself is `yorin_account::setup_sync`; this is its [`SetupDevice`] over the app's own installers, so every
//! check they make (SHA-256, the repo's signature, trust on first use) still applies.
//!
//! Never synced: server passwords and tokens (OPDS, Jellyfin, Suwayomi rows are `{url, user, name}`), the real URL
//! of a configured Stremio add-on (its `stremio-secret://` placeholder travels, with `needs_secret`), source
//! settings that are secret or named like one. Formats this computer can't run (Mihon and Aniyomi APKs) are kept in
//! the account and listed under "Not on this device".

use std::{collections::BTreeSet, sync::Arc};

use serde::Serialize;
use serde_json::{json, Map, Value};
use specta::Type;
use tauri::{AppHandle, Emitter, Manager, Runtime, State};
use yorin_account::{
    http::BoxFuture,
    setup::{self, PlanPlatform, PlanRow},
    setup_sync::{SetupDevice, SetupLocal, SetupResult},
    AccountError,
};
use yorin_db::{manga as mdb, media as media_db, nuvio as nuvio_db};

use crate::{
    account,
    commands::AppError,
    manga::{self, aidoku, MangaState},
    media::{self, MediaState},
    novels::{self, NovelsState},
    prefs::Prefs,
};

/// The pinned or hidden sources changed (the account's were applied): the webview shows them.
pub const EVENT_SOURCE_CHOICES: &str = "setup-source-choices";
/// A sync set something up: `{changed, total, needYou, failed}`, for the toast.
pub const EVENT_NOTICE: &str = "setup-notice";

type R2<T> = Result<T, String>;

/// Why a saved novel plugin list isn't set up as a plugin repository (an older build synced it as one).
const NOT_NUVIO: &str = "this is a novel plugin list, not a Nuvio or SkyStream repository";

fn err(e: impl std::fmt::Display) -> String {
    e.to_string()
}

fn invalid(e: impl std::fmt::Display) -> AccountError {
    AccountError::Invalid(e.to_string())
}

fn app_err(e: AppError) -> String {
    e.to_string()
}

/// A URL as stored, without user info (`user:password@` never syncs).
fn clean_url(url: &str) -> String {
    let t = url.trim();
    let authority = t
        .split_once("://")
        .map(|(_, r)| r.split(['/', '?', '#']).next().unwrap_or(""));
    if authority.is_some_and(|a| a.contains('@')) {
        setup::normalize(t).unwrap_or_else(|| t.to_string())
    } else {
        t.to_string()
    }
}

fn norm(url: &str) -> String {
    setup::normalize(url).unwrap_or_else(|| url.trim().to_string())
}

/// Setting keys a format that doesn't mark secrets may carry one in (contract, Secrets never appear).
fn secret_name(key: &str) -> bool {
    let k = key.to_lowercase();
    [
        "password", "passwd", "token", "secret", "apikey", "api_key", "cookie", "session",
    ]
    .iter()
    .any(|w| k.contains(w))
}

fn row(key: String, data: Value) -> SetupLocal {
    let kind = key.split(':').next().unwrap_or_default().to_string();
    SetupLocal { key, kind, data }
}

fn text<'a>(data: &'a Value, field: &str) -> &'a str {
    data.get(field).and_then(Value::as_str).unwrap_or("")
}

/// The device the account sync works through.
pub struct Desktop<Rt: Runtime> {
    pub app: AppHandle<Rt>,
}

impl<Rt: Runtime> Desktop<Rt> {
    fn manga(&self) -> State<'_, Arc<MangaState>> {
        self.app.state()
    }
    fn media(&self) -> State<'_, Arc<MediaState>> {
        self.app.state()
    }
    fn novels(&self) -> State<'_, Arc<NovelsState>> {
        self.app.state()
    }

    // ── collect ─────────────────────────────────────────────────────────────────────────────

    async fn collect_all(&self) -> R2<Vec<SetupLocal>> {
        let mut out = vec![];
        out.extend(self.collect_manga().await?);
        out.extend(self.collect_media()?);
        out.extend(self.collect_novels()?);
        out.extend(self.collect_nuvio()?);
        out.extend(self.collect_addons()?);
        out.extend(self.collect_servers());
        out.extend(self.collect_langs());
        out.extend(self.collect_sources());
        Ok(out)
    }

    /// `yorin-js` repos and extensions, and Aidoku lists and sources.
    async fn collect_manga(&self) -> R2<Vec<SetupLocal>> {
        let state = self.manga();
        let (repos, installed) = {
            let conn = state.conn();
            (
                mdb::repos(&conn).map_err(err)?,
                mdb::installed_extensions(&conn).map_err(err)?,
            )
        };
        let mut out = vec![];
        // Shim repositories (Seanime marketplaces) and their sources are not part of the account's setup.
        let shim_repo = |url: &str| {
            mdb::repo_kind(&state.conn(), url).is_some_and(|k| yorin_js::shims::ShimFormat::parse(&k).is_some())
        };
        for r in repos.iter().filter(|r| !shim_repo(&r.url)) {
            let format = repo_format(&state, &r.url, &installed).await;
            out.push(row(
                format!("repo:{format}:{}", norm(&r.url)),
                json!({ "url": clean_url(&r.url), "name": r.name, "kind": "manga" }),
            ));
        }
        for e in installed.iter().filter(|e| !manga::shims::is_package(&e.pkg)) {
            let (format, pkg) = match e.pkg.strip_prefix(aidoku::PKG_PREFIX) {
                Some(id) => ("aidoku", id),
                None => ("yorin-js", e.pkg.as_str()),
            };
            out.push(row(
                format!("ext:{format}:{pkg}"),
                json!({
                    "repo_url": norm(&e.repo_url),
                    "name": e.name,
                    "lang": e.lang,
                    "version": e.version_name,
                }),
            ));
        }
        Ok(out)
    }

    /// `source:<id>` for every installed source (manga, media, novel) with something to say: the settings of manga
    /// sources (never secret ones), and `pinned` and `hidden` for the sources whose choice this computer made or
    /// took from the account (the rest leave those fields to the account). The kind is the one this computer runs.
    fn collect_sources(&self) -> Vec<SetupLocal> {
        let state = self.manga();
        let mut kinds: std::collections::BTreeMap<String, &str> = Default::default();
        for p in self.novels().manager.installed() {
            kinds.insert(p.id().to_string(), "novel");
        }
        for i in self.media().sources.installed().iter() {
            kinds.insert(i.id().to_string(), "media");
        }
        for (id, _) in state.source_names() {
            kinds.insert(id.to_string(), "manga");
        }
        let mut settings = self.collect_source_settings(&state);
        let account = self.app.state::<Arc<Prefs>>().get().account;
        let chosen: BTreeSet<&String> = account.chosen_sources.iter().collect();
        let mut out = vec![];
        for (id, kind) in kinds {
            let mut data = Map::new();
            if let Some(s) = settings.remove(&id) {
                data.insert("settings".into(), Value::Object(s));
            }
            if chosen.contains(&id) {
                data.insert("pinned".into(), Value::Bool(account.pinned_sources.contains(&id)));
                data.insert("hidden".into(), Value::Bool(account.hidden_sources.contains(&id)));
            }
            if data.is_empty() {
                continue;
            }
            data.insert("kind".into(), Value::String(kind.into()));
            out.push(row(format!("source:{id}"), Value::Object(data)));
        }
        out
    }

    /// The settings of installed manga sources by decimal ID (never secret ones; none for a source without any).
    fn collect_source_settings(&self, state: &MangaState) -> std::collections::BTreeMap<String, Map<String, Value>> {
        let prefs: Vec<(i64, String, String)> = {
            let conn = state.conn();
            let Ok(mut stmt) =
                conn.prepare("SELECT source_id, key, value_json FROM desktop_source_pref ORDER BY source_id, key")
            else {
                return Default::default();
            };
            let rows = stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)));
            match rows {
                Ok(rows) => rows.flatten().collect(),
                Err(_) => vec![],
            }
        };
        let known: BTreeSet<i64> = state.source_names().into_iter().map(|(id, _)| id).collect();
        let mut by_source: std::collections::BTreeMap<i64, Map<String, Value>> = Default::default();
        for (id, key, json) in prefs {
            if !known.contains(&id) || secret_name(&key) || self.aidoku_secure(state, id, &key) {
                continue;
            }
            let Ok(value) = serde_json::from_str::<Value>(&json) else {
                continue;
            };
            by_source.entry(id).or_default().insert(key, value);
        }
        by_source
            .into_iter()
            .filter(|(_, s)| !s.is_empty())
            .map(|(id, settings)| (id.to_string(), settings))
            .collect()
    }

    /// An Aidoku `text` setting marked secure.
    fn aidoku_secure(&self, state: &MangaState, id: i64, key: &str) -> bool {
        state.aidoku.get(id).is_some_and(|s| {
            s.settings_view()
                .iter()
                .any(|v| v.get("key").and_then(Value::as_str) == Some(key) && v.to_string().contains("\"secure\":true"))
        })
    }

    fn collect_media(&self) -> R2<Vec<SetupLocal>> {
        let state = self.media();
        let mut out = vec![];
        for r in state.sources.repositories() {
            out.push(row(
                format!("repo:{}:{}", r.kind, norm(&r.url)),
                json!({ "url": clean_url(&r.url), "name": r.name, "kind": "media" }),
            ));
        }
        for i in state.sources.installed() {
            let id = i.id();
            let defs = state.sources.setting_definitions(id);
            let mut settings = state.sources.setting_values(id);
            settings.retain(|k, _| !secret_name(k) && !defs.iter().any(|d| d.key == *k && d.is_secret()));
            let repo = norm(&i.entry.repository);
            out.push(row(
                format!("media:{repo}:{}", setup::escape(&i.entry.script_id)),
                json!({
                    "repo_url": repo,
                    "key": i.entry.script_id,
                    "name": i.entry.name,
                    "settings": settings,
                }),
            ));
        }
        Ok(out)
    }

    fn collect_novels(&self) -> R2<Vec<SetupLocal>> {
        let state = self.novels();
        let mut out = vec![];
        for r in state.manager.repositories() {
            out.push(row(
                format!("repo:lnreader:{}", norm(&r.url)),
                json!({ "url": clean_url(&r.url), "name": r.name, "kind": "novel" }),
            ));
        }
        for p in state.manager.installed() {
            out.push(row(
                format!("plugin:lnreader:{}", p.entry.id),
                json!({ "repo_url": norm(&p.entry.repository), "name": p.entry.name, "version": p.entry.version }),
            ));
        }
        Ok(out)
    }

    fn collect_nuvio(&self) -> R2<Vec<SetupLocal>> {
        let state = self.media();
        let (repos, providers) = {
            let conn = state.conn();
            (
                nuvio_db::repos(&conn).map_err(err)?,
                nuvio_db::providers(&conn).map_err(err)?,
            )
        };
        let mut out = vec![];
        for r in &repos {
            let manifest = yorin_nuvio::manifest::Manifest::parse(&r.manifest_json).ok();
            let name = manifest
                .as_ref()
                .map(|m| m.name.clone())
                .unwrap_or_else(|| r.url.clone());
            out.push(row(
                format!("repo:nuvio:{}", norm(&r.url)),
                json!({ "url": clean_url(&r.url), "name": name, "kind": "media" }),
            ));
            for p in providers.iter().filter(|p| p.repo_url == r.url && p.code.is_some()) {
                let entry = manifest
                    .as_ref()
                    .and_then(|m| m.providers.iter().find(|e| e.id == p.id));
                let repo = norm(&r.url);
                out.push(row(
                    format!("nuvio:{repo}:{}", setup::escape(&p.id)),
                    json!({
                        "repo_url": repo,
                        "id": p.id,
                        "name": entry.map(|e| e.name.clone()).unwrap_or_else(|| p.id.clone()),
                        "version": p.version,
                        "enabled": p.enabled,
                    }),
                ));
            }
        }
        Ok(out)
    }

    /// Stremio add-ons by transport URL. A configured add-on's real URL stays here: its placeholder travels.
    fn collect_addons(&self) -> R2<Vec<SetupLocal>> {
        let state = self.media();
        let rows = media_db::addons(&state.conn()).map_err(err)?;
        let mut out = vec![];
        for a in rows {
            if yorin_stremio::defaults::is_default(&a.transport_url) {
                continue;
            }
            let secret = yorin_stremio::addons::is_placeholder(&a.transport_url);
            let key_url = if secret {
                a.transport_url.clone()
            } else {
                norm(&a.transport_url)
            };
            // A manifest past the row limit is left out (the contract's 256 kB per row).
            let manifest = if a.manifest_json.len() > 200_000 {
                String::new()
            } else {
                a.manifest_json.clone()
            };
            let name = yorin_stremio::Manifest::parse_str(&a.manifest_json)
                .map(|m| m.name)
                .unwrap_or_default();
            out.push(row(
                format!("addon:stremio:{key_url}"),
                json!({
                    "transport_url": key_url,
                    "manifest_json": manifest,
                    "name": name,
                    "position": a.position,
                    "enabled": a.enabled,
                    "needs_secret": secret,
                }),
            ));
        }
        Ok(out)
    }

    /// Server entries without passwords or tokens.
    fn collect_servers(&self) -> Vec<SetupLocal> {
        let mut out = vec![];
        for r in media::jellyfin::records(&self.media()) {
            if r.kind != yorin_jellyfin::ServerKind::Jellyfin {
                continue;
            }
            out.push(server_row("jellyfin", &r.url, &r.user_name, &r.name));
        }
        for r in self.manga().suwayomi.records() {
            out.push(server_row("suwayomi", &r.url, &r.user_name, &r.name));
        }
        for r in self.novels().opds_records() {
            out.push(server_row("opds", &r.url, &r.user, &r.name));
        }
        out
    }

    fn collect_langs(&self) -> Vec<SetupLocal> {
        let account = self.app.state::<Arc<Prefs>>().get().account;
        let (chosen, every) = crate::desktop_settings::source_languages(&self.app);
        let codes = if chosen.is_empty() {
            account.source_languages
        } else {
            chosen
        };
        if codes.is_empty() {
            return vec![];
        }
        let mut data = json!({ "codes": codes });
        // Off is the default: it is only carried once it has been on.
        if every || account.show_every_language.is_some() {
            data["show_every"] = every.into();
            if account.show_every_language != Some(every) {
                let _ = self
                    .app
                    .state::<Arc<Prefs>>()
                    .update(|p| p.account.show_every_language = Some(every));
            }
        }
        vec![row("langs".into(), data)]
    }

    // ── apply ───────────────────────────────────────────────────────────────────────────────

    async fn install_row(&self, row: &PlanRow) -> R2<()> {
        let item = setup::parse(&row.key).ok_or("invalid key")?;
        let d = &row.data;
        match item {
            setup::SetupItem::Repo { format, .. } => self.add_repo(&format, text(d, "url")).await,
            setup::SetupItem::Ext { format, pkg } => self.install_ext(&format, &pkg, text(d, "repo_url")).await,
            setup::SetupItem::Media { id, .. } => self.install_media(&id, d).await,
            setup::SetupItem::Plugin { id, .. } => self.install_plugin(&id, text(d, "repo_url")).await,
            setup::SetupItem::Nuvio { repo_url, id } => self.install_nuvio(&repo_url, &id, d).await,
            setup::SetupItem::Addon { .. } => self.install_addon(d).await,
            setup::SetupItem::Server { server, url, .. } => self.install_server(&server, &url, d).await,
            setup::SetupItem::Source { source_id } => self.apply_source(&source_id, d),
            setup::SetupItem::Langs => self.apply_langs(d),
            setup::SetupItem::Unknown { .. } => Err("unknown kind".into()),
        }
    }

    async fn update_row(&self, row: &PlanRow) -> R2<()> {
        let item = setup::parse(&row.key).ok_or("invalid key")?;
        let d = &row.data;
        match item {
            setup::SetupItem::Media { id, .. } => self.apply_media_settings(&id, d, true),
            setup::SetupItem::Nuvio { repo_url, id } => self.set_nuvio_enabled(&repo_url, &id, d),
            setup::SetupItem::Addon { .. } => self.update_addon(d),
            setup::SetupItem::Source { source_id } => self.apply_source(&source_id, d),
            setup::SetupItem::Langs => self.apply_langs(d),
            _ => Ok(()),
        }
    }

    async fn remove_row(&self, key: &str) -> R2<()> {
        let item = setup::parse(key).ok_or("invalid key")?;
        match item {
            setup::SetupItem::Repo { format, url } => self.remove_repo(&format, &url).await,
            setup::SetupItem::Ext { format, pkg } => {
                let pkg = if format == "aidoku" {
                    format!("{}{pkg}", aidoku::PKG_PREFIX)
                } else {
                    pkg
                };
                self.manga().uninstall(&pkg).map_err(app_err)
            }
            setup::SetupItem::Media { repo_url, id } => {
                let source =
                    yorin_media_src::media_source_id(&self.local_media_repo(&repo_url).unwrap_or(repo_url), &id);
                self.media().sources.uninstall(source).map_err(err)
            }
            setup::SetupItem::Plugin { id, .. } => {
                let source = self
                    .novels()
                    .manager
                    .installed()
                    .iter()
                    .find(|p| p.entry.id == id)
                    .map(|p| p.id())
                    .ok_or("not installed")?;
                self.novels().manager.uninstall(source).map_err(err)
            }
            setup::SetupItem::Nuvio { .. } => Ok(()),
            setup::SetupItem::Addon { url, .. } => {
                let key = self.local_addon_key(&url).ok_or("not installed")?;
                media::commands::stremio_remove(self.media(), key)
                    .await
                    .map_err(app_err)
            }
            setup::SetupItem::Server { server, url, user } => self.remove_server(&server, &url, &user).await,
            // Source choices and languages stay when the row goes: they are this computer's settings.
            setup::SetupItem::Source { .. } | setup::SetupItem::Langs | setup::SetupItem::Unknown { .. } => Ok(()),
        }
    }

    /// The URL a repo is stored under here, from its normalised form.
    fn local_manga_repo(&self, normalised: &str) -> Option<String> {
        let state = self.manga();
        let conn = state.conn();
        mdb::repos(&conn)
            .ok()?
            .into_iter()
            .map(|r| r.url)
            .find(|u| norm(u) == norm(normalised))
    }

    fn local_media_repo(&self, normalised: &str) -> Option<String> {
        self.media()
            .sources
            .repositories()
            .into_iter()
            .map(|r| r.url)
            .find(|u| norm(u) == norm(normalised))
    }

    fn local_novel_repo(&self, normalised: &str) -> Option<String> {
        self.novels()
            .manager
            .repositories()
            .into_iter()
            .map(|r| r.url)
            .find(|u| norm(u) == norm(normalised))
    }

    fn local_nuvio_repo(&self, normalised: &str) -> Option<String> {
        let state = self.media();
        let conn = state.conn();
        nuvio_db::repos(&conn)
            .ok()?
            .into_iter()
            .map(|r| r.url)
            .find(|u| norm(u) == norm(normalised))
    }

    fn local_addon_key(&self, normalised: &str) -> Option<String> {
        let state = self.media();
        let rows = media_db::addons(&state.conn()).ok()?;
        rows.into_iter()
            .map(|a| a.transport_url)
            .find(|u| norm(u) == norm(normalised) || u == normalised)
    }

    async fn add_repo(&self, format: &str, url: &str) -> R2<()> {
        if url.is_empty() {
            return Err("the repo has no address".into());
        }
        match format {
            "yorin-js" | "aidoku" => manga::commands::repo_add(self.manga(), url.to_string())
                .await
                .map(|_| ())
                .map_err(app_err),
            "shiori" | "zangetsu" => media::commands::media_repo_add(self.media(), url.to_string())
                .await
                .map(|_| ())
                .map_err(app_err),
            "lnreader" => novels::commands::novel_repo_add(self.novels(), url.to_string())
                .await
                .map(|_| ())
                .map_err(app_err),
            "nuvio" if yorin_nuvio::skystream::is_novel_list_url(url) => Err(NOT_NUVIO.into()),
            "nuvio" => media::nuvio::plugin_add(self.media(), url.to_string())
                .await
                .map(|_| ())
                .map_err(app_err),
            other => Err(format!("{other} repos aren't supported here")),
        }
    }

    async fn remove_repo(&self, format: &str, url: &str) -> R2<()> {
        match format {
            "yorin-js" | "aidoku" => {
                let local = self.local_manga_repo(url).ok_or("not added")?;
                manga::commands::repo_remove(self.manga(), local).await.map_err(app_err)
            }
            "shiori" | "zangetsu" => {
                let local = self.local_media_repo(url).ok_or("not added")?;
                media::commands::media_repo_remove(self.media(), local)
                    .await
                    .map_err(app_err)
            }
            "lnreader" => {
                let local = self.local_novel_repo(url).ok_or("not added")?;
                novels::commands::novel_repo_remove(self.novels(), local)
                    .await
                    .map_err(app_err)
            }
            "nuvio" => {
                let local = self.local_nuvio_repo(url).ok_or("not added")?;
                media::nuvio::plugin_remove(self.media(), local).await.map_err(app_err)
            }
            _ => Ok(()),
        }
    }

    async fn install_ext(&self, format: &str, pkg: &str, repo_url: &str) -> R2<()> {
        let local = self.local_manga_repo(repo_url).ok_or("its repo isn't set up")?;
        let pkg = if format == "aidoku" {
            format!("{}{pkg}", aidoku::PKG_PREFIX)
        } else {
            pkg.to_string()
        };
        self.manga().install(&pkg, &local).await.map_err(app_err)
    }

    async fn install_media(&self, id: &str, d: &Value) -> R2<()> {
        let repo = self
            .local_media_repo(text(d, "repo_url"))
            .ok_or("its repo isn't set up")?;
        media::commands::media_extension_install(self.media(), repo.clone(), id.to_string())
            .await
            .map_err(app_err)?;
        self.apply_media_settings(id, d, false)
    }

    /// Applies the row's non-secret settings to the installed source.
    fn apply_media_settings(&self, id: &str, d: &Value, only_changed: bool) -> R2<()> {
        let state = self.media();
        let repo = self
            .local_media_repo(text(d, "repo_url"))
            .ok_or("its repo isn't set up")?;
        let source = yorin_media_src::media_source_id(&repo, id);
        let Some(settings) = d.get("settings").and_then(Value::as_object) else {
            return Ok(());
        };
        let defs = state.sources.setting_definitions(source);
        let current = state.sources.setting_values(source);
        for (k, v) in settings {
            if secret_name(k) || defs.iter().any(|x| x.key == *k && x.is_secret()) {
                continue;
            }
            if only_changed && current.get(k) == Some(v) {
                continue;
            }
            state
                .sources
                .set_setting(source, k, (!v.is_null()).then_some(v))
                .map_err(err)?;
        }
        Ok(())
    }

    async fn install_plugin(&self, id: &str, repo_url: &str) -> R2<()> {
        let repo = self.local_novel_repo(repo_url).ok_or("its repo isn't set up")?;
        novels::commands::novel_plugin_install(self.novels(), repo, id.to_string())
            .await
            .map(|_| ())
            .map_err(app_err)
    }

    async fn install_nuvio(&self, repo_url: &str, id: &str, d: &Value) -> R2<()> {
        if yorin_nuvio::skystream::is_novel_list_url(repo_url) {
            return Err(NOT_NUVIO.into());
        }
        let repo = self.local_nuvio_repo(repo_url).ok_or("its repo isn't set up")?;
        let have = {
            let state = self.media();
            let conn = state.conn();
            nuvio_db::providers(&conn)
                .map_err(err)?
                .into_iter()
                .any(|p| p.repo_url == repo && p.id == id && p.code.is_some())
        };
        if !have {
            media::nuvio::plugin_update(self.media(), repo).await.map_err(app_err)?;
        }
        self.set_nuvio_enabled(repo_url, id, d)
    }

    fn set_nuvio_enabled(&self, repo_url: &str, id: &str, d: &Value) -> R2<()> {
        let Some(enabled) = d.get("enabled").and_then(Value::as_bool) else {
            return Ok(());
        };
        let repo = self.local_nuvio_repo(repo_url).ok_or("its repo isn't set up")?;
        let state = self.media();
        nuvio_db::set_provider_enabled(&state.conn(), &repo, id, enabled).map_err(err)?;
        media::commands::forget_answers();
        Ok(())
    }

    async fn install_addon(&self, d: &Value) -> R2<()> {
        let url = text(d, "transport_url");
        if url.is_empty() || yorin_stremio::addons::is_placeholder(url) {
            return Err("this add-on's address is private to the device that has it".into());
        }
        media::commands::stremio_install(self.media(), url.to_string())
            .await
            .map_err(app_err)?;
        self.update_addon(d)
    }

    fn update_addon(&self, d: &Value) -> R2<()> {
        let key = self.local_addon_key(text(d, "transport_url")).ok_or("not installed")?;
        let state = self.media();
        let conn = state.conn();
        if let Some(mut a) = media_db::addons(&conn)
            .map_err(err)?
            .into_iter()
            .find(|a| a.transport_url == key)
        {
            if let Some(e) = d.get("enabled").and_then(Value::as_bool) {
                a.enabled = e;
            }
            if let Some(p) = d.get("position").and_then(Value::as_i64) {
                a.position = p;
            }
            media_db::save_addon(&conn, &a).map_err(err)?;
        }
        Ok(())
    }

    async fn install_server(&self, server: &str, url: &str, d: &Value) -> R2<()> {
        let name = text(d, "name").to_string();
        match server {
            "suwayomi" => manga::suwayomi::suwayomi_add(
                self.app.clone(),
                self.manga(),
                name,
                url.to_string(),
                String::new(),
                String::new(),
            )
            .await
            .map(|_| ())
            .map_err(app_err),
            "opds" => novels::opds::novel_opds_server_save(
                self.app.clone(),
                self.novels(),
                None,
                name,
                url.to_string(),
                String::new(),
                None,
            )
            .await
            .map(|_| ())
            .map_err(app_err),
            _ => Err("sign in on this computer to add it".into()),
        }
    }

    async fn remove_server(&self, server: &str, url: &str, user: &str) -> R2<()> {
        match server {
            "suwayomi" => {
                let id = self
                    .manga()
                    .suwayomi
                    .records()
                    .into_iter()
                    .find(|r| norm(&r.url) == norm(url) && r.user_name == user)
                    .map(|r| r.server_id)
                    .ok_or("not added")?;
                manga::suwayomi::suwayomi_remove(self.app.clone(), self.manga(), id.to_string())
                    .await
                    .map_err(app_err)
            }
            "opds" => {
                let id = self
                    .novels()
                    .opds_records()
                    .into_iter()
                    .find(|r| norm(&r.url) == norm(url) && r.user == user)
                    .map(|r| r.source_id())
                    .ok_or("not added")?;
                novels::opds::novel_opds_server_remove(self.app.clone(), self.novels(), id.to_string())
                    .await
                    .map_err(app_err)
            }
            "jellyfin" => {
                let id = media::jellyfin::records(&self.media())
                    .into_iter()
                    .find(|r| norm(&r.url) == norm(url) && r.user_name == user)
                    .map(|r| r.source_id)
                    .ok_or("not added")?;
                media::jellyfin::media_server_remove(self.media(), id.to_string())
                    .await
                    .map_err(app_err)
            }
            _ => Ok(()),
        }
    }

    fn apply_source(&self, source_id: &str, d: &Value) -> R2<()> {
        let id: i64 = source_id.parse().map_err(err)?;
        self.apply_source_choices(source_id, d)?;
        let Some(settings) = d.get("settings").and_then(Value::as_object) else {
            return Ok(());
        };
        let state = self.manga();
        let conn = state.conn();
        for (k, v) in settings {
            if secret_name(k) {
                continue;
            }
            let current = mdb::pref_get(&conn, id, k)
                .ok()
                .flatten()
                .and_then(|j| serde_json::from_str::<Value>(&j).ok());
            if current.as_ref() != Some(v) {
                mdb::pref_set(&conn, id, k, Some(&v.to_string())).map_err(err)?;
            }
        }
        Ok(())
    }

    /// The row's `pinned` and `hidden`, when it has them: this computer takes them and from then on writes them.
    fn apply_source_choices(&self, source_id: &str, d: &Value) -> R2<()> {
        let pinned = d.get("pinned").and_then(Value::as_bool);
        let hidden = d.get("hidden").and_then(Value::as_bool);
        if pinned.is_none() && hidden.is_none() {
            return Ok(());
        }
        let prefs = self.app.state::<Arc<Prefs>>();
        let before = prefs.get().account;
        let mut next = SourceChoices::of(&before);
        if let Some(on) = pinned {
            set_member(&mut next.pinned, source_id, on);
        }
        if let Some(on) = hidden {
            set_member(&mut next.hidden, source_id, on);
        }
        let known = before.chosen_sources.iter().any(|c| c == source_id);
        if next == SourceChoices::of(&before) && known {
            return Ok(());
        }
        prefs
            .update(|p| {
                p.account.pinned_sources = next.pinned.clone();
                p.account.hidden_sources = next.hidden.clone();
                set_member(&mut p.account.chosen_sources, source_id, true);
            })
            .map_err(app_err)?;
        let _ = self.app.emit(EVENT_SOURCE_CHOICES, next);
        Ok(())
    }

    fn apply_langs(&self, d: &Value) -> R2<()> {
        let codes: Vec<String> = d
            .get("codes")
            .and_then(Value::as_array)
            .map(|a| a.iter().filter_map(|c| c.as_str().map(String::from)).collect())
            .unwrap_or_default();
        let every = d.get("show_every").and_then(Value::as_bool);
        self.app
            .state::<Arc<Prefs>>()
            .update(|p| {
                if !codes.is_empty() {
                    p.account.source_languages = codes.clone();
                }
                p.account.show_every_language = every.or(p.account.show_every_language);
            })
            .map_err(app_err)?;
        crate::desktop_settings::set_source_languages(&self.app, &codes, every, yorin_db::manga::now_ms());
        Ok(())
    }

    /// Tells the pages what changed: sources, the library (extensions bring sources) and the media lists.
    pub fn announce(&self) {
        let _ = self.app.emit(manga::commands::EVENT_LIBRARY_CHANGED, ());
        let _ = self.app.emit(media::commands::EVENT_MEDIA_CHANGED, ());
        let _ = self.app.emit(novels::EVENT_NOVELS_CHANGED, ());
    }
}

fn server_row(server: &str, url: &str, user: &str, name: &str) -> SetupLocal {
    let u = clean_url(url);
    row(
        format!("server:{server}:{}|{}", norm(url), setup::escape(user)),
        json!({ "url": u, "user": user, "name": name }),
    )
}

/// `aidoku` for a source list, `yorin-js` for an extension index. The index decides; a repo that can't be read and
/// has nothing installed is taken for `yorin-js`.
async fn repo_format(state: &MangaState, url: &str, installed: &[mdb::InstalledExtension]) -> &'static str {
    fn known(state: &MangaState, url: &str, installed: &[mdb::InstalledExtension]) -> Option<&'static str> {
        if state
            .aidoku_lists
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .contains_key(url)
        {
            return Some("aidoku");
        }
        if let Some(index) = state.indexes.read().unwrap_or_else(|e| e.into_inner()).get(url) {
            return Some(if index.iter().any(|e| aidoku::is_package(&e.pkg)) {
                "aidoku"
            } else {
                "yorin-js"
            });
        }
        let mine: Vec<_> = installed.iter().filter(|e| e.repo_url == url).collect();
        match mine.first() {
            Some(_) if mine.iter().any(|e| aidoku::is_package(&e.pkg)) => Some("aidoku"),
            Some(_) => Some("yorin-js"),
            None => None,
        }
    }
    if let Some(f) = known(state, url, installed) {
        return f;
    }
    if state.needs_index(url, false) {
        let _ = state.fetch_index(url).await;
    }
    known(state, url, installed).unwrap_or("yorin-js")
}

impl<Rt: Runtime> SetupDevice for Desktop<Rt> {
    fn platform(&self) -> PlanPlatform {
        PlanPlatform::desktop()
    }

    fn collect(&self) -> BoxFuture<'_, yorin_account::Result<Vec<SetupLocal>>> {
        Box::pin(async move { self.collect_all().await.map_err(invalid) })
    }

    fn source_ids(&self) -> BoxFuture<'_, yorin_account::Result<BTreeSet<String>>> {
        Box::pin(async move {
            let mut ids: BTreeSet<String> = self
                .manga()
                .source_names()
                .into_iter()
                .map(|(id, _)| id.to_string())
                .collect();
            ids.extend(self.media().sources.installed().iter().map(|i| i.id().to_string()));
            ids.extend(self.novels().manager.installed().iter().map(|p| p.id().to_string()));
            Ok(ids)
        })
    }

    fn skip(&self, row: &PlanRow) -> Option<String> {
        let novel_list = |u: &str| yorin_nuvio::skystream::is_novel_list_url(u);
        let bad = match setup::parse(&row.key)? {
            setup::SetupItem::Repo { format, url } => format == "nuvio" && novel_list(&url),
            setup::SetupItem::Nuvio { repo_url, .. } => novel_list(&repo_url),
            _ => false,
        };
        bad.then(|| NOT_NUVIO.to_string())
    }

    fn install<'a>(&'a self, row: &'a PlanRow) -> BoxFuture<'a, Option<String>> {
        Box::pin(async move { self.install_row(row).await.err() })
    }

    fn update<'a>(&'a self, row: &'a PlanRow) -> BoxFuture<'a, Option<String>> {
        Box::pin(async move { self.update_row(row).await.err() })
    }

    fn remove<'a>(&'a self, key: &'a str) -> BoxFuture<'a, Option<String>> {
        Box::pin(async move { self.remove_row(key).await.err() })
    }
}

// ── commands ────────────────────────────────────────────────────────────────────────────────

/// What Settings › Account and the Sources page show.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SetupStatus {
    /// Settings › Account › "Sync sources and extensions".
    pub enabled: bool,
    pub running: bool,
    /// The last plan; `None` before the first sync that carried setup.
    pub result: Option<SetupResult>,
}

pub async fn status<Rt: Runtime>(app: &AppHandle<Rt>) -> SetupStatus {
    let enabled = app.state::<Arc<Prefs>>().get().account.sync_setup;
    let svc = account::service(app);
    let (running, result) = match svc {
        Some(s) => (s.setup_running(), s.setup_result().await),
        None => (false, None),
    };
    SetupStatus {
        enabled,
        running,
        result,
    }
}

#[tauri::command]
#[specta::specta]
pub async fn setup_status<Rt: Runtime>(app: AppHandle<Rt>) -> Result<SetupStatus, AppError> {
    Ok(status(&app).await)
}

/// Settings › Account › "Sync sources and extensions". Turning it on syncs at once.
#[tauri::command]
#[specta::specta]
pub async fn setup_set_enabled<Rt: Runtime>(app: AppHandle<Rt>, enabled: bool) -> Result<SetupStatus, AppError> {
    app.state::<Arc<Prefs>>().update(|p| p.account.sync_setup = enabled)?;
    if enabled {
        account::nudge_now(&app);
    }
    let _ = app.emit(account::EVENT_ACCOUNT, ());
    Ok(status(&app).await)
}

/// Works through the failed rows again (one key, or all).
#[tauri::command]
#[specta::specta]
pub async fn setup_retry<Rt: Runtime>(app: AppHandle<Rt>, key: Option<String>) -> Result<SetupStatus, AppError> {
    if let Some(svc) = account::service(&app) {
        let only: Option<BTreeSet<String>> = match key {
            Some(k) => Some(BTreeSet::from([k])),
            None => svc
                .setup_result()
                .await
                .map(|r| r.failed.into_iter().map(|e| e.key).collect()),
        };
        if let Some(only) = only {
            svc.apply_setup(&app, Some(only)).await?;
        }
    }
    Ok(status(&app).await)
}

/// "Don't set up here" (`skip`) or "Set up here" for one row. On this computer only: it is not synced or backed up.
/// Setting up again works only that row through (and what waits on it, for a repository), so the row lands where it
/// belongs; with setup sync off nothing is installed and the row returns to the group it was skipped out of. A row
/// that fails to set up shows in the result, not as an error of this action.
#[tauri::command]
#[specta::specta]
pub async fn setup_skip<Rt: Runtime>(app: AppHandle<Rt>, key: String, skip: bool) -> Result<SetupStatus, AppError> {
    if let Some(svc) = account::service(&app) {
        let applies = svc.setup_applies(&app);
        svc.skip_setup(key.clone(), skip, !skip && !applies).await?;
        if !skip && applies {
            // The outcome of the row is in the stored result; only the row itself is worked through.
            let _ = svc.apply_setup(&app, Some(BTreeSet::from([key]))).await;
        }
    }
    let _ = app.emit(account::EVENT_ACCOUNT, ());
    Ok(status(&app).await)
}

/// The source languages the account carried before the settings held them: the webview takes them over once.
#[tauri::command]
#[specta::specta]
pub async fn setup_languages<Rt: Runtime>(app: AppHandle<Rt>) -> Result<Vec<String>, AppError> {
    Ok(app.state::<Arc<Prefs>>().get().account.source_languages)
}

/// Browse's pinned and hidden sources, as decimal source IDs (pins in pin order).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, serde::Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SourceChoices {
    pub pinned: Vec<String>,
    pub hidden: Vec<String>,
}

impl SourceChoices {
    fn of(account: &crate::prefs::AccountPrefs) -> Self {
        Self {
            pinned: account.pinned_sources.clone(),
            hidden: account.hidden_sources.clone(),
        }
    }
}

fn set_member(list: &mut Vec<String>, id: &str, on: bool) {
    let has = list.iter().any(|x| x == id);
    if on && !has {
        list.push(id.to_string());
    } else if !on && has {
        list.retain(|x| x != id);
    }
}

/// Sources that were pinned or hidden in either list: the ones this computer chose for (and keeps writing).
fn chosen_after(before: &SourceChoices, after: &SourceChoices, chosen: &[String]) -> Vec<String> {
    let mut out = chosen.to_vec();
    for id in before
        .pinned
        .iter()
        .chain(&before.hidden)
        .chain(&after.pinned)
        .chain(&after.hidden)
    {
        set_member(&mut out, id, true);
    }
    out
}

/// The webview's pinned and hidden sources (decimal source IDs, every kind): what the account carries in the
/// `source` rows. With `choices`, this computer's change is kept and synced; without, the current ones are returned.
#[tauri::command]
#[specta::specta]
pub async fn setup_source_choices<Rt: Runtime>(
    app: AppHandle<Rt>,
    choices: Option<SourceChoices>,
) -> Result<SourceChoices, AppError> {
    let prefs = app.state::<Arc<Prefs>>();
    if let Some(next) = choices {
        let account = prefs.get().account;
        let before = SourceChoices::of(&account);
        if before != next {
            let chosen = chosen_after(&before, &next, &account.chosen_sources);
            prefs.update(|p| {
                p.account.pinned_sources = next.pinned.clone();
                p.account.hidden_sources = next.hidden.clone();
                p.account.chosen_sources = chosen.clone();
            })?;
            if prefs.get().account.sync_setup {
                account::nudge(&app);
            }
        }
    }
    Ok(SourceChoices::of(&prefs.get().account))
}

/// What the toast says after a sync that set something up.
#[derive(Debug, Clone, Serialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SetupNotice {
    pub changed: u32,
    pub total: u32,
    pub ready: u32,
    pub need_you: u32,
    pub failed: u32,
}

pub fn notice(r: &SetupResult) -> SetupNotice {
    SetupNotice {
        changed: r.changed,
        total: r.total() as u32,
        ready: r.ready.len() as u32,
        need_you: r.needs_you.len() as u32,
        failed: r.failed.len() as u32,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_source_pinned_or_hidden_here_stays_chosen_after_an_unpin() {
        let before = SourceChoices {
            pinned: vec!["1".into()],
            hidden: vec![],
        };
        let after = SourceChoices {
            pinned: vec![],
            hidden: vec!["2".into()],
        };
        assert_eq!(chosen_after(&before, &after, &["9".into()]), vec!["9", "1", "2"]);
        let mut list = vec!["1".to_string()];
        set_member(&mut list, "1", true);
        set_member(&mut list, "3", true);
        set_member(&mut list, "1", false);
        assert_eq!(list, vec!["3"]);
    }
}
