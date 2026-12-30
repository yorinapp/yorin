import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/user_ca_trust.dart';

// A throwaway CA, and a certificate for localhost it signs, made with openssl when the test runs (nothing else trusts
// them, and none expires under the test). The certificate lives 300 days: Apple's TLS rules refuse a longer one.
late String _ca;
late String _cert;
late String _key;
bool _haveOpenssl = false;

Future<void> _makeCertificates() async {
  final dir = await Directory.systemTemp.createTemp('yorin_ca');
  Future<void> run(List<String> args) async {
    final r = await Process.run('openssl', args, workingDirectory: dir.path);
    if (r.exitCode != 0) throw StateError('openssl ${args.first}: ${r.stderr}');
  }

  try {
    await run(['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', 'ca-key.pem', '-out', 'ca.pem', '-days', '300', '-subj', '/CN=Test CA', '-addext', 'basicConstraints=critical,CA:TRUE', '-addext', 'keyUsage=critical,keyCertSign,cRLSign']);
    await run(['req', '-newkey', 'rsa:2048', '-nodes', '-keyout', 'key.pem', '-out', 'leaf.csr', '-subj', '/CN=localhost']);
    await File('${dir.path}/ext.cnf').writeAsString('subjectAltName=DNS:localhost,IP:127.0.0.1\nbasicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n');
    await run(['x509', '-req', '-in', 'leaf.csr', '-CA', 'ca.pem', '-CAkey', 'ca-key.pem', '-CAcreateserial', '-out', 'leaf.pem', '-days', '300', '-extfile', 'ext.cnf']);
    _ca = await File('${dir.path}/ca.pem').readAsString();
    _cert = await File('${dir.path}/leaf.pem').readAsString();
    _key = await File('${dir.path}/key.pem').readAsString();
    _haveOpenssl = true;
  } finally {
    await dir.delete(recursive: true);
  }
}

List<int> _der(String pem) => base64.decode(pem.replaceAll(RegExp(r'-----[A-Z ]+-----|\s'), ''));

Future<HttpServer> _server() async {
  final context = SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_cert))
    ..usePrivateKeyBytes(utf8.encode(_key));
  final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
  server.listen((request) {
    request.response
      ..write('hello')
      ..close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding hands out a mock HttpClient; these tests need the real sockets.
  setUp(() => HttpOverrides.global = null);
  setUpAll(() async {
    try {
      await _makeCertificates();
    } on Object {
      // No openssl here: the TLS tests skip themselves.
    }
  });
  tearDown(UserCaTrust.resetForTest);

  test('a server behind a private CA is refused until the user installed that CA', () async {
    if (!_haveOpenssl) return markTestSkipped('needs openssl');
    final server = await _server();
    addTearDown(() => server.close(force: true));
    final url = Uri.parse('https://localhost:${server.port}/');

    final before = UserCaTrust.newClient();
    await expectLater(before.getUrl(url), throwsA(isA<HandshakeException>()));
    before.close(force: true);

    expect(UserCaTrust.useForTest([_der(_ca)]), 1);
    final after = UserCaTrust.newClient();
    final response = await (await after.getUrl(url)).close();
    expect(await utf8.decodeStream(response), 'hello');
    after.close(force: true);
  });

  test('a certificate no installed CA vouches for is still refused', () async {
    if (!_haveOpenssl) return markTestSkipped('needs openssl');
    final server = await _server();
    addTearDown(() => server.close(force: true));
    // Garbage is not a CA: nothing is added, and the server's certificate stays untrusted.
    expect(UserCaTrust.useForTest([<int>[1, 2, 3]]), 0);
    final client = UserCaTrust.newClient();
    await expectLater(client.getUrl(Uri.parse('https://localhost:${server.port}/')), throwsA(isA<HandshakeException>()));
    client.close(force: true);
  });

  test('load asks the platform for the user certificates on Android only, and survives a failure', () async {
    if (!_haveOpenssl) return markTestSkipped('needs openssl');
    final calls = <String>[];
    const channel = MethodChannel('test/ca');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return [_der(_ca)];
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await UserCaTrust.load(channel: channel, platform: TargetPlatform.iOS);
    expect(calls, isEmpty);
    await UserCaTrust.load(channel: channel, platform: TargetPlatform.android);
    expect(calls, ['userCertificates']);
    expect(UserCaTrust.count, 1);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'x'));
    UserCaTrust.resetForTest();
    await UserCaTrust.load(channel: channel, platform: TargetPlatform.android);
    expect(UserCaTrust.count, 0);
  });

  test('the PEM wrapper has 64-column lines', () {
    final pem = UserCaTrust.pem(List.filled(100, 7));
    expect(pem.startsWith('-----BEGIN CERTIFICATE-----\n'), isTrue);
    expect(pem.split('\n').where((l) => l.isNotEmpty && !l.startsWith('-----')).every((l) => l.length <= 64), isTrue);
  });
}
