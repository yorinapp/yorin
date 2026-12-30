import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

const _channel = MethodChannel('yorin_native_chrome/menu');

Future<void> _fromNative(String method, Object args) => TestDefaultBinaryMessengerBinding
    .instance
    .defaultBinaryMessenger
    .handlePlatformMessage(_channel.name, _channel.codec.encodeMethodCall(MethodCall(method, args)), (_) {});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  var answer = true;

  setUp(() {
    calls.clear();
    answer = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return answer;
    });
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('off iOS nothing is sent and show answers false', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final shown = await NativeMenu.show(anchor: Rect.zero, items: [NativeMenuAction(title: 'A', onSelected: () {})]);
    expect(shown, isFalse);
    expect(calls, isEmpty);
  });

  test('encodes rows, sections and submenus; a pick runs its callback; dismissal completes', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final picked = <String>[];
    final future = NativeMenu.show(
      anchor: const Rect.fromLTWH(16, 62, 120, 44),
      items: [
        NativeMenuAction(title: 'Manga', symbol: 'book.fill', checked: true, onSelected: () => picked.add('manga')),
        NativeMenuSection(title: 'Sort', children: [
          NativeMenuAction(title: 'Title', subtitle: 'A to Z', onSelected: () => picked.add('title')),
          NativeMenuAction(title: 'Remove', destructive: true, disabled: true, onSelected: () => picked.add('remove')),
        ]),
        NativeSubmenu(title: 'More', symbol: 'ellipsis', children: [NativeMenuAction(title: 'Deep', onSelected: () => picked.add('deep'))]),
      ],
    );
    await Future<void>.delayed(Duration.zero);
    final args = calls.single.arguments as Map;
    expect(calls.single.method, 'show');
    expect(args['anchor'], {'x': 16.0, 'y': 62.0, 'width': 120.0, 'height': 44.0});
    final items = args['items'] as List;
    expect(items[0], {
      'type': 'action',
      'id': '0',
      'title': 'Manga',
      'subtitle': null,
      'symbol': 'book.fill',
      'checked': true,
      'destructive': false,
      'disabled': false,
    });
    expect((items[1] as Map)['type'], 'section');
    expect((items[1] as Map)['title'], 'Sort');
    expect(((items[1] as Map)['children'] as List)[1]['destructive'], isTrue);
    expect((items[2] as Map)['type'], 'submenu');
    final deepId = (((items[2] as Map)['children'] as List).single as Map)['id'];

    var done = false;
    future.then((_) => done = true);
    await _fromNative('onAction', {'token': args['token'], 'id': deepId});
    expect(picked, ['deep']);
    expect(done, isFalse);
    await _fromNative('onDismiss', {'token': args['token']});
    expect(await future, isTrue);
  });

  test('a menu the platform cannot show answers false at once', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    answer = false;
    final shown = await NativeMenu.showContextMenu(
      anchor: const Rect.fromLTWH(0, 0, 100, 150),
      items: [NativeMenuAction(title: 'A', onSelected: () {})],
      preview: Uint8List(4),
    );
    expect(shown, isFalse);
    expect(calls.single.method, 'showContextMenu');
    expect((calls.single.arguments as Map)['cornerRadius'], 12);
  });

  testWidgets('a cover hides the fallback bar and drops its inset', (tester) async {
    double? bottom;
    Widget app({required bool covered}) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800), viewPadding: EdgeInsets.only(bottom: 34), padding: EdgeInsets.only(bottom: 34)),
            child: NativeTabBarScaffold(
              items: const [NativeTabBarItem(title: 'A', symbol: 'a')],
              selectedIndex: 0,
              onSelect: (_) {},
              fallbackInset: (padding) => 62 + padding.bottom - 12,
              fallbackBar: const SizedBox(height: 62, key: Key('bar')),
              child: Stack(children: [
                Builder(builder: (context) {
                  bottom = MediaQuery.paddingOf(context).bottom;
                  return const SizedBox.expand();
                }),
                if (covered) const NativeTabBarCover(child: SizedBox()),
              ]),
            ),
          ),
        );
    await tester.pumpWidget(app(covered: false));
    expect(bottom, 84);
    await tester.pumpWidget(app(covered: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(bottom, 34);
    expect(NativeTabBar.covers.value, 1);
    await tester.pumpWidget(app(covered: false));
    await tester.pump();
    expect(NativeTabBar.covers.value, 0);
    expect(bottom, 84);
  });
}
