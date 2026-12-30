import 'dart:convert';
import 'dart:ui' show Color, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/features/habits/personal_store.dart';
import 'package:yorin/features/reader/long_capture.dart';
import 'package:yorin/features/reader/page_bookmarks.dart';
import 'package:yorin/features/reader/reader_capture.dart';
import 'package:yorin/features/reader/reader_minimal.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/stylised_shot.dart';

void main() {
  group('strip layout (iOS StripCapture)', () {
    const layout = StripLayout([100, 200, 100], gap: 10);

    test('tops, total and anchors round-trip', () {
      expect(layout.totalHeight, 420);
      expect(layout.top(1), 110);
      expect(layout.y(const StripAnchor(1, 0.5)), 210);
      expect(layout.anchor(210), const StripAnchor(1, 0.5));
    });

    test('a y in a gap belongs to the next page top', () {
      expect(layout.anchor(105), const StripAnchor(1, 0));
    });

    test('a selection keeps its minimum height inside the strip', () {
      final selection = layout.selection(400, 410, minHeight: 48);
      final range = layout.range(selection);
      expect(range.$2, 420);
      expect(range.$2 - range.$1, closeTo(48, 0.001));
    });

    test('a bottom at a page top does not take that page', () {
      const selection = StripSelection(StripAnchor(0, 0.5), StripAnchor(2, 0));
      expect(selection.pages, [0, 1]);
      expect(selection.span(0), (0.5, 1.0));
    });
  });

  group('stitch plan', () {
    test('scales pages to the widest, at most 1440', () {
      final plan = StitchPlan.make(
        const StripSelection(StripAnchor(0, 0.5), StripAnchor(1, 1)),
        const [Size(2000, 1000), Size(1000, 1000)],
      )!;
      expect(plan.width, 1440);
      expect(plan.slices.first.crop.top, 500);
      expect(plan.slices.first.destination.height, closeTo(360, 1));
      expect(plan.slices.last.destination.height, closeTo(1440, 1));
      expect(plan.truncated, isFalse);
    });

    test('stops at the maximum height and says where', () {
      final plan = StitchPlan.make(
        const StripSelection(StripAnchor(0, 0), StripAnchor(1, 1)),
        const [Size(1000, 10000), Size(1000, 10000)],
        maxWidth: 1000,
        maxHeight: 14400,
      )!;
      expect(plan.height, 14400);
      expect(plan.truncatedAt, const StripAnchor(1, 0.44));
    });

    test('pages of unknown size are left out; nothing drawn is null', () {
      expect(StitchPlan.make(StripSelection.page(0), const [null]), isNull);
    });

    test('pages labels', () {
      expect(ShotInfo.pagesLabel(5, 5, 40), 'Page 5 of 40');
      expect(ShotInfo.pagesLabel(5, 7, 40), 'Pages 5–7 of 40');
      expect(ShotInfo.pagesLabel(5, 7, 0), 'Pages 5–7');
    });

    test('long capture autoscroll speeds', () {
      expect(longCaptureAutoscrollSpeed(fingerY: 400, viewport: 800), 0);
      expect(longCaptureAutoscrollSpeed(fingerY: 0, viewport: 800), -22);
      expect(longCaptureAutoscrollSpeed(fingerY: 800, viewport: 800), 22);
    });

    test('the label tint falls back to white for a dark accent', () {
      expect(shotTint(const Color(0xFF000080)), const Color(0xFFFFFFFF));
      expect(shotTint(const Color(0xFFFFD60A)), const Color(0xFFFFD60A));
    });
  });

  group('page bookmarks (iOS PersonalStore)', () {
    test('iOS JSON shape round-trips', () {
      const json =
          '[{"id":"A1B2C3D4-0000-4000-8000-000000000000","series":"7\\n/manga/1","chapterURL":"/c/2","chapterName":"Ch. 2","page":4,"note":"Nice","created":1700000000000}]';
      final list = decodeBookmarks(json);
      expect(list.single.series, SeriesKey.of(7, '/manga/1'));
      expect(list.single.page, 4);
      expect(jsonDecode(encodeBookmarks(list)), jsonDecode(json));
    });

    test('one bookmark per page: saving again replaces it', () {
      final first = PageBookmark(id: 'a', series: SeriesKey.of(1, '/m'), chapterUrl: '/c', chapterName: 'C', page: 0, created: 1);
      final again = PageBookmark(id: 'b', series: SeriesKey.of(1, '/m'), chapterUrl: '/c', chapterName: 'C', page: 0, note: 'x', created: 2);
      expect(PageBookmarksNotifier.adding([first], again), [again]);
    });

    test('sorted in reading order, unlisted chapters last', () {
      ChapterRecord chapter(String url, int order) => ChapterRecord(mangaId: 1, url: url, name: url, sourceOrder: order);
      PageBookmark mark(String chapter, int page) =>
          PageBookmark(id: '$chapter$page', series: SeriesKey.of(1, '/m'), chapterUrl: chapter, chapterName: chapter, page: page, created: 0);
      final sorted = PageBookmarkLogic.sorted(
        [mark('/new', 1), mark('/gone', 0), mark('/old', 3), mark('/old', 1)],
        [chapter('/new', 0), chapter('/old', 1)],
      );
      expect([for (final b in sorted) b.id], ['/old1', '/old3', '/new1', '/gone0']);
    });

    test('kept under the synced personal key', () {
      expect(PersonalKeys.bookmarks.name, 'personal_page_bookmarks');
      expect(SettingKeys.byName['personal_page_bookmarks']?.synced, isTrue);
    });
  });

  group('reader settings parity', () {
    test('long tap uses the iOS key and syncs with the reader keys iOS syncs', () {
      expect(ReaderKeys.longTapActions.name, 'reader_long_tap');
      for (final name in ['reader_long_tap', 'crop_borders', 'navigate_pan', 'pref_image_scale_type_key', 'reader_webtoon_page_gap']) {
        expect(SettingKeys.byName[name]?.synced, isTrue, reason: name);
      }
    });

    test('shortcut availability', () {
      expect(ShortcutAction.longScreenshot.isAvailable(longStrip: false, hasPage: true), isFalse);
      expect(ShortcutAction.longScreenshot.isAvailable(longStrip: true, hasPage: false), isTrue);
      expect(ShortcutAction.selectText.isAvailable(longStrip: true, hasPage: false), isFalse);
      expect(ShortcutAction.stylisedScreenshot.isAvailable(longStrip: false, hasPage: false), isTrue);
    });

    test('Minimal chapter numbers carry up to two decimals', () {
      expect(minimalChapterNumber(10), '10');
      expect(minimalChapterNumber(10.5), '10.5');
      expect(minimalChapterNumber(10.333333), '10.33');
      expect(minimalChapterNumber(1234), '1,234');
    });
  });
}
