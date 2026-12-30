// The Flutter pull-down menu (the copy of iOS 26's `UIMenu` drawn on Android and everywhere UIKit is not): glass in
// the app's theme, the iOS menu's metrics, the scale-and-fade from the anchor. Run with MENU_SHOTS=<folder> to also
// write PNGs of the open mode menu on Android (light, dark and a themed palette) for comparison with
// `design-reference/ios/mode-switch-*.png`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/yorin_menu.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import '../parity/parity_harness.dart' show loadParityFonts;

final _boundary = GlobalKey();

/// A Library-like page: the themed background, a mode chip at the top leading corner and coloured "covers" under
/// it, so the glass has something to blur.
Widget _page(AppTheme theme, {required bool dark, required List<YorinMenuEntry> Function() entries}) {
  final palette = theme.palette(dark: dark);
  const covers = [Color(0xFFE0A050), Color(0xFF9C5A2E), Color(0xFFB8B848), Color(0xFF6FB850), Color(0xFF4F7BD8), Color(0xFFD85FA8)];
  return RepaintBoundary(
    key: _boundary,
    child: YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoApp(
        debugShowCheckedModeBanner: false,
        theme: cupertinoTheme(palette, dark: dark),
        home: CupertinoPageScaffold(
          child: Stack(
            children: [
              Positioned(
                left: 16,
                right: 16,
                top: 170,
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [for (final c in covers) Container(width: 112, height: 160, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)))],
                ),
              ),
              Positioned(
                left: 16,
                top: 72,
                child: YorinMenuButton(
                  entries: entries,
                  child: LiquidGlass(
                    key: const ValueKey('chip'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      child: Text('Manga', style: TextStyle(color: palette.onSurface, fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

List<YorinMenuEntry> _modes() => [
      YorinMenuAction(label: 'Manga', icon: CupertinoIcons.checkmark, onTap: () {}),
      YorinMenuAction(label: 'Anime', icon: CupertinoIcons.play_rectangle_fill, onTap: () {}),
      YorinMenuAction(label: 'Movies & TV', icon: CupertinoIcons.film_fill, onTap: () {}),
      YorinMenuAction(label: 'Books', icon: CupertinoIcons.book_solid, onTap: () {}),
      const YorinMenuDivider(),
      YorinMenuAction(label: 'Manage modes…', icon: CupertinoIcons.slider_horizontal_3, onTap: () {}),
    ];

void _phone(WidgetTester tester) {
  // A 393x873 Android phone at 2.75x (the Xiaomi's 1080x2400), status bar 30 + the app's 6.
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  tester.view.padding = const FakeViewPadding(top: 36 * 2.75, bottom: 48 * 2.75);
  tester.view.viewPadding = const FakeViewPadding(top: 36 * 2.75, bottom: 48 * 2.75);
  NativeMenu.debugForceFallback = true;
  // Real soft shadows in the PNGs (flutter_test draws them as solid shapes by default).
  debugDisableShadows = false;
  addTearDown(() {
    debugDisableShadows = true;
    // A menu left open when a test ends never closes: forget its anchor.
    GlassMorph.source.value = null;
    tester.view.reset();
    NativeMenu.debugForceFallback = false;
  });
}

Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['MENU_SHOTS'];
  if (dir == null) return;
  final boundary = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.75);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

final _android = TargetPlatformVariant.only(TargetPlatform.android);

void main() {
  setUpAll(loadParityFonts);

  for (final (theme, dark, name) in const [
    (AppTheme.tachiyomi, true, 'menu-android-dark'),
    (AppTheme.tachiyomi, false, 'menu-android-light'),
    (AppTheme.tokyoNight, true, 'menu-android-tokyo-night'),
    (AppTheme.springAndDusk, false, 'menu-android-spring'),
  ]) {
    testWidgets('mode menu on Android: $name', (tester) async {
      _phone(tester);
      await tester.pumpWidget(_page(theme, dark: dark, entries: _modes));
      await tester.tap(find.text('Manga'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Movies & TV'), findsOneWidget);
      await _shot(tester, name);
    }, variant: _android);
  }

  testWidgets('the Android menu is themed glass with the iOS metrics', (tester) async {
    _phone(tester);
    String? picked;
    await tester.pumpWidget(_page(
      AppTheme.tokyoNight,
      dark: true,
      entries: () => [
        for (final e in _modes())
          if (e is YorinMenuAction) YorinMenuAction(label: e.label, icon: e.icon, onTap: () => picked = e.label) else e,
      ],
    ));
    // The chip's glass is there before the menu opens.
    double chipOpacity() => tester
        .widget<Opacity>(find.descendant(of: find.byKey(const ValueKey('chip')), matching: find.byType(Opacity)).first)
        .opacity;
    expect(chipOpacity(), 1);

    await tester.tap(find.text('Manga'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16)); // the route's first frame
    // It opens from the anchor: scaled down and transparent at first, then full size.
    final card = find.byType(MenuGlass);
    expect(card, findsOneWidget);
    final fade = find.ancestor(of: card, matching: find.byType(FadeTransition)).first;
    expect(tester.widget<FadeTransition>(fade).opacity.value, lessThan(0.5));
    final scale = find.ancestor(of: card, matching: find.byType(ScaleTransition)).first;
    expect(tester.widget<ScaleTransition>(scale).alignment, Alignment.topLeft);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    expect(tester.widget<ScaleTransition>(scale).scale.value, closeTo(1, 0.001));

    // Glass: a blur under a wash in the page's own colour (Tokyo night's navy, not a neutral grey), 34-point corners.
    final palette = AppTheme.tokyoNight.palette(dark: true);
    final backdrop = tester.widget<BackdropFilter>(find.descendant(of: card, matching: find.byType(BackdropFilter)));
    expect(backdrop.filter, same(GlassTokens.menuBackdrop));
    final wash = tester.widget<DecoratedBox>(find.descendant(of: find.descendant(of: card, matching: find.byType(BackdropFilter)), matching: find.byType(DecoratedBox)).first);
    final fill = (wash.decoration as ShapeDecoration).color!;
    expect(fill, GlassTokens.menuMaterial(palette.background, dark: true));
    expect(fill.b, greaterThan(fill.r), reason: 'the navy page shows through');
    expect(fill.a, lessThan(0.9), reason: 'translucent, as system glass');
    expect(tester.widget<ClipRSuperellipse>(find.descendant(of: card, matching: find.byType(ClipRSuperellipse))).borderRadius,
        BorderRadius.circular(MenuMetrics.radius));

    // 42-point rows, the check and icons on the leading side, the title after them.
    final manga = find.descendant(of: card, matching: find.text('Manga'));
    final anime = find.descendant(of: card, matching: find.text('Anime'));
    expect(tester.getCenter(anime).dy - tester.getCenter(manga).dy, closeTo(MenuMetrics.rowHeight, 0.5));
    final check = find.descendant(of: card, matching: find.byIcon(CupertinoIcons.checkmark));
    expect(tester.getCenter(check).dx, lessThan(tester.getTopLeft(manga).dx));
    expect(tester.getTopLeft(manga).dx - tester.getTopLeft(card).dx, closeTo(MenuMetrics.titleStart, 0.5));

    // The chip's glass has given way to the menu (iOS morphs one into the other).
    expect(chipOpacity(), 0);

    await tester.tap(anime);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(picked, 'Anime');
    expect(find.byType(MenuGlass), findsNothing);
    expect(chipOpacity(), 1);
    expect(GlassMorph.source.value, isNull);
  }, variant: _android);
}
