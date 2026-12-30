/// Building a backup from the database, as iOS `AppDatabase.createBackup` + `addMedia` + `addNovels` do
/// (`BackupService.swift`, `MediaBackupCreate.swift`, `NovelBackup.swift`).
///
/// What goes in: the library manga (`favorite = 1`) with chapters, category orders, tracking and history; every
/// category; the names of the library's sources (the `sources` table, overridden by names the app passes in); the
/// media library with episodes (only those with state unless [BackupExportOptions.fullEpisodeLists]), history,
/// tracks, external ids, season links and Stremio refs; the novel library likewise; the Binge queue and the
/// extras (Stremio add-ons, media repos, novel repos, manga repos, settings). Like iOS, `extensionRepos` (106) and
/// `cloudStreamRepos` (7705) stay empty: iOS has no APK repos and no CloudStream.
///
/// Row order is part of the bytes; the queries spell out the orders iOS' GRDB requests walk (desktop's
/// `export.rs` does the same): library rows and chapters by `_id`, categories by `sort`, manga tracks by
/// `sync_id`, episodes by `source_order`, media and novel tracks by `tracker_id`, external ids by `provider`,
/// add-ons by `position`, media repos by `url`, novel repos by `position, url`. No Flutter imports.
library;

import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../../domain/library_pins.dart';
import '../db/yorin_database.dart';
import 'backup.dart';
import 'backup_merge.dart' show distinctMangaRepos;
import 'backup_parts.dart';
import 'backup_sql.dart';

/// The source id of Stremio items: `md5("stremio/all/1")` as any Tachiyomi source id (iOS
/// `MediaRecord.stremioSourceID`).
const stremioSourceId = 8425771932667600381;

/// What a backup includes besides the manga, and what the app knows that the database doesn't (iOS
/// `MediaBackupOptions` plus `createBackup`'s `sourceNames`).
class BackupExportOptions {
  const BackupExportOptions({
    this.sourceNames = const {},
    this.fullEpisodeLists = false,
    this.mediaSourceNames = const {},
    this.settings = const [],
    this.includeNovels = true,
    this.fullChapterLists = false,
    this.novelSourceNames = const {},
    this.queue = const [],
    this.mangaRepos = const [],
    this.cloudStreamRepos = const [],
    this.parts,
  });

  /// Which parts to write (Android's Create backup screen); null writes the library as before: library series with
  /// everything on them, categories, media, novels and the extras.
  final BackupParts? parts;

  /// Manga source names by id (installed sources know theirs); they override the `sources` table.
  final Map<int, String> sourceNames;

  /// Every episode, not only those with state (seen, bookmark, filler, a position or history).
  final bool fullEpisodeLists;

  /// Media source names by id, for 503 (media sources have no table of names).
  final Map<int, String> mediaSourceNames;

  /// App preferences for `ShioriExtras.settings` (7700.5).
  final List<BackupSetting> settings;

  /// Novels (7701–7703) and the novel plugin repos go in the backup.
  final bool includeNovels;

  /// Every chapter of a novel, not only those with state (read, bookmark, locator, progress or history).
  final bool fullChapterLists;

  /// Novel source names by id, for 7703.
  final Map<int, String> novelSourceNames;

  /// The Binge queue for 7704, in order (the app holds it, not the database).
  final List<BackupQueueEntry> queue;

  /// The manga source repos for `ShioriExtras.mangaRepos` (the app keeps them in its preferences).
  final List<BackupMangaSourceRepo> mangaRepos;

  /// The CloudStream repositories added for the Android add-on, for 7705 (`cloudStreamReposToBackup`); none on iOS.
  final List<BackupCloudStreamRepo> cloudStreamRepos;
}

/// Builds backups from [db]. [appId] is `ShioriExtras.appId` (`BackupCodec.appId`).
class BackupExporter {
  BackupExporter(this.db, {required this.appId});

  final YorinDatabase db;
  final String appId;

