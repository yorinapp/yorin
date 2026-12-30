//! [`Host`] over JNI: the Kotlin `AidokuHost` object answers the network, the settings and the log.
//!
//! A request goes to Kotlin as JSON plus the body bytes; the answer is `[u32 BE header length][header JSON][body]`,
//! the header being `{"status", "url", "headers": [[name, value]], "setCookie": [..], "error": {"kind", "message", ...}}`
//! (`error` only when the request failed).

use jni::{
    objects::{GlobalRef, JByteArray, JObject, JString, JValue},
    JNIEnv, JavaVM,
};
use serde_json::{json, Value as Json};
use yorin_net::{FetchKind, NetError, Request, Response};

use crate::service::Host;

pub struct JniHost {
    vm: JavaVM,
    object: GlobalRef,
}

impl JniHost {
    pub fn new(env: &JNIEnv, host: &JObject) -> Result<Self, String> {
        Ok(Self {
            vm: env.get_java_vm().map_err(|e| e.to_string())?,
            object: env.new_global_ref(host).map_err(|e| e.to_string())?,
        })
    }

    /// Runs `f` on an attached thread; an exception Kotlin left pending is cleared.
    fn with<T>(&self, f: impl FnOnce(&mut JNIEnv, &JObject) -> Option<T>) -> Option<T> {
        let mut env = self.vm.attach_current_thread().ok()?;
        let out = f(&mut env, self.object.as_obj());
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
        }
        out
    }
}

pub fn request_json(request: &Request) -> Json {
    json!({
        "url": request.url,
        "method": request.method,
        "headers": request.headers,
        "fetch": request.fetch.map(|f| match f {
            FetchKind::Document => "document",
            FetchKind::Xhr => "xhr",
            FetchKind::Image => "image",
        }),
        "initiator": request.initiator,
        "site": request.site,
        "cookies": request.cookies,
        "followRedirects": request.follow_redirects,
        "timeoutMs": request.timeout.map(|t| t.as_millis() as u64),
        "ensureSuccess": request.ensure_success,
        "maxRedirects": request.max_redirects,
    })
}

pub fn parse_response(data: &[u8]) -> Result<Response, NetError> {
    let bad = || NetError::Network("The app's network answered with something unreadable".into());
    let len = u32::from_be_bytes(
        data.get(..4)
            .ok_or_else(bad)?
            .try_into()
            .map_err(|_| bad())?,
    ) as usize;
    let header = data.get(4..4 + len).ok_or_else(bad)?;
    let body = data.get(4 + len..).ok_or_else(bad)?;
    let h: Json = serde_json::from_slice(header).map_err(|_| bad())?;
    if let Some(error) = h.get("error").filter(|e| !e.is_null()) {
        let message = error["message"]
            .as_str()
            .unwrap_or("Network error")
            .to_string();
        let url = error["url"].as_str().unwrap_or_default().to_string();
        let host = error["host"].as_str().unwrap_or_default().to_string();
        return Err(match error["kind"].as_str() {
            Some("invalidUrl") => NetError::InvalidUrl(message),
            Some("blocked") => NetError::Blocked(message),
            Some("challenge") => NetError::Challenge { host, url },
            Some("status") => NetError::Status {
                status: error["status"].as_u64().unwrap_or(0) as u16,
                host,
                url,
            },
            Some("timeout") => NetError::Timeout,
            Some("tooLarge") => NetError::TooLarge,
            Some("redirects") => NetError::Redirects,
            _ => NetError::Network(message),
        });
    }
    let pairs = |key: &str| -> Vec<(String, String)> {
        h[key]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|p| Some((p[0].as_str()?.to_string(), p[1].as_str()?.to_string())))
            .collect()
    };
    Ok(Response {
        status: h["status"].as_u64().unwrap_or(0) as u16,
        url: h["url"].as_str().unwrap_or_default().to_string(),
        headers: pairs("headers"),
        set_cookie: h["setCookie"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|c| c.as_str().map(str::to_string))
            .collect(),
        body: body.to_vec().into(),
    })
}

