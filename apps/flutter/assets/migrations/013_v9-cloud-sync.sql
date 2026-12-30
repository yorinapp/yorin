-- GRDB migration "v9-cloud-sync", exported from apps/ios MangaData by tools/export-schema. Do not edit.

CREATE TABLE cloud_sync_rows(
    tbl TEXT NOT NULL,
    key TEXT NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted INTEGER NOT NULL DEFAULT 0,
    kind TEXT,
    data TEXT NOT NULL DEFAULT '{}',
    pending INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(tbl, key)
) WITHOUT ROWID;

CREATE INDEX cloud_sync_rows_pending ON cloud_sync_rows(pending) WHERE pending = 1;

CREATE TABLE cloud_sync_category_tombstones(
    kind TEXT NOT NULL,
    name TEXT NOT NULL,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY(kind, name)
) WITHOUT ROWID;

CREATE TRIGGER cloud_categories_delete AFTER DELETE ON categories FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
    INSERT INTO cloud_sync_category_tombstones(kind, name, updated_at) VALUES ('manga', OLD.name, COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)))
    ON CONFLICT(kind, name) DO UPDATE SET updated_at = excluded.updated_at;
END;

CREATE TRIGGER cloud_categories_rename AFTER UPDATE OF name ON categories FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND OLD.name IS NOT NEW.name BEGIN
    INSERT INTO cloud_sync_category_tombstones(kind, name, updated_at) VALUES ('manga', OLD.name, COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)))
    ON CONFLICT(kind, name) DO UPDATE SET updated_at = excluded.updated_at;
END;

CREATE TRIGGER cloud_media_category_delete AFTER DELETE ON media_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
    INSERT INTO cloud_sync_category_tombstones(kind, name, updated_at) VALUES ('anime', OLD.name, COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)))
    ON CONFLICT(kind, name) DO UPDATE SET updated_at = excluded.updated_at;
END;

CREATE TRIGGER cloud_media_category_rename AFTER UPDATE OF name ON media_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND OLD.name IS NOT NEW.name BEGIN
    INSERT INTO cloud_sync_category_tombstones(kind, name, updated_at) VALUES ('anime', OLD.name, COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)))
    ON CONFLICT(kind, name) DO UPDATE SET updated_at = excluded.updated_at;
END;
