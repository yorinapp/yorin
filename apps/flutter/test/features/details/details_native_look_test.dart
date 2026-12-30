// iPhone feedback, 19 Dec (design-reference/feedback/14-native-title-page.png): the title page's symbols, margins,
// glass and reading-time line as the native app has them.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/primary_button.dart';
import 'package:yorin/design/widgets/sf_symbol.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/features/settings/settings_keys.dart';

Widget _themed(Widget child, {Size size = const Size(402, 874)}) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return ProviderScope(
    child: YorinTheme(
      palette: palette,
      dark: true,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: true),
        home: MediaQuery(data: MediaQueryData(size: size), child: CupertinoPageScaffold(child: Center(child: child))),
      ),
    ),
  );
}

void main() {
  test('the reading-time line is off and the tab icons are the iPhone app\'s until set', () {
    expect(AppSettingKeys.seriesStatsRow.name, 'details.showSeriesStats');
    expect(AppSettingKeys.seriesStatsRow.defaultValue, isFalse);
    expect(AppSettingKeys.tabBarIcons.defaultValue, 'native');
  });

  testWidgets('the layout margin is 16 points, 20 on the Plus and Max iPhones', (tester) async {
    final margins = <double>[];
    for (final size in const [Size(402, 874), Size(440, 956)]) {
      await tester.pumpWidget(_themed(
        Builder(builder: (c) {
          margins.add(NavBarMetrics.edgeOf(c));
          return const SizedBox.shrink();
        }),
        size: size,
      ));
    }
    expect(margins, [16, 20]);
  });

  testWidgets('Continue reading draws play.fill at 13 points bold, as SwiftUI', (tester) async {
    await tester.pumpWidget(_themed(ReadButton(started: true, chapterTitle: 'Chapter 16', onPressed: () {})));
    final play = tester.widget<SfSymbol>(find.byKey(const ValueKey('readButton.play')));
    expect(play.name, 'play.fill');
    expect(play.size, 13);
    expect(play.weight, FontWeight.w700);
    // Where iOS can't draw it, a Cupertino glyph big enough to fill the circle the same.
    expect(tester.widget<Icon>(find.byIcon(CupertinoIcons.play_fill)).size, greaterThan(13));
  });

  testWidgets('the back button is UIKit\'s chevron.backward', (tester) async {
    await tester.pumpWidget(_themed(GlassBackButton(onPressed: () {})));
    final chevron = tester.widget<SfSymbol>(find.byType(SfSymbol));
    expect(chevron.name, 'chevron.backward');
    expect(chevron.size, GlassBackButton.backSymbolSize);
  });

  test('dark toolbar glass barely lifts what is behind it, and the selected tab sits on a darker pill', () {
    expect(GlassTokens.fill(dark: true).a, lessThan(0.1));
    expect(GlassTokens.selection(dark: true).computeLuminance(), lessThan(0.01));
  });
}
