import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/back_title.dart';
import 'package:yorin/design/widgets/large_title_page.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';

/// UIKit's back button menu: a long press lists the pages under this one, nearest first, and jumps to the one picked.
void main() {
  testWidgets('a long press on back lists the earlier pages and jumps back', (tester) async {
    final palette = AppTheme.tachiyomi.palette(dark: false);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        navigatorKey: key,
        navigatorObservers: [BackTitleObserver()],
        home: const LargeTitlePage(title: 'Settings', slivers: [SliverToBoxAdapter(child: Text('Rows'))]),
      ),
    ));
    for (final title in ['Sources', 'Repositories']) {
      key.currentState!.push(CupertinoPageRoute<void>(builder: (_) => InlineTitlePage(title: title, child: const SizedBox())));
      await tester.pumpAndSettle();
    }
    final route = ModalRoute.of(tester.element(find.byType(GlassBackButton)));
    expect([for (final (_, title) in BackTitles.history(route)) title], ['Sources', 'Settings']);

    await tester.longPress(find.byType(GlassBackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Repositories'), findsNothing);
    expect(find.text('Sources'), findsNothing);
    expect(find.text('Rows'), findsOneWidget);
  });
}
