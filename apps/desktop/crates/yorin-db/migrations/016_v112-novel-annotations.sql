-- GRDB migration "v112-novel-annotations", exported from apps/ios MangaData by tools/export-schema. Do not edit.

CREATE TABLE novel_annotation(
    _id INTEGER NOT NULL PRIMARY KEY,
    novel_id INTEGER NOT NULL REFERENCES novel(_id) ON DELETE CASCADE,
    chapter_url TEXT NOT NULL,
    locator TEXT NOT NULL,
    kind INTEGER NOT NULL DEFAULT 0,
    color INTEGER NOT NULL DEFAULT 0,
    text TEXT NOT NULL DEFAULT '',
    note TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL DEFAULT 0,
    UNIQUE(novel_id, chapter_url, locator, kind)
);

CREATE INDEX novel_annotation_chapter_index ON novel_annotation(novel_id, chapter_url);
