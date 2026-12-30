/// A tiny HTTP server on 127.0.0.1 that fetches streams with the source's headers (iOS `LoopbackProxy`).
///
/// media_kit sends the headers itself, so mpv does not need it. It is for engines that cannot add headers to the
/// requests they make for segments and keys (AVPlayer, ExoPlayer with key requests), and for downloaded HLS copies
/// on disk (a `file:` playlist whose segments are `file:` too). Playlists come back with every URI pointing at the
/// proxy again, segments are streamed through (with `Range` passed on), and every upstream request carries the
/// stream's headers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/media/hls_master_parser.dart';
import 'stream_headers.dart';

/// The proxy's URL scheme: `http://127.0.0.1:<port>/<route>/<base64url of the upstream URL>/<last path component>`.
/// The route names the header set to send upstream; the trailing name keeps the extension, which engines use to tell
/// playlists from segments.
abstract final class LoopbackProxyUrl {
  static Uri make({required Uri upstream, required String route, required int port}) {
    final encoded = base64Url.encode(utf8.encode(upstream.toString())).replaceAll('=', '');
    final last = upstream.pathSegments.isEmpty ? '' : upstream.pathSegments.last;
    final name = last.isEmpty ? 'index' : last;
    return Uri(scheme: 'http', host: '127.0.0.1', port: port, pathSegments: [route, encoded, name]);
  }

  /// The route and upstream URL from a request path, or null when it is not one of ours.
  static ({String route, Uri upstream})? parse(String path) {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length < 2) return null;
    try {
      var encoded = parts[1];
      encoded += '=' * ((4 - encoded.length % 4) % 4);
      final text = utf8.decode(base64Url.decode(encoded));
      final url = Uri.tryParse(text);
      if (url == null || !url.hasScheme) return null;
      return (route: parts[0], upstream: url);
    } on FormatException {
      return null;
    }
  }
}

abstract final class HlsProxyRewriter {
  /// Whether a response looks like an HLS playlist, by content type or URL, before its body is read.
  static bool mayBePlaylist({String? contentType, required Uri url}) {
    final type = (contentType ?? '').toLowerCase();
    if (type.contains('mpegurl')) return true;
    final path = url.path.toLowerCase();
    if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return true;
    final dot = path.lastIndexOf('.');
    final hasExtension = dot > path.lastIndexOf('/');
    // Some hosts serve playlists as text/plain or with no type at all.
    return type.isEmpty || type.startsWith('text/') || (type.contains('octet-stream') && !hasExtension);
  }

  /// Whether the first bytes rule out a playlist: HLS starts with `#` and DASH with `<` (after a BOM or spaces), so
  /// anything else, like a video's first bytes or a range from its middle, is passed on as it arrives.
  static bool cannotBePlaylist(List<int> head) {
    for (final b in head) {
      if (const [0xEF, 0xBB, 0xBF, 0x20, 0x09, 0x0A, 0x0D].contains(b)) continue;
      return b != 0x23 && b != 0x3C;
    }
    return false;
  }

  static bool isPlaylist(List<int> data) {
    var i = 0;
    while (i < data.length && i < 16 && const [0xEF, 0xBB, 0xBF, 0x20, 0x0A, 0x0D].contains(data[i])) {
      i++;
    }
    const head = [0x23, 0x45, 0x58, 0x54, 0x4D, 0x33, 0x55]; // #EXTM3U
    if (data.length < i + head.length) return false;
    for (var k = 0; k < head.length; k++) {
      if (data[i + k] != head[k]) return false;
    }
    return true;
  }

  /// Rewrites every URI in a playlist (segment and variant lines, and `URI="..."` attributes) to an absolute upstream
  /// URL resolved against [playlistUrl], then through [proxy]. `data:` and key-system URIs (`skd://`) are left alone.
  static String rewrite(String playlist, {required Uri playlistUrl, required Uri Function(Uri) proxy}) {
    final base = playlistUrl.toString();
    final lines = playlist.replaceAll('\r\n', '\n').split('\n');
    return lines.map((raw) {
      final line = raw.trim();
      if (line.isEmpty) return '';
      if (line.startsWith('#')) return _rewriteAttributes(line, base, proxy);
      return _rewriteUri(line, base, proxy);
    }).join('\n');
  }

