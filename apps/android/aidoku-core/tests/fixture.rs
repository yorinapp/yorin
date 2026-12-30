//! Runs the shared Aidoku fixture (`contracts/fixtures/sources/aidoku/`): an example package written for the tests
//! (WAT, no third-party source) and the results every app must get from it, through the same JSON calls Kotlin makes.
//! `YORIN_WRITE_FIXTURE=1 cargo test --test fixture` rebuilds `example.aix` from the module below.

use std::{
    collections::HashMap,
    io::Write,
    path::PathBuf,
    sync::{Arc, Mutex},
};

use serde_json::{json, Value};
use yorin_aidoku::{
    models::{Chapter, Manga},
    postcard::Writer,
};
use yorin_aidoku_jni::service::{parse_list, Host, Service};

fn fixture_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../contracts/fixtures/sources/aidoku")
}

#[derive(Default)]
struct FakeHost {
    log: Mutex<Vec<String>>,
    store: Mutex<HashMap<(i64, String), String>>,
    fetched: Mutex<Vec<String>>,
}

impl Host for FakeHost {
    fn fetch(
        &self,
        request: yorin_net::Request,
    ) -> Result<yorin_net::Response, yorin_net::NetError> {
        self.fetched.lock().unwrap().push(request.url.clone());
        Ok(yorin_net::Response {
            status: 200,
            url: request.url.clone(),
            headers: vec![("content-type".into(), "text/plain".into())],
            set_cookie: vec![],
            body: format!("body of {}", request.url).into_bytes().into(),
        })
    }

    fn get(&self, source: i64, key: &str) -> Option<String> {
        self.store
            .lock()
            .unwrap()
            .get(&(source, key.to_string()))
            .cloned()
    }

    fn set(&self, source: i64, key: &str, json: Option<&str>) {
        let mut store = self.store.lock().unwrap();
        match json {
            Some(j) => store.insert((source, key.to_string()), j.to_string()),
            None => store.remove(&(source, key.to_string())),
        };
    }

    fn log(&self, line: &str) {
        self.log.lock().unwrap().push(line.to_string());
    }
}

fn wat_string(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("\\{b:02x}")).collect()
}

/// A result buffer: `[len][cap][postcard]`.
fn result(postcard: &[u8]) -> Vec<u8> {
    let len = (postcard.len() + 8) as i32;
    let mut out = len.to_le_bytes().to_vec();
    out.extend(len.to_le_bytes());
    out.extend_from_slice(postcard);
    out
}

