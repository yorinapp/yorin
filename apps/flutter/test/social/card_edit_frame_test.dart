import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/ui/card_edit_frame.dart';

Future<Uint8List> _png(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFFCC3300));
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('a still edit decodes to one frame and draws, with a backdrop when it is not 5:7', (tester) async {
    final bytes = (await tester.runAsync(() => _png(20, 30)))!;
    final a = (await tester.runAsync(() => CardFrameAnimation.decode(bytes)))!;
    expect(a.frames, hasLength(1));
    expect(a.animated, isFalse);
    expect(a.size, const ui.Size(20, 30));

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 100, height: 140, child: CardEditFrame(bytes: bytes, animation: a)),
      ),
    );
    // 2:3 is not 5:7: a blurred copy sits behind the picture.
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('a 5:7 edit needs no backdrop', (tester) async {
    final bytes = (await tester.runAsync(() => _png(50, 70)))!;
    final a = (await tester.runAsync(() => CardFrameAnimation.decode(bytes)))!;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 100, height: 140, child: CardEditFrame(bytes: bytes, animation: a)),
      ),
    );
    expect(find.byType(ImageFiltered), findsNothing);
  });

  test('garbage bytes do not decode', () async {
    expect(await CardFrameAnimation.decode(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
