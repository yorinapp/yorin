//! One sync (contract § Push and pull): pull to the end, apply what is newer in the cloud and push what is newer
//! here (at most 2000 rows per call), then pull once more.

use std::sync::{Arc, Mutex};

use serde::Serialize;
use serde_json::{json, Value};
use yorin_db::rusqlite::Connection;

use crate::{
    merge::{Row, Table, WireRow},
    setup_sync::{self, SetupDevice},
    store::{self, Counts},
    time, AccountError, Client, Result,
};

/// Rows per `sync_push` call (the server refuses more).
pub const PUSH_BATCH: usize = 2000;
/// Rows per table per `sync_pull` page.
pub const PULL_LIMIT: i64 = 1000;
/// A runaway server can't keep a sync pulling forever.
const MAX_PAGES: usize = 10_000;

#[derive(Debug, Clone, PartialEq)]
pub struct Pulled {
    pub rows: Vec<Row>,
    pub cursor: i64,
    pub more: bool,
    /// Unix ms, the server's clock.
    pub server_time: Option<i64>,
    /// The reply carried a `setup` array: the server knows setup rows. A reply without it is "server not ready".
    pub setup_ready: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct SyncReport {
    pub pulled: u32,
    pub pushed: u32,
    pub applied: u32,
    pub manga_changed: bool,
    pub media_changed: bool,
    pub novel_changed: bool,
    /// Setup items installed, updated or removed here by this sync (the toast shows when above 0).
    pub setup_changed: u32,
    #[serde(skip)]
    pub counts: Counts,
}

/// The rows of one push call each.
pub fn batches(rows: &[Row]) -> std::slice::Chunks<'_, Row> {
    rows.chunks(PUSH_BATCH)
}

/// `{library: [...], progress: [...], categories: [...]}` for `p_changes`.
pub fn changes(rows: &[Row]) -> Value {
    let mut out = json!({ "library": [], "progress": [], "categories": [] });
    for row in rows {
        // `setup` only when there are setup rows: a push without them is the old shape.
        if row.table == Table::Setup && out.get("setup").is_none() {
            out["setup"] = json!([]);
        }
        if let Some(list) = out[row.table.name()].as_array_mut() {
            list.push(serde_json::to_value(row.to_wire()).unwrap_or(Value::Null));
        }
    }
    out
}

impl Client {
    /// One `sync_push` call (≤ [`PUSH_BATCH`] rows). Returns the rows the server changed.
    pub async fn sync_push(&self, token: &str, rows: &[Row]) -> Result<i64> {
        if rows.len() > PUSH_BATCH {
            return Err(AccountError::Invalid(format!("at most {PUSH_BATCH} rows per push")));
        }
        let req = self
            .request("POST", "/rest/v1/rpc/sync_push")
            .json(&json!({ "p_changes": changes(rows) }));
        Ok(self.send(req, Some(token)).await?.as_i64().unwrap_or(0))
    }

    /// One `sync_pull` page after `cursor`.
    pub async fn sync_pull(&self, token: &str, cursor: i64) -> Result<Pulled> {
        self.pull_rpc(
            "sync_pull",
            token,
            cursor,
            &Table::ALL.into_iter().chain([Table::Setup]).collect::<Vec<_>>(),
        )
        .await
    }

    /// One `setup_pull` page after `cursor`: only setup rows, for a device that starts syncing setup on an account
    /// it already syncs (its cursor is past the older setup rows).
    pub async fn setup_pull(&self, token: &str, cursor: i64) -> Result<Pulled> {
        self.pull_rpc("setup_pull", token, cursor, &[Table::Setup]).await
    }

    async fn pull_rpc(&self, rpc: &str, token: &str, cursor: i64, tables: &[Table]) -> Result<Pulled> {
        let req = self
            .request("POST", &format!("/rest/v1/rpc/{rpc}"))
            .json(&json!({ "p_cursor": cursor, "p_limit": PULL_LIMIT }));
        let v = self.send(req, Some(token)).await?;
        let mut rows = Vec::new();
        for &table in tables {
            for item in v.get(table.name()).and_then(Value::as_array).into_iter().flatten() {
                let wire: WireRow = serde_json::from_value(item.clone())?;
                // A setup row the contract can't read is skipped; it must never stop the library syncing.
                match Row::from_wire(table, &wire) {
                    Ok(row) => rows.push(row),
                    Err(_) if table == Table::Setup => {}
                    Err(e) => return Err(e),
                }
            }
        }
        let next = v
            .get("cursor")
            .and_then(|c| c.as_i64().or_else(|| c.as_str().and_then(|s| s.parse().ok())))
            .unwrap_or(cursor);
        Ok(Pulled {
            setup_ready: v.get("setup").is_some_and(Value::is_array),
            rows,
            cursor: next.max(cursor),
            more: v.get("more").and_then(Value::as_bool).unwrap_or(false),
            server_time: v.get("server_time").and_then(Value::as_str).and_then(time::parse_iso),
        })
    }
}