fn module() -> Vec<u8> {
    let html = b"<html><body><p>Hi <span>there</span> you</p></body></html>";
    let listings = result(&[
        1, 3, b'p', b'o', b'p', 7, b'P', b'o', b'p', b'u', b'l', b'a', b'r', 0,
    ]);
    // One title on the page, and another page after it.
    let search_page = result(&Writer::encode(|w| {
        w.varint(1);
        Manga {
            cover: Some("https://example.org/cover.png".into()),
            authors: Some(vec!["An Author".into()]),
            tags: Some(vec!["Action".into(), "Drama".into()]),
            status: 1,
            ..Manga::new("m1", "Example Title")
        }
        .encode(w);
        w.bool(true);
    }));
    let update = result(&Writer::encode(|w| {
        Manga {
            description: Some("About the example.".into()),
            status: 2,
            chapters: Some(vec![
                Chapter {
                    title: Some("Second".into()),
                    chapter_number: Some(2.0),
                    date_uploaded: Some(1_700_000_100),
                    scanlators: Some(vec!["Group".into()]),
                    ..Chapter::new("c2")
                },
                Chapter {
                    title: Some("First".into()),
                    volume_number: Some(1.0),
                    chapter_number: Some(1.5),
                    date_uploaded: Some(1_700_000_000),
                    ..Chapter::new("c1")
                },
            ]),
            ..Manga::new("m1", "Example Title")
        }
        .encode(w);
    }));
    // Two pages: an image URL, and one with a context.
    let pages = result(&Writer::encode(|w| {
        w.varint(2);
        w.varint(0);
        w.string("https://example.org/p1.png");
        w.varint(0);
        w.varint(0);
        w.bool(false);
        w.varint(0);
        w.varint(0);
        w.string("https://example.org/p2.png");
        w.optional(
            Some(&std::collections::BTreeMap::from([(
                "k".to_string(),
                "v".to_string(),
            )])),
            |w, m| w.map(m),
        );
        w.varint(0);
        w.bool(false);
        w.varint(0);
    }));
    let url = b"https://example.invalid/data";
    let wat = format!(
        r#"(module
  (import "env" "print" (func $print (param i32 i32)))
  (import "std" "buffer_len" (func $buffer_len (param i32) (result i32)))
  (import "std" "read_buffer" (func $read_buffer (param i32 i32 i32) (result i32)))
  (import "html" "parse" (func $parse (param i32 i32 i32 i32) (result i32)))
  (import "html" "select_first" (func $select_first (param i32 i32 i32) (result i32)))
  (import "html" "text" (func $text (param i32) (result i32)))
  (import "html" "remove" (func $remove (param i32) (result i32)))
  (import "net" "init" (func $init (param i32) (result i32)))
  (import "net" "set_url" (func $set_url (param i32 i32 i32) (result i32)))
  (import "net" "send" (func $send (param i32) (result i32)))
  (import "net" "data_len" (func $data_len (param i32) (result i32)))
  (import "net" "read_data" (func $read_data (param i32 i32 i32) (result i32)))
  (import "defaults" "get" (func $get (param i32 i32) (result i32)))
  (import "made_up" "thing" (func $made_up (result i32)))
  (memory (export "memory") 1)
  (data (i32.const 100) "{html}")
  (data (i32.const 400) "p")
  (data (i32.const 404) "span")
  (data (i32.const 410) "body")
  (data (i32.const 420) "{url}")
  (data (i32.const 500) "greeting")
  (data (i32.const 1024) "{listings}")
  (data (i32.const 2048) "{search}")
  (data (i32.const 3072) "{update}")
  (data (i32.const 4096) "{pages}")
  (func $print_rid (param $rid i32)
    (local $len i32)
    (local.set $len (call $buffer_len (local.get $rid)))
    (drop (call $read_buffer (local.get $rid) (i32.const 8192) (local.get $len)))
    (call $print (i32.const 8192) (local.get $len)))
  (func (export "start"))
  (func (export "free_result") (param i32))
  (func (export "get_listings") (result i32) (i32.const 1024))
  (func (export "get_manga_list") (param i32 i32) (result i32) (i32.const -2))
  (func (export "get_search_manga_list") (param $q i32) (param $page i32) (param $f i32) (result i32)
    (local $doc i32)
    (local $req i32)
    (local $len i32)
    (call $print_rid (local.get $q))
    (local.set $doc (call $parse (i32.const 100) (i32.const {html_len}) (i32.const 0) (i32.const 0)))
    (call $print_rid (call $text (call $select_first (local.get $doc) (i32.const 400) (i32.const 1))))
    (drop (call $remove (call $select_first (local.get $doc) (i32.const 404) (i32.const 4))))
    (call $print_rid (call $text (call $select_first (local.get $doc) (i32.const 410) (i32.const 4))))
    (local.set $req (call $init (i32.const 0)))
    (drop (call $set_url (local.get $req) (i32.const 420) (i32.const {url_len})))
    (drop (call $send (local.get $req)))
    (local.set $len (call $data_len (local.get $req)))
    (drop (call $read_data (local.get $req) (i32.const 8192) (local.get $len)))
    (call $print (i32.const 8192) (local.get $len))
    (call $print_rid (call $get (i32.const 500) (i32.const 8)))
    (if (i32.ne (call $made_up) (i32.const -1)) (then unreachable))
    (i32.const 2048))
  (func (export "get_manga_update") (param i32 i32 i32) (result i32) (i32.const 3072))
  (func (export "get_page_list") (param i32 i32) (result i32) (i32.const 4096))
)"#,
        html = wat_string(html),
        html_len = html.len(),
        url = wat_string(url),
        url_len = url.len(),
        listings = wat_string(&listings),
        search = wat_string(&search_page),
        update = wat_string(&update),
        pages = wat_string(&pages),
    );
    wat::parse_str(wat).expect("valid WAT")
}

