//! The Supabase Realtime wire format for "Continue on" (Phoenix channels, `vsn=1.0.0`): what to send and how to read
//! what arrives, as pure functions. The socket itself lives in the app (`src-tauri/src/continue_on.rs`).
//!
//! The account's private broadcast topic is `now_playing:<user id>`; a client joins `realtime:now_playing:<user id>`
//! with `config.private = true` and the user's access token, and gets `broadcast` events `set` `{device_id, data, at}`
//! and `clear` `{device_id}`. Tokens go into messages only; nothing here logs them.

use serde_json::{json, Value};

/// Phoenix heartbeat interval.
pub const HEARTBEAT_SECS: u64 = 25;

/// `https://x.supabase.co` → `wss://x.supabase.co/realtime/v1/websocket?apikey=<key>&vsn=1.0.0`.
pub fn websocket_url(base: &str, anon_key: &str) -> Option<String> {
    let base = base.trim().trim_end_matches('/');
    let host = base
        .strip_prefix("https://")
        .map(|h| format!("wss://{h}"))
        .or_else(|| base.strip_prefix("http://").map(|h| format!("ws://{h}")))?;
    if anon_key.is_empty() {
        return None;
    }
    Some(format!(
        "{host}/realtime/v1/websocket?apikey={}&vsn=1.0.0",
        url::form_urlencoded::byte_serialize(anon_key.as_bytes()).collect::<String>()
    ))
}

/// The channel topic a client joins.
pub fn channel_topic(user_id: &str) -> String {
    format!("realtime:now_playing:{}", user_id.to_lowercase())
}

fn frame(topic: &str, event: &str, payload: Value, reference: u64) -> String {
    json!({ "topic": topic, "event": event, "payload": payload, "ref": reference.to_string() }).to_string()
}

/// `phx_join` on the account's private channel (no echo of this device's own broadcasts).
pub fn join(user_id: &str, access_token: &str, reference: u64) -> String {
    let mut m = json!({
        "topic": channel_topic(user_id),
        "event": "phx_join",
        "payload": {
            "config": { "broadcast": { "self": false, "ack": false }, "presence": { "key": "" }, "private": true },
            "access_token": access_token,
        },
        "ref": reference.to_string(),
        "join_ref": reference.to_string(),
    });
    m["payload"]["config"]["postgres_changes"] = json!([]);
    m.to_string()
}

pub fn heartbeat(reference: u64) -> String {
    frame("phoenix", "heartbeat", json!({}), reference)
}

/// A refreshed access token for the joined channel.
pub fn access_token(user_id: &str, token: &str, reference: u64) -> String {
    frame(
        &channel_topic(user_id),
        "access_token",
        json!({ "access_token": token }),
        reference,
    )
}

pub fn leave(user_id: &str, reference: u64) -> String {
    frame(&channel_topic(user_id), "phx_leave", json!({}), reference)
}

/// What arrived.
#[derive(Debug, Clone, PartialEq)]
pub enum Incoming {
    /// The join was accepted (or any other `phx_reply` with status ok).
    Ok,
    /// The server refused the join or an update (policy, expired token): the text is for debugging only.
    Refused(String),
    /// A device published: the row's `data` and the server's stamp in ms.
    Set {
        device_id: String,
        data: Value,
        at: i64,
    },
    /// A device cleared its row.
    Clear {
        device_id: String,
    },
    /// The channel was closed or errored on the server: reconnect.
    Closed,
    Other,
}

/// Reads one text frame of the account's channel.
pub fn decode(text: &str, user_id: &str) -> Incoming {
    let Ok(v) = serde_json::from_str::<Value>(text) else {
        return Incoming::Other;
    };
    let topic = v.get("topic").and_then(Value::as_str).unwrap_or_default();
    let event = v.get("event").and_then(Value::as_str).unwrap_or_default();
    let payload = v.get("payload").cloned().unwrap_or(Value::Null);
    match event {
        "phx_reply" => {
            if payload.get("status").and_then(Value::as_str) == Some("ok") {
                Incoming::Ok
            } else {
                let reason = payload
                    .pointer("/response/reason")
                    .and_then(Value::as_str)
                    .unwrap_or("refused")
                    .to_string();
                Incoming::Refused(reason)
            }
        }
        "phx_close" | "phx_error" if topic == channel_topic(user_id) => Incoming::Closed,
        "broadcast" if topic == channel_topic(user_id) => {
            let inner = payload.get("payload").cloned().unwrap_or(Value::Null);
            let device = inner.get("device_id").and_then(Value::as_str).map(str::to_lowercase);
            match (payload.get("event").and_then(Value::as_str), device) {
                (Some("set"), Some(device_id)) => Incoming::Set {
                    device_id,
                    data: inner.get("data").cloned().unwrap_or(Value::Null),
                    at: inner
                        .get("at")
                        .and_then(|a| a.as_i64().or_else(|| a.as_f64().map(|f| f as i64)))
                        .unwrap_or(0),
                },
                (Some("clear"), Some(device_id)) => Incoming::Clear { device_id },
                _ => Incoming::Other,
            }
        }
        _ => Incoming::Other,
    }
}

