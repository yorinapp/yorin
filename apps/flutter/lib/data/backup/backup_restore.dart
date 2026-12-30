/// Restoring a backup into the database, merging with what is there (iOS `AppDatabase.restore`,
/// `MediaBackupRestore.swift`, `NovelBackup.swift`; the rules are in docs/media-backup-format.md, "Restore rules"):
///
/// - sources: names go into `sources` when the backup has one and the table doesn't;
/// - categories match by name, case-insensitively; missing ones are created after the last `sort`;
/// - manga match on (source, url); a new or never-initialized manga takes the backup's details, favorite is OR-ed,
///   date added (when > 0), chapter flags, viewer and update strategy come from the backup, excluded scanlators are
///   a union;
/// - chapters match on url: read and bookmark are OR-ed, a higher last page wins unless the chapter is read, and a
///   chapter whose fetch time is not after the manga's date added adopts the backup's fetch time; new chapters take
///   the backup's fetch time or `now`;
/// - history: the latest read and the longest reading time win; tracks upsert on (entry, tracker);
/// - media: the same shape, plus filler OR-ed, the longer duration wins, external ids replace per provider, seasons
///   are linked to local ids after every entry is in, add-ons and repos are a union;
/// - novels: chapters take the locator and progress together from the side with the later `last_read`; annotations
///   merge by (chapter url, locator, kind), the later `updated_at` winning; plugin repos are a union.
///
/// Everything runs in one transaction; each entry in a savepoint, so a failing entry is rolled back and listed in
/// [RestoreResult.errors] while the rest commits. What lives outside the database (the Binge queue, manga repos,
/// settings) is returned in the result for the app to merge (`BackupService`). No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart';

import '../../domain/library_pins.dart';
import '../db/library_pin_store.dart';
import '../db/records.dart' show nowMillis;
import '../db/yorin_database.dart';
import 'backup.dart';
import 'backup_merge.dart' show liftMangaRepos;
import 'backup_sql.dart';

/// What a restore did, for the summary shown afterwards (iOS `RestoreResult`).
class RestoreResult {
  int mangaRestored = 0;
  int chaptersAdded = 0;
  int categoriesCreated = 0;

  /// Sources in the backup, by id, with the name the backup gives them ("" when none), in first-seen order.
  final Map<int, String> sources = {};
  final List<String> errors = [];

  /// The titles behind [errors].
  final List<String> failedTitles = [];
  int mediaRestored = 0;
  int episodesAdded = 0;
  int mediaCategoriesCreated = 0;
  final Map<int, String> mediaSources = {};
  int stremioAddonsAdded = 0;
  int mediaReposAdded = 0;

  /// The backup's settings (`ShioriExtras.settings`), for the app to apply to its preferences.
  List<BackupSetting> settings = const [];
  int novelsRestored = 0;
  int novelChaptersAdded = 0;
  int novelCategoriesCreated = 0;
  int novelReposAdded = 0;
  final Map<int, String> novelSources = {};

  /// The backup's Binge queue (7704), for the app to merge into its own (`mergeBingeQueue`).
  List<BackupQueueEntry> queue = const [];

  /// The backup's manga source repos (`ShioriExtras.mangaRepos`), for the app to merge into its lists
  /// (`mangaReposToRestore`).
  List<BackupMangaSourceRepo> mangaRepos = const [];

  /// The backup's CloudStream repositories (7705, Android only), for the app to merge
  /// (`mergeCloudStreamRepos`).
  List<BackupCloudStreamRepo> cloudStreamRepos = const [];

  /// The backup's per-source preferences (105), for an app that runs APK extensions.
  List<BackupSourcePreferences> sourcePreferences = const [];

  /// The backup's Mihon APK extension repos (106), for an app that installs APK extensions.
  List<BackupExtensionRepo> extensionRepos = const [];
}

/// The tables a restore may write, for change listeners.
const restoreTables = {
  'sources',
  'categories',
  'mangas',
  'chapters',
  'mangas_categories',
  'history',
  'manga_sync', //
  'media',
  'media_category',
  'media_categories',
  'media_episode',
  'media_history',
  'media_track',
  'media_external_id', 'stremio_addon', 'media_source_repo',
  'novel',
  'novel_category',
  'novel_categories',
  'novel_chapter',
  'novel_history',
  'novel_track',
  'novel_external_id', 'novel_annotation', 'novel_source_repo',
};

/// Restores backups into [db].
class BackupRestorer {
  BackupRestorer(this.db);

  final YorinDatabase db;

  /// Restores [backup], merging with what is there. [now] is the fetch time of new chapters and episodes that
  /// carry none; [includeNovels] off skips 7701–7703 and the novel repos.
  RestoreResult restore(Backup backup, {int? now, bool includeNovels = true}) {
    final at = now ?? nowMillis();
    return db.write(restoreTables, (raw) {
      final result = RestoreResult();
      _restoreMangaPart(raw, backup, at, result);
      result.queue = backup.queue;
      result.mangaRepos = liftMangaRepos(
        backup.extras?.mangaRepos ?? const [],
        backup.extras?.mediaSourceRepos ?? const [],
      ).mangaRepos;
      result.cloudStreamRepos = backup.cloudStreamRepos;
      result.extensionRepos = backup.extensionRepos;
      result.sourcePreferences = backup.sourcePreferences;
      _restoreMediaPart(raw, backup, at, result);
      if (includeNovels) _restoreNovelPart(raw, backup, at, result);
      return result;
    });
  }

