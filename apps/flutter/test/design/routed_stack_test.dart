import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/routed_stack.dart';

/// iOS `RoutedStack`: a sheet's own stack. Pages it opens push inside the sheet, and its root's Done closes the sheet.
void main() {
  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext host;
    await tester.pumpWidget(CupertinoApp(
      home: Builder(builder: (context) {
        host = context;
        return const CupertinoPageScaffold(child: Center(child: Text('Tab page')));
      }),
    ));
    return host;
  }

  Widget root() => Builder(
        builder: (context) => CupertinoPageScaffold(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Sheet root'),
              CupertinoButton(
                onPressed: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                  builder: (_) => const CupertinoPageScaffold(child: Center(child: Text('Pushed in sheet'))),
                )),
                child: const Text('Open'),
              ),
              CupertinoButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
            ]),
          ),
        ),
      );

  testWidgets('a page opened from the sheet pushes inside it, over the sheet root', (tester) async {
    final host = await pumpHost(tester);
    unawaited(RoutedStack.showSheet<void>(host, (_) => root()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Pushed in sheet'), findsOneWidget);
    // Inside the sheet's own navigator: the app's has the tab page and the sheet only.
    final inner = tester.state<NavigatorState>(
      find.ancestor(of: find.text('Pushed in sheet'), matching: find.byType(Navigator)).first,
    );
    expect(inner, isNot(Navigator.of(host)));

    inner.pop();
    await tester.pumpAndSettle();
    expect(find.text('Sheet root'), findsOneWidget);
  });

  testWidgets("the root page's pop (Done) closes the whole sheet", (tester) async {
    final host = await pumpHost(tester);
    unawaited(RoutedStack.showSheet<void>(host, (_) => root()));
    await tester.pumpAndSettle();
    expect(find.text('Sheet root'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Sheet root'), findsNothing);
    expect(find.text('Tab page'), findsOneWidget);
  });

  testWidgets('RoutedStack.close closes the sheet from a pushed page', (tester) async {
    final host = await pumpHost(tester);
    unawaited(RoutedStack.showSheet<void>(host, (_) => root()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(RoutedStack.isIn(tester.element(find.text('Pushed in sheet'))), isTrue);
    RoutedStack.close<void>(tester.element(find.text('Pushed in sheet')));
    await tester.pumpAndSettle();
    expect(find.text('Pushed in sheet'), findsNothing);
    expect(find.text('Sheet root'), findsNothing);
    expect(find.text('Tab page'), findsOneWidget);
  });

  testWidgets('a page pushed in the sheet swipes back from the middle of its content', (tester) async {
    final host = await pumpHost(tester);
    unawaited(RoutedStack.showSheet<void>(host, (_) => root()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final centre = tester.getCenter(find.text('Pushed in sheet'));
    // Far from the 20-point edge strip `CupertinoPageRoute` listens to.
    expect(centre.dx, greaterThan(200));
    await tester.flingFrom(centre, const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Pushed in sheet'), findsNothing);
    expect(find.text('Sheet root'), findsOneWidget);
    // At the sheet's root a swipe does nothing (the root never pops inside the stack).
    await tester.flingFrom(tester.getCenter(find.text('Sheet root')), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Sheet root'), findsOneWidget);
  });
}
