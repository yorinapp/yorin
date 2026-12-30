import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_items.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/manga_source.dart';

import '../harness.dart';

void main() {
  final demo = DemoSource();

  Future<(ProviderContainer, ReaderArgs)> open(int titleIndex, {int? chapterIndex}) async {
    final manga = await demo.details(SourceManga(url: '/manga/$titleIndex', title: ''));
    final chapters = await demo.chapters(manga);
    final args = ReaderArgs(
      sourceId: demo.id,
      manga: manga,
      chapters: chapters,
      chapterIndex: chapterIndex ?? chapters.length - 1,
    );
    final container = ProviderContainer(overrides: sourceOverrides([demo]));
    addTearDown(container.dispose);
    container.listen(readerProvider(args), (_, _) {});
    await pumpEventQueue();
    return (container, args);
  }

  test('opens the chapter on its first page in right to left', () async {
    final (container, args) = await open(0);
    final state = container.read(readerProvider(args));
    expect(state.pageCount, demo.pageCountOf(0, 1));
    expect(state.page, 0);
    expect(state.mode, ReadingMode.rightToLeft);
    expect(state.menuVisible, isFalse);
  });

  test('the next chapter is appended after a transition near the end, and reading carries on into it', () async {
    final (container, args) = await open(0);
    final notifier = container.read(readerProvider(args).notifier);
    final count = demo.pageCountOf(0, 1);
    notifier.setPage(count - 1);
    await pumpEventQueue();
    var state = container.read(readerProvider(args));
    // This chapter's pages, its transition, then the next chapter's pages and transition.
    expect(state.items[count], isA<TransitionItem>());
    expect((state.items[count] as TransitionItem).to, args.chapterIndex - 1);
    expect(state.items[count + 1], isA<PageItem>());
    expect(state.isLoaded(args.chapterIndex - 1), isTrue);
    notifier.didShow(count);
    expect(container.read(readerProvider(args)).chapterEnds, 1);
    notifier.didShow(count + 1);
    state = container.read(readerProvider(args));
    expect(args.chapters[state.chapterIndex].name, 'Chapter 2');
    expect(state.page, 0);
    // Back across the transition: the first chapter again, at its last page.
    notifier.didShow(count - 1);
    state = container.read(readerProvider(args));
    expect(args.chapters[state.chapterIndex].name, 'Chapter 1');
    expect(state.page, count - 1);
  });

  test('the chapter buttons open a chapter from scratch on its first page', () async {
    final (container, args) = await open(0);
    final notifier = container.read(readerProvider(args).notifier);
    notifier.nextChapter();
    await pumpEventQueue();
    var state = container.read(readerProvider(args));
    expect(args.chapters[state.chapterIndex].name, 'Chapter 2');
    expect(state.items.first, isA<PageItem>());
    expect((state.items.first as PageItem).chapter, state.chapterIndex);
    notifier.previousChapter();
    await pumpEventQueue();
    state = container.read(readerProvider(args));
    expect(args.chapters[state.chapterIndex].name, 'Chapter 1');
    expect(state.page, 0);
  });

  test('the first chapter has no previous one and the newest no next one', () async {
    final (container, args) = await open(0, chapterIndex: 0);
    final notifier = container.read(readerProvider(args).notifier);
    expect(notifier.hasNextChapter, isFalse);
    expect(notifier.hasPreviousChapter, isTrue);
    notifier.nextChapter();
    await pumpEventQueue();
    expect(container.read(readerProvider(args)).chapterIndex, 0);
  });

  test("the mode is the series' own or the default, never guessed from the page shape", () async {
    final (container, args) = await open(DemoSource.longStripIndex);
    final notifier = container.read(readerProvider(args).notifier);
    expect(container.read(readerProvider(args)).mode, ReadingMode.rightToLeft);
    notifier.setMode(ReadingMode.leftToRight);
    notifier.openChapter(0);
    await pumpEventQueue();
    expect(container.read(readerProvider(args)).mode, ReadingMode.leftToRight);
  });

  test('the menu toggles and pages clamp', () async {
    final (container, args) = await open(1);
    final notifier = container.read(readerProvider(args).notifier);
    notifier.toggleMenu();
    expect(container.read(readerProvider(args)).menuVisible, isTrue);
    notifier.setPage(999);
    expect(container.read(readerProvider(args)).page, demo.pageCountOf(1, 1) - 1);
    notifier.setPage(-3);
    expect(container.read(readerProvider(args)).page, 0);
  });

  test('a failing source shows its error and Retry loads again', () async {
    final flaky = FlakySource();
    const chapter = SourceChapter(url: '/c', name: 'Only');
    final args = ReaderArgs(sourceId: flaky.id, manga: const SourceManga(url: '/m', title: 'M'), chapters: [chapter], chapterIndex: 0);
    final container = ProviderContainer(overrides: sourceOverrides([flaky]));
    addTearDown(container.dispose);
    container.listen(readerProvider(args), (_, _) {});
    await pumpEventQueue();
    expect(container.read(readerProvider(args)).error, isNotNull);
    flaky.failing = false;
    await container.read(readerProvider(args).notifier).retry();
    await pumpEventQueue();
    // The source answers now but with no pages: iOS shows "No pages found".
    final state = container.read(readerProvider(args));
    expect(state.items, isEmpty);
    expect(state.error.toString(), contains('No pages found'));
  });

  test('the chapter and page reached survive the source list changing', () async {
    final manga = await demo.details(const SourceManga(url: '/manga/0', title: ''));
    final chapters = await demo.chapters(manga);
    final args = ReaderArgs(sourceId: demo.id, manga: manga, chapters: chapters, chapterIndex: chapters.length - 1);
    final installed = NotifierProvider<_Installed, List<MangaSource>>(() => _Installed([demo]));
    final container = ProviderContainer(overrides: [
      sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => ref.watch(installed))]),
    ]);
    addTearDown(container.dispose);
    container.listen(readerProvider(args), (_, _) {});
    await pumpEventQueue();
    final notifier = container.read(readerProvider(args).notifier);
    notifier.nextChapter();
    await pumpEventQueue();
    notifier.setPage(2);
    // The same source comes back as a new object, as a refreshed extension list hands it out.
    container.read(installed.notifier).set([DemoSource()]);
    await pumpEventQueue();
    final state = container.read(readerProvider(args));
    expect(args.chapters[state.chapterIndex].name, 'Chapter 2');
    expect(state.page, 2);
    expect(state.pages, isNotNull);
  });
}

class _Installed extends Notifier<List<MangaSource>> {
  _Installed(this.initial);
  final List<MangaSource> initial;

  @override
  List<MangaSource> build() => initial;

  void set(List<MangaSource> sources) => state = sources;
}
