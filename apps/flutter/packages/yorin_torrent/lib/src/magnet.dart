/// A parsed `magnet:?xt=urn:btih:...` link.
class MagnetLink {
  const MagnetLink({required this.infoHash, this.name, this.trackers = const []});

  /// 40 hex characters, lower case.
  final String infoHash;
  final String? name;
  final List<String> trackers;

  /// Parses a magnet link; null when it has no usable info hash. Accepts 40-character hex and 32-character base32.
  static MagnetLink? tryParse(String raw) {
    final text = raw.trim();
    if (!text.toLowerCase().startsWith('magnet:')) return null;
    final query = text.contains('?') ? text.substring(text.indexOf('?') + 1) : '';
    String? hash;
    String? name;
    final trackers = <String>[];
    for (final pair in query.split('&')) {
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final key = pair.substring(0, eq).toLowerCase();
      final String value;
      try {
        value = Uri.decodeQueryComponent(pair.substring(eq + 1));
      } catch (_) {
        continue;
      }
      if (key == 'xt' || key.startsWith('xt.')) {
        const prefix = 'urn:btih:';
        if (value.toLowerCase().startsWith(prefix)) hash ??= _normalise(value.substring(prefix.length));
      } else if (key == 'dn') {
        name = value;
      } else if (key == 'tr' && value.isNotEmpty) {
        trackers.add(value);
      }
    }
    if (hash == null) return null;
    return MagnetLink(infoHash: hash, name: name, trackers: trackers);
  }

  static String? _normalise(String value) {
    final v = value.trim();
    if (RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(v)) return v.toLowerCase();
    if (RegExp(r'^[A-Za-z2-7]{32}$').hasMatch(v)) return _base32ToHex(v.toUpperCase());
    return null;
  }

  static String _base32ToHex(String input) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    var bits = 0;
    var value = 0;
    final out = StringBuffer();
    for (final unit in input.codeUnits) {
      value = (value << 5) | alphabet.indexOf(String.fromCharCode(unit));
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.write(((value >> bits) & 0xff).toRadixString(16).padLeft(2, '0'));
        value &= (1 << bits) - 1;
      }
    }
    return out.toString();
  }
}
