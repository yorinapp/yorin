import 'dart:convert';
import 'dart:typed_data';

/// `__mediaHost.aes`: synchronous AES decryption for media scripts (docs/MEDIA-HOST.md), in plain Dart so it runs the
/// same on every platform. CBC, ECB and CTR (the whole 128-bit counter incremented big-endian, `AES/CTR/NoPadding`),
/// 128/192/256-bit keys, PKCS#7 padding for CBC and ECB unless `padding` says otherwise. A port of MangaKit's
/// `MediaAES` (CommonCrypto).
abstract final class MediaAes {
  /// Handles one bridge request `{op, mode, keyHex, ivHex, dataB64, padding}`: `{"dataB64": …}` or `{"error": …}`.
  static String handle(String requestJson) {
    try {
      final request = jsonDecode(requestJson);
      if (request is! Map) throw const AesFailure('unsupported op');
      if ((request['op'] as String?) != null && request['op'] != 'decrypt') throw const AesFailure('unsupported op');
      final modeName = ((request['mode'] as String?) ?? '').toLowerCase();
      final mode = AesMode.values.where((m) => m.name == modeName).firstOrNull ??
          (throw AesFailure('unsupported mode ${request['mode'] ?? ''}'));
      final List<int> data;
      try {
        data = base64.decode(_cleanBase64((request['dataB64'] as String?) ?? ''));
      } on FormatException {
        throw const AesFailure('dataB64 is not Base64');
      }
      final plain = decrypt(
        mode: mode,
        key: hex((request['keyHex'] as String?) ?? ''),
        iv: hex((request['ivHex'] as String?) ?? ''),
        data: data,
        pkcs7: mode != AesMode.ctr && ((request['padding'] as String?) ?? 'pkcs7') == 'pkcs7',
      );
      return jsonEncode({'dataB64': base64.encode(plain)});
    } on AesFailure catch (e) {
      return jsonEncode({'error': e.message});
    } catch (e) {
      return jsonEncode({'error': '$e'});
    }
  }

  static Uint8List decrypt({
    required AesMode mode,
    required List<int> key,
    required List<int> iv,
    required List<int> data,
    required bool pkcs7,
  }) {
    if (key.length != 16 && key.length != 24 && key.length != 32) {
      throw AesFailure('bad key length ${key.length * 8} bits (AES needs 128, 192 or 256)');
    }
    if (mode != AesMode.ecb && iv.length != 16) throw const AesFailure('the IV must be 16 bytes');
    if (mode != AesMode.ctr && data.length % 16 != 0) throw const AesFailure('data is not a multiple of 16 bytes');
    final cipher = AesCipher(key);
    final out = Uint8List(data.length);
    switch (mode) {
      case AesMode.ecb:
        for (var i = 0; i < data.length; i += 16) {
          out.setRange(i, i + 16, cipher.decryptBlock(data.sublist(i, i + 16)));
        }
      case AesMode.cbc:
        var previous = List<int>.of(iv);
        for (var i = 0; i < data.length; i += 16) {
          final block = data.sublist(i, i + 16);
          final plain = cipher.decryptBlock(block);
          for (var j = 0; j < 16; j++) {
            out[i + j] = plain[j] ^ previous[j];
          }
          previous = block;
        }
      case AesMode.ctr:
        final counter = Uint8List.fromList(iv);
        for (var i = 0; i < data.length; i += 16) {
          final stream = cipher.encryptBlock(counter);
          for (var j = 0; j < 16 && i + j < data.length; j++) {
            out[i + j] = data[i + j] ^ stream[j];
          }
          for (var k = 15; k >= 0; k--) {
            counter[k] = (counter[k] + 1) & 0xff;
            if (counter[k] != 0) break;
          }
        }
    }
    return pkcs7 ? _unpad(out) : out;
  }

  static Uint8List _unpad(Uint8List data) {
    if (data.isEmpty) throw const AesFailure('bad padding');
    final last = data.last;
    if (last < 1 || last > 16 || last > data.length) throw const AesFailure('bad padding');
    for (var i = data.length - last; i < data.length; i++) {
      if (data[i] != last) throw const AesFailure('bad padding');
    }
    return Uint8List.sublistView(data, 0, data.length - last);
  }

  static List<int> hex(String text) {
    if (text.length.isOdd) throw const AesFailure('not a hex string');
    final out = <int>[];
    for (var i = 0; i < text.length; i += 2) {
      final byte = int.tryParse(text.substring(i, i + 2), radix: 16);
      if (byte == null) throw const AesFailure('not a hex string');
      out.add(byte);
    }
    return out;
  }

  /// Base64 with unknown characters ignored (Foundation's `.ignoreUnknownCharacters`), padding restored.
  static String _cleanBase64(String text) {
    var clean = text.replaceAll(RegExp(r'[^A-Za-z0-9+/]'), '');
    while (clean.length % 4 != 0) {
      clean += '=';
    }
    return clean;
  }
}

enum AesMode { cbc, ctr, ecb }

class AesFailure implements Exception {
  const AesFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The AES block cipher (FIPS-197): key expansion plus one-block encryption and decryption.
class AesCipher {
  AesCipher(List<int> key) : _rounds = key.length ~/ 4 + 6, _w = _expand(key);

  final int _rounds;
  final List<int> _w;

  static final Uint8List _sbox = _makeSbox();
  static final Uint8List _inverse = _makeInverse(_sbox);

