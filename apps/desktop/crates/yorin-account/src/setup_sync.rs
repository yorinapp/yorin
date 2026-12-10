//! Setup rows in the account sync (contract, Setup; `docs/setup-sync.md`): compares this computer's setup with the
//! mirror to find the rows to push, and works through the mirror rows this computer doesn't have yet. What a
//! computer *has* (repos, extensions, add-ons, servers) is the app's: it implements [`SetupDevice`]; the rules are
//! in [`crate::setup`].
//!
//! Local state lives with the rest of the mirror: the rows in `desktop_cloud_row` (`tbl = 'setup'`, with their
//! `applied` mark) and, in `desktop_cloud_meta`, the change stamps (`setup_stamps`), the first-merge baseline and
//! the last plan result.

use std::{
    collections::{BTreeMap, BTreeSet, HashMap},
    sync::{Arc, Mutex},
};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use specta::Type;
use yorin_db::rusqlite::Connection;

use crate::{
    engine::with_db,
    http::BoxFuture,
    merge::{Row, Table},
    setup::{self, PlanLocal, PlanPlatform, PlanRow, SetupPlan},
    store, Result,
};

pub const META_RESULT: &str = "setup_result";
pub const META_BASELINE: &str = "setup_baseline";
pub const META_CATCHUP: &str = "setup_catchup";
const META_STAMPS: &str = "setup_stamps";
/// Keys the user chose not to set up on this computer (a JSON array). Local only: never pushed, never in a backup.
pub const META_SKIPPED: &str = "setup_skipped";
/// Where each skipped row stood when it was skipped (`key -> (group, entry)`), so setting it up again with nothing to
/// install (setup sync off) returns it there.
const META_SKIPPED_FROM: &str = "setup_skipped_from";
/// A stamp whose row was just applied from the cloud: the next scan keeps its time and takes the fingerprint.
const ADOPT: &str = "~adopt";

/// One of this computer's setup items in contract shape.
#[derive(Debug, Clone, PartialEq)]
pub struct SetupLocal {
    pub key: String,
    pub kind: String,
    pub data: Value,
}

/// What this computer can collect and do. The app implements it over its repos, extensions, add-ons and servers.
pub trait SetupDevice: Send + Sync {
    fn platform(&self) -> PlanPlatform {
        PlanPlatform::desktop()
    }

    /// Every live setup item this computer has. Fails when it can't tell (so nothing is taken for removed).
    fn collect(&self) -> BoxFuture<'_, Result<Vec<SetupLocal>>>;

    /// The ids of the installed sources, as decimal text.
    fn source_ids(&self) -> BoxFuture<'_, Result<BTreeSet<String>>>;

    /// Why this row can't be set up on this computer at all (not a failure that retrying could mend), or `None`.
    fn skip(&self, _row: &PlanRow) -> Option<String> {
        None
    }

    /// Installs the row's item and applies its state. `None` on success, else why not.
    fn install<'a>(&'a self, row: &'a PlanRow) -> BoxFuture<'a, Option<String>>;

    /// Applies the row's state (settings, `enabled`, `position`) to the item this computer has.
    fn update<'a>(&'a self, row: &'a PlanRow) -> BoxFuture<'a, Option<String>>;

    fn remove<'a>(&'a self, key: &'a str) -> BoxFuture<'a, Option<String>>;
}

/// A line of the dialog. `reason` is the contract's (`secret`, `sign_in`, `platform`, `unknown`, `invalid`) or
/// `error` with the `message`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SetupEntry {
    pub key: String,
    pub name: String,
    pub reason: Option<String>,
    pub message: Option<String>,
    /// For a repository that failed or can't be used here: how many of its extensions, sources or plugins wait on it.
    /// They are not listed (or tried) one by one; one Retry on the repository tries them all.
    #[serde(default)]
    pub dependents: u32,
}

/// The last plan, as the dialog shows it.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, Type)]
#[serde(rename_all = "camelCase")]
pub struct SetupResult {
    /// Unix ms.
    pub at: f64,
    pub ready: Vec<SetupEntry>,
    pub needs_you: Vec<SetupEntry>,
    pub failed: Vec<SetupEntry>,
    pub unavailable: Vec<SetupEntry>,
    /// Rows the user chose not to set up here: out of the groups and the counts, never tried, until set up again.
    #[serde(default)]
    pub skipped: Vec<SetupEntry>,
    /// Items this run installed, updated or removed: the toast shows only when above 0.
    pub changed: u32,
}