  /// The whole backup, read in one go.
  Backup build([BackupExportOptions options = const BackupExportOptions()]) =>
      db.read((raw) {
        final parts = options.parts ?? const BackupParts(readEntries: false);
        final categories = [
          for (final r in raw.select(
            'SELECT _id, name, sort, flags FROM categories ORDER BY sort, _id',
          ))
            (
              id: colInt(r['_id']),
              category: BackupCategory(
                name: colString(r['name']),
                order: colInt(r['sort']),
                flags: colInt(r['flags']),
              ),
            ),
        ];
        final orderById = <int, int>{};
        for (final c in categories) {
          orderById.putIfAbsent(c.id, () => c.category.order);
        }

        final manga = <BackupManga>[];
        final sourceIds = <int>{};
        for (final r in parts.libraryEntries
            ? raw.select(
                // "All read entries" adds the series outside the library that have read chapters.
                'SELECT * FROM mangas WHERE favorite = 1 OR (? AND EXISTS '
                '(SELECT 1 FROM chapters c WHERE c.manga_id = mangas._id AND c.read = 1)) ORDER BY _id',
                [parts.readEntries ? 1 : 0],
              )
            : const <Row>[]) {
          final entry = _mangaEntry(raw, r, orderById, parts);
          sourceIds.add(entry.source);
          manga.add(entry);
        }
        final names = <int, String>{};
        for (final r in raw.select(
          'SELECT _id, name FROM sources ORDER BY rowid',
        )) {
          names.putIfAbsent(colInt(r['_id']), () => colString(r['name']));
        }
        names.addAll(options.sourceNames);
        final sources = [
          for (final id in sourceIds.toList()..sort())
            BackupSource(name: names[id] ?? '', sourceId: id),
        ];

        final media = parts.media ? _media(raw, options, parts) : (entries: <BackupAnime>[], categories: <BackupCategory>[], sources: <BackupSource>[]);
        final novels = options.includeNovels && parts.novels ? _novels(raw, options, parts) : null;
        final extras = ShioriExtras(
          appId: appId,
          stremioAddons: parts.media ? _stremioAddons(raw) : const [],
          mediaSourceRepos: parts.media ? _mediaRepos(raw) : const [],
          settings: parts.appSettings ? options.settings : const [],
          novelRepos: options.includeNovels && parts.novels ? _novelRepos(raw) : const [],
          mangaRepos: parts.extensionStores ? _mangaRepos(raw, options.mangaRepos) : const [],
        );
        return Backup(
          manga: manga,
          categories: parts.categories ? [for (final c in categories) c.category] : const [],
          sources: sources,
          anime: media.entries,
          animeCategories: media.categories,
          animeSources: media.sources,
          extras: extras.isEmpty ? null : extras,
          novels: novels?.entries ?? const [],
          novelCategories: novels?.categories ?? const [],
          novelSources: novels?.sources ?? const [],
          queue: parts.libraryEntries ? options.queue : const [],
          cloudStreamRepos: parts.extensionStores ? options.cloudStreamRepos : const [],
        );
      });

  // MARK: Manga

