// PressableScale starts no animation controller until it is pressed (a cover grid builds many while it scrolls), and
// still shrinks to 96% and dims to 90% while pressed.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/primary_button.dart';

void main() {
  testWidgets('no ticker at rest; pressed it scales and fades, released it comes back', (tester) async {
    var taps = 0;
    await tester.pumpWidget(CupertinoApp(
      home: Center(child: PressableScale(onPressed: () => taps++, child: const SizedBox(width: 100, height: 100))),
    ));
    final scale = find.descendant(of: find.byType(PressableScale), matching: find.byType(ScaleTransition));
    final fade = find.descendant(of: find.byType(PressableScale), matching: find.byType(FadeTransition));
    expect(tester.widget<ScaleTransition>(scale).scale, isA<AlwaysStoppedAnimation<double>>());

    final gesture = await tester.startGesture(tester.getCenter(find.byType(PressableScale)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<ScaleTransition>(scale).scale.value, closeTo(0.96, 1e-9));
    expect(tester.widget<FadeTransition>(fade).opacity.value, closeTo(0.9, 1e-9));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    expect(taps, 1);
  });
}
