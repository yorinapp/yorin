//! The server as a child process: started with the chosen port, host, engines and data folder; ready when
//! `GET /yorin.json` answers (its stdout "listening" line is only logged); restarted with a growing delay when it
//! dies; stopped with SIGTERM (so it can stop Suwayomi too) or `taskkill /T` on Windows.

use std::{
    collections::VecDeque,
    path::PathBuf,
    process::Stdio,
    sync::{
        atomic::{AtomicBool, AtomicU32, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

use crate::lifetime::{self, PidRecord};
use serde::Serialize;
use serde_json::Value;
use tokio::{
    io::{AsyncBufReadExt, AsyncRead, BufReader},
    process::{Child, Command},
    sync::watch,
};

/// How a launch is made.
#[derive(Debug, Clone)]
pub struct LaunchConfig {
    pub exe: PathBuf,
    pub data_dir: PathBuf,
    /// `127.0.0.1` (this computer only) or `0.0.0.0` (the network).
    pub host: String,
    pub port: u16,
    /// Engine ids as the server names them: `cloudstream`, `mihon`, `suwayomi`.
    pub engines: Vec<String>,
    pub reset_token: bool,
}

/// Timing, so tests don't wait.
#[derive(Debug, Clone, Copy)]
pub struct Tuning {
    pub ready_timeout: Duration,
    pub poll_starting: Duration,
    pub poll_running: Duration,
    /// Restarts in a row before giving up.
    pub max_restarts: u32,
    pub backoff_base: Duration,
    pub backoff_max: Duration,
    /// A run this long resets the restart count.
    pub stable_after: Duration,
    /// How long a stopping server gets before it is killed.
    pub stop_grace: Duration,
}

impl Default for Tuning {
    fn default() -> Self {
        Self {
            ready_timeout: Duration::from_secs(90),
            poll_starting: Duration::from_millis(250),
            poll_running: Duration::from_secs(2),
            max_restarts: 5,
            backoff_base: Duration::from_secs(1),
            backoff_max: Duration::from_secs(30),
            stable_after: Duration::from_secs(60),
            stop_grace: Duration::from_secs(8),
        }
    }
}

impl Tuning {
    fn backoff(&self, attempt: u32) -> Duration {
        let factor = 1u32 << attempt.saturating_sub(1).min(10);
        (self.backoff_base * factor).min(self.backoff_max)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum FailKind {
    PortInUse,
    Download,
    Spawn,
    Crashed,
    Timeout,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Phase {
    Off,
    /// Downloading the server (first switch-on or an update).
    Downloading {
        done: u64,
        total: Option<u64>,
    },
    Starting,
    Running,
    Failed {
        fail: FailKind,
        reason: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EngineInfo {
    pub id: String,
    /// The server's word: `running`, `failed`, and for Suwayomi `off`, `downloading`, `starting`.
    pub status: String,
    pub error: Option<String>,
    pub extensions: Option<u64>,
    pub version: Option<String>,
    pub download_bytes: Option<u64>,
    /// How much of Suwayomi's download is done (while it downloads).
    pub downloaded_bytes: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerInfo {
    pub server_id: String,
    pub name: String,
    pub version: String,
    pub api_version: u64,
    pub engines: Vec<EngineInfo>,
}

impl ServerInfo {
    /// `GET /yorin.json`.
    pub fn parse(json: &str) -> Option<Self> {
        let v: Value = serde_json::from_str(json).ok()?;
        let text = |v: &Value, k: &str| v.get(k).and_then(Value::as_str).map(str::to_string);
        Some(Self {
            server_id: text(&v, "serverId")?,
            name: text(&v, "name").unwrap_or_default(),
            version: text(&v, "version").unwrap_or_default(),
            api_version: v.get("apiVersion").and_then(Value::as_u64).unwrap_or(0),
            engines: v
                .get("engines")
                .and_then(Value::as_array)
                .map(|list| {
                    list.iter()
                        .filter_map(|e| {
                            Some(EngineInfo {
                                id: text(e, "id")?,
                                status: text(e, "status").unwrap_or_default(),
                                error: text(e, "error"),
                                extensions: e.get("extensions").and_then(Value::as_u64),
                                version: text(e, "version"),
                                download_bytes: e.get("downloadBytes").and_then(Value::as_u64),
                                downloaded_bytes: e.get("downloadedBytes").and_then(Value::as_u64),
                            })
                        })
                        .collect()
                })
                .unwrap_or_default(),
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub phase: Phase,
    /// Restarts since the last stable run.
    pub restarts: u32,
    pub info: Option<ServerInfo>,
}

impl Status {
    fn new(phase: Phase) -> Self {
        Self {
            phase,
            restarts: 0,
            info: None,
        }
    }
}

const LOG_LINES: usize = 400;

struct Shared {
    /// The running child's pid (0 when none), so the quit paths can stop it without the async runtime.
    pid: AtomicU32,
    /// Set by [`ServerHost::stop_blocking`]: a child that exits now is not restarted.
    quitting: AtomicBool,
    tx: watch::Sender<Status>,
    log: Mutex<VecDeque<String>>,
}

impl Shared {
    fn set(&self, phase: Phase, restarts: u32, info: Option<ServerInfo>) {
        let new = Status { phase, restarts, info };
        // Only a real change wakes the screen: the 2 s poll mostly finds the same answer.
        self.tx.send_if_modified(|cur| {
            if *cur == new {
                false
            } else {
                *cur = new;
                true
            }
        });
    }

    fn push(&self, line: &str) {
        let line = redact(line);
        let mut log = self.log.lock().unwrap_or_else(|e| e.into_inner());
        if log.len() >= LOG_LINES {
            log.pop_front();
        }
        log.push_back(line.to_string());
    }
}

/// The server prints its pairing link at start-up; the log is shown in the app, so the access key never goes in it.
pub fn redact(line: &str) -> String {
    let Some(i) = line.find("token=") else {
        return line.to_string();
    };
    let start = i + "token=".len();
    let end = line[start..]
        .find(|c: char| c == '&' || c.is_whitespace())
        .map(|n| start + n)
        .unwrap_or(line.len());
    format!("{}…{}", &line[..start], &line[end..])
}

struct Run {
    stop: watch::Sender<bool>,
    handle: tokio::task::JoinHandle<()>,
}

/// Owns the child process and publishes its [`Status`].
pub struct ServerHost {
    shared: Arc<Shared>,
    run: tokio::sync::Mutex<Option<Run>>,
    tuning: Tuning,
}

impl ServerHost {
    pub fn new() -> Arc<Self> {
        Self::with_tuning(Tuning::default())
    }

    pub fn with_tuning(tuning: Tuning) -> Arc<Self> {
        let (tx, _) = watch::channel(Status::new(Phase::Off));
        Arc::new(Self {
            shared: Arc::new(Shared {
                pid: AtomicU32::new(0),
                quitting: AtomicBool::new(false),
                tx,
                log: Mutex::new(VecDeque::new()),
            }),
            run: tokio::sync::Mutex::new(None),
            tuning,
        })
    }

    pub fn subscribe(&self) -> watch::Receiver<Status> {
        self.shared.tx.subscribe()
    }

    pub fn status(&self) -> Status {
        self.shared.tx.borrow().clone()
    }

    /// The last `n` lines of the server's output and the host's own notes.
    pub fn log_lines(&self, n: usize) -> Vec<String> {
        let log = self.shared.log.lock().unwrap_or_else(|e| e.into_inner());
        log.iter().skip(log.len().saturating_sub(n)).cloned().collect()
    }

    /// A line in the log the host writes itself (what it is doing, with the time).
    pub fn note(&self, line: &str) {
        self.shared.push(line);
    }

    pub fn set_downloading(&self, done: u64, total: Option<u64>) {
        self.shared.set(Phase::Downloading { done, total }, 0, None);
    }

    pub fn set_failed(&self, fail: FailKind, reason: &str) {
        self.shared.push(&format!("Error: {reason}"));
        self.shared.set(
            Phase::Failed {
                fail,
                reason: reason.into(),
            },
            0,
            None,
        );
    }

    /// Starts (or restarts) the server. Returns at once; follow [`ServerHost::subscribe`].
    pub async fn start(self: &Arc<Self>, cfg: LaunchConfig) {
        self.stop().await;
        self.shared.quitting.store(false, Ordering::SeqCst);
        let (stop_tx, stop_rx) = watch::channel(false);
        let shared = self.shared.clone();
        let tuning = self.tuning;
        shared.set(Phase::Starting, 0, None);
        let handle = tokio::spawn(run(cfg, shared, stop_rx, tuning));
        *self.run.lock().await = Some(Run { stop: stop_tx, handle });
    }

    /// Stops the server and waits until it is gone. Status becomes `Off`.
    pub async fn stop(&self) {
        let run = self.run.lock().await.take();
        if let Some(run) = run {
            let _ = run.stop.send(true);
            let _ = run.handle.await;
        }
        let keep_failure = matches!(self.status().phase, Phase::Failed { .. } | Phase::Downloading { .. });
        if !keep_failure {
            self.shared.set(Phase::Off, 0, None);
        }
    }

    /// Stops the server from any thread, without the async runtime, and returns once the process is gone (SIGTERM,
    /// then a kill after the grace). For the quit paths: `RunEvent::ExitRequested`/`Exit`, and a SIGTERM or SIGINT to
    /// the app. Safe to call again and from several places. The host stays stopped until the next [`ServerHost::start`].
    pub fn stop_blocking(&self) {
        self.shared.quitting.store(true, Ordering::SeqCst);
        let pid = self.shared.pid.load(Ordering::SeqCst);
        if pid != 0 {
            lifetime::stop_blocking(pid, self.tuning.stop_grace);
        }
    }

    /// Back to `Off` whatever the state (clears a failure).
    pub async fn reset(&self) {
        self.stop().await;
        self.shared.set(Phase::Off, 0, None);
    }
}

fn poll_host(host: &str) -> &str {
    if host == "0.0.0.0" || host.is_empty() {
        "127.0.0.1"
    } else {
        host
    }
}

async fn fetch_info(http: &reqwest::Client, cfg: &LaunchConfig) -> Option<ServerInfo> {
    let url = format!("http://{}:{}/yorin.json", poll_host(&cfg.host), cfg.port);
    let resp = http.get(url).send().await.ok()?;
    if !resp.status().is_success() {
        return None;
    }
    ServerInfo::parse(&resp.text().await.ok()?)
}

fn port_in_use(cfg: &LaunchConfig) -> bool {
    std::net::TcpListener::bind((cfg.host.as_str(), cfg.port)).is_err()
}

pub fn port_in_use_message(port: u16) -> String {
    format!("Port {port} is used by another app. Pick another port or close that app.")
}

/// The environment variable the server reads for `--parent-pid`.
pub const PARENT_PID_ENV: &str = "YORIN_SERVER_PARENT_PID";

fn spawn_child(cfg: &LaunchConfig) -> std::io::Result<Child> {
    let mut cmd = Command::new(&cfg.exe);
    cmd.arg("--port")
        .arg(cfg.port.to_string())
        .arg("--host")
        .arg(&cfg.host)
        .arg("--data")
        .arg(&cfg.data_dir)
        .arg("--engines")
        .arg(cfg.engines.join(","));
    if cfg.reset_token {
        cmd.arg("--reset-token");
    }
    // The server exits when this app is gone, even when the app is killed and can't stop it.
    cmd.arg("--parent-pid").arg(std::process::id().to_string());
    cmd.env(PARENT_PID_ENV, std::process::id().to_string());
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    #[cfg(windows)]
    cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    let child = cmd.spawn()?;
    #[cfg(windows)]
    if let Some(h) = child.raw_handle() {
        // The app's Job Object (KILL_ON_JOB_CLOSE) takes the server down with it.
        let _ = lifetime::job::assign(h as _);
    }
    Ok(child)
}

fn pipe<R: AsyncRead + Unpin + Send + 'static>(reader: Option<R>, shared: Arc<Shared>, in_use: Arc<AtomicBool>) {
    let Some(reader) = reader else { return };
    tokio::spawn(async move {
        let mut lines = BufReader::new(reader).lines();
        while let Ok(Some(line)) = lines.next_line().await {
            if line.to_ascii_lowercase().contains("address already in use") {
                in_use.store(true, Ordering::Relaxed);
            }
            shared.push(&line);
        }
    });
}

/// Asks the child to stop, waits `grace`, then kills it (and, on Windows, its children).
async fn terminate(child: &mut Child, grace: Duration) {
    let Some(pid) = child.id() else {
        let _ = child.wait().await;
        return;
    };
    #[cfg(unix)]
    // SAFETY: `kill` with a pid we spawned and SIGTERM has no memory-safety requirements.
    unsafe {
        libc::kill(pid as libc::pid_t, libc::SIGTERM);
    }
    #[cfg(windows)]
    {
        let _ = Command::new("taskkill")
            .args(["/PID", &pid.to_string(), "/T", "/F"])
            .creation_flags(0x0800_0000)
            .status()
            .await;
    }
    if tokio::time::timeout(grace, child.wait()).await.is_err() {
        let _ = child.kill().await;
    }
}

/// The child is gone: forget its pid and its pid file.
fn released(shared: &Shared, cfg: &LaunchConfig, pid: u32) {
    let _ = shared.pid.compare_exchange(pid, 0, Ordering::SeqCst, Ordering::SeqCst);
    lifetime::remove_pid_file(&cfg.data_dir, pid);
}

fn exit_reason(code: Option<i32>, last: Option<String>) -> String {
    let how = match code {
        Some(c) => format!("The Yorin server stopped (exit code {c})."),
        None => "The Yorin server stopped.".to_string(),
    };
    match last.filter(|l| !l.trim().is_empty()) {
        Some(l) => format!("{how} {}", l.trim()),
        None => how,
    }
}

async fn run(cfg: LaunchConfig, shared: Arc<Shared>, mut stop: watch::Receiver<bool>, tuning: Tuning) {
    // reqwest is built without a TLS provider; the builder panics until one is installed.
    yorin_net::install_crypto_provider();
    let http = match reqwest::Client::builder()
        .no_proxy()
        .timeout(Duration::from_secs(3))
        .build()
    {
        Ok(h) => h,
        Err(e) => {
            fail(&shared, FailKind::Spawn, &e.to_string());
            return;
        }
    };
    let mut attempt = 0u32;
    let mut cfg = cfg;
    loop {
        if shared.quitting.load(Ordering::SeqCst) {
            shared.set(Phase::Off, 0, None);
            return;
        }
        shared.set(Phase::Starting, attempt, None);
        match lifetime::reap_stale(&cfg.data_dir, tuning.stop_grace).await {
            lifetime::Reaped::Stopped(pid) => shared.push(&format!("Stopped a Yorin server left running (pid {pid}).")),
            lifetime::Reaped::Stuck(pid) => {
                shared.push(&format!("A Yorin server left running (pid {pid}) wouldn't stop."))
            }
            lifetime::Reaped::NotOurs(_) | lifetime::Reaped::Nothing => {}
        }
        if port_in_use(&cfg) {
            fail(&shared, FailKind::PortInUse, &port_in_use_message(cfg.port));
            return;
        }
        shared.push(&format!("Starting {}", cfg.exe.display()));
        let mut child = match spawn_child(&cfg) {
            Ok(c) => c,
            Err(e) => {
                fail(
                    &shared,
                    FailKind::Spawn,
                    &format!("The Yorin server couldn't be started: {e}"),
                );
                return;
            }
        };
        let pid = child.id().unwrap_or(0);
        if pid != 0 {
            shared.pid.store(pid, Ordering::SeqCst);
            let rec = PidRecord {
                pid,
                root: lifetime::root_of(&cfg.exe),
            };
            if let Err(e) = lifetime::write_pid_file(&cfg.data_dir, &rec) {
                shared.push(&format!("The server's pid file couldn't be written: {e}"));
            }
        }
        if shared.quitting.load(Ordering::SeqCst) {
            // The app began quitting between the check above and the spawn.
            terminate(&mut child, tuning.stop_grace).await;
            released(&shared, &cfg, pid);
            shared.set(Phase::Off, 0, None);
            return;
        }
        // A token reset applies to one launch only.
        cfg.reset_token = false;
        let in_use = Arc::new(AtomicBool::new(false));
        pipe(child.stdout.take(), shared.clone(), in_use.clone());
        pipe(child.stderr.take(), shared.clone(), in_use.clone());

        let started = Instant::now();
        let mut ready = false;
        let exit = loop {
            let wait = if ready {
                tuning.poll_running
            } else {
                tuning.poll_starting
            };
            tokio::select! {
                _ = stop.changed() => {
                    terminate(&mut child, tuning.stop_grace).await;
                    released(&shared, &cfg, pid);
                    shared.set(Phase::Off, 0, None);
                    return;
                }
                status = child.wait() => break status.ok().and_then(|s| s.code()),
                _ = tokio::time::sleep(wait) => {
                    if let Some(info) = fetch_info(&http, &cfg).await {
                        shared.set(Phase::Running, attempt, Some(info));
                        ready = true;
                    } else if !ready && started.elapsed() > tuning.ready_timeout {
                        terminate(&mut child, tuning.stop_grace).await;
                        released(&shared, &cfg, pid);
                        fail(&shared, FailKind::Timeout, "The Yorin server didn't answer in time.");
                        return;
                    }
                }
            }
        };

        // It exited on its own (or the app is quitting and stopped it from outside the runtime).
        released(&shared, &cfg, pid);
        if shared.quitting.load(Ordering::SeqCst) {
            shared.set(Phase::Off, 0, None);
            return;
        }
        tokio::time::sleep(Duration::from_millis(100)).await; // let the pipes drain
        if in_use.load(Ordering::Relaxed) {
            fail(&shared, FailKind::PortInUse, &port_in_use_message(cfg.port));
            return;
        }
        let last = shared
            .log
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .iter()
            .rev()
            .find(|l| !l.trim().is_empty())
            .cloned();
        let reason = exit_reason(exit, last);
        if exit == Some(2) {
            // The command line was refused: running it again won't help.
            fail(&shared, FailKind::Crashed, &reason);
            return;
        }
        if started.elapsed() >= tuning.stable_after {
            attempt = 0;
        }
        attempt += 1;
        if attempt > tuning.max_restarts {
            fail(&shared, FailKind::Crashed, &reason);
            return;
        }
        let delay = tuning.backoff(attempt);
        shared.push(&format!("{reason} Restarting in {} s.", delay.as_secs().max(1)));
        shared.set(Phase::Starting, attempt, None);
        tokio::select! {
            _ = stop.changed() => { shared.set(Phase::Off, 0, None); return; }
            _ = tokio::time::sleep(delay) => {}
        }
    }
}

fn fail(shared: &Shared, kind: FailKind, reason: &str) {
    shared.push(&format!("Error: {reason}"));
    shared.set(
        Phase::Failed {
            fail: kind,
            reason: reason.into(),
        },
        0,
        None,
    );
}

#[cfg(all(test, unix))]
mod tests {
    use std::{os::unix::fs::PermissionsExt, path::Path};

    use tokio::{
        io::{AsyncReadExt, AsyncWriteExt},
        net::TcpListener,
    };

    use super::*;

    const INFO: &str = r#"{"serverId":"s-1","name":"Yorin Server","version":"0.1.0","apiVersion":1,
        "engines":[{"id":"cloudstream","status":"running","extensions":6},
                   {"id":"suwayomi","status":"downloading","version":"2.4","downloadBytes":191889408}]}"#;

    fn tuning() -> Tuning {
        Tuning {
            ready_timeout: Duration::from_secs(5),
            poll_starting: Duration::from_millis(20),
            poll_running: Duration::from_millis(50),
            max_restarts: 3,
            backoff_base: Duration::from_millis(10),
            backoff_max: Duration::from_millis(40),
            stable_after: Duration::from_secs(60),
            stop_grace: Duration::from_secs(2),
        }
    }

    /// A shell script standing in for `bin/yorin-server`: records its arguments and pid, prints the ready line.
    fn script(dir: &Path, body: &str) -> PathBuf {
        let path = dir.join("fake-server");
        std::fs::write(&path, format!("#!/bin/sh\n{body}\n")).unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        path
    }

    fn config(exe: PathBuf, dir: &Path, port: u16) -> LaunchConfig {
        LaunchConfig {
            exe,
            data_dir: dir.join("data"),
            host: "127.0.0.1".into(),
            port,
            engines: vec!["cloudstream".into(), "suwayomi".into()],
            reset_token: false,
        }
    }

    async fn wait_for(host: &Arc<ServerHost>, what: &str, f: impl Fn(&Status) -> bool) -> Status {
        let mut rx = host.subscribe();
        tokio::time::timeout(Duration::from_secs(10), async {
            loop {
                {
                    let s = rx.borrow_and_update().clone();
                    if f(&s) {
                        return s;
                    }
                }
                rx.changed().await.unwrap();
            }
        })
        .await
        .unwrap_or_else(|_| panic!("timed out waiting for {what}; now {:?}", host.status()))
    }

    fn alive(pid: i32) -> bool {
        // SAFETY: signal 0 only checks that the process exists.
        unsafe { libc::kill(pid, 0) == 0 }
    }

    #[test]
    fn parses_the_servers_answer() {
        let info = ServerInfo::parse(INFO).unwrap();
        assert_eq!(info.server_id, "s-1");
        assert_eq!(info.engines[0].extensions, Some(6));
        assert_eq!(info.engines[1].status, "downloading");
        assert_eq!(info.engines[1].download_bytes, Some(191_889_408));
        assert!(ServerInfo::parse("nope").is_none());
    }

    #[test]
    fn the_pairing_link_never_reaches_the_log() {
        let line =
            "Pair a Yorin app with: yorin://server?url=http%3A%2F%2F127.0.0.1%3A4610&token=zBK3bN-Qr_sOTduq&id=af16";
        assert_eq!(
            redact(line),
            "Pair a Yorin app with: yorin://server?url=http%3A%2F%2F127.0.0.1%3A4610&token=…&id=af16"
        );
        assert_eq!(redact("no secrets here"), "no secrets here");
        assert_eq!(redact("token=abc"), "token=…");
    }

    #[test]
    fn backoff_doubles_up_to_the_cap() {
        let t = Tuning::default();
        let secs: Vec<u64> = (1..=7).map(|a| t.backoff(a).as_secs()).collect();
        assert_eq!(secs, [1, 2, 4, 8, 16, 30, 30]);
    }

    /// The server on a port the test picks, with the answer served by a listener that starts after the script does.
    async fn running_host(body: &str) -> (tempfile::TempDir, Arc<ServerHost>, tokio::task::JoinHandle<()>, u16) {
        let dir = tempfile::tempdir().unwrap();
        // Pick a free port, release it, let the "server" (the test's listener) take it once the script is up.
        let port = {
            let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
            l.local_addr().unwrap().port()
        };
        let exe = script(dir.path(), body);
        let host = ServerHost::with_tuning(tuning());
        host.start(config(exe, dir.path(), port)).await;
        // Take the port only after the host's own free-port check passed (it checks before spawning).
        tokio::time::sleep(Duration::from_millis(150)).await;
        let listener = TcpListener::bind(("127.0.0.1", port)).await.unwrap();
        let handle = tokio::spawn(async move {
            loop {
                let Ok((mut s, _)) = listener.accept().await else {
                    return;
                };
                tokio::spawn(async move {
                    let mut buf = [0u8; 1024];
                    let _ = s.read(&mut buf).await;
                    let _ = s
                        .write_all(
                            format!(
                                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{INFO}",
                                INFO.len()
                            )
                            .as_bytes(),
                        )
                        .await;
                });
            }
        });
        (dir, host, handle, port)
    }

    #[tokio::test]
    async fn runs_with_the_flags_and_stop_kills_the_process() {
        let d = tempfile::tempdir().unwrap();
        let dpath = d.path().display().to_string();
        let body = format!(
            "echo \"$@\" > '{dpath}/args'\necho $$ > '{dpath}/pid'\necho 'Yorin Server listening on http://127.0.0.1/ (ready in 5 ms)'\nexec sleep 60"
        );
        let (dir, host, http, port) = running_host(&body).await;
        let s = wait_for(&host, "running", |s| s.phase == Phase::Running).await;
        assert_eq!(s.info.as_ref().unwrap().engines.len(), 2);
        // The poll can answer before the shell has run the script's first lines: wait for its ready line.
        for _ in 0..100 {
            if host.log_lines(50).iter().any(|l| l.contains("listening on")) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
        let args = std::fs::read_to_string(Path::new(&dpath).join("args"))
            .unwrap_or_else(|e| panic!("{e}; log: {:?}; status {:?}", host.log_lines(20), host.status()));
        let data = dir.path().join("data");
        assert_eq!(
            args.trim(),
            format!(
                "--port {port} --host 127.0.0.1 --data {} --engines cloudstream,suwayomi --parent-pid {}",
                data.display(),
                std::process::id()
            )
        );
        assert!(
            host.log_lines(10).iter().any(|l| l.contains("listening on")),
            "{:?}",
            host.log_lines(10)
        );
        let pid: i32 = std::fs::read_to_string(Path::new(&dpath).join("pid"))
            .unwrap()
            .trim()
            .parse()
            .unwrap();
        assert!(alive(pid));
        host.stop().await;
        assert_eq!(host.status().phase, Phase::Off);
        tokio::time::sleep(Duration::from_millis(100)).await;
        assert!(!alive(pid), "the child is gone after stop");
        http.abort();
        drop(d);
    }

    #[tokio::test]
    async fn a_crashing_server_restarts_with_backoff_then_fails_with_its_last_line() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path().display();
        let exe = script(
            dir.path(),
            &format!("echo x >> '{d}/runs'\necho 'Exception: engine exploded' >&2\nexit 1"),
        );
        let host = ServerHost::with_tuning(tuning());
        // A free port nobody listens on: the child never answers.
        let port = std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        host.start(config(exe, dir.path(), port)).await;
        let s = wait_for(&host, "failure", |s| matches!(s.phase, Phase::Failed { .. })).await;
        let Phase::Failed { fail, reason } = s.phase else {
            unreachable!()
        };
        assert_eq!(fail, FailKind::Crashed);
        assert!(
            reason.contains("exit code 1") && reason.contains("engine exploded"),
            "{reason}"
        );
        let runs = std::fs::read_to_string(dir.path().join("runs"))
            .unwrap()
            .lines()
            .count();
        assert_eq!(runs, 4, "the first run and max_restarts restarts, then it gives up");
        assert!(host.log_lines(50).iter().any(|l| l.contains("Restarting in")));
    }

    #[tokio::test]
    async fn exit_code_2_is_not_restarted() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path().display();
        let exe = script(
            dir.path(),
            &format!("echo x >> '{d}/runs'\necho 'unknown argument --nope' >&2\nexit 2"),
        );
        let host = ServerHost::with_tuning(tuning());
        let port = std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        host.start(config(exe, dir.path(), port)).await;
        let s = wait_for(&host, "failure", |s| matches!(s.phase, Phase::Failed { .. })).await;
        assert!(matches!(
            s.phase,
            Phase::Failed {
                fail: FailKind::Crashed,
                ..
            }
        ));
        assert_eq!(
            std::fs::read_to_string(dir.path().join("runs"))
                .unwrap()
                .lines()
                .count(),
            1
        );
    }

    #[tokio::test]
    async fn a_busy_port_fails_before_anything_is_started() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path().display();
        let exe = script(dir.path(), &format!("echo x >> '{d}/runs'\nexec sleep 5"));
        let blocker = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = blocker.local_addr().unwrap().port();
        let host = ServerHost::with_tuning(tuning());
        host.start(config(exe, dir.path(), port)).await;
        let s = wait_for(&host, "failure", |s| matches!(s.phase, Phase::Failed { .. })).await;
        let Phase::Failed { fail, reason } = s.phase else {
            unreachable!()
        };
        assert_eq!(fail, FailKind::PortInUse);
        assert_eq!(reason, port_in_use_message(port));
        assert!(!dir.path().join("runs").exists(), "no child was started");
        host.reset().await;
        assert_eq!(host.status().phase, Phase::Off);
    }

    #[tokio::test]
    async fn a_server_that_reports_the_port_taken_fails_as_port_in_use() {
        let dir = tempfile::tempdir().unwrap();
        let exe = script(
            dir.path(),
            "echo 'Error: address already in use (port 4610)' >&2\nexit 1",
        );
        let host = ServerHost::with_tuning(tuning());
        let port = std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        host.start(config(exe, dir.path(), port)).await;
        let s = wait_for(&host, "failure", |s| matches!(s.phase, Phase::Failed { .. })).await;
        assert!(
            matches!(
                s.phase,
                Phase::Failed {
                    fail: FailKind::PortInUse,
                    ..
                }
            ),
            "{s:?}"
        );
    }

    /// A host whose script answers nothing: only the process matters.
    async fn silent_host(body: &str) -> (tempfile::TempDir, Arc<ServerHost>, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let exe = script(dir.path(), body);
        let port = std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        let host = ServerHost::with_tuning(tuning());
        let cfg = config(exe, dir.path(), port);
        let data = cfg.data_dir.clone();
        host.start(cfg).await;
        (dir, host, data)
    }

    async fn pid_from(dir: &Path) -> i32 {
        for _ in 0..200 {
            if let Ok(t) = std::fs::read_to_string(dir.join("pid")) {
                if let Ok(p) = t.trim().parse() {
                    return p;
                }
            }
            tokio::time::sleep(Duration::from_millis(25)).await;
        }
        panic!("no pid written");
    }

    #[tokio::test]
    async fn quit_stops_the_child_synchronously_without_a_restart() {
        let dir0 = tempfile::tempdir().unwrap();
        let d = dir0.path().display().to_string();
        let (_dir, host, data) = silent_host(&format!("echo $$ > '{d}/pid'\nexec sleep 60")).await;
        let pid = pid_from(dir0.path()).await;
        assert!(alive(pid));
        for _ in 0..100 {
            if lifetime::read_pid_file(&data).is_some() {
                break;
            }
            tokio::time::sleep(Duration::from_millis(25)).await;
        }
        assert_eq!(lifetime::read_pid_file(&data).unwrap().pid, pid as u32);
        // On a plain thread, as the quit paths are.
        let h = host.clone();
        tokio::task::spawn_blocking(move || h.stop_blocking()).await.unwrap();
        assert!(!alive(pid), "gone as soon as stop_blocking returns");
        wait_for(&host, "off", |s| s.phase == Phase::Off).await;
        assert!(
            lifetime::read_pid_file(&data).is_none(),
            "the pid file goes with the child"
        );
        tokio::time::sleep(Duration::from_millis(200)).await;
        assert_eq!(host.status().phase, Phase::Off, "not restarted");
    }

    #[tokio::test]
    async fn quit_kills_a_child_that_ignores_sigterm() {
        let dir0 = tempfile::tempdir().unwrap();
        let d = dir0.path().display().to_string();
        let (_dir, host, _data) = silent_host(&format!(
            "trap '' TERM\necho $$ > '{d}/pid'\nwhile true; do sleep 0.1; done"
        ))
        .await;
        let pid = pid_from(dir0.path()).await;
        tokio::time::sleep(Duration::from_millis(100)).await;
        let h = host.clone();
        tokio::task::spawn_blocking(move || h.stop_blocking()).await.unwrap();
        assert!(!alive(pid));
    }

    /// Starts a stand-in "stale server": `sleep` in the background, so its path is /bin/sleep or /usr/bin/sleep.
    fn stale_sleeper() -> std::process::Child {
        std::process::Command::new("sleep").arg("60").spawn().unwrap()
    }

    #[tokio::test]
    async fn a_stale_server_from_the_pid_file_is_stopped_before_the_start() {
        let dir = tempfile::tempdir().unwrap();
        let data = dir.path().join("data");
        let mut stale = stale_sleeper();
        let path = lifetime::process_path(stale.id()).expect("path of a live process");
        lifetime::write_pid_file(
            &data,
            &PidRecord {
                pid: stale.id(),
                root: path.parent().unwrap().to_path_buf(),
            },
        )
        .unwrap();
        let reaper = tokio::task::spawn_blocking(move || {
            // Reap the stale child when it dies, so it doesn't stay a zombie of this test.
            stale.wait().unwrap();
        });
        let exe = script(dir.path(), "exec sleep 60");
        let host = ServerHost::with_tuning(tuning());
        host.start(config(exe, dir.path(), free_port())).await;
        tokio::time::timeout(Duration::from_secs(5), reaper)
            .await
            .expect("the stale process was stopped")
            .unwrap();
        tokio::time::sleep(Duration::from_millis(200)).await;
        assert!(
            host.log_lines(20).iter().any(|l| l.contains("left running")),
            "{:?}",
            host.log_lines(20)
        );
        host.stop().await;
    }

    #[tokio::test]
    async fn an_unrelated_process_in_the_pid_file_is_never_touched() {
        let dir = tempfile::tempdir().unwrap();
        let data = dir.path().join("data");
        let mut other = stale_sleeper();
        // The file names a live process, but its path is not under the recorded server folder.
        lifetime::write_pid_file(
            &data,
            &PidRecord {
                pid: other.id(),
                root: dir.path().join("yorin-server/versions/0.1.0"),
            },
        )
        .unwrap();
        let exe = script(dir.path(), "exec sleep 60");
        let host = ServerHost::with_tuning(tuning());
        host.start(config(exe, dir.path(), free_port())).await;
        wait_for(&host, "starting", |s| s.phase == Phase::Starting).await;
        tokio::time::sleep(Duration::from_millis(300)).await;
        assert!(other.try_wait().unwrap().is_none(), "the unrelated process still runs");
        host.stop().await;
        other.kill().unwrap();
        other.wait().unwrap();
    }

    #[tokio::test]
    async fn a_pid_file_of_a_dead_process_is_just_removed() {
        let dir = tempfile::tempdir().unwrap();
        let data = dir.path().join("data");
        let mut gone = stale_sleeper();
        let pid = gone.id();
        gone.kill().unwrap();
        gone.wait().unwrap();
        lifetime::write_pid_file(
            &data,
            &PidRecord {
                pid,
                root: PathBuf::from("/bin"),
            },
        )
        .unwrap();
        assert_eq!(
            lifetime::reap_stale(&data, Duration::from_secs(1)).await,
            lifetime::Reaped::Nothing
        );
        assert!(lifetime::read_pid_file(&data).is_none());
    }

    fn free_port() -> u16 {
        std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port()
    }

    #[tokio::test]
    async fn a_launcher_that_is_missing_fails_to_spawn() {
        let dir = tempfile::tempdir().unwrap();
        let host = ServerHost::with_tuning(tuning());
        let port = std::net::TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        host.start(config(dir.path().join("nope"), dir.path(), port)).await;
        let s = wait_for(&host, "failure", |s| matches!(s.phase, Phase::Failed { .. })).await;
        assert!(matches!(
            s.phase,
            Phase::Failed {
                fail: FailKind::Spawn,
                ..
            }
        ));
    }
}