  BackupManga _mangaEntry(Database raw, Row r, Map<int, int> orderById, BackupParts parts) {
    final mangaId = colInt(r['_id']);
    final chapters = [
      if (parts.chapters)
      for (final c in raw.select(
        'SELECT url, name, scanlator, read, bookmark, last_page_read, date_fetch, date_upload, chapter_number, '
        'source_order, pages_left FROM chapters WHERE manga_id = ? ORDER BY _id',
        [mangaId],
      ))
        BackupChapter(
          url: colString(c['url']),
          name: colString(c['name']),
          scanlator: c['scanlator'] as String?,
          read: colBool(c['read']),
          bookmark: colBool(c['bookmark']),
          lastPageRead: colInt(c['last_page_read']),
          dateFetch: colInt(c['date_fetch']),
          dateUpload: colInt(c['date_upload']),
          chapterNumber: _float(colDouble(c['chapter_number'])),
          sourceOrder: colInt(c['source_order']),
          pagesLeft: colInt(c['pages_left']),
        ),
    ];
    final categories = [
      if (parts.categories)
      for (final c in raw.select(
        'SELECT category_id FROM mangas_categories WHERE manga_id = ? ORDER BY _id',
        [mangaId],
      ))
        ?orderById[colInt(c['category_id'])],
    ];
    final tracking = [
      if (parts.tracking)
      for (final t in raw.select(
        'SELECT * FROM manga_sync WHERE manga_id = ? ORDER BY sync_id, _id',
        [mangaId],
      ))
        BackupTracking(
          syncId: colInt(t['sync_id']),
          libraryId: colInt(t['library_id']),
          mediaId: colInt(t['remote_id']),
          trackingUrl: colString(t['remote_url']),
          title: colString(t['title']),
          lastChapterRead: _float(colDouble(t['last_chapter_read'])),
          totalChapters: colInt(t['total_chapters']),
          score: _float(colDouble(t['score'])),
          status: colInt(t['status']),
          startedReadingDate: colInt(t['start_date']),
          finishedReadingDate: colInt(t['finish_date']),
          isPrivate: colBool(t['private']),
        ),
    ];
    final history = [
      if (parts.history)
      for (final h in raw.select(
        'SELECT c.url, h.history_last_read, h.history_time_read FROM history h '
        'JOIN chapters c ON c._id = h.history_chapter_id WHERE c.manga_id = ? ORDER BY c._id',
        [mangaId],
      ))
        BackupHistory(
          url: colString(h['url']),
          lastRead: colInt(h['history_last_read']),
          readDuration: colInt(h['history_time_read']),
        ),
    ];
    return BackupManga(
      source: colInt(r['source']),
      url: colString(r['url']),
      title: colString(r['title']),
      artist: r['artist'] as String?,
      author: r['author'] as String?,
      description: r['description'] as String?,
      genre: splitGenres(r['genre'] as String?),
      status: colInt(r['status']),
      thumbnailUrl: r['thumbnail_url'] as String?,
      dateAdded: colInt(r['date_added']),
      chapters: chapters,
      categories: categories,
      tracking: tracking,
      favorite: colBool(r['favorite']),
      chapterFlags: colInt(r['chapter_flags']),
      viewerFlags: colInt(r['viewer']),
      history: history,
      updateStrategy: colInt(r['update_strategy']),
      excludedScanlators: decodeScanlators(
        r['filtered_scanlators'] as String?,
      ).toList()..sort(),
      pinnedAt: colBool(r['favorite']) ? LibraryPins.pinnedAt(colInt(r['pinned_at'])) : 0,
    );
  }

  // MARK: Media

