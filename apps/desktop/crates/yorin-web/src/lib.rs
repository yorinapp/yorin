//! Yorin Web: watching anime from Yorin media sources (mediaApi 1) in a browser. The sources run here, on the same
//! runtime as the desktop app; the browser only ever talks to this server.

mod anilist;
mod api;
mod auth;
mod proxy;
mod sign;
pub mod store;

use std::{ops::Deref, path::PathBuf, sync::Arc};

use axum::{
    middleware,
    routing::{delete, get, post},
    Router,
};
use tower_http::services::{ServeDir, ServeFile};
use yorin_media_src::{manager::Manager, HostEnv};
use yorin_net::{Net, NetError};

pub struct Config {
    /// Where repos, sources and the session key are kept.
    pub data: PathBuf,
    /// The built web app.
    pub web: PathBuf,
    pub password: Option<String>,
}

pub struct Inner {
    sources: Manager,
    links: proxy::Links,
    auth: auth::Auth,
    net: Arc<Net>,
}

#[derive(Clone)]
pub struct App(Arc<Inner>);

impl Deref for App {
    type Target = Inner;
    fn deref(&self) -> &Inner {
        &self.0
    }
}

/// The session key, made on first run.
fn session_key(data: &std::path::Path) -> std::io::Result<[u8; 32]> {
    let path = data.join("session.key");
    if let Some(key) = std::fs::read(&path).ok().and_then(|k| <[u8; 32]>::try_from(k).ok()) {
        return Ok(key);
    }
    let key = sign::random_key();
    store::write_private(&path, &key)?;
    Ok(key)
}

impl App {
    pub async fn open(config: &Config) -> Result<Self, Box<dyn std::error::Error>> {
        std::fs::create_dir_all(&config.data)?;
        let jar = Arc::new(yorin_net::Jar::in_memory());
        let net = Arc::new(Net::new(jar).map_err(|e: NetError| e.to_string())?);
        let store = Arc::new(store::FileStore::open(&config.data));
        let env = HostEnv::new(Arc::new(net.clone()), tokio::runtime::Handle::current());
        let sources = Manager::new(config.data.join("media-sources"), store.clone(), store, env);
        let auth = auth::Auth::new(config.password.clone(), sign::Signer::new(session_key(&config.data)?));
        let links = proxy::Links::start(sign::Signer::random()).await?;
        Ok(App(Arc::new(Inner {
            sources,
            links,
            auth,
            net,
        })))
    }

    /// Loads the installed sources (blocking: each load runs its script).
    pub fn load_sources(&self) {
        self.sources.load_installed();
    }

    pub fn router(&self, web: &std::path::Path) -> Router {
        let guarded = Router::new()
            .route(
                "/api/repos",
                get(api::repos).post(api::add_repo).delete(api::remove_repo),
            )
            .route("/api/catalog", get(api::catalog))
            .route("/api/sources", get(api::sources))
            .route("/api/sources/{id}", post(api::install).merge(delete(api::uninstall)))
            .route("/api/sources/{id}/home", get(api::home))
            .route("/api/sources/{id}/search", get(api::search))
            .route("/api/sources/{id}/title", get(api::title))
            .route("/api/sources/{id}/streams", get(api::streams))
            .route("/proxy/{token}/{target}", get(proxy::serve))
            .route_layer(middleware::from_fn_with_state(self.clone(), auth::guard));
        Router::new()
            .route("/health", get(|| async { "ok" }))
            .route("/api/me", get(auth::me))
            .route("/api/login", post(auth::login))
            .route("/api/logout", post(auth::logout))
            .merge(guarded)
            .route("/api/{*rest}", get(|| async { axum::http::StatusCode::NOT_FOUND }))
            .fallback_service(ServeDir::new(web).fallback(ServeFile::new(web.join("index.html"))))
            .with_state(self.clone())
    }
}
