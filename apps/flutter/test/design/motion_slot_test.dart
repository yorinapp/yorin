import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/motion_slot.dart';

Widget _row(List<String> ids, {Object? trigger, double gap = 0}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final id in ids)
          MotionSlot(
            key: ValueKey(id),
            trigger: trigger ?? MotionSlot.orderOf(ids),
            child: Padding(padding: EdgeInsets.only(right: gap), child: SizedBox(key: ValueKey('box-$id'), width: 50, height: 20)),
          ),
      ],
    ),
  ),
);

Widget _grid(List<int> ids) => Directionality(
  textDirection: TextDirection.ltr,
  child: CustomScrollView(
    slivers: [
      SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 100),
        itemCount: ids.length,
        addRepaintBoundaries: false,
        findChildIndexCallback: (key) {
          final i = ids.indexOf((key as ValueKey<int>).value);
          return i < 0 ? null : i;
        },
        itemBuilder: (context, i) => MotionSlot(
          key: ValueKey(ids[i]),
          trigger: MotionSlot.orderOf(ids),
          child: SizedBox(key: ValueKey('cell-${ids[i]}')),
        ),
      ),
    ],
  ),
);

void main() {
  testWidgets('a reordered row slides each item from its old place to its new one (iOS .animation(value: ids))', (tester) async {
    await tester.pumpWidget(_row(['a', 'b', 'c']));
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-c'))).dx, 100);

    await tester.pumpWidget(_row(['c', 'a', 'b']));
    // The frame of the change still shows the items where they were.
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-c'))).dx, 100);
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-a'))).dx, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final mid = tester.getTopLeft(find.byKey(const ValueKey('box-c'))).dx;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-c'))).dx, 0);
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-a'))).dx, 50);
  });

  testWidgets('a move without a new order (a layout change) jumps, as SwiftUI animates only with the value', (tester) async {
    await tester.pumpWidget(_row(['a', 'b'], trigger: 1));
    await tester.pumpWidget(_row(['a', 'b'], trigger: 1, gap: 10));
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-b'))).dx, 60);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a re-sorted grid keeps the cells and slides them; scrolling never animates', (tester) async {
    await tester.pumpWidget(_grid([1, 2, 3, 4]));
    final cell4 = find.byKey(const ValueKey('cell-4'));
    final before = tester.getTopLeft(cell4);
    final element = tester.element(cell4);

    await tester.pumpWidget(_grid([4, 3, 2, 1]));
    expect(tester.element(cell4), same(element), reason: 'findChildIndexCallback moves the element');
    expect(tester.getTopLeft(cell4), before);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(cell4), Offset.zero);
  });

  testWidgets('Reduce Motion moves at once', (tester) async {
    Widget reduced(List<String> ids) => MediaQuery(data: const MediaQueryData(disableAnimations: true), child: _row(ids));
    await tester.pumpWidget(reduced(['a', 'b']));
    await tester.pumpWidget(reduced(['b', 'a']));
    expect(tester.getTopLeft(find.byKey(const ValueKey('box-b'))).dx, 0);
  });
}
