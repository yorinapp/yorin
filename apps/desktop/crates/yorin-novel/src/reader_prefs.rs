//! The novel reader's look as the desktop stores it (the `novels` group of `settings.json`) and as backups carry it
//! (`novels.*` keys). One normaliser that follows the shared reader's `normalizeSettings` (`shared/novel-reader/src/
//! settings.ts`); golden cases: `contracts/fixtures/novels/reader/settings-cases.json` (tested below). Keys, ranges
//! and defaults are in `docs/media-backup-format.md`. Desktop keeps `followSystem` on by default.

use serde_json::{json, Map, Number, Value};

/// The stored keys with their defaults (`followSystem` is on, as the desktop has always had it).
pub fn defaults() -> Map<String, Value> {
    let Value::Object(m) = json!({
        "font": "newsreader", "customFontName": "", "fontSize": 18, "fontWeight": 400, "lineSpacing": 1.6,
        "paragraphSpacing": 1.0, "paragraphIndent": 0.0, "letterSpacing": 0.0, "wordSpacing": 0.0,
        "align": "auto", "hyphenate": true,
        "marginH": 32, "marginV": 24, "maxWidth": 70, "columns": "auto", "mode": "paged", "pageTurn": "slide", "pageTurnSpeed": "normal",
        "showHeader": true, "showFooter": true,
        "theme": "paper", "customBg": "#FBF8F1", "customFg": "#1E1F55", "customLink": "#1E1F55", "dim": 0,
        "followSystem": true, "dayTheme": "paper", "nightTheme": "night",
        "images": "show", "publisherStyles": "on", "chapterTitle": true, "dropCap": "auto", "smartQuotes": "auto",
        "status": "percent", "clock": false, "battery": false, "header": true,
        "tapZones": "edges", "tapGrid": "prev,menu,next,prev,menu,next,prev,menu,next",
        "headerLeft": "chapterTitle", "headerCentre": "none", "headerRight": "none",
        "footerLeft": "pageChapter", "footerCentre": "pageBook", "footerRight": "timeLeftChapter", "invertTaps": false, "volumeKeys": false, "keepAwake": true,
        "autoScroll": 0, "autoPageSeconds": 30, "ttsRate": 1.0, "ttsVoice": ""
    }) else {
        unreachable!()
    };
    m
}

const STATUS_ITEMS: &[&str] = &[
    "none",
    "chapterTitle",
    "bookTitle",
    "pageChapter",
    "pageBook",
    "percentBook",
    "percentChapter",
    "timeLeftChapter",
    "timeLeftBook",
    "clock",
    "battery",
];
const TAP_ACTIONS: &[&str] = &["prev", "next", "menu", "bookmark", "none"];

/// Nine known tap actions, comma separated (an array of them is read too); anything else is `None`.
fn tap_grid(v: &Value) -> Option<String> {
    let parts: Vec<String> = match v {
        Value::String(s) => s.split(',').map(|x| x.trim().to_string()).collect(),
        Value::Array(a) => a.iter().map(|x| x.as_str().unwrap_or("").trim().to_string()).collect(),
        _ => return None,
    };
    (parts.len() == 9 && parts.iter().all(|p| TAP_ACTIONS.contains(&p.as_str()))).then(|| parts.join(","))
}

const THEMES: &[&str] = &["paper", "sepia", "night", "black", "custom"];

enum Kind {
    Str(&'static [&'static str]),
    /// Whole numbers, clamped.
    Int(f64, f64),
    /// Clamped and snapped to a step; whole steps are stored as integers.
    Num(f64, f64, f64),
    Bool,
    Hex,
}

