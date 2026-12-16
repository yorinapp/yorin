//! `contracts/fixtures/yorin-server`: every case of every file (iOS, Android and desktop pass the same ones).

use std::path::PathBuf;

use serde_json::Value;
use yorin_server_host::rules::*;

fn load(name: &str) -> Value {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../../contracts/fixtures/yorin-server")
        .join(name);
    serde_json::from_str(&std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))).unwrap()
}

fn s<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or_else(|| panic!("{k} in {v}"))
}

fn opt(v: &Value, k: &str) -> Option<String> {
    v.get(k).and_then(Value::as_str).map(String::from)
}

#[test]
fn pairing() {
    let f = load("pairing.json");
    for c in f["cases"].as_array().unwrap() {
        let name = s(c, "name");
        let e = &c["expect"];
        let got = parse_pairing(s(c, "input"));
        if let Some(code) = e.get("error").and_then(Value::as_str) {
            assert_eq!(got.err().map(PairingError::code), Some(code), "{name}");
            continue;
        }
        let a = got.unwrap_or_else(|err| panic!("{name}: {err:?}"));
        assert_eq!(a.base_url, s(e, "baseUrl"), "{name}");
        assert_eq!(a.token, opt(e, "token"), "{name}");
        assert_eq!(a.remote_id, opt(e, "remoteId"), "{name}");
        assert_eq!(server_id_key(&a.base_url), s(e, "serverIdKey"), "{name}");
        assert_eq!(a.server_id().to_string(), s(e, "serverId"), "{name}");
    }
    for c in f["tokens"].as_array().unwrap() {
        assert_eq!(token(s(c, "input")), opt(c, "expect"), "{}", s(c, "name"));
    }
}

#[test]
fn server_info() {
    let f = load("server-info.json");
    assert_eq!(f["supportedApiVersion"].as_u64().unwrap(), SUPPORTED_API_VERSION);
    for c in f["cases"].as_array().unwrap() {
        let name = s(c, "name");
        let e = &c["expect"];
        let got = parse_info(s(c, "body"));
        if s(e, "state") == "invalid" {
            assert!(got.is_none(), "{name}");
            continue;
        }
        let r = got.unwrap_or_else(|| panic!("{name}: invalid"));
        assert_eq!(r.needs_update(), s(e, "state") == "updateYorin", "{name}");
        assert_eq!(r.remote_id, opt(e, "remoteId"), "{name}");
        assert_eq!(r.name, s(e, "name"), "{name}");
        assert_eq!(r.version, opt(e, "version"), "{name}");
        assert_eq!(r.api_version, e["apiVersion"].as_u64().unwrap(), "{name}");
        let engines = e["engines"].as_array().unwrap();
        assert_eq!(r.engines.len(), engines.len(), "{name}");
        for (got, want) in r.engines.iter().zip(engines) {
            assert_eq!(got.id, s(want, "id"), "{name}");
            assert_eq!(got.status, s(want, "status"), "{name}");
            assert_eq!(got.usable(), want["usable"].as_bool().unwrap(), "{name}");
            assert_eq!(got.extensions, want["extensions"].as_u64(), "{name}");
            assert_eq!(got.version, opt(want, "version"), "{name}");
            assert_eq!(got.download_bytes, want["downloadBytes"].as_u64(), "{name}");
            assert_eq!(got.error, opt(want, "error"), "{name}");
            assert_eq!(got.message_key(), s(want, "messageKey"), "{name}");
        }
        if let Some(labels) = e.get("engineLabels").and_then(Value::as_array) {
            let want: Vec<&str> = labels.iter().map(|l| l.as_str().unwrap()).collect();
            assert_eq!(r.engine_labels(), want, "{name}");
        }
    }
}

