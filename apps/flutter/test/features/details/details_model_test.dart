import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/chapter_flags.dart';
import 'package:yorin/features/details/details_database.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/details/details_model.dart';
import 'package:yorin/features/details/details_providers.dart';
import 'package:yorin/features/details/details_rows.dart';
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/manga_source.dart';

void main() {
  // `setFavorite` plays a haptic (a platform message).
  TestWidgetsFlutterBinding.ensureInitialized();
  late YorinDatabase db;
  late ProviderContainer container;
  final key = MangaKey(DemoSource.sourceId, const SourceManga(url: '/manga/3', title: 'Three'));

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWith((ref) async => db),
      sourcesProvider.overrideWith((ref) => [DemoSource()]),
    ]);
    addTearDown(container.dispose);
  });

  Future<DetailsState> loaded() async {
    final sub = container.listen(detailsModelProvider(key), (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final state = container.read(detailsModelProvider(key));
      if (state.allChapters.isNotEmpty && !state.refreshing) return state;
    }
    return container.read(detailsModelProvider(key));
  }

  test('opening a title stores it with the source\'s chapters', () async {
    final state = await loaded();
    expect(state.manga, isNotNull);
    expect(state.manga!.initialized, isTrue);
    expect(state.allChapters, isNotEmpty);
    expect(state.favorite, isFalse);
    expect(state.error, isNull);
  });

  test('the source line uses iOS `Source.displayName`, with the language', () async {
    final state = await loaded();
    expect(state.sourceName, 'Demo (EN)');
    expect(sourceDisplayName(DemoSource()), 'Demo (EN)');
  });

  test('read and bookmark are stored and move Start reading on', () async {
    var state = await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    final first = ChapterList.nextToRead(state.chapters)!;
    model.setRead([first], true);
    model.setBookmark([first], true);
    state = container.read(detailsModelProvider(key));
    expect(state.allChapters.firstWhere((c) => c.id == first.id).read, isTrue);
    expect(state.allChapters.firstWhere((c) => c.id == first.id).bookmark, isTrue);
    expect(ChapterList.nextToRead(state.chapters)?.id, isNot(first.id));
  });

  test('marking read tells the trackers, and drops downloads only with removeDownloads', () async {
    final tracked = <List<int?>>[];
    final dropped = <List<int?>>[];
    container.dispose();
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWith((ref) async => db),
      sourcesProvider.overrideWith((ref) => [DemoSource()]),
      detailsTrackingProvider.overrideWithValue(DetailsTracking(
        open: (_, _) async {},
        chaptersMarkedRead: (chapters) => tracked.add([for (final c in chapters) c.id]),
      )),
      detailsMarkedReadProvider.overrideWithValue((chapters, _) => dropped.add([for (final c in chapters) c.id])),
    ]);
    final state = await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    final first = ChapterList.nextToRead(state.chapters)!;
    model.setRead([first], true);
    expect(tracked, [
      [first.id],
    ]);
    expect(dropped, isEmpty);
    model.setRead([first], false);
    expect(tracked.length, 1, reason: 'unread is not sent to trackers');
    model.setRead([first], true, removeDownloads: true);
    expect(dropped, [
      [first.id],
    ]);
  });

  test('flags and the scanlator filter persist on the manga', () async {
    await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    model.setFlags(const ChapterFlags(0).withSortDescending(false).withUnreadFilter(TriFilter.only));
    var state = container.read(detailsModelProvider(key));
    expect(state.flags.sortDescending, isFalse);
    expect(state.flags.unreadFilter, TriFilter.only);
    model.setExcludedScanlators({'Some Scans'});
    state = container.read(detailsModelProvider(key));
    expect(state.excludedScanlators, {'Some Scans'});
  });

  test('adding to the library keeps categories and removing undoes it', () async {
    await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    final category = model.createCategory('Reading');
    model.setFavorite(true, categories: {category.id!});
    var state = container.read(detailsModelProvider(key));
    expect(state.favorite, isTrue);
    expect(state.categoryNames, ['Reading']);
    model.setFavorite(false);
    expect(container.read(detailsModelProvider(key)).favorite, isFalse);
  });

  test('mark previous as read reads every older chapter', () async {
    var state = await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    final newest = state.chapters.reduce((a, b) => a.sourceOrder < b.sourceOrder ? a : b);
    model.markPreviousRead(newest);
    state = container.read(detailsModelProvider(key));
    expect(state.chapters.where((c) => c.id != newest.id).every((c) => c.read), isTrue);
    expect(state.chapters.firstWhere((c) => c.id == newest.id).read, isFalse);
  });

  test('a details refresh records its outcome in Source health (iOS `health.record(.details)`)', () async {
    await loaded();
    final health = container.read(sourceHealthProvider);
    final outcomes = health.records[DemoSource.sourceId]?.outcomes ?? const [];
    expect(outcomes, isNotEmpty);
    expect(outcomes.last.operation, SourceOperation.details);
    expect(outcomes.last.succeeded, isTrue);
  });

  test('the latest reading position names the device the folder sync says set it', () async {
    final state = await loaded();
    final manga = state.manga!;
    final chapter = state.chapters.first;
    final stamp = DateTime.now().millisecondsSinceEpoch + 1000000;
    final key = '${manga.source}\n${manga.url}\n${chapter.url}';
    db.write({'chapters'}, (raw) {
      raw.execute('UPDATE chapters SET last_page_read = 22, read = 0 WHERE _id = ?', [chapter.id]);
      raw.execute('INSERT OR REPLACE INTO sync_changes(entity, key, field, updated_at) VALUES (?, ?, ?, ?)', ['chapter', key, 'lastPage', stamp]);
      raw.execute('INSERT OR REPLACE INTO sync_position_devices(key, device_id, device_name, updated_at) VALUES (?, ?, ?, ?)',
          [key, 'other-device', 'iPad', stamp]);
    });
    final position = ReadingPositionInfo.latest(db, manga.id!)!;
    expect(position.chapterId, chapter.id);
    expect(position.page, 22);
    expect(position.deviceName, 'iPad');
    final hint = ContinueHint.fromPosition(position, installId: 'this-device')!;
    expect(hint.page, 23);
    expect(hint.deviceName, 'iPad');
    expect(ContinueHint.fromPosition(position, installId: 'other-device'), isNull);
    // A later change on this device (a newer stamp than the device row) is this device's own.
    db.write({'chapters'}, (raw) {
      raw.execute('UPDATE sync_changes SET updated_at = ? WHERE key = ? AND field = ?', [stamp + 1, key, 'lastPage']);
    });
    expect(ReadingPositionInfo.latest(db, manga.id!)!.deviceName, isNull);
  });
}
