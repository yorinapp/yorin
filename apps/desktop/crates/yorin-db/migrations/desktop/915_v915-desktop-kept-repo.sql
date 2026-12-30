-- Backup repos of kinds desktop doesn't run (a Kotatsu parsers file, a Shosetsu repository, a kind from a newer app),
-- kept as the backup gave them and written back in later backups (docs/media-backup-format.md, "ShioriExtras").
-- Never shown, fetched or run.
CREATE TABLE desktop_kept_repo(
    url TEXT NOT NULL PRIMARY KEY,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    added_at INTEGER NOT NULL
);
