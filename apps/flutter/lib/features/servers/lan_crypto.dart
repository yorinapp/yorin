/// Small crypto the LAN features need and `package:crypto` lacks, in pure Dart: MD4 (NTLM's password hash) and
/// AES-256-GCM (the "Send to TV" payload seal, `TVTransferCrypto`). Neither is for anything but those two protocols.
library;

import 'dart:typed_data';

/// MD4 (RFC 1320) of [data].
Uint8List md4(List<int> data) {
  const mask = 0xFFFFFFFF;
  int rol(int x, int n) => ((x << n) | (x >> (32 - n))) & mask;
  final length = data.length;
  final padded = Uint8List(((length + 8) ~/ 64 + 1) * 64)..setRange(0, length, data);
  padded[length] = 0x80;
  final view = ByteData.sublistView(padded);
  view.setUint32(padded.length - 8, (length * 8) & mask, Endian.little);
  view.setUint32(padded.length - 4, (length * 8) >> 32, Endian.little);
  var a = 0x67452301, b = 0xefcdab89, c = 0x98badcfe, d = 0x10325476;
  final x = List<int>.filled(16, 0);
  for (var offset = 0; offset < padded.length; offset += 64) {
    for (var i = 0; i < 16; i++) {
      x[i] = view.getUint32(offset + i * 4, Endian.little);
    }
    final aa = a, bb = b, cc = c, dd = d;
    int f(int x, int y, int z) => (x & y) | (~x & mask & z);
    int g(int x, int y, int z) => (x & y) | (x & z) | (y & z);
    int h(int x, int y, int z) => x ^ y ^ z;
    for (final i in [0, 4, 8, 12]) {
      a = rol((a + f(b, c, d) + x[i]) & mask, 3);
      d = rol((d + f(a, b, c) + x[i + 1]) & mask, 7);
      c = rol((c + f(d, a, b) + x[i + 2]) & mask, 11);
      b = rol((b + f(c, d, a) + x[i + 3]) & mask, 19);
    }
    for (final i in [0, 1, 2, 3]) {
      a = rol((a + g(b, c, d) + x[i] + 0x5a827999) & mask, 3);
      d = rol((d + g(a, b, c) + x[i + 4] + 0x5a827999) & mask, 5);
      c = rol((c + g(d, a, b) + x[i + 8] + 0x5a827999) & mask, 9);
      b = rol((b + g(c, d, a) + x[i + 12] + 0x5a827999) & mask, 13);
    }
    for (final i in [0, 2, 1, 3]) {
      a = rol((a + h(b, c, d) + x[i] + 0x6ed9eba1) & mask, 3);
      d = rol((d + h(a, b, c) + x[i + 8] + 0x6ed9eba1) & mask, 9);
      c = rol((c + h(d, a, b) + x[i + 4] + 0x6ed9eba1) & mask, 11);
      b = rol((b + h(c, d, a) + x[i + 12] + 0x6ed9eba1) & mask, 15);
    }
    a = (a + aa) & mask;
    b = (b + bb) & mask;
    c = (c + cc) & mask;
    d = (d + dd) & mask;
  }
  final out = ByteData(16)
    ..setUint32(0, a, Endian.little)
    ..setUint32(4, b, Endian.little)
    ..setUint32(8, c, Endian.little)
    ..setUint32(12, d, Endian.little);
  return out.buffer.asUint8List();
}

/// AES-256 block encryption (encrypt only: GCM never decrypts a block).
class Aes256 {
  Aes256(List<int> key) {
    if (key.length != 32) throw ArgumentError('AES-256 needs a 32-byte key');
    _expand(key);
  }

  static final List<int> _sbox = _buildSbox();
  final List<int> _round = List<int>.filled(240, 0);

  static List<int> _buildSbox() {
    final box = List<int>.filled(256, 0);
    var p = 1, q = 1;
    do {
      p = p ^ ((p << 1) & 0xFF) ^ ((p & 0x80) != 0 ? 0x1B : 0);
      q ^= q << 1;
      q ^= q << 2;
      q ^= q << 4;
      q &= 0xFF;
      if ((q & 0x80) != 0) q ^= 0x09;
      final x = q ^ _rotl8(q, 1) ^ _rotl8(q, 2) ^ _rotl8(q, 3) ^ _rotl8(q, 4);
      box[p] = (x ^ 0x63) & 0xFF;
    } while (p != 1);
    box[0] = 0x63;
    return box;
  }