const SPECS: &[(&str, Kind)] = &[
    (
        "font",
        Kind::Str(&["newsreader", "atkinson", "system-serif", "system-sans", "custom"]),
    ),
    ("fontSize", Kind::Int(12.0, 40.0)),
    ("fontWeight", Kind::Num(300.0, 700.0, 100.0)),
    ("lineSpacing", Kind::Num(1.0, 2.5, 0.05)),
    ("paragraphSpacing", Kind::Num(0.0, 2.0, 0.1)),
    ("paragraphIndent", Kind::Num(0.0, 3.0, 0.1)),
    ("letterSpacing", Kind::Num(-0.05, 0.2, 0.01)),
    ("wordSpacing", Kind::Num(0.0, 0.5, 0.01)),
    ("marginH", Kind::Int(0.0, 160.0)),
    ("marginV", Kind::Int(0.0, 120.0)),
    ("mode", Kind::Str(&["paged", "scroll"])),
    (
        "pageTurn",
        Kind::Str(&["none", "slide", "cover", "fade", "curl", "scroll"]),
    ),
    ("pageTurnSpeed", Kind::Str(&["fast", "normal", "slow"])),
    ("headerLeft", Kind::Str(STATUS_ITEMS)),
    ("headerCentre", Kind::Str(STATUS_ITEMS)),
    ("headerRight", Kind::Str(STATUS_ITEMS)),
    ("footerLeft", Kind::Str(STATUS_ITEMS)),
    ("footerCentre", Kind::Str(STATUS_ITEMS)),
    ("footerRight", Kind::Str(STATUS_ITEMS)),
    ("showHeader", Kind::Bool),
    ("showFooter", Kind::Bool),
    ("theme", Kind::Str(THEMES)),
    ("customBg", Kind::Hex),
    ("customFg", Kind::Hex),
    ("customLink", Kind::Hex),
    ("dim", Kind::Int(0.0, 60.0)),
    ("followSystem", Kind::Bool),
    ("dayTheme", Kind::Str(THEMES)),
    ("nightTheme", Kind::Str(THEMES)),
    ("images", Kind::Str(&["show", "hide"])),
    ("publisherStyles", Kind::Str(&["on", "off"])),
    ("chapterTitle", Kind::Bool),
    ("dropCap", Kind::Str(&["auto", "on", "off"])),
    ("smartQuotes", Kind::Str(&["auto", "on", "off"])),
    ("status", Kind::Str(&["none", "percent", "page", "timeLeft"])),
    ("clock", Kind::Bool),
    ("battery", Kind::Bool),
    ("header", Kind::Bool),
    ("tapZones", Kind::Str(&["edges", "sides", "bottom", "grid", "off"])),
    ("invertTaps", Kind::Bool),
    ("volumeKeys", Kind::Bool),
    ("keepAwake", Kind::Bool),
    ("autoScroll", Kind::Int(0.0, 10.0)),
    ("autoPageSeconds", Kind::Int(5.0, 120.0)),
    ("ttsRate", Kind::Num(0.5, 2.0, 0.05)),
];

/// Backup keys that are whole numbers (`sint64`); the other numbers are doubles.
pub fn is_int_key(key: &str) -> bool {
    key == "maxWidth" || key == "fontWeight" || SPECS.iter().any(|(k, kind)| *k == key && matches!(kind, Kind::Int(..)))
}

/// Half up (towards +infinity), as JavaScript's `Math.round`.
fn round(x: f64) -> f64 {
    (x + 0.5).floor()
}

fn snap(n: f64, step: f64) -> f64 {
    round(round(n / step) * step * 1000.0) / 1000.0
}

fn number(x: f64) -> Value {
    if x.fract() == 0.0 && x.abs() < 1e12 {
        Value::from(x as i64)
    } else {
        Number::from_f64(x).map_or(Value::Null, Value::Number)
    }
}

/// `#RGB` or `#RRGGBB` as `#RRGGBB` upper case.
pub fn normalize_hex(v: &Value) -> Option<String> {
    let s = v.as_str()?.trim();
    let d = s.strip_prefix('#')?;
    if !d.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    match d.len() {
        3 => Some(format!(
            "#{}",
            d.chars().flat_map(|c| [c, c]).collect::<String>().to_uppercase()
        )),
        6 => Some(format!("#{}", d.to_uppercase())),
        _ => None,
    }
}

fn plain_text(v: &Value, max: usize) -> Option<String> {
    let s = v.as_str()?;
    let kept: String = s
        .chars()
        .filter(|c| !(*c <= '\u{1f}' || *c == '\u{7f}' || "\"'\\;{}<>".contains(*c)))
        .collect();
    Some(kept.trim().chars().take(max).collect())
}

