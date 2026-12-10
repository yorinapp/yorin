-- GRDB migration "v110-novels", exported from apps/ios MangaData by tools/export-schema. Do not edit.

CREATE TABLE novel(
    _id INTEGER NOT NULL PRIMARY KEY,
    source_id INTEGER NOT NULL,
    url TEXT NOT NULL,
    title TEXT NOT NULL,
    author TEXT,
    artist TEXT,
    description TEXT,
    genre TEXT,
    status INTEGER NOT NULL DEFAULT 0,
    cover_url TEXT,
    kind INTEGER NOT NULL DEFAULT 0,
    favorite INTEGER NOT NULL DEFAULT 0,
    date_added INTEGER NOT NULL DEFAULT 0,
    last_update INTEGER NOT NULL DEFAULT 0,
    initialized INTEGER NOT NULL DEFAULT 0,
    viewer_flags INTEGER NOT NULL DEFAULT 0,
    chapter_flags INTEGER NOT NULL DEFAULT 0,
    file_path TEXT,
    file_sha256 TEXT,
    UNIQUE(source_id, url)
);

CREATE INDEX novel_favorite_index ON novel(favorite) WHERE favorite = 1;

CREATE TABLE novel_chapter(
    _id INTEGER NOT NULL PRIMARY KEY,
    novel_id INTEGER NOT NULL REFERENCES novel(_id) ON DELETE CASCADE,
    url TEXT NOT NULL,
    name TEXT NOT NULL,
    number REAL NOT NULL DEFAULT -1,
    volume REAL NOT NULL DEFAULT -1,
    source_order INTEGER NOT NULL DEFAULT 0,
    date_upload INTEGER NOT NULL DEFAULT 0,
    date_fetch INTEGER NOT NULL DEFAULT 0,
    read INTEGER NOT NULL DEFAULT 0,
    bookmark INTEGER NOT NULL DEFAULT 0,
    locator TEXT,
    progress REAL NOT NULL DEFAULT 0,
    last_read INTEGER NOT NULL DEFAULT 0,
    downloaded INTEGER NOT NULL DEFAULT 0,
    UNIQUE(novel_id, url)
);

CREATE INDEX novel_chapter_read_index ON novel_chapter(novel_id, read);

CREATE INDEX novel_chapter_date_fetch_index ON novel_chapter(date_fetch);

CREATE TABLE novel_history(
    _id INTEGER NOT NULL PRIMARY KEY,
    chapter_id INTEGER NOT NULL UNIQUE REFERENCES novel_chapter(_id) ON DELETE CASCADE,
    last_read INTEGER NOT NULL DEFAULT 0,
    read_duration_ms INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX novel_history_last_read_index ON novel_history(last_read);

CREATE TABLE novel_category(
    _id INTEGER NOT NULL PRIMARY KEY,
    name TEXT NOT NULL,
    sort INTEGER NOT NULL DEFAULT 0,
    flags INTEGER NOT NULL DEFAULT 0,
    sync_uuid TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16))))
);

CREATE TABLE novel_categories(
    _id INTEGER NOT NULL PRIMARY KEY,
    novel_id INTEGER NOT NULL REFERENCES novel(_id) ON DELETE CASCADE,
    category_id INTEGER NOT NULL REFERENCES novel_category(_id) ON DELETE CASCADE,
    UNIQUE(novel_id, category_id)
);

CREATE INDEX novel_categories_category_index ON novel_categories(category_id);

CREATE TABLE novel_external_id(
    novel_id INTEGER NOT NULL REFERENCES novel(_id) ON DELETE CASCADE,
    provider TEXT NOT NULL,
    value TEXT NOT NULL,
    PRIMARY KEY(novel_id, provider)
);

CREATE INDEX novel_external_id_lookup_index ON novel_external_id(provider, value);

CREATE TABLE novel_track(
    _id INTEGER NOT NULL PRIMARY KEY,
    novel_id INTEGER NOT NULL REFERENCES novel(_id) ON DELETE CASCADE,
    tracker_id INTEGER NOT NULL,
    remote_id INTEGER NOT NULL DEFAULT 0,
    library_id INTEGER,
    title TEXT NOT NULL DEFAULT '',
    last_chapter_read REAL NOT NULL DEFAULT 0,
    total_chapters INTEGER NOT NULL DEFAULT 0,
    status INTEGER NOT NULL DEFAULT 0,
    score REAL NOT NULL DEFAULT 0,
    remote_url TEXT NOT NULL DEFAULT '',
    start_date INTEGER NOT NULL DEFAULT 0,
    finish_date INTEGER NOT NULL DEFAULT 0,
    private INTEGER NOT NULL DEFAULT 0,
    UNIQUE(novel_id, tracker_id) ON CONFLICT REPLACE
);

