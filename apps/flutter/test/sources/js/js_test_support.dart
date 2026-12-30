import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_transport.dart';
import 'package:yorin/sources/js/network_guard.dart';

/// The synthetic JS extension and its saved responses, shared with Android's `JsExtensionConformanceTest` (read in
/// place from the Android tree, not copied). `en.testsource` talks only to https://manga.example.test.
final jsFixtures = Directory('../android/app/src/test/resources/jssources');

/// A local shelf server for the tests' HTTP.
Future<HttpServer> serve(Handler handler) => shelf_io.serve(handler, InternetAddress.loopbackIPv4, 0);

/// Sends requests for [host] to [server] instead, through the real dio transport, and reports the original URLs, so
/// scripts see the site they asked for.
class RedirectingTransport implements JsHttpTransport {
  RedirectingTransport(this.host, this.server) : _inner = DioJsTransport(guard: NetworkGuard.none);

  final String host;
  final HttpServer server;
  final DioJsTransport _inner;
  final requested = <String>[];
  final sent = <JsHttpRequest>[];

  @override
  Future<JsHttpResponse> send(JsHttpRequest request) async {
    requested.add(request.url.toString());
    sent.add(request);
    final local = request.url.host == host
        ? request.url.replace(scheme: 'http', host: '127.0.0.1', port: server.port)
        : request.url;
    final response = await _inner.send(JsHttpRequest(
      url: local,
      method: request.method,
      headers: request.headers,
      body: request.body,
      cookies: request.cookies,
    ));
    final back = response.url.host == '127.0.0.1'
        ? response.url.replace(scheme: request.url.scheme, host: host, port: request.url.port)
        : response.url;
    return JsHttpResponse(status: response.status, url: back, headers: response.headers, bytes: response.bytes);
  }
}
