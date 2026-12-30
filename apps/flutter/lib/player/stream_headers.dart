/// Request headers for a stream's playlist, segments, keys and subtitles. Anime hosts answer 403 without the
/// source's Referer/Origin, so every request for a stream carries them.
///
/// A port of Android's `StreamHeaders` (`ui/player/StreamHttp.kt`): the same rules, in the same order.
abstract final class StreamHeaders {
  static const _canonicalNames = ['Referer', 'Origin', 'User-Agent', 'Cookie', 'Accept', 'Accept-Language'];

  static final Map<String, String> _canonical = {for (final name in _canonicalNames) name.toLowerCase(): name};

  /// Hop-by-hop or computed headers a source must not set.
  static const _dropped = {'host', 'content-length', 'connection', 'range', 'accept-encoding'};

  static final _schemeChars = RegExp(r'^[\p{L}\p{Nd}+\-.]+$', unicode: true);

  /// Blank values and dropped names are removed, well-known names get their usual casing (a later duplicate in
  /// another case wins), and an Origin is derived from the Referer when the source gave only a Referer.
  static Map<String, String> normalise(Map<String, String> headers) {
    final result = <String, String>{};
    for (final MapEntry(key: rawName, value: rawValue) in headers.entries) {
      final name = rawName.trim();
      final value = rawValue.trim();
      if (name.isEmpty || value.isEmpty || _dropped.contains(name.toLowerCase())) continue;
      final key = _canonical[name.toLowerCase()] ?? name;
      final existing = result.keys.where((k) => k.toLowerCase() == key.toLowerCase()).firstOrNull;
      if (existing != null) result.remove(existing);
      result[key] = value;
    }
    final referer = result['Referer'];
    if (referer != null && !result.containsKey('Origin')) {
      final derived = origin(referer);
      if (derived != null) result['Origin'] = derived;
    }
    return result;
  }

  /// `scheme://host[:port]` of [url], or null when it has no scheme and host.
  static String? origin(String url) {
    final schemeEnd = url.indexOf('://');
    if (schemeEnd < 0) return null;
    final scheme = url.substring(0, schemeEnd);
    if (scheme.isEmpty || !_schemeChars.hasMatch(scheme)) return null;
    var authority = url.substring(schemeEnd + 3);
    for (final stop in const ['/', '?', '#']) {
      final at = authority.indexOf(stop);
      if (at >= 0) authority = authority.substring(0, at);
    }
    final userInfo = authority.indexOf('@');
    if (userInfo >= 0) authority = authority.substring(userInfo + 1);
    if (authority.isEmpty) return null;
    return '${scheme.toLowerCase()}://${authority.toLowerCase()}';
  }
}

/// Normalised headers split the way mpv takes them (iOS `MPVEngine.applyHeaders`): the User-Agent and Referer as
/// mpv's own `user-agent` and `referrer` properties, because some CDNs check those and not a raw header, and every
/// other header as one `http-header-fields` entry.
class MpvHeaders {
  const MpvHeaders({this.userAgent, this.referrer, this.fields = const []});

  factory MpvHeaders.from(Map<String, String> normalised) {
    String? userAgent;
    String? referrer;
    final fields = <String>[];
    for (final MapEntry(:key, :value) in normalised.entries) {
      switch (key.toLowerCase()) {
        case 'user-agent':
          userAgent = value;
        case 'referer':
          referrer = value;
        default:
          fields.add('$key: $value');
      }
    }
    return MpvHeaders(userAgent: userAgent, referrer: referrer, fields: List.unmodifiable(fields));
  }

  final String? userAgent;
  final String? referrer;

  /// `Name: value` lines for `http-header-fields`.
  final List<String> fields;
}

/// The User-Agent rules for add-ons and streams (`docs/streaming-reliability.md`, "User-Agent"): add-on calls send
/// `Yorin/<version>`; a stream whose source gave no User-Agent gets a browser's; a host that answers 403 or 428 to that
/// gets the plain one instead, for the rest of the session.
abstract final class StreamUserAgent {
  /// The app's version, set at start.
  static String version = '0';

  /// What add-on calls (and the plain retry) send.
  static String get plain => 'Yorin/$version';

  static const browser =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36';

  /// Hosts that refused the browser User-Agent this session.
  static final plainHosts = <String>{};

  static bool hasUserAgent(Map<String, String> headers) => headers.keys.any((k) => k.toLowerCase() == 'user-agent');

  /// [headers] with a User-Agent when the source gave none: the browser's, or the plain one for a host in
  /// [plainHosts] (or when [plainNow]). Local files and headers with a User-Agent are left as they are.
  static Map<String, String> apply(Map<String, String> headers, Uri url, {bool plainNow = false}) {
    if (!url.scheme.startsWith('http') || hasUserAgent(headers)) return headers;
    final usePlain = plainNow || plainHosts.contains(url.host.toLowerCase());
    return {...headers, 'User-Agent': usePlain ? plain : browser};
  }

  /// A 403 or 428 on a stream that went out with our browser User-Agent: worth one more try with the plain one.
  static bool retriesPlain({required int? status, required Map<String, String> sourceHeaders, required bool triedPlain}) =>
      (status == 403 || status == 428) && !hasUserAgent(sourceHeaders) && !triedPlain;

  static void rememberPlain(Uri url) => plainHosts.add(url.host.toLowerCase());
}
