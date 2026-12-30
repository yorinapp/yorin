import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/yorin_alert.dart';

/// `.alert` on iOS 26: a wide card, title and message leading-aligned, capsule actions side by side when two and
/// stacked otherwise; each action runs its callback.
void main() {
  Future<BuildContext> host(WidgetTester tester) async {
    late BuildContext context;
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(
      YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          home: Builder(
            builder: (c) {
              context = c;
              return const CupertinoPageScaffold(child: SizedBox.expand());
            },
          ),
        ),
      ),
    );
    return context;
  }

  testWidgets('two actions sit side by side as capsules; the title is leading-aligned', (tester) async {
    final context = await host(tester);
    final taps = <String>[];
    unawaited(
      showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: const Text('Remove from library?'),
          content: const Text('Its chapters stay downloaded.'),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () {
                taps.add('remove');
                Navigator.pop(dialog);
              },
              child: const Text('Remove'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cancel = tester.getCenter(find.text('Cancel'));
    final remove = tester.getCenter(find.text('Remove'));
    expect(cancel.dy, closeTo(remove.dy, 0.5));
    expect(cancel.dx, lessThan(remove.dx));
    final card = tester.getRect(find.byType(YorinAlertDialog).first);
    final title = tester.getRect(find.text('Remove from library?'));
    final message = tester.getRect(find.text('Its chapters stay downloaded.'));
    final cardWidth = tester.getSize(find.ancestor(of: find.text('Cancel'), matching: find.byType(Column)).last).width;
    expect(cardWidth, AlertMetrics.width);
    expect(title.left, closeTo(message.left, 0.5));
    expect(title.left, lessThan(card.center.dx - cardWidth / 2 + AlertMetrics.padding + 1));

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(taps, ['remove']);
    expect(find.byType(YorinAlertDialog), findsNothing);
  });

  testWidgets('three actions stack', (tester) async {
    final context = await host(tester);
    unawaited(
      showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: const Text('Title'),
          actions: [
            for (final label in ['One', 'Two', 'Three'])
              CupertinoDialogAction(isDefaultAction: label == 'One', onPressed: () {}, child: Text(label)),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final one = tester.getCenter(find.text('One'));
    final two = tester.getCenter(find.text('Two'));
    expect(one.dx, closeTo(two.dx, 0.5));
    expect(two.dy - one.dy, AlertMetrics.buttonHeight + AlertMetrics.buttonGap);
  });
}