impl SetupResult {
    pub fn total(&self) -> usize {
        self.ready.len() + self.needs_you.len() + self.failed.len()
    }
}

/// The groups a row can be skipped out of.
const GROUPS: [&str; 3] = ["needs_you", "failed", "unavailable"];

fn group_mut<'a>(result: &'a mut SetupResult, group: &str) -> &'a mut Vec<SetupEntry> {
    match group {
        "failed" => &mut result.failed,
        "unavailable" => &mut result.unavailable,
        _ => &mut result.needs_you,
    }
}

/// Takes the entry for `key` out of Needs you, Failed or Not on this device: its group and the entry.
fn take_from_groups(result: &mut SetupResult, key: &str) -> Option<(&'static str, SetupEntry)> {
    for group in GROUPS {
        let list = group_mut(result, group);
        if let Some(i) = list.iter().position(|e| e.key == key) {
            return Some((group, list.remove(i)));
        }
    }
    None
}

/// Moves the entry for `key` from Needs you, Failed or Not on this device into `skipped` (`on`), or back out of
/// `skipped` (the next apply puts it where it belongs). Returns whether the result changed.
pub fn skip_in_result(result: &mut SetupResult, key: &str, on: bool) -> bool {
    if on {
        match take_from_groups(result, key) {
            Some((_, e)) if !result.skipped.iter().any(|s| s.key == key) => {
                result.skipped.push(e);
                result.skipped.sort_by(|a, b| a.key.cmp(&b.key));
                true
            }
            Some(_) => true,
            None => false,
        }
    } else {
        let before = result.skipped.len();
        result.skipped.retain(|e| e.key != key);
        result.skipped.len() != before
    }
}

/// Returns a skipped row to the group it was skipped out of (`from`: group and entry as they were), or to Needs you
/// when that isn't known. Returns whether the result changed.
pub fn unskip_to_group(result: &mut SetupResult, key: &str, from: Option<(String, SetupEntry)>) -> bool {
    let Some(i) = result.skipped.iter().position(|e| e.key == key) else {
        return false;
    };
    let kept = result.skipped.remove(i);
    let (group, entry) = from.unwrap_or_else(|| ("needs_you".into(), kept));
    let list = group_mut(result, &group);
    if !list.iter().any(|e| e.key == key) {
        list.push(entry);
        list.sort_by(|a, b| a.key.cmp(&b.key));
    }
    true
}

fn load_origins(conn: &Connection) -> Result<BTreeMap<String, (String, SetupEntry)>> {
    let raw = store::meta_get(conn, META_SKIPPED_FROM)?.unwrap_or_default();
    Ok(serde_json::from_str(&raw).unwrap_or_default())
}

fn save_origins(conn: &Connection, origins: &BTreeMap<String, (String, SetupEntry)>) -> Result<()> {
    store::meta_set(
        conn,
        META_SKIPPED_FROM,
        &serde_json::to_string(origins).unwrap_or_default(),
    )
}

fn load_skipped(conn: &Connection) -> Result<BTreeSet<String>> {
    let raw = store::meta_get(conn, META_SKIPPED)?.unwrap_or_default();
    Ok(serde_json::from_str(&raw).unwrap_or_default())
}

