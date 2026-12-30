// The reply bytes from yl_chat_turns as text: UTF-8 with emoji and CJK intact, and a bad byte not losing the rest.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin_llama/yorin_llama.dart';

void main() {
  test('emoji and CJK come through', () {
    const text = 'こんにちは、世界 😀 안녕 Ćao';
    expect(decodeModelUtf8(utf8.encode(text)), text);
  });

  test('a byte that is not UTF-8 becomes U+FFFD and the rest is kept', () {
    final bytes = [...utf8.encode('前'), 0xFF, ...utf8.encode('後 ok')];
    expect(decodeModelUtf8(bytes), '前�後 ok');
  });

  test('without the library, available is false', () {
    expect(YorinLlama.available, isFalse);
  });
}
