import 'dart:convert';

import '../runtime/browser_state.dart' show WebViewUserAgents;
import '../runtime/challenge.dart';
import '../runtime/json_file_store.dart';
import 'novel_transport.dart';

/// Which hosts a novel plugin's requests go through a hidden web page for ("Load through browser", iOS
/// `NovelBrowserHosts`): the switches the user set, and the hosts each plugin asked, so its settings can list them.
/// Saved with the other browser state.
class NovelBrowserHosts {
  NovelBrowserHosts(this._store);

  NovelBrowserHosts.memory() : _store = JsonFileStore.memory();

  static const _enabledKey = 'novel_browser_hosts';
  static const _usedKey = 'novel_browser_used_hosts';

  /// Hosts remembered per plugin.
  static const usedLimit = 8;

  final JsonFileStore _store;

  Set<String> get _enabled => {for (final host in (_store[_enabledKey] as List?) ?? const []) '$host'};

  Map<String, List<String>> get _used => {
        for (final MapEntry(:key, :value) in ((_store[_usedKey] as Map?) ?? const {}).entries)
          '$key': [for (final host in (value as List?) ?? const []) '$host'],
      };

  bool isOn(String host) => _enabled.contains(host.toLowerCase());

  void setOn(String host, {required bool on}) {
    final lower = host.toLowerCase();
    if (lower.isEmpty) return;
    final hosts = _enabled;
    final changed = on ? hosts.add(lower) : hosts.remove(lower);
    if (changed) _store[_enabledKey] = hosts.toList()..sort();
  }

  /// Remembers that [pluginId] asked [host], most recent first, at most [usedLimit] hosts.
  void noteUsed(String pluginId, String host) {
    final lower = host.toLowerCase();
    if (lower.isEmpty) return;
    final used = _used;
    final list = used[pluginId] ?? <String>[];
    if (list.isNotEmpty && list.first == lower) return;
    list
      ..remove(lower)
      ..insert(0, lower);
    if (list.length > usedLimit) list.removeRange(usedLimit, list.length);
    _store[_usedKey] = {...used, pluginId: list};
  }

  /// The hosts the switch is offered for: the plugin's own site first, then those it asked.
  List<String> hostsFor({required String pluginId, required String site}) {
    final siteHost = Uri.tryParse(site)?.host.toLowerCase() ?? '';
    return [
      if (siteHost.isNotEmpty) siteHost,
      for (final host in _used[pluginId] ?? const <String>[])
        if (host != siteHost) host,
    ];
  }
}

/// A plugin's transport with browser mode (iOS `NovelBrowserTransport`): requests go as before, except to a host whose
/// switch is on, which is fetched from its hidden page with the browser's cookies and User-Agent. A page that is still
/// a check answers like a challenged request (the runtime then asks for the check); any other browser failure falls
/// back to a direct request.
class BrowserModeNovelTransport implements NovelHttpTransport {
  BrowserModeNovelTransport({
    required this.inner,
    required this.hosts,
    required this.pluginId,
    this.browser,
    this.userAgents,
    this.excluded,
  });

  final NovelHttpTransport inner;
  final NovelBrowserHosts hosts;
  final String pluginId;
  final BrowserTransport? browser;
  final WebViewUserAgents? userAgents;

  /// Hosts that never go through the browser (the user's own book servers).
  final bool Function(String host)? excluded;

  @override
  Future<NovelHttpResponse> send(NovelHttpRequest request) async {
    final url = Uri.tryParse(request.url);
    final host = url?.host ?? '';
    if (url == null || host.isEmpty) return inner.send(request);
    hosts.noteUsed(pluginId, host);
    final transport = browser;
    if (transport == null || !hosts.isOn(host) || (excluded?.call(host) ?? false)) return inner.send(request);
    try {
      final response = await transport.send(BrowserRequest(
        url: url,
        method: request.method,
        headers: BrowserRoute.browserHeaders(request.headers),
        body: request.body,
        origins: BrowserRoute.origins(url, null),
        userAgent: userAgents?.userAgent(host),
      ));
      return NovelHttpResponse(
        status: response.status,
        url: response.url.toString(),
        headers: response.headers,
        body: response.body,
      );
    } on BrowserTransportException catch (error) {
      if (error.kind != BrowserFailure.challenge) return inner.send(request);
      return NovelHttpResponse(
        status: 403,
        url: url.toString(),
        headers: const {'content-type': 'text/html'},
        body: utf8.encode('<title>Just a moment...</title>'),
      );
    }
  }
}
