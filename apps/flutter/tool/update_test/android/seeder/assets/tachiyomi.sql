INSERT OR IGNORE INTO source (id, name, language) VALUES (100, 'Sample Source', 'en'), (200, 'Second Source', 'ja');
INSERT INTO category (id, name, `order`, flags) VALUES (11, 'Reading', 101, 0), (12, 'Later', 102, 4), (13, 'Très "long" & odd', 103, 0);
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 300)
INSERT INTO manga (id, source_id, remote_url, remote_title, remote_author, remote_description, remote_genre, remote_status, remote_cover, remote_update_strategy, remote_memo, user_favorite_at, user_notes, user_reader_flags, user_chapter_flags, state_chapter_fetch_interval, state_initialized)
SELECT 1000 + i, CASE WHEN i % 3 = 0 THEN 200 ELSE 100 END, '/series/' || i, 'Series ' || printf('%03d', i), 'Author ' || i, 'About series ' || i, 'Action, Drama', 1, 'https://images.example/' || i || '.jpg', 0, X'7B7D', CASE WHEN i <= 280 THEN 1700000000000 + i ELSE NULL END, CASE WHEN i = 1 THEN 'My note' ELSE '' END, 0, 0, 0, 1 FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 20)
INSERT INTO chapter (manga_id, remote_url, remote_name, remote_scanlator, remote_chapter_number, remote_date_upload, remote_order, remote_memo, user_read, user_bookmark, user_last_page_read, state_date_fetch)
SELECT m.id, m.remote_url || '/c/' || n.i, 'Chapter ' || n.i, 'Group', n.i, 1650000000000 + n.i, 20 - n.i, X'7B7D', n.i <= 5, n.i = 7, CASE WHEN n.i = 6 THEN 4 ELSE 0 END, 1660000000000 FROM manga m CROSS JOIN n WHERE m.id > 1000;
INSERT INTO history (manga_id, chapter_id, read_at, read_duration) SELECT c.manga_id, c.id, 1710000000000 + c.id, 60000 FROM chapter c WHERE c.manga_id BETWEEN 1001 AND 1050 AND c.remote_chapter_number = 5;
INSERT INTO manga_category (manga_id, category_id) SELECT id, 11 + id % 3 FROM manga WHERE id BETWEEN 1001 AND 1200;
INSERT INTO manga_pin (manga_id, pinned_at) VALUES (1002, 1720000000000), (1005, 1720000000001);
INSERT INTO manga_track (manga_id, tracker_id, remote_id, remote_url, library_id, title, last_chapter_read, total_chapters, status, score, start_date, finish_date, private) VALUES (1001, 2, 21, 'https://tracker.example/21', NULL, 'Series 001', 5, 20, 1, 9, 1600000000000, NULL, 0);
INSERT INTO excluded_scanlator (manga_id, scanlator) VALUES (1001, 'Skipped Group');
INSERT INTO extension_store (index_url, name, badge_label, signing_key, contact_website, contact_discord, is_legacy, extension_list_url) VALUES ('https://repo.example/index.min.json', 'Sample repository', 'SR', 'abc123', 'https://repo.example', NULL, 0, NULL);
