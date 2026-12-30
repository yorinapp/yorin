/// Reads the native Android app's SQLDelight databases (`tachiyomi.db` schema 21, `media.db`, `novel.db`) into a
/// [Backup] plus the few columns a backup does not carry, so the restore that iOS and desktop already pass the
/// fixtures with writes them into the canonical schema (docs/flutter-rewrite.md section 3: "converting table by
/// table loses nothing that the backup format does not also lose"; the extra columns are put back by
/// [LegacyPatches]).
///
/// The mapping follows the Android app's own backup creators (`MangaBackupCreator`, `AnimeBackupCreator`,
/// `NovelBackupCreator`) with every option on, full chapter and episode lists, and every entry that has any user
/// state (in the library, read, watched, tracked or annotated), not just the library.
///
/// The databases opened here are the importer's private copies, never the old files. No Flutter imports.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../../domain/library_pins.dart';
import '../backup/backup.dart';
import '../backup/backup_export.dart' show stremioSourceId;
import '../backup/backup_sql.dart' show novelVolumeName, remoteCover;
import 'import_models.dart';
import '../../l10n/l10n.dart';

/// The schema version the last native Android release leaves `tachiyomi.db` at (SQLDelight's `user_version`): 22
/// with `manga_pin` (migration 21).
const legacyMangaSchemaVersion = 22;

/// Columns the backup format has no field for, restored by matching (source, url) after the restore.
class LegacyPatches {
  final manga = <MangaPatch>[];
  final media = <MediaPatch>[];
  final novels = <NovelPatch>[];

  /// `novel_chapter.downloaded` by (novel source, novel url) → the chapters, with the old ids that name their saved
  /// HTML (`files/novels/downloads/<novel id>/<chapter id>.html`).
  final downloadedNovelChapters = <(int, String), List<LegacyNovelDownload>>{};

  /// The folder sync's change stamps (`sync_changes`, `media_sync_changes`, `novel_sync_changes`): the same tables
  /// and keys on both apps, so they move as they are and the imported data keeps the times it really changed.
  final syncStamps = <({String table, String entity, String key, String field, int updatedAt})>[];

  /// The devices that last moved each position (`*sync_position_devices`).
  final positionDevices = <({String table, String key, String deviceId, String deviceName, int updatedAt})>[];

  /// Each category's sync identity, by the canonical table it lands in (`categories`, `media_category`,
  /// `novel_category`), so a category the import creates keeps the uuid other devices know it by.
  final categoryUuids = <({String table, String name, String uuid})>[];

  /// Source id → language, from the old `source` table.
  final sourceLanguages = <int, String>{};

  /// `media_mapping` rows (provider, catalog id, source id, url, updated at).
  final mediaMappings = <({String provider, String catalogId, int sourceId, String url, int updatedAt})>[];

  /// `title_alias` rows, copied as they are.
  final titleAliases =
      <({String titleKey, String kind, String? english, String source, int? remoteId, int fetchedAt})>[];

  /// Novel source repos of kinds the backup leaves out (anything but `lnreader`).
  final novelRepos = <({String url, String name, String kind, int addedAt, int position})>[];

  /// The manga's notes by series (source, url): Android keeps the personal note there.
  final mangaNotes = <(int, String), String>{};
}

/// A downloaded novel chapter on Android.
typedef LegacyNovelDownload = ({String url, int oldNovelId, int oldChapterId});

class MangaPatch {
  MangaPatch({required this.source, required this.url, required this.lastUpdate, required this.initialized, this.memo});

  final int source;
  final String url;
  final int lastUpdate;
  final bool initialized;

  /// The JSON object of `remote_memo`, when it has content.
  final String? memo;
}

class MediaPatch {
  MediaPatch({
    required this.source,
    required this.url,
    required this.lastUpdate,
    required this.initialized,
    required this.notes,
  });

  final int source;
  final String url;
  final int lastUpdate;
  final bool initialized;
  final String notes;
}

class NovelPatch {
  NovelPatch({
    required this.source,
    required this.url,
    required this.lastUpdate,
    required this.initialized,
    required this.chapterFlags,
    this.filePath,
    this.fileSha256,
    this.localCover,
  });

  final int source;
  final String url;
  final int lastUpdate;
  final bool initialized;
  final int chapterFlags;

  /// An imported book's file in the app's files folder, which stays where it is.
  final String? filePath;
  final String? fileSha256;

  /// A cover kept as a local file (a backup drops those).
  final String? localCover;
}

/// Everything read from the old databases.
class LegacyData {
  LegacyData({required this.backup, required this.patches, required this.counts});

  final Backup backup;
  final LegacyPatches patches;
  final ImportCounts counts;

  bool get isEmpty =>
      backup.manga.isEmpty &&
      backup.categories.isEmpty &&
      backup.anime.isEmpty &&
      backup.animeCategories.isEmpty &&
      backup.novels.isEmpty &&
      backup.novelCategories.isEmpty &&
      backup.extensionRepos.isEmpty &&
      (backup.extras?.isEmpty ?? true) &&
      patches.novelRepos.isEmpty;
}

/// The three databases, each optional (an install that never opened novels has no `novel.db`).
class LegacyDatabases {
  LegacyDatabases({this.manga, this.media, this.novel});