fn lock(db: &Mutex<Connection>) -> std::sync::MutexGuard<'_, Connection> {
    db.lock().unwrap_or_else(|e| e.into_inner())
}

/// Runs `f` on a blocking thread with the connection locked for exactly that closure. The database is one shared
/// connection behind a std mutex: locking it on a runtime worker would block that worker, and a guard must never
/// live across an `.await` (every worker would end up waiting on it).
pub(crate) async fn with_db<T, F>(db: &Arc<Mutex<Connection>>, f: F) -> Result<T>
where
    T: Send + 'static,
    F: FnOnce(&mut Connection) -> Result<T> + Send + 'static,
{
    let db = db.clone();
    tokio::task::spawn_blocking(move || f(&mut lock(&db)))
        .await
        .map_err(|e| AccountError::Invalid(format!("sync database task: {e}")))?
}

/// What a pull found.
#[derive(Debug, Default, Clone, Copy)]
pub struct PullStats {
    pub received: u32,
    pub changed: usize,
    /// The server answered with a `setup` array (the migration is live).
    pub setup_ready: bool,
}

/// Pulls every page after the stored cursor into the mirror. Setup rows are kept only when `keep_setup`.
pub async fn pull_all(
    client: &Client,
    token: &str,
    db: &Arc<Mutex<Connection>>,
    now: &(dyn Fn() -> i64 + Sync),
    keep_setup: bool,
) -> Result<PullStats> {
    let mut cursor = with_db(db, |c| store::meta_i64(c, store::META_CURSOR)).await?;
    let mut stats = PullStats::default();
    for _ in 0..MAX_PAGES {
        let page = client.sync_pull(token, cursor).await?;
        let arrived = now();
        stats.setup_ready |= page.setup_ready;
        let rows: Vec<Row> = page
            .rows
            .into_iter()
            .filter(|r| keep_setup || r.table != Table::Setup)
            .collect();
        let len = rows.len() as u32;
        let (next, more, at, server) = (page.cursor, page.more, page.cursor, page.server_time);
        stats.changed += with_db(db, move |conn| {
            let n = store::store_pulled(conn, &rows)?;
            store::meta_set(conn, store::META_CURSOR, &at.to_string())?;
            if let Some(server) = server {
                store::meta_set(conn, store::META_OFFSET, &(server - arrived).to_string())?;
            }
            Ok(n)
        })
        .await?;
        stats.received += len;
        let stuck = next == cursor && more;
        cursor = next;
        if !more || stuck {
            break;
        }
    }
    Ok(stats)
}

/// A device that starts syncing setup on an account it already syncs has a cursor past the older setup rows: walks
/// `setup_pull` once. A server without it isn't ready yet; the next sync tries again.
async fn catch_up_setup(client: &Client, token: &str, db: &Arc<Mutex<Connection>>) -> Result<()> {
    if with_db(db, |c| store::meta_get(c, setup_sync::META_CATCHUP))
        .await?
        .as_deref()
        == Some("1")
    {
        return Ok(());
    }
    let mut cursor = 0;
    for _ in 0..MAX_PAGES {
        let page = match client.setup_pull(token, cursor).await {
            Ok(p) if p.setup_ready => p,
            Ok(_) => return Ok(()),
            Err(e @ (AccountError::SignedOut | AccountError::Waitlist | AccountError::Blocked)) => return Err(e),
            Err(_) => return Ok(()),
        };
        let (next, more, rows) = (page.cursor, page.more, page.rows);
        with_db(db, move |conn| store::store_pulled(conn, &rows).map(|_| ())).await?;
        let stuck = next == cursor;
        cursor = next;
        if !more || stuck {
            with_db(db, |c| store::meta_set(c, setup_sync::META_CATCHUP, "1")).await?;
            return Ok(());
        }
    }
    Ok(())
}

