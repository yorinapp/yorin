//! The server's id and token: the server keeps them in `<data>/server.json` (`{ "serverId", "token" }`, readable by
//! the owner only) and the app mirrors the token into the OS keychain. The token is 43 URL-safe characters and
//! stays until the user resets it.

use std::path::Path;

use serde::Deserialize;

#[derive(Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Identity {
    pub server_id: String,
    pub token: String,
}

impl std::fmt::Debug for Identity {
    // Never prints the token.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Identity")
            .field("server_id", &self.server_id)
            .finish_non_exhaustive()
    }
}

/// `server.json` in the server's data folder, when it is there and holds a plausible token.
pub fn read(data_dir: &Path) -> Option<Identity> {
    let bytes = std::fs::read(data_dir.join("server.json")).ok()?;
    let id: Identity = serde_json::from_slice(&bytes).ok()?;
    plausible(&id.token).then_some(id)
}

/// Letters, digits, `-` and `_`, at least 20 of them: what the server makes, and safe inside a URL path.
pub fn plausible(token: &str) -> bool {
    token.len() >= 20 && token.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_the_servers_file() {
        let dir = tempfile::tempdir().unwrap();
        assert!(read(dir.path()).is_none());
        let token = "abcdefghijklmnopqrstuvwxyz0123456789_-ABCDE";
        std::fs::write(
            dir.path().join("server.json"),
            format!(r#"{{"serverId":"s-1","token":"{token}"}}"#),
        )
        .unwrap();
        let id = read(dir.path()).unwrap();
        assert_eq!((id.server_id.as_str(), id.token.as_str()), ("s-1", token));
        assert!(!format!("{id:?}").contains(token));
    }

    #[test]
    fn refuses_a_token_that_would_break_a_url() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("server.json"), r#"{"serverId":"s","token":"../short"}"#).unwrap();
        assert!(read(dir.path()).is_none());
        assert!(!plausible("a b c d e f g h i j k l m n"));
    }
}