/// "Don't set up here" (`on`) or "Set up here" for one row, on this computer only. Updates the last plan so the
/// dialog reflects it at once. Undoing with `restore` (nothing will be applied: setup sync is off) puts the row back
/// in the group it was skipped out of; otherwise the caller applies that row (and what waits on it), which places it.
pub async fn set_skipped(db: &Arc<Mutex<Connection>>, key: String, on: bool, restore: bool) -> Result<()> {
    with_db(db, move |conn| {
        let mut keys = load_skipped(conn)?;
        let mut origins = load_origins(conn)?;
        if on {
            keys.insert(key.clone());
        } else {
            keys.remove(&key);
        }
        store::meta_set(conn, META_SKIPPED, &serde_json::to_string(&keys).unwrap_or_default())?;
        let mut result = store::meta_get(conn, META_RESULT)?.and_then(|j| serde_json::from_str::<SetupResult>(&j).ok());
        if on {
            if let Some(r) = result.as_mut() {
                if let Some((group, e)) = take_from_groups(r, &key) {
                    origins.insert(key.clone(), (group.to_string(), e.clone()));
                    r.skipped.push(e);
                    r.skipped.sort_by(|a, b| a.key.cmp(&b.key));
                    r.skipped.dedup_by(|a, b| a.key == b.key);
                    store::meta_set(conn, META_RESULT, &serde_json::to_string(r).unwrap_or_default())?;
                }
            }
        } else {
            let from = origins.remove(&key);
            if let Some(r) = result.as_mut() {
                let changed = if restore {
                    unskip_to_group(r, &key, from)
                } else {
                    skip_in_result(r, &key, false)
                };
                if changed {
                    store::meta_set(conn, META_RESULT, &serde_json::to_string(r).unwrap_or_default())?;
                }
            }
        }
        save_origins(conn, &origins)?;
        Ok(())
    })
    .await
}

// ── stamps ──────────────────────────────────────────────────────────────────────────────────

type Stamps = BTreeMap<String, (String, i64)>;

fn load_stamps(conn: &Connection) -> Result<Stamps> {
    let raw = store::meta_get(conn, META_STAMPS)?.unwrap_or_default();
    Ok(serde_json::from_str(&raw).unwrap_or_default())
}

fn save_stamps(conn: &Connection, stamps: &Stamps) -> Result<()> {
    store::meta_set(conn, META_STAMPS, &serde_json::to_string(stamps).unwrap_or_default())
}

fn name_of(key: &str, data: &Value) -> String {
    data.get("name")
        .and_then(Value::as_str)
        .filter(|n| !n.trim().is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| {
            let rest = key.split_once(':').map_or(key, |(_, r)| r);
            let rest = rest.split_once(':').map_or(rest, |(_, r)| r);
            if rest.is_empty() { key } else { rest }.to_string()
        })
}

/// Whether the first merge of setup is still to come on this account: tombstones remove nothing then.
pub async fn first_merge(db: &Arc<Mutex<Connection>>) -> Result<bool> {
    with_db(db, |c| Ok(store::meta_get(c, META_BASELINE)?.is_none())).await
}

pub async fn result(db: &Arc<Mutex<Connection>>) -> Result<Option<SetupResult>> {
    with_db(db, |c| {
        Ok(store::meta_get(c, META_RESULT)?.and_then(|j| serde_json::from_str(&j).ok()))
    })
    .await
}

fn row_of(l: &SetupLocal, data: Value, updated_at: i64) -> Row {
    Row {
        table: Table::Setup,
        key: l.key.clone(),
        kind: Some(l.kind.clone()),
        data,
        updated_at,
        deleted: false,
    }
}

