import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The id rule every platform shares for keyed sources (Stremio, Suwayomi, Yorin Server, media and novel sources):
/// the first 8 bytes of `md5(key)` read big-endian, with the sign bit cleared. Returned as an [int] (64-bit on the
/// VM); ids above 2^53 are exact here but must travel as strings in JSON for the web.
int md5SourceId(String key) {
  final digest = md5.convert(utf8.encode(key)).bytes;
  var value = 0;
  for (var i = 0; i < 8; i++) {
    value = (value << 8) | digest[i];
  }
  return value & 0x7fffffffffffffff;
}
