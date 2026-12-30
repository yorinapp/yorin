import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_options.dart';
import 'package:yorin/features/recents/recently_added_logic.dart';

const _day = 86400000;

void main() {
  group('RecentlyAdded rule (iOS RecentlyAddedTests)', () {
    const now = 100 * _day;

    test('keeps the last 30 days, newest first, at most 20; a title with no add time is never recent', () {
      final added = [0, now - 31 * _day, now - 30 * _day, now - 2 * _day, now, now - 10 * _day];
      final picked = RecentlyAdded.select(added, now: now, dateAdded: (t) => t);
      expect(picked, [now, now - 2 * _day, now - 10 * _day, now - 30 * _day]);
      final many = [for (var i = 0; i < 40; i++) now - i * 1000];
      expect(RecentlyAdded.select(many, now: now, dateAdded: (t) => t), hasLength(20));
    });

    test('equal times keep their given order', () {
      final items = [(1, now - _day), (2, now - _day), (3, now)];
      expect(RecentlyAdded.select(items, now: now, dateAdded: (t) => t.$2).map((t) => t.$1), [3, 1, 2]);
    });

    test('whole calendar days, never negative', () {
      final today = DateTime(2026, 12, 22, 15);
      int ago(DateTime d) => RecentlyAdded.daysAgo(addedAt: d.millisecondsSinceEpoch, now: today);
      expect(ago(DateTime(2026, 12, 22, 0, 5)), 0);
      expect(ago(DateTime(2026, 12, 21, 23, 59)), 1);
      expect(ago(DateTime(2026, 12, 12, 8)), 10);
      expect(ago(DateTime(2026, 12, 25)), 0);
    });
  });

  group('the display option', () {
    test('is off by default, synced and registered for backups', () {
      expect(RecentlyAddedDefault.value, isFalse);
      expect(RecentsOptionKeys.showRecentlyAdded.name, 'recents_recently_added');
      expect(RecentsOptionKeys.showRecentlyAdded.synced, isTrue);
      expect(SettingKeys.byName['recents_recently_added'], same(RecentsOptionKeys.showRecentlyAdded));
      expect(const RecentsOptions().showRecentlyAdded, isFalse);
    });

    test('the grouped view keeps New additions unless the row replaces them', () {
      final manga = MangaRecord(id: 1, source: 1, url: '/a', title: 'A', favorite: true, dateAdded: 5000);
      final input = RecentsInput(added: [manga]);
      List<RecentSectionKind> kinds({required bool row}) => [
        for (final s in RecentsLogic.sections(
          type: RecentsViewType.grouped,
          input: input,
          query: '',
          options: RecentsLogicOptions(showRecentlyAdded: row),
          now: DateTime.fromMillisecondsSinceEpoch(6000),
        ))
          s.kind,
      ];
      expect(kinds(row: false), [RecentSectionKind.newAdditions]);
      expect(kinds(row: true), isEmpty);
    });
  });

  group('the queries', () {
    late YorinDatabase db;
    late ProviderContainer container;
    const now = 100 * _day;

    setUp(() {
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    });

    tearDown(() {
      container.dispose();
      db.close();
    });

    test('manga: library titles inside the window, newest first', () {
      final repo = container.read(mangaRepositoryProvider);
      int add(String title, int at, {bool favorite = true}) {
        final id = repo.save(MangaRecord(source: 1, url: '/$title', title: title)).id!;
        if (favorite) repo.setFavorite(id, true, now: at);
        return id;
      }

      final newest = add('new', now - _day);
      final older = add('older', now - 20 * _day);
      add('old', now - 40 * _day);
      add('not in library', now - _day, favorite: false);
      final rows = container.read(historyRepositoryProvider).recentlyAddedSince(since: RecentlyAdded.since(now));
      expect(rows.map((m) => m.id), [newest, older]);
    });

    test('media of the mode and novels', () {
      final media = container.read(mediaRepositoryProvider);
      int addMedia(String title, MediaKind kind, int at) {
        final id = media.networkToLocal(MediaRecord(kind: kind, sourceId: 1, url: '/$title', title: title)).id!;
        media.setFavorite(id, true, now: at);
        return id;
      }

      final anime = addMedia('anime', MediaKind.anime, now - _day);
      addMedia('movie', MediaKind.movie, now - 2 * _day);
      addMedia('stale anime', MediaKind.anime, now - 50 * _day);
      final since = RecentlyAdded.since(now);
      expect(media.recentlyAddedMedia(kinds: {MediaKind.anime}, since: since).map((m) => m.id), [anime]);
      expect(media.recentlyAddedMedia(kinds: {MediaKind.tv, MediaKind.movie}, since: since), hasLength(1));
      expect(media.recentlyAddedMedia(since: since), hasLength(2));

      final novels = container.read(novelRepositoryProvider);
      final book = novels.networkToLocal(NovelRecord(sourceId: 1, url: '/b', title: 'Book'));
      novels.setFavorite(book.id!, true, now: now - 3 * _day);
      expect(novels.recentlyAddedNovels(since: since).map((n) => n.id), [book.id]);
    });
  });
}

/// The option's default through a fresh store.
abstract final class RecentlyAddedDefault {
  static bool get value => SettingsStore(MemorySettingsBackend()).get(RecentsOptionKeys.showRecentlyAdded);
}
