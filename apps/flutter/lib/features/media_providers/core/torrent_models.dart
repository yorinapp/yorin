/// Torrent streams an add-on or plugin returned, info hashes and magnet links, the device-space gate and the VPN
/// check (port of `MediaCore/Stremio/StremioTorrents.swift` and `TorrentSpace.swift`).
library;

import '../../../domain/media/media.dart';
import '../../../domain/media/media_text.dart';
import 'stremio_streams.dart';
import '../../../l10n/l10n.dart';

/// A torrent stream an add-on returned (`infoHash`, or a `magnet:` url), playable only through torrent streaming when
/// the viewer picks it. Never part of [StremioStreamResult.streams], so autoplay, failover and downloads never use
/// one; the stream picker lists it after every web/debrid stream.
class StremioTorrent {
  const StremioTorrent({
    required this.infoHash,
    this.fileIdx,
    this.sources = const [],
    this.filename,
    this.videoSize,
    this.quality,
    required this.addonName,
    this.detail,
    this.seeders,
    this.bingeGroup,
    this.name,
  });

  /// 40 lower-case hex characters.
  final String infoHash;

  /// The add-on's file index in the torrent (`fileIdx`).
  final int? fileIdx;

  /// Peer sources for the engine: the add-on's `sources`, then a magnet's `tr=` trackers as `tracker:<url>`.
  final List<String> sources;

  /// `behaviorHints.filename`: picks the file in a season pack and the player's container.
  final String? filename;
  final int? videoSize;
  final String? quality;
  final String addonName;

  /// The add-on's own line, whitespace folded.
  final String? detail;

  /// Seeders, when the add-on's text says ("👤 42", "Seeders: 42").
  final int? seeders;
  final String? bingeGroup;

  /// A display name for the magnet (`dn`): the magnet's own, else the add-on's title line.
  final String? name;

  /// One torrent file: the same hash with another file index is another stream.
  String get id => key;

  String get key => '$infoHash:${fileIdx?.toString() ?? '-'}';

  /// MP4 by the file name; everything else plays as MKV (mpv), which is what most torrents carry.
  StreamContainer get container {
    final f = filename;
    if (f == null) return StreamContainer.mkv;
    final sniffed = StremioStreams.container('https://file/', f);
    return sniffed == StreamContainer.unknown ? StreamContainer.mkv : sniffed;
  }

  /// The picker's subtitle: "Release · 1.4 GB · 👤 42 · MKV".
  String get detailLine {
    final parts = <String>[];
    final d = detail;
    if (d != null) parts.add(d);
    final size = videoSize;
    if (size != null && size > 0 && !(d?.contains('GB') ?? false) && !(d?.contains('MB') ?? false)) {
      parts.add(formatByteCount(size));
    }
    final s = seeders;
    if (s != null && !(d?.contains('👤') ?? false) && !(d?.toLowerCase().contains('seed') ?? false)) {
      parts.add('$s seeders');
    }
    parts.add(container.rawValue.toUpperCase());
    return parts.join(' · ');
  }

  @override
  bool operator ==(Object other) =>
      other is StremioTorrent &&
      other.infoHash == infoHash &&
      other.fileIdx == fileIdx &&
      other.filename == filename &&
      other.addonName == addonName &&
      other.quality == quality &&
      other.detail == detail &&
      other.seeders == seeders;

  @override
  int get hashCode => Object.hash(infoHash, fileIdx, filename, addonName, quality, detail, seeders);
}

/// `ByteCountFormatter` in file style: decimal units, one digit above kilobytes ("1.4 GB", "700 MB").
String formatByteCount(int bytes) {
  const units = ['bytes', 'KB', 'MB', 'GB', 'TB'];
  if (bytes < 1000) return '$bytes ${bytes == 1 ? 'byte' : 'bytes'}';
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final digits = value >= 100 || unit == 1 ? 0 : 1;
  var text = value.toStringAsFixed(digits);
  if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
  return '$text ${units[unit]}';
}

/// Info hashes and magnet links (for what the app shows and validates; the engine builds the real magnet).
abstract final class TorrentMagnet {
  static final _hex = RegExp(r'^[0-9a-fA-F]+$');