/// Pushes rows in batches; each accepted batch goes into the mirror.
pub async fn push_all(client: &Client, token: &str, db: &Arc<Mutex<Connection>>, rows: &[Row]) -> Result<u32> {
    let mut pushed = 0;
    for batch in batches(rows) {
        client.sync_push(token, batch).await?;
        let sent = batch.to_vec();
        with_db(db, move |conn| store::record_pushed(conn, &sent)).await?;
        pushed += batch.len() as u32;
    }
    Ok(pushed)
}

/// Takes what is newer in the cloud mirror, and returns what this device still has newer.
async fn reconcile(db: &Arc<Mutex<Connection>>, now: i64, report: &mut SyncReport) -> Result<Vec<Row>> {
    let r = with_db(db, move |conn| {
        let offset = store::meta_i64(conn, store::META_OFFSET)?;
        store::reconcile(conn, offset, now)
    })
    .await?;
    report.applied += r.applied;
    report.manga_changed |= r.manga_changed;
    report.media_changed |= r.media_changed;
    report.novel_changed |= r.novel_changed;
    Ok(r.push)
}

/// A whole sync without setup rows. `now` is the device clock (ms).
pub async fn run(
    client: &Client,
    token: &str,
    user_id: &str,
    db: &Arc<Mutex<Connection>>,
    now: &(dyn Fn() -> i64 + Sync),
) -> Result<SyncReport> {
    run_with(client, token, user_id, db, now, None).await
}

/// Setup rows go in their own call, so a refusal (quota, a server without setup) never stops the library.
async fn push_setup(
    client: &Client,
    token: &str,
    db: &Arc<Mutex<Connection>>,
    device: &dyn SetupDevice,
    now: &(dyn Fn() -> i64 + Sync),
    first: bool,
) -> u32 {
    let attempt = async {
        let first = first || setup_sync::first_merge(db).await?;
        let offset = with_db(db, |c| store::meta_i64(c, store::META_OFFSET)).await?;
        let rows = setup_sync::reconcile(device, db, first, offset, now()).await?;
        push_all(client, token, db, &rows).await
    };
    let pushed: Result<u32> = attempt.await;
    pushed.unwrap_or_default()
}

/// A whole sync. `now` is the device clock (ms). With a `setup` device (Settings › Account › Sync sources and
/// extensions is on) the setup rows are pushed and applied too.
pub async fn run_with(
    client: &Client,
    token: &str,
    user_id: &str,
    db: &Arc<Mutex<Connection>>,
    now: &(dyn Fn() -> i64 + Sync),
    setup: Option<&dyn SetupDevice>,
) -> Result<SyncReport> {
    let user = user_id.to_string();
    with_db(db, move |conn| store::bind_user(conn, &user)).await?;
    let first_sync = with_db(db, |c| Ok(store::meta_get(c, store::META_LAST_SYNC)?.is_none())).await?;
    let mut report = SyncReport::default();
    let keep = setup.is_some();
    if !keep {
        with_db(db, |c| store::meta_set(c, setup_sync::META_CATCHUP, "")).await?;
    }
    let pulled = pull_all(client, token, db, now, keep).await?;
    report.pulled += pulled.received;
    let mut ready = pulled.setup_ready;
    if keep && ready {
        catch_up_setup(client, token, db).await?;
    }

    let push = reconcile(db, now(), &mut report).await?;
    report.pushed += push_all(client, token, db, &push).await?;
    // The first merge of setup on this account (or since the setting came back on) removes nothing.
    let merging = keep && (first_sync || setup_sync::first_merge(db).await.unwrap_or(false));
    if let Some(device) = setup.filter(|_| ready) {
        report.pushed += push_setup(client, token, db, device, now, first_sync).await;
    }

    let pulled = pull_all(client, token, db, now, keep).await?;
    report.pulled += pulled.received;
    ready |= pulled.setup_ready;
    if pulled.changed > 0 {
        // Someone else synced meanwhile: take it now, and send what this device still has newer.
        let push = reconcile(db, now(), &mut report).await?;
        report.pushed += push_all(client, token, db, &push).await?;
        if let Some(device) = setup.filter(|_| ready) {
            report.pushed += push_setup(client, token, db, device, now, false).await;
        }
    }
    if let Some(device) = setup.filter(|_| ready) {
        // A failure here never fails the sync; the last result stays.
        if let Ok(r) = setup_sync::apply(device, db, None, !merging, now()).await {
            report.setup_changed = r.changed;
        }
    }
    let at = now();
    let counts = with_db(db, move |conn| {
        store::meta_set(conn, store::META_LAST_SYNC, &at.to_string())?;
        store::counts(conn)
    })
    .await?;
    report.counts = counts;
    Ok(report)
}
