/// Small native-Android databases and preference files for the importer tests, built from the real SQLDelight
/// schema in `apps/android` (`*.sq`, type adapters stripped), so a schema change there shows up here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// `apps/android`, from the test's working directory (`apps/flutter`).
final androidRoot = p.normalize(p.join(Directory.current.path, '..', 'android'));

const _mangaSq = 'data/src/main/sqldelight/tachiyomi/data';
const _mediaSq = 'data-media/src/main/sqldelight/shiori/data/media';
const _novelSq = 'data-novel/src/main/sqldelight/shiori/data/novel';

/// Whether the Android sources are here (they are in the monorepo, not in a public export).
bool get hasAndroidSchema => Directory(p.join(androidRoot, _mangaSq)).existsSync();

/// The `CREATE TABLE` and `CREATE INDEX` statements of every `.sq` file in [dir], SQLDelight's `AS Type` adapters
/// removed.
List<String> schemaStatements(String dir) {
  final statements = <String>[];
  final files =
      Directory(p.join(androidRoot, dir)).listSync().whereType<File>().where((f) => f.path.endsWith('.sq')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final table = RegExp(r'CREATE TABLE[\s\S]*?\)\s*(?:WITHOUT ROWID)?\s*;');
  final index = RegExp(r'CREATE (?:UNIQUE )?INDEX[^;]*;');
  final adapter = RegExp(r'\s+AS\s+[A-Z][\w.]*(?:<[^>]*>)?');
  for (final file in files) {
    final text = file.readAsStringSync();
    for (final m in table.allMatches(text)) {
      statements.add(m.group(0)!.replaceAll(adapter, ''));
    }
    for (final m in index.allMatches(text)) {
      statements.add(m.group(0)!);
    }
  }
  // Tables first, so every index finds its table.
  statements.sort((a, b) => (a.startsWith('CREATE TABLE') ? 0 : 1).compareTo(b.startsWith('CREATE TABLE') ? 0 : 1));
  return statements;
}

Database _create(String path, String dir, {int? userVersion}) {
  final db = sqlite3.open(path);
  for (final s in schemaStatements(dir)) {
    db.execute(s);
  }
  if (userVersion != null) db.execute('PRAGMA user_version = $userVersion');
  return db;
}

/// The install's folders: `files/` (Application Support), `databases/`, `shared_prefs/`.
class LegacyInstall {
  LegacyInstall(this.root);

  final String root;
  String get dataDir => p.join(root, 'app.yorin');
  String get filesDir => p.join(dataDir, 'files');
  String get databasesDir => p.join(dataDir, 'databases');
  String get sharedPrefsDir => p.join(dataDir, 'shared_prefs');

  static LegacyInstall create() {
    final root = Directory.systemTemp.createTempSync('yorin-import-').path;
    final install = LegacyInstall(root);
    for (final d in [install.filesDir, install.databasesDir, install.sharedPrefsDir]) {
      Directory(d).createSync(recursive: true);
    }
    return install;
  }

  void dispose() => Directory(root).deleteSync(recursive: true);

  String db(String name) => p.join(databasesDir, name);

  void writePrefs(String name, String xml) => File(p.join(sharedPrefsDir, '$name.xml')).writeAsStringSync(xml);

  /// SHA-like fingerprint of a file's bytes, to prove the old files were left alone.
  String fingerprint(String path) {
    final file = File(path);
    if (!file.existsSync()) return 'missing';
    final bytes = file.readAsBytesSync();
    var hash = 0;
    for (final b in bytes) {
      hash = (hash * 31 + b) & 0x7fffffff;
    }
    return '${bytes.length}:$hash:${file.lastModifiedSync().millisecondsSinceEpoch}';
  }
}

/// A `tachiyomi.db` (schema 22) with two library manga, one read-only manga, one browse-only manga (left out), a
/// system and two user categories, chapters, history, a track, an excluded scanlator, sources and an APK repo.
void buildMangaDb(String path) {
  final db = _create(path, _mangaSq, userVersion: 22);
  final memo = utf8.encode('{"key":"value"}');
  db.execute(
    '''INSERT INTO category (id, name, `order`, flags) VALUES (0, '', -1, 0), (1, 'Reading', 0, 0), (2, 'Later', 1, 4)''',
  );
  db.execute('INSERT INTO source (id, name, language) VALUES (100, ?, ?), (200, ?, ?)', [
    'MangaDex',
    'en',
    'Comick',
    'all',
  ]);
  void manga(
    int id,
    int source,
    String url,
    String title, {
    int? favoriteAt,
    String notes = '',
    String? genre,
  }) => db.execute(
    'INSERT INTO manga (id, source_id, remote_url, remote_title, remote_author, remote_description, remote_genre, '
    'remote_status, remote_cover, remote_update_strategy, remote_memo, user_favorite_at, user_notes, user_reader_flags, '
    'user_chapter_flags, state_chapter_last_update, state_chapter_next_update, state_chapter_fetch_interval, '
    'state_cover_last_modified, state_initialized) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, 0, ?, ?, ?, 1, 0, ?, 0, 0, 0, 1)',
    [
      id,
      source,
      url,
      title,
      'Author $id',
      'About $title',
      genre,
      'https://img/$id.jpg',
      memo,
      favoriteAt,
      notes,
      1700000000000 + id,
    ],
  );
  manga(
    1,
    100,
    '/title/one',
    'One Piece',
    favoriteAt: 1600000000000,
    notes: 'Best arc: Enies Lobby',
    genre: 'Action, Adventure',
  );
  manga(2, 100, '/title/two', 'Frieren', favoriteAt: 0);
  manga(3, 200, '/comic/three', 'Read once');
  manga(4, 200, '/comic/browse', 'Only browsed');
  void chapter(
    int id,
    int mangaId,
    String url,
    double number, {
    bool read = false,
    int page = 0,
    bool bookmark = false,
  }) => db.execute(
    'INSERT INTO chapter (id, manga_id, remote_url, remote_name, remote_scanlator, remote_chapter_number, '
    'remote_date_upload, remote_order, remote_memo, user_read, user_bookmark, user_last_page_read, state_date_fetch) '
    "VALUES (?, ?, ?, ?, 'Group', ?, 1650000000000, ?, X'7B7D', ?, ?, ?, 1660000000000)",
    [id, mangaId, url, 'Chapter $number', number, number.toInt(), read ? 1 : 0, bookmark ? 1 : 0, page],
  );
  chapter(10, 1, '/c/1', 1, read: true);
  chapter(11, 1, '/c/2', 2, page: 7);
  chapter(12, 1, '/c/3', 3, bookmark: true);
  chapter(20, 2, '/f/1', 1);
  chapter(30, 3, '/r/1', 1, read: true);
  chapter(40, 4, '/b/1', 1);
  db.execute(
    'INSERT INTO history (manga_id, chapter_id, read_at, read_duration) VALUES (1, 10, 1690000000000, 600000), (3, 30, 1691000000000, 30000)',
  );
  db.execute('INSERT INTO manga_category (manga_id, category_id) VALUES (1, 1), (2, 2), (2, 1)');
  db.execute(
    'INSERT INTO manga_track (manga_id, tracker_id, remote_id, remote_url, library_id, title, last_chapter_read, '
    "total_chapters, status, score, start_date, finish_date, private) VALUES (1, 2, 21, 'https://anilist.co/manga/21', "
    "NULL, 'One Piece', 1, 1100, 1, 9, 1600000000000, NULL, 1)",
  );
  db.execute("INSERT INTO excluded_scanlator (manga_id, scanlator) VALUES (1, 'Bad Group')");
  db.execute(
    'INSERT INTO extension_store (index_url, name, badge_label, signing_key, contact_website, contact_discord, is_legacy, '
    "extension_list_url) VALUES ('https://repo/index.min.json', 'Keiyoushi', 'KY', 'abc', 'https://keiyoushi.github.io', NULL, 0, NULL)",
  );
  db.close();
}

/// A `media.db` with a show and its season (only the season is in the library), episodes with progress, history,
/// a track, a Stremio id, a category, an add-on (and a managed one, left out), a repo, a mapping and an alias.
void buildMediaDb(String path) {
  final db = _create(path, _mediaSq);
  db.execute("INSERT INTO media_category (id, name, `order`, flags) VALUES (1, 'Watching', 0, 0)");
  db.execute(
    'INSERT INTO media (id, kind, source_id, url, title, genre, favorite, date_added, last_update, initialized, notes) '
    "VALUES (1, 1, 500, '/show', 'The Show', 'Drama, Mystery', 0, 0, 1700000000000, 1, ''), "
    "(2, 1, 500, '/show/s2', 'The Show S2', NULL, 1, 1650000000000, 1700000000001, 1, 'Rewatch')",
  );
  db.execute('UPDATE media SET parent_id = 1, season_number = 2 WHERE id = 2');
  db.execute(
    'INSERT INTO media_episode (id, media_id, url, name, episode_number, season_number, source_order, seen, position_ms, duration_ms) '
    "VALUES (10, 2, '/e/1', 'Episode 1', 1, 2, 0, 1, 0, 1440000), (11, 2, '/e/2', 'Episode 2', 2, 2, 1, 0, 600000, 1440000), "
    "(12, 2, '/e/3', 'Episode 3', 3, 2, 2, 0, 0, 0)",
  );
  db.execute(
    'INSERT INTO media_history (episode_id, last_seen, watch_duration_ms) VALUES (10, 1695000000000, 1440000)',
  );
  db.execute('INSERT INTO media_categories (media_id, category_id) VALUES (2, 1)');
  db.execute(
    "INSERT INTO media_track (media_id, tracker_id, remote_id, title, remote_url, last_episode_seen) VALUES (2, 101, 77, 'The Show', 'https://simkl/77', 1)",
  );
  db.execute(
    "INSERT INTO media_external_id (media_id, provider, external_id) VALUES (2, 'anilist', '1234'), (2, 'stremio:series', 'tt0001')",
  );
  db.execute(
    "INSERT INTO stremio_addon (transport_url, manifest_json, position, enabled, added_at) VALUES ('https://addon/manifest.json', '{}', 0, 1, 5), "
    "('cloudstream-addon://local', '{}', 1, 1, 6)",
  );
  db.execute(
    "INSERT INTO media_source_repo (url, name, kind, signing_key) VALUES ('https://media/repo.json', 'Media repo', 'shiori', 'k')",
  );
  db.execute(
    "INSERT INTO media_mapping (provider, catalog_id, source_id, url, updated_at) VALUES ('anilist', '1234', 500, '/show/s2', 9)",
  );
  db.execute(
    "INSERT INTO title_alias (title_key, kind, english, source, remote_id, fetched_at) VALUES ('the show', 'anime', 'The Show', 'anilist', 1234, 10)",
  );
  db.close();
}

/// A `novel.db` with a web novel in the library and an imported book (local file and cover), chapters, a downloaded
/// chapter, history, an annotation, a track, a category and two repos (one of a kind backups skip).
void buildNovelDb(String path) {
  final db = _create(path, _novelSq);
  db.execute("INSERT INTO novel_category (_id, name, sort, flags) VALUES (1, 'Novels', 0, 0)");
  db.execute(
    'INSERT INTO novel (_id, source_id, url, title, genre, cover_url, kind, favorite, date_added, last_update, initialized, '
    'chapter_flags, file_path, file_sha256) VALUES '
    "(1, 900, '/novel/1', 'Web Novel', 'Fantasy,Isekai', 'https://img/n1.jpg', 0, 1, 1650000000000, 1700000000000, 1, 3, NULL, NULL), "
    "(2, 0, 'book://abc', 'A Book', NULL, '/data/user/0/app.yorin/files/covers/abc.jpg', 1, 1, 1650000000001, 0, 1, 0, "
    "'/data/user/0/app.yorin/files/books/abc.epub', 'abc')",
  );
  db.execute(
    'INSERT INTO novel_chapter (_id, novel_id, url, name, number, volume, source_order, read, progress, last_read, downloaded, locator) '
    "VALUES (10, 1, '/n/1', 'Chapter 1', 1, 2, 0, 1, 1, 1690000000000, 1, NULL), "
    "(11, 1, '/n/2', 'Chapter 2', 2, -1, 1, 0, 0.5, 1691000000000, 0, '{\"p\":0.5}'), "
    "(20, 2, 'book://abc#1', 'Part 1', 1, -1, 0, 0, 0, 0, 1, NULL)",
  );
  db.execute('INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (11, 1691000000000, 120000)');
  db.execute('INSERT INTO novel_categories (novel_id, category_id) VALUES (1, 1)');
  db.execute(
    "INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, created_at, updated_at) VALUES (1, '/n/1', 'loc', 1, 2, 'quote', 'my note', 3, 4)",
  );
  db.execute(
    "INSERT INTO novel_track (novel_id, tracker_id, remote_id, title, last_chapter_read) VALUES (1, 7702, 55, 'Web Novel', 1)",
  );
  db.execute(
    "INSERT INTO novel_source_repo (url, name, kind, added_at, position) VALUES ('https://ln/plugins.json', 'LN', 'lnreader', 1, 0), "
    "('https://other/repo', 'Other', 'yorin-epub', 2, 1)",
  );
  db.close();
}

/// The main preferences file of a configured install.
const mainPrefsXml = '''<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="pref_theme_mode_key">DARK</string>
    <string name="pref_app_theme">TOKYONIGHT</string>
    <boolean name="pref_theme_dark_amoled_key" value="true" />
    <string name="app_date_format">dd/MM/yyyy</string>
    <set name="pinned_catalogues">
        <string>100</string>
        <string>200</string>
    </set>
    <set name="source_languages">
        <string>en</string>
        <string>ja</string>
    </set>
    <long name="__APP_STATE_last_catalogue_source" value="100" />
    <boolean name="__APP_STATE_incognito_mode" value="false" />
    <string name="pref_display_mode_library">LIST</string>
    <string name="library_sorting_mode">LAST_READ,DESCENDING</string>
    <boolean name="display_unread_badge" value="false" />
    <string name="pref_filter_library_unread_v2">ENABLED_IS</string>
    <string name="pref_filter_library_completed_v2">ENABLED_NOT</string>
    <int name="pref_default_reading_mode_key" value="4" />
    <string name="reader_tapping_inverted">HORIZONTAL</string>
    <int name="pref_library_update_interval_key" value="12" />
    <set name="library_update_restriction">
        <string>wifi</string>
        <string>ac</string>
    </set>
    <boolean name="download_new" value="true" />
    <boolean name="use_biometric_lock" value="true" />
    <int name="lock_app_after" value="5" />
    <string name="secure_screen_v2">ALWAYS</string>
    <string name="binge_queue">[&quot;100:/title/one&quot;,&quot;200:/comic/three&quot;]</string>
    <string name="binge_daily_counts">{&quot;100:/title/one&quot;:3}</string>
    <string name="personal_scores">{&quot;100:/title/two&quot;:8}</string>
    <string name="personal_top_lists">[{&quot;id&quot;:1,&quot;name&quot;:&quot;Favourites&quot;,&quot;entries&quot;:[&quot;100:/title/one&quot;]}]</string>
    <string name="__PRIVATE_pref_mangasync_username_2">4242</string>
    <string name="__PRIVATE_pref_mangasync_password_2">al-token</string>
    <string name="anilist_score_type">POINT_100</string>
    <string name="__PRIVATE_pref_mangasync_username_1">maluser</string>
    <string name="__PRIVATE_track_token_1">{&quot;access_token&quot;:&quot;x&quot;}</string>
    <string name="storage_dir">content://com.android.externalstorage.documents/tree/primary%3AYorin</string>
</map>
''';

const jsReposXml = '''<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="repositories">[&quot;https://js/index.json&quot;]</string>
</map>
''';

const accountXml = '''<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="session">ENCRYPTED==</string>
    <string name="install_id">2D1B6C1E-0000-4000-8000-000000000001</string>
</map>
''';

const friendsXml = '''<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="user_id">player-1</string>
    <string name="access_token">acc</string>
    <string name="refresh_token">ref</string>
    <long name="expires_at" value="1800000000000" />
</map>
''';

/// Builds a whole install: the three databases and the preference files.
void buildFullInstall(LegacyInstall install) {
  buildMangaDb(install.db('tachiyomi.db'));
  buildMediaDb(install.db('media.db'));
  buildNovelDb(install.db('novel.db'));
  install.writePrefs('app.yorin_preferences', mainPrefsXml);
  install.writePrefs('js_extension_repos', jsReposXml);
  install.writePrefs('yorin_account', accountXml);
  install.writePrefs('friends_league', friendsXml);
}
