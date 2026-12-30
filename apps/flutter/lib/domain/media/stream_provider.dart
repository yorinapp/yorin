/// Which add-on or source a stream label belongs to (port of `StreamProvider` in
/// `MediaCore/Stremio/P2PContinuity.swift`).
library;

import 'media_text.dart';

abstract final class StreamProvider {
  /// The P2P offer label's suffix ("Seeder · P2P").
  static const p2pSuffix = ' · P2P';

  /// The add-on or source a stream label belongs to: "Seeder · P2P" and a started torrent's "Seeder" are both
  /// "Seeder". Null for an empty label.
  static String? name(String? label) {
    if (label == null) return null;
    var trimmed = trimSpaces(label);
    if (trimmed.isEmpty) return null;
    if (trimmed.endsWith(p2pSuffix)) {
      trimmed = trimmed.substring(0, trimmed.length - p2pSuffix.length);
    }
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Whether `label` is one of `provider`'s streams (P2P or not).
  static bool matches(String? label, String? provider) {
    final p = name(provider);
    if (p == null) return false;
    final n = name(label);
    if (n == null) return false;
    // "Name · Server": a source that labels its streams by server is still that source.
    return n == p || n.startsWith('$p · ');
  }

  /// The release group of a release or file name: "Show.S01E02.1080p.WEB-DL.x264-NTb.mkv" → "ntb",
  /// "[SubsPlease] Show - 02 (1080p).mkv" → "subsplease". Lower-cased; null when there is none.
  static String? releaseGroup(String? raw) {
    if (raw == null) return null;
    final name = raw.trim();
    if (name.isEmpty) return null;
    if (name.startsWith('[')) {
      final close = name.indexOf(']');
      if (close >= 0) {
        final group = trimSpaces(name.substring(1, close));
        return group.isEmpty ? null : group.toLowerCase();
      }
    }
    var base = name;
    final dot = base.lastIndexOf('.');
    if (dot >= 0 && base.length - dot <= 5) base = base.substring(0, dot);
    final dash = base.lastIndexOf('-');
    if (dash < 0) return null;
    final group = base.substring(dash + 1);
    final chars = codePoints(group).toList();
    if (chars.length < 2 || chars.length > 20) return null;
    if (!chars.every((c) => isLetterChar(c) || isNumberChar(c))) return null;
    if (chars.every(isNumberChar)) return null;
    return group.toLowerCase();
  }
}
