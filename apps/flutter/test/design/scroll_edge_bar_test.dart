// The Settings bar when scrolled (maintainer feedback 15/16): native shows UIKit's bar material, an even frosted
// band that is a shade lighter than the page in dark, ends cleanly at the bar's bottom edge on the hairline, and
// blurs the rows under it beyond reading. Flutter drew a light veil of the page colour that faded out across the
// hairline, with the blur stopping 8 points short of it.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';

Widget _app(Widget home, {bool dark = true}) {
  final palette = AppTheme.tachiyomi.palette(dark: dark);
  return YorinTheme(
    palette: palette,
    dark: dark,
    child: CupertinoApp(theme: cupertinoTheme(palette, dark: dark), home: home),
  );
}

int _channel(double v) => (v * 255).round();

void main() {
  test('the dark bar material over the native page reads as the native bar', () {
    const page = Color(0xFF1C1C1D); // rgb(28, 28, 29), the native page in 15-native-settings-bar.png
    final bar = Color.alphaBlend(GlassTokens.barMaterial(page, dark: true), page);
    // Native: rgb(36, 36, 38).
    expect(_channel(bar.r), inInclusiveRange(34, 38));
    expect(_channel(bar.b), inInclusiveRange(35, 40));
    // Nearly opaque: rows under it are only a smudge.
    expect(GlassTokens.barMaterial(page, dark: true).a, greaterThan(0.85));
    // Light: close to white over the grouped grey, lighter than the page.
    const lightPage = Color(0xFFF2F2F7);
    final light = Color.alphaBlend(GlassTokens.barMaterial(lightPage, dark: false), lightPage);
    expect(light.computeLuminance(), greaterThan(lightPage.computeLuminance()));
  });

  for (final dark in [true, false]) {
    testWidgets('the bar material is one even band down to the bar edge (${dark ? 'dark' : 'light'})', (tester) async {
      await tester.pumpWidget(_app(
        const Align(alignment: Alignment.topCenter, child: ScrollEdgeEffect(visible: true, height: 100, style: ScrollEdgeStyle.bar)),
        dark: dark,
      ));
      // No fade below the bar: the effect ends at its bottom edge.
      expect(tester.getSize(find.byType(ScrollEdgeEffect)).height, 100);
      final filters = tester.renderObjectList<RenderBackdropFilter>(find.byType(BackdropFilter)).toList();
      expect(filters, hasLength(1));
      expect(tester.getSize(find.byType(BackdropFilter)).height, 100);
      // A uniform fill (no gradient), the material over the page colour.
      final palette = AppTheme.tachiyomi.palette(dark: dark);
      final fill = tester.widget<ColoredBox>(
        find.descendant(of: find.byType(BackdropFilter), matching: find.byType(ColoredBox)),
      );
      expect(fill.color, GlassTokens.barMaterial(palette.background, dark: dark));
      expect(find.descendant(of: find.byType(ScrollEdgeEffect), matching: find.byType(DecoratedBox)), findsNothing);
    });
  }

  testWidgets('a large-title bar shows the material and the hairline together, once rows reach the bar', (tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(_app(CupertinoPageScaffold(
      child: CustomScrollView(
        controller: controller,
        slivers: [
          const YorinSliverNavigationBar(largeTitle: Text('Settings'), scrollEdgeStyle: ScrollEdgeStyle.bar, hairline: true),
          SliverList.list(children: [for (var i = 0; i < 60; i++) SizedBox(height: 44, child: Text('Row $i'))]),
        ],
      ),
    )));
    double opacity() => tester
        .widget<AnimatedOpacity>(find.descendant(of: find.byType(ScrollEdgeEffect), matching: find.byType(AnimatedOpacity)))
        .opacity;
    expect(opacity(), 0);
    final large = YorinSliverNavigationBar.largeHeight(subtitle: false);
    // The large title is going under the bar, the rows are not there yet: still clear.
    controller.jumpTo(large - 10);
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    controller.jumpTo(large + 40);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    // The band covers the status bar and the bar, nothing below.
    final top = MediaQuery.paddingOf(tester.element(find.byType(ScrollEdgeEffect))).top;
    expect(tester.getSize(find.byType(ScrollEdgeEffect)).height, top + NavBarMetrics.height);
    expect(tester.getBottomLeft(find.byType(ScrollEdgeEffect)).dy, top + NavBarMetrics.height);
  });
}