  /// A master playlist without the variants whose BANDWIDTH is over [maxBandwidth] (their `EXT-X-STREAM-INF` line and
  /// the URI line after it, and over-cap `EXT-X-I-FRAME-STREAM-INF` lines). When every variant is over the cap, the
  /// lowest stays. A media playlist, or one with nothing over the cap, comes back unchanged.
  static String capVariants(String playlist, int maxBandwidth) {
    final lines = playlist.replaceAll('\r\n', '\n').split('\n');
    int bandwidthOf(String line) {
      final match = RegExp(r'(?:^|[:,])BANDWIDTH=(\d+)').firstMatch(line);
      return int.tryParse(match?.group(1) ?? '') ?? 0;
    }

    final variantBandwidths = <int>[
      for (final line in lines)
        if (line.startsWith('#EXT-X-STREAM-INF:')) bandwidthOf(line),
    ];
    if (variantBandwidths.isEmpty) return playlist;
    final keepAtLeast = variantBandwidths.reduce((a, b) => a < b ? a : b);
    final limit = maxBandwidth < keepAtLeast ? keepAtLeast : maxBandwidth;
    final out = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.startsWith('#EXT-X-STREAM-INF:') && bandwidthOf(line) > limit) {
        // Tags between the STREAM-INF and its URI line belong to the dropped variant, and so does the URI line.
        var j = i + 1;
        while (j < lines.length && lines[j].startsWith('#')) {
          j++;
        }
        i = j;
        continue;
      }
      if (line.startsWith('#EXT-X-I-FRAME-STREAM-INF:') && bandwidthOf(line) > limit) continue;
      out.add(line);
    }
    return out.join('\n');
  }

  static String _rewriteUri(String reference, String base, Uri Function(Uri) proxy) {
    final lower = reference.toLowerCase();
    if (lower.startsWith('data:') || lower.startsWith('skd:')) return reference;
    final absolute = HlsMasterParser.resolve(reference, base);
    final url = Uri.tryParse(absolute);
    final scheme = url?.scheme.toLowerCase();
    if (url == null || !const ['http', 'https', 'file'].contains(scheme)) return reference;
    return proxy(url).toString();
  }

  static String _rewriteAttributes(String line, String base, Uri Function(Uri) proxy) {
    final start = line.indexOf('URI="');
    if (start < 0) return line;
    final from = start + 5;
    final end = line.indexOf('"', from);
    if (end < 0) return line;
    final reference = line.substring(from, end);
    return line.substring(0, from) + _rewriteUri(reference, base, proxy) + line.substring(end);
  }
}

/// One upstream request retried once on a timeout, a reset or a 5xx answer (`docs/streaming-reliability.md`, "Loopback
/// proxies").
abstract final class LoopbackRetry {
  static bool retriesError(Object error) =>
      error is TimeoutException || error is SocketException || error is HttpException || error is TlsException;

  static bool retriesStatus(int status) => status >= 500 && status < 600;

  static Future<T> run<T>(Future<T> Function() request, {required int Function(T) retryStatus}) async {
    try {
      final first = await request();
      if (!retriesStatus(retryStatus(first))) return first;
      if (first is HttpClientResponse) await first.drain<void>().catchError((_) {});
    } on Object catch (error) {
      if (!retriesError(error)) rethrow;
    }
    return request();
  }
}

