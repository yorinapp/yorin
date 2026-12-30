import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

const _channel = MethodChannel('yorin_native_chrome/tab_bar');
const _items = [
  NativeTabBarItem(title: 'Library', symbol: 'books.vertical.fill'),
  NativeTabBarItem(title: 'Settings', symbol: 'gearshape.fill', badge: '2'),
];

Future<void> _fromNative(String method, Object args) => TestDefaultBinaryMessengerBinding
    .instance
    .defaultBinaryMessenger
    .handlePlatformMessage(_channel.name, _channel.codec.encodeMethodCall(MethodCall(method, args)), (_) {});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('unsupported off iOS: no channel calls', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(NativeTabBar.isSupported, isFalse);
    await NativeTabBar.configure(items: _items);
    await NativeTabBar.setHidden(true);
    expect(calls, isEmpty);
  });

  test('configure sends items, tint and brightness on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await NativeTabBar.configure(
      items: _items,
      selectedIndex: 1,
      tint: const Color(0xFF3366FF),
      brightness: Brightness.dark,
    );
    final args = calls.single.arguments as Map;
    expect(calls.single.method, 'configure');
    expect(args['selectedIndex'], 1);
    expect(args['tint'], 0xFF3366FF);
    expect(args['brightness'], 'dark');
    expect((args['items'] as List).last, {
      'title': 'Settings',
      'symbol': 'gearshape.fill',
      'selectedSymbol': null,
      'badge': '2',
    });
  });

  testWidgets('scaffold: native taps reach onSelect and the inset pads MediaQuery', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final taps = <int>[];
    late double padding;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(bottom: 34)),
        child: NativeTabBarScaffold(
          items: _items,
          selectedIndex: 0,
          onSelect: taps.add,
          fallbackBar: const SizedBox(),
          child: Builder(
            builder: (context) {
              padding = MediaQuery.paddingOf(context).bottom;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(calls.first.method, 'configure');
    await _fromNative('onSelect', {'index': 1});
    await _fromNative('onInsets', {'bottom': 83.0});
    await tester.pump();
    expect(taps, [1]);
    expect(padding, 83);
    expect(NativeTabBar.bottomInset.value, 83);
    debugDefaultTargetPlatformOverride = null;
  });
}