  final Database? manga;
  final Database? media;
  final Database? novel;

  void dispose() {
    manga?.close();
    media?.close();
    novel?.close();
  }
}

/// Builds [LegacyData] from [LegacyDatabases].
class LegacyDatabaseReader {
  LegacyDatabaseReader(this.dbs, {this.onProgress});

  final LegacyDatabases dbs;
  final void Function(ImportStep step, int done, int total)? onProgress;

  static const _appId = ShioriExtras.androidAppId;

  LegacyData read() {
    final patches = LegacyPatches();
    final manga = dbs.manga == null ? null : _readManga(dbs.manga!, patches);
    final media = dbs.media == null ? null : _readMedia(dbs.media!, patches);
    final novels = dbs.novel == null ? null : _readNovels(dbs.novel!, patches);

    final extras = ShioriExtras(
      appId: _appId,
      stremioAddons: media?.addons ?? const [],
      mediaSourceRepos: media?.repos ?? const [],
      novelRepos: novels?.repos ?? const [],
    );
    final backup = Backup(
      manga: manga?.entries ?? const [],
      categories: manga?.categories ?? const [],
      sources: manga?.sources ?? const [],
      extensionRepos: manga?.extensionRepos ?? const [],
      anime: media?.entries ?? const [],
      animeCategories: media?.categories ?? const [],
      animeSources: media?.sources ?? const [],
      extras: extras.isEmpty ? null : extras,
      novels: novels?.entries ?? const [],
      novelCategories: novels?.categories ?? const [],
      novelSources: novels?.sources ?? const [],
    );
    return LegacyData(
      backup: backup,
      patches: patches,
      counts: ImportCounts(
        manga: manga?.entries.length ?? 0,
        chapters: manga?.chapterCount ?? 0,
        categories:
            (manga?.categories.length ?? 0) + (media?.categories.length ?? 0) + (novels?.categories.length ?? 0),
        tracks: (manga?.trackCount ?? 0) + (media?.trackCount ?? 0) + (novels?.trackCount ?? 0),
        media: media?.entries.length ?? 0,
        episodes: media?.episodeCount ?? 0,
        novels: novels?.entries.length ?? 0,
        novelChapters: novels?.chapterCount ?? 0,
        libraryManga: manga?.entries.where((m) => m.favorite).length ?? 0,
        libraryMedia: media?.entries.where((m) => m.favorite).length ?? 0,
        libraryNovels: novels?.entries.where((n) => n.favorite).length ?? 0,
      ),
    );
  }

  // MARK: Manga (tachiyomi.db)

