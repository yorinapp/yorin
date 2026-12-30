import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/features/tv/tv_search_page.dart';
import 'package:yorin/features/tv/tv_voice.dart';

Future<void> pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CupertinoApp(
      home: TvShortcuts(child: TvAccent(color: const Color(0xFFFFC27A), child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

FocusNode? primary() => FocusManager.instance.primaryFocus;

void main() {
  testWidgets('the mic sits right of the field, takes Right from it and sends what was heard to the search', (tester) async {
    final changed = <String>[];
    final submitted = <String>[];
    await pump(
      tester,
      Column(
        children: [
          TvSearchField(
            text: '',
            onChanged: changed.add,
            onSubmitted: submitted.add,
            voice: true,
            onListen: () async => 'frieren',
          ),
          const Focus(child: Text('below')),
        ],
      ),
    );
    final mic = find.bySemanticsLabel('Search by voice');
    expect(mic, findsOneWidget);

    // The field's shell has focus first; Right goes to the mic.
    FocusScope.of(tester.element(find.text('Search'))).nextFocus();
    await tester.pumpAndSettle();
    expect(primary()?.debugLabel, 'TvSearch shell');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(primary()?.debugLabel, 'TvSearch mic');

    // OK opens the recogniser; the phrase is typed and submitted, and focus moves on.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(changed, ['frieren']);
    expect(submitted, ['frieren']);

    // Left goes back to the field.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(primary()?.debugLabel, 'TvSearch shell');
  });

  testWidgets('a cancelled recogniser changes nothing, and no recogniser shows no mic', (tester) async {
    final changed = <String>[];
    await pump(
      tester,
      TvSearchField(text: '', onChanged: changed.add, onSubmitted: changed.add, voice: true, onListen: () async => null),
    );
    FocusScope.of(tester.element(find.text('Search'))).nextFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(changed, isEmpty);

    await pump(tester, TvSearchField(text: '', onChanged: (_) {}, onSubmitted: (_) {}));
    expect(find.bySemanticsLabel('Search by voice'), findsNothing);
  });

  test('the channel answers the recogniser, and its absence reads as none', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('test/voice');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'voiceSearchAvailable' ? true : '  hello ');
    expect(await detectVoiceSearch(channel: channel, platform: TargetPlatform.android), isTrue);
    expect(await detectVoiceSearch(channel: channel, platform: TargetPlatform.iOS), isFalse);
    expect(await listenForVoice(channel: channel), 'hello');
    messenger.setMockMethodCallHandler(channel, null);
    expect(await detectVoiceSearch(channel: channel, platform: TargetPlatform.android), isFalse);
    expect(await listenForVoice(channel: channel), isNull);
  });
}
