-- GRDB migration "v113-library-pins", exported from apps/ios MangaData by tools/export-schema. Do not edit.

ALTER TABLE mangas ADD COLUMN pinned_at INTEGER NOT NULL DEFAULT 0;

ALTER TABLE media ADD COLUMN pinned_at INTEGER NOT NULL DEFAULT 0;

ALTER TABLE novel ADD COLUMN pinned_at INTEGER NOT NULL DEFAULT 0;

ALTER TABLE media_category ADD COLUMN section TEXT;

CREATE TRIGGER sync_mangas_pinned AFTER UPDATE OF pinned_at ON mangas FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.pinned_at IS NOT NEW.pinned_at) BEGIN
DELETE FROM sync_changes WHERE entity = 'manga' AND field = 'pinned' AND key = (NEW.source || char(10) || NEW.url) AND 1;
INSERT INTO sync_changes(entity, key, field, updated_at)
    SELECT 'manga', k, 'pinned', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source || char(10) || NEW.url) AS k) WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER media_sync_media_pinned AFTER UPDATE OF pinned_at ON media FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.pinned_at IS NOT NEW.pinned_at) BEGIN
DELETE FROM media_sync_changes WHERE entity = 'media' AND field = 'pinned' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
INSERT INTO media_sync_changes(entity, key, field, updated_at)
    SELECT 'media', k, 'pinned', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source_id || char(10) || NEW.url) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_pinned AFTER UPDATE OF pinned_at ON novel FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.pinned_at IS NOT NEW.pinned_at) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'pinned' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'pinned', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source_id || char(10) || NEW.url) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER media_sync_media_category_section AFTER UPDATE OF section ON media_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.section IS NOT NEW.section) BEGIN
DELETE FROM media_sync_changes WHERE entity = 'category' AND field = 'section' AND key = NEW.sync_uuid AND 1;
INSERT INTO media_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'section', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER library_unpin_mangas AFTER UPDATE OF favorite ON mangas FOR EACH ROW
WHEN NEW.favorite = 0 AND NEW.pinned_at <> 0 BEGIN
    UPDATE mangas SET pinned_at = 0 WHERE _id = NEW._id;
END;

CREATE TRIGGER library_unpin_media AFTER UPDATE OF favorite ON media FOR EACH ROW
WHEN NEW.favorite = 0 AND NEW.pinned_at <> 0 BEGIN
    UPDATE media SET pinned_at = 0 WHERE _id = NEW._id;
END;

CREATE TRIGGER library_unpin_novel AFTER UPDATE OF favorite ON novel FOR EACH ROW
WHEN NEW.favorite = 0 AND NEW.pinned_at <> 0 BEGIN
    UPDATE novel SET pinned_at = 0 WHERE _id = NEW._id;
END;
