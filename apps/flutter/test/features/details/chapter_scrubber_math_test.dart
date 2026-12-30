import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/details/chapter_scrubber_math.dart';

void main() {
  const math = ChapterScrubberMath(count: 186, columns: 2, rowExtent: 86, listTop: 500, viewport: 800);

  test('rows, the list height and the largest offset', () {
    expect(math.rows, 93);
    expect(math.listHeight, 93 * 86);
    expect(math.maxOffset, 500 + 93 * 86 - 800);
  });

  test('the chapter at the top of the list follows the offset', () {
    expect(math.indexAt(0), 0);
    expect(math.indexAt(500), 0);
    expect(math.indexAt(500 + 86 * 3), 6);
    expect(math.indexAt(1e9), 184);
  });

  test('an index scrolls to its row and a drag lands on a chapter', () {
    expect(math.offsetOf(0), 500);
    expect(math.offsetOf(7), 500 + 3 * 86);
    expect(math.offsetOf(185), math.maxOffset);
    expect(math.indexForFraction(0), 0);
    expect(math.indexForFraction(1), 185);
    expect(math.indexForFraction(0.5), 93);
    expect(math.fractionOf(185), 1);
  });

  test('the track labels the first, the last and some between', () {
    final labels = math.labelIndexes(6);
    expect(labels.first, 0);
    expect(labels.last, 185);
    expect(labels.length, 7);
    expect(const ChapterScrubberMath(count: 3, columns: 2, rowExtent: 86, listTop: 0, viewport: 100).labelIndexes(6), [0, 1, 2]);
  });
}
