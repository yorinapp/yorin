// `contracts/fixtures/anizip`, `aniskip` and `opensubtitles` (iOS `MappingAndClientTests.swift`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';

import 'fixtures.dart';

void main() {
  group('EpisodeMapper', () {
    final expected = fixtureJson('anizip/expected.json');
    final mapper = EpisodeMapper.fromAniZipJson(fixtureText('anizip/episodes.json'));

    void check(EpisodeMapping? mapping, Object? expect_) {
      final want = jObject(expect_);
      if (want == null) {
        expect(mapping, isNull);
        return;
      }
      expect(mapping, isNotNull);
      expect(mapping!.key, jString(want['key']));
      expect(mapping.entryEpisode, jInt(want['entryEpisode']));
      expect(mapping.absolute, jInt(want['absolute']));
      expect(mapping.tvdbSeason, jInt(want['tvdbSeason']));
      expect(mapping.tvdbEpisode, jInt(want['tvdbEpisode']));
      expect(mapping.isSpecial, jBool(want['isSpecial']));
      expect(mapping.trackerEpisode, jInt(want['trackerEpisode']));
    }

    test('maps ani.zip', () {
      expect(mapper.episodeCount, jInt(expected['episodeCount']));
      for (final item in jObjects(expected['byEntry'])) {
        check(mapper.forEntry(jInt(item['entry']) ?? 0), item['expect']);
      }
      for (final item in jObjects(expected['byAbsolute'])) {
        expect(mapper.forAbsolute(jInt(item['absolute']) ?? 0)?.entryEpisode, jInt(item['entryEpisode']));
      }
      for (final item in jObjects(expected['byTvdb'])) {
        check(mapper.forTvdb(season: jInt(item['season']) ?? 0, episode: jInt(item['episode']) ?? 0), item['expect']);
      }
      expect(mapper.specials.map((m) => m.key).toList(), jArray(expected['specials']).whereType<String>().toList());
      for (final item in jObjects(expected['resolveSourceNumber'])) {
        expect(mapper.resolveSourceNumber(jInt(item['number']) ?? 0), jInt(item['entryEpisode']), reason: '$item');
      }
    });

    test('prequel chain fallback', () {
      for (final item in jObjects(expected['prequelFallback'])) {
        final entry = EpisodeMapper.entryFromAbsolute(
          jInt(item['number']) ?? 0,
          prequelCounts: jArray(item['prequelCounts']).map(jInt).whereType<int>().toList(),
          entryCount: jInt(item['entryCount']),
        );
        expect(entry, jInt(item['entryEpisode']), reason: '$item');
      }
    });

    test('rejects a body that is not an object', () {
      expect(() => EpisodeMapper.fromAniZipJson('[1]'), throwsA(isA<EpisodeMapperException>()));
    });
  });

  group('AniSkipClient', () {
    final expected = fixtureJson('aniskip/expected.json');
    final request = jObject(expected['request'])!;
    final malId = jInt(request['malId'])!;
    final episode = jInt(request['episode'])!;
    final duration = jInt(request['durationMs'])!;
    final url = jString(request['url'])!;

    List<SkipSegment> segments(Object? value) => [
      for (final item in jObjects(value))
        if (SkipType.fromRaw(jString(item['type'])) case final type?)
          SkipSegment(type: type, startMs: jInt(item['startMs']) ?? 0, endMs: jInt(item['endMs']) ?? 0),
    ];

    test('builds the request', () {
      expect(AniSkipClient.url(malId: malId, episode: episode, durationMs: duration), url);
      expect(AniSkipClient.cacheKey(malId: malId, episode: episode), jString(request['cacheKey']));
      expect(AniSkipClient.cacheTtlMs, jInt(request['cacheTtlMs']));
    });

    for (final file in ['found.json', 'not-found.json']) {
      test('fetches and caches $file', () async {
        final spec = jObject(jObject(expected['responses'])![file])!;
        final stub = StubMediaHttp({
          url: MediaHttpResponse(status: jInt(spec['status'])!, body: fixtureBytes('aniskip/$file')),
        });
        var now = 1000000;
        final client = AniSkipClient(http: stub, now: () => now);
        final first = await client.skipTimes(malId: malId, episode: episode, durationMs: duration);
        expect(first, segments(spec['segments']));
        now += AniSkipClient.cacheTtlMs - 1;
        await client.skipTimes(malId: malId, episode: episode, durationMs: duration);
        expect(stub.requests.length, 1);
        now += 1;
        await client.skipTimes(malId: malId, episode: episode, durationMs: duration);
        expect(stub.requests, [url, url]);
      });
    }

    test('a network failure is empty and not cached', () async {
      final stub = StubMediaHttp({});
      final client = AniSkipClient(http: stub, now: () => 0);
      expect(await client.skipTimes(malId: 1, episode: 1, durationMs: 0), isEmpty);
      expect(await client.skipTimes(malId: 1, episode: 1, durationMs: 0), isEmpty);
      expect(stub.requests.length, 2);
    });
  });

  group('OpenSubtitlesAddon', () {
    final expected = fixtureJson('opensubtitles/expected.json');

    test('builds URLs', () {
      for (final item in jObjects(expected['urls'])) {
        final url = OpenSubtitlesAddon.url(
          imdbId: jString(item['imdbId']) ?? '',
          season: jInt(item['season']),
          episode: jInt(item['episode']),
        );
        expect(url, jString(item['url']));
      }
    });

    test('language names', () {
      for (final pair in jArray(expected['languageNames'])) {
        final list = pair as List;
        expect(MediaLanguage.displayName(jString(list[0])), jString(list[1]), reason: '${list[0]}');
      }
    });

    test('fetches subtitles', () async {
      const url = 'https://opensubtitles-v3.strem.io/subtitles/series/tt0944947:1:2.json';
      final stub = StubMediaHttp({
        url: MediaHttpResponse(status: 200, body: fixtureBytes('opensubtitles/response.json')),
      });
      final refs = await OpenSubtitlesAddon(stub).subtitles(imdbId: 'tt0944947', season: 1, episode: 2);
      final want = [
        for (final item in jObjects(expected['subtitles']))
          SubtitleRef(url: jString(item['url']) ?? '', label: jString(item['label']) ?? '', lang: jString(item['lang'])),
      ];
      expect(refs, want);
      expect(await OpenSubtitlesAddon(StubMediaHttp({})).subtitles(imdbId: 'tt1'), isEmpty);
    });
  });
}
