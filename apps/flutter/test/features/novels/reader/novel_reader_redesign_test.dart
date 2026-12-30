// The book reader redesign (main 6373e183a, iOS `NovelReaderModel+Continuous`, `NovelContinuous`,
// `NovelSleepTimer`, `NovelReaderBars`, `NovelReaderQuickSettings`; `NovelLibraryUpdate`): continuous scroll's host
// side, reading modes, auto-scroll, the sleep timer, selection actions and the book library's update and Surprise me.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/yorin_menu.dart';
import 'package:yorin/domain/novels/novel_continuous.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart';
import 'package:yorin/features/novels/details/novel_pace.dart';
import 'package:yorin/features/novels/library/novel_library_update.dart';
import 'package:yorin/features/novels/novel_hooks.dart';
import 'package:yorin/features/novels/reader/novel_annotations.dart';
import 'package:yorin/features/novels/reader/novel_reader_bars.dart';
import 'package:yorin/features/novels/reader/novel_reader_content.dart';
import 'package:yorin/features/novels/reader/novel_reader_host.dart';
import 'package:yorin/features/novels/reader/novel_reader_model.dart';
import 'package:yorin/features/novels/reader/novel_reader_quick_settings.dart';
import 'package:yorin/features/novels/reader/novel_reader_storage.dart';
import 'package:yorin/features/novels/reader/novel_sleep_timer.dart';
import 'package:yorin/features/novels/reader/novel_speaker.dart';

// MARK: Fakes

class _Repo implements NovelRepository {
  _Repo(this.novel, this.chapters);
  final NovelRecord novel;
  final List<NovelChapterRecord> chapters;
  final saved = <int, NovelProgress>{};

