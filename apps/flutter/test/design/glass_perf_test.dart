// Rendering cost of the glass and blurred backdrops (iPhone feedback, 17 Dec: the app stutters): glass in a toolbar
// shares one backdrop read, capsule glass clips with a rounded rect rather than a path, the scroll-edge bands share
// one read, and the fade folded into a blur's filter gives the pixels of the Opacity it replaces.
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/cover_image.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';

Widget _app(Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return YorinTheme(
    palette: palette,
    dark: false,
    child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
  );
}

List<RenderBackdropFilter> _filters(WidgetTester tester) =>
    tester.renderObjectList<RenderBackdropFilter>(find.byType(BackdropFilter)).toList();

void main() {
  testWidgets('glass in a GlassGroup shares one backdrop key; alone it takes its own read', (tester) async {
    await tester.pumpWidget(_app(const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassGroup(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LiquidGlass(child: SizedBox(width: 80, height: 44)),
                LiquidGlass(child: SizedBox(width: 80, height: 44)),
              ],
            ),
          ),
          LiquidGlass(child: SizedBox(width: 80, height: 44)),
        ],
      ),
    )));
    final filters = _filters(tester);
    expect(filters, hasLength(3));
    expect(filters[0].backdropKey, isNotNull);
    expect(filters[1].backdropKey, same(filters[0].backdropKey));
    expect(filters[2].backdropKey, isNull);
  });

  testWidgets('capsule glass clips with a rounded rect, not a path', (tester) async {
    await tester.pumpWidget(_app(const Center(child: LiquidGlass(child: SizedBox(width: 120, height: 44)))));
    expect(find.descendant(of: find.byType(LiquidGlass), matching: find.byType(ClipPath)), findsNothing);
    final clip = tester.renderObject<RenderClipRRect>(
      find.descendant(of: find.byType(LiquidGlass), matching: find.byType(ClipRRect)),
    );
    expect(clip.size, const Size(120, 44));
    // A stadium: the radius is half the short side.
    expect(clip.clipper!.getClip(clip.size).tlRadiusX, 22);
  });

  testWidgets('the scroll-edge bands share one backdrop read', (tester) async {
    await tester.pumpWidget(_app(const Align(
      alignment: Alignment.topCenter,
      child: ScrollEdgeEffect(visible: true, height: 100),
    )));
    final filters = _filters(tester);
    expect(filters.length, greaterThan(1));
    expect(filters.map((f) => f.backdropKey).toSet(), hasLength(1));
    expect(filters.first.backdropKey, isNotNull);
  });

  test('fadeFilter scales alpha only, on top of any colour matrix', () {
    final plain = fadeFilter(0.4) as ColorFilter;
    expect(plain, const ColorFilter.matrix([1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0.4, 0]));
    final tinted = fadeFilter(0.5, colorMatrix: const [2, 0, 0, 0, 1, 0, 2, 0, 0, 1, 0, 0, 2, 0, 1, 0, 0, 0, 1, 0]);
    expect(tinted, const ColorFilter.matrix([2, 0, 0, 0, 1, 0, 2, 0, 0, 1, 0, 0, 2, 0, 1, 0, 0, 0, 0.5, 0]));
    expect(plain, isA<ui.ImageFilter>());
  });
}
