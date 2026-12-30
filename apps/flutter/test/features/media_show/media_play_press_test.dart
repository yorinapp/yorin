import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_show/detail/media_playback.dart';
import 'package:yorin/features/media_sources/stremio_play.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart' show StremioRef;
import 'package:yorin/player/playback_session.dart';

PlaybackSession _session(List<MediaStream> streams, {Future<List<MediaStream>> Function(PlayerEpisode)? fallback}) =>
    PlaybackSession(
      title: 'Show',
      episodes: const [PlayerEpisode(id: 1, number: 1)],
      startEpisodeId: 1,
      resolve: (_) async => streams,
      fallback: fallback,
    );

/// Continue with last source (iOS `LastSourcePlay.lock`) and the Stremio Play helpers.
void main() {
  group('Continue with last source', () {
    test("the remembered source's streams (its P2P torrents too) lock the player to it", () async {
      final session = _session([
        MediaStream(url: 'https://a', label: 'Other'),
        MediaStream(url: 'yorin-torrent://x:0', label: 'Torrentio · P2P'),
      ]);
      expect(await MediaPlayback.lock(session, 'Torrentio'), isNull);
      expect(session.lockedSource, 'Torrentio');
    });

    test('a source without the episode opens Where to watch with the note', () async {
      final session = _session([MediaStream(url: 'https://a', label: 'Other')]);
      expect(await MediaPlayback.lock(session, 'Torrentio'), "Torrentio doesn't have this episode");
      expect(session.lockedSource, isNull);
    });

    test("a live lookup's late answers count", () async {
      final session = _session(
        const [],
        fallback: (_) async => [MediaStream(url: 'https://late', label: 'Torrentio')],
      );
      expect(await MediaPlayback.lock(session, 'Torrentio'), isNull);
    });

    test('the long press always asks; Continue with last source without one asks', () {
      expect(PlayPress.decide(PlayPressBehavior.best, secondary: true), const PlayPressAsk());
      expect(PlayPress.decide(PlayPressBehavior.lastSource), const PlayPressAsk());
      expect(PlayPress.decide(PlayPressBehavior.lastSource, remembered: 'Torrentio'), const PlayPressPlayFrom('Torrentio'));
    });
  });

  group('Watching from', () {
    test('one named source plays at once, whatever the setting says', () {
      for (final b in PlayPressBehavior.values) {
        expect(PlayPress.decide(b, watchingFrom: 'Example'), const PlayPressPlayFrom('Example'));
      }
      expect(
        PlayPress.decide(PlayPressBehavior.lastSource, remembered: 'Other', watchingFrom: 'Example'),
        const PlayPressPlayFrom('Example'),
      );
    });

    test('the long press still asks; no or empty choice changes nothing', () {
      expect(PlayPress.decide(PlayPressBehavior.best, secondary: true, watchingFrom: 'Example'), const PlayPressAsk());
      expect(PlayPress.decide(PlayPressBehavior.lastSource, watchingFrom: null), const PlayPressAsk());
      expect(PlayPress.decide(PlayPressBehavior.best, watchingFrom: ''), const PlayPressPlayBest());
    });

    test('all of the source\'s streams match, "Name · Server" labels included', () async {
      expect(StreamProvider.matches('Example · Server 2', 'Example'), isTrue);
      expect(StreamProvider.matches('Example · Server 2 · P2P', 'Example'), isTrue);
      expect(StreamProvider.matches('Examples', 'Example'), isFalse);
      final session = _session([
        MediaStream(url: 'https://a', label: 'Example · Server 1'),
        MediaStream(url: 'https://b', label: 'Other'),
      ]);
      expect(await MediaPlayback.lock(session, 'Example'), isNull);
      expect(session.lockedSource, 'Example');
    });
  });

  group('Watch dock', () {
    test('the chip names Watching from, else the source used, else Best match (null)', () {
      expect(WatchDock.chipSource(watchingFrom: 'Example', remembered: 'Other · Server 1'), 'Example');
      expect(WatchDock.chipSource(remembered: 'Other · Server 1'), 'Other');
      expect(WatchDock.chipSource(remembered: 'Other · P2P'), 'Other');
      expect(WatchDock.chipSource(watchingFrom: ' ', remembered: ''), isNull);
      expect(WatchDock.chipSource(), isNull);
    });

    test('a source row reads the episode: missing, or the best quality and server count', () {
      final streams = [
        MediaStream(url: 'https://a', label: 'Example · Server 1', quality: '1080p'),
        MediaStream(url: 'https://b', label: 'Example · Server 2'),
        MediaStream(url: 'https://c', label: 'Other'),
      ];
      expect(WatchDock.status(streams, 'Absent'), isA<SourceMissing>());
      final found = WatchDock.status(streams, 'Example') as SourceFound;
      expect(found.servers, 2);
      expect(found.quality, '1080p');
      expect(WatchDock.qualityOf(MediaStream(url: 'https://d', label: 'Example 720p')), '720p');
    });
  });

  group('Failover', () {
    test('moves to the first untried, supported stream of another source', () {
      final a = MediaStream(url: 'https://a', label: 'Example · Server 1');
      final b = MediaStream(url: 'https://b', label: 'Other · Server 1');
      final c = MediaStream(url: 'https://c', label: 'Third');
      bool all(MediaStream _) => true;
      expect(WatchDock.failoverTarget([a, b, c], 'Example', supported: all, tried: {}), b);
      expect(WatchDock.failoverTarget([a, b, c], 'Example', supported: all, tried: {'https://b'}), c);
      expect(WatchDock.failoverTarget([a, b], 'Example', supported: (s) => s != b, tried: {}), isNull);
      expect(WatchDock.failoverTarget([a], 'Example', supported: all, tried: {}), isNull);
    });
  });

  group('Stremio Play', () {
    test('season packs get the season and episode of an IMDb series id', () {
      expect(stremioEpisodeOf(const StremioRef('series', 'tt0944947:1:5')), (season: 1, number: 5));
      expect(stremioEpisodeOf(const StremioRef('movie', 'tt0111161')), isNull);
      expect(stremioEpisodeOf(const StremioRef('series', 'kitsu:1:5')), isNull);
    });

    test('the IMDb id of a Stremio title for OpenSubtitles', () {
      expect(MediaPlayback.imdbFromStremioUrl('stremio://movie/tt0111161'), 'tt0111161');
      expect(MediaPlayback.imdbFromStremioUrl('stremio://series/kitsu:1'), isNull);
    });
  });
}