  _MangaPart _readManga(Database db, LegacyPatches patches) {
    final version = db.select('PRAGMA user_version').first.values.first as int? ?? 0;
    if (!_hasTable(db, 'manga')) {
      if (_hasTable(db, 'mangas')) {
        throw LegacyDatabaseException(
          currentL10n().coreImportSchemaOlder(version, legacyMangaSchemaVersion),
        );
      }
      return _MangaPart.empty();
    }
    if (version > legacyMangaSchemaVersion) {
      throw LegacyDatabaseException(
        currentL10n().coreImportSchemaNewer(version, legacyMangaSchemaVersion),
      );
    }

    final categories = [
      for (final r in db.select(
        'SELECT id, name, `order` AS ord, flags FROM category WHERE id != 0 ORDER BY `order`, id',
      ))
        BackupCategory(name: r['name'] as String, order: _int(r['ord']), flags: _int(r['flags']), id: _int(r['id'])),
    ];
    _readSyncState(
      db,
      patches,
      categoryTable: 'category',
      idColumn: 'id',
      where: 'id != 0',
      target: 'categories',
      changes: 'sync_changes',
      devices: 'sync_position_devices',
    );

    final sources = <BackupSource>[];
    if (_hasTable(db, 'source')) {
      for (final r in db.select('SELECT id, name, language FROM source')) {
        sources.add(BackupSource(name: _str(r['name']), sourceId: _int(r['id'])));
        final lang = _str(r['language']);
        if (lang.isNotEmpty) patches.sourceLanguages[_int(r['id'])] = lang;
      }
    }

    final extensionRepos = !_hasTable(db, 'extension_store')
        ? const <BackupExtensionRepo>[]
        : [
            for (final r in db.select('SELECT * FROM extension_store ORDER BY index_url'))
              BackupExtensionRepo(
                indexUrl: r['index_url'] as String,
                name: _str(r['name']),
                badgeLabel: _strOrNull(r['badge_label']),
                signingKey: _str(r['signing_key']),
                contactWebsite: _str(r['contact_website']),
                contactDiscord: _strOrNull(r['contact_discord']),
                isLegacy: _bool(r['is_legacy']),
                extensionListUrl: _strOrNull(r['extension_list_url']),
              ),
          ];

    // Every entry with something of the user's: in the library, a chapter read or started, or history.
    final rows = db.select('''
      SELECT * FROM manga M
      WHERE M.user_favorite_at IS NOT NULL
        OR EXISTS (SELECT 1 FROM chapter C WHERE C.manga_id = M.id AND (C.user_read = 1 OR C.user_bookmark = 1 OR C.user_last_page_read > 0))
        OR EXISTS (SELECT 1 FROM history H WHERE H.manga_id = M.id)
        OR EXISTS (SELECT 1 FROM manga_track T WHERE T.manga_id = M.id)
      ORDER BY M.id
    ''');
    final ids = {for (final r in rows) _int(r['id'])};

    final chapters = <int, List<BackupChapter>>{};
    final chapterUrls = <int, String>{};
    for (final r in db.select('SELECT * FROM chapter ORDER BY manga_id, remote_order DESC, id')) {
      final mangaId = _int(r['manga_id']);
      if (!ids.contains(mangaId)) continue;
      chapterUrls[_int(r['id'])] = r['remote_url'] as String;
      (chapters[mangaId] ??= []).add(
        BackupChapter(
          url: r['remote_url'] as String,
          name: _str(r['remote_name']),
          scanlator: _strOrNull(r['remote_scanlator']),
          read: _bool(r['user_read']),
          bookmark: _bool(r['user_bookmark']),
          lastPageRead: _int(r['user_last_page_read']),
          dateFetch: _int(r['state_date_fetch']),
          dateUpload: _int(r['remote_date_upload']),
          chapterNumber: _double(r['remote_chapter_number']),
          sourceOrder: _int(r['remote_order']),
        ),
      );
    }

    final history = <int, List<BackupHistory>>{};
    for (final r in db.select('SELECT manga_id, chapter_id, read_at, read_duration FROM history ORDER BY id')) {
      final url = chapterUrls[_int(r['chapter_id'])];
      // A chapter removed since its history was read takes that history with it, as in Android's backups.
      if (url == null) continue;
      (history[_int(r['manga_id'])] ??= []).add(
        BackupHistory(url: url, lastRead: _int(r['read_at']), readDuration: _int(r['read_duration'])),
      );
    }

    final tracks = <int, List<BackupTracking>>{};
    var trackCount = 0;
    for (final r in db.select('SELECT * FROM manga_track ORDER BY manga_id, tracker_id')) {
      final mangaId = _int(r['manga_id']);
      if (!ids.contains(mangaId)) continue;
      trackCount++;
      (tracks[mangaId] ??= []).add(
        BackupTracking(
          syncId: _int(r['tracker_id']),
          mediaId: _int(r['remote_id']),
          libraryId: _int(r['library_id']),
          title: _str(r['title']),
          lastChapterRead: _double(r['last_chapter_read']),
          totalChapters: _int(r['total_chapters']),
          score: _double(r['score']),
          status: _int(r['status']),
          startedReadingDate: _int(r['start_date']),
          finishedReadingDate: _int(r['finish_date']),
          trackingUrl: _str(r['remote_url']),
          isPrivate: _bool(r['private']),
        ),
      );
    }

    final categoryOrders = <int, List<int>>{};
    for (final r in db.select(
      'SELECT MC.manga_id, C.`order` AS ord FROM manga_category MC JOIN category C ON C.id = MC.category_id '
      'WHERE C.id != 0 ORDER BY C.`order`',
    )) {
      (categoryOrders[_int(r['manga_id'])] ??= []).add(_int(r['ord']));
    }

    final pins = _readPins(db, 'manga_pin', 'manga_id');

    final excluded = <int, List<String>>{};
    if (_hasTable(db, 'excluded_scanlator')) {
      for (final r in db.select('SELECT manga_id, scanlator FROM excluded_scanlator ORDER BY scanlator')) {
        (excluded[_int(r['manga_id'])] ??= []).add(r['scanlator'] as String);
      }
    }

    final entries = <BackupManga>[];
    var chapterCount = 0;
    for (final (i, r) in rows.indexed) {
      final id = _int(r['id']);
      final source = _int(r['source_id']);
      final url = r['remote_url'] as String;
      final favoriteAt = r['user_favorite_at'] as int?;
      final mangaChapters = chapters[id] ?? const <BackupChapter>[];
      chapterCount += mangaChapters.length;
      entries.add(
        BackupManga(
          source: source,
          url: url,
          title: _str(r['remote_title']),
          artist: _strOrNull(r['remote_artist']),
          author: _strOrNull(r['remote_author']),
          description: _strOrNull(r['remote_description']),
          genre: splitAndroidList(r['remote_genre'] as String?),
          status: _int(r['remote_status']),
          thumbnailUrl: _strOrNull(r['remote_cover']),
          favorite: favoriteAt != null,
          pinnedAt: favoriteAt != null ? pins[id] ?? 0 : 0,
          dateAdded: favoriteAt ?? 0,
          viewerFlags: _int(r['user_reader_flags']),
          chapterFlags: _int(r['user_chapter_flags']),
          updateStrategy: _int(r['remote_update_strategy']),
          notes: _str(r['user_notes']),
          initialized: _bool(r['state_initialized']),
          nextUpdate: _int(r['state_chapter_next_update']),
          chapters: mangaChapters,
          categories: categoryOrders[id] ?? const [],
          tracking: tracks[id] ?? const [],
          history: history[id] ?? const [],
          excludedScanlators: excluded[id] ?? const [],
        ),
      );
      patches.manga.add(
        MangaPatch(
          source: source,
          url: url,
          lastUpdate: _int(r['state_chapter_last_update']),
          initialized: _bool(r['state_initialized']),
          memo: _memo(r['remote_memo']),
        ),
      );
      final notes = _str(r['user_notes']).trim();
      if (notes.isNotEmpty) patches.mangaNotes[(source, url)] = notes;
      if (i % 50 == 0) onProgress?.call(ImportStep.readingLibrary, i, rows.length);
    }
    onProgress?.call(ImportStep.readingLibrary, rows.length, rows.length);

    return _MangaPart(
      entries: entries,
      categories: categories,
      sources: [
        for (final s in sources)
          if (entries.any((e) => e.source == s.sourceId) || s.name.isNotEmpty) s,
      ],
      extensionRepos: extensionRepos,
      chapterCount: chapterCount,
      trackCount: trackCount,
    );
  }