/// The stored settings after merging `input` (untrusted, partial: the stored keys, plus the old `justify` and
/// `margin`) over `prev`. Unknown keys, wrong types and unknown values keep the previous value.
pub fn normalize(prev: &Map<String, Value>, input: &Map<String, Value>) -> Map<String, Value> {
    let d = defaults();
    let old = |k: &str| prev.get(k).or_else(|| d.get(k)).cloned().unwrap_or(Value::Null);
    let mut out = Map::new();
    let num = |k: &str| input.get(k).and_then(Value::as_f64).filter(|n| n.is_finite());

    // Old keys first, so that new keys win.
    let mut margin_h = old("marginH");
    let mut margin_v = old("marginV");
    if let Some(m) = input.get("margin").and_then(Value::as_str) {
        if let Some(h) = match m {
            "s" => Some(16),
            "m" => Some(32),
            "l" => Some(56),
            _ => None,
        } {
            margin_h = json!(h);
            margin_v = json!(24);
        }
    }
    let prev_align = old("align");
    let mut align = prev_align.clone();
    if let Some(j) = input.get("justify").and_then(Value::as_bool) {
        align = json!(if j { "justify" } else { "start" });
    }
    if let Some(a) = input
        .get("align")
        .and_then(Value::as_str)
        .filter(|a| ["auto", "start", "justify"].contains(a))
    {
        align = json!(a);
    }
    let hyphenate_prev = if align == json!("justify") && prev_align != align {
        json!(true)
    } else {
        old("hyphenate")
    };

    for (key, kind) in SPECS {
        let key = *key;
        let base = match key {
            "marginH" => margin_h.clone(),
            "marginV" => margin_v.clone(),
            _ => old(key),
        };
        let given = input.get(key);
        let v = match kind {
            Kind::Str(all) => given
                .and_then(Value::as_str)
                .filter(|s| all.contains(s))
                .map_or(base, |s| json!(s)),
            Kind::Int(lo, hi) => num(key).map_or(base, |n| number(round(n.clamp(*lo, *hi)))),
            Kind::Num(lo, hi, step) => num(key).map_or(base, |n| number(snap(n.clamp(*lo, *hi), *step))),
            Kind::Bool => given.and_then(Value::as_bool).map_or(base, Value::Bool),
            Kind::Hex => given.and_then(normalize_hex).map_or(base, Value::from),
        };
        out.insert(key.to_string(), v);
    }

    out.insert(
        "tapGrid".into(),
        input
            .get("tapGrid")
            .and_then(tap_grid)
            .map_or(old("tapGrid"), Value::from),
    );
    out.insert("align".into(), align);
    out.insert(
        "hyphenate".into(),
        input
            .get("hyphenate")
            .and_then(Value::as_bool)
            .map_or(hyphenate_prev, Value::Bool),
    );
    out.insert(
        "customFontName".into(),
        input
            .get("customFontName")
            .and_then(|v| plain_text(v, 100))
            .map_or(old("customFontName"), Value::from),
    );
    out.insert(
        "maxWidth".into(),
        num("maxWidth").map_or(old("maxWidth"), |n| {
            if n <= 0.0 {
                json!(0)
            } else {
                number(round(n.clamp(40.0, 120.0)))
            }
        }),
    );
    let columns = match input.get("columns") {
        Some(Value::String(s)) if ["1", "2", "auto"].contains(&s.as_str()) => json!(s),
        Some(Value::Number(n)) if n.as_f64() == Some(1.0) => json!("1"),
        Some(Value::Number(n)) if n.as_f64() == Some(2.0) => json!("2"),
        _ => old("columns"),
    };
    out.insert("columns".into(), columns);
    out.insert(
        "ttsVoice".into(),
        input
            .get("ttsVoice")
            .and_then(Value::as_str)
            .map_or(old("ttsVoice"), |s| {
                json!(s
                    .chars()
                    .filter(|c| *c > '\u{1f}' && *c != '\u{7f}')
                    .take(200)
                    .collect::<String>())
            }),
    );
    // Keep the table order of `defaults()` for stable output.
    let mut ordered = Map::new();
    for k in d.keys() {
        if let Some(v) = out.remove(k) {
            ordered.insert(k.clone(), v);
        }
    }
    ordered
}

/// `novels.profiles` (a JSON string or the parsed array): at most 5 `{name, settings}`, names trimmed (control
/// characters dropped, at most 40 characters, unique ignoring case), each profile's settings normalised over the
/// plain defaults (`followSystem` off, as in the contract).
pub fn normalize_profiles(input: &Value) -> Vec<Value> {
    let parsed;
    let list = match input {
        Value::String(s) => match serde_json::from_str::<Value>(s) {
            Ok(v) => {
                parsed = v;
                &parsed
            }
            Err(_) => return vec![],
        },
        v => v,
    };
    let Some(items) = list.as_array() else {
        return vec![];
    };
    let mut base = defaults();
    base.insert("followSystem".into(), json!(false));
    let mut seen = Vec::<String>::new();
    let mut out = Vec::new();
    for item in items {
        if out.len() >= 5 {
            break;
        }
        let Some(name) = item.get("name").and_then(Value::as_str) else {
            continue;
        };
        let name: String = name.chars().filter(|c| *c > '\u{1f}' && *c != '\u{7f}').collect();
        let name: String = name.trim().chars().take(40).collect();
        if name.is_empty() || seen.contains(&name.to_lowercase()) {
            continue;
        }
        seen.push(name.to_lowercase());
        let given = item
            .get("settings")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        out.push(json!({ "name": name, "settings": normalize(&base, &given) }));
    }
    out
}