  // MARK: Shared

  static bool _sameName(String a, String b) =>
      a == b || a.toLowerCase() == b.toLowerCase();

  /// Backup category order → local category id, creating missing ones in [table] after the last `sort`.
  static Map<int, int> _restoreCategories(
    Database raw,
    List<BackupCategory> categories,
    String table,
    String insert,
    void Function() created, {
    bool withSection = false,
  }) {
    final existing = [
      for (final r in raw.select('SELECT _id, name, sort FROM $table'))
        (
          id: colInt(r['_id']),
          name: colString(r['name']),
          sort: colInt(r['sort']),
        ),
    ];
    final ids = <int, int>{};
    for (final category in categories) {
      final match = existing
          .where((e) => _sameName(e.name, category.name))
          .firstOrNull;
      if (match != null) {
        ids[category.order] = match.id;
        if (withSection) {
          final local = raw.select('SELECT section FROM $table WHERE _id = ?', [match.id]).firstOrNull;
          final section = MediaCategorySection.restored(
            local: local?['section'] as String?,
            isNew: false,
            backup: category.section,
          );
          raw.execute(
            'UPDATE $table SET section = ? WHERE _id = ? AND section IS NOT ?',
            [section?.name, match.id, section?.name],
          );
        }
        continue;
      }
      final next =
          existing.fold<int>(-1, (m, e) => e.sort > m ? e.sort : m) + 1;
      raw.execute(insert, [category.name, next, category.flags]);
      final id = raw.lastInsertRowId;
      if (withSection) {
        final section = MediaCategorySection.restored(isNew: true, backup: category.section);
        if (section != null) raw.execute('UPDATE $table SET section = ? WHERE _id = ?', [section.name, id]);
      }
      existing.add((id: id, name: category.name, sort: next));
      ids[category.order] = id;
      created();
    }
    return ids;
  }

  static void _upsertHistory(
    Database raw,
    List<BackupHistory> history,
    Map<String, int> ids,
    String sql,
  ) {
    for (final h in history) {
      final id = ids[h.url];
      if (id == null) continue;
      raw.execute(sql, [id, h.lastRead, h.readDuration]);
    }
  }

  static String _describe(Object error) => switch (error) {
    SqliteException(:final message) => message,
    _ => error.toString(),
  };

  // MARK: Manga

  void _restoreMangaPart(
    Database raw,
    Backup backup,
    int now,
    RestoreResult result,
  ) {
    for (final source in backup.sources) {
      result.sources[source.sourceId] = source.name;
      if (source.name.isNotEmpty) {
        raw.execute(
          "INSERT INTO sources (_id, name, lang) SELECT ?, ?, '' WHERE NOT EXISTS (SELECT 1 FROM sources WHERE _id = ?)",
          [source.sourceId, source.name, source.sourceId],
        );
      }
    }
    final categoryIds = _restoreCategories(
      raw,
      backup.categories,
      'categories',
      "INSERT INTO categories (name, sort, flags, manga_order) VALUES (?, ?, ?, '')",
      () => result.categoriesCreated++,
    );
    for (final entry in backup.manga) {
      result.sources.putIfAbsent(entry.source, () => '');
      try {
        final added = inSavepoint(
          raw,
          () => _restoreManga(raw, entry, categoryIds, now),
        );
        result.mangaRestored++;
        result.chaptersAdded += added;
      } catch (e) {
        result.errors.add('${entry.title}: ${_describe(e)}');
        result.failedTitles.add(entry.title);
      }
    }
  }

