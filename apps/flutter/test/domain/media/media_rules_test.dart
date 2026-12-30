// Rules without a shared fixture: the stream picker, Sub/Dub choice, Play press, search grouping, title
// similarity, the episode panel and mirror health (from the iOS MediaCoreTests).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';

MediaStream _s(String label, {String? quality, StreamKind kind = StreamKind.unknown, String url = 'https://a/x.m3u8'}) =>
    MediaStream(url: url, label: label, quality: quality, kind: kind);

void main() {
  group('SubDubChoice', () {
    test('reads dub from the label, multi-audio carries both', () {
      expect(SubDubChoice.effectiveKind(_s('HD-1 (Dub)', kind: StreamKind.sub)), StreamKind.dub);
      expect(SubDubChoice.effectiveKind(_s('Subway server')), StreamKind.unknown);
      expect(SubDubChoice.effectiveKind(_s('Server [Sub]')), StreamKind.sub);
      expect(SubDubChoice.isMultiAudio(_s('Dual Audio 1080p')), isTrue);
      expect(SubDubChoice.matchRank(_s('Dual Audio'), StreamKind.dub), 1);
      expect(SubDubChoice.offeredKinds([_s('a', kind: StreamKind.sub), _s('b Dub')]), [StreamKind.sub, StreamKind.dub]);
    });

    test('episode addresses', () {
      expect(SubDubChoice.episodeUrl('example://sub/123/4', StreamKind.dub), 'example://dub/123/4');
      expect(SubDubChoice.episodeUrl('https://sub/123', StreamKind.dub), 'https://sub/123');
      expect(SubDubChoice.episodeUrlKind('example://DUB/1'), StreamKind.dub);
      expect(SubDubChoice.sameEpisode('example://sub/1', 'example://dub/1'), isTrue);
    });

    test('fallback notice and audio tracks', () {
      expect(
        SubDubChoice.fallbackNotice(wanted: StreamKind.dub, playing: _s('x', kind: StreamKind.sub)),
        'Dub not available for this episode, playing Sub',
      );
      const tracks = [
        AudioTrack(id: 1, language: 'jpn', name: 'Japanese'),
        AudioTrack(id: 2, language: 'eng', name: 'English'),
      ];
      expect(SubDubChoice.audioTrack(tracks, kind: StreamKind.dub), 2);
      expect(SubDubChoice.audioTrack(tracks, kind: StreamKind.sub), 1);
      expect(SubDubChoice.tracksOfferBoth(tracks), isTrue);
    });
  });

  group('StreamPicker', () {
    test('facts and facets', () {
      expect(StreamPicker.quality('2160p'), PickerQuality.uhd);
      expect(StreamPicker.quality('UHD'), PickerQuality.uhd);
      expect(StreamPicker.quality('1080p'), PickerQuality.fullHd);
      expect(StreamPicker.quality(null), PickerQuality.other);
      expect(StreamPicker.isDebrid('Torrentio [RD+]'), isTrue);
      expect(StreamPicker.isDebrid('Plain web'), isFalse);
      final a = StreamPicker.facts(
        MediaStream(url: 'u', label: 'A', quality: '1080p', audioLang: 'ja'),
        anime: false,
      );
      final b = StreamPicker.facts(MediaStream(url: 'u', label: 'B [RD+]', quality: '720p', audioLang: 'en'), anime: false);
      final facets = StreamPicker.facets([a, b]);
      expect(facets.qualities, [PickerQuality.fullHd, PickerQuality.hd]);
      expect(facets.kinds, [PickerKind.web, PickerKind.debrid]);
      expect(facets.languages, ['English', 'Japanese']);
      expect(PickerSelection(kinds: {PickerKind.debrid}).allows(b), isTrue);
      expect(PickerSelection(kinds: {PickerKind.debrid}).allows(a), isFalse);
      final torrent = StreamPicker.torrentFacts(kind: PickerKind.p2p, anime: true, name: 'Show Dual Audio 1080p');
      expect(torrent.versions, {PickerVersion.sub, PickerVersion.dub});
    });

    test('groups, best match and visible rows', () {
      expect(StreamPicker.provider('Source · Server'), 'Source');
      expect(StreamPicker.provider('  '), 'Streams');
      final groups = StreamPicker.groups(['a1', 'b1', 'a2'], (s) => s.substring(0, 1));
      expect([for (final g in groups) g.name], ['a', 'b']);
      expect(groups.first.items, ['a1', 'a2']);
      final items = List.generate(40, (i) => 'item $i');
      StreamFacts facts(String s) => StreamFacts(quality: PickerQuality.other, kind: PickerKind.web, text: s);
      final collapsed = StreamPicker.visible(items, facts: facts, selection: PickerSelection(), expanded: false);
      expect(collapsed.rows.length, StreamPicker.previewCount);
      expect(collapsed.searchable, isTrue);
      expect(collapsed.canExpand, isTrue);
      final searched =
          StreamPicker.visible(items, facts: facts, selection: PickerSelection(), expanded: true, query: 'item 3');
      expect(searched.rows.first, 'item 3');
      expect(StreamPicker.bestMatch(items, facts, PickerSelection()), 'item 0');
    });
  });

  group('PlayPress', () {
    test('decides and resolves', () {
      expect(PlayPressBehavior.fromStored(null), PlayPressBehavior.lastSource);
      expect(PlayPressBehavior.fromStored(0), PlayPressBehavior.ask);
      expect(PlayPress.decide(PlayPressBehavior.lastSource, remembered: 'Seeder'), const PlayPressPlayFrom('Seeder'));
      expect(PlayPress.decide(PlayPressBehavior.lastSource), const PlayPressAsk());
      expect(PlayPress.decide(PlayPressBehavior.best, secondary: true), const PlayPressAsk());
      final streams = [_s('Seeder · P2P'), _s('Other')];
      final play = PlayPress.resolve(streams, 'Seeder');
      expect(play, isA<PlayPressResolvedPlay>());
      expect((play as PlayPressResolvedPlay).streams.single.label, 'Seeder · P2P');
      final ask = PlayPress.resolve(streams, 'Missing') as PlayPressResolvedAsk;
      expect(ask.note, "Missing doesn't have this episode");
      expect(PlayPress.rememberedSource(played: '', picked: 'B'), 'B');
    });

    test('plugin streams go last', () {
      final streams = [_s('Nuvio'), _s('Addon')];
      expect(PluginStreamOrder.pluginsLast(streams, {'Nuvio'}).map((s) => s.label), ['Addon', 'Nuvio']);
      expect(
        PluginStreamOrder.waitsForOthers(playable: [_s('Nuvio')], plugins: {'Nuvio'}, othersSearching: true),
        isTrue,
      );
    });

    test('spinner', () {
      expect(
        PlayButtonLogic.showsSpinner(playRequested: false, opening: true, buffering: true, finished: false),
        isFalse,
      );
      expect(
        PlayButtonLogic.showsSpinner(playRequested: true, opening: false, buffering: true, finished: false),
        isTrue,
      );
      expect(
        PlayButtonLogic.mpvBuffering(loaded: true, paused: false, pausedForCache: false, seeking: true, restarted: false),
        isTrue,
      );
    });
  });

  group('StreamProvider', () {
    test('release groups', () {
      expect(StreamProvider.releaseGroup('Show.S01E02.1080p.WEB-DL.x264-NTb.mkv'), 'ntb');
      expect(StreamProvider.releaseGroup('[SubsPlease] Show - 02 (1080p).mkv'), 'subsplease');
      expect(StreamProvider.releaseGroup('Show - 02.mkv'), isNull);
    });
  });

  group('UnifiedSearch', () {
    test('groups, de-duplicates and keeps library first', () {
      final rows = UnifiedSearch.group({
        SearchSection.movies: ['Spirited Away', 'Spirited Away!', 'Akira'],
        SearchSection.library: ['Akira'],
      }, (s) => s);
      expect([for (final r in rows) r.section], [SearchSection.library, SearchSection.movies]);
      expect(rows.last.items, ['Spirited Away']);
      final slots = UnifiedSearch.slots(rows, {SearchSection.anime});
      expect([for (final s in slots) s.id], ['library', 'movies', 'anime']);
      expect(UnifiedSearch.normalizedKey('  Pokémon: Ｔhe Movie! '), 'pokemon the movie');
      expect(UnifiedSearch.libraryMatches(title: 'Spirited Away', query: 'away spir'), isTrue);
      expect(UnifiedSearch.sectionForCatalogType('series'), SearchSection.shows);
    });
  });

  group('TitleSimilarity', () {
    test('scores', () {
      expect(TitleSimilarity.score('The Promised Neverland', 'Promised Neverland'), 100);
      expect(TitleSimilarity.score('Attack on Titan Season 2', 'Attack on Titan Season 3'), lessThanOrEqualTo(60));
      expect(TitleSimilarity.score('Attack on Titan 2nd Season', 'Attack on Titan II'), 100);
      expect(TitleSimilarity.score('Kimetsu no Yaiba', 'Kimetsu no Yaiba'), 100);
      expect(TitleSimilarity.score('Shingeki no Kyojin', 'Shingeki no Kyoujin'), 100);
      expect(TitleSimilarity.ratio('abc', 'abd'), closeTo(66.67, 0.01));
      expect(TitleSimilarity.searchableMainTitle('Frieren: Beyond (2023)'), 'Frieren');
      expect(
        TitleSimilarity.alternativeTitles('Alternative Titles: A; B\nSomething'),
        ['A', 'B'],
      );
      expect(TitleSimilarity.alternativeTitles('Associated Names:\nOne\nTwo\n\nStory'), ['One', 'Two']);
    });
  });

  group('Episode panel', () {
    test('seasons and order', () {
      final seasons = EpisodePanelSeasons.seasons([2, 1, 1, 0, -1]);
      expect([for (final s in seasons) s.label], ['Season 1', 'Season 2', 'Specials', 'Other']);
      expect(seasons.first.count, 2);
      expect(EpisodePanelSeasons.seasons([-1, -1]), isEmpty);
      expect(EpisodePanelSeasons.openingSeason(playing: 2, seasons: seasons), 2);
      expect(EpisodePanelSeasons.shownSeason(picked: 7, playing: null, seasons: seasons), 1);
      final eps = EpisodePanelSeasons.episodes<(int, double)>(
        [(2, 1), (1, 2), (1, 1)],
        season: null,
        seasonOf: (e) => e.$1,
        numberOf: (e) => e.$2,
      );
      expect(eps, [(1, 1.0), (1, 2.0), (2, 1.0)]);
      expect(EpisodePanelSeasons.progress(seen: false, positionMs: 50, durationMs: 100), 0.5);
      expect(ShowSeasons.ordered([0, 2, 1, 1]), [1, 2, 0]);
    });

    test('next and previous with seasons', () {
      const eps = [
        EpisodeCandidate(id: 's1e2', number: 2, season: 1),
        EpisodeCandidate(id: 's2e1', number: 1, season: 2),
        EpisodeCandidate(id: 's1e1', number: 1, season: 1),
        EpisodeCandidate(id: 'sp1', number: 1, season: 0),
      ];
      expect(NextEpisodeRule.next('s1e2', eps, skipFiller: false)?.id, 's2e1');
      expect(NextEpisodeRule.previous('s1e2', eps)?.id, 's1e1');
      expect(NextEpisodeRule.next('sp1', eps, skipFiller: false), isNull);
    });
  });

  group('MirrorHealth', () {
    test('two failures within ten minutes make a dead mirror', () {
      final health = MirrorHealth();
      final t0 = DateTime(2026);
      health.recordFailure('https://cdn.example/a.m3u8', at: t0);
      expect(health.isDead('https://CDN.example/b.m3u8', now: t0), isFalse);
      health.recordFailure('https://cdn.example/c.m3u8', at: t0.add(const Duration(minutes: 1)));
      expect(health.isDead('https://cdn.example/b.m3u8', now: t0.add(const Duration(minutes: 2))), isTrue);
      expect(health.isDead('https://cdn.example/b.m3u8', now: t0.add(const Duration(minutes: 11))), isFalse);
      health.recordSuccess('https://cdn.example/x');
      expect(health.isDead('https://cdn.example/b.m3u8', now: t0.add(const Duration(minutes: 2))), isFalse);
    });

    test('failover and downloads', () {
      const prefs = StreamPreferences(supportsMkv: false);
      final dead = _s('Dead', url: 'https://dead.example/a.m3u8');
      final live = _s('Live', url: 'https://live.example/a.m3u8');
      final mkv = _s('Mkv', url: 'https://live.example/a.mkv');
      final ranked = StreamRanker.rank([dead, mkv, live], prefs);
      final order = FailoverOrder.order(ranked, (s) => s.url.contains('dead'));
      expect(order.map((r) => r.stream.label), ['Live', 'Dead', 'Mkv']);
      expect(
        DownloadStreamChoice.candidates([dead, mkv, live, _s('Magnet', url: 'magnet:?xt=1')], prefs, (_) => false)
            .map((s) => s.label),
        ['Dead', 'Live'],
      );
    });
  });

  group('ContinueWatchingHides', () {
    test('hide until watched again', () {
      final hides = ContinueWatchingHides()..hide(1, 100);
      expect(hides.isHidden(1, lastWatched: 100), isTrue);
      expect(hides.isHidden(1, lastWatched: 101), isFalse);
      hides.prune({1: 200});
      expect(hides.hiddenAt, isEmpty);
      final restored = ContinueWatchingHides.fromJson((ContinueWatchingHides()..hide(5, 9)).toJson());
      expect(restored.hiddenAt, {5: 9});
    });
  });
}