  ({
    List<BackupAnime> entries,
    List<BackupCategory> categories,
    List<BackupSource> sources,
  })
  _media(Database raw, BackupExportOptions options, BackupParts parts) {
    final categories = [
      if (parts.categories)
      for (final r in raw.select(
        'SELECT _id, name, sort, flags, section FROM media_category ORDER BY sort, _id',
      ))
        BackupCategory(
          name: colString(r['name']),
          order: colInt(r['sort']),
          flags: colInt(r['flags']),
          id: colInt(r['_id']),
          section: MediaCategorySection.parse(r['section'] as String?)?.name,
        ),
    ];
    final orderById = <int, int>{};
    for (final c in categories) {
      orderById.putIfAbsent(c.id, () => c.order);
    }
    final rows = raw.select(
      'SELECT * FROM media WHERE favorite = 1 OR (? AND EXISTS '
      '(SELECT 1 FROM media_episode e WHERE e.media_id = media._id AND e.seen = 1)) ORDER BY _id',
      [parts.readEntries ? 1 : 0],
    );
    final ids = {for (final r in rows) colInt(r['_id'])};
    final sourceIds = <int>{};
    final entries = <BackupAnime>[];
    for (final r in rows) {
      final mediaId = colInt(r['_id']);
      final source = colInt(r['source_id']);
      final url = colString(r['url']);
      sourceIds.add(source);
      final parent = colIntOrNull(r['parent_id']);
      final history = [
        if (parts.history)
        for (final h in raw.select(
          'SELECT e.url, h.last_seen, h.watch_duration_ms FROM media_history h '
          'JOIN media_episode e ON e._id = h.episode_id WHERE e.media_id = ? ORDER BY e.source_order, e._id',
          [mediaId],
        ))
          BackupHistory(
            url: colString(h['url']),
            lastRead: colInt(h['last_seen']),
            readDuration: colInt(h['watch_duration_ms']),
          ),
      ];
      final watched = {for (final h in history) h.url};
      final episodes = <BackupEpisode>[];
      for (final e in parts.chapters
          ? raw.select(
              'SELECT * FROM media_episode WHERE media_id = ? ORDER BY source_order, _id',
              [mediaId],
            )
          : const <Row>[]) {
        final episode = BackupEpisode(
          url: colString(e['url']),
          name: colString(e['name']),
          scanlator: e['scanlator'] as String?,
          seen: colBool(e['seen']),
          bookmark: colBool(e['bookmark']),
          lastSecondSeen: colInt(e['position_ms']),
          totalSeconds: colInt(e['duration_ms']),
          dateFetch: colInt(e['date_fetch']),
          dateUpload: colInt(e['date_upload']),
          episodeNumber: _float(colDouble(e['episode_number'])),
          sourceOrder: colInt(e['source_order']),
          fillermark: colBool(e['filler']),
          summary: e['summary'] as String?,
          previewUrl: e['preview_url'] as String?,
          seasonNumber: colDouble(e['season_number']),
        );
        final hasState =
            episode.seen ||
            episode.bookmark ||
            episode.fillermark ||
            episode.lastSecondSeen > 0;
        if (options.fullEpisodeLists ||
            hasState ||
            watched.contains(episode.url)) {
          episodes.add(episode);
        }
      }
      entries.add(
        BackupAnime(
          source: source,
          url: url,
          title: colString(r['title']),
          description: r['description'] as String?,
          genre: splitGenres(r['genre'] as String?),
          status: colInt(r['status']),
          thumbnailUrl: r['thumbnail_url'] as String?,
          dateAdded: colInt(r['date_added']),
          pinnedAt: colBool(r['favorite']) ? LibraryPins.pinnedAt(colInt(r['pinned_at'])) : 0,
          episodes: episodes,
          categories: [
            if (parts.categories)
            for (final c in raw.select(
              'SELECT category_id FROM media_categories WHERE media_id = ? ORDER BY category_id',
              [mediaId],
            ))
              ?orderById[colInt(c['category_id'])],
          ],
          tracking: [
            if (parts.tracking)
            for (final t in raw.select(
              'SELECT * FROM media_track WHERE media_id = ? ORDER BY tracker_id, _id',
              [mediaId],
            ))
              BackupAnimeTracking(
                syncId: colInt(t['tracker_id']),
                libraryId: colInt(t['library_id']),
                mediaId: colInt(t['remote_id']),
                trackingUrl: colString(t['remote_url']),
                title: colString(t['title']),
                lastEpisodeSeen: _float(colDouble(t['last_episode_seen'])),
                totalEpisodes: colInt(t['total_episodes']),
                score: _float(colDouble(t['score'])),
                status: colInt(t['status']),
                startedWatchingDate: colInt(t['start_date']),
                finishedWatchingDate: colInt(t['finish_date']),
                isPrivate: colBool(t['private']),
              ),
          ],
          favorite: colBool(r['favorite']),
          episodeFlags: colInt(r['episode_flags']),
          viewerFlags: colInt(r['viewer_flags']),
          history: history,
          updateStrategy: colInt(r['update_strategy']),
          backgroundUrl: r['background_url'] as String?,
          parentId: parent != null && ids.contains(parent) ? parent : null,
          id: mediaId,
          seasonNumber: colDouble(r['season_number']),
          fetchType: colInt(r['fetch_type']),
          kind: colInt(r['kind']),
          externalIds: [
            for (final x in raw.select(
              'SELECT provider, value FROM media_external_id WHERE media_id = ? ORDER BY provider',
              [mediaId],
            ))
              BackupExternalId(
                provider: colString(x['provider']),
                value: colString(x['value']),
              ),
          ],
          year: colIntOrNull(r['year']),
          stremioRef: _stremioRef(source, url),
        ),
      );
    }
    final sources = [
      for (final id in sourceIds.toList()..sort())
        BackupSource(name: options.mediaSourceNames[id] ?? '', sourceId: id),
    ];
    return (entries: entries, categories: categories, sources: sources);
  }

  /// Stremio items keep `type/id` (`series/tt0944947`) as their url; 7703 repeats the pair.
  static BackupStremioRef? _stremioRef(int source, String url) {
    if (source != stremioSourceId) return null;
    final slash = url.indexOf('/');
    if (slash < 0) return null;
    return BackupStremioRef(
      type: url.substring(0, slash),
      id: url.substring(slash + 1),
    );
  }