  /// 40 hex characters (any case, `urn:btih:` allowed) or 32 base32 characters → lower-case hex; else null.
  static String? normalizeInfoHash(String raw) {
    var text = raw.trim();
    if (text.toLowerCase().startsWith('urn:btih:')) text = text.substring('urn:btih:'.length);
    if (text.length == 40 && _hex.hasMatch(text)) return text.toLowerCase();
    if (text.length == 32) {
      final bytes = _base32(text);
      if (bytes != null) return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }
    return null;
  }

  /// The info hash of a `magnet:` URL (`xt=urn:btih:…`).
  static String? infoHashOfMagnet(String url) {
    for (final (key, value) in _pairs(url)) {
      if (key.toLowerCase() == 'xt') {
        final hash = normalizeInfoHash(value);
        if (hash != null) return hash;
        return null;
      }
    }
    return null;
  }

  /// The `tr=` trackers of a `magnet:` URL, decoded.
  static List<String> trackers(String url) => [
    for (final (key, value) in _pairs(url))
      if (key.toLowerCase() == 'tr' && value.isNotEmpty) value,
  ];

  /// The `dn=` display name of a `magnet:` URL.
  static String? displayName(String url) {
    for (final (key, value) in _pairs(url)) {
      if (key.toLowerCase() == 'dn') return value;
    }
    return null;
  }

  static List<(String, String)> _pairs(String url) {
    if (!url.toLowerCase().startsWith('magnet:?')) return const [];
    final out = <(String, String)>[];
    for (final pair in url.substring('magnet:?'.length).split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      if (eq < 0) continue;
      final value = pair.substring(eq + 1).replaceAll('+', ' ');
      String decoded;
      try {
        decoded = Uri.decodeComponent(value);
      } on ArgumentError {
        decoded = value;
      }
      out.add((pair.substring(0, eq), decoded));
    }
    return out;
  }

  static List<int>? _base32(String text) {
    var bits = 0;
    var count = 0;
    final out = <int>[];
    for (final unit in text.toUpperCase().codeUnits) {
      final int value;
      if (unit >= 65 && unit <= 90) {
        value = unit - 65;
      } else if (unit >= 50 && unit <= 55) {
        value = unit - 50 + 26;
      } else {
        return null;
      }
      bits = (bits << 5) | value;
      count += 5;
      if (count >= 8) {
        count -= 8;
        out.add((bits >> count) & 0xFF);
        bits &= (1 << count) - 1;
      }
    }
    return out.length == 20 ? out : null;
  }

  static final _seedPatterns = [RegExp(r'👤\s*(\d+)'), RegExp(r'\bseed(?:er)?s?\s*[:=]?\s*(\d+)', caseSensitive: false)];

  /// Seeders from an add-on's text: Seeder's "👤 42", or "Seeders: 42" / "S: 42".
  static int? seeders(String text) {
    for (final pattern in _seedPatterns) {
      final match = pattern.firstMatch(text);
      if (match != null) return int.tryParse(match.group(1)!);
    }
    return null;
  }
}

/// Whether torrent streams may be offered and started now.
enum TorrentAvailability {
  /// Torrent streaming is off (the default).
  off,

  /// On, but "Only with a VPN" is on and no VPN is connected.
  needsVpn,
  allowed;

  /// The gate, the same as the desktop's `torrent::gate`.
  static TorrentAvailability gate({required bool enabled, required bool requireVpn, required bool vpnActive}) {
    if (!enabled) return off;
    if (requireVpn && !vpnActive) return needsVpn;
    return allowed;
  }
}

/// What the stream picker shows for a result: the torrent rows (only when allowed), or the quiet hidden line.
class TorrentPickerState {
  factory TorrentPickerState(
    StremioStreamResult result, {
    required TorrentAvailability availability,
    Set<String> torBoxCached = const {},
    bool engineAvailable = true,
  }) {
    final torbox = result.torrents.where((t) => torBoxCached.contains(t.infoHash)).toList();
    final rest = result.torrents.where((t) => !torBoxCached.contains(t.infoHash)).toList();
    final hidden = result.hiddenTorrents - torbox.length;
    switch (availability) {
      case TorrentAvailability.allowed:
        // Torrent streams the engine couldn't play (no valid hash) stay counted.
        return TorrentPickerState._(rest, torbox, StremioStreams.hiddenTorrentsText(hidden - rest.length));
      case TorrentAvailability.off:
        final line = StremioStreams.hiddenTorrentsText(hidden);
        // Say why when the build has no engine (native always bundles it; only Settings told this before).
        return TorrentPickerState._(
          const [],
          torbox,
          line == null || engineAvailable ? line : currentL10n().mediaTorrentsUnavailableBuild(line),
        );
      case TorrentAvailability.needsVpn:
        final line = StremioStreams.hiddenTorrentsText(hidden);
        return TorrentPickerState._(
          const [],
          torbox,
          line == null ? null : (rest.isEmpty ? line : currentL10n().mediaTorrentsConnectVpn(line)),
        );
    }
  }