/// Compares this computer's setup with the mirror and returns the rows to push: new items, local changes, items
/// removed here (tombstones) and live items an incoming first-sign-in tombstone must not remove. `offset` is server
/// time minus device time; `now` is device ms.
pub async fn reconcile(
    device: &dyn SetupDevice,
    db: &Arc<Mutex<Connection>>,
    first_merge: bool,
    offset: i64,
    now: i64,
) -> Result<Vec<Row>> {
    let local: BTreeMap<String, SetupLocal> = device
        .collect()
        .await?
        .into_iter()
        .map(|l| (l.key.clone(), l))
        .collect();
    let cloud_now = now + offset;
    with_db(db, move |conn| {
        let mut stamps = load_stamps(conn)?;
        let mirror = store::load_mirror(conn, Table::Setup)?;
        let mut fresh: Stamps = stamps.clone();
        for l in local.values() {
            let fp = setup::fingerprint(&l.kind, &l.data);
            match stamps.get(&l.key) {
                None => {
                    fresh.insert(l.key.clone(), (fp, if first_merge { 0 } else { cloud_now }));
                }
                Some((old, at)) if old == ADOPT => {
                    fresh.insert(l.key.clone(), (fp, *at));
                }
                Some((old, _)) if *old != fp => {
                    fresh.insert(l.key.clone(), (fp, cloud_now));
                }
                _ => {}
            }
        }
        let gone: BTreeSet<String> = if first_merge {
            BTreeSet::new()
        } else {
            stamps.keys().filter(|k| !local.contains_key(*k)).cloned().collect()
        };
        for k in &gone {
            fresh.remove(k);
        }
        stamps = fresh;
        save_stamps(conn, &stamps)?;
        store::meta_set(conn, META_BASELINE, "1")?;

        let mut push = vec![];
        let keys: BTreeSet<&String> = local.keys().chain(mirror.keys()).collect();
        for key in keys {
            let l = local.get(key);
            let c = mirror.get(key);
            let stamp = stamps.get(key).map_or(0, |(_, at)| *at);
            match (l, c) {
                (Some(l), None) => {
                    push.push(row_of(l, l.data.clone(), if stamp > 0 { stamp } else { cloud_now }));
                }
                (Some(l), Some(c)) => {
                    let same = !c.deleted && !setup::differs(&l.kind, &l.data, &c.data);
                    if same {
                        if !c.applied {
                            store::set_applied(conn, Table::Setup, key)?;
                        }
                        continue;
                    }
                    let r = setup::resolve(Some((stamp, false)), c.updated_at, c.deleted, first_merge);
                    if r.take_incoming {
                        continue;
                    }
                    let base = if c.deleted { Value::Null } else { c.data.clone() };
                    let data = setup::overlay(&base, &l.data);
                    let at = if r.restamp {
                        cloud_now
                    } else {
                        stamp.max(c.updated_at + 1)
                    };
                    push.push(row_of(l, data, at));
                }
                (None, Some(c)) => {
                    if gone.contains(key) && !c.deleted {
                        push.push(Row {
                            table: Table::Setup,
                            key: key.clone(),
                            kind: c.kind.clone(),
                            data: c.data.clone(),
                            updated_at: cloud_now.max(c.updated_at + 1),
                            deleted: true,
                        });
                    } else if c.deleted && !c.applied {
                        store::set_applied(conn, Table::Setup, key)?;
                    }
                }
                (None, None) => {}
            }
        }
        Ok(push)
    })
    .await
}

fn plan_row(key: &str, c: &store::MirrorRow) -> PlanRow {
    PlanRow {
        key: key.to_string(),
        kind: c
            .kind
            .clone()
            .unwrap_or_else(|| key.split(':').next().unwrap_or_default().to_string()),
        data: c.data.clone(),
        deleted: c.deleted,
    }
}

/// Repos first, then what comes from them, then what refers to those.
fn order(kind: &str) -> u8 {
    match kind {
        "repo" => 0,
        "ext" | "media" | "plugin" | "nuvio" => 1,
        "addon" | "server" => 2,
        "langs" => 3,
        _ => 4,
    }
}

async fn adopt(db: &Arc<Mutex<Connection>>, key: String, updated_at: i64) -> Result<()> {
    with_db(db, move |conn| {
        store::set_applied(conn, Table::Setup, &key)?;
        let mut stamps = load_stamps(conn)?;
        stamps.insert(key, (ADOPT.to_string(), updated_at));
        save_stamps(conn, &stamps)
    })
    .await
}

