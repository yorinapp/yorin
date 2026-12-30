import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_sources/stream_jobs.dart';
import 'package:yorin/sources/media/hayase_offers.dart';

void main() {
  test('Hayase offers become torrents for the torrent engine, best seeded first; a web seed alone plays over HTTP', () {
    final result = StreamJobs.hayaseResult(
      const HayaseAnswer(offers: [
        HayaseOffer(
          title: 'Example Show - 03 [1080p]',
          url: 'magnet:?xt=urn:btih:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          infoHash: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          sources: ['tracker:udp://tracker.example.test:80'],
          seeders: 4,
          size: 1400000000,
        ),
        HayaseOffer(
          title: 'Example Show - 03 [720p]',
          url: 'magnet:?xt=urn:btih:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          infoHash: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          seeders: 40,
        ),
        HayaseOffer(title: 'Example Show - 03 (file)', url: 'https://files.example.test/03.mkv', direct: true),
      ]),
      name: 'Example Torrents',
    );
    expect(result.torrents.map((t) => t.infoHash.substring(0, 2)), ['bb', 'aa']);
    expect(result.torrents.first.addonName, 'Example Torrents');
    expect(result.torrents.last.quality, '1080p');
    expect(result.torrents.last.sources, ['tracker:udp://tracker.example.test:80']);
    expect(result.hiddenTorrents, 2);
    expect(result.streams.single.url, 'https://files.example.test/03.mkv');
  });
}
