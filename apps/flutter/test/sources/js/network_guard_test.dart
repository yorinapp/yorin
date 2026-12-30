import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/network_guard.dart';

void main() {
  group('blocked addresses', () {
    for (final address in [
      '127.0.0.1', '10.1.2.3', '172.16.0.1', '172.31.255.255', '192.168.1.1', '169.254.169.254', '100.64.0.1', //
      '0.0.0.0', '224.0.0.1', '::1', '::', 'fc00::1', 'fd12::1', 'fe80::1', 'fe80::1%en0', 'ff02::1',
      '::ffff:127.0.0.1', '::ffff:192.168.0.1',
    ]) {
      test(address, () => expect(NetworkGuard.isBlockedAddress(address), isTrue));
    }
  });

  group('public addresses', () {
    for (final address in ['8.8.8.8', '172.32.0.1', '100.128.0.1', '2606:4700::1111', '::ffff:1.1.1.1', 'example.com']) {
      test(address, () => expect(NetworkGuard.isBlockedAddress(address), isFalse));
    }
  });

  test('literal checks: scheme, local names and IP literals', () {
    String? reason(String url) => NetworkGuard.literalReason(Uri.parse(url));
    expect(reason('ftp://example.com/'), contains('http'));
    expect(reason('http://localhost:8080/'), contains('local'));
    expect(reason('https://printer.local/'), contains('local'));
    expect(reason('https://nas.lan/'), contains('local'));
    expect(reason('https://box.home.arpa/'), contains('local'));
    expect(reason('https://LOCALHOST./'), contains('local'));
    expect(reason('http://127.0.0.1/'), contains('private'));
    expect(reason('http://[::1]:80/'), contains('private'));
    expect(reason('https://example.com/'), isNull);
    expect(reason('https://8.8.8.8/'), isNull);
  });

  test('a public name that resolves to a private address is refused', () async {
    final guard = NetworkGuard(resolver: (host) async => host == 'evil.test' ? ['10.0.0.5'] : ['93.184.216.34']);
    await expectLater(guard.check(Uri.parse('https://evil.test/')), throwsA(isA<NetworkRefused>()));
    await guard.check(Uri.parse('https://good.test/'));
  });

  test('a name that does not resolve is refused', () async {
    final guard = NetworkGuard(resolver: (host) async => throw Exception('NXDOMAIN'));
    await expectLater(
      guard.check(Uri.parse('https://nowhere.test/')),
      throwsA(isA<NetworkRefused>().having((e) => e.reason, 'reason', contains('could not resolve'))),
    );
  });

  test('NetworkGuard.none lets everything through', () async {
    await NetworkGuard.none.check(Uri.parse('http://127.0.0.1/'));
  });
}
