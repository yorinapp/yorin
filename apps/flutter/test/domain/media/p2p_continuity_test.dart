import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';

/// Ports of `MangaKitTests/P2PContinuityTests` (the rules the player follows for torrents).
void main() {
  group('P2PStartRule', () {
    test('a torrent gets 100 s whatever started it; a web stream its own deadline', () {
      expect(P2PStartRule.deadline(isP2P: true, webSeconds: 20), 100);
      expect(P2PStartRule.deadline(isP2P: true, webSeconds: 120), 120);
      expect(P2PStartRule.deadline(isP2P: false, webSeconds: 20), 20);
    });
  });

  group('P2PFailure', () {
    test('classifies the engine and player messages', () {
      expect(P2PFailure.classify('No peers found for this torrent'), P2PFailure.noPeers);
      expect(P2PFailure.classify('The stream took too long to start'), P2PFailure.noPeers);
      expect(P2PFailure.classify('Not enough free space for this video'), P2PFailure.noSpace);
      expect(P2PFailure.classify('Needs a VPN: connect your VPN'), P2PFailure.blocked);
      expect(P2PFailure.classify('Torrent streaming needs your OK first.'), P2PFailure.blocked);
      expect(P2PFailure.classify('The stream stalled'), P2PFailure.other);
    });
  });

  group('P2PRetryRule', () {
    const offers = [
      P2PCandidate(key: 'yorin-torrent://a', label: 'Torrentio · P2P'),
      P2PCandidate(key: 'yorin-torrent://b', label: 'Torrentio · P2P'),
      P2PCandidate(key: 'yorin-torrent://c', label: 'Other · P2P'),
      P2PCandidate(key: 'yorin-torrent://d', label: 'Torrentio · P2P'),
    ];

    test('no peers: the same torrent once, then the next of the add-on, then other sources', () {
      final attempts = P2PAttempts()..didStart('yorin-torrent://a', provider: 'Torrentio');
      final first = P2PRetryRule.step(
        failedKey: 'yorin-torrent://a',
        provider: 'Torrentio',
        failure: P2PFailure.noPeers,
        attempts: attempts,
        candidates: offers,
      );
      expect(first, const P2PRetry('yorin-torrent://a'));
      attempts.retried.add('yorin-torrent://a');
      final second = P2PRetryRule.step(
        failedKey: 'yorin-torrent://a',
        provider: 'Torrentio',
        failure: P2PFailure.noPeers,
        attempts: attempts,
        candidates: offers,
      );
      expect(second, const P2PNext('yorin-torrent://b'));
      attempts.didStart('yorin-torrent://b', provider: 'Torrentio');
      final third = P2PRetryRule.step(
        failedKey: 'yorin-torrent://b',
        provider: 'Torrentio',
        failure: P2PFailure.noPeers,
        attempts: attempts,
        candidates: offers,
      );
      expect(third, const P2PNext('yorin-torrent://d'));
      attempts.didStart('yorin-torrent://d', provider: 'Torrentio');
      final fourth = P2PRetryRule.step(
        failedKey: 'yorin-torrent://d',
        provider: 'Torrentio',
        failure: P2PFailure.noPeers,
        attempts: attempts,
        candidates: offers,
      );
      expect(fourth, const P2PFallBack());
    });

    test('blocked falls back at once', () {
      expect(
        P2PRetryRule.step(
          failedKey: 'yorin-torrent://a',
          provider: 'Torrentio',
          failure: P2PFailure.blocked,
          attempts: P2PAttempts(),
          candidates: offers,
        ),
        const P2PFallBack(),
      );
    });

    test('notices', () {
      expect(P2PRetryRule.notice(const P2PRetry('x'), provider: 'Seeder'), 'No peers yet · retrying…');
      expect(P2PRetryRule.notice(const P2PNext('x'), provider: 'Seeder'), 'Trying the next Seeder stream…');
      expect(P2PRetryRule.notice(const P2PFallBack(), provider: 'Seeder'), isNull);
    });
  });

  group('SameSourceRule', () {
    test('the previous provider and kind first, closest resolution first, then its other kind', () {
      final items = [
        const SourceCandidate(label: 'Web', isP2P: false, resolution: 1080),
        const SourceCandidate(label: 'Torrentio · P2P', isP2P: true, resolution: 2160),
        const SourceCandidate(label: 'Torrentio', isP2P: false, resolution: 1080),
        const SourceCandidate(label: 'Torrentio · P2P', isP2P: true, resolution: 1080),
        const SourceCandidate(label: 'Torrentio · P2P', isP2P: true, resolution: 1080, fits: false),
      ];
      final ordered = SameSourceRule.order(
        items,
        previous: const StreamTrait(provider: 'Torrentio', isP2P: true, resolution: 1080),
        describe: (c) => c,
      );
      expect(ordered, [items[3], items[1], items[2], items[0], items[4]]);
    });

    test('traits round-trip through JSON', () {
      const trait = StreamTrait(provider: 'Seeder', isP2P: true, resolution: 1080, sizeBytes: 5, releaseGroup: 'ntb');
      expect(StreamTrait.fromJson(trait.toJson()), trait);
    });
  });
}
