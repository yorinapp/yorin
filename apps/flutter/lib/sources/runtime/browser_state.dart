import 'json_file_store.dart';

/// The in-app browser's User-Agent for each site where the user opened it, so a source's requests send the same
/// User-Agent as the browser that passed a check: Cloudflare ties `cf_clearance` to it. A port of MangaKit's
/// `WebViewUserAgents`; saved, like the cookies it goes with.
class WebViewUserAgents {
  WebViewUserAgents(this._store);

  WebViewUserAgents.memory() : _store = JsonFileStore.memory();

  static const _key = 'webview_user_agents';
  final JsonFileStore _store;

  Map<String, String> get _byHost => {
        for (final MapEntry(:key, :value) in ((_store[_key] as Map?) ?? const {}).entries) '$key': '$value',
      };

  /// Records the browser's User-Agent for [host] and its subdomains.
  void set(String userAgent, {required String host}) {
    final normal = _normalized(host);
    if (normal.isEmpty || userAgent.isEmpty) return;
    _store[_key] = {..._byHost, normal: userAgent};
  }

  /// The User-Agent recorded for [host], or for the closest parent domain that has one.
  String? userAgent(String host) {
    final table = _byHost;
    var candidate = _normalized(host);
    while (candidate.isNotEmpty) {
      final found = table[candidate];
      if (found != null) return found;
      final dot = candidate.indexOf('.');
      if (dot < 0) return null;
      candidate = candidate.substring(dot + 1);
    }
    return null;
  }

  void removeAll() => _store.remove(_key);

  static String _normalized(String host) {
    final lower = host.toLowerCase();
    return lower.startsWith('www.') ? lower.substring(4) : lower;
  }
}

/// Hosts whose requests go through the browser ([BrowserTransport]) because a direct request was still challenged
/// after the user passed the check in the WebView. Saved, so the next launch does not first spend a challenged
/// request finding out again. A port of MangaKit's `BrowserRouting`.
class BrowserRouting {
  BrowserRouting(this._store);

  BrowserRouting.memory() : _store = JsonFileStore.memory();

  static const _key = 'browser_routed_hosts';
  final JsonFileStore _store;

  Set<String> get _hosts => {for (final host in (_store[_key] as List?) ?? const []) '$host'};

  bool isRouted(String host) => _hosts.contains(host.toLowerCase());

  void route(String host) {
    final lower = host.toLowerCase();
    if (lower.isEmpty) return;
    final hosts = _hosts;
    if (hosts.add(lower)) _store[_key] = hosts.toList()..sort();
  }

  void unroute(String host) {
    final hosts = _hosts..remove(host.toLowerCase());
    _store[_key] = hosts.toList()..sort();
  }

  void removeAll() => _store.remove(_key);
}

/// What the last challenged request to each host carried, so a check that still fails after the WebView says why:
/// no clearance cookie was sent, or not the browser's User-Agent, what the WebView had and whether it reached the
/// app's cookie store, and how a request sent from the browser itself went. Names only, never cookie values.
class ChallengeNotes {
  ChallengeNotes();

  static final shared = ChallengeNotes();

  final _notes = <String, (bool hadClearance, bool browserUserAgent)>{};
  final _browserCookies = <String, BrowserCookieNames>{};
  final _browserFetches = <String, String?>{};

  void recordBrowserCookies(BrowserCookieNames cookies, {required String host}) =>
      _browserCookies[host.toLowerCase()] = cookies;

  void record({required String host, required bool hadClearance, required bool browserUserAgent}) =>
      _notes[host.toLowerCase()] = (hadClearance, browserUserAgent);

  /// [outcome] is why a request from the browser did not work; null once one did.
  void recordBrowserFetch({required String host, String? outcome}) => _browserFetches[host.toLowerCase()] = outcome;

  /// Empty until the WebView was used for the site.
  String note(String host) {
    final key = host.toLowerCase();
    final found = _notes[key];
    final cookies = _browserCookies[key];
    final fetch = _browserFetches[key];
    final parts = <String>[];
    if (found != null && (found.$1 || found.$2 || cookies != null)) {
      final cookie = found.$1 ? 'clearance cookie sent' : 'no clearance cookie';
      final agent = found.$2 ? 'browser User-Agent' : 'default User-Agent';
      parts.add('$cookie, $agent.');
    }
    if (cookies != null) {
      if (cookies.names.isEmpty) {
        parts.add('WebView had no cookies.');
      } else {
        final names = [
          for (final name in cookies.names) cookies.partitioned.contains(name) ? '$name (partitioned)' : name,
        ];
        parts.add('WebView had: ${names.join(', ')}.');
      }
      if (cookies.notCopied.isNotEmpty) parts.add('Not copied to the app: ${cookies.notCopied.join(', ')}.');
    }
    if (fetch != null) parts.add('Browser request: $fetch.');
    if (parts.isEmpty) return '';
    return '\n(Still blocked after WebView: ${parts.join(' ')})';
  }
}

/// What the in-app browser had for a site when it closed: cookie names only.
class BrowserCookieNames {
  const BrowserCookieNames(this.names, {this.partitioned = const [], this.notCopied = const []});
  final List<String> names;
  final List<String> partitioned;
  final List<String> notCopied;
}
