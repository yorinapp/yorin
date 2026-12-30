/// The downloads package's providers. Wiring: apply [downloadsOverrides] in the app's `ProviderScope` (it overrides
/// `downloadsGatewayProvider` and `libraryDownloadedIdsProvider`); everything else here is read where it is used.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/details/details_hooks.dart';
import '../../features/library/library_providers.dart';
import '../../features/reader/page_loader.dart';
import '../../sources/manga_source.dart';
import '../../sources/runtime/runtime_providers.dart' show sourceResilienceProvider;
import '../db/providers.dart';
import '../settings/settings_providers.dart';
import 'background_media_download_engine.dart';
import 'chapter_download_manager.dart';
import 'chapter_downloads_gateway.dart';
import 'download_automation.dart';
import 'download_network.dart';
import 'download_paths.dart';
import 'download_settings.dart';
import 'media_download_center.dart';
import 'media_download_engine.dart';
import 'media_download_models.dart';
import 'media_download_preparer.dart';
import '../../l10n/l10n.dart';

/// `<app support>/Downloads`: the iOS layout, `<source>/<manga>/<chapter>`.
final downloadsRootProvider = FutureProvider<Directory>((ref) async => DownloadPaths.rootIn(await getApplicationSupportDirectory()));

/// `<app support>/MediaDownloads`: one folder per download plus `index.json`.
final mediaDownloadsRootProvider = FutureProvider<Directory>(
  (ref) async => Directory(p.join((await getApplicationSupportDirectory()).path, 'MediaDownloads')),
);

/// The name a source's folder has in Downloads: the source's own name, else the one remembered, as the details page.
String downloadSourceName(Ref ref, int sourceId) =>
    ref.read(sourceByIdProvider(sourceId))?.name ?? ref.read(mangaRepositoryProvider).sourceName(sourceId) ?? currentL10n().coreUnknownSource;

final downloadsDioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 60)));
  ref.onDispose(dio.close);
  return dio;
});

/// The chapter queue. Created at first use and kept for the app's lifetime.
final chapterDownloadManagerProvider = Provider<ChapterDownloadManager>((ref) {
  final dio = ref.watch(downloadsDioProvider);
  final manager = ChapterDownloadManager(
    rootFactory: () => ref.read(downloadsRootProvider.future),
    sources: (id) => ref.read(sourceByIdProvider(id)),
    fetch: dioFetcher(dio, resilient: ref.watch(sourceResilienceProvider)),
    settings: () => ref.read(downloadSettingsProvider),
    // iOS `Haptics.play(.success)` once the queue is done (`DownloadManager`).
    onQueueFinished: () => unawaited(HapticFeedback.successNotification()),
    // The queue is kept in the device settings and put back at start (native Android's download store).
    readQueue: () => ref.read(settingsStoreProvider).value?.get(DownloadKeys.queue),
    writeQueue: (text) => unawaited(ref.read(settingsStoreProvider).value?.set(DownloadKeys.queue, text) ?? Future<void>.value()),
    lookup: (mangaId, chapterId) {
      final manga = ref.read(mangaRepositoryProvider).byId(mangaId);
      final chapter = ref.read(chapterRepositoryProvider).byId(chapterId);
      return manga == null || chapter == null ? null : (manga, chapter);
    },
  )..restore();
  ref.listen(sourcesProvider, (_, _) => manager.sourcesChanged());
  ref.onDispose(manager.dispose);
  return manager;
});

/// The queue and the downloaded chapter ids, live.
final chapterDownloadQueueProvider = StreamProvider<ChapterDownloadSnapshot>((ref) async* {
  final manager = ref.watch(chapterDownloadManagerProvider);
  yield manager.snapshot;
  yield* manager.changes;
});

final _cbzCacheProvider = FutureProvider<Directory>((ref) async => Directory(p.join((await getTemporaryDirectory()).path, 'yorin_cbz')));

final chapterDownloadsGatewayProvider = Provider<ChapterDownloadsGateway>((ref) {
  return ChapterDownloadsGateway(
    manager: ref.watch(chapterDownloadManagerProvider),
    mangas: ref.watch(mangaRepositoryProvider),
    chapters: ref.watch(chapterRepositoryProvider),
    sourceName: (id) => downloadSourceName(ref, id),
    cacheDirectory: () => ref.read(_cbzCacheProvider.future),
  );
});

/// Offline pages for the Reader (null while the downloads package is not wired).
final localChapterPagesProvider = Provider<LocalChapterPages>((ref) => ref.watch(chapterDownloadsGatewayProvider));

/// The Up next queue's series; null until the queue exists (Up next is a Library feature, built elsewhere).
final upNextSeriesProvider = Provider<Future<List<SeriesKey>> Function()?>((ref) => null);

