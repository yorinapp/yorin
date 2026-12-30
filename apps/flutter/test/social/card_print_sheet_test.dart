import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/core/card_print_sheet.dart';

void main() {
  test('geometry is the iPhone sheet: 745 x 1043 cards on a 1844 x 1279 page', () {
    expect(CardPrintSheet.cardPixels.width, 745);
    expect(CardPrintSheet.cardPixels.height, 1043);
    expect(CardPrintSheet.pagePixels.width, 1844);
    expect(CardPrintSheet.pagePixels.height, 1279);
    expect(CardPrintSheet.backTrim.left, 118 + 745 + 118);
    expect(CardPrintSheet.cropMarks(CardPrintSheet.frontTrim), hasLength(8));
  });

  test('file name drops reserved characters', () {
    expect(CardPrintSheet.fileName('A/B: C', 'No. 0042'), 'A B C - No. 0042 print sheet');
    expect(CardPrintSheet.fileName('', 'No. 1'), 'Yorin - No. 1 print sheet');
  });

  test('the PDF has one page of the sheet size and a Flate image', () {
    final pdf = CardPrintSheet.pdf(rgb: Uint8List(2 * 2 * 3), width: 2, height: 2, title: 'Frieren · No. 0042');
    final text = latin1.decode(pdf);
    expect(text, startsWith('%PDF-1.4'));
    expect(text, contains('/MediaBox [0 0 442.56 306.96]'));
    expect(text, contains('/Filter /FlateDecode'));
    expect(text, contains('<FEFF'));
    final xref = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(text)!.group(1)!);
    expect(text.substring(xref), startsWith('xref'));
    final offset = int.parse(RegExp(r'\n(\d{10}) 00000 n').firstMatch(text)!.group(1)!);
    expect(text.substring(offset), startsWith('1 0 obj'));
  });
}