impl Host for JniHost {
    fn fetch(&self, request: Request) -> Result<Response, NetError> {
        let header = request_json(&request).to_string();
        let answer = self.with(|env, host| {
            let json = env.new_string(&header).ok()?;
            let body: JObject = match &request.body {
                Some(b) => env.byte_array_from_slice(b).ok()?.into(),
                None => JObject::null(),
            };
            let out = env
                .call_method(
                    host,
                    "fetch",
                    "(Ljava/lang/String;[B)[B",
                    &[JValue::Object(&json), JValue::Object(&body)],
                )
                .ok()?
                .l()
                .ok()?;
            if out.is_null() {
                return None;
            }
            env.convert_byte_array(JByteArray::from(out)).ok()
        });
        match answer {
            Some(data) => parse_response(&data),
            None => Err(NetError::Network("The app's network failed".into())),
        }
    }

    fn get(&self, source: i64, key: &str) -> Option<String> {
        self.with(|env, host| {
            let key = env.new_string(key).ok()?;
            let out = env
                .call_method(
                    host,
                    "get",
                    "(JLjava/lang/String;)Ljava/lang/String;",
                    &[JValue::Long(source), JValue::Object(&key)],
                )
                .ok()?
                .l()
                .ok()?;
            if out.is_null() {
                return None;
            }
            env.get_string(&JString::from(out)).ok().map(String::from)
        })
    }

    fn set(&self, source: i64, key: &str, json: Option<&str>) {
        self.with(|env, host| {
            let key = env.new_string(key).ok()?;
            let value: JObject = match json {
                Some(j) => env.new_string(j).ok()?.into(),
                None => JObject::null(),
            };
            env.call_method(
                host,
                "set",
                "(JLjava/lang/String;Ljava/lang/String;)V",
                &[
                    JValue::Long(source),
                    JValue::Object(&key),
                    JValue::Object(&value),
                ],
            )
            .ok()?;
            Some(())
        });
    }

    fn log(&self, line: &str) {
        self.with(|env, host| {
            let line = env.new_string(line).ok()?;
            env.call_method(
                host,
                "log",
                "(Ljava/lang/String;)V",
                &[JValue::Object(&line)],
            )
            .ok()?;
            Some(())
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn frame(header: Json, body: &[u8]) -> Vec<u8> {
        let head = header.to_string().into_bytes();
        let mut out = (head.len() as u32).to_be_bytes().to_vec();
        out.extend(head);
        out.extend(body);
        out
    }

    #[test]
    fn reads_a_response() {
        let data = frame(
            json!({"status": 201, "url": "https://example.org/a", "headers": [["content-type", "text/plain"]],
                   "setCookie": ["a=b"]}),
            b"hello",
        );
        let r = parse_response(&data).unwrap();
        assert_eq!((r.status, r.url.as_str()), (201, "https://example.org/a"));
        assert_eq!(r.header("Content-Type"), Some("text/plain"));
        assert_eq!(r.set_cookie, ["a=b"]);
        assert_eq!(&r.body[..], b"hello");
    }

    #[test]
    fn reads_failures_as_net_errors() {
        let timeout = frame(json!({"error": {"kind": "timeout", "message": "t"}}), b"");
        assert_eq!(parse_response(&timeout).unwrap_err(), NetError::Timeout);
        let status = frame(
            json!({"error": {"kind": "status", "message": "m", "status": 404, "host": "example.org", "url": "u"}}),
            b"",
        );
        assert_eq!(
            parse_response(&status).unwrap_err(),
            NetError::Status {
                status: 404,
                host: "example.org".into(),
                url: "u".into()
            }
        );
        let other = frame(
            json!({"error": {"kind": "network", "message": "down"}}),
            b"",
        );
        assert_eq!(
            parse_response(&other).unwrap_err(),
            NetError::Network("down".into())
        );
        assert!(parse_response(b"xx").is_err());
    }

    #[test]
    fn writes_a_request() {
        let mut request = Request::get("https://example.org/x").header("A", "b");
        request.fetch = Some(FetchKind::Image);
        request.cookies = vec![("c".into(), "d".into())];
        let json = request_json(&request);
        assert_eq!(json["headers"], json!([["A", "b"]]));
        assert_eq!(json["fetch"], "image");
        assert_eq!(json["cookies"], json!([["c", "d"]]));
        assert_eq!(json["followRedirects"], true);
    }
}
