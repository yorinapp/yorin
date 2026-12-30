// `CupertinoSearchTextField` rebuilds itself on every scroll update of its page; [ScrollQuiet] stops that (iPhone
// feedback, 17 Dec: the Library and Browse stuttered while their lists scrolled).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/search_field.dart';

Future<int> _fieldRebuildsWhileScrolling(WidgetTester tester, {required bool quiet}) async {
  const field = CupertinoSearchTextField(placeholder: 'Search');
  await tester.pumpWidget(CupertinoApp(
    home: ScrollNotificationObserver(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: 44, child: quiet ? const ScrollQuiet(child: field) : field)),
          SliverList.builder(itemCount: 200, itemBuilder: (context, i) => SizedBox(height: 44, child: Text('Row $i'))),
        ],
      ),
    ),
  ));
  var rebuilds = 0;
  final previous = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is CupertinoSearchTextField) rebuilds++;
  };
  addTearDown(() => debugOnRebuildDirtyWidget = previous);
  for (var i = 0; i < 8; i++) {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -20));
    await tester.pump();
  }
  debugOnRebuildDirtyWidget = previous;
  return rebuilds;
}

void main() {
  testWidgets('a search field rebuilds on every scroll frame without ScrollQuiet', (tester) async {
    expect(await _fieldRebuildsWhileScrolling(tester, quiet: false), greaterThan(5));
  });

  testWidgets('ScrollQuiet keeps the field from rebuilding while the page scrolls', (tester) async {
    // At most one rebuild as the gesture starts, not one per frame.
    expect(await _fieldRebuildsWhileScrolling(tester, quiet: true), lessThanOrEqualTo(1));
  });
}
