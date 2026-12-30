// Generated demo comic pages (no real content): speech balloons on a drawn background, with Japanese and English text,
// horizontal and vertical.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

Future<Uint8List> _render(void Function(ui.Canvas c, double w, double h) draw, {double w = 700, double h = 1000}) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFFDDE8F2));
  for (var i = 0; i < 12; i++) {
    c.drawLine(ui.Offset(0, i * 90.0), ui.Offset(w, i * 90.0 + 140), ui.Paint()..color = const ui.Color(0xFFB9CBDD)..strokeWidth = 6);
  }
  draw(c, w, h);
  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void _balloon(ui.Canvas c, ui.Rect r) {
  c.drawOval(r, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  c.drawOval(r, ui.Paint()..color = const ui.Color(0xFF000000)..style = ui.PaintingStyle.stroke..strokeWidth = 4);
}

void _horizontal(ui.Canvas c, ui.Rect r, String text, {double size = 44}) {
  _balloon(c, r);
  final p = TextPainter(
    text: TextSpan(text: text, style: TextStyle(fontSize: size, color: const ui.Color(0xFF000000), height: 1.25)),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout(maxWidth: r.width * 0.78);
  p.paint(c, ui.Offset(r.center.dx - p.width / 2, r.center.dy - p.height / 2));
}

/// A tall balloon with [text] written top to bottom, one character per line.
void _vertical(ui.Canvas c, ui.Rect r, String text, {double size = 46}) {
  _balloon(c, r);
  final chars = [for (final r in text.runes) String.fromCharCode(r)];
  var y = r.center.dy - chars.length * size * 1.1 / 2;
  for (final ch in chars) {
    final p = TextPainter(
      text: TextSpan(text: ch, style: TextStyle(fontSize: size, color: const ui.Color(0xFF000000))),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(c, ui.Offset(r.center.dx - p.width / 2, y));
    y += size * 1.1;
  }
}

Future<List<Uint8List>> demoMangaPages() async => [
  await _render((c, w, h) {
    _horizontal(c, const ui.Rect.fromLTWH(360, 60, 300, 260), '今日は\nいい天気\nですね');
    _horizontal(c, const ui.Rect.fromLTWH(40, 380, 420, 250), 'どこへ\n行くのですか？');
    _horizontal(c, const ui.Rect.fromLTWH(220, 700, 440, 240), 'I am going to\nthe market!', size: 40);
  }),
  await _render((c, w, h) {
    // Vertical Japanese, columns read right to left.
    _vertical(c, const ui.Rect.fromLTWH(470, 80, 170, 500), '今日はいい天気ですね');
    _vertical(c, const ui.Rect.fromLTWH(250, 160, 170, 440), '散歩に行きましょう');
    _horizontal(c, const ui.Rect.fromLTWH(60, 700, 420, 230), 'いいですね！\n行きましょう');
  }),
  await _render((c, w, h) {
    _horizontal(c, const ui.Rect.fromLTWH(60, 120, 420, 260), '市場に\n着きました');
    _horizontal(c, const ui.Rect.fromLTWH(260, 560, 400, 260), '見てください、\n新鮮な魚です');
  }),
];

String pngDataUri(Uint8List bytes) => 'data:image/png;base64,${base64Encode(bytes)}';