  // MARK: Media (media.db)

  _MediaPart _readMedia(Database db, LegacyPatches patches) {
    if (!_hasTable(db, 'media')) return _MediaPart.empty();

    final categories = !_hasTable(db, 'media_category')
        ? const <BackupCategory>[]
        : [
            for (final r in db.select(
              'SELECT id, name, `order` AS ord, flags, '
              "${_hasColumn(db, 'media_category', 'section') ? 'section' : 'NULL AS section'} "
              'FROM media_category ORDER BY `order`, id',
            ))
              BackupCategory(
                name: r['name'] as String,
                order: _int(r['ord']),
                flags: _int(r['flags']),
                id: _int(r['id']),
                section: MediaCategorySection.parse(_strOrNull(r['section']))?.name,
              ),
          ];

    _readSyncState(
      db,
      patches,
      categoryTable: 'media_category',
      idColumn: 'id',
      target: 'media_category',
      changes: 'media_sync_changes',
      devices: 'media_sync_position_devices',
    );

    final rows = db.select('''
      SELECT * FROM media M
      WHERE M.favorite = 1
        OR EXISTS (SELECT 1 FROM media_episode E WHERE E.media_id = M.id
                   AND (E.seen = 1 OR E.bookmark = 1 OR E.filler = 1 OR E.position_ms > 0))
        OR EXISTS (SELECT 1 FROM media_history H JOIN media_episode E ON E.id = H.episode_id WHERE E.media_id = M.id)
        OR EXISTS (SELECT 1 FROM media_track T WHERE T.media_id = M.id)
      ORDER BY M.id
    ''');
    final byId = {for (final r in db.select('SELECT id, parent_id FROM media')) _int(r['id']): r['parent_id'] as int?};
    final ids = {for (final r in rows) _int(r['id'])};
    // A season's show comes along, so the season keeps its place under it.
    final parents = <int>{};
    for (final id in ids) {
      var parent = byId[id];
      while (parent != null && !ids.contains(parent) && parents.add(parent)) {
        parent = byId[parent];
      }
    }
    final all = [
      ...rows,
      if (parents.isNotEmpty)
        ...db.select('SELECT * FROM media WHERE id IN (${List.filled(parents.length, '?').join(',')}) ORDER BY id', [
          ...parents,
        ]),
    ];
    final included = {...ids, ...parents};

    final episodes = <int, List<BackupEpisode>>{};
    final episodeUrls = <int, (int, String)>{};
    var episodeCount = 0;
    for (final r in db.select('SELECT * FROM media_episode ORDER BY media_id, source_order, id')) {
      final mediaId = _int(r['media_id']);
      if (!included.contains(mediaId)) continue;
      episodeUrls[_int(r['id'])] = (mediaId, r['url'] as String);
      episodeCount++;
      (episodes[mediaId] ??= []).add(
        BackupEpisode(
          url: r['url'] as String,
          name: _str(r['name']),
          scanlator: _strOrNull(r['scanlator']),
          seen: _bool(r['seen']),
          bookmark: _bool(r['bookmark']),
          // Android writes milliseconds into both fields (docs/media-backup-format.md).
          lastSecondSeen: _int(r['position_ms']),
          totalSeconds: _int(r['duration_ms']),
          dateFetch: _int(r['date_fetch']),
          dateUpload: _int(r['date_upload']),
          episodeNumber: _double(r['episode_number']),
          sourceOrder: _int(r['source_order']),
          fillermark: _bool(r['filler']),
          summary: _strOrNull(r['summary']),
          previewUrl: _strOrNull(r['preview_url']),
          seasonNumber: _double(r['season_number']),
        ),
      );
    }

    final history = <int, List<BackupHistory>>{};
    for (final r in db.select('SELECT episode_id, last_seen, watch_duration_ms FROM media_history ORDER BY id')) {
      final ref = episodeUrls[_int(r['episode_id'])];
      if (ref == null) continue;
      (history[ref.$1] ??= []).add(
        BackupHistory(url: ref.$2, lastRead: _int(r['last_seen']), readDuration: _int(r['watch_duration_ms'])),
      );
    }

    final tracks = <int, List<BackupAnimeTracking>>{};
    var trackCount = 0;
    for (final r in db.select('SELECT * FROM media_track ORDER BY media_id, tracker_id')) {
      final mediaId = _int(r['media_id']);
      if (!included.contains(mediaId)) continue;
      trackCount++;
      (tracks[mediaId] ??= []).add(
        BackupAnimeTracking(
          syncId: _int(r['tracker_id']),
          libraryId: _int(r['library_id']),
          mediaId: _int(r['remote_id']),
          trackingUrl: _str(r['remote_url']),
          title: _str(r['title']),
          lastEpisodeSeen: _double(r['last_episode_seen']),
          totalEpisodes: _int(r['total_episodes']),
          score: _double(r['score']),
          status: _int(r['status']),
          startedWatchingDate: _int(r['start_date']),
          finishedWatchingDate: _int(r['finish_date']),
          isPrivate: _bool(r['private']),
        ),
      );
    }

    final categoryOrders = <int, List<int>>{};
    if (_hasTable(db, 'media_categories')) {
      for (final r in db.select(
        'SELECT MC.media_id, C.`order` AS ord FROM media_categories MC JOIN media_category C ON C.id = MC.category_id '
        'ORDER BY C.`order`',
      )) {
        (categoryOrders[_int(r['media_id'])] ??= []).add(_int(r['ord']));
      }
    }

    final externalIds = <int, List<BackupExternalId>>{};
    final stremioRefs = <int, BackupStremioRef>{};
    if (_hasTable(db, 'media_external_id')) {
      for (final r in db.select(
        'SELECT media_id, provider, external_id FROM media_external_id ORDER BY media_id, provider',
      )) {
        final mediaId = _int(r['media_id']);
        final provider = r['provider'] as String;
        final value = r['external_id'] as String;
        // Android keeps a Stremio item's `stremio:<type>` id in this table (its backups move it to 7703, and its
        // restore puts it back). Yorin keeps it as an external id too (iOS StremioLibrary), so it stays one here
        // and also fills 7703.
        if (provider.startsWith(_stremioPrefix)) {
          stremioRefs.putIfAbsent(
            mediaId,
            () => BackupStremioRef(type: provider.substring(_stremioPrefix.length), id: value),
          );
        }
        (externalIds[mediaId] ??= []).add(BackupExternalId(provider: provider, value: value));
      }
    }

    final pins = _readPins(db, 'media_pin', 'media_id');

    final entries = <BackupAnime>[];
    final sourceIds = <int>{};
    for (final (i, r) in all.indexed) {
      final id = _int(r['id']);
      final source = _int(r['source_id']);
      final url = r['url'] as String;
      sourceIds.add(source);
      final parent = r['parent_id'] as int?;
      entries.add(
        BackupAnime(
          source: source,
          url: url,
          title: _str(r['title']),
          description: _strOrNull(r['description']),
          genre: splitAndroidList(r['genre'] as String?),
          status: _int(r['status']),
          thumbnailUrl: _strOrNull(r['thumbnail_url']),
          dateAdded: _int(r['date_added']),
          favorite: _bool(r['favorite']),
          pinnedAt: _bool(r['favorite']) ? pins[id] ?? 0 : 0,
          episodeFlags: _int(r['episode_flags']),
          viewerFlags: _int(r['viewer_flags']),
          updateStrategy: _int(r['update_strategy']),
          backgroundUrl: _strOrNull(r['background_url']),
          id: id,
          parentId: parent != null && included.contains(parent) ? parent : null,
          seasonNumber: _double(r['season_number']),
          fetchType: _int(r['fetch_type']),
          kind: _int(r['kind']),
          year: r['year'] as int?,
          episodes: episodes[id] ?? const [],
          history: history[id] ?? const [],
          categories: categoryOrders[id] ?? const [],
          tracking: tracks[id] ?? const [],
          externalIds: externalIds[id] ?? const [],
          stremioRef: stremioRefs[id],
        ),
      );
      patches.media.add(
        MediaPatch(
          source: source,
          url: url,
          lastUpdate: _int(r['last_update']),
          initialized: _bool(r['initialized']),
          notes: _str(r['notes']),
        ),
      );
      if (i % 50 == 0) onProgress?.call(ImportStep.readingMedia, i, all.length);
    }
    onProgress?.call(ImportStep.readingMedia, all.length, all.length);

    final addons = !_hasTable(db, 'stremio_addon')
        ? const <BackupStremioAddon>[]
        : [
            for (final r in db.select('SELECT * FROM stremio_addon ORDER BY position, transport_url'))
              // The CloudStream add-on's and a Yorin server's add-ons point at this device and come back with them.
              if (!_isManagedAddon(r['transport_url'] as String))
                BackupStremioAddon(
                  transportUrl: r['transport_url'] as String,
                  manifestJson: _str(r['manifest_json']),
                  position: _int(r['position']),
                  enabled: _bool(r['enabled']),
                  addedAt: _int(r['added_at']),
                ),
          ];
    final repos = !_hasTable(db, 'media_source_repo')
        ? const <BackupMediaSourceRepo>[]
        : [
            for (final r in db.select('SELECT * FROM media_source_repo ORDER BY url'))
              BackupMediaSourceRepo(
                url: r['url'] as String,
                name: _str(r['name']),
                kind: _str(r['kind']).isEmpty ? 'shiori' : _str(r['kind']),
                signingKey: _strOrNull(r['signing_key']),
              ),
          ];

    if (_hasTable(db, 'media_mapping')) {
      for (final r in db.select('SELECT * FROM media_mapping')) {
        patches.mediaMappings.add((
          provider: r['provider'] as String,
          catalogId: r['catalog_id'] as String,
          sourceId: _int(r['source_id']),
          url: r['url'] as String,
          updatedAt: _int(r['updated_at']),
        ));
      }
    }
    if (_hasTable(db, 'title_alias')) {
      for (final r in db.select('SELECT * FROM title_alias')) {
        patches.titleAliases.add((
          titleKey: r['title_key'] as String,
          kind: r['kind'] as String,
          english: _strOrNull(r['english']),
          source: _str(r['source']),
          remoteId: r['remote_id'] as int?,
          fetchedAt: _int(r['fetched_at']),
        ));
      }
    }

    return _MediaPart(
      entries: entries,
      categories: categories,
      sources: [
        for (final id in sourceIds.toList()..sort())
          BackupSource(name: id == stremioSourceId ? 'Stremio' : '', sourceId: id),
      ],
      addons: addons,
      repos: repos,
      episodeCount: episodeCount,
      trackCount: trackCount,
    );
  }

