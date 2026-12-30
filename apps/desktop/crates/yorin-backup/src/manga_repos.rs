//! Manga source repos in backups (`ShioriExtras.mangaRepos`, field 7): desktop's `desktop_repo` rows (Yorin JS repos,
//! Aidoku source lists and the shim repos in one table), its IReader indexes (`novel_source_repo.kind = 'ireader'`,
//! where their JS sources run) and the rows of kinds it doesn't run (`desktop_kept_repo`: Kotatsu files, Shosetsu
//! repositories, kinds from newer apps), kept as they came and written back. APK repos never go here (Android writes
//! Mihon's in top-level 106). Kinds: `docs/media-backup-format.md`, "ShioriExtras".
//!
//! A restore merges (`contracts/fixtures/backup/manga_repos_cases.json`): a repo whose URL, normalised as the setup
//! keys, matches one already here (kept rows included) is skipped; the others are added, or kept when desktop
//! doesn't run their kind; nothing is removed.

use std::collections::{HashMap, HashSet};

use yorin_db::rusqlite::{params, Connection, Transaction};

use crate::model::{Backup, BackupMangaRepo, BackupMediaSourceRepo};
use crate::{Error, ExportContext, RestoreSummary, DESKTOP_APP_ID};

/// A Yorin JS `index.json`.
pub const YORIN_JS: &str = "yorin-js";
/// An Aidoku source list.
pub const AIDOKU: &str = "aidoku";
/// A Paperback repository (the folder of its `versioning.json`).
pub const PAPERBACK: &str = "paperback";
/// A Mana source list.
pub const MANA: &str = "mana";
/// A Suwatte runner list.
pub const SUWATTE: &str = "suwatte";
/// A Seanime extension manifest.
pub const SEANIME: &str = "seanime";
/// An IReader index, for its JS and APK/JAR entries alike; desktop keeps it with the novel repos and runs its JS ones.
pub const IREADER: &str = "ireader";
/// A Kotatsu parsers file (its address); runs only where the JVM host does (Android).
pub const KOTATSU: &str = "kotatsu";
/// A Shosetsu repository; runs only where the JVM host does (Android).
pub const SHOSETSU: &str = "shosetsu";
/// The kinds desktop runs.
pub const RUNS: [&str; 7] = [YORIN_JS, AIDOKU, PAPERBACK, MANA, SUWATTE, SEANIME, IREADER];
/// The kinds that go in `desktop_repo` (the others it runs live elsewhere).
const MANGA_TABLE: [&str; 6] = [YORIN_JS, AIDOKU, PAPERBACK, MANA, SUWATTE, SEANIME];

/// The setup URL normalisation (`setup-keys.json`), or the trimmed text when it isn't a URL.
pub fn key(url: &str) -> String {
    yorin_account::setup::normalize(url).unwrap_or_else(|| url.trim().to_string())
}

/// The kinds an older Flutter build wrote in `mediaSourceRepos` (field 4); they are manga repos.
pub const LEGACY_MEDIA_KINDS: [&str; 4] = [PAPERBACK, MANA, SUWATTE, SEANIME];

/// An older backup's layout read as today's (`contracts/fixtures/backup/repo_layout_cases.json`, `lift`): field 4
/// rows of [`LEGACY_MEDIA_KINDS`] follow the field 7 rows as manga repos and are no media repos.
pub fn lift(
    manga_repos: &[BackupMangaRepo],
    media_source_repos: &[BackupMediaSourceRepo],
) -> (Vec<BackupMangaRepo>, Vec<BackupMediaSourceRepo>) {
    let (shims, media): (Vec<_>, Vec<_>) = media_source_repos
        .iter()
        .cloned()
        .partition(|r| LEGACY_MEDIA_KINDS.contains(&r.kind.as_str()));
    let manga = manga_repos
        .iter()
        .cloned()
        .chain(shims.into_iter().map(|r| BackupMangaRepo::new(r.url, r.name, r.kind)))
        .collect();
    (manga, media)
}

/// What a restore does with a backup's repos: `added` go to the lists of their kinds, `kept` are kept unrun.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Merged {
    pub added: Vec<BackupMangaRepo>,
    pub kept: Vec<BackupMangaRepo>,
}

/// The repos of `backup` for a device that has the repos at `local` (kept ones included) and runs `runs`, in backup
/// order, with their URL trimmed. A repo is skipped when its URL is empty or its `key` (the normalised URL) matches
/// one already there under any kind, or one before it: one address is one repo, the first row wins. The rest are
/// `added` when their kind is run, else `kept`.
pub fn merge(backup: &[BackupMangaRepo], local: &[&str], runs: &[&str], key: impl Fn(&str) -> String) -> Merged {
    let mut seen: HashSet<String> = local.iter().map(|u| key(u)).collect();
    let mut merged = Merged::default();
    for repo in backup {
        let url = repo.url.trim();
        if url.is_empty() || !seen.insert(key(url)) {
            continue;
        }
        let row = BackupMangaRepo::new(url, repo.name.clone(), repo.kind.clone());
        if runs.contains(&repo.kind.as_str()) {
            merged.added.push(row);
        } else {
            merged.kept.push(row);
        }
    }
    merged
}

/// The repos of `backup` to add to the lists desktop runs ([`merge`]'s `added`).
pub fn to_restore(
    backup: &[BackupMangaRepo],
    local: &[&str],
    runs: &[&str],
    key: impl Fn(&str) -> String,
) -> Vec<BackupMangaRepo> {
    merge(backup, local, runs, key).added
}

