import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/network_options.dart';

/// The connection factory replaces HttpClient's own TLS, so an https link must start with a TLS handshake. A plain
/// socket sent `GET` as text and the server's TLS answer read as "Invalid request method" (the Add sheet, every
/// https fetch).
void main() {
  Future<int> firstByte(String scheme) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final first = Completer<int>();
    server.listen((socket) {
      socket.listen((data) {
        if (!first.isCompleted && data.isNotEmpty) first.complete(data.first);
        socket.destroy();
      });
    });
    final client = HttpClient()..connectionFactory = NetworkOptions.connect;
    unawaited(
      client.getUrl(Uri.parse('$scheme://127.0.0.1:${server.port}/plugins.min.json')).then((r) => r.close()).then<void>(
        (_) {},
        onError: (_) {},
      ),
    );
    final byte = await first.future.timeout(const Duration(seconds: 5));
    client.close(force: true);
    await server.close();
    return byte;
  }

  test('https opens with a TLS handshake', () async {
    expect(await firstByte('https'), 0x16);
  });

  test('http stays plain', () async {
    expect(await firstByte('http'), 'G'.codeUnitAt(0));
  });
}
