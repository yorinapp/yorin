//! Real check of the runtime: `cargo run -p yorin-llm --release --example translate -- <model id> <file.gguf>`
//! translates two subtitle lines English -> Serbian (Latin) with the engine's own prompt and prints the time.

use std::sync::atomic::AtomicBool;
use std::time::Instant;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let model = yorin_llm::find(&args[1]).expect("model id");
    let path = std::path::PathBuf::from(&args[2]);
    let system = yorin_translate::system_prompt(yorin_translate::ContentKind::Subtitles, "en", "sr-Latn");
    let texts = vec![
        "Good morning. Did you sleep well?".to_string(),
        "I'll meet you at the station at noon.".to_string(),
    ];
    let system = format!("{system}\n- Every \"text\" you return must be written in Serbian (Latin script), never in the original language.");
    let user = yorin_translate::user_message(&texts, &[]);
    let rt = yorin_llm::runtime::Runtime::new();
    let t = Instant::now();
    let out = rt.chat(&model, &path, &system, &user, &AtomicBool::new(false));
    println!("{out:?}\nload + translate: {:?}", t.elapsed());
    let t = Instant::now();
    let out = rt.chat(&model, &path, &system, &user, &AtomicBool::new(false));
    println!("{out:?}\nsecond run (loaded): {:?}", t.elapsed());
}