/// Works through the mirror rows this computer doesn't have or hasn't applied (only `only` when given), records the
/// outcome and returns it. `allow_remove` is false during the first merge of an account: tombstones remove nothing.
pub async fn apply(
    device: &dyn SetupDevice,
    db: &Arc<Mutex<Connection>>,
    only: Option<&BTreeSet<String>>,
    allow_remove: bool,
    now: i64,
) -> Result<SetupResult> {
    let mirror: HashMap<String, store::MirrorRow> = with_db(db, |c| store::load_mirror(c, Table::Setup)).await?;
    // Retrying a repository retries what waits on it.
    let expanded: Option<BTreeSet<String>> = only.map(|o| {
        let mut all = o.clone();
        for key in o {
            if let Some(url) = repo_address(key) {
                all.extend(
                    mirror
                        .iter()
                        .filter(|(_, c)| !c.deleted)
                        .filter(|(k, c)| parent_address(&plan_row(k, c)) == Some(url.as_str()))
                        .map(|(k, _)| k.clone()),
                );
            }
        }
        all
    });
    let only = expanded.as_ref();
    // A skip lasts as long as its row: keys whose row is deleted or gone are dropped.
    let skipped_keys = with_db(db, {
        let live: BTreeSet<String> = mirror
            .iter()
            .filter(|(_, c)| !c.deleted)
            .map(|(k, _)| k.clone())
            .collect();
        move |c| {
            let mut keys = load_skipped(c)?;
            let before = keys.len();
            keys.retain(|k| live.contains(k));
            if keys.len() != before {
                store::meta_set(c, META_SKIPPED, &serde_json::to_string(&keys).unwrap_or_default())?;
                let mut origins = load_origins(c)?;
                origins.retain(|k, _| keys.contains(k));
                save_origins(c, &origins)?;
            }
            Ok(keys)
        }
    })
    .await?;
    // What waits on a skipped repository is skipped with it.
    let skipped_repos: BTreeSet<String> = skipped_keys.iter().filter_map(|k| repo_address(k)).collect();
    // A deleted row always passes: its deletion is applied whether or not it was skipped.
    let is_skipped = |k: &str, c: &store::MirrorRow| {
        !c.deleted
            && (skipped_keys.contains(k) || parent_address(&plan_row(k, c)).is_some_and(|u| skipped_repos.contains(u)))
    };
    let here: BTreeSet<String> = device.collect().await?.into_iter().map(|l| l.key).collect();
    let sources = device.source_ids().await?;
    let mut rows: Vec<PlanRow> = mirror
        .iter()
        .filter(|(k, c)| !is_skipped(k, c))
        .filter(|(k, c)| only.is_none_or(|o| o.contains(*k)) && (!c.applied || (!c.deleted && !here.contains(*k))))
        .map(|(k, c)| plan_row(k, c))
        .collect();
    rows.sort_by(|a, b| a.key.cmp(&b.key));
    let mut plan: SetupPlan = setup::plan(
        &rows,
        &PlanLocal {
            installed: here.clone(),
            sources,
        },
        &device.platform(),
    );
    if !allow_remove {
        plan.remove.clear();
    }
    let by_key: HashMap<&str, &PlanRow> = rows.iter().map(|r| (r.key.as_str(), r)).collect();
    let mut failed: BTreeMap<String, SetupEntry> = BTreeMap::new();
    let mut skipped: BTreeMap<String, SetupEntry> = BTreeMap::new();
    // Repositories that didn't come up (address -> key): what waits on them isn't tried.
    let mut blocked: HashMap<String, String> = HashMap::new();
    let mut waiting: BTreeMap<String, u32> = BTreeMap::new();
    let mut changed = 0u32;

    let ordered = |keys: &[String], reverse: bool| -> Vec<String> {
        let mut v = keys.to_vec();
        v.sort_by_key(|k| (order(&by_key[k.as_str()].kind), k.clone()));
        if reverse {
            v.reverse();
        }
        v
    };

    for key in ordered(&plan.remove, true) {
        let row = by_key[key.as_str()];
        match device.remove(&key).await {
            None => {
                with_db(db, {
                    let key = key.clone();
                    move |conn| {
                        store::set_applied(conn, Table::Setup, &key)?;
                        let mut stamps = load_stamps(conn)?;
                        stamps.remove(&key);
                        save_stamps(conn, &stamps)
                    }
                })
                .await?;
                changed += 1;
            }
            Some(e) => {
                failed.insert(key.clone(), entry(&key, &row.data, Some("error"), Some(e)));
            }
        }
    }
    for (keys, installing) in [(&plan.install, true), (&plan.update, false)] {
        for key in ordered(keys, false) {
            let row = by_key[key.as_str()];
            if installing {
                if let Some(repo) = parent_address(row).and_then(|u| blocked.get(u)) {
                    *waiting.entry(repo.clone()).or_default() += 1;
                    continue;
                }
                if let Some(why) = device.skip(row) {
                    if let Some(url) = repo_address(&key) {
                        blocked.insert(url, key.clone());
                    }
                    skipped.insert(key.clone(), entry(&key, &row.data, Some("unknown"), Some(why)));
                    continue;
                }
            }
            let error = if installing {
                device.install(row).await
            } else {
                device.update(row).await
            };
            match error {
                None => {
                    let at = mirror[&key].updated_at;
                    adopt(db, key.clone(), at).await?;
                    changed += 1;
                }
                Some(e) => {
                    if installing {
                        if let Some(url) = repo_address(&key) {
                            blocked.insert(url, key.clone());
                        }
                    }
                    failed.insert(key.clone(), entry(&key, &row.data, Some("error"), Some(e)));
                }
            }
        }
    }
    for (repo, n) in &waiting {
        if let Some(e) = failed.get_mut(repo).or_else(|| skipped.get_mut(repo)) {
            e.dependents = *n;
        }
    }
    // An update that changed nothing counts for nothing in the toast.
    let silent = plan.update.iter().filter(|k| !failed.contains_key(*k)).count() as u32;
    changed = changed.saturating_sub(silent);
    for r in &plan.failed {
        failed
            .entry(r.key.clone())
            .or_insert_with(|| entry(&r.key, &by_key[r.key.as_str()].data, Some(&r.reason), None));
    }

    let after: BTreeSet<String> = device.collect().await?.into_iter().map(|l| l.key).collect();
    let needs: Vec<SetupEntry> = plan
        .needs_user
        .iter()
        .map(|r| entry(&r.key, &by_key[r.key.as_str()].data, Some(&r.reason), None))
        .collect();
    let needs_keys: BTreeSet<&str> = needs.iter().map(|n| n.key.as_str()).collect();
    let mut ready: Vec<SetupEntry> = mirror
        .iter()
        .filter(|(k, c)| {
            !c.deleted
                && after.contains(*k)
                && !failed.contains_key(*k)
                && !needs_keys.contains(k.as_str())
                && !skipped_keys.contains(*k)
        })
        .map(|(k, c)| entry(k, &c.data, None, None))
        .collect();
    ready.sort_by(|a, b| a.key.cmp(&b.key));
    let mut unavailable: Vec<SetupEntry> = plan
        .unavailable
        .iter()
        .map(|r| entry(&r.key, &by_key[r.key.as_str()].data, Some(&r.reason), None))
        .collect();
    unavailable.extend(skipped.into_values());
    unavailable.sort_by(|a, b| a.key.cmp(&b.key));
    // Skipped rows the user named (not what waits on a skipped repository, which stays out of sight).
    let mut skipped_out: Vec<SetupEntry> = mirror
        .iter()
        .filter(|(k, c)| !c.deleted && skipped_keys.contains(*k))
        .map(|(k, c)| entry(k, &c.data, None, None))
        .collect();
    skipped_out.sort_by(|a, b| a.key.cmp(&b.key));
    let mut result = SetupResult {
        at: now as f64,
        skipped: skipped_out,
        ready,
        needs_you: needs,
        failed: failed.into_values().collect(),
        unavailable,
        changed,
    };
    if let Some(only) = only {
        // A partial run says nothing about the other rows: they keep their place in the last plan.
        let prev = with_db(db, |c| store::meta_get(c, META_RESULT)).await?;
        if let Some(prev) = prev.and_then(|j| serde_json::from_str::<SetupResult>(&j).ok()) {
            let mut taken: BTreeSet<String> = result.skipped.iter().map(|e| e.key.clone()).collect();
            for list in [&result.needs_you, &result.failed, &result.unavailable] {
                taken.extend(list.iter().map(|e| e.key.clone()));
            }
            for (group, old) in [
                ("needs_you", prev.needs_you),
                ("failed", prev.failed),
                ("unavailable", prev.unavailable),
            ] {
                for e in old {
                    let live = mirror.get(&e.key).is_some_and(|c| !c.deleted);
                    if live && !only.contains(&e.key) && !skipped_keys.contains(&e.key) && taken.insert(e.key.clone()) {
                        result.ready.retain(|r| r.key != e.key);
                        group_mut(&mut result, group).push(e);
                    }
                }
            }
            for g in GROUPS {
                group_mut(&mut result, g).sort_by(|a, b| a.key.cmp(&b.key));
            }
        }
    }
    let json = serde_json::to_string(&result).unwrap_or_default();
    with_db(db, move |c| store::meta_set(c, META_RESULT, &json)).await?;
    Ok(result)
}

