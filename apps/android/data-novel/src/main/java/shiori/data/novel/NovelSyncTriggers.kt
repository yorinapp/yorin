package shiori.data.novel

/** The twin of iOS `NovelSyncSchema`'s triggers (NovelSchema.swift), generated from it; applied by [NovelDatabaseSchema]. */
internal val NOVEL_SYNC_TRIGGERS: List<String> = listOf(
    """
CREATE TRIGGER novel_sync_novel_insert AFTER INSERT ON novel FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND NEW.favorite = 1 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'favorite' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'novel', (NEW.source_id || char(10) || NEW.url), 'favorite', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (NEW.source_id || char(10) || NEW.url) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_favorite AFTER UPDATE OF favorite, date_added ON novel FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.favorite IS NOT NEW.favorite OR OLD.date_added IS NOT NEW.date_added) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'favorite' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'novel', (NEW.source_id || char(10) || NEW.url), 'favorite', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (NEW.source_id || char(10) || NEW.url) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_chapterFlags AFTER UPDATE OF chapter_flags ON novel FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.chapter_flags IS NOT NEW.chapter_flags) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'chapterFlags' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'novel', (NEW.source_id || char(10) || NEW.url), 'chapterFlags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (NEW.source_id || char(10) || NEW.url) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_viewerFlags AFTER UPDATE OF viewer_flags ON novel FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.viewer_flags IS NOT NEW.viewer_flags) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'viewerFlags' AND key = (NEW.source_id || char(10) || NEW.url) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'novel', (NEW.source_id || char(10) || NEW.url), 'viewerFlags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (NEW.source_id || char(10) || NEW.url) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_categories_insert AFTER INSERT ON novel_categories FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'categories' AND key = (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'novel', (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = NEW.novel_id), 'categories', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_categories_delete AFTER DELETE ON novel_categories FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'novel' AND field = 'categories' AND key = (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = OLD.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'novel', (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = OLD.novel_id), 'categories', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url FROM novel n WHERE n._id = OLD.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_category_insert AFTER INSERT ON novel_category FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'name' AND key = NEW.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', NEW.sync_uuid, 'name', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE NEW.sync_uuid IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'order' AND key = NEW.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', NEW.sync_uuid, 'order', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE NEW.sync_uuid IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'flags' AND key = NEW.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', NEW.sync_uuid, 'flags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE NEW.sync_uuid IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_category_name AFTER UPDATE OF name ON novel_category FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.name IS NOT NEW.name) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'name' AND key = NEW.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', NEW.sync_uuid, 'name', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE NEW.sync_uuid IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_category_order AFTER UPDATE OF sort ON novel_category FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.sort IS NOT NEW.sort) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'order' AND key = NEW.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', NEW.sync_uuid, 'order', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE NEW.sync_uuid IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_category_flags AFTER UPDATE OF flags ON novel_category FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.flags IS NOT NEW.flags) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'flags' AND key = NEW.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', NEW.sync_uuid, 'flags', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE NEW.sync_uuid IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_category_delete AFTER DELETE ON novel_category FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'category' AND field = 'deleted' AND key = OLD.sync_uuid AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'category', OLD.sync_uuid, 'deleted', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE OLD.sync_uuid IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_chapter_insert AFTER INSERT ON novel_chapter FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (NEW.read = 1 OR NEW.bookmark = 1 OR NEW.locator IS NOT NULL) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'read' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND NEW.read = 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id), 'read', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND NEW.read = 1;
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'bookmark' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND NEW.bookmark = 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id), 'bookmark', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND NEW.bookmark = 1;
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'locator' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND NEW.locator IS NOT NULL;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id), 'locator', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND NEW.locator IS NOT NULL;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_chapter_read AFTER UPDATE OF read ON novel_chapter FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.read IS NOT NEW.read) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'read' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id), 'read', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_chapter_bookmark AFTER UPDATE OF bookmark ON novel_chapter FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.bookmark IS NOT NEW.bookmark) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'bookmark' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id), 'bookmark', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_chapter_locator AFTER UPDATE OF locator ON novel_chapter FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.locator IS NOT NEW.locator) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'locator' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id), 'locator', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.url FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_history_delete AFTER DELETE ON novel_history FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'chapter' AND field = 'historyCleared' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || c.url FROM novel_chapter c JOIN novel n ON n._id = c.novel_id WHERE c._id = OLD.chapter_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'chapter', (SELECT n.source_id || char(10) || n.url || char(10) || c.url FROM novel_chapter c JOIN novel n ON n._id = c.novel_id WHERE c._id = OLD.chapter_id), 'historyCleared', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || c.url FROM novel_chapter c JOIN novel n ON n._id = c.novel_id WHERE c._id = OLD.chapter_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_track_insert AFTER INSERT ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'link' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'link', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'status' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'status', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'score' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'score', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'progress' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'progress', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'dates' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'dates', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'deleted' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'deleted', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_track_link AFTER UPDATE OF remote_id, library_id, title, remote_url, total_chapters, private ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.remote_id IS NOT NEW.remote_id OR OLD.library_id IS NOT NEW.library_id OR OLD.title IS NOT NEW.title OR OLD.remote_url IS NOT NEW.remote_url OR OLD.total_chapters IS NOT NEW.total_chapters OR OLD.private IS NOT NEW.private) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'link' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'link', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_track_status AFTER UPDATE OF status ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.status IS NOT NEW.status) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'status' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'status', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_track_score AFTER UPDATE OF score ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.score IS NOT NEW.score) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'score' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'score', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_track_progress AFTER UPDATE OF last_chapter_read ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.last_chapter_read IS NOT NEW.last_chapter_read) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'progress' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'progress', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_novel_track_dates AFTER UPDATE OF start_date, finish_date ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 AND (OLD.start_date IS NOT NEW.start_date OR OLD.finish_date IS NOT NEW.finish_date) BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'dates' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id), 'dates', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || NEW.tracker_id FROM novel n WHERE n._id = NEW.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
    """
CREATE TRIGGER novel_sync_track_delete AFTER DELETE ON novel_track FOR EACH ROW WHEN COALESCE((SELECT suppress FROM sync_flags WHERE id = 1), 0) = 0 BEGIN
    DELETE FROM novel_sync_changes WHERE entity = 'track' AND field = 'deleted' AND key = (SELECT n.source_id || char(10) || n.url || char(10) || OLD.tracker_id FROM novel n WHERE n._id = OLD.novel_id) AND 1;
    INSERT INTO novel_sync_changes(entity, key, field, updated_at)
        SELECT 'track', (SELECT n.source_id || char(10) || n.url || char(10) || OLD.tracker_id FROM novel n WHERE n._id = OLD.novel_id), 'deleted', COALESCE((SELECT clock FROM sync_flags WHERE id = 1), CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER))
        WHERE (SELECT n.source_id || char(10) || n.url || char(10) || OLD.tracker_id FROM novel n WHERE n._id = OLD.novel_id) IS NOT NULL AND 1;
END;
    """.trimIndent(),
)
