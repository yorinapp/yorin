import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_providers/core/stremio_streams.dart';
import 'package:yorin/features/media_providers/core/torrent_models.dart';
import 'package:yorin/features/media_providers/torrent/torrent_engine.dart';
import 'package:yorin/features/media_providers/torrent/torrent_probes.dart';
import 'package:yorin/features/media_providers/torrent/torrent_settings.dart';
import 'package:yorin/features/media_providers/torrent/torrent_streaming.dart';

class _NoVpn implements VpnProbe {
  @override
  Future<VpnCheck> check() async => const VpnCheck(active: false);
}

class _Free implements FreeSpaceProbe {
  @override
  Future<int?> freeBytes() async => 100 * 1000 * 1000 * 1000;
}

const _torrent = StremioTorrent(infoHash: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', addonName: 'Torrentio');

TorrentStreaming _streaming(TorrentEngine engine) => TorrentStreaming(
      engine: engine,
      vpnProbe: _NoVpn(),
      freeSpaceProbe: _Free(),
      settings: () => const TorrentSettings(acknowledged: true),
      cacheDirectory: () async => '/tmp/yorin-torrent-offers-test',
    );

void main() {
  test('a build without the engine offers no torrents to the player (native offers only what it can start)', () async {
    final streaming = _streaming(const UnavailableTorrentEngine());
    expect(await streaming.availability(), TorrentAvailability.off);
    // Play best match, the anime add-on fallback and failover would otherwise cycle through offers that all end in
    // TorrentOff ("None of the streams would play").
    expect(await streaming.offers([_torrent]), isEmpty);
    streaming.dispose();
  });

  test('the picker says why torrents are hidden when the build has no engine', () {
    const result = StremioStreamResult(hiddenTorrents: 3, torrents: [_torrent]);
    final missing = TorrentPickerState(result, availability: TorrentAvailability.off, engineAvailable: false);
    expect(missing.torrents, isEmpty);
    expect(missing.hiddenLine, "3 torrent streams hidden: torrent streaming isn't available in this build");
    // Switched off in Settings: the plain count, as before.
    final off = TorrentPickerState(result, availability: TorrentAvailability.off);
    expect(off.hiddenLine, '3 torrent streams hidden');
  });
}