  // MARK: Novels (novel.db)

  _NovelPart _readNovels(Database db, LegacyPatches patches) {
    if (!_hasTable(db, 'novel')) return _NovelPart.empty();

    final categories = !_hasTable(db, 'novel_category')
        ? const <BackupCategory>[]
        : [
            for (final r in db.select('SELECT _id, name, sort, flags FROM novel_category ORDER BY sort, _id'))
              BackupCategory(
                name: r['name'] as String,
                order: _int(r['sort']),
                flags: _int(r['flags']),
                id: _int(r['_id']),
              ),
          ];

    _readSyncState(
      db,
      patches,
      categoryTable: 'novel_category',
      idColumn: '_id',
      target: 'novel_category',
      changes: 'novel_sync_changes',
      devices: 'novel_sync_position_devices',
    );

    final hasAnnotations = _hasTable(db, 'novel_annotation');
    final rows = db.select('''
      SELECT * FROM novel N
      WHERE N.favorite = 1
        OR EXISTS (SELECT 1 FROM novel_chapter C WHERE C.novel_id = N._id
                   AND (C.read = 1 OR C.bookmark = 1 OR C.progress > 0 OR C.downloaded = 1))
        OR EXISTS (SELECT 1 FROM novel_history H JOIN novel_chapter C ON C._id = H.chapter_id WHERE C.novel_id = N._id)
        OR EXISTS (SELECT 1 FROM novel_track T WHERE T.novel_id = N._id)
        ${hasAnnotations ? 'OR EXISTS (SELECT 1 FROM novel_annotation A WHERE A.novel_id = N._id)' : ''}
      ORDER BY N._id
    ''');
    final ids = {for (final r in rows) _int(r['_id'])};

    final chapters = <int, List<BackupNovelChapter>>{};
    final chapterUrls = <int, (int, String)>{};
    final downloaded = <int, List<LegacyNovelDownload>>{};
    var chapterCount = 0;
    for (final r in db.select('SELECT * FROM novel_chapter ORDER BY novel_id, source_order, _id')) {
      final novelId = _int(r['novel_id']);
      if (!ids.contains(novelId)) continue;
      final url = r['url'] as String;
      chapterUrls[_int(r['_id'])] = (novelId, url);
      chapterCount++;
      if (_bool(r['downloaded'])) {
        (downloaded[novelId] ??= []).add((url: url, oldNovelId: novelId, oldChapterId: _int(r['_id'])));
      }
      (chapters[novelId] ??= []).add(
        BackupNovelChapter(
          url: url,
          name: _str(r['name']),
          number: _double(r['number']),
          volume: novelVolumeName(_double(r['volume'])),
          read: _bool(r['read']),
          bookmark: _bool(r['bookmark']),
          locator: _strOrNull(r['locator']),
          progress: _double(r['progress']),
          dateFetch: _int(r['date_fetch']),
          dateUpload: _int(r['date_upload']),
          lastRead: _int(r['last_read']),
        ),
      );
    }

    final history = <int, List<BackupHistory>>{};
    for (final r in db.select('SELECT chapter_id, last_read, read_duration_ms FROM novel_history ORDER BY _id')) {
      final ref = chapterUrls[_int(r['chapter_id'])];
      if (ref == null) continue;
      (history[ref.$1] ??= []).add(
        BackupHistory(url: ref.$2, lastRead: _int(r['last_read']), readDuration: _int(r['read_duration_ms'])),
      );
    }

    final tracks = <int, List<BackupNovelTrack>>{};
    var trackCount = 0;
    for (final r in db.select('SELECT * FROM novel_track ORDER BY novel_id, tracker_id')) {
      final novelId = _int(r['novel_id']);
      if (!ids.contains(novelId)) continue;
      trackCount++;
      (tracks[novelId] ??= []).add(
        BackupNovelTrack(
          syncId: _int(r['tracker_id']),
          libraryId: _int(r['library_id']),
          remoteId: _int(r['remote_id']),
          trackingUrl: _str(r['remote_url']),
          title: _str(r['title']),
          lastChapterRead: _double(r['last_chapter_read']),
          totalChapters: _int(r['total_chapters']),
          score: _double(r['score']),
          status: _int(r['status']),
          startedReadingDate: _int(r['start_date']),
          finishedReadingDate: _int(r['finish_date']),
          isPrivate: _bool(r['private']),
        ),
      );
    }

    final categoryOrders = <int, List<int>>{};
    if (_hasTable(db, 'novel_categories')) {
      for (final r in db.select(
        'SELECT NC.novel_id, C.sort FROM novel_categories NC JOIN novel_category C ON C._id = NC.category_id ORDER BY C.sort',
      )) {
        (categoryOrders[_int(r['novel_id'])] ??= []).add(_int(r['sort']));
      }
    }

    final externalIds = <int, List<BackupExternalId>>{};
    if (_hasTable(db, 'novel_external_id')) {
      for (final r in db.select(
        'SELECT novel_id, provider, value FROM novel_external_id ORDER BY novel_id, provider',
      )) {
        (externalIds[_int(r['novel_id'])] ??= []).add(
          BackupExternalId(provider: r['provider'] as String, value: r['value'] as String),
        );
      }
    }

    final annotations = <int, List<BackupNovelAnnotation>>{};
    if (hasAnnotations) {
      for (final r in db.select('SELECT * FROM novel_annotation ORDER BY novel_id, _id')) {
        (annotations[_int(r['novel_id'])] ??= []).add(
          BackupNovelAnnotation(
            chapterUrl: r['chapter_url'] as String,
            locator: r['locator'] as String,
            kind: _int(r['kind']),
            color: _int(r['color']),
            text: _str(r['text']),
            note: _str(r['note']),
            createdAt: _int(r['created_at']),
            updatedAt: _int(r['updated_at']),
          ),
        );
      }
    }

    final pins = _readPins(db, 'novel_pin', 'novel_id');

    final entries = <BackupNovel>[];
    final sourceIds = <int>{};
    for (final (i, r) in rows.indexed) {
      final id = _int(r['_id']);
      final source = _int(r['source_id']);
      final url = r['url'] as String;
      sourceIds.add(source);
      final cover = _strOrNull(r['cover_url']);
      final remote = remoteCover(cover);
      entries.add(
        BackupNovel(
          source: source,
          url: url,
          title: _str(r['title']),
          author: _nonEmpty(r['author']),
          artist: _nonEmpty(r['artist']),
          description: _nonEmpty(r['description']),
          genres: splitNovelGenres(r['genre'] as String?),
          status: _int(r['status']),
          coverUrl: remote,
          kind: _int(r['kind']),
          dateAdded: _int(r['date_added']),
          favorite: _bool(r['favorite']),
          pinnedAt: _bool(r['favorite']) ? pins[id] ?? 0 : 0,
          viewerFlags: _int(r['viewer_flags']),
          categories: categoryOrders[id] ?? const [],
          chapters: chapters[id] ?? const [],
          history: history[id] ?? const [],
          tracks: tracks[id] ?? const [],
          externalIds: externalIds[id] ?? const [],
          annotations: annotations[id] ?? const [],
        ),
      );
      patches.novels.add(
        NovelPatch(
          source: source,
          url: url,
          lastUpdate: _int(r['last_update']),
          initialized: _bool(r['initialized']),
          chapterFlags: _int(r['chapter_flags']),
          filePath: _strOrNull(r['file_path']),
          fileSha256: _strOrNull(r['file_sha256']),
          localCover: remote == null && cover != null && cover.trim().isNotEmpty ? cover : null,
        ),
      );
      if (downloaded[id] case final chapters?) patches.downloadedNovelChapters[(source, url)] = chapters;
      if (i % 50 == 0) onProgress?.call(ImportStep.readingNovels, i, rows.length);
    }
    onProgress?.call(ImportStep.readingNovels, rows.length, rows.length);

    final repos = <BackupNovelSourceRepo>[];
    if (_hasTable(db, 'novel_source_repo')) {
      for (final r in db.select('SELECT * FROM novel_source_repo ORDER BY position, _id')) {
        final kind = _str(r['kind']);
        if (kind == 'lnreader' || kind.isEmpty) {
          repos.add(BackupNovelSourceRepo(url: r['url'] as String, name: _str(r['name'])));
        } else {
          patches.novelRepos.add((
            url: r['url'] as String,
            name: _str(r['name']),
            kind: kind,
            addedAt: _int(r['added_at']),
            position: _int(r['position']),
          ));
        }
      }
    }

    return _NovelPart(
      entries: entries,
      categories: categories,
      sources: [for (final id in sourceIds.toList()..sort()) BackupSource(name: '', sourceId: id)],
      repos: repos,
      chapterCount: chapterCount,
      trackCount: trackCount,
    );
  }

