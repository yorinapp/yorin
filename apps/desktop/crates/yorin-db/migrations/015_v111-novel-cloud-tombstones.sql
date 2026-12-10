-- GRDB migration "v111-novel-cloud-tombstones", exported from apps/ios MangaData by tools/export-schema. Do not edit.

CREATE TRIGGER cloud_novel_category_delete AFTER DELETE ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
    INSERT INTO cloud_sync_category_tombstones(kind, name, updated_at) VALUES ('novel', OLD.name, COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)))
    ON CONFLICT(kind, name) DO UPDATE SET updated_at = excluded.updated_at;
END;

CREATE TRIGGER cloud_novel_category_rename AFTER UPDATE OF name ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND OLD.name IS NOT NEW.name BEGIN
    INSERT INTO cloud_sync_category_tombstones(kind, name, updated_at) VALUES ('novel', OLD.name, COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)))
    ON CONFLICT(kind, name) DO UPDATE SET updated_at = excluded.updated_at;
END;
