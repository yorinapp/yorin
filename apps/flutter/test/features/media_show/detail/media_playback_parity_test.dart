import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/repositories/media_repository.dart' show MediaProgress;
import 'package:yorin/features/media_show/detail/media_now_playing.dart';
import 'package:yorin/features/media_show/detail/media_playback.dart';
import 'package:yorin/features/settings/discord/discord_presence.dart';
import 'package:yorin/player/playback_session.dart';

class _Sink implements DiscordPresenceSink {
  final events = <DiscordPresenceEvent>[];
  var stopped = 0;
  @override
  bool get enabled => true;
  @override
  void update(DiscordPresenceEvent event, {bool debounced = false}) => events.add(event);
  @override
  void stop() => stopped += 1;
}

const _anime = MediaRecord(
  id: 7,
  kind: MediaKind.anime,
  sourceId: 42,
  url: '/frieren',
  title: 'Frieren',
  thumbnailUrl: 'https://img/cover.jpg',
  year: 2023,
  genre: 'Adventure, Fantasy',
);

void main() {
  group('Stremio anime falls back to the AniList-matched sources (iOS withAnimeSources)', () {
    test('a series episode gives its season and number', () {
      expect(MediaPlayback.stremioAnimeEpisode('series/tt22248376:1:5'), (season: 1, number: 5));
      expect(MediaPlayback.stremioAnimeEpisode('series/tt22248376:2:3'), (season: 2, number: 3));
    });

    test('a movie is season 1 episode 1; anything else is not asked', () {
      expect(MediaPlayback.stremioAnimeEpisode('movie/tt0245429'), (season: 1, number: 1));
      expect(MediaPlayback.stremioAnimeEpisode('series/kitsu:1:1'), isNull);
      expect(MediaPlayback.stremioAnimeEpisode('nope'), isNull);
    });
  });

  test('PlayExtras defaults: not an anime film (the episode count no longer decides it)', () {
    expect(const PlayExtras().animeFilm, isFalse);
    expect(const PlayExtras(animeFilm: true).animeFilm, isTrue);
  });

  group('Continue on and Discord presence for the player (iOS NowPlayingVideoHooks)', () {
    const e1 = PlayerEpisode(id: 1, number: 1, title: 'The Journey’s End', season: 1);
    const e2 = PlayerEpisode(id: 2, number: 2, title: '', season: 1, positionMs: 1000, durationMs: 1440000);

    MediaNowPlayingHooks hooks(_Sink sink, {bool showsEpisodes = true, MediaRecord media = _anime}) =>
        MediaNowPlayingHooks(
          media: media,
          start: e1,
          lastEpisodeId: 2,
          showsEpisodes: showsEpisodes,
          sourceName: 'Source',
          publisher: null,
          discord: sink,
          aniListId: () => 154587,
        );

    test('the sync unit of an episode and a movie', () {
      expect(MediaNowPlayingHooks.nowPlayingEpisode(e1, media: _anime, showsEpisodes: true).unitKey, 'ep:1:1');
      expect(MediaNowPlayingHooks.nowPlayingEpisode(e1, media: _anime, showsEpisodes: true).label, 'S1·E1');
      const movie = MediaRecord(id: 8, kind: MediaKind.movie, sourceId: 1, url: 'movie/tt1', title: 'M');
      final m = MediaNowPlayingHooks.nowPlayingEpisode(e1, media: movie, showsEpisodes: false);
      expect(m.unitKey, 'ep:0:1');
      expect(m.label, '');
    });

    test('play shares the episode; close stops the activity', () {
      final sink = _Sink();
      final h = hooks(sink);
      h.playback(PlaybackEvent.play, e1, positionMs: 5000, durationMs: 1440000);
      final event = sink.events.single;
      expect(event.kind, DiscordPresenceKind.episode);
      expect(event.title, 'Frieren');
      expect(event.season, 1);
      expect(event.episode, 1);
      expect(event.unitTitle, 'The Journey’s End');
      expect(event.playback, DiscordPlayback.playing);
      expect(event.year, 2023);
      expect(event.durationMs, 1440000);
      expect(event.anilistId, 154587);
      expect(event.cover, 'https://img/cover.jpg');
      h.playback(PlaybackEvent.pause, e1, positionMs: 6000, durationMs: 1440000);
      expect(sink.events.last.playback, DiscordPlayback.paused);
      h.playback(PlaybackEvent.close, e1, positionMs: 6000, durationMs: 1440000);
      expect(sink.stopped, 1);
      expect(sink.events, hasLength(2));
    });

    test('an episode change while playing and a seek share again; a film is a movie', () {
      final sink = _Sink();
      final h = hooks(sink);
      h.playback(PlaybackEvent.play, e1, positionMs: 0, durationMs: 1440000);
      h.episodeChanged(e2);
      expect(sink.events.last.episode, 2);
      expect(sink.events.last.unitTitle, isNull);
      h.progress(e2, const MediaProgress(positionMs: 600000, durationMs: 1440000));
      expect(sink.events, hasLength(3), reason: 'a jump of minutes is a seek');

      final film = _Sink();
      hooks(film, showsEpisodes: false).playback(PlaybackEvent.play, e1, positionMs: 0, durationMs: 1);
      expect(film.events.single.kind, DiscordPresenceKind.movie);
      expect(film.events.single.episode, isNull);
    });
  });
}
