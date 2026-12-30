// The source label rules (iOS `WatchSourceInfoTests`, `PlaySourceRowsTests`, `WatchSourceKindTests`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/watch_source.dart';

void main() {
  group('WatchSourceInfo', () {
    test('icon picks the first usable address', () {
      expect(
        WatchSourceInfo.icon([null, '', '  ', 'not a url', 'https://x.test/a.png', 'https://y.test/b.png']),
        'https://x.test/a.png',
      );
      expect(WatchSourceInfo.icon(['ftp://x.test/a.png', 'javascript:alert(1)', 'http://']), isNull);
      expect(WatchSourceInfo.icon([' https://x.test/a.png ']), 'https://x.test/a.png');
      expect(WatchSourceInfo.icon(['file:///tmp/icon.png']), 'file:///tmp/icon.png');
      expect(WatchSourceInfo.icon([]), isNull);
    });

    test('matches a stream label to its source', () {
      const sources = [
        WatchSourceInfo(name: 'AnimeUnity', kind: WatchSourceKind.cloudStream, iconUrl: 'https://x.test/au.png'),
        WatchSourceInfo(name: 'Seeder', kind: WatchSourceKind.stremio),
      ];
      expect(WatchSourceInfo.match(provider: 'animeunity', sources: sources)?.kind, WatchSourceKind.cloudStream);
      expect(WatchSourceInfo.match(provider: 'Seeder · P2P', sources: sources)?.name, 'Seeder');
      expect(WatchSourceInfo.match(provider: null, sources: sources), isNull);
      expect(WatchSourceInfo.match(provider: 'Other', sources: sources), isNull);
    });

    test('playing label and spoken form', () {
      const info = WatchSourceInfo(name: 'AnimeUnity', kind: WatchSourceKind.cloudStream);
      expect(info.playingLabel, 'AnimeUnity · CloudStream');
      expect(info.playingSpoken, 'Playing from AnimeUnity, CloudStream');
      const plain = WatchSourceInfo(name: 'Local copy');
      expect(plain.playingLabel, 'Local copy');
      expect(plain.playingSpoken, 'Playing from Local copy');
    });

    test('an unknown provider still shows its name', () {
      expect(WatchSourceInfo.playing(provider: 'Mystery · P2P', sources: const []), const WatchSourceInfo(name: 'Mystery'));
      expect(WatchSourceInfo.playing(provider: '', sources: const []), isNull);
    });

    test('prefetch keeps usable icons once, in order', () {
      expect(
        WatchSourceInfo.prefetchUrls([
          'https://a.example/1.png', null, '', 'not a url', 'https://b.example/2.png', ' https://a.example/1.png ',
          'ftp://c.example/3.png',
        ]),
        ['https://a.example/1.png', 'https://b.example/2.png'],
      );
    });
  });

  group('WatchSourceKind', () {
    test('kind from its choice key', () {
      expect(WatchSourceKind.forChoiceKey('addons'), WatchSourceKind.stremio);
      expect(WatchSourceKind.forChoiceKey('addon:abc'), WatchSourceKind.cloudStream);
      expect(WatchSourceKind.forChoiceKey('source:7', isLocalSource: true), WatchSourceKind.aniyomi);
      expect(WatchSourceKind.forChoiceKey('source:7'), WatchSourceKind.extensionSource);
      expect(WatchSourceKind.forChoiceKey('other'), isNull);
    });

    test('labels are short and distinct; spoken reads the kind after the name', () {
      expect([for (final k in WatchSourceKind.values) k.label], ['Aniyomi', 'CloudStream', 'Stremio', 'Extension']);
      expect(WatchSourceKind.spoken(name: 'AnimeUnity', kind: WatchSourceKind.cloudStream), 'AnimeUnity, CloudStream');
      expect(WatchSourceKind.spoken(name: 'All sources'), 'All sources');
    });
  });

  group('PlaySourceRows', () {
    const choices = [
      PlaySourceChoice(key: 'addons', name: 'Stremio add-ons', kind: WatchSourceKind.stremio),
      PlaySourceChoice(key: 'addon:a', name: 'Anichi', kind: WatchSourceKind.cloudStream),
      PlaySourceChoice(key: 'addon:b', name: 'AnimeUnity', kind: WatchSourceKind.cloudStream),
      PlaySourceChoice(key: 'source:1', name: 'HiAnime', kind: WatchSourceKind.extensionSource),
      PlaySourceChoice(key: 'source:2', name: 'Gotaku', kind: WatchSourceKind.aniyomi),
      PlaySourceChoice(key: 'source:1', name: 'HiAnime', kind: WatchSourceKind.extensionSource),
    ];

    test('keeps menu order without plain add-ons or repeats', () {
      final rows = PlaySourceRows.rows(choices);
      expect(rows.map((r) => r.id), ['addon:a', 'addon:b', 'source:1', 'source:2']);
      expect(rows.every((r) => !r.isCurrent), isTrue);
    });

    test('current comes first', () {
      final rows = PlaySourceRows.rows(choices, current: 'source:2');
      expect(rows.map((r) => r.id), ['source:2', 'addon:a', 'addon:b', 'source:1']);
      expect(rows[0].isCurrent && rows[0].caption == 'Current source', isTrue);
    });

    test('captions', () {
      final rows = PlaySourceRows.rows(choices);
      expect(rows[0].caption, 'Found by title');
      expect(rows[2].caption, 'Matched through AniList');
      expect(PlaySourceRows.rows(choices, anime: false)[2].caption, 'Searches for this title');
    });

    test('plain add-ons as current promote nothing', () {
      expect(PlaySourceRows.rows(choices, current: 'addons').first.id, 'addon:a');
    });
  });
}
