import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/settings/widgets/settings_controls.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';

void main() {
  Future<void> pumpRow(WidgetTester tester, String title, String value) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: ListView(
            children: [
              SettingsGroup(children: [
                SettingsPickerRow<int>(title: title, value: 1, options: [(0, 'Off'), (1, value)], onChanged: (_) {}),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('a picker whose title and value fit shares one line', (tester) async {
    // The test font draws every glyph a square of the font size, so the texts here are short.
    await pumpRow(tester, 'Scale', 'Fit');
    expect(tester.getCenter(find.text('Fit')).dy, closeTo(tester.getCenter(find.text('Scale')).dy, 1));
    expect(tester.getTopLeft(find.text('Fit')).dx, greaterThan(tester.getTopRight(find.text('Scale')).dx));
  });

  testWidgets("iOS 26 LabeledContent: a picker that doesn't fit puts the value under the title", (tester) async {
    // Each fits alone (12 glyphs of 17 points), not both on one line of the 338-point row.
    await pumpRow(tester, 'Side padding', 'Same as side');
    final title = find.text('Side padding');
    final value = find.text('Same as side');
    expect(tester.getTopLeft(value).dy, greaterThanOrEqualTo(tester.getBottomLeft(title).dy));
    expect(tester.getTopLeft(value).dx, closeTo(tester.getTopLeft(title).dx, 0.5));
    // The title stays on one line.
    expect(tester.getSize(title).height, lessThan(30));
  });
}
