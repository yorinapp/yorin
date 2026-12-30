/// Player round 2 parity with the native iPhone app: the anime "Add-ons & plugins" request (in-season numbers), the
/// Aniyomi details mapping, source health for stream lookups and the subtitle timing row.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_show/detail/media_playback.dart' show PlayExtras;
import 'package:yorin/features/media_show/detail/stream_loader.dart';
import 'package:yorin/features/media_sources/play_stream_picker.dart' show animeSeasonEpisode;
import 'package:yorin/features/player/player_track_panels.dart';
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';
import 'package:yorin/sources/media/media_models.dart';
import 'package:yorin/sources/media/media_source_host.dart';
import 'package:yorin/sources/mihon/aniyomi_media_source.dart';

import '../../player/fake_engine.dart';

class _Backend implements MediaNativeBackend {
  _Backend(this.answer);
  final Object? Function() answer;
  final calls = <(String, List<Object?>)>[];

  @override
  Future<Object?> invoke(String method, List<Object?> arguments) async {
    calls.add((method, arguments));
    return answer();
  }
}

MediaSourceHost _host(_Backend backend) => MediaSourceHost.native(
      backend,
      scriptId: 'test',
      description: MediaSourceDescription.fromJson({'format': 'sdk', 'info': {'name': 'Test', 'type': 'anime'}}),
    );

void main() {
  group('anime add-ons are asked by the in-season number (iOS MediaSourcePicker.animeJobs)', () {
    test('no renumbering: no season episode', () {
      expect(animeSeasonEpisode(25, offset: 0), isNull);
    });
    test('a season counting on from the previous one: episode 25 is asked as 1', () {
      expect(animeSeasonEpisode(25, offset: 24), 1);
      expect(animeSeasonEpisode(36.0, offset: 24), 12);
    });
    test('an episode at or below the offset keeps its number, never below 1', () {
      expect(animeSeasonEpisode(3, offset: 24), 3);
      expect(animeSeasonEpisode(0.5, offset: 24), 1);
    });
    test('PlayExtras defaults: not a film, no Sub/Dub, no offset', () {
      const extras = PlayExtras();
      expect(extras.animeFilm, isFalse);
      expect(extras.showsSubDub, isFalse);
      expect(extras.episodeOffset, 0);
      expect(extras.aniListId, isNull);
    });
  });

  group('Aniyomi details (iOS LocalAnimeBackend)', () {
    Map<String, Object?> detail(int status) =>
        AniyomiMediaMapping.detail({'url': '/a', 'title': 'A', 'status': status, 'author': 'Madhouse', 'artist': 'Art'}, const []);
    test('status 2 and 4 are Completed, 3 says nothing, 5 Cancelled, 6 On hiatus', () {
      expect(detail(1)['status'], 'Ongoing');
      expect(detail(2)['status'], 'Completed');
      expect(detail(3)['status'], isNull);
      expect(detail(4)['status'], 'Completed');
      expect(detail(5)['status'], 'Cancelled');
      expect(detail(6)['status'], 'On hiatus');
    });
    test('studios are the author and the artist', () {
      expect(detail(1)['studios'], ['Madhouse', 'Art']);
    });
  });

  group('stream lookups go into source health (iOS MediaPlaybackBuilder.loader)', () {
    test('streams: success, the address unchanged, the category passed', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final backend = _Backend(() => [
            {'url': 'https://cdn.example/a.m3u8', 'quality': '1080p'},
          ]);
      final streams = await loadSourceStreams(container.read, _host(backend),
          episodeUrl: 'testmedia://sub/9/1', category: 'dub', sourceId: 7);
      expect(streams, hasLength(1));
      expect(backend.calls.single.$2.first, 'testmedia://sub/9/1');
      final outcome = container.read(sourceHealthProvider).records[7]!.outcomes.last;
      expect(outcome.operation, SourceOperation.streams);
      expect(outcome.error, isNull);
    });
    test('nothing found is recorded as "No streams"', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await loadSourceStreams(container.read, _host(_Backend(() => const [])), episodeUrl: 'x', sourceId: 8);
      final outcome = container.read(sourceHealthProvider).records[8]!.outcomes.last;
      expect(outcome.message, 'No streams');
    });
    test('the category of a kind', () {
      expect(streamCategory(StreamKind.sub), 'sub');
      expect(streamCategory(StreamKind.dub), 'dub');
      expect(streamCategory(StreamKind.raw), isNull);
      expect(streamCategory(null), isNull);
    });
  });

  testWidgets('subtitle timing: Earlier and Later labels, an ASCII minus (iOS "%+.1f s")', (tester) async {
    final model = PlayerModel(
      session: PlaybackSession(
        title: 'T',
        kind: PlayerMediaKind.anime,
        episodes: const [PlayerEpisode(id: 1, number: 1)],
        startEpisodeId: 1,
        resolve: (_) async => const [],
      ),
      engine: FakeEngine(startsOnOpen: false),
      settings: PlayerSettings(),
      platform: PlayerPlatform.basic(),
      autoTimers: false,
    );
    model.setSubtitleDelay(-500);
    await tester.pumpWidget(CupertinoApp(home: CupertinoPageScaffold(child: PlayerSubtitleTiming(model: model))));
    expect(find.text('-0.5 s'), findsOneWidget);
    expect(find.bySemanticsLabel('Earlier'), findsOneWidget);
    expect(find.bySemanticsLabel('Later'), findsOneWidget);
    model.close();
  });
}
