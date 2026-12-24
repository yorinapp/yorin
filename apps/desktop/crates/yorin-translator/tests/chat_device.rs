//! A local chat model as the on-device engine: one plain request per line, a failed line is asked once more with
//! examples, and a line that still fails stays as it was.

use std::sync::{Arc, Mutex};

use yorin_translate::{ContentKind, Format};
use yorin_translator::{BoxFuture, Call, Config, DeviceEngine, Engine, FailureCode, Mode, Reply, Request, Transport};

struct NoNet;
impl Transport for NoNet {
    fn send(&self, _call: Call) -> BoxFuture<'_, Result<Reply, String>> {
        Box::pin(async { Err("no network".to_string()) })
    }
}

type Turns = Vec<(String, String)>;

struct Fake {
    /// Answers in order; the last one repeats.
    replies: Mutex<Vec<String>>,
    seen: Mutex<Vec<(String, Turns)>>,
}

impl Fake {
    fn new(replies: &[&str]) -> Arc<Self> {
        Arc::new(Self {
            replies: Mutex::new(replies.iter().map(|s| (*s).to_string()).collect()),
            seen: Mutex::new(vec![]),
        })
    }
}

impl DeviceEngine for Fake {
    fn translate(
        &self,
        _e: &str,
        _s: &str,
        _t: &str,
        _texts: Vec<String>,
    ) -> BoxFuture<'_, Result<Vec<String>, String>> {
        Box::pin(async { Err("not a translator".to_string()) })
    }
    fn is_chat(&self, engine: &str) -> bool {
        engine == "gemma-3-1b"
    }
    fn chat(&self, engine: &str, turns: Turns) -> BoxFuture<'_, Result<String, String>> {
        self.seen.lock().unwrap().push((engine.into(), turns));
        let mut q = self.replies.lock().unwrap();
        let r = if q.len() > 1 { q.remove(0) } else { q[0].clone() };
        Box::pin(async move { Ok(r) })
    }
}

fn cfg() -> Config {
    Config {
        mode: Mode::Device,
        provider: String::new(),
        model: String::new(),
        base_url: String::new(),
        key: String::new(),
        device_model: "gemma-3-1b".into(),
    }
}

fn req(texts: &[&str]) -> Request {
    Request {
        kind: ContentKind::Manga,
        format: Format::Plain,
        source: "en".into(),
        target: "sr-Latn".into(),
        texts: texts.iter().map(|s| (*s).to_string()).collect(),
        fresh: false,
    }
}

fn engine(fake: &Arc<Fake>) -> Engine {
    Engine::new(Arc::new(NoNet), None, Some(fake.clone()))
}

#[tokio::test]
async fn every_line_is_its_own_plain_request() {
    let fake = Fake::new(&["Dobro jutro.", "Kako si?"]);
    let out = engine(&fake)
        .translate(&cfg(), &req(&["Good morning.", "How are you?"]))
        .await;
    assert!(out.error.is_none(), "{:?}", out.error);
    assert_eq!(out.results, vec![Some("Dobro jutro.".into()), Some("Kako si?".into())]);
    let seen = fake.seen.lock().unwrap();
    assert_eq!(seen.len(), 2);
    assert_eq!(seen[0].0, "gemma-3-1b");
    assert_eq!(
        seen[0].1,
        vec![
            (
                "system".to_string(),
                "You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only."
                    .to_string()
            ),
            ("user".to_string(), "Good morning.".to_string()),
        ]
    );
    assert_eq!(seen[1].1[1].1, "How are you?");
}

#[tokio::test]
async fn lines_without_letters_are_not_sent() {
    let fake = Fake::new(&["Čekaj!"]);
    let out = engine(&fake).translate(&cfg(), &req(&["...", "Wait!", "?!"])).await;
    assert_eq!(
        out.results,
        vec![Some("...".into()), Some("Čekaj!".into()), Some("?!".into())]
    );
    assert_eq!(fake.seen.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn a_failed_line_is_asked_again_with_examples() {
    // First a copy of the original, then a good answer.
    let fake = Fake::new(&["Where are you going now?", "Kuda sada ideš?"]);
    let out = engine(&fake)
        .translate(&cfg(), &req(&["Where are you going now?"]))
        .await;
    assert_eq!(out.results, vec![Some("Kuda sada ideš?".into())]);
    let seen = fake.seen.lock().unwrap();
    assert_eq!(seen.len(), 2);
    assert_eq!(seen[0].1.len(), 2);
    assert_eq!(seen[1].1.len(), 8, "system, three example pairs, the line");
    assert!(seen[1].1[0]
        .1
        .ends_with("Write in the Latin alphabet only, never in Cyrillic."));
    assert_eq!(seen[1].1[1], ("user".to_string(), "Where are you going?".to_string()));
}

#[tokio::test]
async fn a_line_that_fails_twice_stays_as_it_was_and_the_batch_goes_on() {
    let fake = Fake::new(&["Sure! Here you go.", "", "Čekaj!"]);
    let out = engine(&fake)
        .translate(&cfg(), &req(&["How could you?!", "Wait!"]))
        .await;
    // "Sure! Here you go." is English, the retry is empty: the first line stays; the second is translated.
    assert!(out.error.is_none(), "{:?}", out.error);
    assert_eq!(out.results, vec![Some("How could you?!".into()), Some("Čekaj!".into())]);
}

#[tokio::test]
async fn a_cyrillic_answer_is_the_last_resort_in_latin() {
    let fake = Fake::new(&["Чекај!"]);
    let out = engine(&fake).translate(&cfg(), &req(&["Wait!"])).await;
    assert_eq!(out.results, vec![Some("Čekaj!".into())]);
    assert_eq!(fake.seen.lock().unwrap().len(), 2);
}

#[tokio::test]
async fn a_chat_error_fails_the_batch() {
    struct Broken;
    impl DeviceEngine for Broken {
        fn translate(&self, _: &str, _: &str, _: &str, _: Vec<String>) -> BoxFuture<'_, Result<Vec<String>, String>> {
            Box::pin(async { Err("no".to_string()) })
        }
        fn is_chat(&self, _: &str) -> bool {
            true
        }
        fn chat(&self, _: &str, _: Turns) -> BoxFuture<'_, Result<String, String>> {
            Box::pin(async { Err("The model failed".to_string()) })
        }
    }
    let mut e = Engine::new(Arc::new(NoNet), None, Some(Arc::new(Broken)));
    e.retry_delay = std::time::Duration::from_millis(1);
    let out = e.translate(&cfg(), &req(&["Hello there"])).await;
    assert_eq!(out.results, vec![None]);
    assert_eq!(out.error.unwrap().code, FailureCode::Device);
}

#[tokio::test]
async fn other_device_ids_still_use_the_translator() {
    let fake = Fake::new(&[""]);
    let mut c = cfg();
    c.device_model = String::new();
    let out = engine(&fake).translate(&c, &req(&["Hello"])).await;
    assert_eq!(out.error.unwrap().code, FailureCode::Device);
    assert!(fake.seen.lock().unwrap().is_empty());
}
