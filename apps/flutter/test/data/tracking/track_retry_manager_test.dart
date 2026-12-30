import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/tracking/pending_track_updates.dart';
import 'package:yorin/data/tracking/track_storage.dart' show TrackKind;
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/data/tracking/tracking_manager.dart';

class _Manager extends TrackingManager {
  static bool offline = true;
  static double remoteChapter = 0;
  static final sends = <double>[];

  @override
  TrackingState build() => TrackingState(loggedIn: {TrackerId.aniList});

  @override
  Future<TrackRecord> update(TrackRecord track, {TrackKind kind = TrackKind.manga}) async {
    if (offline) throw StateError('offline');
    sends.add(track.lastChapterRead);
    return track;
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) async => track.copyWith(lastChapterRead: remoteChapter);
}

void main() {
  late SettingsStore store;
  late ProviderContainer c;
  late int mangaId;
  var scheduled = 0;

  setUp(() {
    _Manager.offline = true;
    _Manager.remoteChapter = 3;
    _Manager.sends.clear();
    scheduled = 0;
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    store = SettingsStore(MemorySettingsBackend());
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(AsyncData(store)),
      trackingManagerProvider.overrideWith(_Manager.new),
      trackRetrySchedulerProvider.overrideWithValue(() async => scheduled++),
    ]);
    addTearDown(c.dispose);
    mangaId = c.read(mangaRepositoryProvider).save(const MangaRecord(source: 1, url: '/a', title: 'A')).id!;
    c.read(trackRepositoryProvider).save(
      TrackRecord(mangaId: mangaId, syncId: TrackerId.aniList.id, mediaId: 9, title: 'A', lastChapterRead: 3),
    );
  });

  test('a send that fails offline is queued and the retry job is scheduled; the retry sends it later', () async {
    final manager = c.read(trackingManagerProvider.notifier);
    final results = await manager.pushProgress(mangaId, 5);
    expect(results.single.error, isNotNull);
    await Future<void>.delayed(Duration.zero);
    expect(PendingTrackUpdates(store).items.single.chapter, 5);
    expect(scheduled, 1);

    // Still offline: the entry stays and the job is asked to run again.
    expect(await manager.retryPendingUpdates(), isFalse);
    expect(PendingTrackUpdates(store).items, hasLength(1));

    _Manager.offline = false;
    expect(await manager.retryPendingUpdates(), isTrue);
    expect(_Manager.sends, [5.0]);
    expect(PendingTrackUpdates(store).isEmpty, isTrue);
  });

  test('a retry never sends less than the tracker has', () async {
    final manager = c.read(trackingManagerProvider.notifier);
    await manager.pushProgress(mangaId, 5);
    await Future<void>.delayed(Duration.zero);
    _Manager.offline = false;
    _Manager.remoteChapter = 30;
    expect(await manager.retryPendingUpdates(), isTrue);
    expect(_Manager.sends, isEmpty);
    expect(PendingTrackUpdates(store).isEmpty, isTrue);
  });

  test('the job stops asking for runs after four failures', () async {
    final manager = c.read(trackingManagerProvider.notifier);
    await manager.pushProgress(mangaId, 5);
    await Future<void>.delayed(Duration.zero);
    final answers = [for (var i = 0; i < PendingTrackUpdates.maxAttempts; i++) await manager.retryPendingUpdates()];
    expect(answers, [false, false, false, true]);
    expect(PendingTrackUpdates(store).items, hasLength(1));
  });
}