  // MARK: Helpers

  static const _stremioPrefix = 'stremio:';

  static bool _isManagedAddon(String url) =>
      url.startsWith('cloudstream-addon://') || url.startsWith('yorin-server://');

  /// The change stamps, position devices and category uuids of one old database.
  static void _readSyncState(
    Database db,
    LegacyPatches patches, {
    required String categoryTable,
    required String idColumn,
    required String target,
    required String changes,
    required String devices,
    String where = '1',
  }) {
    if (_hasTable(db, categoryTable) && _hasColumn(db, categoryTable, 'sync_uuid')) {
      for (final r in db.select('SELECT name, sync_uuid FROM $categoryTable WHERE $where ORDER BY $idColumn')) {
        final uuid = r['sync_uuid'];
        if (uuid is String && uuid.isNotEmpty) {
          patches.categoryUuids.add((table: target, name: r['name'] as String, uuid: uuid));
        }
      }
    }
    if (_hasTable(db, changes)) {
      for (final r in db.select('SELECT entity, key, field, updated_at FROM $changes')) {
        patches.syncStamps.add((
          table: changes,
          entity: r['entity'] as String,
          key: r['key'] as String,
          field: r['field'] as String,
          updatedAt: _int(r['updated_at']),
        ));
      }
    }
    if (_hasTable(db, devices)) {
      for (final r in db.select('SELECT key, device_id, device_name, updated_at FROM $devices')) {
        patches.positionDevices.add((
          table: devices,
          key: r['key'] as String,
          deviceId: _str(r['device_id']),
          deviceName: _str(r['device_name']),
          updatedAt: _int(r['updated_at']),
        ));
      }
    }
  }

