// Details parity, round 2: the AniList-backed title (iOS `AniListTitle`), "Watching from" for AniList titles and the
// add-ons, the header facts, the movie facts list, the season picker, the action bar's label floor, the Edit sheet's
// genres and the pending Where to watch.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart' show MediaKind;
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/details/details_sheets.dart' show addGenres;
import 'package:yorin/features/details/title_action_bar.dart' show MinScaleText;
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/media_show/detail/anilist_info_screen.dart';
import 'package:yorin/features/media_show/detail/anilist_title.dart';
import 'package:yorin/features/media_show/detail/episodes_tab.dart' show SeasonPicker, SeasonPickerStyle;
import 'package:yorin/features/media_show/detail/media_playback.dart' show PendingPlayAsk;
import 'package:yorin/features/media_show/detail/media_source_switcher.dart';
import 'package:yorin/features/media_show/show/episode_extras.dart';
import 'package:yorin/features/media_show/show/show_info.dart';
import 'package:yorin/features/stremio/import/stremio_import_worker.dart';
import 'package:yorin/sources/media/media_models.dart';

MediaEpisode _episode(double number) => MediaEpisode.fromJson({'url': 'e$number', 'number': number});

void main() {
  group('AniListTitle', () {
    test('has the same source id as iOS and the Stremio import', () {
      expect(AniListTitle.sourceId, StremioImportWorker.anilistSourceId);
      expect(AniListTitle.isAniList(AniListTitle.sourceId), isTrue);
    });

    test('urls: anime/<id> and anime/<id>/<number>', () {
      expect(AniListTitle.url(21), 'anime/21');
      expect(AniListTitle.idOf('anime/21'), 21);
      expect(AniListTitle.idOf('manga/21'), isNull);
      expect(AniListTitle.episodeOf('anime/21/3'), (id: 21, number: 3));
      expect(AniListTitle.episodeOf('anime/21'), isNull);
    });

    test('target uses the English title while the switch is on', () {
      const media = CatalogMedia(id: 5, romaji: 'Sousou no Frieren', english: 'Frieren', cover: 'c');
      final english = AniListTitle.target(media, english: true);
      expect(english.title, 'Frieren');
      expect(english.url, 'anime/5');
      expect(english.sourceId, AniListTitle.sourceId);
      expect(AniListTitle.target(media, english: false).title, 'Sousou no Frieren');
    });

    test('counts aired episodes: next airing, AniList, ani.zip, a released movie', () {
      expect(AniListTitle.episodeCount(const CatalogMedia(id: 1, status: 'NOT_YET_RELEASED', episodes: 12)), 0);
      expect(AniListTitle.episodeCount(const CatalogMedia(id: 1, nextEpisode: 6, episodes: 12)), 5);
      expect(AniListTitle.episodeCount(const CatalogMedia(id: 1, episodes: 12)), 12);
      expect(AniListTitle.episodeCount(const CatalogMedia(id: 1), aniZipCount: 7), 7);
      expect(AniListTitle.episodeCount(const CatalogMedia(id: 1, format: 'MOVIE', status: 'FINISHED')), 1);
    });

    test('detail carries the episodes with ani.zip titles and stills', () {
      const media = CatalogMedia(
        id: 9,
        romaji: 'Show',
        episodes: 2,
        format: 'TV',
        seasonYear: 2023,
        idMal: 44,
        genres: ['Action'],
        banner: 'b',
      );
      final detail = AniListTitle.detail(
        media,
        extras: const {1: EpisodeExtra(title: 'Start', image: 'i1')},
        english: false,
      );
      expect(detail.title, 'Show');
      expect(detail.anilistId, 9);
      expect(detail.malId, 44);
      expect(detail.item.year, '2023');
      expect(detail.item.type, 'tv');
      expect(detail.episodes.map((e) => e.url), ['anime/9/1', 'anime/9/2']);
      expect(detail.episodes.first.title, 'Start');
      expect(detail.episodes.first.thumbnail, 'i1');
      expect(detail.episodes.last.title, isNull);
    });

    test("finds the source's episode: same number, else counting from the list's start", () {
      final same = [_episode(1), _episode(2)];
      expect(AniListTitle.sourceEpisode(same, 2)?.number, 2);
      final continued = [_episode(13), _episode(14), _episode(15)];
      expect(AniListTitle.sourceEpisode(continued, 2)?.number, 14);
      expect(AniListTitle.sourceEpisode(continued, 4), isNull);
    });

    test('labels streams with their source', () {
      expect(AniListTitle.streamLabel('TestMedia', 'HD-1'), 'TestMedia · HD-1');
      expect(AniListTitle.streamLabel('TestMedia', null), 'TestMedia');
      expect(AniListTitle.streamLabel('TestMedia', 'testmedia'), 'TestMedia');
    });
  });

  group('Watching from', () {
    test('an AniList title is All sources, or the add-ons once chosen', () {
      expect(MediaSourceSwitcher.current(AniListTitle.sourceId, 'anime/1', addonsOnly: false), isNull);
      expect(MediaSourceSwitcher.current(AniListTitle.sourceId, 'anime/1', addonsOnly: true), WatchChoice.addons);
      expect(MediaSourceSwitcher.current(5, '/x', addonsOnly: true), 'source:5');
      const choices = [WatchChoice(key: WatchChoice.addons, name: 'Stremio add-ons')];
      expect(MediaSourceSwitcher.name(null, choices), 'All sources');
      expect(MediaSourceSwitcher.name(WatchChoice.addons, choices), 'Stremio add-ons');
      expect(MediaSourceSwitcher.supports(sourceId: AniListTitle.sourceId, kind: MediaKind.anime), isTrue);
    });

    test('add-ons only is stored per title url', () {
      expect(AniListTitle.addonsOnlyKey('anime/3').name, 'media.addonsOnly.anime/3');
    });
  });

  group('Header facts', () {
    test('year falls back from AniList to the source, the stored year, TMDB, then Cinemeta', () {
      expect(ShowFacts.year(anilist: 2020, source: '2019'), '2020');
      expect(ShowFacts.year(source: '2019-04-01'), '2019');
      expect(ShowFacts.year(stored: 2018, tmdb: 2017), '2018');
      expect(ShowFacts.year(tmdb: 2017, releaseInfo: '2016–'), '2017');
      expect(ShowFacts.year(releaseInfo: '1994–'), '1994');
      expect(ShowFacts.year(), isNull);
    });

    test('a movie: year and certification, runtime, director (an anime film: its studio)', () {
      final facts = ShowFacts.movieList(year: '1994', certification: 'R', runtimeMinutes: 142, maker: 'Frank Darabont');
      expect([for (final f in facts) f.text], ['1994 · R', '2h 22m', 'Frank Darabont']);
      expect([for (final f in facts) f.icon], [ShowFactIcon.calendar, ShowFactIcon.clock, ShowFactIcon.person]);
      final film = ShowFacts.movieList(year: '2016', maker: 'CoMix Wave', anime: true);
      expect(film.last.icon, ShowFactIcon.paintbrush);
      expect(ShowFacts.movieList(), isEmpty);
    });
  });

  group('AniList info page', () {
    test('tabs: Cast and Relations only when there are some, then Details', () {
      expect(AniListInfoScreen.tabsFor(null), ['Details']);
      expect(AniListInfoScreen.tabsFor(const ShowInfo()), ['Details']);
    });
  });

  test('pending Where to watch is taken once, for its own title', () {
    PendingPlayAsk.request = (sourceId: 4, url: '/a', episodeId: 7, note: 'Gone');
    expect(PendingPlayAsk.take(4, '/b'), isNull);
    expect(PendingPlayAsk.take(4, '/a'), (episodeId: 7, note: 'Gone'));
    expect(PendingPlayAsk.take(4, '/a'), isNull);
  });

  test('Edit: genres are capitalised and not repeated', () {
    expect(addGenres(['Action'], 'romance, action ,  , drama'), ['Action', 'Romance', 'Drama']);
  });

  test('action bar labels shrink at most 20%', () {
    const style = TextStyle(fontSize: 15);
    expect(MinScaleText.scaleFor('Add to library', style, 1000), 1);
    expect(MinScaleText.scaleFor('Add to library', style, 10), 0.8);
  });

  testWidgets('season picker: cards with episode counts, toggled to text tabs and remembered', (tester) async {
    final store = SettingsStore(MemorySettingsBackend());
    double? picked;
    await tester.pumpWidget(ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))],
      child: CupertinoApp(
        home: CupertinoPageScaffold(
          child: SeasonPicker(
            seasons: const [1, 2],
            counts: {1.0: 10, 2.0: 1},
            selected: 1,
            onPick: (s) => picked = s,
            nameOf: (s) => 'Season ${s.toInt()}',
            posterOf: (_) => null,
          ),
        ),
      ),
    ));
    expect(find.text('Seasons'), findsOneWidget);
    expect(find.text('10 episodes'), findsOneWidget);
    expect(find.text('1 episode'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Show seasons as text'));
    await tester.pump();
    expect(store.get(SeasonPickerStyle.key), 'tabs');
    expect(find.text('10 episodes'), findsNothing);
    await tester.tap(find.text('Season 2'));
    expect(picked, 2);
  });
}
