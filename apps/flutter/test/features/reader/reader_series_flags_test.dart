import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/details_database.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/settings/discord/discord_presence.dart';
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import '../harness.dart';

class _Sink implements DiscordPresenceSink {
  final events = <DiscordPresenceEvent>[];
  var stopped = 0;
  @override
  bool get enabled => true;
  @override
  void update(DiscordPresenceEvent event, {bool debounced = false}) => events.add(event);
  @override
  void stop() => stopped++;
}

void main() {
  final demo = DemoSource();

  Future<(ProviderContainer, ReaderArgs, YorinDatabase)> open({required bool passId, int viewerFlags = 0, _Sink? sink}) async {
    final manga = await demo.details(const SourceManga(url: '/manga/0', title: ''));
    final chapters = await demo.chapters(manga);
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    final stored = MangaRepository(db).networkToLocal(manga, demo.id);
    MangaRepository(db).setViewerFlags(stored.id!, viewerFlags);
    final args = ReaderArgs(
      sourceId: demo.id,
      manga: manga,
      chapters: chapters,
      chapterIndex: chapters.length - 1,
      mangaId: passId ? stored.id : null,
    );
    final container = ProviderContainer(overrides: [
      ...sourceOverrides([demo]),
      appDatabaseProvider.overrideWith((ref) async => db),
      if (sink != null) discordPresenceSinkProvider.overrideWithValue(sink),
    ]);
    addTearDown(container.dispose);
    container.listen(readerProvider(args), (_, _) {});
    await pumpEventQueue();
    return (container, args, db);
  }

  for (final passId in [true, false]) {
    test("the series' own mode applies on opening (manga id ${passId ? 'passed' : 'looked up'})", () async {
      final (container, args, _) = await open(passId: passId, viewerFlags: ReadingMode.webtoon.code);
      final state = container.read(readerProvider(args));
      expect(state.series.readingMode, ReadingMode.webtoon);
      expect(state.mode, ReadingMode.webtoon);
    });
  }

  test('a page list fetched from the source is recorded for Source health', () async {
    final (container, _, _) = await open(passId: true);
    final record = container.read(sourceHealthProvider).records[demo.id];
    expect(record, isNotNull);
    expect(record!.outcomes.any((o) => o.operation == SourceOperation.pages && o.error == null), isTrue);
  });

  test('Discord presence gets the chapter and page, and stops when the reader closes', () async {
    final sink = _Sink();
    final (container, args, _) = await open(passId: true, sink: sink);
    final notifier = container.read(readerProvider(args).notifier);
    notifier.setPage(2);
    await pumpEventQueue();
    expect(sink.events, isNotEmpty);
    final last = sink.events.last;
    expect(last.kind, DiscordPresenceKind.manga);
    expect(last.page, 3);
    expect(last.pageCount, container.read(readerProvider(args)).pageCount);
    expect(last.unitTitle, args.chapters[args.chapterIndex].name);
    container.dispose();
    expect(sink.stopped, 1);
  });

  test('looksAdult matches MangaCore', () {
    expect(DiscordPresenceEvent.looksAdult('Action, Smut'), isTrue);
    expect(DiscordPresenceEvent.looksAdult('Mature (18+)'), isTrue);
    expect(DiscordPresenceEvent.looksAdult('Action, Mature'), isFalse);
    expect(DiscordPresenceEvent.looksAdult(null), isFalse);
  });
}
