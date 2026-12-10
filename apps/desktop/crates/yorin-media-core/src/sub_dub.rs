//! Sub or dub for an anime title: how well a stream fits the choice (iOS `SubDubChoice.swift`, the streams part).

use crate::models::{MediaStream, StreamKind};

/// The stream's kind as the viewer would read it. Sources that don't tag their streams come out as `Sub` (the
/// host's default), so a label that says "dub" wins over `Sub` and `Unknown`; an explicit `Dub` or `Raw` stays.
pub fn effective_kind(stream: &MediaStream) -> StreamKind {
    match stream.kind {
        StreamKind::Dub | StreamKind::Raw => stream.kind,
        StreamKind::Sub | StreamKind::Unknown => {
            let text = label_text(stream);
            if !is_multi_audio(stream) && contains_word(&text, &["dub", "dubbed", "dubs"]) {
                return StreamKind::Dub;
            }
            if stream.kind == StreamKind::Unknown
                && contains_word(&text, &["sub", "subbed", "softsub", "hardsub", "subs"])
            {
                return StreamKind::Sub;
            }
            stream.kind
        }
    }
}

/// Streams that carry both the original and a dubbed audio track ("Dual audio", "Multi-Audio").
pub fn is_multi_audio(stream: &MediaStream) -> bool {
    let text = label_text(stream);
    [
        "dual audio",
        "dual-audio",
        "multi audio",
        "multi-audio",
        "dual aud",
        "multiaudio",
        "dualaudio",
    ]
    .iter()
    .any(|w| text.contains(w))
}

/// How well a stream fits `wanted`: 0 matches, 1 carries both audios, 2 can't tell, 3 is the other kind. Always 0
/// unless `wanted` is Sub or Dub.
pub fn match_rank(stream: &MediaStream, wanted: Option<StreamKind>) -> i64 {
    let Some(wanted @ (StreamKind::Sub | StreamKind::Dub)) = wanted else {
        return 0;
    };
    let kind = effective_kind(stream);
    if kind == wanted {
        0
    } else if is_multi_audio(stream) {
        1
    } else if kind == StreamKind::Unknown {
        2
    } else {
        3
    }
}

fn label_text(stream: &MediaStream) -> String {
    [stream.label.as_deref(), stream.quality.as_deref()]
        .into_iter()
        .flatten()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase()
}

/// Whole-word match, so "subway" or "dubai" don't count.
fn contains_word(text: &str, words: &[&str]) -> bool {
    text.split(|c: char| !c.is_alphabetic()).any(|t| words.contains(&t))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn stream(label: &str, kind: StreamKind) -> MediaStream {
        let mut s = MediaStream::new("https://a.example/v.m3u8");
        s.label = Some(label.to_string());
        s.kind = kind;
        s
    }

    #[test]
    fn kinds_from_labels() {
        assert_eq!(effective_kind(&stream("Server Dub", StreamKind::Sub)), StreamKind::Dub);
        assert_eq!(
            effective_kind(&stream("HD Subbed", StreamKind::Unknown)),
            StreamKind::Sub
        );
        assert_eq!(
            effective_kind(&stream("Dubai mirror", StreamKind::Unknown)),
            StreamKind::Unknown
        );
        assert_eq!(
            effective_kind(&stream("Dual Audio dub", StreamKind::Sub)),
            StreamKind::Sub
        );
        assert_eq!(effective_kind(&stream("Dub", StreamKind::Raw)), StreamKind::Raw);
    }

    #[test]
    fn ranks_against_the_choice() {
        let want = Some(StreamKind::Dub);
        assert_eq!(match_rank(&stream("A", StreamKind::Dub), want), 0);
        assert_eq!(match_rank(&stream("Multi-Audio", StreamKind::Sub), want), 1);
        assert_eq!(match_rank(&stream("X", StreamKind::Unknown), want), 2);
        assert_eq!(match_rank(&stream("A", StreamKind::Sub), want), 3);
        assert_eq!(match_rank(&stream("A", StreamKind::Sub), Some(StreamKind::Raw)), 0);
        assert_eq!(match_rank(&stream("A", StreamKind::Sub), None), 0);
    }
}