final downloadAutomationProvider = Provider<DownloadAutomation>((ref) {
  final settingsStore = ref.watch(settingsStoreProvider);
  return DownloadAutomation(
    manager: ref.watch(chapterDownloadManagerProvider),
    mangas: ref.watch(mangaRepositoryProvider),
    chapters: ref.watch(chapterRepositoryProvider),
    history: ref.watch(historyRepositoryProvider),
    categories: ref.watch(categoryRepositoryProvider),
    settings: () => ref.read(downloadSettingsProvider),
    network: ref.watch(downloadNetworkProvider),
    sourceName: (id) => downloadSourceName(ref, id),
    upNext: ref.watch(upNextSeriesProvider),
    onCleanupRan: (seconds) => settingsStore.value?.set(DownloadKeys.cleanupLastRun, seconds),
  );
});

/// Manga ids that have a chapter on disk, for the Library's downloaded badge and filter. Re-read whenever the queue,
/// the library or a deletion changes something.
final downloadedMangaIdsStreamProvider = StreamProvider<Set<int>>((ref) async* {
  final manager = ref.watch(chapterDownloadManagerProvider);
  final mangas = ref.watch(mangaRepositoryProvider);
  final library = ref.watch(libraryProvider).value;
  Future<Set<int>> scan() async {
    final root = await ref.read(downloadsRootProvider.future);
    final result = <int>{};
    for (final item in library ?? const []) {
      final manga = item.manga;
      final id = manga.id;
      if (id == null) continue;
      final name = ref.read(sourceByIdProvider(manga.source))?.name ?? mangas.sourceName(manga.source);
      if (name != null && await DownloadPaths.hasChapters(await DownloadPaths.resolvedMangaDirectory(root, sourceName: name, manga: manga))) {
        result.add(id);
      }
    }
    return result;
  }

  yield await scan();
  var seen = manager.snapshot.downloaded.length;
  await for (final snapshot in manager.changes) {
    if (snapshot.downloaded.length == seen) continue;
    seen = snapshot.downloaded.length;
    yield await scan();
  }
});

final downloadedMangaIdsProvider = Provider<Set<int>>((ref) => ref.watch(downloadedMangaIdsStreamProvider).value ?? const {});

// MARK: Video downloads

final mediaDownloadEngineProvider = FutureProvider<MediaDownloadEngine>((ref) async {
  final root = await ref.watch(mediaDownloadsRootProvider.future);
  // iOS: background URLSessions that go on while the app is suspended (native `MediaDownloadEngine.swift`); elsewhere
  // the files download while the app runs (Android keeps the process alive with the download service).
  final MediaDownloadEngine engine = Platform.isIOS
      ? BackgroundMediaDownloadEngine(root: root)
      : DioMediaDownloadEngine(root: root, dio: ref.watch(downloadsDioProvider), resilient: ref.watch(sourceResilienceProvider));
  ref.onDispose(engine.dispose);
  return engine;
});

/// Finds an item's streams. The media package overrides it with its sources (the installed source's
/// `getVideoSources`, the Stremio add-ons, a media server); until then every download fails with "Media isn't ready".
final mediaStreamResolverProvider = Provider<MediaStreamResolver?>((ref) => null);

/// The title's last played stream label, and the "Download from…" choice (the media package's memories).
final mediaRememberedLabelProvider = Provider<String? Function(int mediaId)?>((ref) => null);
final mediaDownloadSourceLabelProvider = Provider<String? Function(int mediaId)?>((ref) => null);

/// The video download center, started at first use (reads `index.json` and carries unfinished downloads on).
final mediaDownloadCenterProvider = FutureProvider<MediaDownloadCenter>((ref) async {
  final engine = await ref.watch(mediaDownloadEngineProvider.future);
  final center = MediaDownloadCenter(
    engine: engine,
    preparer: MediaDownloadPreparer(
      fetch: dioMediaFetch(ref.watch(downloadsDioProvider), resilient: ref.watch(sourceResilienceProvider)),
    ),
    settings: () => ref.read(downloadSettingsProvider),
    network: ref.watch(downloadNetworkProvider),
    resolver: ref.watch(mediaStreamResolverProvider),
    rememberedLabel: ref.watch(mediaRememberedLabelProvider),
    downloadSourceLabel: ref.watch(mediaDownloadSourceLabelProvider),
  );
  ref.onDispose(() => unawaited(center.dispose()));
  await center.start();
  return center;
});

/// The queue's items, live (re-read on every change).
final mediaDownloadItemsProvider = StreamProvider<List<MediaDownloadItem>>((ref) async* {
  final center = await ref.watch(mediaDownloadCenterProvider.future);
  yield [...center.items];
  await for (final _ in center.changes) {
    yield [...center.items];
  }
});

/// One episode's download, live; null when it has none.
final mediaEpisodeDownloadProvider = Provider.family<MediaDownloadItem?, int>((ref, episodeId) {
  final items = ref.watch(mediaDownloadItemsProvider).value ?? const <MediaDownloadItem>[];
  for (final item in items.reversed) {
    if (item.episodeId == episodeId) return item;
  }
  return null;
});

/// What the app applies in its `ProviderScope` for the chapter side: the Details/Reader gateway and the Library's
/// downloaded badge.
List<Override> downloadsOverrides() => [
  downloadsGatewayProvider.overrideWith((ref) => ref.watch(chapterDownloadsGatewayProvider)),
  libraryDownloadedIdsProvider.overrideWith((ref) => ref.watch(downloadedMangaIdsProvider)),
];
