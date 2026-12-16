//! The real server release, end to end: download (a `file://` manifest), checksum, unpack, start, ready, stop.
//! Skipped unless `YORIN_SERVER_MANIFEST` names a manifest of a real build (`:server:dist` of yorin-server).

use std::time::Duration;

use yorin_server_host::{
    current_arch, current_os,
    fetch::DefaultFetch,
    identity, install, manifest,
    supervisor::{LaunchConfig, Phase, ServerHost},
};

#[tokio::test]
async fn installs_starts_and_stops_the_real_server() {
    let Ok(source) = std::env::var(manifest::MANIFEST_ENV) else {
        eprintln!("skipped: {} is not set", manifest::MANIFEST_ENV);
        return;
    };
    let source = manifest::manifest_source(Some(&source));
    let fetch = DefaultFetch::new().unwrap();
    let m = install::read_manifest(&fetch, &source).await.unwrap();
    let asset = m.asset_for(current_os(), current_arch()).unwrap().clone();
    let root = tempfile::tempdir().unwrap();
    let installed = install::install(&fetch, root.path(), &source, &m, &asset, &|_, _| {})
        .await
        .unwrap();
    assert!(installed.exe.is_file());

    let port = std::net::TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let data = root.path().join("data");
    let host = ServerHost::new();
    host.start(LaunchConfig {
        exe: installed.exe,
        data_dir: data.clone(),
        host: "127.0.0.1".into(),
        port,
        engines: vec!["cloudstream".into()],
        reset_token: false,
    })
    .await;
    let mut rx = host.subscribe();
    tokio::time::timeout(Duration::from_secs(60), async {
        while rx.borrow_and_update().phase != Phase::Running {
            rx.changed().await.unwrap();
        }
    })
    .await
    .unwrap_or_else(|_| panic!("not running; log: {:?}", host.log_lines(30)));
    let status = host.status();
    let info = status.info.unwrap();
    assert_eq!(info.engines[0].id, "cloudstream");
    let id = identity::read(&data).expect("server.json");
    assert_eq!(id.token.len(), 43);
    assert!(
        !host.log_lines(50).iter().any(|l| l.contains(&id.token)),
        "the access key never reaches the log"
    );
    host.stop().await;
    assert_eq!(host.status().phase, Phase::Off);
    assert!(reqwest_free_probe(port).await.is_err(), "the port is closed after stop");
}

async fn reqwest_free_probe(port: u16) -> Result<(), ()> {
    tokio::net::TcpStream::connect(("127.0.0.1", port))
        .await
        .map(|_| ())
        .map_err(|_| ())
}
