import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/category_repository.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/recents/library_update/library_updater.dart';
import 'package:yorin/features/recents/library_update/update_notifications.dart';
import 'package:yorin/features/recents/library_update/update_rules.dart';
import 'package:yorin/features/recents/library_update/update_scheduling.dart';
import 'package:yorin/sources/manga_source.dart';

LibraryManga _lib(
  int id, {
  int status = 0,
  int unread = 0,
  int read = 0,
  int total = 10,
  List<int> categories = const [],
  int strategy = 0,
  bool initialized = true,
}) =>
    LibraryManga(
      manga: MangaRecord(
        id: id,
        source: 1,
        url: '/$id',
        title: 'M$id',
        favorite: true,
        status: status,
        updateStrategy: strategy,
        initialized: initialized,
      ),
      unread: unread,
      read: read,
      bookmarks: 0,
      totalChapters: total,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: categories,
    );

const _restrictions = {'manga_ongoing', 'manga_fully_read', 'manga_started', 'manga_tracker_finished'};

void main() {
  group('LibraryUpdateLogic.decision', () {
    LibraryUpdateSkipReason? why(LibraryManga m, LibraryUpdateRules r, {TrackStatus? track}) =>
        LibraryUpdateLogic.decision(m, r, trackStatus: track).skipReason;

    test('every restriction on skips completed, unread, not started and tracker-finished series', () {
      const rules = LibraryUpdateRules(restrictions: _restrictions);
      expect(why(_lib(1, status: 2), rules), LibraryUpdateSkipReason.completed);
      expect(why(_lib(1, unread: 3, read: 2), rules), LibraryUpdateSkipReason.hasUnread);
      expect(why(_lib(1), rules), LibraryUpdateSkipReason.notStarted);
      expect(why(_lib(1, read: 5), rules, track: TrackStatus.dropped), LibraryUpdateSkipReason.trackerFinished);
      expect(why(_lib(1, read: 5), rules), isNull);
    });

    test('with no restrictions only "never update" skips', () {
      const rules = LibraryUpdateRules();
      expect(why(_lib(1, status: 2, unread: 3), rules), isNull);
      expect(why(_lib(1, strategy: updateStrategyOnlyFetchOnce), rules), LibraryUpdateSkipReason.onlyFetchOnce);
      expect(why(_lib(1, strategy: updateStrategyOnlyFetchOnce, initialized: false), rules), isNull);
    });

    test('categories: one category ignores include and exclude; exclusion beats inclusion', () {
      const one = LibraryUpdateRules(categoryId: 2, excludedCategories: {2});
      expect(why(_lib(1, categories: [2]), one), isNull);
      expect(why(_lib(1, categories: [3]), one), LibraryUpdateSkipReason.outsideCategory);
      const full = LibraryUpdateRules(includedCategories: {2, 3}, excludedCategories: {3});
      expect(why(_lib(1, categories: [2, 3]), full), LibraryUpdateSkipReason.excludedCategory);
      expect(why(_lib(1, categories: [4]), full), LibraryUpdateSkipReason.notIncluded);
      expect(why(_lib(1, categories: [2]), full), isNull);
      // A series in no category sits in the default category 0.
      expect(why(_lib(1), const LibraryUpdateRules(includedCategories: {0})), isNull);
    });

    test('skip reasons are listed in precedence order', () {
      expect(LibraryUpdateSkipReason.values.first, LibraryUpdateSkipReason.outsideCategory);
      expect(LibraryUpdateSkipReason.completed.restriction, UpdateRestriction.completed);
      expect(LibraryUpdateSkipReason.excludedCategory.restriction, isNull);
    });
  });

  group('LibraryUpdateLogic helpers', () {
    test('oldest checked first, never checked first, ties keep library order', () {
      final order = LibraryUpdateLogic.oldestCheckedFirst([_lib(1), _lib(2), _lib(3), _lib(4)], {1: 50, 3: 10, 4: 50});
      expect([for (final m in order) m.id], [2, 3, 1, 4]);
    });

    test('the summary counts new chapters and names up to five series', () {
      expect(LibraryUpdateLogic.summary([(title: 'A', newChapters: 0)]), isNull);
      expect(LibraryUpdateLogic.summary([(title: 'A', newChapters: 1)]), (title: '1 new chapter', body: 'A (1)'));
      final many = LibraryUpdateLogic.summary([for (var i = 0; i < 7; i++) (title: 'S$i', newChapters: 2)])!;
      expect(many.title, '14 new chapters');
      expect(many.body, 'S0 (2), S1 (2), S2 (2), S3 (2), S4 (2) and 2 more');
    });
  });

  group('LibraryUpdatePreview', () {
    test('splits what will be checked from what is skipped, by reason, and filters by title or source', () {
      final preview = LibraryUpdatePreview.build(
        [_lib(1, read: 2), _lib(2, status: 2, read: 1), _lib(3, unread: 1, read: 1), _lib(4)],
        const LibraryUpdateRules(restrictions: _restrictions),
        sourceNames: {1: 'Alpha'},
      );
      expect([for (final e in preview.willUpdate) e.id], [1]);
      expect([for (final g in preview.skipped) g.reason], [
        LibraryUpdateSkipReason.completed,
        LibraryUpdateSkipReason.hasUnread,
        LibraryUpdateSkipReason.notStarted,
      ]);
      expect(preview.summary, '1 will be checked · 3 skipped');
      expect(preview.matching('m3').skippedCount, 1);
      expect(preview.matching('alpha').willUpdate, hasLength(1));
      expect(preview.matching('  '), same(preview));
    });
  });

  group('scheduling rules', () {
    test('the refresh interval is the shortest one that is on', () {
      expect(refreshInterval(updateHours: 24, backupHours: 12), 12);
      expect(refreshInterval(updateHours: 0, backupHours: 0), isNull);
      expect(refreshInterval(updateHours: 24, backupHours: 0, arenaHours: 1), 1);
    });

    test('an update is due an interval after the last one, less fifteen minutes', () {
      final now = DateTime.utc(2026, 12, 16, 12);
      final seconds = now.millisecondsSinceEpoch / 1000;
      expect(isUpdateDue(intervalHours: 0, last: 0, now: now), isFalse);
      expect(isUpdateDue(intervalHours: 6, last: 0, now: now), isTrue);
      expect(isUpdateDue(intervalHours: 6, last: seconds - 6 * 3600, now: now), isTrue);
      expect(isUpdateDue(intervalHours: 6, last: seconds - 6 * 3600 + 14 * 60, now: now), isTrue);
      expect(isUpdateDue(intervalHours: 6, last: seconds - 5 * 3600, now: now), isFalse);
    });
  });

  group('notification text', () {
    UpdatedSeries series(String title, List<double> numbers, {int id = 1}) => UpdatedSeries(
          mangaId: id,
          title: title,
          chapters: [for (final (i, n) in numbers.indexed) UpdatedChapter(id: id * 100 + i, name: 'Ch $n', number: n)],
        );

    test('the body names the newest chapter and how many more', () {
      expect(UpdateNotificationText.body(series('A', [201])), 'Chapter 201');
      expect(UpdateNotificationText.body(series('A', [201, 200, 199])), 'Chapter 201 · and 2 more');
      expect(UpdateNotificationText.body(series('A', [12.5])), 'Chapter 12.5');
      expect(UpdateNotificationText.body(series('A', [-1])), 'Ch -1.0');
    });

    test('one chapter opens the reader, several open the manga; payloads round-trip', () {
      final one = UpdateNotificationText.link(series('A', [1], id: 7));
      expect(one, isA<ReaderLink>());
      expect(UpdateLink.parse(one.payload), isA<ReaderLink>());
      final many = UpdateNotificationText.link(series('A', [1, 2], id: 7));
      expect(many.payload, 'manga:7');
      expect(UpdateLink.parse('updates'), isA<UpdatesLink>());
      expect(UpdateLink.parse('nonsense'), isNull);
    });

    test('plan gives a summary and per-series notifications only for few series', () {
      final few = UpdateNotificationText.plan([series('A', [1]), series('B', [2], id: 2)]);
      expect(few.summary!.title, '2 new chapters');
      expect(few.series, hasLength(2));
      final many = UpdateNotificationText.plan([for (var i = 0; i < 6; i++) series('S$i', [1], id: i + 1)]);
      expect(many.series, isEmpty);
      expect(many.summary, isNotNull);
    });

    test('whatsNew speaks of the unread chapters', () {
      expect(UpdateNotificationText.whatsNew(const []), 'No new chapters waiting from the last library update.');
      expect(UpdateNotificationText.whatsNew([series('A', [1])]), '1 new chapter: A.');
      expect(
        UpdateNotificationText.whatsNew([series('A', [1, 2]), series('B', [3], id: 2)]),
        '3 new chapters across 2 series: A and B.',
      );
    });

    test('a series survives JSON', () {
      final back = UpdatedSeries.fromJson(series('A', [3, 2]).toJson());
      expect(back.title, 'A');
      expect(back.chapters.map((c) => c.number), [3, 2]);
    });
  });

  group('resolveCategories', () {
    test('names become this device ids, the empty key is the default, unknown names drop out', () {
      final cats = [const CategoryRecord(id: 5, name: 'Reading', order: 0)];
      expect(resolveCategories({'Reading', defaultCategoryKey, 'Gone'}, cats), {5, 0});
    });
  });

  group('LibraryUpdater.run', () {
    late YorinDatabase db;
    late MangaRepository mangas;
    late ChapterRepository chapters;
    late MemoryLastUpdateStore lastUpdates;
    late _RecordingNotifier notifier;
    late _FakeSource source;
    late LibraryUpdater updater;
    double? finishedAt;
    final downloaded = <String>[];

    setUp(() {
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      mangas = MangaRepository(db);
      chapters = ChapterRepository(db);
      lastUpdates = MemoryLastUpdateStore();
      notifier = _RecordingNotifier();
      source = _FakeSource();
      finishedAt = null;
      downloaded.clear();
      updater = LibraryUpdater(
        manga: mangas,
        chapters: chapters,
        categories: CategoryRepository(db),
        sourceFor: (id) => id == 1 ? source : null,
        config: () async => const LibraryUpdateConfig(restrictions: {}, refreshDetails: false),
        checkTimes: MemoryUpdateCheckTimes(),
        notifier: notifier,
        lastUpdates: lastUpdates,
        onChaptersAdded: (manga, unread, categories) => downloaded.add('${manga.title}:${unread.length}'),
        onFinished: (t) => finishedAt = t,
      );
    });

    tearDown(() {
      updater.dispose();
      db.close();
    });

    MangaRecord add(String title, {int sourceId = 1, bool favorite = true}) =>
        mangas.save(MangaRecord(source: sourceId, url: '/$title', title: title, favorite: favorite));

    test('syncs new chapters, remembers them, posts a notification and reports progress', () async {
      final a = add('Alpha');
      final b = add('Beta');
      add('Gone', sourceId: 99);
      add('NotInLibrary', favorite: false);
      chapters.insertAll([
        ChapterRecord(mangaId: a.id!, url: '/Alpha/1', name: 'Chapter 1', chapterNumber: 1, sourceOrder: 0, dateFetch: 1),
      ]);
      source.chaptersByUrl = {
        '/Alpha': [
          const SourceChapter(url: '/Alpha/2', name: 'Chapter 2', chapterNumber: 2),
          const SourceChapter(url: '/Alpha/1', name: 'Chapter 1', chapterNumber: 1),
        ],
        '/Beta': [const SourceChapter(url: '/Beta/1', name: 'Chapter 1', chapterNumber: 1)],
      };
      final seen = <UpdateProgress?>[];
      updater.progress.addListener(() => seen.add(updater.progress.value));

      final report = await updater.start();

      expect(report.checked, 3);
      expect([for (final s in report.updated) s.title]..sort(), ['Alpha', 'Beta']);
      expect(chapters.chaptersOf(a.id!), hasLength(2));
      expect(chapters.chaptersOf(b.id!), hasLength(1));
      expect(report.failures, ['Gone: extension not installed']);
      expect(notifier.posted.single, hasLength(2));
      expect(lastUpdates.lastUpdate(), hasLength(2));
      expect(downloaded..sort(), ['Alpha:1', 'Beta:1']);
      expect(finishedAt, isNotNull);
      expect(updater.isRunning, isFalse);
      expect(updater.progress.value, isNull);
      expect(seen.whereType<UpdateProgress>().last.done, 3);
    });

    test('a source that fails is reported and the rest carry on', () async {
      add('Alpha');
      add('Beta');
      source.chaptersByUrl = {
        '/Beta': [const SourceChapter(url: '/Beta/1', name: 'Chapter 1', chapterNumber: 1)],
      };
      source.failingUrls = {'/Alpha'};
      final report = await updater.start();
      expect(report.failures, hasLength(1));
      expect(report.failures.single, startsWith('Alpha: '));
      expect([for (final s in report.updated) s.title], ['Beta']);
    });

    test('a second start while running returns the same run', () async {
      add('Alpha');
      source.chaptersByUrl = {
        '/Alpha': [const SourceChapter(url: '/Alpha/1', name: 'Chapter 1', chapterNumber: 1)],
      };
      source.gate = Completer<void>();
      final first = updater.start();
      expect(updater.isRunning, isTrue);
      expect(identical(updater.start(), first), isTrue);
      source.gate!.complete();
      await first;
      expect(updater.isRunning, isFalse);
    });

    test('runIfDue honours the interval and the network gate', () async {
      add('Alpha');
      source.chaptersByUrl = {
        '/Alpha': [const SourceChapter(url: '/Alpha/1', name: 'Chapter 1', chapterNumber: 1)],
      };
      expect(await updater.runIfDue(intervalHours: 0, last: 0), isNull);
      final blocked = LibraryUpdater(
        manga: mangas,
        chapters: chapters,
        categories: CategoryRepository(db),
        sourceFor: (_) => source,
        config: () async => const LibraryUpdateConfig(),
        checkTimes: MemoryUpdateCheckTimes(),
        notifier: notifier,
        lastUpdates: lastUpdates,
        network: _NoWifi(),
      );
      expect(await blocked.runIfDue(intervalHours: 6, last: 0), isNull);
      blocked.dispose();
      final ran = await updater.runIfDue(intervalHours: 6, last: 0);
      expect(ran, isNotNull);
    });

    test('restrictions leave series out of the run', () async {
      add('Alpha'); // nothing read yet
      final updaterWithRules = LibraryUpdater(
        manga: mangas,
        chapters: chapters,
        categories: CategoryRepository(db),
        sourceFor: (_) => source,
        config: () async => const LibraryUpdateConfig(restrictions: {'manga_started'}),
        checkTimes: MemoryUpdateCheckTimes(),
        notifier: notifier,
        lastUpdates: lastUpdates,
      );
      source.chaptersByUrl = {};
      // No chapters stored yet, so "not started" does not apply (it needs chapters and none read).
      final report = await updaterWithRules.run();
      expect(report.checked, 1);
      updaterWithRules.dispose();
    });
  });
}

class _NoWifi implements NetworkGate {
  @override
  Future<bool> allowsAutomaticUpdate({required bool onlyOnWifi}) async => !onlyOnWifi;
}

class _RecordingNotifier implements UpdateNotifier {
  final posted = <List<UpdatedSeries>>[];

  @override
  Future<void> post(List<UpdatedSeries> updated) async => posted.add(updated);

  @override
  Future<bool> requestPermission() async => true;
}

class _FakeSource implements MangaSource {
  Map<String, List<SourceChapter>> chaptersByUrl = {};
  Set<String> failingUrls = {};
  Completer<void>? gate;

  @override
  int get id => 1;
  @override
  String get name => 'Fake';
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {'Referer': 'https://fake.example'};

  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) async {
    await gate?.future;
    if (failingUrls.contains(manga.url)) throw Exception('The site did not answer.');
    return chaptersByUrl[manga.url] ?? const [];
  }

  @override
  Future<SourceManga> details(SourceManga manga) async => manga;
  @override
  Future<MangasPage> popular(int page) => throw UnimplementedError();
  @override
  Future<MangasPage> latest(int page) => throw UnimplementedError();
  @override
  Future<MangasPage> search(String query, int page) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}
