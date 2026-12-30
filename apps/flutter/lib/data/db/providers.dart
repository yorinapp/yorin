import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_records.dart';
import 'off_main_read.dart';
import 'novel_records.dart';
import 'records.dart';
import 'repositories/category_repository.dart';
import 'repositories/chapter_repository.dart';
import 'repositories/history_repository.dart';
import 'repositories/manga_repository.dart';
import 'repositories/media_repository.dart';
import 'repositories/novel_repository.dart';
import 'repositories/stats_repository.dart';
import 'repositories/track_repository.dart';
import 'yorin_database.dart';

/// The opened database. Bootstrap overrides it with `openAppDatabaseOverride()` (open_app_database.dart);
/// tests override it with `YorinDatabase.openInMemory(...)`.
final databaseProvider = Provider<YorinDatabase>(
  (ref) => throw StateError('databaseProvider is not overridden: call openAppDatabaseOverride() in bootstrap'),
);

final mangaRepositoryProvider = Provider((ref) => MangaRepository(ref.watch(databaseProvider)));
final chapterRepositoryProvider = Provider((ref) => ChapterRepository(ref.watch(databaseProvider)));
final categoryRepositoryProvider = Provider((ref) => CategoryRepository(ref.watch(databaseProvider)));
final historyRepositoryProvider = Provider((ref) => HistoryRepository(ref.watch(databaseProvider)));
final trackRepositoryProvider = Provider((ref) => TrackRepository(ref.watch(databaseProvider)));
final statsRepositoryProvider = Provider((ref) => StatsRepository(ref.watch(databaseProvider)));
final mediaRepositoryProvider = Provider((ref) => MediaRepository(ref.watch(databaseProvider)));
final novelRepositoryProvider = Provider((ref) => NovelRepository(ref.watch(databaseProvider)));

/// The library (favourite manga with counts and categories), live. The query counts over every chapter of every
/// library title and runs again after each write to the chapters (reading progress, every few seconds): it runs on a
/// background isolate.
/// A read that changed nothing the library shows (a reading-progress write) is not passed on, so the library does
/// not rebuild.
final libraryProvider = StreamProvider<List<LibraryManga>>((ref) {
  int? last;
  return watchOffMainIsolate(ref.watch(databaseProvider), MangaRepository.libraryTables, null, _readLibrary)
      .where((read) {
        if (read.$2 == last) return false;
        last = read.$2;
        return true;
      })
      .map((read) => read.$1);
});

/// The library and a fingerprint of its rows.
(List<LibraryManga>, int) _readLibrary(YorinDatabase db, void _) {
  var fingerprint = 0;
  final library = <LibraryManga>[];
  for (final row in db.raw.select(MangaRepository.librarySql)) {
    fingerprint = Object.hash(fingerprint, Object.hashAll(row.values));
    library.add(LibraryManga.fromRow(row));
  }
  return (library, fingerprint);
}

/// Library categories in user order, live.
final categoriesProvider = StreamProvider<List<CategoryRecord>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchAll(),
);

/// Recents' grouped history (latest read chapter per manga), live.
final recentHistoryProvider = StreamProvider<List<HistoryEntry>>(
  (ref) => ref.watch(historyRepositoryProvider).watchRecentHistory(),
);

/// A manga's chapters in source order, live.
final chaptersOfMangaProvider = StreamProvider.family<List<ChapterRecord>, int>(
  (ref, mangaId) => ref.watch(chapterRepositoryProvider).watchChaptersOf(mangaId),
);

/// A manga's tracker entries, live.
final tracksOfMangaProvider = StreamProvider.family<List<TrackRecord>, int>(
  (ref, mangaId) => ref.watch(trackRepositoryProvider).watchTracksOf(mangaId),
);

/// Every library manga's tracker entries by manga id, live (cover badges, library search).
final libraryTracksProvider = StreamProvider<Map<int, List<LibraryTrack>>>(
  (ref) => ref.watch(trackRepositoryProvider).watchLibraryTracks(),
);

/// The media library (every kind), live.
final mediaLibraryProvider = StreamProvider<List<LibraryMedia>>(
  (ref) => ref.watch(mediaRepositoryProvider).watchLibrary(),
);

/// Media categories in user order, live.
final mediaCategoriesProvider = StreamProvider<List<MediaCategoryRecord>>(
  (ref) => ref.watch(mediaRepositoryProvider).watchCategories(),
);

/// A media entry's episodes in source order, live.
final episodesOfMediaProvider = StreamProvider.family<List<MediaEpisodeRecord>, int>(
  (ref, mediaId) => ref.watch(mediaRepositoryProvider).watchEpisodesOf(mediaId),
);

/// Watch history, one row per entry, live.
final recentMediaHistoryProvider = StreamProvider<List<MediaHistoryItem>>(
  (ref) => ref.watch(mediaRepositoryProvider).watchRecentHistory(),
);

/// The novel library (every kind), live.
final novelLibraryProvider = StreamProvider<List<LibraryNovel>>(
  (ref) => ref.watch(novelRepositoryProvider).watchLibrary(),
);

/// Novel categories in user order, live.
final novelCategoriesProvider = StreamProvider<List<NovelCategoryRecord>>(
  (ref) => ref.watch(novelRepositoryProvider).watchCategories(),
);

/// A novel's chapters in source order, live.
final chaptersOfNovelProvider = StreamProvider.family<List<NovelChapterRecord>, int>(
  (ref, novelId) => ref.watch(novelRepositoryProvider).watchChaptersOf(novelId),
);

/// The newest read chapter of each novel, live.
final novelRecentsProvider = StreamProvider<List<NovelRecent>>(
  (ref) => ref.watch(novelRepositoryProvider).watchRecents(),
);
