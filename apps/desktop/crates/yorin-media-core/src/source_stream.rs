//! A media source's `getVideoSources` answer (mediaApi 1) as [`MediaStream`]s.

use serde::Deserialize;
use serde_json::Value;

use crate::{MediaStream, SkipSegment, StreamContainer, StreamKind, SubtitleRef};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SourceStream {
    url: String,
    #[serde(default)]
    quality: Option<String>,
    #[serde(default)]
    container: Option<String>,
    #[serde(default)]
    headers: std::collections::BTreeMap<String, String>,
    #[serde(default)]
    kind: Option<String>,
    #[serde(default)]
    audio_lang: Option<String>,
    #[serde(default)]
    label: Option<String>,
    #[serde(default)]
    subtitles: Vec<Value>,
    #[serde(default)]
    skips: Vec<Value>,
}

fn text(v: &Value, key: &str) -> Option<String> {
    match v.get(key)? {
        Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_string()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

impl SourceStream {
    fn into_stream(self) -> MediaStream {
        let mut s = MediaStream::new(self.url);
        if let Some(c) = self.container.as_deref() {
            let parsed = StreamContainer::parse(c);
            if parsed != StreamContainer::Unknown {
                s.container = parsed;
            }
        }
        s.quality = self.quality;
        s.headers = self.headers;
        s.kind = StreamKind::parse(self.kind.as_deref());
        s.audio_lang = self.audio_lang;
        s.label = self.label;
        s.subtitles = self
            .subtitles
            .iter()
            .filter_map(|t| {
                let url = text(t, "url")?;
                let mut r = SubtitleRef::new(
                    url,
                    text(t, "label")
                        .or_else(|| text(t, "lang"))
                        .unwrap_or_else(|| "Subtitles".into()),
                    text(t, "lang"),
                );
                r.format = text(t, "format");
                r.is_default = t.get("default").and_then(Value::as_bool);
                Some(r)
            })
            .collect();
        s.skips = self
            .skips
            .iter()
            .filter_map(|k| {
                let kind = crate::skip::classify(&text(k, "type")?)?;
                let start = k.get("start").and_then(Value::as_f64)?;
                let end = k.get("end").and_then(Value::as_f64)?;
                Some(SkipSegment::new(kind, (start * 1000.0) as i64, (end * 1000.0) as i64))
            })
            .collect();
        s
    }
}

/// The streams of an answer; entries that aren't streams are left out.
pub fn parse(value: &Value) -> Vec<MediaStream> {
    value
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|s| SourceStream::deserialize(s).ok())
        .map(SourceStream::into_stream)
        .collect()
}