  const TorrentPickerState._(this.torrents, this.torbox, this.hiddenLine);

  final List<StremioTorrent> torrents;

  /// The torrents TorBox has cached: listed as TorBox streams whatever torrent streaming's state, never as P2P.
  final List<StremioTorrent> torbox;
  final String? hiddenLine;
}

/// "Only with a VPN": interface names that look like a tunnel (`utun4`, `ipsec0`, `ppp0`, `tun0`, `tap0`, and on
/// Android/Linux `wg0`). Without one only Wi-Fi and cellular show (`en0`, `pdp_ip0`, `wlan0`, `rmnet0`).
/// Best effort: it can't know whether a split-tunnel VPN routes BitTorrent.
abstract final class VpnDetector {
  static const prefixes = ['utun', 'ipsec', 'ppp', 'tun', 'tap', 'wg'];

  static VpnCheck check(Iterable<String> interfaces) {
    final sorted = interfaces.toList()..sort();
    for (final name in sorted) {
      final lower = name.toLowerCase();
      if (prefixes.any(lower.startsWith)) return VpnCheck(active: true, interface: name);
    }
    return const VpnCheck(active: false);
  }
}

class VpnCheck {
  const VpnCheck({required this.active, this.interface});

  final bool active;

  /// The interface that looked like a VPN ("utun4"), for the settings line.
  final String? interface;
}

/// One row of an add-on's stream list.
sealed class StremioPick {
  const StremioPick();

  String? get quality;
  bool get isTorrent => this is TorrentPick;
}

class WebPick extends StremioPick {
  const WebPick(this.item);
  final StremioPlayable item;

  @override
  String? get quality => item.stream.quality;
}

/// A torrent TorBox has cached: a debrid web stream ("TB ⚡"), resolved when it plays.
class TorBoxPick extends StremioPick {
  const TorBoxPick(this.torrent);
  final StremioTorrent torrent;

  @override
  String? get quality => torrent.quality;
}

class TorrentPick extends StremioPick {
  const TorrentPick(this.torrent);
  final StremioTorrent torrent;

  @override
  String? get quality => torrent.quality;
}

/// The stream picker's add-on groups.
class StremioAddonGroup {
  const StremioAddonGroup({required this.name, required this.picks});

  final String name;
  final List<StremioPick> picks;

  bool get hasWeb => picks.any((p) => !p.isTorrent);
  bool get hasTorrents => picks.any((p) => p.isTorrent);

  /// "1080p · 720p", or "3 streams".
  String get qualities {
    final seen = <String>[];
    for (final quality in picks.map((p) => p.quality).whereType<String>()) {
      if (!seen.contains(quality)) seen.add(quality);
    }
    return seen.isEmpty ? '${picks.length} streams' : seen.join(' · ');
  }
}