  /// Pin times by title id from Android's `manga_pin`, `media_pin` or `novel_pin` (absent on a database from before
  /// pins: none).
  static Map<int, int> _readPins(Database db, String table, String idColumn) {
    if (!_hasTable(db, table)) return const {};
    return {
      for (final r in db.select('SELECT $idColumn, pinned_at FROM $table'))
        _int(r[idColumn]): LibraryPins.pinnedAt(_int(r['pinned_at'])),
    };
  }

  static bool _hasColumn(Database db, String table, String column) =>
      db.select('PRAGMA table_info($table)').any((r) => r['name'] == column);

  static bool _hasTable(Database db, String name) =>
      db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [name]).isNotEmpty;

  static int _int(Object? v) => switch (v) {
    null => 0,
    final int i => i,
    final num n => n.toInt(),
    final String s => int.tryParse(s) ?? 0,
    _ => 0,
  };

  static double _double(Object? v) => switch (v) {
    null => 0,
    final num n => n.toDouble(),
    final String s => double.tryParse(s) ?? 0,
    _ => 0,
  };

  static bool _bool(Object? v) => _int(v) != 0;
  static String _str(Object? v) => v is String ? v : (v == null ? '' : '$v');
  static String? _strOrNull(Object? v) => v is String ? v : null;
  static String? _nonEmpty(Object? v) => v is String && v.isNotEmpty ? v : null;

  /// `remote_memo`: a JSON object as UTF-8 bytes (`MemoColumnAdapter`); null when empty or unreadable.
  static String? _memo(Object? v) {
    final String text;
    if (v is List<int>) {
      try {
        text = utf8.decode(v);
      } on FormatException {
        return null;
      }
    } else if (v is String) {
      text = v;
    } else {
      return null;
    }
    try {
      final json = jsonDecode(text);
      return json is Map && json.isNotEmpty ? jsonEncode(json) : null;
    } on FormatException {
      return null;
    }
  }
}

