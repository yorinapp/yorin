//! Merging one imported title into Yorin (Behaviour 5): a title in the library stays where it is, watched in either
//! app is watched, the resume point is the one watched most recently, nothing is un-watched or removed, and a later
//! import only looks at items changed since the last one.

use std::collections::BTreeSet;

use super::rules::Resume;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalResume {
    pub video_id: String,
    pub position_ms: i64,
    pub duration_ms: Option<i64>,
    pub last_watched: Option<i64>,
}

/// A title as Yorin has it; `in_library` is the favourite flag.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Local {
    pub in_library: bool,
    pub categories: Vec<String>,
    pub watched: bool,
    pub watched_video_ids: BTreeSet<String>,
    pub resume: Option<LocalResume>,
}

/// A mapped entry with its episodes decoded.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Imported {
    pub in_library: bool,
    pub watched: Option<bool>,
    pub watched_video_ids: BTreeSet<String>,
    pub resume: Option<Resume>,
    pub last_watched: Option<i64>,
    pub mtime: i64,
}

/// The preview's Library and Watch progress switches.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Options {
    pub library: bool,
    pub progress: bool,
}

impl Default for Options {
    fn default() -> Self {
        Self {
            library: true,
            progress: true,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Action {
    Added,
    Updated,
    AlreadyThere,
    NotChanged,
    NothingToImport,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Merge {
    pub action: Action,
    pub result: Option<Local>,
}

pub fn merge(local: Option<&Local>, imported: &Imported, last_import_mtime: Option<i64>, options: Options) -> Merge {
    if last_import_mtime.is_some_and(|last| imported.mtime <= last) {
        return Merge {
            action: Action::NotChanged,
            result: local.cloned(),
        };
    }
    let in_library = options.library && imported.in_library;
    let watched = options.progress && imported.watched == Some(true);
    let ids: BTreeSet<String> = if options.progress {
        imported.watched_video_ids.clone()
    } else {
        BTreeSet::new()
    };
    let resume = options
        .progress
        .then(|| {
            imported.resume.as_ref().map(|r| LocalResume {
                video_id: r.video_id.clone(),
                position_ms: r.position_ms,
                duration_ms: r.duration_ms,
                last_watched: imported.last_watched,
            })
        })
        .flatten();
    let Some(local) = local else {
        if !in_library && !watched && ids.is_empty() && resume.is_none() {
            return Merge {
                action: Action::NothingToImport,
                result: None,
            };
        }
        return Merge {
            action: Action::Added,
            result: Some(Local {
                in_library,
                categories: vec![],
                watched,
                watched_video_ids: ids,
                resume,
            }),
        };
    };
    let newer = match (&resume, &local.resume) {
        (Some(_), None) => true,
        (Some(r), Some(l)) => r
            .last_watched
            .is_some_and(|stamp| stamp > l.last_watched.unwrap_or(i64::MIN)),
        _ => false,
    };
    let mut result = local.clone();
    result.in_library = local.in_library || in_library;
    result.watched = local.watched || watched;
    result.watched_video_ids = local.watched_video_ids.union(&ids).cloned().collect();
    if newer {
        result.resume = resume;
    }
    Merge {
        action: if result == *local {
            Action::AlreadyThere
        } else {
            Action::Updated
        },
        result: Some(result),
    }
}