  /// Returns the number of chapters added.
  int _restoreManga(
    Database raw,
    BackupManga entry,
    Map<int, int> categoryIds,
    int now,
  ) {
    final stored = raw.select(
      'SELECT _id, title, thumbnail_url, favorite, initialized, date_added, filtered_scanlators, viewer '
      'FROM mangas WHERE url = ? AND source = ?',
      [entry.url, entry.source],
    ).firstOrNull;
    final favorite =
        (stored != null && colBool(stored['favorite'])) || entry.favorite;
    final dateAdded = entry.dateAdded > 0
        ? entry.dateAdded
        : (stored == null ? 0 : colInt(stored['date_added']));
    final filtered = encodeScanlators({
      ...decodeScanlators(stored?['filtered_scanlators'] as String?),
      ...entry.excludedScanlators,
    });
    final viewer =
        entry.viewerFlags ?? (stored == null ? 0 : colInt(stored['viewer']));
    final genre = joinGenres(entry.genre);
    final initialized = sqlBool(entry.description != null);

    final int mangaId;
    if (stored == null) {
      raw.execute(
        'INSERT INTO mangas (source, url, artist, author, description, genre, title, status, thumbnail_url, '
        'favorite, last_update, initialized, viewer, hideTitle, chapter_flags, date_added, filtered_scanlators, '
        "update_strategy, memo) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 0, ?, ?, ?, ?, '{}')",
        [
          entry.source,
          entry.url,
          entry.artist,
          entry.author,
          entry.description,
          genre,
          entry.title, //
          entry.status,
          entry.thumbnailUrl,
          sqlBool(favorite),
          initialized,
          viewer,
          entry.chapterFlags,
          dateAdded,
          filtered, entry.updateStrategy,
        ],
      );
      mangaId = raw.lastInsertRowId;
    } else {
      mangaId = colInt(stored['_id']);
      if (!colBool(stored['initialized'])) {
        raw.execute(
          'UPDATE mangas SET title = ?, artist = ?, author = ?, description = ?, genre = ?, status = ?, '
          'thumbnail_url = ?, initialized = ? WHERE _id = ?',
          [
            entry.title.isEmpty ? stored['title'] : entry.title,
            entry.artist,
            entry.author,
            entry.description, //
            genre,
            entry.status,
            entry.thumbnailUrl ?? stored['thumbnail_url'],
            initialized,
            mangaId,
          ],
        );
      }
      raw.execute(
        'UPDATE mangas SET favorite = ?, date_added = ?, chapter_flags = ?, filtered_scanlators = ?, viewer = ?, '
        'update_strategy = ? WHERE _id = ?',
        [
          sqlBool(favorite),
          dateAdded,
          entry.chapterFlags,
          filtered,
          viewer,
          entry.updateStrategy,
          mangaId,
        ],
      );
    }

    // The later of the device's pin and the backup's (a restore never unpins).
    if (favorite) {
      LibraryPinStore.restore(raw, LibraryPinKind.manga, mangaId, isNew: stored == null, backup: entry.pinnedAt);
    }

    final (:ids, :added) = _restoreChapters(
      raw,
      entry.chapters,
      mangaId,
      dateAdded,
      now,
    );

    final linked = {
      for (final r in raw.select(
        'SELECT category_id FROM mangas_categories WHERE manga_id = ?',
        [mangaId],
      ))
        colInt(r['category_id']),
    };
    for (final order in entry.categories) {
      final categoryId = categoryIds[order];
      if (categoryId == null || !linked.add(categoryId)) continue;
      raw.execute(
        'INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)',
        [mangaId, categoryId],
      );
    }

    _upsertHistory(
      raw,
      entry.history,
      ids,
      'INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, ?, ?) '
      'ON CONFLICT(history_chapter_id) DO UPDATE SET '
      'history_last_read = MAX(COALESCE(history_last_read, 0), excluded.history_last_read), '
      'history_time_read = MAX(COALESCE(history_time_read, 0), excluded.history_time_read)',
    );

    // The table replaces on (manga, tracker), as J2K's.
    for (final t in entry.tracking) {
      raw.execute(
        'INSERT INTO manga_sync (manga_id, sync_id, remote_id, library_id, title, last_chapter_read, '
        'total_chapters, status, score, remote_url, start_date, finish_date, private) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          mangaId,
          t.syncId,
          t.mediaId,
          t.libraryId == 0 ? null : t.libraryId,
          t.title,
          t.lastChapterRead, //
          t.totalChapters,
          t.status,
          t.score,
          t.trackingUrl,
          t.startedReadingDate,
          t.finishedReadingDate,
          sqlBool(t.isPrivate),
        ],
      );
    }
    return added;
  }

  ({Map<String, int> ids, int added}) _restoreChapters(
    Database raw,
    List<BackupChapter> backups,
    int mangaId,
    int dateAdded,
    int now,
  ) {
    final byUrl = <String, _StoredChapter>{};
    for (final r in raw.select(
      'SELECT _id, url, read, bookmark, last_page_read, pages_left, date_fetch FROM chapters '
      'WHERE manga_id = ? ORDER BY _id',
      [mangaId],
    )) {
      byUrl.putIfAbsent(
        colString(r['url']),
        () => _StoredChapter(
          id: colInt(r['_id']),
          read: colBool(r['read']),
          bookmark: colBool(r['bookmark']),
          lastPageRead: colInt(r['last_page_read']),
          pagesLeft: colInt(r['pages_left']),
          dateFetch: colInt(r['date_fetch']),
        ),
      );
    }
    var added = 0;
    for (final backup in backups) {
      final stored = byUrl[backup.url];
      if (stored != null) {
        stored.read = stored.read || backup.read;
        stored.bookmark = stored.bookmark || backup.bookmark;
        if (!stored.read && backup.lastPageRead > stored.lastPageRead) {
          stored.lastPageRead = backup.lastPageRead;
          stored.pagesLeft = backup.pagesLeft;
        }
        // A chapter this device never saw arrive as an update takes the backup's fetch time, so the backup's
        // updates history shows in Recents (iOS' deviation from J2K).
        if (backup.dateFetch > 0 && stored.dateFetch <= dateAdded) {
          stored.dateFetch = backup.dateFetch;
        }
        raw.execute(
          'UPDATE chapters SET read = ?, bookmark = ?, last_page_read = ?, pages_left = ?, date_fetch = ? WHERE _id = ?',
          [
            sqlBool(stored.read),
            sqlBool(stored.bookmark),
            stored.lastPageRead,
            stored.pagesLeft, //
            stored.dateFetch, stored.id,
          ],
        );
      } else {
        final dateFetch = backup.dateFetch > 0 ? backup.dateFetch : now;
        raw.execute(
          'INSERT INTO chapters (manga_id, url, name, scanlator, read, bookmark, last_page_read, pages_left, '
          "chapter_number, source_order, date_fetch, date_upload, memo) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '{}')",
          [
            mangaId,
            backup.url,
            backup.name,
            backup.scanlator,
            sqlBool(backup.read),
            sqlBool(backup.bookmark), //
            backup.lastPageRead,
            backup.pagesLeft,
            backup.chapterNumber,
            backup.sourceOrder,
            dateFetch,
            backup.dateUpload,
          ],
        );
        byUrl[backup.url] = _StoredChapter(
          id: raw.lastInsertRowId,
          read: backup.read,
          bookmark: backup.bookmark,
          lastPageRead: backup.lastPageRead,
          pagesLeft: backup.pagesLeft,
          dateFetch: dateFetch,
        );
        added++;
      }
    }
    return (
      ids: {for (final e in byUrl.entries) e.key: e.value.id},
      added: added,
    );
  }

  // MARK: Media

  void _restoreMediaPart(
    Database raw,
    Backup backup,
    int now,
    RestoreResult result,
  ) {
    for (final source in backup.animeSources) {
      result.mediaSources[source.sourceId] = source.name;
    }
    final categoryIds = _restoreCategories(
      raw,
      backup.animeCategories,
      'media_category',
      'INSERT INTO media_category (name, sort, flags) VALUES (?, ?, ?)',
      () => result.mediaCategoriesCreated++,
      withSection: true,
    );
    final localIds = <int, int>{};
    final parents = <(int, int)>[];
    for (final entry in backup.anime) {
      result.mediaSources.putIfAbsent(entry.source, () => '');
      try {
        final (local, added) = inSavepoint(
          raw,
          () => _restoreMediaEntry(raw, entry, categoryIds, now),
        );
        result.mediaRestored++;
        result.episodesAdded += added;
        if (entry.id case final id?) localIds[id] = local;
        if (entry.parentId case final parent?) parents.add((local, parent));
      } catch (e) {
        result.errors.add('${entry.title}: ${_describe(e)}');
        result.failedTitles.add(entry.title);
      }
    }
    // Seasons point at their parent by the writing app's ids; map them to ours.
    for (final (local, parent) in parents) {
      final parentId = localIds[parent];
      if (parentId == null || parentId == local) continue;
      raw.execute('UPDATE media SET parent_id = ? WHERE _id = ?', [
        parentId,
        local,
      ]);
    }
    final extras = backup.extras;
    if (extras != null) {
      // Add-ons and repos are a union: what is installed here stays as it is.
      for (final addon in extras.stremioAddons.where(
        (a) => a.transportUrl.isNotEmpty,
      )) {
        raw.execute(
          'INSERT OR IGNORE INTO stremio_addon (transport_url, manifest_json, position, enabled, added_at) '
          'VALUES (?, ?, ?, ?, ?)',
          [
            addon.transportUrl,
            addon.manifestJson,
            addon.position,
            sqlBool(addon.enabled),
            addon.addedAt,
          ],
        );
        result.stremioAddonsAdded += raw.updatedRows;
      }
      for (final repo in extras.mediaSourceRepos.where(
        (r) => r.url.isNotEmpty,
      )) {
        raw.execute(
          'INSERT OR IGNORE INTO media_source_repo (url, name, kind, signing_key) VALUES (?, ?, ?, ?)',
          [
            repo.url,
            repo.name,
            repo.kind.isEmpty ? 'shiori' : repo.kind,
            repo.signingKey,
          ],
        );
        result.mediaReposAdded += raw.updatedRows;
      }
      // Shim repos come in `mangaRepos` and join the media repos, where this app runs them.
      for (final repo in extras.mangaRepos.where((r) => BackupMangaSourceRepo.shimKinds.contains(r.kind))) {
        final url = repo.url.trim();
        if (url.isEmpty) continue;
        raw.execute(
          'INSERT OR IGNORE INTO media_source_repo (url, name, kind, signing_key) VALUES (?, ?, ?, NULL)',
          [url, repo.name, repo.kind],
        );
        result.mediaReposAdded += raw.updatedRows;
      }
      result.settings = extras.settings;
    }
  }

  /// Returns the local id and the number of episodes added.
  (int, int) _restoreMediaEntry(
    Database raw,
    BackupAnime entry,
    Map<int, int> categoryIds,
    int now,
  ) {
    final stored = raw.select(
      'SELECT _id, title, thumbnail_url, background_url, year, favorite, initialized, date_added, season_number '
      'FROM media WHERE source_id = ? AND url = ?',
      [entry.source, entry.url],
    ).firstOrNull;
    final favorite =
        (stored != null && colBool(stored['favorite'])) || entry.favorite;
    final dateAdded = entry.dateAdded > 0
        ? entry.dateAdded
        : (stored == null ? 0 : colInt(stored['date_added']));
    final seasonNumber = entry.seasonNumber != -1
        ? entry.seasonNumber
        : (stored == null ? -1.0 : colDouble(stored['season_number']));
    final genre = joinGenres(entry.genre);
    final initialized = sqlBool(entry.description != null);

    final int mediaId;
    if (stored == null) {
      // Unknown kinds become "other", as `MediaKind(rawValue:) ?? .other`.
      final kind = entry.kind >= 0 && entry.kind <= 3 ? entry.kind : 3;
      raw.execute(
        'INSERT INTO media (kind, source_id, url, title, description, genre, status, thumbnail_url, background_url, '
        'year, favorite, date_added, episode_flags, viewer_flags, update_strategy, initialized, last_update, '
        "parent_id, season_number, fetch_type, notes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NULL, ?, ?, '')",
        [
          kind,
          entry.source,
          entry.url,
          entry.title,
          entry.description,
          genre,
          entry.status,
          entry.thumbnailUrl, //
          entry.backgroundUrl,
          entry.year,
          sqlBool(favorite),
          dateAdded,
          entry.episodeFlags,
          entry.viewerFlags,
          entry.updateStrategy, initialized, seasonNumber, entry.fetchType,
        ],
      );
      mediaId = raw.lastInsertRowId;
    } else {
      mediaId = colInt(stored['_id']);
      if (!colBool(stored['initialized'])) {
        raw.execute(
          'UPDATE media SET title = ?, description = ?, genre = ?, status = ?, thumbnail_url = ?, '
          'background_url = ?, year = ?, initialized = ? WHERE _id = ?',
          [
            entry.title.isEmpty ? stored['title'] : entry.title,
            entry.description,
            genre,
            entry.status, //
            entry.thumbnailUrl ?? stored['thumbnail_url'],
            entry.backgroundUrl ?? stored['background_url'],
            entry.year ?? stored['year'], initialized, mediaId,
          ],
        );
      }
      raw.execute(
        'UPDATE media SET favorite = ?, date_added = ?, episode_flags = ?, viewer_flags = ?, update_strategy = ?, '
        'fetch_type = ?, season_number = ? WHERE _id = ?',
        [
          sqlBool(favorite),
          dateAdded,
          entry.episodeFlags,
          entry.viewerFlags,
          entry.updateStrategy, //
          entry.fetchType, seasonNumber, mediaId,
        ],
      );
    }

    // External ids: the last value per provider wins, replacing what is stored.
    final external = <String, String>{};
    for (final x in entry.externalIds) {
      external[x.provider] = x.value;
    }
    for (final MapEntry(key: provider, :value) in external.entries) {
      raw.execute(
        'INSERT OR REPLACE INTO media_external_id (media_id, provider, value) VALUES (?, ?, ?)',
        [mediaId, provider, value],
      );
    }

    // The later of the device's pin and the backup's (a restore never unpins).
    if (favorite) {
      LibraryPinStore.restore(raw, LibraryPinKind.media, mediaId, isNew: stored == null, backup: entry.pinnedAt);
    }

    final (:ids, :added) = _restoreEpisodes(raw, entry.episodes, mediaId, now);

    for (final order in entry.categories) {
      final categoryId = categoryIds[order];
      if (categoryId == null) continue;
      raw.execute(
        'INSERT OR IGNORE INTO media_categories (media_id, category_id) VALUES (?, ?)',
        [mediaId, categoryId],
      );
    }

    _upsertHistory(
      raw,
      entry.history,
      ids,
      'INSERT INTO media_history (episode_id, last_seen, watch_duration_ms) VALUES (?, ?, ?) '
      'ON CONFLICT(episode_id) DO UPDATE SET last_seen = MAX(last_seen, excluded.last_seen), '
      'watch_duration_ms = MAX(watch_duration_ms, excluded.watch_duration_ms)',
    );

    for (final t in entry.tracking) {
      raw.execute(
        'INSERT INTO media_track (media_id, tracker_id, remote_id, library_id, title, last_episode_seen, '
        'total_episodes, status, score, remote_url, start_date, finish_date, private) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          mediaId,
          t.syncId,
          t.mediaId,
          t.libraryId == 0 ? null : t.libraryId,
          t.title,
          t.lastEpisodeSeen, //
          t.totalEpisodes,
          t.status,
          t.score,
          t.trackingUrl,
          t.startedWatchingDate,
          t.finishedWatchingDate,
          sqlBool(t.isPrivate),
        ],
      );
    }
    return (mediaId, added);
  }

  ({Map<String, int> ids, int added}) _restoreEpisodes(
    Database raw,
    List<BackupEpisode> backups,
    int mediaId,
    int now,
  ) {
    final byUrl = <String, _StoredEpisode>{};
    for (final r in raw.select(
      'SELECT _id, url, seen, bookmark, filler, position_ms, duration_ms FROM media_episode '
      'WHERE media_id = ? ORDER BY _id',
      [mediaId],
    )) {
      byUrl.putIfAbsent(
        colString(r['url']),
        () => _StoredEpisode(
          id: colInt(r['_id']),
          seen: colBool(r['seen']),
          bookmark: colBool(r['bookmark']),
          filler: colBool(r['filler']),
          positionMs: colInt(r['position_ms']),
          durationMs: colInt(r['duration_ms']),
        ),
      );
    }
    var added = 0;
    for (final backup in backups) {
      final e = byUrl[backup.url];
      if (e != null) {
        e.seen = e.seen || backup.seen;
        e.bookmark = e.bookmark || backup.bookmark;
        e.filler = e.filler || backup.fillermark;
        if (!e.seen && backup.lastSecondSeen > e.positionMs) {
          e.positionMs = backup.lastSecondSeen;
        }
        if (backup.totalSeconds > e.durationMs) {
          e.durationMs = backup.totalSeconds;
        }
        raw.execute(
          'UPDATE media_episode SET seen = ?, bookmark = ?, filler = ?, position_ms = ?, duration_ms = ? WHERE _id = ?',
          [
            sqlBool(e.seen),
            sqlBool(e.bookmark),
            sqlBool(e.filler),
            e.positionMs,
            e.durationMs,
            e.id,
          ],
        );
      } else {
        final dateFetch = backup.dateFetch > 0 ? backup.dateFetch : now;
        raw.execute(
          'INSERT INTO media_episode (media_id, url, name, scanlator, episode_number, season_number, source_order, '
          'date_upload, date_fetch, seen, bookmark, filler, position_ms, duration_ms, summary, preview_url) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            mediaId,
            backup.url,
            backup.name,
            backup.scanlator,
            backup.episodeNumber,
            backup.seasonNumber, //
            backup.sourceOrder,
            backup.dateUpload,
            dateFetch,
            sqlBool(backup.seen),
            sqlBool(backup.bookmark),
            sqlBool(backup.fillermark),
            backup.lastSecondSeen,
            backup.totalSeconds,
            backup.summary,
            backup.previewUrl,
          ],
        );
        byUrl[backup.url] = _StoredEpisode(
          id: raw.lastInsertRowId,
          seen: backup.seen,
          bookmark: backup.bookmark,
          filler: backup.fillermark,
          positionMs: backup.lastSecondSeen,
          durationMs: backup.totalSeconds,
        );
        added++;
      }
    }
    return (
      ids: {for (final e in byUrl.entries) e.key: e.value.id},
      added: added,
    );
  }

  // MARK: Novels

  void _restoreNovelPart(
    Database raw,
    Backup backup,
    int now,
    RestoreResult result,
  ) {
    for (final source in backup.novelSources) {
      result.novelSources[source.sourceId] = source.name;
    }
    final categoryIds = _restoreCategories(
      raw,
      backup.novelCategories,
      'novel_category',
      'INSERT INTO novel_category (name, sort, flags) VALUES (?, ?, ?)',
      () => result.novelCategoriesCreated++,
    );
    for (final entry in backup.novels) {
      result.novelSources.putIfAbsent(entry.source, () => '');
      try {
        final added = inSavepoint(
          raw,
          () => _restoreNovel(raw, entry, categoryIds, now),
        );
        result.novelsRestored++;
        result.novelChaptersAdded += added;
      } catch (e) {
        result.errors.add('${entry.title}: ${_describe(e)}');
        result.failedTitles.add(entry.title);
      }
    }
    for (final repo
        in backup.extras?.novelRepos ?? const <BackupNovelSourceRepo>[]) {
      if (repo.url.isEmpty) continue;
      raw.execute(
        "INSERT OR IGNORE INTO novel_source_repo (url, name, kind, added_at, position) VALUES (?, ?, 'lnreader', ?, "
        '(SELECT COALESCE(MAX(position), -1) + 1 FROM novel_source_repo))',
        [repo.url, repo.name, now],
      );
      result.novelReposAdded += raw.updatedRows;
    }
    // IReader indexes come in `mangaRepos` (kind `ireader`) and join the novel repos, where their JS sources run.
    for (final repo in backup.extras?.mangaRepos ?? const <BackupMangaSourceRepo>[]) {
      final url = repo.url.trim();
      if (repo.kind != BackupMangaSourceRepo.kindIReader || url.isEmpty) continue;
      raw.execute(
        "INSERT OR IGNORE INTO novel_source_repo (url, name, kind, added_at, position) VALUES (?, ?, 'ireader', ?, "
        '(SELECT COALESCE(MAX(position), -1) + 1 FROM novel_source_repo))',
        [url, repo.name, now],
      );
      result.novelReposAdded += raw.updatedRows;
    }
    final extras = backup.extras;
    if (extras != null &&
        extras.settings.isNotEmpty &&
        result.settings.isEmpty) {
      result.settings = extras.settings;
    }
  }

  /// Returns the number of chapters added.
  int _restoreNovel(
    Database raw,
    BackupNovel entry,
    Map<int, int> categoryIds,
    int now,
  ) {
    final stored = raw.select(
      'SELECT _id, title, cover_url, favorite, initialized, date_added, file_sha256 FROM novel '
      'WHERE source_id = ? AND url = ?',
      [entry.source, entry.url],
    ).firstOrNull;
    final favorite =
        (stored != null && colBool(stored['favorite'])) || entry.favorite;
    final dateAdded = entry.dateAdded > 0
        ? entry.dateAdded
        : (stored == null ? 0 : colInt(stored['date_added']));
    // Unknown kinds become web novels, as `NovelKind(rawValue:) ?? .web`.
    final kind = entry.kind >= 0 && entry.kind <= 2 ? entry.kind : 0;
    final genre = joinGenres(entry.genres);
    const shaPrefix = 'sha256:';
    final sha = kind == 2 && entry.url.startsWith(shaPrefix)
        ? entry.url.substring(shaPrefix.length)
        : null;
    final initialized = sqlBool(entry.description != null);

    final int novelId;
    if (stored == null) {
      raw.execute(
        'INSERT INTO novel (source_id, url, title, author, artist, description, genre, status, cover_url, kind, '
        'favorite, date_added, last_update, initialized, viewer_flags, chapter_flags, file_sha256) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 0, ?)',
        [
          entry.source,
          entry.url,
          entry.title,
          entry.author,
          entry.artist,
          entry.description,
          genre, //
          entry.status,
          entry.coverUrl,
          kind,
          sqlBool(favorite),
          dateAdded,
          initialized,
          entry.viewerFlags,
          sha,
        ],
      );
      novelId = raw.lastInsertRowId;
    } else {
      novelId = colInt(stored['_id']);
      if (!colBool(stored['initialized'])) {
        raw.execute(
          'UPDATE novel SET title = ?, author = ?, artist = ?, description = ?, genre = ?, status = ?, '
          'cover_url = ?, initialized = ? WHERE _id = ?',
          [
            entry.title.isEmpty ? stored['title'] : entry.title,
            entry.author,
            entry.artist,
            entry.description, //
            genre,
            entry.status,
            entry.coverUrl ?? stored['cover_url'],
            initialized,
            novelId,
          ],
        );
      }
      raw.execute(
        'UPDATE novel SET favorite = ?, date_added = ?, kind = ?, viewer_flags = ?, '
        'file_sha256 = COALESCE(file_sha256, ?) WHERE _id = ?',
        [sqlBool(favorite), dateAdded, kind, entry.viewerFlags, sha, novelId],
      );
    }

    for (final x in entry.externalIds) {
      raw.execute(
        'INSERT OR REPLACE INTO novel_external_id (novel_id, provider, value) VALUES (?, ?, ?)',
        [novelId, x.provider, x.value],
      );
    }

    // The later of the device's pin and the backup's (a restore never unpins).
    if (favorite) {
      LibraryPinStore.restore(raw, LibraryPinKind.novel, novelId, isNew: stored == null, backup: entry.pinnedAt);
    }

    final (:ids, :added) = _restoreNovelChapters(
      raw,
      entry.chapters,
      novelId,
      now,
    );

    for (final order in entry.categories) {
      final categoryId = categoryIds[order];
      if (categoryId == null) continue;
      raw.execute(
        'INSERT OR IGNORE INTO novel_categories (novel_id, category_id) VALUES (?, ?)',
        [novelId, categoryId],
      );
    }

    _upsertHistory(
      raw,
      entry.history,
      ids,
      'INSERT INTO novel_history (chapter_id, last_read, read_duration_ms) VALUES (?, ?, ?) '
      'ON CONFLICT(chapter_id) DO UPDATE SET last_read = MAX(last_read, excluded.last_read), '
      'read_duration_ms = MAX(read_duration_ms, excluded.read_duration_ms)',
    );

    for (final t in entry.tracks) {
      raw.execute(
        'INSERT INTO novel_track (novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, '
        'total_chapters, status, score, remote_url, start_date, finish_date, private) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          novelId,
          t.syncId,
          t.remoteId,
          t.libraryId == 0 ? null : t.libraryId,
          t.title,
          t.lastChapterRead, //
          t.totalChapters,
          t.status,
          t.score,
          t.trackingUrl,
          t.startedReadingDate,
          t.finishedReadingDate,
          sqlBool(t.isPrivate),
        ],
      );
    }

    _restoreAnnotations(raw, novelId, entry.annotations);
    return added;
  }

  ({Map<String, int> ids, int added}) _restoreNovelChapters(
    Database raw,
    List<BackupNovelChapter> backups,
    int novelId,
    int now,
  ) {
    final byUrl = <String, _StoredNovelChapter>{};
    for (final r in raw.select(
      'SELECT _id, url, read, bookmark, locator, progress, last_read FROM novel_chapter WHERE novel_id = ? ORDER BY _id',
      [novelId],
    )) {
      byUrl.putIfAbsent(
        colString(r['url']),
        () => _StoredNovelChapter(
          id: colInt(r['_id']),
          read: colBool(r['read']),
          bookmark: colBool(r['bookmark']),
          locator: r['locator'] as String?,
          progress: colDouble(r['progress']),
          lastRead: colInt(r['last_read']),
        ),
      );
    }
    var added = 0;
    for (var index = 0; index < backups.length; index++) {
      final backup = backups[index];
      final c = byUrl[backup.url];
      if (c != null) {
        c.read = c.read || backup.read;
        c.bookmark = c.bookmark || backup.bookmark;
        final backupHasPosition = backup.locator != null || backup.progress > 0;
        final localHasPosition = c.locator != null || c.progress > 0;
        if (backupHasPosition &&
            (backup.lastRead > c.lastRead || !localHasPosition)) {
          c.locator = backup.locator;
          c.progress = backup.progress;
          if (backup.lastRead > c.lastRead) c.lastRead = backup.lastRead;
        }
        raw.execute(
          'UPDATE novel_chapter SET read = ?, bookmark = ?, locator = ?, progress = ?, last_read = ? WHERE _id = ?',
          [
            sqlBool(c.read),
            sqlBool(c.bookmark),
            c.locator,
            c.progress,
            c.lastRead,
            c.id,
          ],
        );
      } else {
        final dateFetch = backup.dateFetch > 0 ? backup.dateFetch : now;
        raw.execute(
          'INSERT INTO novel_chapter (novel_id, url, name, number, volume, source_order, date_upload, date_fetch, '
          'read, bookmark, locator, progress, last_read) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            novelId,
            backup.url,
            backup.name,
            backup.number,
            novelVolumeNumber(backup.volume),
            index, //
            backup.dateUpload,
            dateFetch,
            sqlBool(backup.read),
            sqlBool(backup.bookmark),
            backup.locator,
            backup.progress, backup.lastRead,
          ],
        );
        byUrl[backup.url] = _StoredNovelChapter(
          id: raw.lastInsertRowId,
          read: backup.read,
          bookmark: backup.bookmark,
          locator: backup.locator,
          progress: backup.progress,
          lastRead: backup.lastRead,
        );
        added++;
      }
    }
    return (
      ids: {for (final e in byUrl.entries) e.key: e.value.id},
      added: added,
    );
  }

  /// The highest annotation colour index (`contracts/fixtures/novels/annotations`).
  static const maxAnnotationColor = 3;

  /// The longest annotation text kept, in characters.
  static const maxAnnotationText = 1000;

  /// Annotations with an unknown kind or colour, an empty chapter url or locator are skipped; the rest merge by
  /// (chapter url, locator, kind), the side with the later `updated_at` winning colour, text, note and
  /// `updated_at` (a tie keeps the local row); `created_at` keeps the earlier non-zero value.
  static void _restoreAnnotations(
    Database raw,
    int novelId,
    List<BackupNovelAnnotation> annotations,
  ) {
    for (final b in annotations) {
      if (b.kind < 0 || b.kind > 1) continue;
      if (b.color < 0 ||
          b.color > maxAnnotationColor ||
          b.chapterUrl.isEmpty ||
          b.locator.isEmpty) {
        continue;
      }
      final runes = b.text.runes;
      final text = runes.length > maxAnnotationText
          ? String.fromCharCodes(runes.take(maxAnnotationText))
          : b.text;
      final stored = raw.select(
        'SELECT _id, created_at, updated_at FROM novel_annotation '
        'WHERE novel_id = ? AND chapter_url = ? AND locator = ? AND kind = ?',
        [novelId, b.chapterUrl, b.locator, b.kind],
      ).firstOrNull;
      if (stored == null) {
        raw.execute(
          'INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, created_at, '
          'updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            novelId,
            b.chapterUrl,
            b.locator,
            b.kind,
            b.color,
            text,
            b.note,
            b.createdAt,
            b.updatedAt,
          ],
        );
        continue;
      }
      final storedCreated = colInt(stored['created_at']);
      final created = storedCreated == 0
          ? b.createdAt
          : b.createdAt == 0
          ? storedCreated
          : (storedCreated < b.createdAt ? storedCreated : b.createdAt);
      if (b.updatedAt > colInt(stored['updated_at'])) {
        raw.execute(
          'UPDATE novel_annotation SET color = ?, text = ?, note = ?, updated_at = ?, created_at = ? WHERE _id = ?',
          [b.color, text, b.note, b.updatedAt, created, stored['_id']],
        );
      } else {
        raw.execute(
          'UPDATE novel_annotation SET created_at = ? WHERE _id = ?',
          [created, stored['_id']],
        );
      }
    }
  }
}

class _StoredChapter {
  _StoredChapter({
    required this.id,
    required this.read,
    required this.bookmark,
    required this.lastPageRead,
    required this.pagesLeft,
    required this.dateFetch,
  });

  final int id;
  bool read;
  bool bookmark;
  int lastPageRead;
  int pagesLeft;
  int dateFetch;
}

class _StoredEpisode {
  _StoredEpisode({
    required this.id,
    required this.seen,
    required this.bookmark,
    required this.filler,
    required this.positionMs,
    required this.durationMs,
  });

  final int id;
  bool seen;
  bool bookmark;
  bool filler;
  int positionMs;
  int durationMs;
}

class _StoredNovelChapter {
  _StoredNovelChapter({
    required this.id,
    required this.read,
    required this.bookmark,
    required this.locator,
    required this.progress,
    required this.lastRead,
  });

  final int id;
  bool read;
  bool bookmark;
  String? locator;
  double progress;
  int lastRead;
}
