//! Measures how small models translate comic lines with different prompts:
//! `cargo run -p yorin-llm --release --example bench -- <model id> <file.gguf> <target code> <a|b|c|d>...`
//! Prints one line per input and a summary (share of valid lines, ms per line).

use std::sync::atomic::AtomicBool;
use std::time::Instant;
use yorin_llm::runtime::{ChatOpts, Runtime};
use yorin_translate::small::{validate, Reject};

/// (line, may stay as it is)
const LINES: &[(&str, bool)] = &[
    ("Where do you think you're going?!", false),
    ("...", true),
    ("Sakura!", true),
    ("I won't let you hurt anyone else.", false),
    ("Huh?", false),
    ("What are you talking about?", false),
    ("Thank you, Master Tanaka.", false),
    ("Get out of my way!!", false),
    ("It can't be... He's still alive?", false),
    ("Wait!", false),
    ("I've been waiting for this day for ten years.", false),
    ("Haaaah!!", true),
    ("You're late again, Ren.", false),
    ("No way.", false),
    ("Stay behind me.", false),
    ("The seal is breaking! Everyone, run!", false),
    ("I'm sorry. I didn't mean to scare you.", false),
    ("So this is the power of the Dragon King...", false),
    ("Don't touch her!", false),
    ("Hmph. Whatever.", false),
    ("Are you hungry? I made some soup.", false),
    ("Level 99... impossible!", false),
    ("Let's go home.", false),
    ("Kill it!", false),
    ("Guild Master Hyun, the gate is open.", false),
];

fn few_shot(target: &str) -> Vec<(&'static str, &'static str)> {
    match target {
        "sr-Latn" => vec![
            ("Where are you going?", "Kuda ideš?"),
            ("I won't lose to you!", "Neću izgubiti od tebe!"),
            ("...Understood, Captain.", "...Razumem, kapetane."),
        ],
        _ => vec![
            ("Where are you going?", "Kamo ideš?"),
            ("I won't lose to you!", "Neću izgubiti od tebe!"),
            ("...Understood, Captain.", "...Razumijem, kapetane."),
        ],
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut model = yorin_llm::find(&args[1]).expect("model id");
    if let Some(c) = std::env::var("BENCH_CTX").ok().and_then(|v| v.parse().ok()) {
        model.context = c;
    }
    let path = std::path::PathBuf::from(&args[2]);
    let target = args[3].as_str();
    let tname = yorin_translate::languages::prompt_name(target).to_string();
    let rt = Runtime::new();
    let rp: f32 = std::env::var("BENCH_RP")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(0.0);
    let cancel = AtomicBool::new(false);
    // load once
    let _ = rt.chat(&model, &path, "Say hi.", "hi", &cancel);
    for strat in &args[4..] {
        let mut outs: Vec<String> = vec![String::new(); LINES.len()];
        let t = Instant::now();
        match strat.as_str() {
            "a" => {
                for (bi, chunk) in LINES.chunks(10).enumerate() {
                    let texts: Vec<String> = chunk.iter().map(|l| l.0.to_string()).collect();
                    let system = format!(
                        "{}\n- Every \"text\" you return must be written in {}, never in the original language.",
                        yorin_translate::system_prompt(yorin_translate::ContentKind::Manga, "en", target),
                        tname
                    );
                    let user = yorin_translate::user_message(&texts, &[]);
                    let o = ChatOpts {
                        greedy: true,
                        max_tokens: None,
                        repeat_penalty: rp,
                    };
                    let r = rt
                        .chat_turns(&model, &path, &[("system", &system), ("user", &user)], &o, &cancel)
                        .unwrap_or_default();
                    if let Ok(v) = yorin_translate::parse_llm_reply(&r, texts.len()) {
                        for (i, x) in v.into_iter().enumerate() {
                            outs[bi * 10 + i] = x;
                        }
                    } else if std::env::var_os("BENCH_RAW").is_some() {
                        eprintln!("unparsable batch {bi}: {r}");
                    }
                }
            }
            "b" | "d" | "e" | "g" | "p" => {
                let mut sys =
                    format!("You translate comic dialogue from English to {tname}. Reply with the translation only.");
                if strat == "e" || strat == "g" {
                    sys.push_str(" Write in the Latin alphabet only, never in Cyrillic.");
                }
                for (i, (line, _)) in LINES.iter().enumerate() {
                    let shots = few_shot(target);
                    let attempt = |few: bool, script: bool| -> String {
                        let mut sys = sys.clone();
                        if script {
                            sys.push_str(" Write in the Latin alphabet only, never in Cyrillic.");
                        }
                        let mut turns: Vec<(&str, &str)> = vec![("system", &sys)];
                        if few {
                            for (u, a) in &shots {
                                turns.push(("user", u));
                                turns.push(("assistant", a));
                            }
                        }
                        turns.push(("user", line));
                        let o = ChatOpts {
                            greedy: true,
                            max_tokens: Some(line.len() + 32),
                            repeat_penalty: rp,
                        };
                        rt.chat_turns(&model, &path, &turns, &o, &cancel).unwrap_or_default()
                    };
                    outs[i] = match strat.as_str() {
                        "b" => attempt(false, false),
                        "d" => attempt(true, false),
                        "e" => attempt(false, true),
                        "g" => attempt(true, true),
                        _ => {
                            let first = attempt(false, false);
                            if validate(line, &first, "en", target).is_ok() {
                                first
                            } else {
                                attempt(true, true)
                            }
                        }
                    };
                }
            }
            "c" => {
                let sys = format!(
                    "You translate comic dialogue from English to {tname}. The lines are numbered. Reply with the same numbered lines translated, one per line, and nothing else."
                );
                for (bi, chunk) in LINES.chunks(5).enumerate() {
                    let user: String = chunk
                        .iter()
                        .enumerate()
                        .map(|(i, l)| format!("{}. {}\n", i + 1, l.0))
                        .collect();
                    let chars: usize = chunk.iter().map(|l| l.0.len() + 8).sum();
                    let o = ChatOpts {
                        greedy: true,
                        max_tokens: Some(chars * 2 + 48),
                        repeat_penalty: rp,
                    };
                    let r = rt
                        .chat_turns(
                            &model,
                            &path,
                            &[("system", &sys), ("user", user.trim_end())],
                            &o,
                            &cancel,
                        )
                        .unwrap_or_default();
                    for l in r.lines() {
                        let l = l.trim();
                        if let Some((n, rest)) = l.split_once(". ") {
                            if let Ok(n) = n.parse::<usize>() {
                                if n >= 1 && n <= chunk.len() {
                                    outs[bi * 5 + n - 1] = rest.to_string();
                                }
                            }
                        }
                    }
                }
            }
            _ => panic!("strategy"),
        }
        let ms = t.elapsed().as_millis() as f64 / LINES.len() as f64;
        let mut ok = 0;
        for (i, (line, _keep)) in LINES.iter().enumerate() {
            let v = validate(line, &outs[i], "en", target);
            let tag = match &v {
                Ok(_) => {
                    ok += 1;
                    "ok".to_string()
                }
                Err(Reject::Empty) => "EMPTY".into(),
                Err(r) => r.code().to_uppercase(),
            };
            println!("[{strat}] {tag:16} {line}  =>  {}", outs[i].replace('\n', " / "));
        }
        println!(
            "SUMMARY rp={rp} model={} target={} strategy={strat} valid={ok}/{} ({:.0}%) ms_per_line={ms:.0}\n",
            model.id,
            target,
            LINES.len(),
            ok as f64 * 100.0 / LINES.len() as f64
        );
    }
}
