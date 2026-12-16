//! "Import from Stremio" (`docs/stremio-import.md`): the pure rules, pinned by `contracts/fixtures/stremio-import`,
//! and Stremio's account API behind a trait. iOS `MediaCore/StremioImport` and Android's `StremioImportRules.kt` are
//! the references; keep the three in step.
//!
//! - [`rules`]: library items (`datastoreGet`), the preview's summary and the watermark.
//! - [`watched`]: Stremio's watched bitfield.
//! - [`merge`]: merging one imported title into Yorin; nothing is ever lost.
//! - [`addon_plan`]: which add-ons of the account to add.
//! - [`account`]: the link code, `getUser`, library and add-on reads, `logout`.

pub mod account;
pub mod addon_plan;
pub mod merge;
pub mod rules;
pub mod watched;

pub use account::{
    wait_for_key, AccountError, AccountHttp, FetchedItem, LinkCode, StremioAccountApi, StremioAccountClient, Transport,
};
pub use addon_plan::{addons, AddonPlan, AddonSkip, AddonToAdd, InstalledAddon, SkippedAddon};
pub use merge::{merge, Action, Imported, Local, LocalResume, Merge, Options};
pub use rules::{classify, watermark, Entry, Item, Kind, Resume, SkipReason, Summary, CINEMETA_ID};
pub use watched::{decode_watched, sort_videos, watched_count, Video};
