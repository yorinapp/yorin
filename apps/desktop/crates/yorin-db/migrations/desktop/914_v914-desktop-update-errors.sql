-- The titles that could not be updated in the last library update, per update scope (manga with its novels, anime,
-- movies & TV), so the "Update errors" screen survives a restart. Cleared when the next update of that scope starts.
-- No foreign keys: the row is a snapshot (title, cover and source name as they were when it failed).
CREATE TABLE desktop_update_error(
  scope TEXT NOT NULL,
  library TEXT NOT NULL,
  item_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  cover_url TEXT,
  source_name TEXT NOT NULL DEFAULT '',
  reason TEXT NOT NULL,
  message TEXT NOT NULL DEFAULT '',
  at INTEGER NOT NULL,
  PRIMARY KEY(scope, library, item_id)
) WITHOUT ROWID;
-- When the last update of a scope finished (the screen's "Last update …").
CREATE TABLE desktop_update_run(
  scope TEXT NOT NULL PRIMARY KEY,
  finished_at INTEGER NOT NULL
) WITHOUT ROWID;
