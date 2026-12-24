//! Real calls, run by hand: `cargo test -p yorin-translator --test live -- --ignored --nocapture`.
//! Online goes to Google's free endpoint with a small Japanese subtitle file and a Spanish book chapter.

use std::sync::Arc;
use std::time::Instant;

use yorin_translate::{ContentKind, Format, SubtitleFile};
use yorin_translator::{Config, Engine, Mode, NetTransport, Request};

const SRT: &str = "1\n00:00:01,000 --> 00:00:03,500\n<i>おはようございます。</i>\n\n2\n00:00:04,000 --> 00:00:06,000\n{\\an8}昨日の夜、星が湖に落ちた。\n\n3\n00:00:06,500 --> 00:00:09,000\n<font color=\"#ffcc00\">君</font>はどこへ行くの?\nまた明日ね。\n\n4\n00:00:10,000 --> 00:00:12,000\n♪\n\n5\n00:00:12,500 --> 00:00:15,000\n俺は&amp;諦めない。絶対に!\n";

const CHAPTER: [&str; 4] = [
    "<p>Había una vez un <em>faro</em> al borde del mar, donde vivía un anciano con su perro.</p>",
    "<p>Cada noche encendía la luz y miraba las <b>estrellas</b>.</p>",
    "<p>—¿Vendrás mañana? —preguntó el niño.</p>",
    "<p>&nbsp;</p>",
];

fn online() -> Config {
    Config {
        mode: Mode::Online,
        provider: String::new(),
        model: String::new(),
        base_url: String::new(),
        key: String::new(),
        device_model: String::new(),
    }
}

#[tokio::test]
#[ignore]
async fn google_subtitles_and_book() {
    let engine = Engine::new(Arc::new(NetTransport::new().unwrap()), None, None);
    let file = SubtitleFile::parse(SRT, Format::Srt);
    let cues = file.cues();
    assert_eq!(cues.len(), 5);
    let t = Instant::now();
    let out = engine
        .translate(
            &online(),
            &Request {
                kind: ContentKind::Subtitles,
                format: Format::Srt,
                source: "auto".into(),
                target: "en".into(),
                texts: cues.clone(),
                fresh: false,
            },
        )
        .await;
    println!("subtitles in {:?}, detected {:?}", t.elapsed(), out.detected);
    assert!(out.complete(), "{:?}", out.error);
    let texts: Vec<String> = out.results.iter().map(|r| r.clone().unwrap()).collect();
    let written = file.write(&texts);
    println!("{written}");
    assert_eq!(out.detected.as_deref(), Some("ja"));
    assert_eq!(written.matches("-->").count(), 5, "timings kept");
    assert!(written.contains("00:00:06,500 --> 00:00:09,000"));
    assert!(
        texts[0].starts_with("<i>") && texts[0].ends_with("</i>"),
        "{}",
        texts[0]
    );
    assert!(texts[1].starts_with("{\\an8}"));
    assert!(texts[2].contains('\n'), "line break kept: {:?}", texts[2]);
    assert_eq!(texts[3], "♪");
    assert!(!texts[1].contains('星'), "translated: {}", texts[1]);

    let t = Instant::now();
    let book = engine
        .translate(
            &online(),
            &Request {
                kind: ContentKind::Book,
                format: Format::Html,
                source: "es".into(),
                target: "en".into(),
                texts: CHAPTER.iter().map(|s| s.to_string()).collect(),
                fresh: false,
            },
        )
        .await;
    println!("book in {:?}", t.elapsed());
    assert!(book.complete(), "{:?}", book.error);
    for r in &book.results {
        println!("{}", r.as_ref().unwrap());
    }
    let r0 = book.results[0].as_ref().unwrap();
    assert!(
        r0.starts_with("<p>") && r0.ends_with("</p>") && r0.contains("lighthouse"),
        "{r0}"
    );
    assert_eq!(book.results[3].as_deref(), Some("<p>&nbsp;</p>"));
}

/// A page read by the real OCR (`YORIN_MANGA_LINES`: `{width, height, lines: [{x,y,w,h,text,confidence}]}`) is
/// translated and lettered over Google's free endpoint; the balloons go to `YORIN_MANGA_OUT` as JSON.
#[tokio::test]
#[ignore]
async fn google_manga_page() {
    use yorin_translate::ReadingMode;
    use yorin_translator::page::{translate_page, Case, PageLine, PageOptions};
    let (Ok(input), Ok(out)) = (std::env::var("YORIN_MANGA_LINES"), std::env::var("YORIN_MANGA_OUT")) else {
        eprintln!("set YORIN_MANGA_LINES and YORIN_MANGA_OUT");
        return;
    };
    let v: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(input).unwrap()).unwrap();
    let f = |l: &serde_json::Value, k: &str| l[k].as_f64().unwrap();
    let lines: Vec<PageLine> = v["lines"]
        .as_array()
        .unwrap()
        .iter()
        .map(|l| PageLine {
            x: f(l, "x"),
            y: f(l, "y"),
            w: f(l, "w"),
            h: f(l, "h"),
            text: l["text"].as_str().unwrap().to_string(),
            confidence: f(l, "confidence"),
            group: 0,
            region: None,
        })
        .collect();
    let opts = PageOptions {
        mode: ReadingMode::Manga,
        min_confidence: 0.5,
        case: Case::Auto,
        width: v["width"].as_f64().unwrap(),
        height: v["height"].as_f64().unwrap(),
        source: "auto".into(),
        target: "en".into(),
        fresh: false,
    };
    let engine = Engine::new(Arc::new(NetTransport::new().unwrap()), None, None);
    let t = Instant::now();
    let page = translate_page(&engine, &online(), &lines, &opts).await;
    println!("page in {:?}, error {:?}", t.elapsed(), page.error);
    assert!(page.error.is_none(), "{:?}", page.error);
    let balloons: Vec<serde_json::Value> = page
        .balloons
        .iter()
        .map(|b| {
            println!("{} | {} -> {:?} ({}px {:?})", b.id, b.text, b.translated, b.font_size, b.lines);
            serde_json::json!({
                "id": b.id, "x": b.x, "y": b.y, "w": b.w, "h": b.h, "cover": {"x": b.cover.0, "y": b.cover.1, "w": b.cover.2, "h": b.cover.3}, "vertical": b.vertical, "text": b.text,
                "translated": b.translated, "fontSize": b.font_size, "lines": b.lines, "overflow": b.overflow, "rtl": b.rtl,
            })
        })
        .collect();
    std::fs::write(out, serde_json::to_string(&balloons).unwrap()).unwrap();
}