#[test]
fn urls() {
    let f = load("urls.json");
    for c in f["cases"].as_array().unwrap() {
        let name = s(c, "name");
        let e = &c["expect"];
        let u = Urls::new(s(c, "baseUrl"), s(c, "token"));
        assert_eq!(u.base_url, s(e, "baseUrl"), "{name}");
        assert_eq!(server_id_key(&u.base_url), s(e, "serverIdKey"), "{name}");
        assert_eq!(u.server_id().to_string(), s(e, "serverId"), "{name}");
        assert_eq!(u.info(), s(e, "info"), "{name}");
        assert_eq!(u.bridge_status(), s(e, "bridgeStatus"), "{name}");
        assert_eq!(u.bridge_repos(), s(e, "bridgeRepos"), "{name}");
        assert_eq!(u.bridge_addons(), s(e, "bridgeAddons"), "{name}");
        assert_eq!(u.suwayomi_base(), s(e, "suwayomiBase"), "{name}");
        assert_eq!(u.suwayomi_graphql(), s(e, "suwayomiGraphql"), "{name}");
        assert_eq!(u.suwayomi_server_id_key(), s(e, "suwayomiServerIdKey"), "{name}");
        assert_eq!(u.suwayomi_server_id().to_string(), s(e, "suwayomiServerId"), "{name}");
        assert_eq!(u.mihon_call(), s(e, "mihonCall"), "{name}");
        for a in e["addons"].as_array().unwrap() {
            let n = s(a, "internalName");
            assert_eq!(u.manifest_url(n), s(a, "manifestUrl"), "{name} {n}");
            assert_eq!(u.addon_key(n), s(a, "addonKey"), "{name} {n}");
            // The token is never part of an id or a key.
            assert!(!u.addon_key(n).contains(s(c, "token")));
        }
    }
}

fn answer(v: &Value) -> Option<Answer> {
    if v.is_null() {
        return None;
    }
    if v.get("unreachable").and_then(Value::as_bool) == Some(true) {
        return Some(Answer::default());
    }
    Some(Answer {
        status: v["status"].as_u64().map(|n| n as u16),
        body: opt(v, "body").unwrap_or_default(),
    })
}

#[test]
fn connection() {
    let f = load("connection.json");
    for c in f["cases"].as_array().unwrap() {
        let name = s(c, "name");
        let e = &c["expect"];
        let saved = &c["saved"];
        let info = answer(&c["info"]).expect("info");
        let probe = answer(&c["probe"]);
        let st = state(
            opt(saved, "remoteId").as_deref(),
            saved["hasToken"].as_bool().unwrap(),
            &info,
            probe.as_ref(),
        );
        assert_eq!(st.code(), s(e, "state"), "{name}");
        assert_eq!(st.message_key(), s(e, "messageKey"), "{name}");
        assert_eq!(st.paused(), e["paused"].as_bool().unwrap(), "{name}");
        let read = parse_info(&info.body).filter(|r| !r.needs_update());
        let (probed, ready) = match (&read, st) {
            (Some(r), State::Connected) => (probe_engine(r).map(String::from), ready_engines(r)),
            (Some(r), _) => (
                // The probe engine is named even when the token turned out wrong.
                probe.as_ref().and(probe_engine(r)).map(String::from),
                vec![],
            ),
            _ => (None, vec![]),
        };
        assert_eq!(probed, opt(e, "probeEngine"), "{name}");
        let want: Vec<String> = e["readyEngines"]
            .as_array()
            .unwrap()
            .iter()
            .map(|x| x.as_str().unwrap().to_string())
            .collect();
        assert_eq!(ready, want, "{name}");
    }
}

#[test]
fn repo_links() {
    let f = load("repo-links.json");
    for c in f["links"].as_array().unwrap() {
        let name = s(c, "name");
        let (kind, url) = classify_link(s(c, "input"));
        assert_eq!(kind.code(), s(&c["expect"], "kind"), "{name}");
        assert_eq!(url, opt(&c["expect"], "repoUrl"), "{name}");
    }
    for c in f["bodies"].as_array().unwrap() {
        let name = s(c, "name");
        let list = opt(c, "pluginList");
        let (kind, url) = classify_body(s(c, "url"), s(c, "body"), list.as_deref());
        assert_eq!(kind.code(), s(&c["expect"], "kind"), "{name}");
        assert_eq!(url, opt(&c["expect"], "pluginListUrl"), "{name}");
    }
}

#[test]
fn the_apps_own_pairing_link_reads_back() {
    use yorin_server_host::pairing;
    let token = "WW9yaW5FeGFtcGxlVG9rZW4tbm90LWEtc2VjcmV0ISE";
    let link = pairing::link(
        "http://192.168.1.20:4610",
        token,
        "6f1c2d3e-0000-4000-8000-00000000a001",
    );
    let a = parse_pairing(&link).unwrap();
    assert_eq!(a.base_url, "http://192.168.1.20:4610");
    assert_eq!(a.token.as_deref(), Some(token));
    assert_eq!(a.remote_id.as_deref(), Some("6f1c2d3e-0000-4000-8000-00000000a001"));
}