class LoopbackProxy {
  LoopbackProxy({HttpClient? client}) : _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 20));

  static final LoopbackProxy shared = LoopbackProxy();

  static const maxRoutes = 64;

  final HttpClient _client;
  HttpServer? _server;
  Future<HttpServer>? _starting;
  int _lastPort = 0;
  final Map<String, Map<String, String>> _routes = {};
  final Map<String, int?> _caps = {};

  /// Headers an add-on wants on the answers (`proxyHeaders.response`), per route.
  final Map<String, Map<String, String>> _responseHeaders = {};

  /// Where an upstream URL redirected to: later requests (the engine's Range requests) go straight there, and an
  /// error there drops the pin and asks the original URL again.
  final Map<String, Uri> _pinned = {};
  static const maxPins = 256;
  final List<String> _routeOrder = [];
  int _counter = 0;

  /// The proxied URL for [url], sending [headers] upstream for it and for everything its playlists reference.
  ///
  /// [maxBitrate] caps an HLS master playlist: the variants over it are dropped from the playlist the engine gets, so
  /// an engine with no bitrate cap of its own (AVPlayer, ExoPlayer behind `video_player`) plays the chosen quality.
  /// [responseHeaders] are added to every answer for it (an add-on's `proxyHeaders.response`).
  Future<Uri> urlFor(
    Uri url,
    Map<String, String> headers, {
    int? maxBitrate,
    Map<String, String> responseHeaders = const {},
  }) async {
    final server = await start();
    final route = _register(StreamHeaders.normalise(headers), maxBitrate, responseHeaders);
    return LoopbackProxyUrl.make(upstream: url, route: route, port: server.port);
  }

  /// Starts listening, once; a restart asks for the last port again so URLs already handed out keep working.
  Future<HttpServer> start() {
    final running = _server;
    if (running != null) return Future.value(running);
    return _starting ??= _listen().whenComplete(() => _starting = null);
  }

  Future<HttpServer> _listen() async {
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, _lastPort, shared: false);
    } on SocketException {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    _lastPort = server.port;
    _server = server;
    server.listen(_handle, onError: (_) {}, onDone: () => _server = null);
    return server;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  String _register(Map<String, String> headers, int? cap, [Map<String, String> response = const {}]) {
    for (final e in _routes.entries) {
      if (_sameHeaders(e.value, headers) &&
          _caps[e.key] == cap &&
          _sameHeaders(_responseHeaders[e.key] ?? const {}, response)) {
        _routeOrder
          ..remove(e.key)
          ..add(e.key);
        return e.key;
      }
    }
    final route = 'r${(_counter++).toRadixString(36)}';
    _routes[route] = headers;
    _caps[route] = cap;
    if (response.isNotEmpty) _responseHeaders[route] = response;
    _routeOrder.add(route);
    while (_routeOrder.length > maxRoutes) {
      final dropped = _routeOrder.removeAt(0);
      _routes.remove(dropped);
      _caps.remove(dropped);
      _responseHeaders.remove(dropped);
    }
    return route;
  }

  static bool _sameHeaders(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final target = LoopbackProxyUrl.parse(request.uri.path);
      final headers = target == null ? null : _routes[target.route];
      if (target == null || headers == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      if (target.upstream.scheme == 'file') {
        await _serveFile(request, target.upstream);
      } else {
        await _forward(request, target.upstream, headers, _responseHeaders[target.route] ?? const {});
      }
    } on Object {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
      } on Object {
        // The client went away.
      }
    }
  }

  Future<void> _serveFile(HttpRequest request, Uri url) async {
    final file = File.fromUri(url);
    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final lower = url.path.toLowerCase();
    if (lower.endsWith('.m3u8') || lower.endsWith('.m3u')) {
      final body = await file.readAsString();
      await _writePlaylist(request, url, body);
      return;
    }
    final length = await file.length();
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final match = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
    var start = 0;
    var end = length - 1;
    if (match != null) {
      final from = int.tryParse(match.group(1) ?? '');
      final to = int.tryParse(match.group(2) ?? '');
      if (from != null) {
        start = from;
        if (to != null) end = to;
      } else if (to != null) {
        start = length - to;
      }
      start = start.clamp(0, length);
      end = end.clamp(start, length - 1);
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$length');
    }
    request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    request.response.headers.contentLength = length == 0 ? 0 : end - start + 1;
    if (length > 0) await request.response.addStream(file.openRead(start, end + 1));
    await request.response.close();
  }

  /// One upstream request: to the pinned redirect target when there is one, else [upstream] (pinning where it ends).
  /// A pinned target that fails is unpinned and the original asked again; a timeout, reset or 5xx is retried once.
  Future<HttpClientResponse> _fetch(Uri upstream, Map<String, String> headers, String? range) async {
    final key = upstream.toString();
    Future<HttpClientResponse> once(Uri url) async {
      final outgoing = await _client.getUrl(url);
      outgoing.followRedirects = true;
      outgoing.headers.removeAll(HttpHeaders.userAgentHeader);
      for (final e in headers.entries) {
        outgoing.headers.set(e.key, e.value);
      }
      if (range != null) outgoing.headers.set(HttpHeaders.rangeHeader, range);
      return outgoing.close();
    }

    Future<HttpClientResponse> direct() async {
      final response = await LoopbackRetry.run(() => once(upstream), retryStatus: (r) => r.statusCode);
      final redirects = response.redirects;
      if (redirects.isNotEmpty && response.statusCode < 400) {
        _pin(key, upstream.resolveUri(redirects.last.location));
      }
      return response;
    }

    final pinned = _pinned[key];
    if (pinned == null) return direct();
    try {
      final response = await once(pinned);
      if (response.statusCode < 400) return response;
      await response.drain<void>().catchError((_) {});
    } on Object {
      // The pinned link went stale: ask the original again.
    }
    _pinned.remove(key);
    return direct();
  }

  void _pin(String key, Uri target) {
    _pinned.remove(key);
    _pinned[key] = target;
    while (_pinned.length > maxPins) {
      _pinned.remove(_pinned.keys.first);
    }
  }

  /// Where [upstream] is pinned to now (tests).
  Uri? pinnedFor(Uri upstream) => _pinned[upstream.toString()];

  Future<void> _forward(HttpRequest request, Uri upstream, Map<String, String> headers, Map<String, String> answer) async {
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final response = await _fetch(upstream, headers, range);
    for (final e in answer.entries) {
      request.response.headers.set(e.key, e.value);
    }
    final type = response.headers.contentType?.toString();
    final status = response.statusCode;
    if (status >= 200 && status < 300 && status != 206 && HlsProxyRewriter.mayBePlaylist(contentType: type, url: upstream)) {
      final chunks = StreamIterator(response);
      final head = <int>[];
      var ended = false;
      while (head.length < 64) {
        if (!await chunks.moveNext()) {
          ended = true;
          break;
        }
        head.addAll(chunks.current);
      }
      // A video with a vague type (debrid links often have no extension): stream it instead of holding it.
      if (HlsProxyRewriter.cannotBePlaylist(head.take(64).toList())) {
        _copyHeaders(request, response, status, answer);
        request.response.add(head);
        if (!ended) await request.response.addStream(_rest(chunks));
        await request.response.close();
        return;
      }
      // Playlists are small: read one to see whether it is one, then rewrite it.
      final bytes = head;
      while (!ended && await chunks.moveNext()) {
        bytes.addAll(chunks.current);
      }
      if (HlsProxyRewriter.isPlaylist(bytes)) {
        await _writePlaylist(request, upstream, utf8.decode(bytes, allowMalformed: true));
      } else {
        request.response.statusCode = status;
        if (type != null) request.response.headers.set(HttpHeaders.contentTypeHeader, type);
        request.response.headers.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      }
      return;
    }
    _copyHeaders(request, response, status, answer);
    await request.response.addStream(response);
    await request.response.close();
  }

  static Stream<List<int>> _rest(StreamIterator<List<int>> chunks) async* {
    while (await chunks.moveNext()) {
      yield chunks.current;
    }
  }

  static void _copyHeaders(HttpRequest request, HttpClientResponse response, int status, Map<String, String> answer) {
    request.response.statusCode = status;
    for (final name in const [
      HttpHeaders.contentTypeHeader,
      HttpHeaders.contentRangeHeader,
      HttpHeaders.acceptRangesHeader,
    ]) {
      final value = response.headers.value(name);
      if (value != null) request.response.headers.set(name, value);
    }
    if (response.contentLength >= 0) request.response.headers.contentLength = response.contentLength;
    // The add-on's own answer headers win over the host's.
    for (final e in answer.entries) {
      request.response.headers.set(e.key, e.value);
    }
  }

  Future<void> _writePlaylist(HttpRequest request, Uri upstream, String body) async {
    final route = LoopbackProxyUrl.parse(request.uri.path)?.route;
    final port = _server?.port ?? _lastPort;
    final cap = _caps[route];
    final rewritten = HlsProxyRewriter.rewrite(
      cap == null ? body : HlsProxyRewriter.capVariants(body, cap),
      playlistUrl: upstream,
      proxy: (url) => LoopbackProxyUrl.make(upstream: url, route: route ?? '', port: port),
    );
    final bytes = utf8.encode(rewritten);
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
    request.response.headers.contentLength = bytes.length;
    request.response.add(bytes);
    await request.response.close();
  }
}
