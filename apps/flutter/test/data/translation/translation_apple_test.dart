import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/translation_apple.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/domain/translation/llm.dart';

class _Apple implements AppleOnDevice {
  _Apple({this.intelligence = AppleStatus.ready, this.reply = ''});
  final AppleStatus intelligence;
  String reply;
  String? system, user;
  (String, String)? pair;

  @override
  Future<AppleStatus> intelligenceStatus() async => intelligence;
  @override
  Future<AppleStatus> translationStatus(String source, String target) async => AppleStatus.ready;
  @override
  Future<List<String>> translate(List<String> texts, String source, String target) async {
    pair = (source, target);
    return [for (final t in texts) '[$target] $t'];
  }

  @override
  Future<String> respond(String system, String user) async {
    this.system = system;
    this.user = user;
    return reply;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const kind = TranslationContentKind.subtitles;

  test('Apple Translation passes the texts and languages through', () async {
    final apple = _Apple();
    final out = await AppleTranslationEngine(apple).translate(
      const TranslationRequest(texts: ['a', 'b'], source: 'auto', target: 'es', kind: kind),
    );
    expect(out, ['[es] a', '[es] b']);
    expect(apple.pair, ('auto', 'es'));
  });

  test('Apple Intelligence uses the shared prompt and parses the reply', () async {
    final apple = _Apple(reply: '{"t":[{"id":1,"text":"hola"}]}');
    final engine = AppleIntelligenceEngine(apple);
    await engine.prepare('en', 'es');
    final out = await engine.translate(const TranslationRequest(texts: ['hello'], source: 'en', target: 'es', kind: kind));
    expect(out, ['hola']);
    expect(apple.system, translationSystemPrompt(kind, 'en', 'es'));
    expect(apple.user, translationUserMessage(['hello'], const []));
    expect(engine.model, appleIntelligenceModel);
  });

  test('Apple Intelligence refuses when the model is not ready', () async {
    final engine = AppleIntelligenceEngine(_Apple(intelligence: AppleStatus.needsIOS26));
    await expectLater(engine.prepare('en', 'es'), throwsA(isA<TranslationException>()));
  });

  test('the channel maps the Swift status and reason', () async {
    const ch = MethodChannel('test/apple');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      final args = call.arguments as Map;
      if (args['kind'] == 'intelligence') return {'status': 'unavailable', 'reason': 'appleIntelligenceNotEnabled'};
      return {'status': 'needsDownload'};
    });
    final apple = ChannelAppleOnDevice(ch);
    expect(await apple.intelligenceStatus(), AppleStatus.appleIntelligenceNotEnabled);
    expect(await apple.translationStatus('sr-Latn', 'en'), AppleStatus.needsDownload);
    expect(AppleStatus.needsDownload.usable, isTrue);
    expect(AppleStatus.needsIOS18.usable, isFalse);
  });
}
