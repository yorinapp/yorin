//! Stremio's watched bitfield: `anchorId:anchorLength:base64(zlib(bytes))`, bits least significant first, read
//! against the series' video list in Stremio's order.

use std::io::Read;

use base64::{engine::general_purpose::STANDARD, Engine};
use flate2::read::ZlibDecoder;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Video {
    pub id: String,
    pub season: Option<i64>,
    pub episode: Option<i64>,
    /// An ISO date-time; compared as text.
    pub released: Option<String>,
}

/// Stremio's order: season, episode, released. A video without both a season and an episode number sorts before
/// all that have them, then one without a release date first. Stable.
pub fn sort_videos(videos: &[Video]) -> Vec<Video> {
    let mut sorted = videos.to_vec();
    sorted.sort_by_key(|v| {
        (
            if v.episode.is_some() { v.season } else { None },
            if v.season.is_some() { v.episode } else { None },
            v.released.clone(),
        )
    });
    sorted
}

fn inflate(encoded: &str) -> Option<Vec<u8>> {
    let mut text = encoded.to_string();
    while !text.len().is_multiple_of(4) {
        text.push('=');
    }
    let data = STANDARD.decode(text).ok()?;
    if data.len() <= 2 {
        return None;
    }
    let mut out = vec![];
    ZlibDecoder::new(&data[..]).read_to_end(&mut out).ok()?;
    Some(out)
}

/// The watched ids of `videos`, in sorted order; empty when the anchor isn't in the list, `None` when the field is
/// malformed (the item's episodes stay unwatched, the import goes on).
pub fn decode_watched(field: &str, videos: &[Video]) -> Option<Vec<String>> {
    let parts: Vec<&str> = field.split(':').collect();
    if parts.len() < 3 {
        return None;
    }
    let length_text = parts[parts.len() - 2];
    if length_text.is_empty() || !length_text.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let anchor_length: i64 = length_text.parse().ok()?;
    let anchor = parts[..parts.len() - 2].join(":");
    let bytes = inflate(parts[parts.len() - 1])?;
    let ids: Vec<String> = sort_videos(videos).into_iter().map(|v| v.id).collect();
    let anchor_index = match ids.iter().position(|i| *i == anchor) {
        Some(i) if anchor_length != 0 => i as i64,
        _ => return Some(vec![]),
    };
    let offset = anchor_length - anchor_index - 1;
    Some(
        ids.into_iter()
            .enumerate()
            .filter(|(index, _)| {
                let bit = *index as i64 + offset;
                bit >= 0 && (bit as usize) < bytes.len() * 8 && (bytes[bit as usize / 8] >> (bit % 8)) & 1 == 1
            })
            .map(|(_, id)| id)
            .collect(),
    )
}

/// How many episodes a field marks (its set bits), without a video list; `None` when malformed. The preview uses
/// it, since it would otherwise need every show's episode list.
pub fn watched_count(field: &str) -> Option<usize> {
    let parts: Vec<&str> = field.split(':').collect();
    if parts.len() < 3 {
        return None;
    }
    let bytes = inflate(parts[parts.len() - 1])?;
    Some(bytes.iter().map(|b| b.count_ones() as usize).sum())
}