fn entry(key: &str, data: &Value, reason: Option<&str>, message: Option<String>) -> SetupEntry {
    SetupEntry {
        key: key.to_string(),
        name: name_of(key, data),
        reason: reason.map(str::to_string),
        message,
        dependents: 0,
    }
}

/// The address a repository row (`repo:<format>:<url>`) stands for.
fn repo_address(key: &str) -> Option<String> {
    match setup::parse(key)? {
        setup::SetupItem::Repo { url, .. } => Some(url),
        _ => None,
    }
}

/// The address of the repository a row (`ext`, `media`, `plugin`, `nuvio`) comes from.
fn parent_address(row: &PlanRow) -> Option<&str> {
    matches!(row.kind.as_str(), "ext" | "media" | "plugin" | "nuvio")
        .then(|| row.data.get("repo_url").and_then(Value::as_str))
        .flatten()
        .filter(|u| !u.is_empty())
}

/// An empty `{}`-safe helper for devices building `data`.
pub fn object(pairs: Vec<(&str, Value)>) -> Value {
    let mut m = Map::new();
    for (k, v) in pairs {
        m.insert(k.to_string(), v);
    }
    json!(m)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn e(key: &str) -> SetupEntry {
        entry(key, &json!({ "name": key }), Some("error"), None)
    }

    fn result() -> SetupResult {
        SetupResult {
            needs_you: vec![e("server:jellyfin:https://m.example.org|ana")],
            failed: vec![e("addon:stremio:https://a.example.org")],
            unavailable: vec![e("ext:mihon-apk:x")],
            ..Default::default()
        }
    }

    #[test]
    fn skipping_leaves_the_groups_and_the_counts() {
        let mut r = result();
        assert!(skip_in_result(&mut r, "addon:stremio:https://a.example.org", true));
        assert!(skip_in_result(
            &mut r,
            "server:jellyfin:https://m.example.org|ana",
            true
        ));
        assert!(skip_in_result(&mut r, "ext:mihon-apk:x", true));
        assert!(r.failed.is_empty() && r.needs_you.is_empty() && r.unavailable.is_empty());
        assert_eq!(r.skipped.len(), 3);
        assert_eq!(r.total(), 0);
        // Unknown keys change nothing.
        assert!(!skip_in_result(&mut r, "repo:x:y", true));
    }

    #[test]
    fn setting_up_again_takes_it_out_of_skipped() {
        let mut r = result();
        skip_in_result(&mut r, "ext:mihon-apk:x", true);
        assert!(skip_in_result(&mut r, "ext:mihon-apk:x", false));
        assert!(r.skipped.is_empty());
        assert!(!skip_in_result(&mut r, "ext:mihon-apk:x", false));
    }

    #[test]
    fn setting_up_again_with_nothing_to_install_returns_the_row_to_its_group() {
        let mut r = result();
        skip_in_result(&mut r, "addon:stremio:https://a.example.org", true);
        let from = Some(("failed".to_string(), e("addon:stremio:https://a.example.org")));
        assert!(unskip_to_group(&mut r, "addon:stremio:https://a.example.org", from));
        assert!(r.skipped.is_empty());
        assert_eq!(r.failed.len(), 1);
        // Unknown origin: Needs you.
        skip_in_result(&mut r, "ext:mihon-apk:x", true);
        assert!(unskip_to_group(&mut r, "ext:mihon-apk:x", None));
        assert!(r.needs_you.iter().any(|x| x.key == "ext:mihon-apk:x"));
    }

    #[test]
    fn an_older_result_without_skipped_still_reads() {
        let j = r#"{"at":1.0,"ready":[],"needsYou":[],"failed":[],"unavailable":[],"changed":0}"#;
        let r: SetupResult = serde_json::from_str(j).unwrap();
        assert!(r.skipped.is_empty());
    }
}