CREATE TABLE novel_source_repo(
    _id INTEGER NOT NULL PRIMARY KEY,
    url TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL DEFAULT '',
    kind TEXT NOT NULL DEFAULT 'lnreader',
    added_at INTEGER NOT NULL DEFAULT 0,
    position INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE novel_sync_changes(
    entity TEXT NOT NULL,
    key TEXT NOT NULL,
    field TEXT NOT NULL,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY(entity, key, field)
) WITHOUT ROWID;

CREATE TABLE novel_sync_position_devices(
    key TEXT NOT NULL PRIMARY KEY,
    device_id TEXT NOT NULL,
    device_name TEXT NOT NULL,
    updated_at INTEGER NOT NULL
) WITHOUT ROWID;

CREATE TRIGGER novel_sync_novel_insert AFTER INSERT ON novel FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND NEW.favorite = 1 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'favorite' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'favorite', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source_id || char(10) || NEW.url) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_favorite AFTER UPDATE OF favorite, date_added ON novel FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.favorite IS NOT NEW.favorite OR OLD.date_added IS NOT NEW.date_added) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'favorite' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'favorite', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source_id || char(10) || NEW.url) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_chapterFlags AFTER UPDATE OF chapter_flags ON novel FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.chapter_flags IS NOT NEW.chapter_flags) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'chapterFlags' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'chapterFlags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source_id || char(10) || NEW.url) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_viewerFlags AFTER UPDATE OF viewer_flags ON novel FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.viewer_flags IS NOT NEW.viewer_flags) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'viewerFlags' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'viewerFlags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (NEW.source_id || char(10) || NEW.url) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_categories_insert AFTER INSERT ON novel_categories FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'categories' AND key = (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'categories', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_categories_delete AFTER DELETE ON novel_categories FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'categories' AND key = (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = OLD.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'novel', k, 'categories', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = OLD.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_category_insert AFTER INSERT ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'name' AND key = NEW.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'name', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'order' AND key = NEW.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'order', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'flags' AND key = NEW.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'flags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_category_name AFTER UPDATE OF name ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.name IS NOT NEW.name) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'name' AND key = NEW.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'name', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_category_order AFTER UPDATE OF sort ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.sort IS NOT NEW.sort) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'order' AND key = NEW.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'order', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_category_flags AFTER UPDATE OF flags ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.flags IS NOT NEW.flags) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'flags' AND key = NEW.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'flags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT NEW.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_category_delete AFTER DELETE ON novel_category FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'deleted' AND key = OLD.sync_uuid AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'category', k, 'deleted', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT OLD.sync_uuid AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_chapter_insert AFTER INSERT ON novel_chapter FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (NEW.read = 1 OR NEW.bookmark = 1 OR NEW.locator IS NOT NULL) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'read' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND NEW.read = 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'read', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND NEW.read = 1;
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'bookmark' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND NEW.bookmark = 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'bookmark', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND NEW.bookmark = 1;
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'locator' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND NEW.locator IS NOT NULL;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'locator', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND NEW.locator IS NOT NULL;
END;

CREATE TRIGGER novel_sync_novel_chapter_read AFTER UPDATE OF read ON novel_chapter FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.read IS NOT NEW.read) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'read' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'read', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_chapter_bookmark AFTER UPDATE OF bookmark ON novel_chapter FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.bookmark IS NOT NEW.bookmark) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'bookmark' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'bookmark', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_chapter_locator AFTER UPDATE OF locator ON novel_chapter FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.locator IS NOT NEW.locator) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'locator' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'locator', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_history_delete AFTER DELETE ON novel_history FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'historyCleared' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || c.url FROM novel_chapter c JOIN novel n ON n._id = c.novel_id WHERE c._id = OLD.chapter_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'chapter', k, 'historyCleared', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || c.url FROM novel_chapter c JOIN novel n ON n._id = c.novel_id WHERE c._id = OLD.chapter_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_track_insert AFTER INSERT ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'link' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'link', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'status' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'status', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'score' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'score', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'progress' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'progress', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'dates' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'dates', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'deleted' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'deleted', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_track_link AFTER UPDATE OF remote_id, library_id, title, remote_url, total_chapters, private ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.remote_id IS NOT NEW.remote_id OR OLD.library_id IS NOT NEW.library_id OR OLD.title IS NOT NEW.title OR OLD.remote_url IS NOT NEW.remote_url OR OLD.total_chapters IS NOT NEW.total_chapters OR OLD.private IS NOT NEW.private) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'link' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'link', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_track_status AFTER UPDATE OF status ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.status IS NOT NEW.status) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'status' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'status', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_track_score AFTER UPDATE OF score ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.score IS NOT NEW.score) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'score' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'score', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_track_progress AFTER UPDATE OF last_chapter_read ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.last_chapter_read IS NOT NEW.last_chapter_read) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'progress' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'progress', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_novel_track_dates AFTER UPDATE OF start_date, finish_date ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 AND (OLD.start_date IS NOT NEW.start_date OR OLD.finish_date IS NOT NEW.finish_date) BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'dates' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'dates', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;

CREATE TRIGGER novel_sync_track_delete AFTER DELETE ON novel_track FOR EACH ROW WHEN (SELECT suppress FROM sync_flags WHERE id = 1) = 0 BEGIN
DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'deleted' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || OLD.tracker_id FROM novel n WHERE n._id = OLD.novel_id) AND 1;
INSERT INTO novel_sync_changes(entity, key, field, updated_at)
    SELECT 'track', k, 'deleted', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)) FROM (SELECT (SELECT n.source_id || char(10) || n.url || char(10) || OLD.tracker_id FROM novel n WHERE n._id = OLD.novel_id) AS k)
    WHERE k IS NOT NULL AND 1;
END;
