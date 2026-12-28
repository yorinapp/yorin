//! Which file of a cached torrent plays (`docs/streaming-reliability.md`, "TorBox file pick"; fixture
//! `torbox/pick.json`): the add-on's file name (exact path, path ignoring case, name, name with `&` as `and`, name
//! without extension), else the episode (largest match). A file name or episode that matches nothing gives `None`,
//! so the caller fails over. Else `fileIdx` when it names a video (TorBox numbers files in the torrent's order), else
//! the largest video.

use yorin_torrent::select::{episode_of, is_video};

use crate::api::TbFile;

fn base_name(path: &str) -> &str {
    path.rsplit(['/', '\\']).next().unwrap_or(path)
}

fn stem(path: &str) -> &str {
    let name = base_name(path);
    name.rsplit_once('.').map_or(name, |(stem, _)| stem)
}

/// The absolute episode in an anime-style name ("Show - 02 [1080p].mkv", "Show S2 - 03v2.mkv"): " - ", 1–4 digits,
/// an optional `v<digit>`, then the end or a character that is not a letter or digit.
pub fn anime_episode(path: &str) -> Option<u32> {
    let name = base_name(path).to_lowercase();
    let b = name.as_bytes();
    let digit = |i: usize| b.get(i).is_some_and(u8::is_ascii_digit);
    let alnum = |i: usize| b.get(i).is_some_and(|c| c.is_ascii_digit() || c.is_ascii_lowercase());
    let mut i = 0;
    while i + 3 <= b.len() {
        if &b[i..i + 3] != b" - " {
            i += 1;
            continue;
        }
        let start = i + 3;
        let mut end = start;
        while digit(end) {
            end += 1;
        }
        if (1..=4).contains(&(end - start)) {
            let mut after = end;
            if b.get(after) == Some(&b'v') && digit(after + 1) {
                after += 2;
            }
            if after == b.len() || !alnum(after) {
                return name[start..end].parse().ok();
            }
        }
        i += 1;
    }
    None
}

/// The season a path names outside an episode tag: a token `s2` / `s02`, or `season 2`, anywhere in the path.
pub fn season_marker(path: &str) -> Option<u32> {
    let lower = path.to_lowercase();
    let tokens: Vec<&str> = lower
        .split(|c: char| !(c.is_ascii_lowercase() || c.is_ascii_digit()))
        .filter(|t| !t.is_empty())
        .collect();
    let digits = |t: &str| (1..=2).contains(&t.len()) && t.bytes().all(|c| c.is_ascii_digit());
    for (i, token) in tokens.iter().enumerate() {
        if let Some(rest) = token.strip_prefix('s') {
            if digits(rest) {
                return rest.parse().ok();
            }
        }
        if *token == "season" {
            if let Some(next) = tokens.get(i + 1).filter(|n| digits(n)) {
                return next.parse().ok();
            }
        }
    }
    None
}

/// Whether a file is that episode: its `S01E02` / `1x02` tag, else an anime-style number whose season marker (when
/// the path has one) agrees.
pub fn is_episode(path: &str, season: u32, number: u32) -> bool {
    if let Some(tagged) = episode_of(path) {
        return tagged == (season, number);
    }
    anime_episode(path) == Some(number) && season_marker(path).is_none_or(|s| s == season)
}

/// The TorBox file id to play, or `None` (no video, or a file name / episode that matches nothing).
pub fn pick_file(
    files: &[TbFile],
    file_idx: Option<i64>,
    filename: Option<&str>,
    episode: Option<(u32, u32)>,
) -> Option<u64> {
    let videos: Vec<&TbFile> = files.iter().filter(|f| is_video(&f.name)).collect();
    let hint = filename.map(str::trim).unwrap_or("");
    if !hint.is_empty() {
        let hint_lower = hint.to_lowercase();
        let hint_name = base_name(hint).to_lowercase();
        let hint_stem = stem(hint).to_lowercase();
        let and = |s: &str| s.replace('&', "and");
        let rules: [&dyn Fn(&TbFile) -> bool; 5] = [
            &|f| f.name == hint,
            &|f| f.name.to_lowercase() == hint_lower,
            &|f| base_name(&f.name).to_lowercase() == hint_name,
            &|f| and(&base_name(&f.name).to_lowercase()) == and(&hint_name),
            &|f| {
                let file_stem = stem(&f.name).to_lowercase();
                file_stem == hint_name || file_stem == hint_stem
            },
        ];
        for rule in rules {
            if let Some(f) = videos.iter().find(|f| rule(f)) {
                return Some(f.id);
            }
        }
    }
    // Largest; ties keep the first.
    let largest = |list: Vec<&TbFile>| {
        list.into_iter()
            .fold(None, |best: Option<&TbFile>, f| match best {
                Some(b) if b.size >= f.size => Some(b),
                _ => Some(f),
            })
            .map(|f| f.id)
    };
    if let Some((season, number)) = episode {
        let matching: Vec<&TbFile> = videos
            .iter()
            .copied()
            .filter(|f| is_episode(&f.name, season, number))
            .collect();
        if let Some(id) = largest(matching) {
            return Some(id);
        }
    }
    if !hint.is_empty() || episode.is_some() {
        return None;
    }
    if let Some(idx) = file_idx.and_then(|i| u64::try_from(i).ok()) {
        if let Some(f) = videos.iter().find(|f| f.id == idx) {
            return Some(f.id);
        }
    }
    largest(videos)
}
