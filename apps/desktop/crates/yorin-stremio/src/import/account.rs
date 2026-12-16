//! Stremio's account API for the import (`docs/stremio-import.md`, "Logic"): the link code on `link.stremio.com`,
//! the rest on `api.strem.io`. Read-only: the only writes are the link code and `logout`. The HTTP is behind
//! [`AccountHttp`] (the app plugs in its guarded client, tests use stubs) and the whole API behind
//! [`StremioAccountApi`] (so the app can use a fake in debug builds).

use std::{sync::Arc, time::Duration};

use serde_json::{json, Value};

use super::rules::{classify, Item};
use crate::{client::BoxFuture, json::date_ms};

pub const LINK_BASE: &str = "https://link.stremio.com/api/v2";
pub const API_BASE: &str = "https://api.strem.io/api";
/// `datastoreGet` takes this many ids at a time.
const CHUNK: usize = 200;
/// The link code is polled every 2 s for up to 10 minutes.
pub const POLL_INTERVAL: Duration = Duration::from_secs(2);
pub const POLL_TIMEOUT: Duration = Duration::from_secs(600);

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AccountError {
    /// The session was ended on Stremio's side (or the key is wrong): sign in again.
    SessionEnded,
    /// The link code ran out (10 minutes) or was refused.
    CodeExpired,
    Offline,
    Unreachable,
    /// Stremio answered with an error.
    Api(String),
}

impl std::fmt::Display for AccountError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::SessionEnded => f.write_str("Your Stremio session ended. Sign in again."),
            Self::CodeExpired => f.write_str("The code expired."),
            Self::Offline => f.write_str("You're offline. Check your connection and try again."),
            Self::Unreachable => f.write_str("Stremio couldn't be reached. Try again in a moment."),
            Self::Api(m) => f.write_str(m),
        }
    }
}

impl std::error::Error for AccountError {}

/// Why a request did not get an answer.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Transport {
    Offline,
    Failed,
}

pub trait AccountHttp: Send + Sync {
    fn get(&self, url: &str) -> BoxFuture<Result<(u16, Vec<u8>), Transport>>;
    fn post_json(&self, url: &str, body: Vec<u8>) -> BoxFuture<Result<(u16, Vec<u8>), Transport>>;
}

/// A code to show: the user enters it on stremio.com.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LinkCode {
    pub code: String,
    pub link: String,
}

/// One library item as read, with the name and time it had even when it is skipped.
#[derive(Debug, Clone, PartialEq)]
pub struct FetchedItem {
    pub item: Item,
    pub name: Option<String>,
    pub mtime: Option<i64>,
}

pub trait StremioAccountApi: Send + Sync {
    fn create_link(&self) -> BoxFuture<Result<LinkCode, AccountError>>;
    /// The session key once the code is confirmed; `None` while the user has not confirmed yet.
    fn read_link(&self, code: String) -> BoxFuture<Result<Option<String>, AccountError>>;
    fn email(&self, auth_key: String) -> BoxFuture<Result<String, AccountError>>;
    /// Every library item the first time (`since` `None`), else only items changed after `since`.
    fn library_items(&self, auth_key: String, since: Option<i64>) -> BoxFuture<Result<Vec<FetchedItem>, AccountError>>;
    /// The `addonCollectionGet` result.
    fn addon_collection(&self, auth_key: String) -> BoxFuture<Result<Value, AccountError>>;
    fn logout(&self, auth_key: String) -> BoxFuture<()>;
}

#[derive(Clone)]
pub struct StremioAccountClient {
    http: Arc<dyn AccountHttp>,
}

fn object(status: u16, body: &[u8]) -> Result<serde_json::Map<String, Value>, AccountError> {
    if status == 401 || status == 403 {
        return Err(AccountError::SessionEnded);
    }
    match serde_json::from_slice::<Value>(body) {
        Ok(Value::Object(o)) => Ok(o),
        _ => Err(AccountError::Unreachable),
    }
}

fn transport(t: Transport) -> AccountError {
    match t {
        Transport::Offline => AccountError::Offline,
        Transport::Failed => AccountError::Unreachable,
    }
}