fn package() -> Vec<u8> {
    let mut buf = std::io::Cursor::new(Vec::new());
    {
        let mut zip = zip::ZipWriter::new(&mut buf);
        let options = zip::write::SimpleFileOptions::default();
        zip.start_file("Payload/source.json", options).unwrap();
        zip.write_all(
            br#"{"info":{"id":"en.example","name":"Example Source","version":3,"url":"https://example.invalid","languages":["en"],"contentRating":0},
                "listings":[{"id":"Latest"}]}"#,
        )
        .unwrap();
        zip.start_file("Payload/main.wasm", options).unwrap();
        zip.write_all(&module()).unwrap();
        zip.start_file("Payload/settings.json", options).unwrap();
        zip.write_all(br#"[{"type":"text","key":"greeting","title":"Greeting","default":"hello from defaults"}]"#)
            .unwrap();
        zip.start_file("Payload/filters.json", options).unwrap();
        zip.write_all(br#"[{"type":"text","title":"Author"}]"#)
            .unwrap();
        zip.finish().unwrap();
    }
    buf.into_inner()
}

/// Writes `example.aix` and a first `expected.json` from what the engine answers; the answers are reviewed by hand
/// before they are committed (they are what iOS and desktop must also give).
#[test]
fn rebuilds_the_fixture_package() {
    if std::env::var("YORIN_WRITE_FIXTURE").is_err() {
        return;
    }
    let dir = fixture_dir();
    let aix = package();
    std::fs::write(dir.join("example.aix"), &aix).unwrap();
    let host = Arc::new(FakeHost::default());
    let service = Service::new(host.clone()).unwrap();
    let info = service.open(&aix, None).unwrap();
    let id = info["id"].as_i64().unwrap();
    let call = |method: &str, args: Value| service.call(id, method, &args).unwrap();
    let update = call(
        "update",
        json!({"manga": {"url": "m1", "title": "Example Title"}, "details": true, "chapters": true}),
    );
    let chapter_url = update["chapters"][0]["url"].as_str().unwrap().to_string();
    let expected = json!({
        "info": info,
        "dynamicSettings": service.probe(id).unwrap(),
        "search": call("search", json!({"page": 1, "query": "  one piece ", "filters": null})),
        "filters": call("filters", json!({})),
        "update": update,
        "pages": call("pages", json!({"url": chapter_url, "name": "Second", "number": 2})),
        "latestError": service.call(id, "latest", &json!({"page": 1})).unwrap_err(),
        "settings": call("settings", json!({})),
        "printed": host.log.lock().unwrap().iter().map(|l| l.trim_start_matches("[Example Source] ").to_string()).collect::<Vec<_>>(),
        "list": parse_list(&std::fs::read(dir.join("list.json")).unwrap(), "https://example.invalid/repo/index.min.json").unwrap(),
    });
    std::fs::write(
        dir.join("expected.json"),
        serde_json::to_string_pretty(&expected).unwrap() + "\n",
    )
    .unwrap();
}

#[test]
fn the_example_package_gives_the_expected_results() {
    let dir = fixture_dir();
    let aix = std::fs::read(dir.join("example.aix")).expect("example.aix");
    let expected: Value =
        serde_json::from_slice(&std::fs::read(dir.join("expected.json")).unwrap()).unwrap();
    let host = Arc::new(FakeHost::default());
    let service = Service::new(host.clone()).unwrap();

    let info = service.open(&aix, None).unwrap();
    assert_eq!(info, expected["info"]);
    let id = info["id"].as_i64().unwrap();
    assert_eq!(service.probe(id).unwrap(), expected["dynamicSettings"]);

    let call = |method: &str, args: Value| service.call(id, method, &args).unwrap();
    assert_eq!(
        call(
            "search",
            json!({"page": 1, "query": "  one piece ", "filters": null})
        ),
        expected["search"]
    );
    assert_eq!(call("filters", json!({})), expected["filters"]);
    assert_eq!(
        call(
            "update",
            json!({"manga": {"url": "m1", "title": "Example Title"}, "details": true, "chapters": true})
        ),
        expected["update"]
    );
    let chapter_url = expected["update"]["chapters"][0]["url"].as_str().unwrap();
    assert_eq!(
        call(
            "pages",
            json!({"url": chapter_url, "name": "Second", "number": 2})
        ),
        expected["pages"]
    );
    // Latest is not offered by this source.
    let latest = service.call(id, "latest", &json!({"page": 1})).unwrap_err();
    assert_eq!(latest, expected["latestError"].as_str().unwrap());
    // Settings round trip through the host's store.
    assert_eq!(call("settings", json!({})), expected["settings"]);
    call("setSetting", json!({"key": "greeting", "value": "changed"}));
    assert_eq!(call("settings", json!({}))[0]["value"], "changed");
    assert_eq!(host.get(id, "greeting").as_deref(), Some("\"changed\""));
    // Images: a plain request, through the host's network.
    let image = service.image(id, "", "https://example.org/p1.png").unwrap();
    assert_eq!(image, b"body of https://example.org/p1.png");

    let log = host.log.lock().unwrap().clone();
    let printed: Vec<&str> = log
        .iter()
        .map(|l| l.trim_start_matches("[Example Source] "))
        .collect();
    for line in expected["printed"].as_array().unwrap() {
        assert!(
            printed.contains(&line.as_str().unwrap()),
            "{line} not in {printed:?}"
        );
    }
    assert!(printed
        .iter()
        .any(|l| l.contains("Unsupported host function made_up.thing")));
    assert!(host
        .fetched
        .lock()
        .unwrap()
        .contains(&"https://example.invalid/data".to_string()));
    service.close(id);
    assert!(service.call(id, "filters", &json!({})).is_err());
}

#[test]
fn lists_resolve_their_paths() {
    let dir = fixture_dir();
    let list = std::fs::read(dir.join("list.json")).unwrap();
    let expected: Value =
        serde_json::from_slice(&std::fs::read(dir.join("expected.json")).unwrap()).unwrap();
    assert_eq!(
        parse_list(&list, "https://example.invalid/repo/index.min.json").unwrap(),
        expected["list"]
    );
    let legacy = parse_list(
        br#"[{"id":"en.old","file":"en.old.aix"}]"#,
        "https://example.invalid/x",
    )
    .unwrap_err();
    assert!(legacy.contains("old versions of Aidoku"));
}
