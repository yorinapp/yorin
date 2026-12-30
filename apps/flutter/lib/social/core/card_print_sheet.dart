/// The print sheet (CARD_SPEC §15 "Exports"; the iPhone app's `CardPrintSheet`): front and back side by side at
/// poker-card size, about 63 x 88 mm at 300 dpi, with crop marks, as a one-page PDF. Geometry in 300-dpi pixels. The
/// trim keeps the card's exact 5:7 (745 x 1043 px, about 63.1 x 88.3 mm), so both faces scale uniformly; the printer's
/// own die-cut radius is up to the print shop.
library;

import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

abstract final class CardPrintSheet {
  static const double dpi = 300;
  static const Size trimMillimetres = Size(63, 88);

  /// 745 x 1043: 63 mm wide (rounded up to a multiple of 5) and 7/5 of that high.
  static final Size cardPixels = () {
    final width = (pixels(millimetres: trimMillimetres.width) / 5).ceilToDouble() * 5;
    return Size(width, width * 7 / 5);
  }();

  /// 10 mm.
  static const double margin = 118;
  static const double gutter = 118;

  /// 2 mm from the trim, 5 mm long.
  static const double markOffset = 24;
  static const double markLength = 59;
  static const double markWidth = 2;
  static const double captionBaseline = 1268;
  static const double captionSize = 24;

  /// 1844 x 1279.
  static Size get pagePixels => Size(margin * 2 + cardPixels.width * 2 + gutter, margin * 2 + cardPixels.height);

  /// The page in PDF points (1 pt = 1/72 in).
  static Size get pagePoints => Size(pagePixels.width * 72 / dpi, pagePixels.height * 72 / dpi);

  static double pixels({required double millimetres}) => (millimetres / 25.4 * dpi).roundToDouble();

  static Rect get frontTrim => Offset(margin, margin) & cardPixels;

  static Rect get backTrim => Offset(margin + cardPixels.width + gutter, margin) & cardPixels;

  /// Two marks per trim corner, along the extensions of the trim's edges, outside the card.
  static List<(Offset, Offset)> cropMarks(Rect trim) {
    final marks = <(Offset, Offset)>[];
    for (final x in [trim.left, trim.right]) {
      marks.add((Offset(x, trim.top - markOffset - markLength), Offset(x, trim.top - markOffset)));
      marks.add((Offset(x, trim.bottom + markOffset), Offset(x, trim.bottom + markOffset + markLength)));
    }
    for (final y in [trim.top, trim.bottom]) {
      marks.add((Offset(trim.left - markOffset - markLength, y), Offset(trim.left - markOffset, y)));
      marks.add((Offset(trim.right + markOffset, y), Offset(trim.right + markOffset + markLength, y)));
    }
    return marks;
  }

  /// The PDF file name, from the card's name and number (the iPhone app's `ImageExport.fileName`).
  static String fileName(String title, String serial) {
    final cleaned = title.replaceAll(RegExp('[/\\\\:?%*|"<>\\n\\r\\t]'), ' ').split(' ').where((s) => s.isNotEmpty).join(' ');
    var base = cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
    base = base.trim();
    return '${base.isEmpty ? 'Yorin' : base} - $serial print sheet';
  }

  /// A one-page PDF of [width] x [height] raw RGB pixels ([rgb], 3 bytes each), shown over the whole page of
  /// [pagePoints]. [title] is the document title.
  static Uint8List pdf({required Uint8List rgb, required int width, required int height, required String title}) {
    assert(rgb.length == width * height * 3);
    final page = pagePoints;
    final w = _num(page.width), h = _num(page.height);
    final out = BytesBuilder();
    final offsets = <int>[];
    void obj(String head, [List<int>? stream]) {
      offsets.add(out.length);
      out.add(ascii.encode('${offsets.length} 0 obj\n$head'));
      if (stream != null) {
        out.add(ascii.encode('\nstream\n'));
        out.add(stream);
        out.add(ascii.encode('\nendstream'));
      }
      out.add(ascii.encode('\nendobj\n'));
    }

    out.add(ascii.encode('%PDF-1.4\n'));
    obj('<< /Type /Catalog /Pages 2 0 R >>');
    obj('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
    obj('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $w $h] /Resources << /XObject << /Im0 5 0 R >> >> /Contents 4 0 R >>');
    final content = ascii.encode('q $w 0 0 $h 0 0 cm /Im0 Do Q');
    obj('<< /Length ${content.length} >>', content);
    final packed = zlib.encode(rgb);
    obj(
      '<< /Type /XObject /Subtype /Image /Width $width /Height $height /ColorSpace /DeviceRGB /BitsPerComponent 8 '
      '/Filter /FlateDecode /Length ${packed.length} >>',
      packed,
    );
    obj('<< /Title ${_pdfText(title)} /Creator ${_pdfText('Yorin')} >>');
    final xref = out.length;
    final count = offsets.length + 1;
    out.add(ascii.encode('xref\n0 $count\n0000000000 65535 f \n'));
    for (final o in offsets) {
      out.add(ascii.encode('${o.toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(ascii.encode('trailer\n<< /Size $count /Root 1 0 R /Info 6 0 R >>\nstartxref\n$xref\n%%EOF\n'));
    return out.takeBytes();
  }

  static String _num(double v) => (math.max(0, v)).toStringAsFixed(2);

  /// A PDF text string: UTF-16BE with a byte order mark, in hex.
  static String _pdfText(String s) {
    final b = StringBuffer('<FEFF');
    for (final unit in s.codeUnits) {
      b.write(unit.toRadixString(16).padLeft(4, '0').toUpperCase());
    }
    return (b..write('>')).toString();
  }
}