  List<BackupStremioAddon> _stremioAddons(Database raw) => [
    for (final r in raw.select(
      'SELECT * FROM stremio_addon ORDER BY position, transport_url',
    ))
      BackupStremioAddon(
        transportUrl: colString(r['transport_url']),
        manifestJson: colString(r['manifest_json']),
        position: colInt(r['position']),
        enabled: colBool(r['enabled']),
        addedAt: colInt(r['added_at']),
      ),
  ];

  /// The shim repos (`media_source_repo.kind` paperback, mana, suwatte, seanime) and IReader indexes
  /// (`novel_source_repo.kind = 'ireader'`) travel in `mangaRepos`, never in fields 4 and 6
  /// (docs/media-backup-format.md, "ShioriExtras").
  static final _shimKindList = BackupMangaSourceRepo.shimKinds.map((k) => "'$k'").join(', ');

  /// [lists] (the settings lists and the kept rows), then the database kinds, each address once.
  List<BackupMangaSourceRepo> _mangaRepos(Database raw, List<BackupMangaSourceRepo> lists) => distinctMangaRepos([
    ...lists,
    for (final r in raw.select(
      'SELECT url, name, kind FROM media_source_repo WHERE kind IN ($_shimKindList) ORDER BY url',
    ))
      BackupMangaSourceRepo(url: colString(r['url']), name: colString(r['name']), kind: colString(r['kind'])),
    for (final r in raw.select(
      "SELECT url, name FROM novel_source_repo WHERE kind = 'ireader' ORDER BY position, url",
    ))
      BackupMangaSourceRepo(url: colString(r['url']), name: colString(r['name']), kind: BackupMangaSourceRepo.kindIReader),
  ]);

  List<BackupMediaSourceRepo> _mediaRepos(Database raw) => [
    for (final r in raw.select(
      'SELECT url, name, kind, signing_key FROM media_source_repo WHERE kind NOT IN ($_shimKindList) ORDER BY url',
    ))
      BackupMediaSourceRepo(
        url: colString(r['url']),
        name: colString(r['name']),
        kind: colString(r['kind']),
        signingKey: r['signing_key'] as String?,
      ),
  ];

  // MARK: Novels

  List<BackupNovelSourceRepo> _novelRepos(Database raw) => [
    for (final r in raw.select(
      "SELECT url, name FROM novel_source_repo WHERE kind != 'ireader' ORDER BY position, url",
    ))
      BackupNovelSourceRepo(
        url: colString(r['url']),
        name: colString(r['name']),
      ),
  ];

