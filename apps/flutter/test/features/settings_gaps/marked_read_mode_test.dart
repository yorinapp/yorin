import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/tracking/track_storage.dart' show TrackKind;
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/data/tracking/tracker_models.dart' show TrackSyncResult;
import 'package:yorin/data/tracking/tracking_manager.dart';
import 'package:yorin/data/tracking/tracking_options.dart';

class _Manager extends TrackingManager {
  static final sent = <(int, double)>[];

  @override
  TrackingState build() => TrackingState(loggedIn: {TrackerId.aniList});

  @override
  Future<List<TrackSyncResult>> pushProgress(int ownerId, double chapterNumber, {TrackKind kind = TrackKind.manga}) async {
    sent.add((ownerId, chapterNumber));
    return const [];
  }
}

void main() {
  late YorinDatabase db;
  late SettingsStore store;
  late ProviderContainer c;
  late int mangaId;

  setUp(() {
    _Manager.sent.clear();
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    store = SettingsStore(MemorySettingsBackend());
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(AsyncData(store)),
      trackingManagerProvider.overrideWith(_Manager.new),
    ]);
    addTearDown(c.dispose);
    mangaId = c.read(mangaRepositoryProvider).save(const MangaRecord(source: 1, url: '/a', title: 'A')).id!;
    c.read(trackRepositoryProvider).save(TrackRecord(
      mangaId: mangaId,
      syncId: TrackerId.aniList.id,
      mediaId: 9,
      title: 'A',
      lastChapterRead: 3,
    ));
  });

  ChapterRecord chapter(double n) => ChapterRecord(mangaId: mangaId, url: '/c$n', name: 'c$n', chapterNumber: n);

  Future<void> mark(double n) async {
    c.read(trackingManagerProvider.notifier).chaptersMarkedRead([chapter(n)], delay: Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  test('the mode follows the older switch until Android\'s choice is saved', () async {
    expect(TrackingKeys.markedAsReadMode.name, 'pref_auto_update_manga_on_mark_read');
    expect(MarkedReadUpdate.of(store), MarkedReadUpdate.never);
    await store.set(TrackingKeys.trackMarkedAsRead, true);
    expect(MarkedReadUpdate.of(store), MarkedReadUpdate.always);
    await store.set(TrackingKeys.markedAsReadMode, 'ASK');
    expect(MarkedReadUpdate.of(store), MarkedReadUpdate.ask);
    await store.set(TrackingKeys.markedAsReadMode, 'garbage');
    expect(MarkedReadUpdate.of(store), MarkedReadUpdate.always);
  });

  test('Always sends the highest marked chapter at once', () async {
    await c.read(markedReadUpdateProvider.notifier).set(MarkedReadUpdate.always);
    await mark(5);
    expect(_Manager.sent, [(mangaId, 5.0)]);
    expect(c.read(markedReadAskProvider), isNull);
  });

  test('Ask offers the chapter and sends nothing until answered', () async {
    await c.read(markedReadUpdateProvider.notifier).set(MarkedReadUpdate.ask);
    expect(store.get(TrackingKeys.trackMarkedAsRead), isFalse);
    await mark(5);
    expect(_Manager.sent, isEmpty);
    final ask = c.read(markedReadAskProvider);
    expect(ask?.mangaId, mangaId);
    expect(ask?.chapter, 5);
  });

  test('Ask stays quiet when the tracker is already at or past the chapter', () async {
    await c.read(markedReadUpdateProvider.notifier).set(MarkedReadUpdate.ask);
    await mark(3);
    expect(c.read(markedReadAskProvider), isNull);
    expect(_Manager.sent, isEmpty);
  });

  test('Never does nothing', () async {
    await c.read(markedReadUpdateProvider.notifier).set(MarkedReadUpdate.never);
    await mark(8);
    expect(_Manager.sent, isEmpty);
    expect(c.read(markedReadAskProvider), isNull);
  });
}