  Uint8List encryptBlock(List<int> input) {
    final s = Uint8List.fromList(input);
    _addRoundKey(s, 0);
    for (var round = 1; round < _rounds; round++) {
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      _shiftRows(s);
      _mixColumns(s);
      _addRoundKey(s, round);
    }
    for (var i = 0; i < 16; i++) {
      s[i] = _sbox[s[i]];
    }
    _shiftRows(s);
    _addRoundKey(s, _rounds);
    return s;
  }

  Uint8List decryptBlock(List<int> input) {
    final s = Uint8List.fromList(input);
    _addRoundKey(s, _rounds);
    for (var round = _rounds - 1; round >= 1; round--) {
      _invShiftRows(s);
      for (var i = 0; i < 16; i++) {
        s[i] = _inverse[s[i]];
      }
      _addRoundKey(s, round);
      _invMixColumns(s);
    }
    _invShiftRows(s);
    for (var i = 0; i < 16; i++) {
      s[i] = _inverse[s[i]];
    }
    _addRoundKey(s, 0);
    return s;
  }

  void _addRoundKey(Uint8List s, int round) {
    for (var c = 0; c < 4; c++) {
      final word = _w[round * 4 + c];
      s[c * 4] ^= (word >> 24) & 0xff;
      s[c * 4 + 1] ^= (word >> 16) & 0xff;
      s[c * 4 + 2] ^= (word >> 8) & 0xff;
      s[c * 4 + 3] ^= word & 0xff;
    }
  }

  // State layout: s[c * 4 + r] is row r of column c.
  static void _shiftRows(Uint8List s) {
    final t = Uint8List.fromList(s);
    for (var c = 0; c < 4; c++) {
      for (var r = 1; r < 4; r++) {
        s[c * 4 + r] = t[((c + r) % 4) * 4 + r];
      }
    }
  }

  static void _invShiftRows(Uint8List s) {
    final t = Uint8List.fromList(s);
    for (var c = 0; c < 4; c++) {
      for (var r = 1; r < 4; r++) {
        s[((c + r) % 4) * 4 + r] = t[c * 4 + r];
      }
    }
  }

  static void _mixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final a0 = s[c * 4], a1 = s[c * 4 + 1], a2 = s[c * 4 + 2], a3 = s[c * 4 + 3];
      s[c * 4] = _mul(a0, 2) ^ _mul(a1, 3) ^ a2 ^ a3;
      s[c * 4 + 1] = a0 ^ _mul(a1, 2) ^ _mul(a2, 3) ^ a3;
      s[c * 4 + 2] = a0 ^ a1 ^ _mul(a2, 2) ^ _mul(a3, 3);
      s[c * 4 + 3] = _mul(a0, 3) ^ a1 ^ a2 ^ _mul(a3, 2);
    }
  }

  static void _invMixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final a0 = s[c * 4], a1 = s[c * 4 + 1], a2 = s[c * 4 + 2], a3 = s[c * 4 + 3];
      s[c * 4] = _mul(a0, 14) ^ _mul(a1, 11) ^ _mul(a2, 13) ^ _mul(a3, 9);
      s[c * 4 + 1] = _mul(a0, 9) ^ _mul(a1, 14) ^ _mul(a2, 11) ^ _mul(a3, 13);
      s[c * 4 + 2] = _mul(a0, 13) ^ _mul(a1, 9) ^ _mul(a2, 14) ^ _mul(a3, 11);
      s[c * 4 + 3] = _mul(a0, 11) ^ _mul(a1, 13) ^ _mul(a2, 9) ^ _mul(a3, 14);
    }
  }

  /// Multiplication in GF(2^8) with the AES polynomial.
  static int _mul(int a, int b) {
    var result = 0;
    var x = a;
    var y = b;
    while (y > 0) {
      if (y & 1 != 0) result ^= x;
      x = (x << 1) ^ ((x & 0x80) != 0 ? 0x11b : 0);
      y >>= 1;
    }
    return result & 0xff;
  }

  static List<int> _expand(List<int> key) {
    final nk = key.length ~/ 4;
    final rounds = nk + 6;
    final w = List<int>.filled(4 * (rounds + 1), 0);
    for (var i = 0; i < nk; i++) {
      w[i] = (key[4 * i] << 24) | (key[4 * i + 1] << 16) | (key[4 * i + 2] << 8) | key[4 * i + 3];
    }
    var rcon = 1;
    for (var i = nk; i < w.length; i++) {
      var temp = w[i - 1];
      if (i % nk == 0) {
        temp = ((temp << 8) & 0xffffffff) | (temp >> 24);
        temp = _subWord(temp) ^ (rcon << 24);
        rcon = _mul(rcon, 2);
      } else if (nk > 6 && i % nk == 4) {
        temp = _subWord(temp);
      }
      w[i] = (w[i - nk] ^ temp) & 0xffffffff;
    }
    return w;
  }

  static int _subWord(int word) =>
      (_sbox[(word >> 24) & 0xff] << 24) |
      (_sbox[(word >> 16) & 0xff] << 16) |
      (_sbox[(word >> 8) & 0xff] << 8) |
      _sbox[word & 0xff];

  /// The S-box from the multiplicative inverse in GF(2^8) and the affine transform.
  static Uint8List _makeSbox() {
    final box = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      var inverse = 0;
      if (i != 0) {
        for (var j = 1; j < 256; j++) {
          if (_mul(i, j) == 1) {
            inverse = j;
            break;
          }
        }
      }
      var x = inverse;
      var y = inverse;
      for (var k = 0; k < 4; k++) {
        y = ((y << 1) | (y >> 7)) & 0xff;
        x ^= y;
      }
      box[i] = x ^ 0x63;
    }
    return box;
  }

  static Uint8List _makeInverse(Uint8List box) {
    final inverse = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      inverse[box[i]] = i;
    }
    return inverse;
  }
}
