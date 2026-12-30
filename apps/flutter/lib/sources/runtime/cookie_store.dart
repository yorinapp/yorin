import '../js/js_transport.dart';
import 'json_file_store.dart';

/// One stored cookie.
class StoredCookie {
  const StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    this.hostOnly = true,
    this.path = '/',
    this.expires,
    this.secure = false,
    this.httpOnly = false,
  });

  final String name;
  final String value;

  /// Lower-case, without a leading dot.
  final String domain;

  /// Sent to [domain] only, not its subdomains (no `Domain=` attribute).
  final bool hostOnly;
  final String path;

  /// Null for a session cookie.
  final DateTime? expires;
  final bool secure;
  final bool httpOnly;

  bool isExpired(DateTime now) => expires != null && !expires!.isAfter(now);

  bool matches(Uri url, DateTime now) {
    if (isExpired(now)) return false;
    final host = url.host.toLowerCase();
    final domainMatch = host == domain || (!hostOnly && host.endsWith('.$domain'));
    if (!domainMatch) return false;
    if (secure && url.scheme != 'https') return false;
    final requestPath = url.path.isEmpty ? '/' : url.path;
    return requestPath == path ||
        requestPath.startsWith(path.endsWith('/') ? path : '$path/') ||
        path == '/';
  }

  Map<String, Object?> toJson() => {
        'name': name,
        'value': value,
        'domain': domain,
        'hostOnly': hostOnly,
        'path': path,
        if (expires != null) 'expires': expires!.millisecondsSinceEpoch,
        'secure': secure,
        'httpOnly': httpOnly,
      };

  static StoredCookie? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final domain = json['domain'];
    if (name is! String || domain is! String) return null;
    final expires = json['expires'];
    return StoredCookie(
      name: name,
      value: '${json['value'] ?? ''}',
      domain: domain,
      hostOnly: json['hostOnly'] != false,
      path: (json['path'] as String?) ?? '/',
      expires: expires is num ? DateTime.fromMillisecondsSinceEpoch(expires.toInt()) : null,
      secure: json['secure'] == true,
      httpOnly: json['httpOnly'] == true,
    );
  }
}

/// The app's one cookie store for sources: the Dart side of iOS's `HTTPCookieStorage.shared`. The source HTTP
/// client, the media and novel transports and the challenge WebView (which copies its cookies in after the user
/// passes a check) all use it, so a clearance cookie earned in the WebView goes with every later request. Saved
/// to a JSON file; [JsonFileStore.memory] for tests.
class CookieStore {
  CookieStore(this._store, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    for (final cookie in (_store[_key] as List?) ?? const []) {
      final parsed = StoredCookie.fromJson(cookie);
      if (parsed != null && !parsed.isExpired(_now())) _cookies.add(parsed);
    }
  }

  CookieStore.memory({DateTime Function()? now}) : this(JsonFileStore.memory(), now: now);

  static const _key = 'cookies';
  final JsonFileStore _store;
  final DateTime Function() _now;
  final _cookies = <StoredCookie>[];

  /// Every cookie that would be sent to [url], most specific path first (as browsers order them).
  List<StoredCookie> cookiesFor(Uri url) {
    final now = _now();
    return _cookies.where((c) => c.matches(url, now)).toList()
      ..sort((a, b) => b.path.length.compareTo(a.path.length));
  }

  /// `name=value; …` for [url], or an empty string.
  String header(Uri url) => [for (final c in cookiesFor(url)) '${c.name}=${c.value}'].join('; ');

  /// Name to value for [url].
  Map<String, String> values(Uri url) => {for (final c in cookiesFor(url).reversed) c.name: c.value};

  /// Stores (or replaces) [cookie]; an expired one deletes the stored cookie of the same name, domain and path.
  void set(StoredCookie cookie) {
    _cookies.removeWhere((c) => c.name == cookie.name && c.domain == cookie.domain && c.path == cookie.path);
    if (!cookie.isExpired(_now())) _cookies.add(cookie);
    _save();
  }

  /// Cookies for [domain] and its subdomains, like upstream's `addCookie` (a `.domain` cookie).
  void setAll(Iterable<(String, String)> pairs, {required String domain}) {
    final lower = domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    for (final (name, value) in pairs) {
      _cookies.removeWhere((c) => c.name == name && c.domain == lower && c.path == '/');
      _cookies.add(StoredCookie(name: name, value: value, domain: lower, hostOnly: false));
    }
    _save();
  }

