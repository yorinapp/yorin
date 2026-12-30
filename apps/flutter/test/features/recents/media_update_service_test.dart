import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/features/library/library_modes.dart' show ModeSettingKeys;
import 'package:yorin/features/media_show/catalog/anilist_client.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/media_show/catalog/catalog_providers.dart';
import 'package:yorin/features/media_show/detail/anilist_title.dart';
import 'package:yorin/features/media_show/show/tmdb_client.dart' show showHttpProvider;
import 'package:yorin/features/notifications/media_update_notifier.dart';
import 'package:yorin/features/notifications/notification_backend.dart';
import 'package:yorin/features/notifications/notification_providers.dart';
import 'package:yorin/features/recents/media_update_service.dart';

class _FakeAniList extends AniListCatalogClient {
  _FakeAniList() : super(cache: MemoryCatalogCache());
  CatalogMedia? entry;
  int calls = 0;

  @override
  Future<CatalogMedia?> media(int id) async {
    calls++;
    return entry;
  }
}

class _NoAniZip extends MediaHttp {
  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) async =>
      MediaHttpResponse.text(404, '');
}

class _Recorder extends NoopNotificationBackend {
  final shown = <AppNotification>[];
  @override
  Future<void> show(AppNotification notification) async => shown.add(notification);
}

/// iOS `MediaUpdateService`: AniList-backed titles refresh through AniList, automatic runs keep the 6 h interval and
/// announce new episodes.
void main() {
  late YorinDatabase db;
  late SettingsStore store;
  late _FakeAniList anilist;
  late _Recorder notifications;
  late ProviderContainer container;
  late int mediaId;

  CatalogMedia entry({required int next}) =>
      CatalogMedia(id: 42, romaji: 'Frieren', status: 'RELEASING', format: 'TV', nextEpisode: next);

  setUp(() async {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    store = SettingsStore(MemorySettingsBackend());
    anilist = _FakeAniList();
    notifications = _Recorder();
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(AsyncData(store)),
      aniListClientProvider.overrideWithValue(anilist),
      showHttpProvider.overrideWithValue(_NoAniZip()),
      mediaUpdateNotifierProvider.overrideWithValue(MediaUpdateNotifier(backend: notifications)),
    ]);
    final repo = container.read(mediaRepositoryProvider);
    final saved = repo.networkToLocal(MediaRecord(
      kind: MediaKind.anime,
      sourceId: AniListTitle.sourceId,
      url: AniListTitle.url(42),
      title: 'Frieren',
    ));
    mediaId = saved.id!;
    repo.setFavorite(mediaId, true, now: 1);
    // The title page stored the first three episodes.
    anilist.entry = entry(next: 4);
    await container.read(mediaUpdateServiceProvider).refresh();
    expect(repo.episodesOf(mediaId), hasLength(3));
  });

  tearDown(() {
    container.dispose();
    db.close();
  });

  test('AniList titles get newly aired episodes, newest first', () async {
    anilist.entry = entry(next: 6);
    final results = await container.read(mediaUpdateServiceProvider).refresh();
    expect(results, hasLength(1));
    expect(results.single.mediaId, mediaId);
    expect(results.single.added, 2);
    expect(results.single.episodes.map((e) => e.number), [5, 4]);
    expect(container.read(mediaRepositoryProvider).episodesOf(mediaId), hasLength(5));
    // A pull to refresh shows them on screen, no notification.
    expect(notifications.shown, isEmpty);
    expect(store.get(MediaUpdateService.lastRunKey), greaterThan(0));
  });

  test('refreshIfDue keeps the interval and notifies on automatic runs', () async {
    await store.set(MediaUpdateService.lastRunKey, 0.0);
    anilist.entry = entry(next: 5);
    await container.read(mediaUpdateServiceProvider).refreshIfDue(MediaUpdateTrigger.launch);
    expect(notifications.shown.first.title, '1 new episode');

    // Ran just now: the next automatic one waits for the interval.
    final calls = anilist.calls;
    anilist.entry = entry(next: 6);
    await container.read(mediaUpdateServiceProvider).refreshIfDue(MediaUpdateTrigger.foreground);
    expect(anilist.calls, calls);
  });

  test('no notification when library updates are off; no run when media is off', () async {
    await store.set(SettingKeys.libraryUpdateInterval, 0);
    await store.set(MediaUpdateService.lastRunKey, 0.0);
    anilist.entry = entry(next: 5);
    await container.read(mediaUpdateServiceProvider).refreshIfDue(MediaUpdateTrigger.background);
    expect(container.read(mediaRepositoryProvider).episodesOf(mediaId), hasLength(4));
    expect(notifications.shown, isEmpty);

    await store.set(ModeSettingKeys.mediaEnabled, false);
    await store.set(MediaUpdateService.lastRunKey, 0.0);
    final calls = anilist.calls;
    await container.read(mediaUpdateServiceProvider).refreshIfDue(MediaUpdateTrigger.launch);
    expect(anilist.calls, calls);
  });

  test('isDue', () {
    final now = DateTime.fromMillisecondsSinceEpoch(100000 * 1000);
    expect(MediaUpdateDiff.isDue(last: 0, interval: 3600, now: now), isTrue);
    expect(MediaUpdateDiff.isDue(last: 99000, interval: 3600, now: now), isFalse);
    expect(MediaUpdateDiff.isDue(last: 96400, interval: 3600, now: now), isTrue);
  });
}
