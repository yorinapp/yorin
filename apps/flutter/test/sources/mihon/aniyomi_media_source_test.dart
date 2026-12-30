import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/media/media_stream_mapping.dart';
import 'package:yorin/sources/mihon/aniyomi_media_source.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Host implements ExtensionHost {
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add((method, args));
    return {
      'result': switch (method) {
        'anime.popular' || 'anime.latest' || 'anime.search' => {
            'animes': [
              {'url': '/a/1', 'title': 'One', 'thumbnailUrl': 'https://x/c.jpg', 'genre': 'Action, Drama'},
            ],
            'hasNextPage': false,
          },
        'anime.details' => {'url': '/a/1', 'title': 'One', 'author': 'Studio X', 'description': 'About', 'status': 2},
        'anime.episodes' => [
            {'url': '/e/2', 'name': 'Episode 2', 'episodeNumber': 2.0, 'dateUpload': 1700000000000},
            {'url': '/e/1', 'name': 'Episode 1', 'episodeNumber': 0.0},
          ],
        'anime.videos' => [
            {
              'url': 'https://v/a.m3u8',
              'quality': '720p',
              'title': '720p',
              'hoster': 'Alpha',
              'headers': {'Referer': 'https://v/'},
              'subtitles': [
                {'url': 'https://v/en.vtt', 'lang': 'English'},
              ],
              'timestamps': [
                {'type': 'Opening', 'start': 0.0, 'end': 90.0},
                {'type': 'Recap', 'start': 100.0, 'end': 120.0},
              ],
            },
            {'url': 'https://v/a.m3u8', 'title': 'dup'},
            {'url': 'null', 'title': 'broken'},
          ],
        _ => throw ExtensionHostException('unsupported', method),
      },
    };
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

const _info = MihonSourceInfo(
  id: 77,
  name: 'Example Anime',
  lang: 'en',
  supportsLatest: true,
  pkgName: 'eu.kanade.tachiyomi.animeextension.en.example',
  baseUrl: 'https://example.test',
  family: MihonFamily.anime,
);

void main() {
  test('browse rows, search and details map to the media runtime shapes', () async {
    final host = _Host();
    final source = AniyomiMediaBackend(_info, host).mediaHost();

    final home = await source.getHome();
    expect(home.map((r) => r.title), ['Popular', 'Latest']);
    expect(home.first.items.single.title, 'One');
    expect(home.first.items.single.cover, 'https://x/c.jpg');
    expect(home.first.items.single.genres, ['Action', 'Drama']);

    expect((await source.getHomePage('latest', 2)).single.url, '/a/1');
    expect(host.calls.last.$1, 'anime.latest');
    expect(host.calls.last.$2, {'source': '77', 'page': 2});
    expect((await source.search('moon')).single.title, 'One');
    expect(host.calls.last.$2, {'source': '77', 'query': 'moon', 'page': 1});

    final detail = await source.getDetail('/a/1');
    expect(detail.description, 'About');
    expect(detail.status, 'Completed');
    expect(detail.studios, ['Studio X']);
    // Oldest first; a number that is not above 0 is its place in the list (native LocalAnimeBackend.number).
    expect(detail.episodes.map((e) => e.url), ['/e/1', '/e/2']);
    expect(detail.episodes.map((e) => e.number), [1.0, 2.0]);
    expect(detail.episodes.last.airDate, startsWith('2023-11-14'));
  });

  test('videos become streams with headers, subtitles and skips; duplicates and unresolved ones are dropped', () async {
    final source = AniyomiMediaBackend(_info, _Host()).mediaHost();
    final streams = await source.getVideoSources('/e/2');
    expect(streams, hasLength(1));
    final stream = streams.single;
    expect(stream.url, 'https://v/a.m3u8');
    expect(stream.quality, '720p');
    expect(stream.label, 'Alpha 720p');
    expect(stream.headers, {'Referer': 'https://v/'});
    expect(stream.subtitles.single.label, 'English');
    expect(stream.subtitles.single.lang, 'eng');
    expect(stream.skips.single.endMs, 90000);
    expect(MediaStreamMapping.stream(AniyomiMediaMapping.stream({'url': ''})), isNull);
  });

  test('the label does not repeat a hoster the quality starts with; no quality, no label', () {
    expect(AniyomiMediaMapping.label(hoster: 'HD-2', quality: 'hd-2 - Sub - 1080p'), 'hd-2 - Sub - 1080p');
    expect(AniyomiMediaMapping.label(hoster: 'Alpha', quality: '1080p'), 'Alpha 1080p');
    expect(AniyomiMediaMapping.label(hoster: null, quality: '1080p'), '1080p');
    expect(AniyomiMediaMapping.stream({'url': 'https://v/b.mp4', 'hoster': 'Alpha'})!['label'], isNull);
  });

  test('the entry keeps the source id and an anime source is not offered a manga host', () {
    final entry = AniyomiRepoEntry(_info);
    expect(entry.id, 77);
    expect(entry.types, ['anime']);
    expect(entry.isVerified, isTrue);
  });
}
