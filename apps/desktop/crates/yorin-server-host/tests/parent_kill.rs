//! A hard kill of the app (SIGKILL: no quit handler runs) must not leave the server behind. The server watches its
//! parent (`--parent-pid`); the stand-in script here follows the same contract, and the real server is checked by
//! `real_server.rs` and by hand against `:server:dist`.

#![cfg(unix)]

use std::{
    os::unix::fs::PermissionsExt,
    path::Path,
    process::{Command, Stdio},
    time::{Duration, Instant},
};

use yorin_server_host::{
    lifetime,
    supervisor::{LaunchConfig, ServerHost},
};

const ENV_DIR: &str = "YORIN_PARENT_KILL_DIR";
/// Set to a real `bin/yorin-server` (`:server:dist`) to run the same check against the real server.
const ENV_REAL: &str = "YORIN_SERVER_EXE";
const ENV_PORT: &str = "YORIN_PARENT_KILL_PORT";

fn alive(pid: u32) -> bool {
    lifetime::alive(pid)
}

/// The "app": starts the server host with the stand-in script, then waits to be killed. Runs only as the child
/// process of `a_killed_app_does_not_leave_its_server_running`.
#[tokio::test]
async fn app_harness() {
    let Ok(dir) = std::env::var(ENV_DIR) else {
        return;
    };
    let dir = Path::new(&dir);
    let exe = dir.join("fake-server");
    std::fs::write(
        &exe,
        // Like the real server: reads --parent-pid, exits when that process is gone.
        "#!/bin/sh\necho $$ > \"$(dirname \"$0\")/server-pid\"\n\
         while [ $# -gt 0 ]; do [ \"$1\" = --parent-pid ] && P=$2; shift; done\n\
         while kill -0 \"$P\" 2>/dev/null; do sleep 0.1; done\nexit 0\n",
    )
    .unwrap();
    std::fs::set_permissions(&exe, std::fs::Permissions::from_mode(0o755)).unwrap();
    let real = std::env::var(ENV_REAL).ok().map(std::path::PathBuf::from);
    let port = std::env::var(ENV_PORT).ok().and_then(|p| p.parse().ok()).unwrap_or(0);
    let host = ServerHost::new();
    host.start(LaunchConfig {
        exe: real.clone().unwrap_or(exe),
        data_dir: dir.join("data"),
        host: "127.0.0.1".into(),
        port,
        engines: if real.is_some() {
            vec!["cloudstream".into()]
        } else {
            vec![]
        },
        reset_token: false,
    })
    .await;
    std::fs::write(dir.join("app-ready"), "1").unwrap();
    tokio::time::sleep(Duration::from_secs(120)).await;
}

#[test]
fn a_killed_app_does_not_leave_its_server_running() {
    if std::env::var(ENV_DIR).is_ok() {
        return;
    }
    let dir = tempfile::tempdir().unwrap();
    let mut app = Command::new(std::env::current_exe().unwrap())
        .args(["app_harness", "--exact", "--nocapture", "--test-threads=1"])
        .env(ENV_DIR, dir.path())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let wait_file = |name: &str| -> String {
        let end = Instant::now() + Duration::from_secs(15);
        loop {
            if let Ok(t) = std::fs::read_to_string(dir.path().join(name)) {
                if !t.trim().is_empty() {
                    return t.trim().to_string();
                }
            }
            assert!(Instant::now() < end, "no {name}");
            std::thread::sleep(Duration::from_millis(50));
        }
    };
    wait_file("app-ready");
    let real = std::env::var(ENV_REAL).is_ok();
    let server: u32 = if real {
        wait_file("data/server.pid").lines().next().unwrap().parse().unwrap()
    } else {
        wait_file("server-pid").parse().unwrap()
    };
    if real {
        // The real server listens a while after it starts.
        let port: u16 = std::env::var(ENV_PORT).unwrap().parse().unwrap();
        let end = Instant::now() + Duration::from_secs(60);
        while std::net::TcpStream::connect(("127.0.0.1", port)).is_err() {
            assert!(Instant::now() < end, "the real server never listened");
            std::thread::sleep(Duration::from_millis(200));
        }
        eprintln!("real server pid {server} listening on {port}");
    }
    assert!(alive(server));

    app.kill().unwrap(); // SIGKILL
    app.wait().unwrap();

    let killed = Instant::now();
    let end = killed + Duration::from_secs(8);
    while alive(server) && Instant::now() < end {
        std::thread::sleep(Duration::from_millis(50));
    }
    let gone = !alive(server);
    if !gone {
        lifetime::kill(server);
    }
    if let (true, Ok(port)) = (gone, std::env::var(ENV_PORT)) {
        let port: u16 = port.parse().unwrap();
        assert!(
            std::net::TcpListener::bind(("127.0.0.1", port)).is_ok(),
            "the port is free again"
        );
        eprintln!("the port {port} was free {:?} after the kill", killed.elapsed());
    }
    assert!(gone, "the server must exit within seconds of its parent being killed");
}
