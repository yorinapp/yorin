/// Torrent streams an add-on returned (`infoHash`, or a `magnet:` url) and the helpers for info hashes and magnet
/// links (port of `MediaCore/Stremio/StremioTorrents.swift`, the parts the add-on side needs). They are playable only
/// through torrent streaming when the viewer picks one; never part of the web stream list.
library;

import '../../../domain/media/media_models.dart';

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
  final String? filename;
  final int? videoSize;
  final String? quality;
  final String addonName;
  final String? detail;
  final int? seeders;
  final String? bingeGroup;
  final String? name;

  /// One torrent file: the same hash with another file index is another stream.
  String get key => '$infoHash:${fileIdx ?? '-'}';

  /// MP4 by the file name; everything else plays as MKV (mpv).
  StreamContainer get container {
    final file = filename;
    if (file == null) return StreamContainer.mkv;
    final sniffed = StreamContainer.sniff('https://file/$file');
    return sniffed == StreamContainer.unknown ? StreamContainer.mkv : sniffed;
  }
}

abstract final class TorrentMagnet {
  static final _hex40 = RegExp(r'^[0-9a-fA-F]{40}$');

  /// 40 hex characters (any case, `urn:btih:` allowed) or 32 base32 characters to lower-case hex; else null.
  static String? normalizeInfoHash(String raw) {
    var text = raw.trim();
    if (text.toLowerCase().startsWith('urn:btih:')) text = text.substring('urn:btih:'.length);
    if (_hex40.hasMatch(text)) return text.toLowerCase();
    if (text.length == 32) {
      final bytes = _base32(text);
      if (bytes != null) return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }
    return null;
  }

  /// The info hash of a `magnet:` URL (`xt=urn:btih:...`).
  static String? infoHashOfMagnet(String url) {
    for (final (key, value) in _pairs(url)) {
      if (key.toLowerCase() == 'xt') return normalizeInfoHash(value);
    }
    return null;
  }

  /// The `tr=` trackers of a `magnet:` URL, decoded.
  static List<String> trackersOfMagnet(String url) => [
    for (final (key, value) in _pairs(url))
      if (key.toLowerCase() == 'tr' && value.isNotEmpty) value,
  ];

  /// The `dn=` display name of a `magnet:` URL.
  static String? displayNameOfMagnet(String url) {
    for (final (key, value) in _pairs(url)) {
      if (key.toLowerCase() == 'dn') return value;
    }
    return null;
  }

  static List<(String, String)> _pairs(String url) {
    if (!url.toLowerCase().startsWith('magnet:?')) return const [];
    final result = <(String, String)>[];
    for (final pair in url.substring('magnet:?'.length).split('&')) {
      final eq = pair.indexOf('=');
      if (eq < 0) continue;
      final value = pair.substring(eq + 1).replaceAll('+', ' ');
      String decoded;
      try {
        decoded = Uri.decodeComponent(value);
      } catch (_) {
        decoded = value;
      }
      result.add((pair.substring(0, eq), decoded));
    }
    return result;
  }

  static List<int>? _base32(String text) {
    var bits = 0;
    var count = 0;
    final out = <int>[];
    for (final unit in text.toUpperCase().codeUnits) {
      int value;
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

  /// Seeders from an add-on's text: "(people) 42", or "Seeders: 42" / "S: 42".
  static int? seeders(String text) {
    for (final pattern in [RegExp(r'👤\s*(\d+)'), RegExp(r'\bseed(?:er)?s?\s*[:=]?\s*(\d+)', caseSensitive: false)]) {
      final match = pattern.firstMatch(text);
      if (match != null) return int.tryParse(match.group(1)!);
    }
    return null;
  }
}
