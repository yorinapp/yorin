import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/panel_detection.dart';
import 'package:yorin/features/reader/reader_items.dart';
import 'package:yorin/features/reader/reader_transitions.dart';
import 'package:yorin/features/reader/spreads.dart';
import 'package:yorin/features/reader/webtoon_viewer.dart';

void main() {
  group('chapter web page (iOS ReaderModel.webURL)', () {
    test('relative chapter URLs are completed with the site', () {
      expect(chapterWebUrl('/chapter/41', 'https://example.org').toString(), 'https://example.org/chapter/41');
      expect(chapterWebUrl('chapter/41', 'https://example.org/').toString(), 'https://example.org/chapter/41');
      expect(chapterWebUrl('https://other.org/c/1', null).toString(), 'https://other.org/c/1');
      expect(chapterWebUrl('/chapter/41', null), isNull);
      expect(chapterWebUrl('/chapter/41', ''), isNull);
    });
  });

  group('reader items', () {
    const items = <ReaderItem>[
      PageItem(chapter: 3, index: 0, page: ReaderPage(index: 0, url: 'a')),
      PageItem(chapter: 3, index: 1, page: ReaderPage(index: 1, url: 'b')),
      TransitionItem(from: 3, to: 2),
      PageItem(chapter: 2, index: 0, page: ReaderPage(index: 0, url: 'c')),
      TransitionItem(from: 2, to: 1),
    ];

    test('positions, pages of a chapter and preloading across the transition', () {
      expect(ReaderItems.positionOf(items, 2, 0), 3);
      expect(ReaderItems.positionOf(items, 1, 0), isNull);
      expect(ReaderItems.pagesOf(items, 3).map((p) => p.url), ['a', 'b']);
      expect(ReaderItems.ahead(items, 1, 5).map((p) => p.url), ['c']);
    });

    test('a transition is never paired into a spread, so the next chapter starts on its own', () {
      final units = [
        for (var i = 0; i < items.length; i++)
          switch (items[i]) {
            PageItem(:final chapter) => SpreadUnit(index: i, chapter: chapter),
            TransitionItem() => SpreadUnit(index: i),
          },
      ];
      final spreads = SpreadLayout.pair(units, shift: false);
      expect(spreads.map((s) => s.pages), [
        [0, 1],
        [2],
        [3],
        [4],
      ]);
    });
  });

  group('long strip scrolling (iOS StripScrolling)', () {
    test('a tap scrolls three quarters of a screen, less when zoomed in', () {
      expect(WebtoonViewer.tapTarget(offset: 100, viewport: 800, maxOffset: 5000, forward: true), 700);
      expect(WebtoonViewer.tapTarget(offset: 100, viewport: 800, maxOffset: 5000, forward: true, zoom: 2), 400);
      expect(WebtoonViewer.tapTarget(offset: 100, viewport: 800, maxOffset: 5000, forward: false), 0);
    });

    test('a fling goes at most 2.5 screens', () {
      expect(WebtoonViewer.flingTarget(offset: 0, proposed: 10000, viewport: 800, transitions: const []), 2000);
      expect(WebtoonViewer.flingTarget(offset: 5000, proposed: 0, viewport: 800, transitions: const []), 3000);
    });

    test('a fling stops at a transition still loading', () {
      // Below the screen: it stops with the transition's top at the bottom edge.
      expect(WebtoonViewer.flingTarget(offset: 0, proposed: 1900, viewport: 800, transitions: const [(1500, 1676)]), 700);
      // On screen already: it may reach the end of the card, no further.
      expect(WebtoonViewer.flingTarget(offset: 1000, proposed: 2900, viewport: 800, transitions: const [(1500, 1676)]), 1676);
    });
  });

  group('transitions (iOS ChapterHandoff, TransitionView)', () {
    test('short names and the next line', () {
      expect(ChapterHandoff.shortName(41, 'Chapter 41'), 'Ch 41');
      expect(ChapterHandoff.shortName(41.5, 'x'), 'Ch 41.5');
      expect(ChapterHandoff.shortName(-1, 'Oneshot'), 'Oneshot');
      expect(
        ChapterHandoff.nextLine(next: 'Ch 41', availability: HandoffAvailability.downloaded, pages: 64, estimate: '~6 min'),
        'Next: Ch 41 · Downloaded · 64 pages · ~6 min',
      );
      expect(ChapterHandoff.nextLine(next: 'Ch 41', availability: HandoffAvailability.online), 'Next: Ch 41 · Not downloaded');
      expect(
        ChapterHandoff.nextLine(next: 'Ch 41', availability: HandoffAvailability.onDevice, pages: 64),
        'Next: Ch 41 · On device · 64 pages',
      );
      expect(ChapterHandoff.nextLine(availability: HandoffAvailability.online), 'No next chapter');
      expect(ChapterHandoff.finishedLine('Ch 40'), 'Finished Ch 40');
    });

    test('missing chapters may be missing', () {
      expect(missingLine(1), '1 chapter may be missing');
      expect(missingLine(3), '3 chapters may be missing');
      const from = SourceChapter(url: '/1', name: '1', chapterNumber: 1);
      const to = SourceChapter(url: '/4', name: '4', chapterNumber: 4);
      expect(missingChapters(from: from, to: to), 2);
    });
  });

  group('panel detection (iOS PanelDetector)', () {
    /// A white page with dark panels at [rects] (pixel boxes).
    Uint8List page(int w, int h, List<(int, int, int, int)> rects) {
      final gray = Uint8List(w * h)..fillRange(0, w * h, 255);
      for (final (x, y, rw, rh) in rects) {
        for (var yy = y; yy < y + rh; yy++) {
          for (var xx = x; xx < x + rw; xx++) {
            gray[yy * w + xx] = 20;
          }
        }
      }
      return gray;
    }

    test('two rows of panels read top to bottom, a row right to left in manga mode', () {
      // Top row: two panels side by side; bottom: one wide panel.
      final gray = page(200, 300, [(10, 10, 85, 130), (105, 10, 85, 130), (10, 160, 180, 130)]);
      final ltr = PanelDetector.panels(gray, 200, 300, rightToLeft: false);
      expect(ltr.length, 3);
      expect(ltr[0].left, lessThan(ltr[1].left));
      expect(ltr[2].top, greaterThan(ltr[0].top));
      final rtl = PanelDetector.panels(gray, 200, 300, rightToLeft: true);
      expect(rtl[0].left, greaterThan(rtl[1].left));
    });

    test('a page without gutters is one panel', () {
      final gray = page(100, 100, [(0, 0, 100, 100)]);
      expect(PanelDetector.panels(gray, 100, 100, rightToLeft: false), PanelDetector.wholePage);
    });
  });
}