/// Reconnect delay after `attempt` failures in a row: 1 s doubling to 60 s.
pub fn backoff_ms(attempt: u32) -> u64 {
    (1_000u64 << attempt.min(6)).min(60_000)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn url_swaps_scheme_and_encodes_the_key() {
        assert_eq!(
            websocket_url("https://x.supabase.co/", "a+b").as_deref(),
            Some("wss://x.supabase.co/realtime/v1/websocket?apikey=a%2Bb&vsn=1.0.0")
        );
        assert_eq!(websocket_url("ftp://x", "k"), None);
        assert_eq!(websocket_url("https://x", ""), None);
    }

    #[test]
    fn join_is_private_without_echo() {
        let v: Value = serde_json::from_str(&join("U-1", "tok", 1)).unwrap();
        assert_eq!(v["topic"], "realtime:now_playing:u-1");
        assert_eq!(v["event"], "phx_join");
        assert_eq!(v["payload"]["config"]["private"], true);
        assert_eq!(v["payload"]["config"]["broadcast"]["self"], false);
        assert_eq!(v["payload"]["access_token"], "tok");
        assert_eq!(v["ref"], "1");
        let h: Value = serde_json::from_str(&heartbeat(7)).unwrap();
        assert_eq!(
            (h["topic"].as_str(), h["event"].as_str()),
            (Some("phoenix"), Some("heartbeat"))
        );
        let t: Value = serde_json::from_str(&access_token("u-1", "new", 9)).unwrap();
        assert_eq!(t["event"], "access_token");
        assert_eq!(t["payload"]["access_token"], "new");
    }

    #[test]
    fn decodes_broadcasts_and_replies() {
        let set = r#"{"topic":"realtime:now_playing:u-1","event":"broadcast","payload":{"type":"broadcast","event":"set","payload":{"device_id":"D-1","data":{"title":"x"},"at":1700000000000}},"ref":null}"#;
        assert_eq!(
            decode(set, "u-1"),
            Incoming::Set {
                device_id: "d-1".into(),
                data: json!({"title": "x"}),
                at: 1_700_000_000_000
            }
        );
        let clear = r#"{"topic":"realtime:now_playing:u-1","event":"broadcast","payload":{"event":"clear","payload":{"device_id":"d-1"}}}"#;
        assert_eq!(
            decode(clear, "u-1"),
            Incoming::Clear {
                device_id: "d-1".into()
            }
        );
        let ok = r#"{"topic":"realtime:now_playing:u-1","event":"phx_reply","payload":{"status":"ok","response":{}},"ref":"1"}"#;
        assert_eq!(decode(ok, "u-1"), Incoming::Ok);
        let no = r#"{"event":"phx_reply","payload":{"status":"error","response":{"reason":"Unauthorized"}}}"#;
        assert_eq!(decode(no, "u-1"), Incoming::Refused("Unauthorized".into()));
        let other_topic = r#"{"topic":"realtime:now_playing:u-2","event":"broadcast","payload":{"event":"clear","payload":{"device_id":"d"}}}"#;
        assert_eq!(decode(other_topic, "u-1"), Incoming::Other);
        let closed = r#"{"topic":"realtime:now_playing:u-1","event":"phx_close","payload":{}}"#;
        assert_eq!(decode(closed, "u-1"), Incoming::Closed);
        assert_eq!(decode("nonsense", "u-1"), Incoming::Other);
    }

    #[test]
    fn backoff_doubles_to_a_minute() {
        assert_eq!(backoff_ms(0), 1_000);
        assert_eq!(backoff_ms(3), 8_000);
        assert_eq!(backoff_ms(20), 60_000);
    }
}