  static int _rotl8(int x, int n) => ((x << n) | (x >> (8 - n))) & 0xFF;

  void _expand(List<int> key) {
    for (var i = 0; i < 32; i++) {
      _round[i] = key[i];
    }
    var rcon = 1;
    for (var i = 8; i < 60; i++) {
      var t0 = _round[(i - 1) * 4], t1 = _round[(i - 1) * 4 + 1], t2 = _round[(i - 1) * 4 + 2], t3 = _round[(i - 1) * 4 + 3];
      if (i % 8 == 0) {
        final n0 = _sbox[t1] ^ rcon, n1 = _sbox[t2], n2 = _sbox[t3], n3 = _sbox[t0];
        t0 = n0;
        t1 = n1;
        t2 = n2;
        t3 = n3;
        rcon = ((rcon << 1) ^ ((rcon & 0x80) != 0 ? 0x1B : 0)) & 0xFF;
      } else if (i % 8 == 4) {
        t0 = _sbox[t0];
        t1 = _sbox[t1];
        t2 = _sbox[t2];
        t3 = _sbox[t3];
      }
      _round[i * 4] = _round[(i - 8) * 4] ^ t0;
      _round[i * 4 + 1] = _round[(i - 8) * 4 + 1] ^ t1;
      _round[i * 4 + 2] = _round[(i - 8) * 4 + 2] ^ t2;
      _round[i * 4 + 3] = _round[(i - 8) * 4 + 3] ^ t3;
    }
  }

  static int _xtime(int x) => ((x << 1) ^ ((x & 0x80) != 0 ? 0x1B : 0)) & 0xFF;

  /// Encrypts one 16-byte block from [input] into [out].
  void encryptBlock(Uint8List input, Uint8List out) {
    final s = List<int>.filled(16, 0);
    for (var i = 0; i < 16; i++) {
      s[i] = input[i] ^ _round[i];
    }
    final t = List<int>.filled(16, 0);
    for (var round = 1; round <= 14; round++) {
      // SubBytes + ShiftRows.
      for (var c = 0; c < 4; c++) {
        for (var r = 0; r < 4; r++) {
          t[c * 4 + r] = _sbox[s[((c + r) % 4) * 4 + r]];
        }
      }
      if (round < 14) {
        for (var c = 0; c < 4; c++) {
          final a0 = t[c * 4], a1 = t[c * 4 + 1], a2 = t[c * 4 + 2], a3 = t[c * 4 + 3];
          final all = a0 ^ a1 ^ a2 ^ a3;
          s[c * 4] = a0 ^ all ^ _xtime(a0 ^ a1);
          s[c * 4 + 1] = a1 ^ all ^ _xtime(a1 ^ a2);
          s[c * 4 + 2] = a2 ^ all ^ _xtime(a2 ^ a3);
          s[c * 4 + 3] = a3 ^ all ^ _xtime(a3 ^ a0);
        }
      } else {
        for (var i = 0; i < 16; i++) {
          s[i] = t[i];
        }
      }
      for (var i = 0; i < 16; i++) {
        s[i] ^= _round[round * 16 + i];
      }
    }
    for (var i = 0; i < 16; i++) {
      out[i] = s[i];
    }
  }
}

/// AES-256-GCM with a 12-byte nonce and a 16-byte tag (the shape CryptoKit's `AES.GCM` and Android's
/// `AES/GCM/NoPadding` use).
class AesGcm {
  AesGcm(List<int> key) : _aes = Aes256(key) {
    final zero = Uint8List(16);
    final h = Uint8List(16);
    _aes.encryptBlock(zero, h);
    _buildTable(h);
  }

  final Aes256 _aes;
  // 4-bit Shoup table: 16 entries of (hi, lo) 64-bit halves.
  final List<int> _hi = List<int>.filled(16, 0);
  final List<int> _lo = List<int>.filled(16, 0);

  static const _r = 0xe100000000000000;

  void _buildTable(Uint8List h) {
    final bd = ByteData.sublistView(h);
    var vh = bd.getUint64(0), vl = bd.getUint64(8);
    _hi[0] = 0;
    _lo[0] = 0;
    for (final i in [8, 4, 2, 1]) {
      _hi[i] = vh;
      _lo[i] = vl;
      final carry = vl & 1;
      vl = (vl >>> 1) | (vh << 63);
      vh = vh >>> 1;
      if (carry != 0) vh ^= _r;
    }
    for (final i in [2, 4, 8]) {
      for (var j = 1; j < i; j++) {
        _hi[i + j] = _hi[i] ^ _hi[j];
        _lo[i + j] = _lo[i] ^ _lo[j];
      }
    }
  }

