import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/epub.dart';
import 'package:yorin/domain/novels/novel_book_search.dart';
import 'package:yorin/domain/novels/novel_contents.dart';
import 'package:yorin/domain/novels/novel_cover_style.dart';
import 'package:yorin/domain/novels/novel_reading.dart';
import 'package:yorin/domain/novels/novel_scrub.dart';

EpubTocEntry entry(String title, String href, {int level = 1, List<EpubTocEntry> children = const []}) =>
    EpubTocEntry(title: title, href: href, level: level, children: children);

NovelChapterRef chapter(int id, String url, {bool read = false, double progress = 0, int words = 0}) =>
    NovelChapterRef(id: id, url: url, read: read, progress: progress, number: id, words: words);

void main() {
  group('reading math', () {
    test('counts words outside tags', () {
      expect(NovelReadingMath.wordCount('<p>One two <b>three</b></p>\n<p>four</p>'), 4);
      expect(NovelReadingMath.wordCount(''), 0);
    });

    test('uses the measured speed only after ten minutes', () {
      expect(NovelReadingMath.wordsPerMinute(wordsRead: 5000, readMs: 5 * 60000), 230);
      expect(NovelReadingMath.wordsPerMinute(wordsRead: 4000, readMs: 10 * 60000), 400);
      expect(NovelReadingMath.wordsPerMinute(wordsRead: 100000, readMs: 10 * 60000), 600);
    });

    test('time labels', () {
      expect(NovelReadingMath.timeLeftLabel(6), '6 min left');
      expect(NovelReadingMath.timeLeftLabel(80), '1 h 20 min left');
      expect(NovelReadingMath.timeLeftLabel(180), 'about 3 h left');
      expect(NovelReadingMath.timeLeftLabel(0), '');
      expect(NovelReadingMath.timeLeftLabel(0.04), 'under 1 min left');
      expect(NovelReadingMath.timeLeftLabel(0.5), '1 min left');
      expect(
        NovelReadingMath.chapterStatus(progression: 0.4, chapterWords: 2300, wordsPerMinute: 230),
        '40% · 6 min left in chapter',
      );
      expect(NovelReadingMath.bookStatus(progress: 0.15, minutesLeft: 180), '15% · about 3 h left');
    });

    test('no zero percent', () {
      expect(NovelReadingMath.percentLabel(0), isNull);
      expect(NovelReadingMath.percentLabel(0.004), isNull);
      expect(NovelReadingMath.percentLabel(0.005), '1%');
      expect(NovelReadingMath.percentLabel(1.2), '100%');
      expect(NovelReadingMath.bookStatus(progress: 0.001, minutesLeft: 180), 'about 3 h left');
      expect(NovelReadingMath.bookStatus(progress: 0, minutesLeft: 0), 'Just started');
    });

    test('reads volume and number', () {
      expect(NovelChapterNaming.volume('Vol. 3 Ch. 12'), 3);
      expect(NovelChapterNaming.chapterNumber('Volume 2 - Chapter 7.5'), 7.5);
      expect(NovelChapterNaming.volume('Prologue'), isNull);
    });

    test('groups by volume in list order', () {
      final groups = NovelChapterGrouping.groups<double>([1, 1, 2, -1, 2], (v) => v);
      expect(groups.map((g) => g.title), ['Volume 1', 'Volume 2', 'Chapters']);
      expect(groups.map((g) => g.items.length), [2, 2, 1]);
      expect(NovelChapterGrouping.groups<double>([-1, -1], (v) => v).length, 1);
      expect(const NovelVolumeGroup<int>(volume: 2.5, items: []).title, 'Volume 2.5');
    });
  });

  group('contents', () {
    test('toc entries map to spine chapters with states', () {
      final toc = [
        entry('Part one', '', children: [entry('Dusk', 't/a.xhtml', level: 2), entry('The Stair', 't/b.xhtml#s', level: 2)]),
        entry('A Letter', 't/c.xhtml'),
        entry('Elsewhere', 't/zzz.xhtml'),
      ];
      final chapters = [
        chapter(1, 't/a.xhtml', read: true, progress: 1, words: 100),
        chapter(2, 't/b.xhtml', words: 200),
        chapter(3, 't/c.xhtml', progress: 0.4, words: 300),
      ];
      final tree = NovelContents.fromToc(toc, chapters);
      expect(tree.length, 3);
      expect(tree[0].chapterId, isNull);
      expect(tree[0].words, 300);
      expect(tree[0].readState, NovelReadState.unread);
      expect(tree[0].children[0].readState, NovelReadState.read);
      expect(tree[0].children[1].chapterId, 2);
      expect(tree[1].readState, NovelReadState.current);
      expect(tree[1].progress, 0.4);
      expect(tree[2].chapterId, isNull);
    });

    test('a file listed twice counts once and a finished part is read', () {
      final toc = [
        entry('Part', '', children: [entry('One', 'a.xhtml', level: 2), entry('One, later', 'a.xhtml#x', level: 2)]),
      ];
      final tree = NovelContents.fromToc(toc, [chapter(1, 'a.xhtml', read: true, progress: 1, words: 50)]);
      expect(tree[0].words, 50);
      expect(tree[0].children[1].words, 0);
      expect(tree[0].readState, NovelReadState.read);
    });

    test('deep levels fold into their parent', () {
      final level3 = entry('L3', 'c.xhtml', level: 3, children: [entry('L4', 'd.xhtml', level: 4)]);
      final level2 = entry('L2', 'b.xhtml', level: 2, children: [level3]);
      final tree = NovelContents.fromToc([entry('L1', 'a.xhtml', children: [level2])], []);
      expect(tree[0].children[0].children[0].level, 3);
      expect(tree[0].children[0].children[0].children, isEmpty);
    });

    test('no toc falls back to the spine', () {
      final tree = NovelContents.build([], [chapter(7, 'a.xhtml', words: 10), chapter(8, 'b.xhtml', read: true, progress: 1, words: 10)]);
      expect(tree[0].title, 'Section 7');
      expect(tree[1].readState, NovelReadState.read);
      expect(NovelContents.build([], []), isEmpty);
    });

    test('words skip markup and scripts', () {
      const html = '<html><head><style>p{a:b}</style><title>T</title></head><body><p>Don’t stop, 42 times.</p>'
          '<script>var x = 1 2 3;</script><p>end</p></body></html>';
      expect(NovelContents.countWords(html), 6);
      expect(NovelContents.countWords(''), 0);
    });

    test('openable lists each chapter once and filter keeps headings', () {
      final toc = [
        entry('Part one', '', children: [entry('Dusk', 'a.xhtml', level: 2), entry('Dusk again', 'a.xhtml#x', level: 2)]),
        entry('Low Tide', 'b.xhtml'),
      ];
      final tree = NovelContents.fromToc(toc, [chapter(1, 'a.xhtml'), chapter(2, 'b.xhtml')]);
      expect(NovelContents.openable(tree).map((n) => n.chapterId), [1, 2]);
      expect(NovelContents.filter(tree, 'tide').map((n) => n.title), ['Low Tide']);
      final nested = NovelContents.filter(tree, 'DUSK');
      expect(nested.map((n) => n.title), ['Part one']);
      expect(nested[0].children.length, 2);
      expect(NovelContents.filter(tree, '  ').length, 2);
      expect(NovelContents.nodeFor(2, tree)!.title, 'Low Tide');
      expect(NovelContents.totalWords(tree), 0);
    });

    test('minutes and labels', () {
      expect(NovelContents.minutes(0, 230), isNull);
      expect(NovelContents.minutes(10, 230), 1);
      expect(NovelContents.minutes(2300, 230), 10);
      expect(NovelContents.minutesLabel(5), '5 min');
      expect(NovelContents.minutesLabel(65), '1 h 5 min');
      expect(NovelContents.minutesLabel(120), '2 h');
    });
  });

  group('scrub and opening', () {
    test('lays chapters by words', () {
      final chapters = [
        const ScrubChapter(id: 1, name: 'One'),
        const ScrubChapter(id: 2, name: 'Two'),
        const ScrubChapter(id: 3, name: 'Three'),
      ];
      final segments = NovelScrub.segments(chapters, (id) => id == 2 ? 200 : (id == 1 ? 100 : null), fallback: 100);
      expect(segments[0].start, 0);
      expect(segments[1].start, 0.25);
      expect(segments[2].end, 1);
      expect(NovelScrub.toBook(segments, 2, 0.5), 0.5);
      expect(NovelScrub.toBook(segments, 99, 0.5), 0);
      final at = NovelScrub.fromBook(segments, 0.6)!;
      expect(at.segment.id, 2);
      expect(at.inChapter, closeTo(0.7, 0.0001));
      expect(NovelScrub.fromBook(segments, 1.5)!.segment.id, 3);
      expect(NovelScrub.fromBook([], 0.5), isNull);
      expect(NovelScrub.ticks(segments), [0.25, 0.75]);
    });

    test('ticks are thinned', () {
      final chapters = [for (var i = 1; i <= 5; i++) ScrubChapter(id: i, name: 'c$i')];
      final segments = NovelScrub.segments(chapters, (id) => id == 2 ? 1 : 1000, fallback: 1000);
      expect(NovelScrub.ticks(segments, minimum: 0.01).length, 3);
    });

    test('chapter opening splits the number', () {
      expect(NovelChapterOpening.of(name: 'Chapter 5: The Stair', number: 5, isBook: false), (kicker: 'Chapter 5', title: 'The Stair'));
      expect(NovelChapterOpening.of(name: '5. The Stair', number: 5, isBook: false), (kicker: 'Chapter 5', title: 'The Stair'));
      expect(NovelChapterOpening.of(name: 'Ch.12 - Low Tide', number: 12, isBook: false), (kicker: 'Chapter 12', title: 'Low Tide'));
      expect(NovelChapterOpening.of(name: 'Chapter 5', number: 5, isBook: false), (kicker: 'Chapter 5', title: 'Chapter 5'));
      expect(NovelChapterOpening.of(name: 'Prologue', number: 1.5, isBook: false), (kicker: 'Chapter 1.5', title: 'Prologue'));
      expect(NovelChapterOpening.of(name: 'Dusk', number: 1, isBook: true), (kicker: '', title: 'Dusk'));
      expect(NovelChapterOpening.of(name: 'Dusk', isBook: false), (kicker: '', title: 'Dusk'));
    });
  });

  group('book search', () {
    test('finds hits per block with ordinals', () {
      const html = '<html><body><h1>Low Tide</h1><p>The tide went out. A TIDE of gulls rose.</p>'
          '<p>No match here.</p><p>Café by the tide<br/>and the <em>tide</em>.</p></body></html>';
      final result = NovelBookSearch.hitsIn(html, 'tide');
      expect(result.total, 5);
      expect(result.hits.map((h) => h.ordinal), [0, 1, 2, 3, 4]);
      expect(result.hits[2].hit, 'TIDE');
      expect(result.hits[2].before, endsWith('out. A '));
      expect(NovelBookSearch.hitsIn(html, 'cafe').total, 1);
      expect(NovelBookSearch.hitsIn(html, 't').total, 0);
      expect(NovelBookSearch.hitsIn(html, 'out. A').total, 1);
      expect(NovelBookSearch.isValid(' a '), isFalse);
    });

    test('does not cross blocks and ignores scripts', () {
      const html = '<p>end of one</p><p>start of two</p><script>var tide = 1;</script>';
      expect(NovelBookSearch.hitsIn(html, 'one start').total, 0);
      expect(NovelBookSearch.hitsIn(html, 'tide').total, 0);
      expect(NovelBookSearch.hitsIn('<p>It’s here</p>', "it's").total, 1);
    });
  });

  group('cover style', () {
    test('hue is stable, trimmed and case blind', () {
      expect(NovelCoverStyle.hue('  The Lantern Year '), NovelCoverStyle.hue('the lantern year'));
      expect(NovelCoverStyle.hue(null), NovelCoverStyle.hue(''));
      expect(NovelCoverStyle.hue('x'), inInclusiveRange(0, 359));
      // FNV-1a of "a": (0x811C9DC5 ^ 0x61) * 0x01000193 mod 2^32, then mod 360.
      expect(NovelCoverStyle.hue('a'), ((0x811C9DC5 ^ 0x61) * 0x01000193 & 0xFFFFFFFF) % 360);
    });

    test('title collapses spaces and is cut at 70', () {
      expect(NovelCoverStyle.title('  A   B \n C '), 'A B C');
      expect(NovelCoverStyle.title(null), '');
      final long = NovelCoverStyle.title('word ' * 30);
      expect(long.runes.length, lessThanOrEqualTo(70));
      expect(long, endsWith('…'));
    });
  });
}
