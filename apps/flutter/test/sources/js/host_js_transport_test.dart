// JS sources on Android: requests go out directly; only a site that answers with a Cloudflare challenge is served by the
// extension host's client (WebView solver), and from then on every request to that site is.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/host_js_transport.dart';
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_transport.dart';
import 'package:yorin/sources/js/network_guard.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);
  final ResponseBody Function(RequestOptions options) answer;
  final urls = <Uri>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    urls.add(options.uri);
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}

class _Host implements ExtensionHost {
  final calls = <Map<String, Object?>>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    if (method == 'http') {
      calls.add(args);
      return {
        'result': {'status': 200, 'url': args['url'], 'headers': <String, String>{}, 'bodyBase64': base64.encode(utf8.encode('solved'))},
      };
    }
    return {'result': ''};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

ResponseBody _body(String text, int status, {Map<String, List<String>> headers = const {}}) =>
    ResponseBody.fromString(text, status, headers: headers);

void main() {
  HostJsTransport transport(_Adapter adapter, _Host host) => HostJsTransport(
        host: host,
        direct: DioJsTransport(dio: Dio()..httpClientAdapter = adapter, guard: NetworkGuard.none),
        guard: NetworkGuard.none,
      );

  test('an ordinary request is answered by the direct client, without a platform-channel call', () async {
    final host = _Host();
    final t = transport(_Adapter((_) => _body('fine', 200)), host);
    final response = await t.send(JsHttpRequest(url: Uri.parse('https://source.example/list')));
    expect(utf8.decode(response.bytes), 'fine');
    expect(host.calls, isEmpty);
  });

  test('an error that is not a Cloudflare challenge is returned as it is', () async {
    final host = _Host();
    final t = transport(_Adapter((_) => _body('nope', 403, headers: {'server': ['nginx']})), host);
    final response = await t.send(JsHttpRequest(url: Uri.parse('https://source.example/list')));
    expect(response.status, 403);
    expect(host.calls, isEmpty);
  });

  test('a Cloudflare challenge is sent again through the host, and the site stays with the host', () async {
    final host = _Host();
    final adapter = _Adapter((_) => _body('Just a moment', 403, headers: {'server': ['cloudflare']}));
    final t = transport(adapter, host);
    final first = await t.send(JsHttpRequest(url: Uri.parse('https://cf.example/a')));
    expect(utf8.decode(first.bytes), 'solved');
    expect(host.calls, hasLength(1));
    await t.send(JsHttpRequest(url: Uri.parse('https://cf.example/b')));
    expect(host.calls, hasLength(2));
    expect(adapter.urls, hasLength(1), reason: 'the second request did not try the direct client again');
    // Other sites are not affected.
    await t.send(JsHttpRequest(url: Uri.parse('https://other.example/a')));
    expect(adapter.urls, hasLength(2));
  });
}
