//! The reader font the user imports (`novels.font` = `custom`): one TTF, OTF, WOFF or WOFF2 file kept in the app's
//! data folder, never in backups. The family name shown and used is `novels.customFontName`, taken from the file name.

use std::{fs, io, path::Path};

pub const MAX_FONT_BYTES: u64 = 20 * 1024 * 1024;
const EXTENSIONS: [&str; 4] = ["ttf", "otf", "woff", "woff2"];

/// What an import kept.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Imported {
    pub family: String,
    pub mime: &'static str,
}

fn mime_of(ext: &str) -> &'static str {
    match ext {
        "otf" => "font/otf",
        "woff" => "font/woff",
        "woff2" => "font/woff2",
        _ => "font/ttf",
    }
}

/// Whether the bytes start like the font format the extension names.
fn magic_ok(ext: &str, head: &[u8]) -> bool {
    match ext {
        "woff" => head.starts_with(b"wOFF"),
        "woff2" => head.starts_with(b"wOF2"),
        _ => head.starts_with(&[0, 1, 0, 0]) || head.starts_with(b"OTTO") || head.starts_with(b"true"),
    }
}

/// A family name from a file name: no extension, no characters that would break CSS, at most 100 characters.
pub fn family_of(file_name: &str) -> String {
    let stem = file_name.rsplit_once('.').map_or(file_name, |(s, _)| s);
    let cleaned: String = stem
        .chars()
        .filter(|c| !(*c <= '\u{1f}' || *c == '\u{7f}' || "\"'\\;{}<>".contains(*c)))
        .collect();
    let name: String = cleaned.trim().chars().take(100).collect();
    if name.is_empty() {
        "Custom font".into()
    } else {
        name
    }
}

/// Copies `src` into `dir` as the one custom font (replacing the previous one).
pub fn import(src: &Path, dir: &Path) -> io::Result<Imported> {
    let bad = |m: &str| io::Error::new(io::ErrorKind::InvalidData, m.to_string());
    let ext = src
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
        .filter(|e| EXTENSIONS.contains(&e.as_str()))
        .ok_or_else(|| bad("Pick a TTF, OTF, WOFF or WOFF2 font file."))?;
    let len = fs::metadata(src)?.len();
    if len == 0 || len > MAX_FONT_BYTES {
        return Err(bad("A font file must be under 20 MB."));
    }
    let bytes = fs::read(src)?;
    if !magic_ok(&ext, &bytes) {
        return Err(bad("That file is not a valid font."));
    }
    clear(dir)?;
    fs::create_dir_all(dir)?;
    fs::write(dir.join(format!("custom.{ext}")), &bytes)?;
    let family = family_of(src.file_name().and_then(|n| n.to_str()).unwrap_or_default());
    Ok(Imported {
        family,
        mime: mime_of(&ext),
    })
}

/// The imported font's type and bytes, if there is one.
pub fn load(dir: &Path) -> Option<(&'static str, Vec<u8>)> {
    EXTENSIONS.iter().find_map(|ext| {
        let bytes = fs::read(dir.join(format!("custom.{ext}"))).ok()?;
        Some((mime_of(ext), bytes))
    })
}

/// Removes the imported font.
pub fn clear(dir: &Path) -> io::Result<()> {
    for ext in EXTENSIONS {
        match fs::remove_file(dir.join(format!("custom.{ext}"))) {
            Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
            _ => {}
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp(name: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("yorin-font-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn imports_replaces_and_clears() {
        let root = tmp("a");
        let src = root.join("My \"Serif\".ttf");
        fs::write(&src, [0, 1, 0, 0, 9, 9]).unwrap();
        let dir = root.join("fonts");
        let got = import(&src, &dir).unwrap();
        assert_eq!(
            got,
            Imported {
                family: "My Serif".into(),
                mime: "font/ttf"
            }
        );
        assert_eq!(load(&dir).unwrap().1, vec![0, 1, 0, 0, 9, 9]);
        let w = root.join("Other.woff2");
        fs::write(&w, b"wOF2....").unwrap();
        assert_eq!(import(&w, &dir).unwrap().mime, "font/woff2");
        assert_eq!(load(&dir).unwrap().0, "font/woff2");
        clear(&dir).unwrap();
        assert!(load(&dir).is_none());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn refuses_other_files() {
        let root = tmp("b");
        let txt = root.join("a.txt");
        fs::write(&txt, "x").unwrap();
        assert!(import(&txt, &root.join("f")).is_err());
        let fake = root.join("b.ttf");
        fs::write(&fake, "not a font").unwrap();
        assert!(import(&fake, &root.join("f")).is_err());
        assert_eq!(family_of("..ttf"), ".");
        assert_eq!(family_of(".ttf"), "Custom font");
        let _ = fs::remove_dir_all(root);
    }
}
