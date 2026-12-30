import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/tv/tv_section.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/domain/media/player_policies.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/tv/tv_models.dart';
import 'package:yorin/features/tv/tv_rules.dart';

MediaHistoryItem history(int id, {MediaKind kind = MediaKind.anime, int position = 1000, bool seen = false, int lastSeen = 100}) =>
    MediaHistoryItem(
      media: MediaRecord(id: id, kind: kind, sourceId: 1, url: 'u$id', title: 'T$id'),
      episode: MediaEpisodeRecord(id: id * 10, mediaId: id, url: 'e$id', name: 'E', positionMs: position, durationMs: 60000, seen: seen),
      history: MediaHistoryRecord(episodeId: id * 10, lastSeen: lastSeen),
    );

LibraryMedia entry(int id, {MediaKind kind = MediaKind.anime, int lastSeen = 0, int added = 0, List<int> categories = const []}) =>
    LibraryMedia(
      media: MediaRecord(id: id, kind: kind, sourceId: 1, url: 'u$id', title: 'T$id', dateAdded: added),
      unseen: 0,
      seen: 0,
      totalEpisodes: 12,
      lastSeen: lastSeen,
      latestFetch: 0,
      categoryIds: categories,
      newEpisodes: 0,
    );

void main() {
  group('menu sections', () {
    test('a mode that is off leaves the menu, the rest stay in order', () {
      final sections = TvRules.visibleSections((mode) => mode != LibraryMode.anime);
      expect(sections.map((s) => s.name), ['home', 'search', 'library', 'moviesTV', 'manga', 'sources', 'settings']);
    });

    test('all modes on shows every section', () {
      expect(TvRules.visibleSections((_) => true), TvSection.values);
    });

    test('Home and Search are TV pages; Library, Sources and Settings keep their branches', () {
      expect(TvSection.home.isTvPage, isTrue);
      expect(TvSection.search.isTvPage, isTrue);
      expect(TvSection.library.branch, 0);
      // Library is a TV page too (TvLibraryPage) but keeps its branch for deep links.
      expect(TvSection.library.isTvPage, isTrue);
      expect(TvSection.sources.isTvPage, isFalse);
      expect(TvSection.sources.branch, 2);
      expect(TvSection.settings.branch, 4);
    });

    test('a deep link into Recents or the phone Search tab lands on Home or Search', () {
      expect(TvSection.forBranch(1), TvSection.home);
      expect(TvSection.forBranch(3), TvSection.search);
      expect(TvSection.forBranch(4), TvSection.settings);
    });
  });

  group('search scope', () {
    const modes = [SearchScope.manga, SearchScope.anime, SearchScope.moviesTV];

    test('opens on the scope of the section it came from', () {
      expect(TvRules.searchScopeOnEnter(from: TvSection.anime, appMode: LibraryMode.manga, modesOn: modes), SearchScope.anime);
      expect(TvRules.searchScopeOnEnter(from: TvSection.moviesTV, appMode: LibraryMode.manga, modesOn: modes), SearchScope.moviesTV);
      expect(TvRules.searchScopeOnEnter(from: TvSection.manga, appMode: LibraryMode.anime, modesOn: modes), SearchScope.manga);
    });

    test('from Home, Library and Settings it follows the app mode, never All', () {
      for (final from in [TvSection.home, TvSection.library, TvSection.settings, TvSection.sources]) {
        expect(TvRules.searchScopeOnEnter(from: from, appMode: LibraryMode.anime, modesOn: modes), SearchScope.anime);
      }
    });

    test('a scope whose mode is off falls to the first one on', () {
      expect(
        TvRules.searchScopeOnEnter(from: TvSection.anime, appMode: LibraryMode.manga, modesOn: const [SearchScope.moviesTV]),
        SearchScope.moviesTV,
      );
      expect(TvRules.searchScopeOnEnter(from: TvSection.anime, appMode: LibraryMode.manga, modesOn: const []), SearchScope.all);
    });

    test('a chosen scope stays while offered, else the fallback', () {
      expect(TvRules.validScope(SearchScope.anime, modes, SearchScope.manga), SearchScope.anime);
      expect(TvRules.validScope(SearchScope.novels, modes, SearchScope.manga), SearchScope.manga);
    });

    test('the chips show with two or more modes beside Everything', () {
      expect(TvRules.showsScopeChips(const [SearchScope.all, SearchScope.manga]), isFalse);
      expect(TvRules.showsScopeChips(const [SearchScope.all, SearchScope.manga, SearchScope.anime]), isTrue);
    });

    test('pressing the section whose page was entered last is a reselect', () {
      expect(TvRules.reselects(current: TvSection.anime, pressed: TvSection.anime), isTrue);
      expect(TvRules.reselects(current: TvSection.home, pressed: TvSection.anime), isFalse);
    });

    test('every mode maps to a scope', () {
      expect(LibraryMode.values.map(TvRules.scopeOf), [SearchScope.manga, SearchScope.anime, SearchScope.moviesTV, SearchScope.novels]);
    });
  });

  group('continue watching', () {
    test('lists started, unfinished titles, newest first, one per title', () {
      final list = TvRules.continuing([
        history(1, lastSeen: 10),
        history(2, lastSeen: 30),
        history(2, lastSeen: 20),
        history(3, seen: true, lastSeen: 40),
        history(4, position: 0, lastSeen: 50),
      ]);
      expect(list.map((h) => h.media.id), [2, 1]);
    });

    test('filters by kind and excludes the kinds of modes that are off', () {
      final all = [history(1), history(2, kind: MediaKind.movie), history(3, kind: MediaKind.tv)];
      expect(TvRules.continuing(all, kinds: {MediaKind.movie, MediaKind.tv}).map((h) => h.media.id), containsAll([2, 3]));
      expect(TvRules.continuing(all, excluded: {MediaKind.anime}).map((h) => h.media.id), [2, 3]);
    });

    test('a removed title stays out until it is watched again', () {
      final hides = ContinueWatchingHides()..hide(1, 500);
      expect(TvRules.continuing([history(1, lastSeen: 400)], hides: hides), isEmpty);
      expect(TvRules.continuing([history(1, lastSeen: 600)], hides: hides), hasLength(1));
    });
  });

  group('library rows', () {
    test('recent is the last watched or added, newest first, capped', () {
      final list = TvRules.recent([entry(1, added: 5), entry(2, lastSeen: 50), entry(3, added: 20)], limit: 2);
      expect(list.map((e) => e.media.id), [2, 3]);
    });

    test('kinds split the library by mode', () {
      final all = [entry(1), entry(2, kind: MediaKind.movie), entry(3, kind: MediaKind.tv)];
      expect(TvRules.ofKinds(all, {MediaKind.anime}).map((e) => e.media.id), [1]);
      expect(TvRules.ofKinds(all, {MediaKind.movie, MediaKind.tv}).map((e) => e.media.id), [2, 3]);
    });

    test('a row per category in the user order, uncategorised titles first, empty categories left out', () {
      const watching = MediaCategoryRecord(id: 7, name: 'Watching', order: 1, syncUuid: 'a');
      const plan = MediaCategoryRecord(id: 8, name: 'Plan to watch', order: 0, syncUuid: 'b');
      const empty = MediaCategoryRecord(id: 9, name: 'Dropped', order: 2, syncUuid: 'c');
      final rows = TvRules.categoryRows(
        [entry(1, categories: [7], lastSeen: 5), entry(2, categories: [7], lastSeen: 9), entry(3, categories: [8]), entry(4)],
        [watching, plan, empty],
      );
      expect(rows.map((r) => r.name), ['Library', 'Plan to watch', 'Watching']);
      expect(rows.last.entries.map((e) => e.media.id), [2, 1]);
      expect(rows.first.entries.single.media.id, 4);
    });
  });

  group('text', () {
    test('meta joins what is there', () {
      expect(TvRules.meta(['2021', null, '', ' Movie ']), '2021  ·  Movie');
      expect(TvRules.meta([null, '']), isNull);
    });

    test('AniList html becomes plain text', () {
      expect(TvRules.plainText('A <b>bold</b> start<br>Next &amp; more\n\n  end'), 'A bold start Next & more end');
    });

    test('remaining time', () {
      expect(TvRules.remaining(0, 0), '');
      expect(TvRules.remaining(60000, 61000), '1m left');
      expect(TvRules.remaining(0, 90 * 60000), '1h 30m left');
      expect(TvRules.remaining(10 * 60000, 25 * 60000), '15m left');
    });

    test('accents', () {
      expect(TvRules.accentValue(MediaKind.anime), 0xFFFF375F);
      expect(TvRules.accentValue(MediaKind.movie), 0xFFBF5AF2);
      expect(TvRules.accentValue(MediaKind.other), isNull);
    });
  });

  group('rows and hero', () {
    TvRowData row(String key, {int items = 0, bool loading = false}) => TvRowData(
          key: key,
          title: key,
          items: [for (var i = 0; i < items; i++) TvItem(key: '$key$i', title: 't')],
          loading: loading,
        );

    test('rows with cards or loading stay, null and empty ones go', () {
      final rows = TvRules.visibleRows([row('a', items: 2), null, row('b'), row('c', loading: true)]);
      expect(rows.map((r) => r.key), ['a', 'c']);
    });

    test('interleave alternates and keeps the rest', () {
      expect(TvRules.interleave([1, 2, 3], ['a']), [1, 'a', 2, 3]);
      expect(TvRules.interleave(<int>[], [1, 2]), [1, 2]);
    });

    test('the hero wraps forward and stops at the first backward', () {
      expect(TvRules.heroNext(0, 3), 1);
      expect(TvRules.heroNext(2, 3), 0);
      expect(TvRules.heroNext(0, 1), isNull);
      expect(TvRules.heroPrevious(0, 3), isNull);
      expect(TvRules.heroPrevious(2, 3), 1);
    });
  });

  group('player keys', () {
    test('the seek step grows while the key is held', () {
      expect(TvPlayerKeys.stepMs(1), 10000);
      expect(TvPlayerKeys.stepMs(8), 10000);
      expect(TvPlayerKeys.stepMs(9), 30000);
      expect(TvPlayerKeys.stepMs(25), 60000);
    });

    test('a scrub stays inside the video', () {
      expect(TvPlayerKeys.scrubTarget(from: 5000, direction: -1, repeats: 1, durationMs: 100000), 0);
      expect(TvPlayerKeys.scrubTarget(from: 95000, direction: 1, repeats: 1, durationMs: 100000), 100000);
      expect(TvPlayerKeys.scrubTarget(from: 50000, direction: 1, repeats: 10, durationMs: 100000), 80000);
    });

    test('with the controls hidden the arrows seek and show, OK pauses', () {
      TvPlayerCommand of(LogicalKeyboardKey key, bool visible) => TvPlayerKeys.command(key, controlsVisible: visible);
      expect(of(LogicalKeyboardKey.arrowLeft, false), TvPlayerCommand.seekBack);
      expect(of(LogicalKeyboardKey.arrowRight, false), TvPlayerCommand.seekForward);
      expect(of(LogicalKeyboardKey.arrowUp, false), TvPlayerCommand.showControls);
      expect(of(LogicalKeyboardKey.arrowDown, false), TvPlayerCommand.showControls);
      expect(of(LogicalKeyboardKey.select, false), TvPlayerCommand.togglePlay);
    });

    test('with the controls shown only the media keys act here', () {
      for (final key in [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.select]) {
        expect(TvPlayerKeys.command(key, controlsVisible: true), TvPlayerCommand.none);
      }
      expect(TvPlayerKeys.command(LogicalKeyboardKey.mediaPlayPause, controlsVisible: true), TvPlayerCommand.togglePlay);
      expect(TvPlayerKeys.command(LogicalKeyboardKey.mediaFastForward, controlsVisible: true), TvPlayerCommand.seekForward);
      expect(TvPlayerKeys.command(LogicalKeyboardKey.mediaTrackNext, controlsVisible: true), TvPlayerCommand.next);
    });
  });
}
