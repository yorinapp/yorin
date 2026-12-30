/// Draws the print sheet (core/card_print_sheet.dart) from the two face PNGs and returns the PDF bytes.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/card_print_sheet.dart';

Future<ui.Image> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// The one-page PDF: [front] and [back] (PNG bytes), crop marks and [caption], drawn at 300 dpi.
Future<Uint8List> renderCardPrintPdf({required Uint8List front, required Uint8List back, required String caption}) async {
  final page = CardPrintSheet.pagePixels;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(ui.Offset.zero & page, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  final f = await _decode(front);
  final b = await _decode(back);
  final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
  for (final (image, trim) in [(f, CardPrintSheet.frontTrim), (b, CardPrintSheet.backTrim)]) {
    canvas.drawImageRect(image, ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), trim, paint);
  }
  f.dispose();
  b.dispose();
  final marks = ui.Paint()
    ..color = const ui.Color(0xFF000000)
    ..strokeWidth = CardPrintSheet.markWidth
    ..style = ui.PaintingStyle.stroke;
  for (final (start, end) in [...CardPrintSheet.cropMarks(CardPrintSheet.frontTrim), ...CardPrintSheet.cropMarks(CardPrintSheet.backTrim)]) {
    canvas.drawLine(start, end, marks);
  }
  final text = TextPainter(
    text: TextSpan(text: caption, style: const TextStyle(fontSize: CardPrintSheet.captionSize, color: Color(0xFF6B7280))),
    textDirection: TextDirection.ltr,
  )..layout();
  final baseline = text.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  text.paint(canvas, Offset((page.width - text.width) / 2, CardPrintSheet.captionBaseline - baseline));
  final width = page.width.round(), height = page.height.round();
  final image = await recorder.endRecording().toImage(width, height);
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  image.dispose();
  final rgb = Uint8List(width * height * 3);
  for (var i = 0, j = 0; i < rgba.length; i += 4) {
    rgb[j++] = rgba[i];
    rgb[j++] = rgba[i + 1];
    rgb[j++] = rgba[i + 2];
  }
  return CardPrintSheet.pdf(rgb: rgb, width: width, height: height, title: caption);
}
