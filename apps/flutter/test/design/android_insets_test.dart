import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/android_insets.dart';
import 'package:yorin/design/widgets/floating_tab_bar.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';

/// A 392 x 843 phone with [padding] as its system insets (the Xiaomi: a 29 dp status bar).
Widget _phone(EdgeInsets padding, Widget child) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return MediaQuery(
    data: MediaQueryData(size: const Size(392, 843), padding: padding, viewPadding: padding),
    child: YorinTheme(
      palette: palette,
      dark: true,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: true),
        builder: (context, child) => AndroidSystemInsets(child: child!),
        home: child,
      ),
    ),
  );
}

void main() {
  tearDown(() => AndroidInsets.debugIsAndroid = null);

  group('iOS (unchanged)', () {
    setUp(() => AndroidInsets.debugIsAndroid = false);

    test('tab bar margins keep the iPhone placement', () {
      expect(GlassTabBar.bottomMargin(const EdgeInsets.only(bottom: 34)), 22);
      expect(GlassTabBar.bottomMargin(EdgeInsets.zero), 8);
      expect(GlassTabBar.insetFor(const EdgeInsets.only(bottom: 34)), 84);
      expect(FloatingTabBar.insetFor(const EdgeInsets.only(bottom: 34)), FloatingTabBar.height + 22);
    });

    testWidgets('the top inset is the safe area as it is', (tester) async {
      late EdgeInsets padding;
      await tester.pumpWidget(
        _phone(
          const EdgeInsets.only(top: 59, bottom: 34),
          Builder(
            builder: (context) {
              padding = MediaQuery.paddingOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(padding.top, 59);
      expect(padding.bottom, 34);
    });
  });

  group('Android', () {
    setUp(() => AndroidInsets.debugIsAndroid = true);

    testWidgets('the status bar inset gains the gap; a hidden status bar stays at zero', (tester) async {
      late EdgeInsets padding, viewPadding;
      Widget probe() => Builder(
        builder: (context) {
          padding = MediaQuery.paddingOf(context);
          viewPadding = MediaQuery.viewPaddingOf(context);
          return const SizedBox();
        },
      );
      await tester.pumpWidget(_phone(const EdgeInsets.only(top: 29, bottom: 48), probe()));
      expect(padding.top, 29 + AndroidInsets.topGap);
      expect(viewPadding.top, 29 + AndroidInsets.topGap);
      expect(padding.bottom, 48);
      await tester.pumpWidget(_phone(EdgeInsets.zero, probe()));
      expect(padding.top, 0);
    });

    test('the tab bars sit 8 dp above the Android button bar and keep the iPhone placement over gestures', () {
      expect(GlassTabBar.bottomMargin(const EdgeInsets.only(bottom: 48)), 56);
      expect(FloatingTabBar.bottomMargin(const EdgeInsets.only(bottom: 48)), 56);
      expect(GlassTabBar.bottomMargin(const EdgeInsets.only(bottom: 24)), 12);
      expect(GlassTabBar.bottomMargin(EdgeInsets.zero), 8);
    });
  });
}