  ({
    List<BackupNovel> entries,
    List<BackupCategory> categories,
    List<BackupSource> sources,
  })
  _novels(Database raw, BackupExportOptions options, BackupParts parts) {
    final categories = [
      if (parts.categories)
      for (final r in raw.select(
        'SELECT _id, name, sort, flags FROM novel_category ORDER BY sort, _id',
      ))
        BackupCategory(
          name: colString(r['name']),
          order: colInt(r['sort']),
          flags: colInt(r['flags']),
          id: colInt(r['_id']),
        ),
    ];
    final orderById = <int, int>{};
    for (final c in categories) {
      orderById.putIfAbsent(c.id, () => c.order);
    }
    final sourceIds = <int>{};
    final entries = <BackupNovel>[];
    for (final r in raw.select(
      'SELECT * FROM novel WHERE favorite = 1 ORDER BY _id',
    )) {
      final novelId = colInt(r['_id']);
      final source = colInt(r['source_id']);
      sourceIds.add(source);
      final history = [
        for (final h in raw.select(
          'SELECT c.url, h.last_read, h.read_duration_ms FROM novel_history h '
          'JOIN novel_chapter c ON c._id = h.chapter_id WHERE c.novel_id = ? ORDER BY c.source_order, c._id',
          [novelId],
        ))
          BackupHistory(
            url: colString(h['url']),
            lastRead: colInt(h['last_read']),
            readDuration: colInt(h['read_duration_ms']),
          ),
      ];
      final started = {for (final h in history) h.url};
      final chapters = <BackupNovelChapter>[];
      for (final c in raw.select(
        'SELECT * FROM novel_chapter WHERE novel_id = ? ORDER BY source_order, _id',
        [novelId],
      )) {
        final chapter = BackupNovelChapter(
          url: colString(c['url']),
          name: colString(c['name']),
          number: _float(colDouble(c['number'])),
          volume: novelVolumeName(colDouble(c['volume'])),
          read: colBool(c['read']),
          bookmark: colBool(c['bookmark']),
          locator: c['locator'] as String?,
          progress: colDouble(c['progress']),
          dateFetch: colInt(c['date_fetch']),
          dateUpload: colInt(c['date_upload']),
          lastRead: colInt(c['last_read']),
        );
        final hasState =
            chapter.read ||
            chapter.bookmark ||
            chapter.locator != null ||
            chapter.progress > 0;
        if (options.fullChapterLists ||
            hasState ||
            started.contains(chapter.url)) {
          chapters.add(chapter);
        }
      }
      entries.add(
        BackupNovel(
          source: source,
          url: colString(r['url']),
          title: colString(r['title']),
          author: nonEmpty(r['author'] as String?),
          artist: nonEmpty(r['artist'] as String?),
          description: nonEmpty(r['description'] as String?),
          genres: splitGenres(r['genre'] as String?),
          status: colInt(r['status']),
          coverUrl: remoteCover(r['cover_url'] as String?),
          kind: colInt(r['kind']),
          dateAdded: colInt(r['date_added']),
          favorite: colBool(r['favorite']),
          pinnedAt: colBool(r['favorite']) ? LibraryPins.pinnedAt(colInt(r['pinned_at'])) : 0,
          categories: [
            if (parts.categories)
            for (final c in raw.select(
              'SELECT category_id FROM novel_categories WHERE novel_id = ? ORDER BY category_id',
              [novelId],
            ))
              ?orderById[colInt(c['category_id'])],
          ],
          chapters: parts.chapters ? chapters : const [],
          history: parts.history ? history : const [],
          tracks: [
            if (parts.tracking)
            for (final t in raw.select(
              'SELECT * FROM novel_track WHERE novel_id = ? ORDER BY tracker_id, _id',
              [novelId],
            ))
              BackupNovelTrack(
                syncId: colInt(t['tracker_id']),
                libraryId: colInt(t['library_id']),
                remoteId: colInt(t['remote_id']),
                trackingUrl: colString(t['remote_url']),
                title: colString(t['title']),
                lastChapterRead: _float(colDouble(t['last_chapter_read'])),
                totalChapters: colInt(t['total_chapters']),
                score: _float(colDouble(t['score'])),
                status: colInt(t['status']),
                startedReadingDate: colInt(t['start_date']),
                finishedReadingDate: colInt(t['finish_date']),
                isPrivate: colBool(t['private']),
              ),
          ],
          externalIds: [
            for (final x in raw.select(
              'SELECT provider, value FROM novel_external_id WHERE novel_id = ? ORDER BY provider',
              [novelId],
            ))
              BackupExternalId(
                provider: colString(x['provider']),
                value: colString(x['value']),
              ),
          ],
          viewerFlags: colInt(r['viewer_flags']),
          annotations: [
            for (final a in raw.select(
              'SELECT * FROM novel_annotation WHERE novel_id = ? ORDER BY _id',
              [novelId],
            ))
              BackupNovelAnnotation(
                chapterUrl: colString(a['chapter_url']),
                locator: colString(a['locator']),
                kind: colInt(a['kind']),
                color: colInt(a['color']),
                text: colString(a['text']),
                note: colString(a['note']),
                createdAt: colInt(a['created_at']),
                updatedAt: colInt(a['updated_at']),
              ),
          ],
        ),
      );
    }
    final sources = [
      for (final id in sourceIds.toList()..sort())
        BackupSource(name: options.novelSourceNames[id] ?? '', sourceId: id),
    ];
    return (entries: entries, categories: categories, sources: sources);
  }
}

/// A double rounded to the backup's `float` (32 bits), as iOS' `Float(...)`, so an export compares equal to its
/// own decode.
double _float(double v) {
  _f32[0] = v;
  return _f32[0];
}

final _f32 = Float32List(1);
