//! The server's extension repositories: read, then replaced with the link added (synthetic links only).

use std::{
    sync::{Arc, Mutex},
    time::Duration,
};

use serde_json::{json, Value};
use yorin_suwayomi::{queries, BoxFuture, Http, SuwayomiClient};

/// A server that keeps `extensionRepos` between requests, as Suwayomi does.
struct Server {
    repos: Mutex<Vec<String>>,
    queries: Mutex<Vec<String>>,
}

impl Http for Server {
    fn send(
        &self,
        _method: &str,
        _url: &str,
        _headers: Vec<(String, String)>,
        body: Option<Vec<u8>>,
        _timeout: Duration,
    ) -> BoxFuture<Result<(u16, Vec<u8>), String>> {
        let sent: Value = serde_json::from_slice(&body.unwrap_or_default()).unwrap();
        let query = sent["query"].as_str().unwrap().to_string();
        let answer = if query == queries::SET_EXTENSION_REPOS {
            let repos: Vec<String> = serde_json::from_value(sent["variables"]["repos"].clone()).unwrap();
            *self.repos.lock().unwrap() = repos.clone();
            json!({ "data": { "setSettings": { "settings": { "extensionRepos": repos } } } })
        } else {
            json!({ "data": { "settings": { "extensionRepos": self.repos.lock().unwrap().clone() } } })
        };
        self.queries.lock().unwrap().push(query);
        Box::pin(async move { Ok((200, answer.to_string().into_bytes())) })
    }
}

fn server(repos: &[&str]) -> Arc<Server> {
    Arc::new(Server {
        repos: Mutex::new(repos.iter().map(|s| s.to_string()).collect()),
        queries: Mutex::new(vec![]),
    })
}

#[tokio::test]
async fn adding_a_repository_keeps_the_others_and_adds_once() {
    let http = server(&["https://repo-a.example.test/index.min.json"]);
    let client = SuwayomiClient::new(http.clone(), "http://127.0.0.1:4610/tok/suwayomi", "", "");
    let list = client
        .add_extension_repo(" https://repo-b.example.test/index.min.json ")
        .await
        .unwrap();
    assert_eq!(
        list,
        [
            "https://repo-a.example.test/index.min.json",
            "https://repo-b.example.test/index.min.json"
        ]
    );
    let again = client
        .add_extension_repo("https://repo-b.example.test/index.min.json")
        .await
        .unwrap();
    assert_eq!(again.len(), 2, "the same link is not added twice");
    assert_eq!(client.extension_repos().await.unwrap(), again);
    assert_eq!(http.queries.lock().unwrap()[0], queries::EXTENSION_REPOS);
}
