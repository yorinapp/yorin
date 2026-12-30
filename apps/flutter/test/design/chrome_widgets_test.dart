import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/bottom_inset.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/design/widgets/sf_symbols.dart';
import 'package:yorin/design/widgets/yorin_menu.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

Widget _app(Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return YorinTheme(
    palette: palette,
    dark: false,
    child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
  );
}

void main() {
  test('menu entries become native rows and inline sections', () {
    final items = nativeMenuItems([
      YorinMenuAction(label: 'Manga', icon: CupertinoIcons.book_fill, selected: true, onTap: () {}),
      YorinMenuAction(label: 'Anime', icon: CupertinoIcons.play_rectangle_fill, onTap: () {}),
      const YorinMenuDivider(),
      YorinMenuAction(label: 'Manage modes…', icon: CupertinoIcons.slider_horizontal_3, onTap: () {}),
    ]);
    expect(items, hasLength(2));
    final first = (items.first as NativeMenuSection).children;
    expect((first.first as NativeMenuAction).checked, isTrue);
    // A checked row keeps its icon beside the check (a SwiftUI `Picker` of `Label`s).
    expect((first.first as NativeMenuAction).symbol, 'book.fill');
    expect((first.last as NativeMenuAction).symbol, 'play.rectangle.fill');
    expect(((items.last as NativeMenuSection).children.single as NativeMenuAction).symbol, 'slider.horizontal.3');
    // A flat menu stays flat.
    expect(nativeMenuItems([YorinMenuAction(label: 'A', onTap: () {})]).single, isA<NativeMenuAction>());
  });

  test('CupertinoIcons map to SF Symbols', () {
    expect(sfSymbolFor(CupertinoIcons.heart_slash), 'heart.slash');
    expect(sfSymbolFor(CupertinoIcons.share), 'square.and.arrow.up');
    expect(sfSymbolFor(CupertinoIcons.arrow_2_circlepath), 'arrow.2.circlepath');
    expect(sfSymbolFor(null), isNull);
  });

  testWidgets('a menu button opens the Flutter menu off iOS; a row runs its action and closes it', (tester) async {
    var picked = '';
    await tester.pumpWidget(_app(CupertinoPageScaffold(
      child: Center(
        child: YorinMenuButton(
          entries: () => [
            YorinMenuAction(label: 'Title', selected: true, onTap: () => picked = 'title'),
            const YorinMenuHeader('Sort by'),
            YorinMenuAction(label: 'Unread', trailing: 'Most first', onTap: () => picked = 'unread'),
            YorinSubmenu(label: 'More', entries: [YorinMenuAction(label: 'Deep', onTap: () => picked = 'deep')]),
          ],
          child: const Text('Open'),
        ),
      ),
    )));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sort by'), findsOneWidget);
    expect(find.text('Most first'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.checkmark), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pump();
    expect(find.text('Deep'), findsOneWidget);
    await tester.tap(find.text('Deep'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(picked, 'deep');
    expect(find.text('Deep'), findsNothing);
  });

  testWidgets('a picker menu completes with the pick, or null when dismissed', (tester) async {
    late BuildContext anchor;
    await tester.pumpWidget(_app(CupertinoPageScaffold(
      child: Center(child: Builder(builder: (context) {
        anchor = context;
        return const SizedBox(width: 100, height: 44);
      })),
    )));
    final first = showYorinPicker<int>(anchor, options: [1, 2, 3], titleOf: (i) => 'Option $i', current: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Option 3'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(await first, 3);
    final second = showYorinPicker<int>(anchor, options: [1, 2], titleOf: (i) => 'Option $i');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(await second, isNull);
  });

  testWidgets('a long press opens the context menu with the lifted preview', (tester) async {
    var tapped = 0;
    var removed = false;
    await tester.pumpWidget(_app(CupertinoPageScaffold(
      child: Center(
        child: YorinContextMenu(
          onTap: () => tapped++,
          entries: () => [YorinMenuAction(label: 'Remove', destructive: true, onTap: () => removed = true)],
          child: const SizedBox(width: 120, height: 180, child: Text('Cover')),
        ),
      ),
    )));
    await tester.tap(find.text('Cover'));
    expect(tapped, 1);
    await tester.longPress(find.text('Cover'));
    await tester.pump(const Duration(milliseconds: 300));
    // The original stays (hidden) and the lifted copy shows over the dimmed page.
    expect(find.text('Cover'), findsNWidgets(2));
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(removed, isTrue);
    expect(find.text('Cover'), findsOneWidget);
  });

  testWidgets('the glass tab bar reports its inset and selects tabs', (tester) async {
    var selected = 0;
    expect(GlassTabBar.insetFor(const EdgeInsets.only(bottom: 34)), 84);
    expect(GlassTabBar.insetFor(EdgeInsets.zero), 70);
    await tester.pumpWidget(_app(CupertinoPageScaffold(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GlassTabBar(
          currentIndex: 0,
          onTap: (i) => selected = i,
          items: const [
            GlassTabBarItem(icon: CupertinoIcons.book, label: 'Library'),
            GlassTabBarItem(icon: CupertinoIcons.gear_alt, label: 'Settings'),
          ],
        ),
      ),
    )));
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.text('Settings'));
    expect(selected, 1);
    // `UITabBar` plays no haptic on a tap.
    expect(haptics, isEmpty);
  });

  testWidgets('a pushed page gets the glass back button; content sits below the bar', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(Navigator(
      key: key,
      onGenerateInitialRoutes: (_, _) => [
        CupertinoPageRoute<void>(builder: (_) => const CupertinoPageScaffold(child: SizedBox())),
        CupertinoPageRoute<void>(
          builder: (_) => CupertinoPageScaffold(
            navigationBar: YorinNavigationBar(middle: const Text('Sources'), trailing: CupertinoButton(onPressed: () {}, child: const Icon(CupertinoIcons.add))),
            child: ListView(children: const [Text('First row')]),
          ),
        ),
      ],
    )));
    await tester.pump();
    expect(find.byType(GlassBackButton), findsOneWidget);
    expect(tester.getTopLeft(find.text('First row')).dy, greaterThanOrEqualTo(NavBarMetrics.height));
    await tester.tap(find.byType(GlassBackButton));
    await tester.pumpAndSettle();
    expect(find.text('Sources'), findsNothing);
  });

  testWidgets('bottom inset helpers add MediaQuery padding', (tester) async {
    late EdgeInsets padded;
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(padding: EdgeInsets.only(bottom: 84)),
      child: Builder(builder: (context) {
        padded = const EdgeInsets.only(bottom: 24).plusBottomInset(context);
        return const SizedBox();
      }),
    ));
    expect(padded.bottom, 108);
  });
}
