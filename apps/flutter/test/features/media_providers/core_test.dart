import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_providers/core/torbox.dart';
import 'package:yorin/features/media_providers/core/torrent_models.dart';

void main() {
  group('TorrentMagnet', () {
    test('normalises hex and base32 info hashes', () {
      const hex = '0123456789abcdef0123456789abcdef01234567';
      expect(TorrentMagnet.normalizeInfoHash(hex.toUpperCase()), hex);
      expect(TorrentMagnet.normalizeInfoHash('nope'), isNull);
    });

    test('reads the hash, name and trackers of a magnet', () {
      const hash = '0123456789abcdef0123456789abcdef01234567';
      const magnet = 'magnet:?xt=urn:btih:$hash&dn=Show+S01E02&tr=udp%3A%2F%2Ftracker.example%3A80';
      expect(TorrentMagnet.infoHashOfMagnet(magnet), hash);
      expect(TorrentMagnet.displayName(magnet), 'Show S01E02');
      expect(TorrentMagnet.trackers(magnet), isNotEmpty);
    });

    test('seeders are read from the add-on text', () {
      expect(TorrentMagnet.seeders('👤 42'), 42);
      expect(TorrentMagnet.seeders('Seeders: 7'), 7);
      expect(TorrentMagnet.seeders('nothing'), isNull);
    });
  });

  group('TorrentAvailability.gate', () {
    test('off, needs a VPN, allowed', () {
      expect(TorrentAvailability.gate(enabled: false, requireVpn: false, vpnActive: false), TorrentAvailability.off);
      expect(TorrentAvailability.gate(enabled: true, requireVpn: true, vpnActive: false), TorrentAvailability.needsVpn);
      expect(TorrentAvailability.gate(enabled: true, requireVpn: true, vpnActive: true), TorrentAvailability.allowed);
      expect(TorrentAvailability.gate(enabled: true, requireVpn: false, vpnActive: false), TorrentAvailability.allowed);
    });
  });

  group('TorrentSpace', () {
    test('a video fits with a gigabyte of margin', () {
      expect(TorrentSpace.fits(1000, free: 1000 + TorrentSpace.margin), isTrue);
      expect(TorrentSpace.fits(1000, free: 1000), isFalse);
      expect(TorrentSpace.fits(null, free: 5), isTrue);
    });

    test('sizes are read from text', () {
      expect(TorrentSpace.sizeInText('💾 1.5 GB'), (1.5 * 1024 * 1024 * 1024).toInt());
    });
  });

  group('TorBox', () {
    test('placeholder scheme', () {
      expect(TorBoxStreams.isPlaceholder('yorin-torbox://abc:1'), isTrue);
      expect(TorBoxStreams.isPlaceholder('https://x'), isFalse);
      expect(TorBoxStreams.label('Add-on'), 'TorBox · Add-on');
    });

    test('video files and episodes', () {
      expect(TorBoxFilePicker.isVideo('a/b.mkv'), isTrue);
      expect(TorBoxFilePicker.isVideo('a/b.nfo'), isFalse);
      expect(TorBoxFilePicker.episodeOf('Show.S02E05.1080p.mkv'), (2, 5));
    });
  });
}