  @override
  NovelRecord? byId(int id) => novel;
  @override
  List<NovelChapterRecord> chaptersOf(int novelId) => [...chapters];
  @override
  void saveProgress(int chapterId, NovelProgress progress, {int? at}) => saved[chapterId] = progress;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Annotations implements NovelAnnotationStore {
  @override
  List<NovelAnnotation> of(int novelId) => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Loader implements NovelContentLoader {
  final requests = <int>[];
  final failing = <int>{};
  final pending = <int, Completer<NovelChapterContent>>{};
  bool hold = false;

  @override
  Future<NovelChapterContent> load({required NovelRecord novel, required NovelChapterRecord chapter, dynamic book, required bool isFileBook}) {
    final id = chapter.id!;
    requests.add(id);
    if (failing.contains(id)) return Future.error(Exception('offline'));
    final content = NovelChapterContent(html: '<p>Chapter $id</p>', baseUrl: 'https://site.test/$id', words: 2070);
    if (!hold) return Future.value(content);
    final c = Completer<NovelChapterContent>();
    pending[id] = c;
    return c.future.then((_) => content);
  }

  void release(int id) => pending.remove(id)?.complete(const NovelChapterContent(html: '', baseUrl: '', words: 0));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hub implements NovelHub {
  @override
  String? effectiveSite(int sourceId, {List<String> known = const []}) => null;
  @override
  bool isFileBook(NovelRecord novel, {String? firstChapterUrl}) => novel.filePath != null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Platform extends DefaultNovelPlatform {
  final read = <double>[];
  @override
  Future<void> chaptersRead(int novelId, List<double> numbers) async => read.addAll(numbers);
}

class _Engine implements NovelSpeechEngine {
  @override
  bool get available => true;
  @override
  Future<List<NovelVoice>> voices() async => const [];
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> speak(String text, {required double rate, required String voiceId}) async => true;
  @override
  Future<void> stop() async {}
  @override
  Future<void> release() async {}
}

class _Rig {
  _Rig({int startAt = 11}) {
    model = NovelReaderModel(
      novelId: 1,
      chapterId: startAt,
      deps: NovelReaderDeps(
        novels: repo,
        annotations: _Annotations(),
        storage: NovelReaderStorage(null),
        loader: loader,
        host: const DefaultNovelReaderHost(),
        platform: platform,
        pace: NovelPace(null),
        hub: _Hub(),
        engine: _Engine(),
        incognito: false,
        keepScreenOn: (_) async {},
        reduceMotion: () => true,
      ),
    );
    model.bridge.debugSink = sent.add;
  }

  static const novel = NovelRecord(id: 1, sourceId: 5, url: '/n', title: 'Novel');
  static final chapters = [
    for (var i = 10; i <= 13; i++) NovelChapterRecord(id: i, novelId: 1, url: '/c$i', name: 'Chapter ${i - 9}', number: (i - 9).toDouble()),
  ];

  final repo = _Repo(novel, chapters);
  final loader = _Loader();
  final platform = _Platform();
  final sent = <Map<String, Object?>>[];
  late final NovelReaderModel model;

  void receive(Map<String, dynamic> message) => model.bridge.onMessage?.call(message);

  List<Map<String, Object?>> ofType(String type) => [for (final m in sent) if (m['type'] == type) m];

  /// Opens the reader in continuous scroll on chapter [startAt].
  Future<void> open({bool continuous = true}) async {
    model.continuousOn = continuous;
    model.settings = model.settings.set('mode', 'scroll');
    await model.start(systemDark: false);
    receive({'type': 'ready'});
    await pumpEventQueue();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    NovelReaderModel.prependDelay = Duration.zero;
    NovelReaderModel.headingDelay = Duration.zero;
  });

  group('NovelContinuous (iOS NovelContinuousTests)', () {
    const order = [10, 11, 12, 13];

    test('appends the chapter after the last loaded, and stops at the end of the book', () {
      expect(NovelContinuous.nextToAppend(order, [11]), 2);
      expect(NovelContinuous.nextToAppend(order, [11, 12]), 3);
      expect(NovelContinuous.nextToAppend(order, [12, 13]), isNull);
      expect(NovelContinuous.nextToAppend(order, []), isNull);
      expect(NovelContinuous.nextToAppend(order, [99]), isNull);
    });

    test('prepends the chapter before the first loaded', () {
      expect(NovelContinuous.previousToPrepend(order, [12, 13]), 1);
      expect(NovelContinuous.previousToPrepend(order, [10, 11]), isNull);
      expect(NovelContinuous.previousToPrepend(order, []), isNull);
    });

    test('crossing down finishes every chapter passed; up finishes nothing', () {
      expect(NovelContinuous.crossing(11, 12, order), const NovelCrossing(finished: [11], backwards: false));
      expect(NovelContinuous.crossing(10, 12, order), const NovelCrossing(finished: [10, 11], backwards: false));
      expect(NovelContinuous.crossing(12, 11, order), const NovelCrossing(finished: [], backwards: true));
      expect(NovelContinuous.crossing(11, 11, order), isNull);
      expect(NovelContinuous.crossing(11, 99, order), isNull);
    });

    test('divider detail from words', () {
      expect(NovelContinuous.dividerDetail(2070, 230), 'about 9 min');
      expect(NovelContinuous.dividerDetail(40, 230), 'under 1 min');
      expect(NovelContinuous.dividerDetail(0, 230), isEmpty);
    });

    test('auto-scroll speed steps', () {
      expect(NovelAutoScroll.clamped(0), 1);
      expect(NovelAutoScroll.clamped(99), 10);
      expect(NovelAutoScroll.startStep(0), 3);
      expect(NovelAutoScroll.startStep(6), 6);
      expect(NovelAutoScroll.wordsPerMinute(3), 219);
      expect(NovelAutoScroll.label(3), 'Speed 3 · about 219 words a minute');
    });
  });

  group('the continuous scroll host', () {
    test('open turns continuous on, appends the next chapter with its divider, then puts the previous one above', () async {
      final rig = _Rig();
      await rig.open();
      final open = rig.ofType('open').single;
      expect(open['chapter'], 11);
      expect(open['next'], isNull, reason: 'no end card in continuous scroll');
      expect((open['settings']! as Map)['showHeader'], isFalse, reason: 'the scroll modes show the status natively');
      expect(rig.ofType('continuous').single['on'], isTrue);
      final appends = rig.ofType('append');
      expect(appends.map((m) => m['chapter']), [12, 10]);
      expect(appends.first['before'], isNull);
      expect(appends.first['detail'], 'about 9 min');
      expect(appends.first['kicker'], isNotNull);
      expect(appends.last['before'], isTrue);
      expect(rig.model.loadedIds, [10, 11, 12]);
      // Still at the top of the opened chapter: its heading is put back in view.
      expect(rig.ofType('activateChapter').single['chapter'], 11);
      rig.model.dispose();
    });

    test('Scroll mode sends continuous off and appends nothing', () async {
      final rig = _Rig();
      await rig.open(continuous: false);
      expect(rig.ofType('continuous').single['on'], isFalse);
      expect(rig.ofType('append'), isEmpty);
      expect(rig.ofType('open').single['next'], isNotNull);
      rig.model.dispose();
    });

    test('chapterActive going down marks the chapter passed as read and keeps one ahead', () async {
      final rig = _Rig(startAt: 10);
      await rig.open();
      expect(rig.model.loadedIds, [10, 11]);
      rig.receive({'type': 'chapterActive', 'chapter': 11});
      await pumpEventQueue();
      expect(rig.model.chapter?.id, 11);
      expect(rig.repo.saved[10]!.markRead, isTrue);
      expect(rig.platform.read, [1.0]);
      expect(rig.model.loadedIds.last, 12, reason: 'the chapter after the active one is appended');
      // A fast scroll that skips a chapter reads every chapter passed.
      rig.receive({'type': 'chapterActive', 'chapter': 13});
      await pumpEventQueue();
      expect(rig.repo.saved[12]!.markRead, isTrue);
      expect(rig.platform.read, [1.0, 2.0, 3.0]);
      rig.model.dispose();
    });

    test('chapterActive going up reads nothing', () async {
      final rig = _Rig(startAt: 11);
      await rig.open();
      rig.repo.saved.clear();
      rig.receive({'type': 'chapterActive', 'chapter': 10});
      await pumpEventQueue();
      expect(rig.model.chapter?.id, 10);
      expect(rig.repo.saved, isEmpty);
      rig.model.dispose();
    });

    test('a chapter that fails to load shows Retry, which asks again', () async {
      final rig = _Rig(startAt: 10);
      rig.loader.failing.add(11);
      await rig.open();
      expect(rig.model.appendFailure, isNotNull);
      expect(rig.model.appending, isFalse);
      rig.loader.failing.clear();
      rig.model.retryAppend();
      await pumpEventQueue();
      expect(rig.model.appendFailure, isNull);
      expect(rig.ofType('append').map((m) => m['chapter']), [11]);
      rig.model.dispose();
    });

    test('nearEnd asks for the next chapter; the end of the book in continuous scroll finishes it', () async {
      final rig = _Rig(startAt: 13);
      await rig.open();
      rig.receive({'type': 'nearEnd', 'chapter': 13});
      expect(rig.ofType('append').where((m) => m['before'] != true), isEmpty);
      rig.receive({
        'type': 'position',
        'locator': {'chapter': 13, 'progression': 0.99, 'block': 0, 'offset': 0},
        'page': 0,
        'pages': 1,
      });
      expect(rig.repo.saved[13]!.markRead, isTrue);
      expect(rig.model.chromeVisible, isTrue, reason: 'the end of the book brings the bars up');
      rig.model.dispose();
    });

    test('a new open drops a late append (the token)', () async {
      final rig = _Rig(startAt: 10);
      rig.loader.hold = true;
      final started = rig.open();
      await pumpEventQueue();
      rig.loader.release(10);
      await started;
      await pumpEventQueue();
      // The append of 11 is in flight; opening another chapter makes it stale.
      rig.model.open(2);
      await pumpEventQueue();
      rig.loader.release(11);
      await pumpEventQueue();
      expect(rig.ofType('append').where((m) => m['chapter'] == 11 && m['before'] != true), isEmpty);
      rig.model.dispose();
    });
  });

  group('reading modes, auto-scroll and the chrome lines', () {
    test('the mode is the scroll setting plus this device’s continuous choice; switching reopens in place', () async {
      final rig = _Rig();
      await rig.open(continuous: false);
      expect(rig.model.readingMode, NovelReadingMode.scroll);
      rig.model.setReadingMode(NovelReadingMode.continuous);
      expect(rig.model.continuousActive, isTrue);
      await pumpEventQueue();
      expect(rig.ofType('open'), hasLength(2), reason: 'appended chapters come or go with the mode');
      rig.model.setReadingMode(NovelReadingMode.paged);
      expect(rig.model.readingMode, NovelReadingMode.paged);
      expect(rig.model.settings.mode, 'paged');
      expect(rig.model.continuousActive, isFalse);
      expect(rig.model.autoScrollAvailable, isFalse);
      rig.model.dispose();
    });

    test('auto-scroll starts at the saved step or 3, setAutoSpeed clamps, the end of the book stops it', () async {
      final rig = _Rig(startAt: 13);
      await rig.open();
      rig.model.toggleAuto();
      expect(rig.model.autoRunning, isTrue);
      expect(rig.model.settings.autoScroll, 3);
      rig.model.setAutoSpeed(42);
      expect(rig.model.settings.autoScroll, 10);
      rig.model.reachedEnd();
      expect(rig.model.autoRunning, isFalse);
      rig.model.dispose();
    });

    test('chapter, page and progress lines; percent status names the chapter', () async {
      final rig = _Rig();
      await rig.open();
      rig.receive({
        'type': 'position',
        'locator': {'chapter': 11, 'progression': 0.34, 'block': 0, 'offset': 0},
        'page': 6,
        'pages': 21,
        'minutesLeft': 6,
      });
      expect(rig.model.chapterLine, 'Ch. 2 · Chapter 2');
      expect(rig.model.pageLine, 'Page 7 of 21');
      expect(rig.model.progressLine, '34% · 6 min left');
      expect(rig.model.overlayStatus, 'Ch. 2 · 34%');
      rig.model.dispose();
    });

    test('the chrome message follows the bars; selection actions go to the page', () async {
      final rig = _Rig();
      await rig.open();
      rig.receive({'type': 'tapCentre'});
      expect(rig.ofType('chrome').last['on'], isTrue);
      rig.model.hideChrome();
      expect(rig.ofType('chrome').last['on'], isFalse);
      rig.model.highlightSelection();
      expect(rig.ofType('highlightSelection').single['color'], 0);
      rig.model.readAloudSelection();
      expect(rig.ofType('readAloudSelection'), hasLength(1));
      rig.model.dispose();
    });
  });

  group('the bars lay out on a phone', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final palette = AppTheme.tachiyomi.palette(dark: true);
      await tester.pumpWidget(YorinTheme(
        palette: palette,
        dark: true,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: true),
          home: CupertinoPageScaffold(child: Align(alignment: Alignment.bottomCenter, child: child)),
        ),
      ));
      await tester.pump();
    }

    testWidgets('top bar, bottom card, quick settings tabs and the read-aloud panel', (tester) async {
      final rig = _Rig();
      await tester.runAsync(rig.open);
      final model = rig.model;
      await pump(
        tester,
        Column(mainAxisSize: MainAxisSize.min, children: [
          NovelReaderTopBar(model: model, webUrl: Uri.parse('https://site.test/c11'), onBack: () {}, onWebView: () {}, onDetails: () {}),
          NovelReaderBottomBar(model: model, onQuick: (_) {}, onSettings: () {}),
        ]),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Novel'), findsOneWidget);
      expect(find.text('Continuous'), findsOneWidget);
      expect(find.text('Aa'), findsOneWidget);
      expect(find.bySemanticsLabel('Auto-scroll'), findsOneWidget, reason: 'auto-scroll shows in the scroll modes');

      for (final tab in NovelQuickTab.values) {
        await pump(tester, NovelReaderQuickSettings(model: model, tab: tab, onTab: (_) {}, onAll: () {}, onClose: () {}));
        expect(tester.takeException(), isNull, reason: tab.title);
      }
      expect(find.text('Follow the system appearance'), findsOneWidget);

      await pump(tester, NovelReadAloudPanel(model: model, voiceName: 'Ava', onSpeedVoice: () {}));
      expect(tester.takeException(), isNull);
      expect(find.text('Reading aloud · Ava'), findsOneWidget);
      expect(find.text('Stop reading aloud'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    });
  });

  group('menus', () {
    test('reading mode menu checks the current mode; speed menu lists the ten steps', () async {
      final rig = _Rig();
      await rig.open();
      final modes = NovelReaderBottomBar.modeEntries(rig.model).cast<YorinMenuAction>();
      expect([for (final m in modes) m.label], ['Paged', 'Scroll', 'Continuous']);
      expect([for (final m in modes) m.selected], [false, false, true]);
      final speed = NovelReaderBottomBar.speedEntries(rig.model);
      expect((speed.first as YorinMenuHeader).text, 'Auto-scroll speed');
      expect(speed.whereType<YorinMenuAction>(), hasLength(10));
      rig.model.dispose();
    });

    test('quick settings texts', () {
      expect([for (final f in NovelReaderQuickSettings.fonts) NovelReaderQuickSettings.fontName(f)], ['Newsreader', 'Atkinson', 'Serif', 'Sans']);
      expect(NovelReaderQuickSettings.autoScrollNote(0),
          'Speed 3 · about 219 words a minute. It pauses while you touch the page and stops at the end of the book.');
      expect([for (final m in NovelReadingMode.values) m.explanation], [
        'One page at a time. Tap the sides or swipe to turn.',
        'The chapter scrolls. At its end, the next one opens.',
        'Chapters follow each other as you scroll, like the manga long strip.',
      ]);
    });
  });

  group('sleep timer (iOS NovelSleepTimer)', () {
    test('choices, end of chapter stops once, Off and a second tap clear it', () {
      final timer = NovelSleepTimer();
      var fired = 0;
      timer.onFire = () => fired++;
      expect([for (final c in NovelSleepTimer.choices) c.title], ['10 minutes', '20 minutes', '30 minutes', '60 minutes', 'End of chapter']);
      expect(timer.chapterFinished(), isFalse);
      timer.set(const NovelSleepOption.endOfChapter());
      expect(timer.chapterFinished(), isTrue);
      expect(fired, 1);
      expect(timer.option, isNull);
      timer.set(const NovelSleepOption.minutes(10));
      final entries = NovelReadAloudPanel.sleepEntries(timer);
      expect((entries.last as YorinMenuAction).label, 'Off');
      (entries[1] as YorinMenuAction).onTap();
      expect(timer.option, isNull, reason: 'tapping the set choice clears it');
      timer.dispose();
    });

    testWidgets('minutes fire after their time', (tester) async {
      final timer = NovelSleepTimer();
      var fired = 0;
      timer.onFire = () => fired++;
      timer.set(const NovelSleepOption.minutes(10));
      await tester.pump(const Duration(minutes: 9));
      expect(fired, 0);
      await tester.pump(const Duration(minutes: 1));
      expect(fired, 1);
      timer.dispose();
    });
  });

  group('book library update (iOS NovelLibraryUpdateTests)', () {
    LibraryNovel item(int id, {NovelKind kind = NovelKind.web, int source = 5, String? file, int unread = 0, int read = 0, List<int> categories = const []}) =>
        LibraryNovel(
          novel: NovelRecord(id: id, sourceId: source, url: '/n$id', title: 'Novel $id', kind: kind, filePath: file),
          unread: unread,
          readCount: read,
          totalChapters: 10,
          lastRead: 0,
          latestFetch: 0,
          categoryIds: categories,
          newChapters: 0,
          progress: 0,
        );

    test('updates only novels with a plugin source; a category keeps its members', () {
      final items = [item(1), item(2, kind: NovelKind.light), item(3, kind: NovelKind.book, file: 'a.epub'), item(4, source: 99), item(5, file: 'x.txt')];
      expect(NovelLibraryUpdate.candidates(items, trackerSourceId: 99).map((n) => n.id), [1, 2]);
      final grouped = [item(1, categories: [7]), item(2, categories: [8]), item(3)];
      expect(NovelLibraryUpdate.candidates(grouped, categoryId: 7, trackerSourceId: 99).map((n) => n.id), [1]);
    });

    test('summary line', () {
      expect(NovelLibraryUpdate.summary([0, 0], failed: 0), 'Nothing new');
      expect(NovelLibraryUpdate.summary([3, 2, 0], failed: 0), '5 new chapters in 2 novels');
      expect(NovelLibraryUpdate.summary([1], failed: 1), "1 new chapter in 1 novel · 1 couldn't update");
      expect(NovelLibraryUpdate.summary([], failed: 2), "Nothing new · 2 couldn't update");
    });

    test('Surprise me prefers started, then unread, then any', () {
      final started = item(1, unread: 4, read: 2);
      final fresh = item(2, unread: 9);
      final done = item(3, read: 10);
      expect(NovelLibraryUpdate.surprise([done, fresh, started], random: (_) => 0)?.id, 1);
      expect(NovelLibraryUpdate.surprise([done, fresh], random: (_) => 0)?.id, 2);
      expect(NovelLibraryUpdate.surprise([done], random: (_) => 0)?.id, 3);
      expect(NovelLibraryUpdate.surprise([], random: (_) => 0), isNull);
    });

    test('the updater counts progress, sums new chapters and failures, and says when there is nothing to update', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final seen = <String>[];
      final saved = NovelLibraryUpdater.refresh;
      addTearDown(() => NovelLibraryUpdater.refresh = saved);
      NovelLibraryUpdater.refresh = (ref, novel) async {
        seen.add(novel.title);
        if (novel.id == 2) throw Exception('down');
        return novel.id == 1 ? 3 : 0;
      };
      final updater = container.read(novelLibraryUpdaterProvider.notifier);
      final states = <NovelLibraryUpdateState>[];
      container.listen(novelLibraryUpdaterProvider, (_, next) => states.add(next), fireImmediately: false);
      await updater.update([item(1), item(2), item(3)]);
      expect(seen, ['Novel 1', 'Novel 2', 'Novel 3']);
      expect(states.where((s) => s.updating != null).map((s) => s.updating!.done).toSet(), {0, 1, 2});
      expect(container.read(novelLibraryUpdaterProvider).summary, "3 new chapters in 1 novel · 1 couldn't update");
      await updater.update([item(9, kind: NovelKind.book, file: 'b.epub')]);
      expect(container.read(novelLibraryUpdaterProvider).summary, 'Nothing to update here. Books and imported files have no source to check.');
    });
  });
}