impl StremioAccountClient {
    pub fn new(http: Arc<dyn AccountHttp>) -> Self {
        Self { http }
    }

    async fn get(&self, url: String) -> Result<serde_json::Map<String, Value>, AccountError> {
        let (status, body) = self.http.get(&url).await.map_err(transport)?;
        object(status, &body)
    }

    /// One `api.strem.io` call: the answer's `result`.
    async fn call(&self, method: &str, body: Value) -> Result<Option<Value>, AccountError> {
        let (status, bytes) = self
            .http
            .post_json(&format!("{API_BASE}/{method}"), body.to_string().into_bytes())
            .await
            .map_err(transport)?;
        let mut root = object(status, &bytes)?;
        if let Some(error) = root.get("error") {
            let text = error
                .get("message")
                .and_then(Value::as_str)
                .or_else(|| error.as_str())
                .unwrap_or("Stremio refused the request.")
                .to_string();
            let code = error.get("code").and_then(Value::as_i64);
            if code == Some(1) || text.to_lowercase().contains("session") {
                return Err(AccountError::SessionEnded);
            }
            return Err(AccountError::Api(text));
        }
        Ok(root.remove("result"))
    }

    async fn items(&self, auth_key: &str, since: Option<i64>) -> Result<Vec<FetchedItem>, AccountError> {
        let mut raw: Vec<Value> = vec![];
        if let Some(since) = since {
            let meta = self
                .call(
                    "datastoreMeta",
                    json!({ "type": "DatastoreMeta", "authKey": auth_key, "collection": "libraryItem" }),
                )
                .await?;
            let changed: Vec<String> = meta
                .as_ref()
                .and_then(Value::as_array)
                .map(|pairs| {
                    pairs
                        .iter()
                        .filter_map(|pair| {
                            let pair = pair.as_array().filter(|p| p.len() >= 2)?;
                            let id = pair[0].as_str()?;
                            let time = pair[1].as_i64().or_else(|| date_ms(pair[1].as_str()));
                            time.is_none_or(|t| t > since).then(|| id.to_string())
                        })
                        .collect()
                })
                .unwrap_or_default();
            for ids in changed.chunks(CHUNK) {
                let part = self
                    .call(
                        "datastoreGet",
                        json!({ "type": "DatastoreGet", "authKey": auth_key, "collection": "libraryItem",
                                "ids": ids, "all": false }),
                    )
                    .await?;
                raw.extend(part.and_then(|v| v.as_array().cloned()).unwrap_or_default());
            }
        } else {
            let all = self
                .call(
                    "datastoreGet",
                    json!({ "type": "DatastoreGet", "authKey": auth_key, "collection": "libraryItem",
                            "ids": [], "all": true }),
                )
                .await?;
            raw = all.and_then(|v| v.as_array().cloned()).unwrap_or_default();
        }
        Ok(raw
            .iter()
            .map(|element| {
                let object = element.as_object();
                FetchedItem {
                    item: classify(element),
                    name: object
                        .and_then(|o| o.get("name"))
                        .and_then(Value::as_str)
                        .filter(|s| !s.is_empty())
                        .or_else(|| object.and_then(|o| o.get("_id")).and_then(Value::as_str))
                        .map(str::to_string),
                    mtime: object
                        .and_then(|o| o.get("_mtime"))
                        .and_then(Value::as_str)
                        .and_then(|s| date_ms(Some(s))),
                }
            })
            .collect())
    }
}

impl StremioAccountApi for StremioAccountClient {
    fn create_link(&self) -> BoxFuture<Result<LinkCode, AccountError>> {
        let this = self.clone();
        Box::pin(async move {
            let root = this.get(format!("{LINK_BASE}/create?type=Create")).await?;
            let result = root.get("result").and_then(Value::as_object);
            let code = result
                .and_then(|r| r.get("code"))
                .and_then(Value::as_str)
                .filter(|c| !c.is_empty())
                .ok_or_else(|| AccountError::Api("Stremio didn't give a code.".into()))?;
            let link = result
                .and_then(|r| r.get("link"))
                .and_then(Value::as_str)
                .unwrap_or("https://link.stremio.com/");
            Ok(LinkCode {
                code: code.to_string(),
                link: link.to_string(),
            })
        })
    }