/// The whole `novels` group: the stored keys read from `raw` (old `justify` and `margin` included) and the profiles.
pub fn normalize_group(raw: &Value) -> Map<String, Value> {
    let empty = Map::new();
    let obj = raw.as_object().unwrap_or(&empty);
    let mut g = normalize(&defaults(), obj);
    let profiles = obj.get("profiles").map(normalize_profiles).unwrap_or_default();
    if !profiles.is_empty() {
        g.insert("profiles".into(), Value::Array(profiles));
    }
    g
}

/// The margin preset nearest to a side margin, for older builds that read only `novels.margin`.
pub fn margin_preset(margin_h: f64) -> &'static str {
    [("s", 16.0), ("m", 32.0), ("l", 56.0)]
        .iter()
        .min_by(|a, b| (a.1 - margin_h).abs().total_cmp(&(b.1 - margin_h).abs()))
        .map_or("m", |p| p.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    const FIXTURE: &str = include_str!("../../../../../contracts/fixtures/novels/reader/settings-cases.json");

    fn same(a: &Value, b: &Value) -> bool {
        match (a, b) {
            (Value::Number(x), Value::Number(y)) => (x.as_f64().unwrap() - y.as_f64().unwrap()).abs() < 1e-9,
            (Value::Object(x), Value::Object(y)) => {
                x.len() == y.len() && x.iter().all(|(k, v)| y.get(k).is_some_and(|w| same(v, w)))
            }
            (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(p, q)| same(p, q)),
            _ => a == b,
        }
    }

    fn fixture() -> Value {
        serde_json::from_str(FIXTURE).unwrap()
    }

    /// The contract's defaults, with the desktop's own `followSystem`.
    fn contract_defaults(fx: &Value) -> Map<String, Value> {
        let mut m = fx["defaults"].as_object().unwrap().clone();
        m.insert("followSystem".into(), json!(true));
        m
    }

    #[test]
    fn defaults_are_the_contracts() {
        let fx = fixture();
        assert!(same(&Value::Object(defaults()), &Value::Object(contract_defaults(&fx))));
    }

    #[test]
    fn the_settings_cases() {
        let fx = fixture();
        // The contract starts from followSystem false; the desktop's default differs only in that key.
        let mut base = defaults();
        base.insert("followSystem".into(), json!(false));
        for c in fx["cases"].as_array().unwrap() {
            let empty = Map::new();
            let prev = match c.get("prev").and_then(Value::as_object) {
                Some(p) => normalize(&base, p),
                None => base.clone(),
            };
            let out = normalize(&prev, c["input"].as_object().unwrap_or(&empty));
            let mut want = fx["defaults"].as_object().unwrap().clone();
            for (k, v) in c["expected"].as_object().unwrap() {
                want.insert(k.clone(), v.clone());
            }
            assert!(
                same(&Value::Object(out.clone()), &Value::Object(want)),
                "{}: got {out:?}",
                c["name"]
            );
        }
    }

    #[test]
    fn the_profile_cases() {
        let fx = fixture();
        for c in fx["profiles"]["cases"].as_array().unwrap() {
            let got = normalize_profiles(&c["input"]);
            let want: Vec<Value> = c["expected"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| {
                    let mut s = fx["defaults"].as_object().unwrap().clone();
                    for (k, v) in p["settings"].as_object().unwrap() {
                        s.insert(k.clone(), v.clone());
                    }
                    json!({ "name": p["name"], "settings": s })
                })
                .collect();
            assert!(
                same(&Value::Array(got.clone()), &Value::Array(want)),
                "{}: got {got:?}",
                c["name"]
            );
        }
    }

    #[test]
    fn old_stored_keys_are_read() {
        let g = normalize_group(&json!({ "theme": "sepia", "margin": "l", "justify": true, "fontSize": 20 }));
        assert_eq!(g["marginH"], json!(56));
        assert_eq!(g["align"], json!("justify"));
        assert_eq!(g["theme"], json!("sepia"));
        assert!(!g.contains_key("margin") && !g.contains_key("justify"));
    }

    #[test]
    fn presets() {
        assert_eq!(margin_preset(20.0), "s");
        assert_eq!(margin_preset(40.0), "m");
        assert_eq!(margin_preset(150.0), "l");
    }
}
