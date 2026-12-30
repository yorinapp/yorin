INSERT INTO media_category (id, name, `order`, flags, sync_uuid, section) VALUES (21, 'Watching', 101, 0, 'uuid-anime', 'anime'), (22, 'Film night', 102, 0, 'uuid-movies', 'movies');
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 60)
INSERT INTO media (id, kind, source_id, url, title, genre, favorite, date_added, last_update, initialized, notes)
SELECT 2000 + i, CASE WHEN i <= 30 THEN 0 WHEN i <= 45 THEN 1 ELSE 2 END, 500, '/show/' || i, 'Show ' || printf('%02d', i), 'Drama', 1, 1650000000000 + i, 1700000000000, 1, '' FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 12)
INSERT INTO media_episode (media_id, url, name, episode_number, season_number, source_order, seen, position_ms, duration_ms)
SELECT m.id, m.url || '/e/' || n.i, 'Episode ' || n.i, n.i, 1, n.i, n.i <= 3, CASE WHEN n.i = 4 THEN 600000 ELSE 0 END, 1440000 FROM media m CROSS JOIN n WHERE m.id > 2000;
INSERT INTO media_history (episode_id, last_seen, watch_duration_ms) SELECT id, 1710000000000 + id, 1440000 FROM media_episode WHERE media_id BETWEEN 2001 AND 2010 AND episode_number = 3;
INSERT INTO media_categories (media_id, category_id) SELECT id, CASE WHEN id <= 2030 THEN 21 ELSE 22 END FROM media WHERE id BETWEEN 2001 AND 2040;
INSERT INTO media_pin (media_id, pinned_at) VALUES (2003, 1720000000000), (2050, 1720000000001);
INSERT INTO media_track (media_id, tracker_id, remote_id, title, remote_url, last_episode_seen) VALUES (2001, 2, 77, 'Show 01', 'https://tracker.example/77', 3);
INSERT INTO media_external_id (media_id, provider, external_id) VALUES (2001, 'anilist', '1234');
INSERT INTO stremio_addon (transport_url, manifest_json, position, enabled, added_at) VALUES ('https://addon.example/manifest.json', '{"id":"example.addon","name":"Sample add-on","version":"1.0.0","description":"","resources":["stream"],"types":["movie"],"catalogs":[]}', 50, 1, 5);
INSERT INTO media_source_repo (url, name, kind, signing_key) VALUES ('https://media.example/repo.json', 'Sample media repo', 'shiori', 'k');
