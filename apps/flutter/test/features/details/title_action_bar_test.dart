import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/details/title_action_bar.dart';
import 'package:yorin/features/settings/title_page_layout.dart';

/// iOS `TitleActionBar`: the chosen style in one row, but two tiles a row at accessibility text sizes.
void main() {
  const layout = TitlePageLayout(
    barStyle: TitleBarStyle.connected,
    barButtons: [TitleAction.library, TitleAction.tracking, TitleAction.webView],
  );
  final items = {
    for (final a in [TitleAction.library, TitleAction.tracking, TitleAction.webView])
      a: TitleBarItem(label: a.name, icon: CupertinoIcons.heart, onTap: () {}),
  };

  Future<void> pump(WidgetTester tester, double scale) => tester.pumpWidget(CupertinoApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
          child: CupertinoPageScaffold(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Align(alignment: Alignment.topCenter, child: TitleActionBar(layout: layout, items: items)),
            ),
          ),
        ),
      ));

  testWidgets('one row at the standard sizes', (tester) async {
    await pump(tester, 1);
    final library = tester.getRect(find.text('library'));
    final webView = tester.getRect(find.text('webView'));
    expect(library.center.dy, closeTo(webView.center.dy, 1));
  });

  testWidgets('a two-column grid of tiles at accessibility sizes', (tester) async {
    await pump(tester, 2);
    expect(TitleActionBar.accessibilitySize(tester.element(find.byType(TitleActionBar))), isTrue);
    final library = tester.getRect(find.text('library'));
    final tracking = tester.getRect(find.text('tracking'));
    final webView = tester.getRect(find.text('webView'));
    expect(library.center.dy, closeTo(tracking.center.dy, 1));
    expect(webView.top, greaterThan(library.bottom));
    // The lone last tile keeps its column's width, at the start.
    expect(webView.center.dx, closeTo(library.center.dx, 1));
  });
}
