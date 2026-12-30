/// What the viewers show (iOS `ReaderItem`, J2K's `ChapterTransition`): the pages of every chapter loaded so far,
/// in reading order, each chapter followed by its transition to the next. The next chapter's pages are appended
/// after the transition, so swiping or scrolling past it goes straight into the next chapter.
library;

import '../../domain/manga.dart';

sealed class ReaderItem {
  const ReaderItem();

  /// A stable key per item, for the viewers' widgets.
  String get id;
}

/// A page of the chapter at [chapter] (its index in `ReaderArgs.chapters`), [index] counted from 0 in its chapter.
final class PageItem extends ReaderItem {
  const PageItem({required this.chapter, required this.index, required this.page});
  final int chapter;
  final int index;
  final ReaderPage page;

  @override
  String get id => '$chapter-$index';
}

/// The end of the chapter at [from]; [to] is the next chapter to read, or null at the newest one.
final class TransitionItem extends ReaderItem {
  const TransitionItem({required this.from, this.to});
  final int from;
  final int? to;

  @override
  String get id => 'transition-$from';
}

abstract final class ReaderItems {
  /// The pages of [chapter] among [items], in order.
  static List<ReaderPage> pagesOf(List<ReaderItem> items, int chapter) => [
        for (final item in items)
          if (item is PageItem && item.chapter == chapter) item.page,
      ];

  /// The position of page [index] of [chapter], or null when it is not loaded.
  static int? positionOf(List<ReaderItem> items, int chapter, int index) {
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is PageItem && item.chapter == chapter && item.index == index) return i;
    }
    return null;
  }

  /// [items] without the transition that leads into [chapter] (its chapter is loaded behind it), when that is allowed:
  /// Android's "Always show chapter transition" off drops a transition whose next chapter is loaded and adjacent,
  /// unless chapters are missing between them ([hasGap]) or it is the item on screen at [position]. Returns [items]
  /// itself when nothing is dropped. Only a transition after [position] can go, so [position] stays valid.
  static List<ReaderItem> withoutSeamlessTransition(
    List<ReaderItem> items,
    int chapter, {
    required bool Function(int from, int to) hasGap,
    required int position,
  }) {
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! TransitionItem || item.to != chapter) continue;
      if (i <= position || hasGap(item.from, chapter)) return items;
      return [...items.sublist(0, i), ...items.sublist(i + 1)];
    }
    return items;
  }

  /// The pages after [position] (the next [count] of them, across chapters), for preloading.
  static List<ReaderPage> ahead(List<ReaderItem> items, int position, int count) => [
        for (var i = position + 1; i < items.length; i++)
          if (items[i] case PageItem(:final page)) page,
      ].take(count).toList();
}

/// A chapter's page on its source's site (iOS `ReaderModel.webURL(chapterURL:baseURL:)`): an absolute http(s) URL
/// as it is, a relative one completed with the site's address, as J2K's `getChapterUrl`. Null without a site.
Uri? chapterWebUrl(String chapterUrl, String? baseUrl) {
  if (chapterUrl.startsWith('http://') || chapterUrl.startsWith('https://')) return Uri.tryParse(chapterUrl);
  final base = baseUrl?.trim();
  if (base == null || base.isEmpty) return null;
  final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final path = chapterUrl.startsWith('/') ? chapterUrl : '/$chapterUrl';
  return Uri.tryParse(root + path);
}