  static const _last4 = [0x0000, 0x1c20, 0x3840, 0x2460, 0x7080, 0x6ca0, 0x48c0, 0x54e0, 0xe100, 0xfd20, 0xd940, 0xc560, 0x9180, 0x8da0, 0xa9c0, 0xb5e0];

  /// `x * H` in GF(2^128); [x] is replaced.
  void _mul(Uint8List x) {
    var zh = _hi[x[15] & 0xF], zl = _lo[x[15] & 0xF];
    for (var i = 15; i >= 0; i--) {
      if (i != 15) {
        final rem = zl & 0xF;
        zl = (zl >>> 4) | (zh << 60);
        zh = (zh >>> 4) ^ (_last4[rem] << 48);
        zh ^= _hi[x[i] & 0xF];
        zl ^= _lo[x[i] & 0xF];
      }
      final rem = zl & 0xF;
      zl = (zl >>> 4) | (zh << 60);
      zh = (zh >>> 4) ^ (_last4[rem] << 48);
      zh ^= _hi[x[i] >> 4];
      zl ^= _lo[x[i] >> 4];
    }
    ByteData.sublistView(x)
      ..setUint64(0, zh)
      ..setUint64(8, zl);
  }

  void _ghash(Uint8List state, List<int> data) {
    final block = Uint8List(16);
    for (var offset = 0; offset < data.length; offset += 16) {
      final n = data.length - offset < 16 ? data.length - offset : 16;
      block.fillRange(0, 16, 0);
      block.setRange(0, n, data, offset);
      for (var i = 0; i < 16; i++) {
        state[i] ^= block[i];
      }
      _mul(state);
    }
  }

  Uint8List _ctr(Uint8List counter0, List<int> input) {
    final out = Uint8List(input.length);
    final counter = Uint8List.fromList(counter0);
    final stream = Uint8List(16);
    for (var offset = 0; offset < input.length; offset += 16) {
      for (var i = 15; i >= 12; i--) {
        counter[i] = (counter[i] + 1) & 0xFF;
        if (counter[i] != 0) break;
      }
      _aes.encryptBlock(counter, stream);
      final n = input.length - offset < 16 ? input.length - offset : 16;
      for (var i = 0; i < n; i++) {
        out[offset + i] = input[offset + i] ^ stream[i];
      }
    }
    return out;
  }

  Uint8List _tag(Uint8List j0, List<int> aad, List<int> cipher) {
    final state = Uint8List(16);
    _ghash(state, aad);
    _ghash(state, cipher);
    final lengths = ByteData(16)
      ..setUint64(0, aad.length * 8)
      ..setUint64(8, cipher.length * 8);
    _ghash(state, lengths.buffer.asUint8List());
    final mask = Uint8List(16);
    _aes.encryptBlock(j0, mask);
    for (var i = 0; i < 16; i++) {
      state[i] ^= mask[i];
    }
    return state;
  }

  /// `ciphertext || tag`.
  Uint8List seal(List<int> plain, {required List<int> nonce, List<int> aad = const []}) {
    if (nonce.length != 12) throw ArgumentError('GCM nonce is 12 bytes');
    final j0 = Uint8List(16)
      ..setRange(0, 12, nonce)
      ..[15] = 1;
    final cipher = _ctr(j0, plain);
    final tag = _tag(j0, aad, cipher);
    return Uint8List(cipher.length + 16)
      ..setRange(0, cipher.length, cipher)
      ..setRange(cipher.length, cipher.length + 16, tag);
  }

  /// The plain text, or null when the tag doesn't match.
  Uint8List? open(List<int> sealed, {required List<int> nonce, List<int> aad = const []}) {
    if (sealed.length < 16) return null;
    final cipher = sealed.sublist(0, sealed.length - 16);
    final j0 = Uint8List(16)
      ..setRange(0, 12, nonce)
      ..[15] = 1;
    final tag = _tag(j0, aad, cipher);
    var diff = 0;
    for (var i = 0; i < 16; i++) {
      diff |= tag[i] ^ sealed[sealed.length - 16 + i];
    }
    return diff == 0 ? _ctr(j0, cipher) : null;
  }
}
