/// A setup row's key (`contracts/fixtures/sync/README.md`, "Setup › Keys"): what the item is and where it came from
/// (iOS `YorinAccount/Setup/SetupKey.swift`). No Flutter imports.
library;

sealed class SetupKey {
  const SetupKey();

  /// The key's first segment.
  String get kind;

  static const knownKinds = {'repo', 'ext', 'media', 'plugin', 'nuvio', 'addon', 'server', 'source', 'langs'};
  static const maxLength = 1024;

  /// `setupKey(item)`: URLs are normalised, escapes applied. Null when a URL isn't one or a part is empty.
  String? get string => switch (this) {
    SetupRepo(:final format, :final url) => _withUrl(url, isToken(format), (u) => 'repo:$format:$u'),
    SetupExt(:final format, :final pkg) => isToken(format) && pkg.isNotEmpty ? 'ext:$format:$pkg' : null,
    SetupMedia(:final repoUrl, :final id) => id.isEmpty ? null : _withUrl(repoUrl, true, (u) => 'media:$u:${escape(id)}'),
    SetupPluginKey(:final format, :final id) => isToken(format) && id.isNotEmpty ? 'plugin:$format:$id' : null,
    SetupNuvio(:final repoUrl, :final id) => id.isEmpty ? null : _withUrl(repoUrl, true, (u) => 'nuvio:$u:${escape(id)}'),
    SetupAddon(:final format, :final url) => _withUrl(url, isToken(format), (u) => 'addon:$format:$u'),
    SetupServer(:final server, :final url, :final user) =>
      _withUrl(url, isToken(server), (u) => 'server:$server:$u|${escape(user)}'),
    SetupSource(:final id) => isDecimal(id) ? 'source:$id' : null,
    SetupLangs() => 'langs',
  };

  static String? _withUrl(String url, bool ok, String Function(String) build) {
    if (!ok) return null;
    final normalized = SetupUrl.normalize(url);
    return normalized == null ? null : build(normalized);
  }

  /// Parses a key: a [SetupKeyParsed] with the key, an unknown kind (kept, never applied), or invalid.
  static SetupKeyParse parse(String key) {
    if (key.isEmpty || _utf8Length(key) > maxLength) return const SetupKeyInvalid();
    final colon = key.indexOf(':');
    final kind = colon < 0 ? key : key.substring(0, colon);
    final rest = colon < 0 ? null : key.substring(colon + 1);
    if (kind.isEmpty) return const SetupKeyInvalid();
    if (!knownKinds.contains(kind)) return SetupKeyUnknown(kind);
    final parsed = _parseKnown(kind, rest);
    return parsed == null ? const SetupKeyInvalid() : SetupKeyParsed(parsed);
  }

  static int _utf8Length(String s) {
    var n = 0;
    for (final rune in s.runes) {
      n += rune < 0x80 ? 1 : rune < 0x800 ? 2 : rune < 0x10000 ? 3 : 4;
    }
    return n;
  }

  static SetupKey? _parseKnown(String kind, String? rest) {
    if (kind == 'langs') return rest == null ? const SetupLangs() : null;
    if (rest == null || rest.isEmpty) return null;
    switch (kind) {
      case 'repo':
      case 'addon':
        final split = _splitFirst(rest);
        if (split == null) return null;
        final url = SetupUrl.normalize(split.$2);
        if (url == null) return null;
        return kind == 'repo' ? SetupRepo(split.$1, url) : SetupAddon(split.$1, url);
      case 'ext':
      case 'plugin':
        final split = _splitFirst(rest);
        if (split == null || split.$2.isEmpty) return null;
        return kind == 'ext' ? SetupExt(split.$1, split.$2) : SetupPluginKey(split.$1, split.$2);
      case 'media':
      case 'nuvio':
        final colon = rest.lastIndexOf(':');
        if (colon < 0) return null;
        final id = rest.substring(colon + 1);
        if (id.isEmpty) return null;
        final url = SetupUrl.normalize(rest.substring(0, colon));
        if (url == null) return null;
        return kind == 'media' ? SetupMedia(url, unescape(id)) : SetupNuvio(url, unescape(id));
      case 'server':
        final split = _splitFirst(rest);
        if (split == null) return null;
        final value = split.$2;
        final bar = value.lastIndexOf('|');
        if (bar < 0) return null;
        final url = SetupUrl.normalize(value.substring(0, bar));
        if (url == null) return null;
        return SetupServer(split.$1, url, unescape(value.substring(bar + 1)));
      case 'source':
        return isDecimal(rest) ? SetupSource(rest) : null;
    }
    return null;
  }