    fn read_link(&self, code: String) -> BoxFuture<Result<Option<String>, AccountError>> {
        let this = self.clone();
        Box::pin(async move {
            let escaped: String = url::form_urlencoded::byte_serialize(code.as_bytes()).collect();
            let root = this.get(format!("{LINK_BASE}/read?type=Read&code={escaped}")).await?;
            if let Some(error) = root.get("error").filter(|e| !e.is_null()) {
                // 101: not confirmed yet. Anything else ends the attempt.
                if error.get("code").and_then(Value::as_i64) == Some(101) {
                    return Ok(None);
                }
                return Err(AccountError::CodeExpired);
            }
            let result = root.get("result").and_then(Value::as_object);
            Ok(result
                .and_then(|r| r.get("authKey").or_else(|| r.get("auth_key")))
                .and_then(Value::as_str)
                .filter(|k| !k.is_empty())
                .map(str::to_string))
        })
    }

    fn email(&self, auth_key: String) -> BoxFuture<Result<String, AccountError>> {
        let this = self.clone();
        Box::pin(async move {
            let result = this
                .call("getUser", json!({ "type": "GetUser", "authKey": auth_key }))
                .await?;
            Ok(result
                .as_ref()
                .and_then(|r| r.get("email"))
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_string())
        })
    }

    fn library_items(&self, auth_key: String, since: Option<i64>) -> BoxFuture<Result<Vec<FetchedItem>, AccountError>> {
        let this = self.clone();
        Box::pin(async move { this.items(&auth_key, since).await })
    }

    fn addon_collection(&self, auth_key: String) -> BoxFuture<Result<Value, AccountError>> {
        let this = self.clone();
        Box::pin(async move {
            let result = this
                .call(
                    "addonCollectionGet",
                    json!({ "type": "AddonCollectionGet", "authKey": auth_key, "update": true }),
                )
                .await?;
            Ok(result.unwrap_or_else(|| json!({})))
        })
    }

    fn logout(&self, auth_key: String) -> BoxFuture<()> {
        let this = self.clone();
        Box::pin(async move {
            let _ = this
                .call("logout", json!({ "type": "Logout", "authKey": auth_key }))
                .await;
        })
    }
}

