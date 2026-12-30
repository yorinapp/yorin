INSERT INTO novel_category (_id, name, sort, flags, sync_uuid) VALUES (31, 'Web novels', 101, 0, 'uuid-novel');
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 40)
INSERT INTO novel (_id, source_id, url, title, genre, cover_url, kind, favorite, date_added, last_update, initialized)
SELECT 3000 + i, 900, '/novel/' || i, 'Novel ' || printf('%02d', i), 'Fantasy', 'https://images.example/n' || i || '.jpg', 0, 1, 1650000000000 + i, 1700000000000, 1 FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 10)
INSERT INTO novel_chapter (_id, novel_id, url, name, number, source_order, read, progress, last_read, downloaded)
SELECT v._id * 100 + n.i, v._id, v.url || '/' || n.i, 'Chapter ' || n.i, n.i, n.i, n.i <= 2, CASE WHEN n.i = 3 THEN 0.5 ELSE 0 END, 0, v._id = 3001 AND n.i <= 2 FROM novel v CROSS JOIN n WHERE v._id > 3000;
INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (300103, 1710000000000, 120000);
INSERT INTO novel_categories (novel_id, category_id) SELECT _id, 31 FROM novel WHERE _id BETWEEN 3001 AND 3010;
INSERT INTO novel_pin (novel_id, pinned_at) VALUES (3004, 1720000000000);
INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, created_at, updated_at) VALUES (3001, '/novel/1/1', 'loc', 1, 2, 'quote', 'my note', 3, 4);
INSERT INTO novel_track (novel_id, tracker_id, remote_id, title, last_chapter_read) VALUES (3001, 7702, 55, 'Novel 01', 2);
INSERT INTO novel_source_repo (url, name, kind, added_at, position) VALUES ('https://novels.example/plugins.min.json', 'Sample novel repo', 'lnreader', 1, 50);
