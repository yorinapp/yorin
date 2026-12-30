import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/media/media_aes.dart';

String _hex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

void main() {
  test('FIPS-197 block vectors', () {
    final plain = MediaAes.hex('00112233445566778899aabbccddeeff');
    for (final (key, cipher) in [
      ('000102030405060708090a0b0c0d0e0f', '69c4e0d86a7b0430d8cdb78070b4c55a'),
      ('000102030405060708090a0b0c0d0e0f1011121314151617', 'dda97ca4864cdfe06eaf70a0ec0d7191'),
      ('000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f', '8ea2b7ca516745bfeafc49904b496089'),
    ]) {
      final aes = AesCipher(MediaAes.hex(key));
      expect(_hex(aes.encryptBlock(plain)), cipher);
      expect(_hex(aes.decryptBlock(MediaAes.hex(cipher))), _hex(plain));
    }
  });

  test('NIST SP 800-38A CBC-AES128 decrypt (F.2.2)', () {
    final out = MediaAes.decrypt(
      mode: AesMode.cbc,
      key: MediaAes.hex('2b7e151628aed2a6abf7158809cf4f3c'),
      iv: MediaAes.hex('000102030405060708090a0b0c0d0e0f'),
      data: MediaAes.hex('7649abac8119b246cee98e9b12e9197d'),
      pkcs7: false,
    );
    expect(_hex(out), '6bc1bee22e409f96e93d7e117393172a');
  });

  test('NIST SP 800-38A CTR-AES128 (F.5.2)', () {
    final out = MediaAes.decrypt(
      mode: AesMode.ctr,
      key: MediaAes.hex('2b7e151628aed2a6abf7158809cf4f3c'),
      iv: MediaAes.hex('f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff'),
      data: MediaAes.hex('874d6191b620e3261bef6864990db6ce'),
      pkcs7: false,
    );
    expect(_hex(out), '6bc1bee22e409f96e93d7e117393172a');
  });

  test('NIST SP 800-38A ECB-AES192 (F.1.4)', () {
    final out = MediaAes.decrypt(
      mode: AesMode.ecb,
      key: MediaAes.hex('8e73b0f7da0e6452c810f32b809079e562f8ead2522c6b7b'),
      iv: const [],
      data: MediaAes.hex('bd334f1d6e45f25ff712a214571fa5cc'),
      pkcs7: false,
    );
    expect(_hex(out), '6bc1bee22e409f96e93d7e117393172a');
  });

  test('bad key lengths fail clearly', () {
    expect(
      () => MediaAes.decrypt(mode: AesMode.cbc, key: const [1, 2, 3], iv: List.filled(16, 0), data: List.filled(16, 0), pkcs7: true),
      throwsA(isA<AesFailure>()),
    );
  });

  test('the bridge handle answers JSON', () {
    final reply = jsonDecode(MediaAes.handle(jsonEncode({'mode': 'nope'}))) as Map;
    expect(reply.containsKey('error'), isTrue);
  });
}