/// The kind to export for a repo: the stored one when it is a kind desktop runs; else (a row from before the column)
/// `aidoku` for an `index.min.json` address, else what the app read this session, else `aidoku` when an Aidoku
/// package was installed from it, else `yorin-js`.
pub fn choose_kind(stored: Option<&str>, url: &str, session: Option<&str>, aidoku_installed: bool) -> String {
    if let Some(kind) = stored.filter(|k| MANGA_TABLE.contains(k)) {
        return kind.to_string();
    }
    let path = url.split(['?', '#']).next().unwrap_or(url);
    if path.ends_with("/index.min.json") {
        return AIDOKU.to_string();
    }
    if let Some(kind) = session.filter(|k| MANGA_TABLE.contains(k)) {
        return kind.to_string();
    }
    if aidoku_installed { AIDOKU } else { YORIN_JS }.to_string()
}

/// Adds `desktop_repo` to the backup's extras, each with its kind (see [`choose_kind`]).
pub(crate) fn add_manga_repos(conn: &Connection, backup: &mut Backup, context: &ExportContext) -> Result<(), Error> {
    let known: HashMap<&str, &str> = context
        .manga_repo_kinds
        .iter()
        .map(|(url, kind)| (url.as_str(), kind.as_str()))
        .collect();
    let aidoku: HashSet<String> = {
        let mut stmt = conn.prepare("SELECT DISTINCT repo_url FROM desktop_extension WHERE pkg LIKE 'aidoku:%'")?;
        let rows = stmt.query_map([], |r| r.get::<_, String>(0))?;
        rows.collect::<Result<_, _>>()?
    };
    let repos: Vec<BackupMangaRepo> = {
        let mut stmt = conn.prepare("SELECT url, name, kind FROM desktop_repo ORDER BY added_at, url")?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, Option<String>>(2)?,
            ))
        })?;
        rows.collect::<Result<Vec<_>, _>>()?
            .into_iter()
            .map(|(url, name, stored)| {
                let kind = choose_kind(
                    stored.as_deref(),
                    &url,
                    known.get(url.as_str()).copied(),
                    aidoku.contains(&url),
                );
                BackupMangaRepo { url, name, kind }
            })
            .collect()
    };
    let ireader = rows(
        conn,
        "SELECT url, name, kind FROM novel_source_repo WHERE kind = 'ireader' ORDER BY position, url",
    )?;
    let kept = rows(
        conn,
        "SELECT url, name, kind FROM desktop_kept_repo ORDER BY added_at, url",
    )?;
    // One address is one row, the first one written.
    let mut seen = HashSet::new();
    let repos: Vec<BackupMangaRepo> = repos
        .into_iter()
        .chain(ireader)
        .chain(kept)
        .filter(|r| seen.insert(key(&r.url)))
        .collect();
    if !repos.is_empty() {
        let extras = backup
            .extras
            .get_or_insert_with(|| crate::ShioriExtras::new(DESKTOP_APP_ID));
        extras.manga_repos = repos;
    }
    Ok(())
}

fn rows(conn: &Connection, sql: &str) -> Result<Vec<BackupMangaRepo>, Error> {
    let mut stmt = conn.prepare(sql)?;
    let rows = stmt.query_map([], |r| {
        Ok(BackupMangaRepo {
            url: r.get(0)?,
            name: r.get(1)?,
            kind: r.get(2)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Merges the backup's manga repos into `desktop_repo`, IReader indexes into `novel_source_repo` and the kinds
/// desktop doesn't run into `desktop_kept_repo`.
pub(crate) fn restore_manga_repos(
    tx: &Transaction,
    backup: &Backup,
    now: i64,
    summary: &mut RestoreSummary,
) -> Result<(), Error> {
    let Some(extras) = &backup.extras else {
        return Ok(());
    };
    let local: Vec<String> = {
        let mut stmt = tx.prepare(
            "SELECT url FROM desktop_repo UNION ALL SELECT url FROM novel_source_repo WHERE kind = 'ireader' \
             UNION ALL SELECT url FROM desktop_kept_repo",
        )?;
        let rows = stmt.query_map([], |r| r.get::<_, String>(0))?;
        rows.collect::<Result<_, _>>()?
    };
    let local: Vec<&str> = local.iter().map(String::as_str).collect();
    let (repos, _) = lift(&extras.manga_repos, &extras.media_source_repos);
    let merged = merge(&repos, &local, &RUNS, key);
    for repo in merged.added {
        let name = if repo.name.is_empty() {
            host(&repo.url)
        } else {
            repo.name.clone()
        };
        summary.manga_repos_added += if repo.kind == IREADER {
            tx.execute(
                "INSERT OR IGNORE INTO novel_source_repo (url, name, kind, added_at, position) \
                 VALUES (?1, ?2, 'ireader', ?3, (SELECT COALESCE(MAX(position), -1) + 1 FROM novel_source_repo))",
                params![repo.url, name, now],
            )?
        } else {
            tx.execute(
                "INSERT OR IGNORE INTO desktop_repo (url, name, added_at, kind) VALUES (?1, ?2, ?3, ?4)",
                params![repo.url, name, now, repo.kind],
            )?
        } as u32;
    }
    for repo in merged.kept {
        tx.execute(
            "INSERT OR IGNORE INTO desktop_kept_repo (url, name, kind, added_at) VALUES (?1, ?2, ?3, ?4)",
            params![repo.url, repo.name, repo.kind, now],
        )?;
    }
    Ok(())
}

/// The host of `url`, or the URL itself, for a repo the backup gives no name.
fn host(url: &str) -> String {
    url.split_once("://")
        .and_then(|(_, rest)| rest.split(['/', '?', '#']).next())
        .map(|authority| authority.rsplit('@').next().unwrap_or(authority).to_string())
        .filter(|h| !h.is_empty())
        .unwrap_or_else(|| url.to_string())
}
