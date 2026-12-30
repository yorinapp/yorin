import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/http_models.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_other_titles.dart';

YorinServerExtension ext(String name, {bool installed = true, bool? use}) => YorinServerExtension(
  internalName: name,
  name: name,
  version: '1',
  installedVersion: installed ? '1' : null,
  useForOtherTitles: use,
);

class _Http implements YorinServerHttp {
  _Http(this.answers);
  final Map<String, Answer> answers;
  final sent = <SourceHttpRequest>[];

  @override
  Future<Answer> send(SourceHttpRequest request) async {
    sent.add(request);
    for (final entry in answers.entries) {
      if (request.url.path.endsWith(entry.key)) return entry.value;
    }
    return const Answer(404, '');
  }
}

void main() {
  final urls = ServerUrls(baseUrl: 'http://10.0.0.5:7000', token: 'tok');

  group('rules (iOS YorinServerOtherTitlesTests)', () {
    test('hidden without the field', () {
      expect(YorinServerOtherTitles.isAvailable([ext('A'), ext('B', installed: false, use: true)]), isFalse);
      expect(YorinServerOtherTitles.isAvailable([ext('A'), ext('B', use: false)]), isTrue);
      expect(YorinServerOtherTitles.isAvailable(const []), isFalse);
    });

    test('the main switch follows every extension', () {
      final mixed = [ext('A', use: true), ext('B', use: false), ext('C', installed: false)];
      expect(YorinServerOtherTitles.allOn(mixed), isFalse);
      expect(YorinServerOtherTitles.toChange(mixed, to: true).map((e) => e.internalName), ['B']);
      expect(YorinServerOtherTitles.toChange(mixed, to: false).map((e) => e.internalName), ['A']);
      final on = [ext('A', use: true), ext('B', use: true)];
      expect(YorinServerOtherTitles.allOn(on), isTrue);
      expect(YorinServerOtherTitles.toChange(on, to: true), isEmpty);
      expect(YorinServerOtherTitles.allOn(const []), isFalse);
    });

    test('reads the engine answer', () {
      final settings = YorinServerOtherTitles.settings({'internalName': 'A', 'useForOtherTitles': false, 'useForOtherTitlesDefault': true});
      expect(settings?.useForOtherTitles, isFalse);
      expect(settings?.useForOtherTitlesDefault, isTrue);
      expect(YorinServerOtherTitles.settings({'internalName': 'A'}), isNull);
    });

    test('entries round trip with and without the field', () {
      expect(YorinServerExtension.fromJson(jsonDecode('{"internalName":"A","name":"A","version":"1"}'))?.useForOtherTitles, isNull);
      final entry = ext('A', use: false);
      expect(YorinServerExtension.fromJson(jsonDecode(jsonEncode(entry.toJson()))), entry);
      expect(entry.withUseForOtherTitles(true).useForOtherTitles, isTrue);
    });
  });

  group('client', () {
    test('posts the setting and reads the answer; an old engine answers an error', () async {
      final http = _Http({
        '/extensions/ExampleProvider/settings': const Answer(
          200,
          '{"internalName":"ExampleProvider","useForOtherTitles":false,"useForOtherTitlesDefault":true}',
        ),
      });
      final settings = await YorinServerClient(http: http).setUseForOtherTitles(urls, 'ExampleProvider', false);
      expect(settings.useForOtherTitles, isFalse);
      expect(settings.useForOtherTitlesDefault, isTrue);
      final request = http.sent.single;
      expect(request.method, 'POST');
      expect(utf8.decode(request.body!), '{"useForOtherTitles":false}');
      await expectLater(
        YorinServerClient(http: _Http(const {})).setUseForOtherTitles(urls, 'X', true),
        throwsA(isA<YorinServerException>()),
      );
    });

    test('add-ons and repository entries carry the setting', () async {
      final http = _Http({
        '/addons': const Answer(200, '[{"internalName":"A","name":"A","useForOtherTitles":true},{"internalName":"B","name":"B"}]'),
        '/repos': const Answer(
          200,
          '[{"url":"https://cs.example.org/r.json","name":"R","extensions":[{"internalName":"A","version":1,"installedVersion":1,"useForOtherTitles":false}]}]',
        ),
      });
      final client = YorinServerClient(http: http);
      expect([for (final a in await client.addons(urls)) a.useForOtherTitles], [true, null]);
      expect((await client.repos(urls)).first.extensions.first.useForOtherTitles, isFalse);
    });
  });
}