/// The link flow's polling: asks every `interval` until a key comes, the attempt ends or `timeout` passes. A
/// dropped connection or a hiccup on Stremio's side keeps polling. Cancel by dropping the future.
pub async fn wait_for_key(
    api: &dyn StremioAccountApi,
    code: &str,
    interval: Duration,
    timeout: Duration,
) -> Result<String, AccountError> {
    let mut waited = Duration::ZERO;
    while waited < timeout {
        match api.read_link(code.to_string()).await {
            Ok(Some(key)) => return Ok(key),
            Err(AccountError::CodeExpired) => return Err(AccountError::CodeExpired),
            Ok(None) | Err(_) => {}
        }
        tokio::time::sleep(interval).await;
        waited += interval;
    }
    Err(AccountError::CodeExpired)
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use super::*;

    struct Stub {
        calls: Mutex<Vec<String>>,
        answers: Mutex<Vec<Result<(u16, String), Transport>>>,
    }

    impl Stub {
        fn new(answers: Vec<Result<(u16, String), Transport>>) -> Arc<Self> {
            Arc::new(Self {
                calls: Mutex::new(vec![]),
                answers: Mutex::new(answers.into_iter().rev().collect()),
            })
        }
        fn next(&self, what: String) -> BoxFuture<Result<(u16, Vec<u8>), Transport>> {
            self.calls.lock().unwrap().push(what);
            let a = self.answers.lock().unwrap().pop().expect("an answer");
            Box::pin(async move { a.map(|(s, b)| (s, b.into_bytes())) })
        }
    }

    impl AccountHttp for Stub {
        fn get(&self, url: &str) -> BoxFuture<Result<(u16, Vec<u8>), Transport>> {
            self.next(url.to_string())
        }
        fn post_json(&self, url: &str, body: Vec<u8>) -> BoxFuture<Result<(u16, Vec<u8>), Transport>> {
            self.next(format!("{url} {}", String::from_utf8_lossy(&body)))
        }
    }

    fn ok(body: &str) -> Result<(u16, String), Transport> {
        Ok((200, body.to_string()))
    }

    #[tokio::test]
    async fn link_code_and_polling() {
        let stub = Stub::new(vec![
            ok(r#"{"result":{"code":"4HO4","link":"https://link.stremio.com/?code=4HO4"}}"#),
            ok(r#"{"error":{"code":101,"message":"Not yet"}}"#),
            Err(Transport::Failed),
            ok(r#"{"result":{"authKey":"synthetic-key"}}"#),
        ]);
        let client = StremioAccountClient::new(stub.clone());
        let link = client.create_link().await.unwrap();
        assert_eq!(link.code, "4HO4");
        let key = wait_for_key(&client, &link.code, Duration::from_millis(1), Duration::from_secs(5))
            .await
            .unwrap();
        assert_eq!(key, "synthetic-key");
        assert_eq!(
            stub.calls.lock().unwrap()[1],
            "https://link.stremio.com/api/v2/read?type=Read&code=4HO4"
        );
    }

    #[tokio::test]
    async fn another_error_ends_the_code_and_the_time_runs_out() {
        let client = StremioAccountClient::new(Stub::new(vec![ok(r#"{"error":{"code":5}}"#)]));
        let r = wait_for_key(&client, "X", Duration::from_millis(1), Duration::from_secs(5)).await;
        assert_eq!(r, Err(AccountError::CodeExpired));
        let client = StremioAccountClient::new(Stub::new((0..10).map(|_| ok(r#"{"error":{"code":101}}"#)).collect()));
        let r = wait_for_key(&client, "X", Duration::from_millis(1), Duration::from_millis(5)).await;
        assert_eq!(r, Err(AccountError::CodeExpired));
    }

    #[tokio::test]
    async fn errors_map() {
        let client = StremioAccountClient::new(Stub::new(vec![
            Err(Transport::Offline),
            Ok((401, "{}".into())),
            ok(r#"{"error":{"code":1,"message":"Session does not exist"}}"#),
            ok("not json"),
        ]));
        assert_eq!(client.email("k".into()).await, Err(AccountError::Offline));
        assert_eq!(client.email("k".into()).await, Err(AccountError::SessionEnded));
        assert_eq!(client.email("k".into()).await, Err(AccountError::SessionEnded));
        assert_eq!(client.email("k".into()).await, Err(AccountError::Unreachable));
    }

    #[tokio::test]
    async fn library_first_then_only_what_changed() {
        let item = |id: &str| {
            format!(
                r#"{{"_id":"{id}","name":"Example","type":"movie","removed":false,"temp":false,"_mtime":"2026-03-05T21:30:00.000Z"}}"#
            )
        };
        let stub = Stub::new(vec![
            ok(&format!(r#"{{"result":[{}]}}"#, item("tt9000101"))),
            ok(
                r#"{"result":[["tt9000101","2026-03-05T21:30:00.000Z"],["tt9000102","2026-04-05T21:30:00.000Z"],["tt9000103",1780000000000]]}"#,
            ),
            ok(&format!(r#"{{"result":[{}]}}"#, item("tt9000102"))),
        ]);
        let client = StremioAccountClient::new(stub.clone());
        let first = client.library_items("k".into(), None).await.unwrap();
        assert_eq!(first.len(), 1);
        assert!(matches!(first[0].item, Item::Library(_)));
        let since = date_ms(Some("2026-03-06T00:00:00.000Z")).unwrap();
        let again = client.library_items("k".into(), Some(since)).await.unwrap();
        assert_eq!(again.len(), 1);
        let calls = stub.calls.lock().unwrap();
        assert!(calls[0].contains(r#""all":true"#));
        assert!(calls[2].contains(r#""ids":["tt9000102","tt9000103"]"#) && calls[2].contains(r#""all":false"#));
    }
}
