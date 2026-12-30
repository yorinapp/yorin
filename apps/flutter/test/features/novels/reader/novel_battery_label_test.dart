import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/novels/reader/novel_reader_host.dart';
import 'package:yorin/features/novels/reader/novel_web_reader_screen.dart' show NovelBatteryLabel;

class _Host extends DefaultNovelReaderHost {
  const _Host();

  @override
  Future<double?> batteryLevel() async => 0.42;

  @override
  Future<bool> batteryCharging() async => true;
}

void main() {
  testWidgets('iOS NovelBatteryLabel: the level as "42 %", spoken as a percent', (tester) async {
    await tester.pumpWidget(const CupertinoApp(
      home: Center(child: NovelBatteryLabel(host: _Host(), color: Color(0xFF000000))),
    ));
    await tester.pump();
    expect(find.text('42 %'), findsOneWidget);
    expect(find.bySemanticsLabel('Battery 42 percent'), findsOneWidget);
    // Drops the label, and its minute timer with it.
    await tester.pumpWidget(const SizedBox());
  });
}
