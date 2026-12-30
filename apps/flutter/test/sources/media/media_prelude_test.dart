import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/media/media_prelude.dart';

void main() {
  final copy = File('lib/sources/media/resources/media-prelude.js');
  final pin = File('lib/sources/media/resources/media-prelude.sha256');

  test('the bundled prelude matches its pin', () {
    expect(MediaPrelude.sha256Hex(copy.readAsBytesSync()), pin.readAsStringSync().trim().split(RegExp(r'\s+')).first);
  });

  test('the bundled prelude is the iOS copy', () {
    final ios = File('../ios/Packages/MangaKit/Sources/MediaRuntime/Resources/media-prelude.js');
    if (!ios.existsSync()) return markTestSkipped('iOS tree not present');
    expect(copy.readAsBytesSync(), ios.readAsBytesSync());
  });
}
