import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/manga_ocr_vision.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads the native lines and passes the language and quality', () async {
    const ch = MethodChannel('test/vision');
    Map<Object?, Object?>? seen;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      seen = call.arguments as Map<Object?, Object?>;
      return {
        'width': 800,
        'height': 1200,
        'lines': [
          [0.1, 0.2, 0.3, 0.05, 'こんにちは', 0.9],
          [0.5, 0.5, 0.1, 0.1, '  ', 1.0],
        ],
      };
    });
    final r = await VisionMangaOcr(ch).recognize(Uint8List(3), source: 'ja', fast: true);
    expect(seen!['source'], 'ja');
    expect(seen!['quality'], 'fast');
    expect(r.width, 800);
    expect(r.lines, hasLength(1));
    expect(r.lines.single.text, 'こんにちは');
    expect(r.lines.single.confidence, 0.9);
  });
}