/// A `List<String>` column as Android's `StringListColumnAdapter` and `toGenreList` store it (", " separated).
List<String> splitAndroidList(String? stored) {
  if (stored == null || stored.isEmpty) return const [];
  return [
    for (final part in stored.split(', '))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

/// Novel genres as `NovelMappers.toGenreList` reads them (split on ',').
List<String> splitNovelGenres(String? stored) {
  if (stored == null || stored.isEmpty) return const [];
  return [
    for (final part in stored.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

class _MangaPart {
  _MangaPart({
    required this.entries,
    required this.categories,
    required this.sources,
    required this.extensionRepos,
    required this.chapterCount,
    required this.trackCount,
  });

  factory _MangaPart.empty() => _MangaPart(
    entries: const [],
    categories: const [],
    sources: const [],
    extensionRepos: const [],
    chapterCount: 0,
    trackCount: 0,
  );

  final List<BackupManga> entries;
  final List<BackupCategory> categories;
  final List<BackupSource> sources;
  final List<BackupExtensionRepo> extensionRepos;
  final int chapterCount;
  final int trackCount;
}

class _MediaPart {
  _MediaPart({
    required this.entries,
    required this.categories,
    required this.sources,
    required this.addons,
    required this.repos,
    required this.episodeCount,
    required this.trackCount,
  });

  factory _MediaPart.empty() => _MediaPart(
    entries: const [],
    categories: const [],
    sources: const [],
    addons: const [],
    repos: const [],
    episodeCount: 0,
    trackCount: 0,
  );

  final List<BackupAnime> entries;
  final List<BackupCategory> categories;
  final List<BackupSource> sources;
  final List<BackupStremioAddon> addons;
  final List<BackupMediaSourceRepo> repos;
  final int episodeCount;
  final int trackCount;
}

class _NovelPart {
  _NovelPart({
    required this.entries,
    required this.categories,
    required this.sources,
    required this.repos,
    required this.chapterCount,
    required this.trackCount,
  });

  factory _NovelPart.empty() => _NovelPart(
    entries: const [],
    categories: const [],
    sources: const [],
    repos: const [],
    chapterCount: 0,
    trackCount: 0,
  );

  final List<BackupNovel> entries;
  final List<BackupCategory> categories;
  final List<BackupSource> sources;
  final List<BackupNovelSourceRepo> repos;
  final int chapterCount;
  final int trackCount;
}
