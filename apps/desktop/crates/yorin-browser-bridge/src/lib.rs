//! The bridge between a browser-mode web view and the app (`docs/NOVELS_PLAN.md`, "Browser mode"). Pages load real
//! sites, so what they may call is as small as it gets: one command, `result`, which hands a payload to the request
//! that owns a random one-shot token. An unknown or used token is refused. The permission `allow-result` is granted
//! only to windows labelled `browser-*` (`src-tauri/capabilities/browser.json`); no other command is reachable.

use std::sync::Arc;

use tauri::{
    plugin::{Builder, TauriPlugin},
    Runtime, State,
};
use yorin_novel::browser::Registry;

/// The invoke name a page uses.
pub const COMMAND: &str = "plugin:yorin-browser-bridge|result";

#[tauri::command]
fn result(registry: State<'_, Arc<Registry>>, token: String, payload: String) -> bool {
    // Refuse oversized answers before they are handed on (the decoder caps the body again).
    if payload.len() > yorin_novel::browser::MAX_RESULT / 3 * 4 + 64 * 1024 {
        return false;
    }
    registry.accept(&token, payload)
}

pub fn init<R: Runtime>(registry: Arc<Registry>) -> TauriPlugin<R> {
    Builder::new("yorin-browser-bridge")
        .invoke_handler(tauri::generate_handler![result])
        .setup(move |app, _| {
            use tauri::Manager;
            app.manage(registry.clone());
            Ok(())
        })
        .build()
}