  /// `<format>:<value>` split at the first colon; the format must be `[a-z0-9-]+`, the value non-empty.
  static (String, String)? _splitFirst(String rest) {
    final colon = rest.indexOf(':');
    if (colon < 0) return null;
    final format = rest.substring(0, colon);
    final value = rest.substring(colon + 1);
    if (!isToken(format) || value.isEmpty) return null;
    return (format, value);
  }

  static bool isToken(String text) =>
      text.isNotEmpty &&
      text.codeUnits.every((c) => (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 45);

  static bool isDecimal(String text) {
    final digits = text.startsWith('-') ? text.substring(1) : text;
    return digits.isNotEmpty && digits.codeUnits.every((c) => c >= 48 && c <= 57);
  }

  /// `%` as `%25`, `:` as `%3A`, `|` as `%7C`, nothing else.
  static String escape(String text) => text.replaceAll('%', '%25').replaceAll(':', '%3A').replaceAll('|', '%7C');

  static String unescape(String text) {
    if (!text.contains('%')) return text;
    final out = StringBuffer();
    var i = 0;
    while (i < text.length) {
      if (text[i] == '%' && i + 3 <= text.length) {
        switch (text.substring(i, i + 3).toUpperCase()) {
          case '%25':
            out.write('%');
            i += 3;
            continue;
          case '%3A':
            out.write(':');
            i += 3;
            continue;
          case '%7C':
            out.write('|');
            i += 3;
            continue;
        }
      }
      out.write(text[i]);
      i++;
    }
    return out.toString();
  }
}

class SetupRepo extends SetupKey {
  const SetupRepo(this.format, this.url);
  final String format;
  final String url;
  @override
  String get kind => 'repo';
  @override
  bool operator ==(Object other) => other is SetupRepo && other.format == format && other.url == url;
  @override
  int get hashCode => Object.hash(kind, format, url);
}

class SetupExt extends SetupKey {
  const SetupExt(this.format, this.pkg);
  final String format;
  final String pkg;
  @override
  String get kind => 'ext';
  @override
  bool operator ==(Object other) => other is SetupExt && other.format == format && other.pkg == pkg;
  @override
  int get hashCode => Object.hash(kind, format, pkg);
}

class SetupMedia extends SetupKey {
  const SetupMedia(this.repoUrl, this.id);
  final String repoUrl;
  final String id;
  @override
  String get kind => 'media';
  @override
  bool operator ==(Object other) => other is SetupMedia && other.repoUrl == repoUrl && other.id == id;
  @override
  int get hashCode => Object.hash(kind, repoUrl, id);
}

class SetupPluginKey extends SetupKey {
  const SetupPluginKey(this.format, this.id);
  final String format;
  final String id;
  @override
  String get kind => 'plugin';
  @override
  bool operator ==(Object other) => other is SetupPluginKey && other.format == format && other.id == id;
  @override
  int get hashCode => Object.hash(kind, format, id);
}

class SetupNuvio extends SetupKey {
  const SetupNuvio(this.repoUrl, this.id);
  final String repoUrl;
  final String id;
  @override
  String get kind => 'nuvio';
  @override
  bool operator ==(Object other) => other is SetupNuvio && other.repoUrl == repoUrl && other.id == id;
  @override
  int get hashCode => Object.hash(kind, repoUrl, id);
}

class SetupAddon extends SetupKey {
  const SetupAddon(this.format, this.url);
  final String format;
  final String url;
  @override
  String get kind => 'addon';
  @override
  bool operator ==(Object other) => other is SetupAddon && other.format == format && other.url == url;
  @override
  int get hashCode => Object.hash(kind, format, url);
}

class SetupServer extends SetupKey {
  const SetupServer(this.server, this.url, this.user);
  final String server;
  final String url;
  final String user;
  @override
  String get kind => 'server';
  @override
  bool operator ==(Object other) => other is SetupServer && other.server == server && other.url == url && other.user == user;
  @override
  int get hashCode => Object.hash(kind, server, url, user);
}

class SetupSource extends SetupKey {
  const SetupSource(this.id);
  final String id;
  @override
  String get kind => 'source';
  @override
  bool operator ==(Object other) => other is SetupSource && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
}

class SetupLangs extends SetupKey {
  const SetupLangs();
  @override
  String get kind => 'langs';
  @override
  bool operator ==(Object other) => other is SetupLangs;
  @override
  int get hashCode => kind.hashCode;
}

sealed class SetupKeyParse {
  const SetupKeyParse();
}

class SetupKeyParsed extends SetupKeyParse {
  const SetupKeyParsed(this.key);
  final SetupKey key;
  @override
  bool operator ==(Object other) => other is SetupKeyParsed && other.key == key;
  @override
  int get hashCode => key.hashCode;
}

/// A kind this contract doesn't know: kept, never applied.
class SetupKeyUnknown extends SetupKeyParse {
  const SetupKeyUnknown(this.kind);
  final String kind;
  @override
  bool operator ==(Object other) => other is SetupKeyUnknown && other.kind == kind;
  @override
  int get hashCode => kind.hashCode;
}

class SetupKeyInvalid extends SetupKeyParse {
  const SetupKeyInvalid();
  @override
  bool operator ==(Object other) => other is SetupKeyInvalid;
  @override
  int get hashCode => 0;
}

/// URL normalisation for keys and `repo_url`s (README, "Setup › Keys").
abstract final class SetupUrl {
  /// The normalised URL, or null when the text isn't `<scheme>://<authority>…` with a host.
  static String? normalize(String input) {
    final text = input.trim();
    final sep = text.indexOf('://');
    if (sep < 0) return null;
    final scheme = text.substring(0, sep).toLowerCase();
    if (scheme.isEmpty ||
        !scheme.codeUnits.every(
          (c) => (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 43 || c == 45 || c == 46,
        )) {
      return null;
    }
    var rest = text.substring(sep + 3);
    final hash = rest.indexOf('#');
    if (hash >= 0) rest = rest.substring(0, hash);
    var query = '';
    final mark = rest.indexOf('?');
    if (mark >= 0) {
      query = rest.substring(mark + 1);
      rest = rest.substring(0, mark);
    }
    var authority = rest;
    var path = '';
    final slash = rest.indexOf('/');
    if (slash >= 0) {
      authority = rest.substring(0, slash);
      path = rest.substring(slash);
    }
    final at = authority.lastIndexOf('@');
    if (at >= 0) authority = authority.substring(at + 1);
    authority = authority.toLowerCase();
    var host = authority;
    var port = '';
    final colon = authority.lastIndexOf(':');
    if (colon >= 0 && !authority.substring(colon).contains(']')) {
      host = authority.substring(0, colon);
      port = authority.substring(colon + 1);
    }
    if (host.isEmpty) return null;
    if ((scheme == 'https' && port == '443') || (scheme == 'http' && port == '80') || port.isEmpty) port = '';
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final out = StringBuffer('$scheme://$host');
    if (port.isNotEmpty) out.write(':$port');
    out.write(path);
    if (query.isNotEmpty) out.write('?$query');
    return out.toString();
  }
}