  /// Stores every `Set-Cookie` value of a response to [url].
  void saveFromResponse(Uri url, Iterable<String> setCookies) {
    var changed = false;
    for (final line in setCookies) {
      final cookie = parseSetCookie(line, url, now: _now());
      if (cookie == null) continue;
      _cookies.removeWhere((c) => c.name == cookie.name && c.domain == cookie.domain && c.path == cookie.path);
      if (!cookie.isExpired(_now())) _cookies.add(cookie);
      changed = true;
    }
    if (changed) _save();
  }

  /// Removes the cookie named [name] that would be sent to [url] (the old `cf_clearance` before a new check).
  void remove(String name, Uri url) {
    final now = _now();
    final before = _cookies.length;
    _cookies.removeWhere((c) => c.name == name && c.matches(url, now));
    if (_cookies.length != before) _save();
  }

  /// Forgets the cookies of [domain] and its subdomains (a source's "Clear cookies").
  void removeDomain(String domain) {
    final lower = domain.toLowerCase();
    _cookies.removeWhere((c) => c.domain == lower || c.domain.endsWith('.$lower'));
    _save();
  }

  void removeAll() {
    _cookies.clear();
    _save();
  }

  List<StoredCookie> get all => List.unmodifiable(_cookies);

  void _save() {
    final now = _now();
    _store[_key] = [
      for (final c in _cookies)
        if (!c.isExpired(now)) c.toJson(),
    ];
  }

  /// Parses one `Set-Cookie` value received from [url]. A `Domain` the host does not belong to is refused (null).
  static StoredCookie? parseSetCookie(String line, Uri url, {DateTime? now}) {
    final parts = line.split(';');
    final pair = parts.first;
    final eq = pair.indexOf('=');
    if (eq <= 0) return null;
    final name = pair.substring(0, eq).trim();
    final value = pair.substring(eq + 1).trim();
    final host = url.host.toLowerCase();
    var domain = host;
    var hostOnly = true;
    var path = _defaultPath(url);
    DateTime? expires;
    var maxAgeSeen = false;
    var secure = false;
    var httpOnly = false;
    for (final attribute in parts.skip(1)) {
      final eqIndex = attribute.indexOf('=');
      final key = (eqIndex < 0 ? attribute : attribute.substring(0, eqIndex)).trim().toLowerCase();
      final attributeValue = eqIndex < 0 ? '' : attribute.substring(eqIndex + 1).trim();
      switch (key) {
        case 'domain' when attributeValue.isNotEmpty:
          final wanted = attributeValue.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
          if (host != wanted && !host.endsWith('.$wanted')) return null;
          domain = wanted;
          hostOnly = false;
        case 'path' when attributeValue.startsWith('/'):
          path = attributeValue;
        case 'max-age':
          final seconds = int.tryParse(attributeValue);
          if (seconds != null) {
            maxAgeSeen = true;
            expires = (now ?? DateTime.now()).add(Duration(seconds: seconds));
          }
        case 'expires' when !maxAgeSeen:
          try {
            expires = HttpDateParser.parse(attributeValue);
          } on FormatException {
            // An unreadable date leaves a session cookie.
          }
        case 'secure':
          secure = true;
        case 'httponly':
          httpOnly = true;
      }
    }
    return StoredCookie(
      name: name,
      value: value,
      domain: domain,
      hostOnly: hostOnly,
      path: path,
      expires: expires,
      secure: secure,
      httpOnly: httpOnly,
    );
  }

  static String _defaultPath(Uri url) {
    final path = url.path;
    if (path.isEmpty || !path.startsWith('/')) return '/';
    final last = path.lastIndexOf('/');
    return last <= 0 ? '/' : path.substring(0, last);
  }
}

/// The JS manga host's cookie jar on top of the shared [CookieStore], so JS sources, media and novel scripts and
/// the challenge WebView see the same cookies (wire it into `DioJsTransport(cookies: ...)`).
class SharedJsCookieJar extends JsCookieJar {
  SharedJsCookieJar(this.store);

  final CookieStore store;

  @override
  void saveAll(Uri url, List<(String, String)> cookies) {
    if (cookies.isEmpty) return;
    store.setAll(cookies, domain: url.host);
  }

  @override
  void saveFromResponse(Uri url, List<String> setCookies) => store.saveFromResponse(url, setCookies);

  @override
  String header(Uri url) => store.header(url);
}
