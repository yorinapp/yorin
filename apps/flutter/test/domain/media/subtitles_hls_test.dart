// `contracts/fixtures/subtitles` and `contracts/fixtures/hls` (iOS `SubtitleFixtureTests.swift`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';

import 'fixtures.dart';

void main() {
  group('subtitles', () {
    final expected = fixtureJson('subtitles/expected.json');
    final files = jObject(expected['files'])!;

    test('there are fixtures', () => expect(files.length, greaterThanOrEqualTo(8)));

    for (final name in files.keys.toList()..sort()) {
      test('parses $name', () {
        final spec = jObject(files[name])!;
        final document = SubtitleParser.parseBytes(fixtureBytes('subtitles/$name'));
        expect(document.format.name, jString(spec['format']));
        final cues = [
          for (final cue in jObjects(spec['cues']))
            SubtitleCue(
              startMs: jInt(cue['startMs']) ?? -1,
              endMs: jInt(cue['endMs']) ?? -1,
              text: jString(cue['text']) ?? '',
              top: jBool(cue['top']),
            ),
        ];
        expect(document.cues, cues);
      });
    }

    test('cue index queries', () {
      final spec = jObject(expected['cueIndex'])!;
      final file = jString(spec['file'])!;
      final index = CueIndex(SubtitleParser.parseBytes(fixtureBytes('subtitles/$file')).cues);
      for (final query in jObjects(spec['queries'])) {
        final texts = index
            .active(jInt(query['atMs']) ?? 0, delayMs: jInt(query['delayMs']) ?? 0, skew: jDouble(query['skew']) ?? 1)
            .map((c) => c.text)
            .toList();
        expect(texts, jArray(query['texts']).whereType<String>().toList(), reason: '$query');
      }
    });

    test('two-tap sync', () {
      final spec = jObject(expected['cueIndex'])!;
      for (final item in jObjects(spec['sync'])) {
        final solved = SubtitleSync.solve(
          cueAMs: jInt(item['cueAMs']) ?? 0,
          tapAMs: jInt(item['tapAMs']) ?? 0,
          cueBMs: jInt(item['cueBMs']) ?? 0,
          tapBMs: jInt(item['tapBMs']) ?? 0,
        );
        expect(solved.delayMs, jInt(item['delayMs']));
        expect((solved.skew - (jDouble(item['skew']) ?? 0)).abs(), lessThan(1e-9));
      }
    });

    test('Windows-1252 fallback only when not UTF-8', () {
      expect(SubtitleEncoding.decode([0x63, 0x61, 0x66, 0xC3, 0xA9]), 'café');
      expect(SubtitleEncoding.decode([0x63, 0x61, 0x66, 0xE9]), 'café');
      expect(SubtitleEncoding.decode([0x80, 0x81]), '€\u0081');
    });

    test('MicroDVD files read as SRT cues', () {
      final document = SubtitleParser.parse('{1}{1}25\n{25}{50}Hello|/World\n{75}{}Later');
      expect(document.format, SubtitleFormat.srt);
      expect(document.cues, const [
        SubtitleCue(startMs: 1000, endMs: 2000, text: 'Hello\nWorld'),
        SubtitleCue(startMs: 3000, endMs: 6000, text: 'Later'),
      ]);
      // Empty pieces between bars are dropped, as Swift's `split(separator:)` does; a lone bar is no cue.
      expect(SubtitleFiles.parseMicroDvd('{25}{50}A||B\n{75}{100}|', fps: 25), const [
        SubtitleCue(startMs: 1000, endMs: 2000, text: 'A\nB'),
      ]);
    });

    test('subtitle files', () {
      expect(SubtitleFiles.isSupported('Movie.en.SRT'), isTrue);
      expect(SubtitleFiles.isSupported('movie.txt'), isFalse);
      expect(SubtitleFiles.format('a.ssa'), 'ass');
      expect(SubtitleFiles.format('a.sub'), 'srt');
      expect(SubtitleFiles.language('Movie.en.srt'), 'en');
      expect(SubtitleFiles.language('Show_S01E02_ger.ass'), 'ger');
      expect(SubtitleFiles.language('Movie.srt'), isNull);
      expect(SubtitleFiles.language('Movie.xyz.srt'), isNull);
      expect(
        SubtitleFiles.entryInZip(['__MACOSX/a.srt', 'subs/', 'b10.ass', 'b2.srt', 'a.vtt']),
        'b2.srt',
      );
      expect(SubtitleFiles.entryInZip(['x.txt']), isNull);
      expect(SubtitleFiles.label('Movie.en.srt'), 'Custom · Movie.en.srt');
      expect(SubtitleFiles.isCustom('Custom · Movie.en.srt'), isTrue);
    });

    test('subtitle languages', () {
      expect(SubtitleLanguages.defaults(['pt_BR', 'de-DE', 'en-US']), ['pt-br', 'de', 'en']);
      expect(SubtitleLanguages.flag('ger'), '🇩🇪');
      expect(SubtitleLanguages.flag('pt-BR'), '🇧🇷');
      expect(SubtitleLanguages.flag('xx'), isNull);
      const en = SubtitleRef(url: 'u1', label: 'English', lang: 'eng');
      const de = SubtitleRef(url: 'u2', label: 'German', lang: 'de');
      const odd = SubtitleRef(url: 'u3', label: 'Track 3');
      final shown = SubtitleLanguages.shown([en, de, odd], languages: ['en'], chosen: true, showAll: false);
      expect(shown.known, [en]);
      expect(shown.other, [odd]);
      expect(shown.hidden, 1);
      expect(SubtitleLanguages.filter([en, de, odd], languages: ['de'], showAll: false), [de, odd]);
    });
  });

  group('hls', () {
    final expected = fixtureJson('hls/expected.json');

    List<HlsRendition> renditions(Object? value) => [
      for (final item in jObjects(value))
        HlsRendition(
          groupId: jString(item['groupId']) ?? '',
          name: jString(item['name']) ?? '',
          language: jString(item['language']),
          url: jString(item['url']),
          isDefault: jBool(item['isDefault']),
          autoselect: jBool(item['autoselect']),
          channels: jInt(item['channels']),
        ),
    ];

    for (final name in ['master.m3u8', 'media.m3u8']) {
      test('parses $name', () {
        final spec = jObject(expected[name])!;
        final playlist = HlsMasterParser.parse(fixtureText('hls/$name'), baseUrl: jString(spec['baseUrl'])!);
        expect(playlist.isMaster, jBool(spec['isMaster']));
        final variants = [
          for (final item in jObjects(spec['variants']))
            HlsVariant(
              url: jString(item['url']) ?? '',
              bandwidth: jInt(item['bandwidth']) ?? 0,
              averageBandwidth: jInt(item['averageBandwidth']),
              width: jInt(item['width']),
              height: jInt(item['height']),
              codecs: jString(item['codecs']),
              frameRate: jDouble(item['frameRate']),
              audioGroup: jString(item['audioGroup']),
              subtitleGroup: jString(item['subtitleGroup']),
            ),
        ];
        expect(playlist.variants, variants);
        expect(
          playlist.variants.map((v) => v.qualityLabel).toList(),
          [for (final v in jObjects(spec['variants'])) jString(v['qualityLabel'])],
        );
        expect(playlist.audio, renditions(spec['audio']));
        expect(playlist.subtitles, renditions(spec['subtitles']));
      });
    }

    test('download plan keeps one variant and its renditions', () {
      const base = 'https://media.example.com/show/ep1/master.m3u8';
      final text = fixtureText('hls/master.m3u8');
      final master = HlsMasterParser.parse(text, baseUrl: base);
      final variant = HlsDownloadPlan.variant(master, quality: 720)!;
      expect(variant.height, 720);
      expect(HlsDownloadPlan.variant(master)!.height, 1080);
      final planned = HlsDownloadPlan.renditions(master, variant);
      expect([for (final p in planned) p.folder], ['a0', 'a1', 's0', 's1']);
      final local = HlsDownloadPlan.localMaster(text, baseUrl: base, variant: variant, renditions: planned);
      expect(local, contains('URI="a0/index.m3u8"'));
      expect(local, contains('#EXT-X-STREAM-INF:BANDWIDTH=2800000'));
      expect(local.trim().split('\n').last, 'v/index.m3u8');
    });

    test('localizes a media playlist', () {
      const base = 'https://media.example.com/show/ep1/1080/index.m3u8';
      final localized = HlsDownloadPlan.localize(fixtureText('hls/media.m3u8'), baseUrl: base, folder: 'v');
      expect(localized.resources, isNotEmpty);
      expect(localized.resources.first.path, startsWith('v/0.'));
      expect(localized.text, contains('#EXT-X-ENDLIST'));
    });

    test('refuses live, empty and protected playlists', () {
      expect(
        () => HlsDownloadPlan.localize('#EXTM3U\n#EXTINF:4,\na.ts\n', baseUrl: 'https://x/a.m3u8', folder: ''),
        throwsA(HlsDownloadError.live),
      );
      expect(
        () => HlsDownloadPlan.localize('#EXTM3U\n#EXT-X-ENDLIST\n', baseUrl: 'https://x/a.m3u8', folder: ''),
        throwsA(HlsDownloadError.empty),
      );
      expect(
        () => HlsDownloadPlan.localize(
          '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://k"\n#EXTINF:4,\na.ts\n#EXT-X-ENDLIST\n',
          baseUrl: 'https://x/a.m3u8',
          folder: '',
        ),
        throwsA(HlsDownloadError.protected),
      );
      final clear = HlsDownloadPlan.localize(
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.key"\n#EXTINF:4,\na.ts\n#EXTINF:4,\na.ts\n#EXT-X-ENDLIST\n',
        baseUrl: 'https://x/p/a.m3u8',
        folder: 'v',
      );
      expect(clear.resources, const [
        DownloadResource(url: 'https://x/p/k.key', path: 'v/0.key'),
        DownloadResource(url: 'https://x/p/a.ts', path: 'v/1.ts'),
      ]);
      expect(clear.text, contains('URI="0.key"'));
    });
  });
}
