//! `yorin-web`: reads the environment and serves (`apps/web-app/README.md`).

use std::{net::Ipv4Addr, path::PathBuf};

use yorin_web::{App, Config};

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|v| !v.is_empty())
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let config = Config {
        data: PathBuf::from(env("YORIN_DATA").unwrap_or_else(|| "./data".into())),
        web: PathBuf::from(env("YORIN_WEB_DIR").unwrap_or_else(|| "./web".into())),
        password: env("YORIN_WEB_PASSWORD"),
    };
    let port: u16 = env("YORIN_WEB_PORT").map_or(Ok(5180), |p| p.parse())?;
    if !config.web.join("index.html").is_file() {
        eprintln!("No web app in {}: set YORIN_WEB_DIR.", config.web.display());
    }
    let address = if config.password.is_some() {
        Ipv4Addr::UNSPECIFIED
    } else {
        eprintln!("YORIN_WEB_PASSWORD is not set: listening on localhost only.");
        Ipv4Addr::LOCALHOST
    };
    let app = App::open(&config).await?;
    let loading = app.clone();
    tokio::task::spawn_blocking(move || loading.load_sources()).await?;
    let listener = tokio::net::TcpListener::bind((address, port)).await?;
    println!("Yorin Web on http://{}", listener.local_addr()?);
    axum::serve(listener, app.router(&config.web))
        .with_graceful_shutdown(shutdown())
        .await?;
    Ok(())
}

/// Ctrl+C, or a container's stop signal.
async fn shutdown() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};
        if let Ok(mut term) = signal(SignalKind::terminate()) {
            tokio::select! {
                _ = tokio::signal::ctrl_c() => {}
                _ = term.recv() => {}
            }
            return;
        }
    }
    let _ = tokio::signal::ctrl_c().await;
}
