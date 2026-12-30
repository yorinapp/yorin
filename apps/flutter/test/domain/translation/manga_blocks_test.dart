import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/translation/layout.dart';
import 'package:yorin/domain/translation/manga_blocks.dart';

/// One block per caption (lettering item 18) and the fit of a block into its room (items 19 and 21).
const pw = 800.0, ph = 1200.0;

/// A line in page pixels, stored normalised like the OCR's.
TranslationOcrLine line(double x, double y, double w, double h, String text) =>
    TranslationOcrLine(x / pw, y / ph, w / pw, h / ph, text, 1);

TranslationBox box(double x, double y, double w, double h) => TranslationBox(x / pw, y / ph, w / pw, h / ph);

/// A centred caption in a tone box: four lines and a short "…" the OCR read on its own.
final caption = [
  line(575, 150, 50, 30, 'My'),
  line(530, 184, 140, 30, 'room from'),
  line(540, 218, 120, 30, 'a couple'),
  line(535, 252, 130, 30, 'years ago'),
  line(588, 296, 24, 10, '…'),
];

List<TranslationBalloon> blocks(TranslationPage page, List<List<int>> groups) => mangaInReadingOrder([
  for (final g in groups) mangaBlock([for (final i in g) (i, page.lines[i])], pw, ph),
], TranslationReadingMode.manga);

/// Every character half the size wide.
double mono(String s, double size) => s.runes.length * size * 0.5;

void main() {
  test('the core leaves the short last line on its own', () {
    final page = TranslationPage(pw, ph, caption);
    expect(mangaBalloons(page, TranslationReadingMode.manga).length, 2);
  });

  test('a split caption in one box becomes one block', () {
    final page = TranslationPage(pw, ph, caption);
    final tone = box(480, 120, 250, 330);
    final regions = {for (var i = 0; i < 5; i++) i: tone};
    final out = mangaMergeBlocks(
      blocks(page, [
        [0, 1],
        [2, 3],
        [4],
      ]),
      page,
      regions,
      TranslationReadingMode.manga,
    );
    expect(out.length, 1);
    expect(out.first.lines, [0, 1, 2, 3, 4]);
    expect(out.first.text, 'My room from a couple years ago …');
    expect(out.first.id, 1);
  });

  test('free text lines without regions merge', () {
    final page = TranslationPage(pw, ph, [
      line(140, 270, 150, 32, "I'm back in"),
      line(150, 310, 130, 32, 'this town.'),
    ]);
    final out = mangaMergeBlocks(
      blocks(page, [
        [0],
        [1],
      ]),
      page,
      const {},
      TranslationReadingMode.manga,
    );
    expect(
      [for (final b in out) b.lines],
      [
        [0, 1],
      ],
    );
  });

  test('lines in different boxes stay apart', () {
    final page = TranslationPage(pw, ph, caption);
    final regions = {
      for (var i = 0; i < 2; i++) i: box(480, 120, 250, 100),
      for (var i = 2; i < 5; i++) i: box(480, 214, 250, 120),
    };
    final out = mangaMergeBlocks(
      blocks(page, [
        [0, 1],
        [2, 3, 4],
      ]),
      page,
      regions,
      TranslationReadingMode.manga,
    );
    expect(out.length, 2);
  });

  test('merge rule numbers', () {
    const a = TranslationBox(100, 100, 200, 30);
    bool below(double gap, {double h = 30, double x = 100, double w = 200, String text = 'two'}) =>
        mangaContinuesBlock(a, 'one', TranslationBox(x, 130 + gap, w, h), text);
    // Gap under 1.2 line heights (36 px here).
    expect(below(35), isTrue);
    expect(below(37), isFalse);
    // Height within 30% of the taller line; punctuation-only lines skip it.
    expect(below(4, h: 40), isTrue);
    expect(below(4, h: 44), isFalse);
    expect(below(4, h: 10, x: 190, w: 20, text: '…'), isTrue);
    // Centred lines of any width, left-aligned narration.
    expect(below(4, x: 170, w: 60), isTrue);
    expect(below(4, x: 100, w: 90), isTrue);
    // Both edges jumping right (the next lobe of a joined balloon) or a line far to the side.
    expect(below(4, x: 160, w: 200), isFalse);
    expect(below(4, x: 400, w: 100), isFalse);
  });

  test('vertical blocks are left alone', () {
    final page = TranslationPage(pw, ph, [line(500, 100, 30, 200, '縦書き'), line(500, 320, 30, 200, 'の文')]);
    final input = blocks(page, [
      [0],
      [1],
    ]);
    expect(mangaMergeBlocks(input, page, const {}, TranslationReadingMode.manga), same(input));
  });

  test('the room is the caption inset or the text grown by fifteen percent', () {
    const text = TranslationBox(100, 100, 200, 60);
    expect(mangaLetteringRoom(text, null, 30), const TranslationBox(85, 95.5, 230, 69));
    const box = TranslationBox(80, 60, 260, 160);
    expect(mangaLetteringRoom(text, box, 30), const TranslationBox(87.5, 67.5, 245, 145));
  });

  test('the fit keeps the original size when there is room', () {
    final fit = mangaFitBlock('Vratio sam se u ovaj grad.', width: 400, height: 200, lineHeight: 30, measure: mono);
    expect(fit.size, 30);
    expect(fit.overflow, isFalse);
    expect(fit.lines, ['Vratio sam se u ovaj grad.']);
  });

  test('the fit shrinks and re-wraps inside the room', () {
    const text = 'Moja soba pre nekoliko godina …';
    final fit = mangaFitBlock(text, width: 150, height: 120, lineHeight: 30, measure: mono);
    expect(fit.size, lessThan(30));
    expect(fit.size, greaterThanOrEqualTo(30 * 0.45));
    expect(fit.overflow, isFalse);
    expect(fit.lines.length * fit.size * 1.12, lessThanOrEqualTo(120));
    expect(fit.lines.every((l) => mono(l, fit.size) <= 150), isTrue);
    expect(fit.lines.join(' '), text);
  });

  test('the fit stops at nearly half the original size', () {
    final fit = mangaFitBlock(
      'Nije prošlo toliko dugo, ne dovoljno da zaboravim dane provedene ovde.',
      width: 60,
      height: 40,
      lineHeight: 30,
      measure: mono,
    );
    expect(fit.size, 13.5);
    expect(fit.overflow, isTrue);
  });

  test('a fixed size is the start', () {
    final fit = mangaFitBlock('Kratko', width: 400, height: 200, lineHeight: 30, fixedSize: 18, measure: mono);
    expect(fit.size, 18);
  });
}
