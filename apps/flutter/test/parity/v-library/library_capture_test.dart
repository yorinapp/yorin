// Parity captures of the Library tab, next to `design-reference/ios/library-*.png` and `mode-switch-*.png`: the
// manga library on the libnav seed, the mode menu, the anime library on the media seed and the empty Movies & TV
// library. Extra shots (no iOS reference; compared with the Swift code): the item context menu, the sort menu,
// selection, the options sheet, scrolled, and the anime selection. Writes to `design-reference/flutter-ios/`.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/library/library_hooks.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/data/db/providers.dart' show libraryProvider;
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart' show LibraryManga;
import 'package:yorin/features/library/library_screen.dart';
import 'package:yorin/features/library/upcoming/upcoming_screen.dart' show upcomingChaptersProvider;
import 'package:yorin/features/media_library/media_library.dart';
import 'package:yorin/features/servers/server_status.dart' show libraryServersProvider;

import '../parity_harness.dart';
import '../v-details/details_fixtures.dart' show precacheParityImages;
import 'library_fixtures.dart';

final _modeBodies = [
  libraryModeSliversProvider.overrideWithValue({
    LibraryMode.anime: mediaLibrarySliversFor(LibraryMode.anime),
    LibraryMode.moviesTV: mediaLibrarySliversFor(LibraryMode.moviesTV),
  }),
  libraryModeActionsProvider.overrideWithValue({
    LibraryMode.anime: mediaLibraryActionsFor(LibraryMode.anime),
    LibraryMode.moviesTV: mediaLibraryActionsFor(LibraryMode.moviesTV),
  }),
  libraryServersProvider.overrideWithValue(const []),
];

/// Chapters for Upcoming: each Reading series out weekly (a different weekday each), the last one a few days ago.
final _upcomingChapters = upcomingChaptersProvider.overrideWithValue((ids) {
  final today = DateTime.now();
  final start = DateTime(today.year, today.month, today.day);
  return {
    for (final id in ids)
      if (id > 10)
        id: [
          for (var week = 1; week <= 6; week++)
            ChapterRecord(
              mangaId: id,
              url: '/$id/$week',
              name: 'Chapter $week',
              chapterNumber: week.toDouble(),
              dateUpload: DateTime(start.year, start.month, start.day - (id % 7) - 1 - 7 * (6 - week)).millisecondsSinceEpoch,
            ),
        ],
  };
});

Future<void> _openMenuOn(WidgetTester tester, Finder target, {bool long = false}) async {
  if (long) {
    await tester.longPress(target);
  } else {
    await tester.tap(target);
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// A Library capture: the covers decoded for real first, then [prepare].
void _capture(String name, List<Override> overrides, {Future<void> Function(WidgetTester tester)? prepare}) => parityCapture(
      name,
      tab: ParityTab.library,
      overrides: overrides,
      (context) => const LibraryScreen(),
      prepare: (tester) async {
        await precacheParityImages(tester);
        await prepare?.call(tester);
        await precacheParityImages(tester);
      },
    );

void main() {
  setUpAll(() async {
    await loadParityFonts();
    await loadLibnavCovers();
  });

  final manga = [...libnavOverrides(), fixedMode(LibraryMode.manga), ..._modeBodies, ...mediaOverrides()];

  _capture('library-manga', manga);

  // The empty library (`design-reference/ios-sim/library-empty-light`): the outlined books, the title in the accent.
  _capture('library-manga-empty', [
    libraryProvider.overrideWith((ref) => Stream.value(const <LibraryManga>[])),
    ...libnavOverrides().skip(1), // the libnav library itself
    fixedMode(LibraryMode.manga),
    ..._modeBodies,
    ...mediaOverrides(),
  ]);

  _capture(
    'mode-switch',
    manga,
    prepare: (tester) => _openMenuOn(tester, find.text('Manga').first),
  );

  _capture(
    'library-manga-scrolled',
    manga,
    prepare: (tester) async {
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  _capture(
    'library-manga-context',
    manga,
    prepare: (tester) => _openMenuOn(tester, find.text('The Potion Contest').last, long: true),
  );

  _capture(
    'library-manga-sort',
    manga,
    prepare: (tester) => _openMenuOn(tester, find.text('Title').first),
  );

  _capture(
    'library-manga-select',
    manga,
    prepare: (tester) async {
      await _openMenuOn(tester, find.text('The Potion Contest').last, long: true);
      await tester.tap(find.text('Select').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    },
  );

  _capture(
    'library-manga-options',
    manga,
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('Filter, sort and display'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  _capture(
    'library-manga-display-sheet',
    manga,
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('Filter, sort and display'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Display').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  _capture(
    'library-manga-upcoming',
    [...manga, _upcomingChapters],
    prepare: (tester) async {
      await _openMenuOn(tester, find.bySemanticsLabel('Library update'));
      await tester.tap(find.text('Upcoming').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  _capture(
    'library-manga-track-library',
    manga,
    prepare: (tester) async {
      await _openMenuOn(tester, find.bySemanticsLabel('Library update'));
      await tester.tap(find.text('Track your library').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  _capture(
    'library-manga-update-menu',
    manga,
    prepare: (tester) => _openMenuOn(tester, find.bySemanticsLabel('Library update')),
  );

  _capture(
    'library-manga-filters',
    manga,
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('Show filters'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  final anime = [
    ...libnavOverrides(),
    fixedMode(LibraryMode.anime),
    ..._modeBodies,
    ...mediaOverrides(library: animeLibrary, history: animeHistory),
  ];

  _capture('library-anime', anime);

  _capture(
    'library-anime-scrolled',
    anime,
    prepare: (tester) async {
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  _capture(
    'library-anime-select',
    anime,
    prepare: (tester) => _openMenuOn(tester, find.text('The Apothecary Diaries').last, long: true),
  );

  _capture(
    'library-anime-continue-menu',
    anime,
    prepare: (tester) => _openMenuOn(tester, find.text('E3 · 9m left').first, long: true),
  );

  _capture('library-moviestv', [...libnavOverrides(), fixedMode(LibraryMode.moviesTV), ..._modeBodies, ...mediaOverrides()]);
}
