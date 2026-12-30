import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/network_options.dart';

void main() {
  test('parseA reads the first A record of a DNS answer', () {
    // Header (1 question, 1 answer), question a.b A IN, answer with a compression pointer, 1.2.3.4.
    final message = Uint8List.fromList([
      0, 0, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0,
      1, 0x61, 1, 0x62, 0, 0, 1, 0, 1,
      0xC0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 1, 2, 3, 4,
    ]);
    expect(NetworkOptions.parseA(message)?.address, '1.2.3.4');
  });

  test('redaction hides credentials only when on', () {
    NetworkOptions.redact = true;
    expect(NetworkOptions.logHeader('Cookie', 'a=b'), isNot('a=b'));
    expect(NetworkOptions.logHeader('Accept', 'x'), 'x');
    NetworkOptions.redact = false;
    expect(NetworkOptions.logHeader('Cookie', 'a=b'), 'a=b');
    NetworkOptions.redact = true;
  });
}