abstract final class StremioStreamGroups {
  /// Add-on groups in add-on order, every group with a web/debrid stream before the torrent-only ones. Inside a
  /// group: web streams (best quality first), then TorBox-cached torrents, then torrents (best quality, then most
  /// seeders). Torrents come only from `torrents` (pass none when torrent streaming is off or blocked).
  static List<StremioAddonGroup> groups({
    required List<StremioPlayable> playable,
    required List<StremioTorrent> torrents,
    List<StremioTorrent> torbox = const [],
  }) {
    final names = <String>[];
    final web = <String, List<StremioPlayable>>{};
    final cached = <String, List<StremioTorrent>>{};
    final p2p = <String, List<StremioTorrent>>{};
    void add(String name) {
      if (!web.containsKey(name) && !cached.containsKey(name) && !p2p.containsKey(name)) names.add(name);
    }

    for (final item in playable) {
      final name = item.addonName ?? currentL10n().mediaAddonFallback;
      add(name);
      web.putIfAbsent(name, () => []).add(item);
    }
    for (final torrent in torbox) {
      add(torrent.addonName);
      cached.putIfAbsent(torrent.addonName, () => []).add(torrent);
    }
    for (final torrent in torrents) {
      add(torrent.addonName);
      p2p.putIfAbsent(torrent.addonName, () => []).add(torrent);
    }
    int height(String? quality) => StreamRanker.qualityHeight(quality) ?? 0;
    int byQualityThenSeeders(StremioTorrent a, StremioTorrent b) {
      final (left, right) = (height(a.quality), height(b.quality));
      return left != right ? right.compareTo(left) : (b.seeders ?? -1).compareTo(a.seeders ?? -1);
    }

    final groups = [
      for (final name in names)
        StremioAddonGroup(
          name: name,
          picks: [
            ...stableSorted(web[name] ?? <StremioPlayable>[], (a, b) => height(b.stream.quality).compareTo(height(a.stream.quality)))
                .map(WebPick.new),
            ...stableSorted(cached[name] ?? <StremioTorrent>[], byQualityThenSeeders).map(TorBoxPick.new),
            ...stableSorted(p2p[name] ?? <StremioTorrent>[], byQualityThenSeeders).map(TorrentPick.new),
          ],
        ),
    ];
    return [...groups.where((g) => g.hasWeb), ...groups.where((g) => !g.hasWeb)];
  }
}

/// Whether a torrent's video fits on the device, before anything starts: the engine downloads the whole file while it
/// streams, so it refuses one that doesn't fit with a margin to spare.
abstract final class TorrentSpace {
  /// Room left after the video (`FREE_SPACE_MARGIN`, 1 GiB).
  static const margin = 1024 * 1024 * 1024;

  /// The video's size: the add-on's `videoSize`, else the size in its text ("💾 18.24 GB", Seeder).
  static int? sizeOf(StremioTorrent torrent) {
    final size = torrent.videoSize;
    if (size != null && size > 0) return size;
    final detail = torrent.detail;
    return detail == null ? null : sizeInText(detail);
  }

  static final _sizeText = RegExp(r'💾\s*([\d.,]+\s*[KMGT]i?B)', caseSensitive: false);

  /// "💾 18.24 GB" (Seeder and its forks) → bytes.
  static int? sizeInText(String text) {
    final match = _sizeText.firstMatch(text);
    return match == null ? null : sizeBytes(match.group(1)!);
  }

  /// "1.4 GB", "700MB", "1,2 GiB", or a plain byte count → bytes.
  static int? sizeBytes(String size) {
    final s = size.trim();
    final plain = int.tryParse(s);
    if (plain != null) return plain > 0 ? plain : null;
    final split = s.indexOf(RegExp('[A-Za-z]'));
    if (split <= 0) return null;
    final number = double.tryParse(s.substring(0, split).trim().replaceAll(',', '.'));
    if (number == null) return null;
    final double multiplier;
    switch (s.substring(split).trim().toUpperCase()) {
      case 'TB' || 'TIB':
        multiplier = 1024.0 * 1024 * 1024 * 1024;
      case 'GB' || 'GIB':
        multiplier = 1024.0 * 1024 * 1024;
      case 'MB' || 'MIB':
        multiplier = 1024.0 * 1024;
      case 'KB' || 'KIB':
        multiplier = 1024;
      default:
        return null;
    }
    return (number * multiplier).toInt();
  }

  /// Fits with the margin to spare. An unknown size or free space never blocks (the engine checks again).
  static bool fits(int? size, {required int? free}) {
    if (size == null || size <= 0 || free == null) return true;
    return size + margin <= free;
  }

  /// The picker's line on a row that doesn't fit: "Too big · needs 18.2 GB, 8.1 GB free".
  static String tooBigLine({required int size, required int free}) => currentL10n().mediaTooBig(gb(size), gb(free));

  /// Why it can't play, worded as the engine's own error.
  static String message({required int size, int? free}) {
    return free == null
        ? currentL10n().mediaNotEnoughSpace(gb(size))
        : currentL10n().mediaNotEnoughSpaceFree(gb(size), gb(free));
  }

  /// Decimal gigabytes with one digit, as the engine writes them.
  static String gb(int bytes) => '${(bytes / 1e9).toStringAsFixed(1)} GB';
}
