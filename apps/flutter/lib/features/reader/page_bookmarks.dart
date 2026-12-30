/// Page bookmarks (iOS `PageBookmark` in `PersonalStore`): a page of a chapter with an optional note, found again on
/// the series' page. Kept as one JSON list under `personal_page_bookmarks` in the iOS shape, so sync and backups
/// carry them with the other personal data.
library;

import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../habits/personal_store.dart';

class PageBookmark {
  const PageBookmark({
    required this.id,
    required this.series,
    required this.chapterUrl,
    required this.chapterName,
    required this.page,
    this.note = '',
    required this.created,
  });

  /// iOS keeps the note to `PersonalRating.noteLimit`.
  static const noteLimit = PersonalRating.noteLimit;

  final String id;
  final SeriesKey series;
  final String chapterUrl;
  final String chapterName;

  /// 0-based, as the reader counts pages.
  final int page;
  final String note;

  /// Milliseconds since 1970.
  final int created;

  bool isFor(SeriesKey key, String chapter, int pageIndex) => series == key && chapterUrl == chapter && page == pageIndex;

  /// Swift's synthesised `Codable` keys; every key is written, as Swift reads them all.
  Map<String, Object?> toJson() => {
        'id': id,
        'series': series.rawValue,
        'chapterURL': chapterUrl,
        'chapterName': chapterName,
        'page': page,
        'note': note,
        'created': created,
      };

  static PageBookmark? fromJson(Map<String, Object?> json) {
    final series = json['series'];
    final chapter = json['chapterURL'];
    final page = json['page'];
    if (series is! String || chapter is! String || page is! num) return null;
    return PageBookmark(
      id: (json['id'] as String?) ?? newUuid(),
      series: SeriesKey(series),
      chapterUrl: chapter,
      chapterName: (json['chapterName'] as String?) ?? '',
      page: page.toInt(),
      note: (json['note'] as String?) ?? '',
      created: (json['created'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PageBookmark &&
      other.id == id &&
      other.series == series &&
      other.chapterUrl == chapterUrl &&
      other.chapterName == chapterName &&
      other.page == page &&
      other.note == note &&
      other.created == created;

  @override
  int get hashCode => Object.hash(id, series, chapterUrl, chapterName, page, note, created);
}

List<PageBookmark> decodeBookmarks(String stored) {
  if (stored.isEmpty) return const [];
  try {
    return [
      for (final e in jsonDecode(stored) as List)
        if (e is Map) ?PageBookmark.fromJson(e.cast<String, Object?>()),
    ];
  } catch (_) {
    return const [];
  }
}

String encodeBookmarks(List<PageBookmark> list) => jsonEncode([for (final b in list) b.toJson()]);

/// iOS `PageBookmarkLogic`: in reading order, by chapter (oldest first, as the chapters' source order says), then
/// page. Bookmarks of chapters no longer listed go last.
abstract final class PageBookmarkLogic {
  static List<PageBookmark> sorted(List<PageBookmark> bookmarks, List<ChapterRecord> chapters) {
    final order = <String, int>{};
    for (final c in chapters) {
      order.putIfAbsent(c.url, () => c.sourceOrder);
    }
    const missing = -(1 << 62);
    return [...bookmarks]..sort((a, b) {
        final left = order[a.chapterUrl] ?? missing;
        final right = order[b.chapterUrl] ?? missing;
        return left != right ? right.compareTo(left) : a.page.compareTo(b.page);
      });
  }
}

/// The bookmarks, live: follows the settings store, so sync and restores show up.
class PageBookmarksNotifier extends Notifier<List<PageBookmark>> {
  /// Where the first Flutter builds kept them, read once into the shared key.
  static const _legacy = StringKey('reader_page_bookmarks', SettingKind.string, '', synced: false);

  @override
  List<PageBookmark> build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const [];
    final sub = store.changes.where((name) => name == PersonalKeys.bookmarks.name).listen((_) {
      final loaded = decodeBookmarks(store.get(PersonalKeys.bookmarks));
      if (!_same(loaded, state)) state = loaded;
    });
    ref.onDispose(sub.cancel);
    final legacy = store.get(_legacy);
    if (legacy.isNotEmpty) unawaited(_migrate(legacy));
    return decodeBookmarks(store.get(PersonalKeys.bookmarks));
  }

  static bool _same(List<PageBookmark> a, List<PageBookmark> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _migrate(String legacy) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    final old = <PageBookmark>[];
    try {
      for (final e in jsonDecode(legacy) as List) {
        if (e is! Map) continue;
        final source = e['sourceId'];
        final manga = e['mangaUrl'];
        final chapter = e['chapterUrl'];
        final page = e['page'];
        if (source is! num || manga is! String || chapter is! String || page is! num) continue;
        old.add(PageBookmark(
          id: newUuid(),
          series: SeriesKey.of(source.toInt(), manga),
          chapterUrl: chapter,
          chapterName: (e['chapterName'] as String?) ?? '',
          page: page.toInt(),
          note: (e['note'] as String?) ?? '',
          created: (e['created'] as num?)?.toInt() ?? 0,
        ));
      }
    } catch (_) {}
    var list = decodeBookmarks(store.get(PersonalKeys.bookmarks));
    for (final b in old) {
      list = adding(list, b);
    }
    await store.reset(_legacy);
    await _set(list);
  }

  List<PageBookmark> forSeries(SeriesKey series) => [for (final b in state) if (b.series == series) b];

  PageBookmark? find(SeriesKey series, String chapter, int page) {
    for (final b in state) {
      if (b.isFor(series, chapter, page)) return b;
    }
    return null;
  }

  /// One bookmark per page: saving again replaces the note (iOS `addBookmark`).
  static List<PageBookmark> adding(List<PageBookmark> list, PageBookmark bookmark) => [
        for (final b in list)
          if (!b.isFor(bookmark.series, bookmark.chapterUrl, bookmark.page)) b,
        bookmark,
      ];

  Future<void> add(PageBookmark bookmark) => _set(adding(state, bookmark));

  Future<void> remove(String id) => _set([for (final b in state) if (b.id != id) b]);

  Future<void> _set(List<PageBookmark> list) async {
    state = list;
    await ref.read(settingsStoreProvider).value?.set(PersonalKeys.bookmarks, encodeBookmarks(list));
  }
}

final pageBookmarksProvider = NotifierProvider<PageBookmarksNotifier, List<PageBookmark>>(PageBookmarksNotifier.new);

/// The series page's page bookmarks (iOS `PersonalDetailsRows.bookmarkRows`): a disclosure group "Page bookmarks
/// (n)", open at first; tapping a row opens its page, swiping it (or the Delete action) removes it.
class PageBookmarkRows extends ConsumerStatefulWidget {
  const PageBookmarkRows({super.key, required this.manga, required this.chapters, required this.onOpen});

  final MangaRecord manga;
  final List<ChapterRecord> chapters;

  /// Opens [ChapterRecord] on the given 0-based page.
  final void Function(ChapterRecord chapter, int page) onOpen;

  @override
  ConsumerState<PageBookmarkRows> createState() => _PageBookmarkRowsState();
}

class _PageBookmarkRowsState extends ConsumerState<PageBookmarkRows> {
  bool _expanded = true;

  void _open(PageBookmark bookmark) {
    final chapter = widget.chapters.where((c) => c.url == bookmark.chapterUrl).firstOrNull;
    if (chapter == null) return;
    widget.onOpen(chapter, bookmark.page);
  }

  @override
  Widget build(BuildContext context) {
    final key = SeriesKey.manga(widget.manga);
    final all = ref.watch(pageBookmarksProvider);
    final bookmarks = PageBookmarkLogic.sorted([for (final b in all) if (b.series == key) b], widget.chapters);
    if (bookmarks.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    final notifier = ref.read(pageBookmarksProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _expanded,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  Icon(CupertinoIcons.bookmark, size: 16, color: palette.primary),
                  Expanded(
                    child: Text(
                      context.l10n.readerPageBookmarksHeader(bookmarks.length),
                      style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.25 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(CupertinoIcons.chevron_right, size: 13, color: palette.primary),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_expanded)
          for (final bookmark in bookmarks)
            Dismissible(
              key: ValueKey(bookmark.id),
              direction: DismissDirection.endToStart,
              background: Container(
                color: CupertinoColors.systemRed.resolveFrom(context),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(CupertinoIcons.trash, color: CupertinoColors.white, size: 18),
                    Text(context.l10n.commonDelete, style: const TextStyle(color: CupertinoColors.white, fontSize: 12)),
                  ],
                ),
              ),
              onDismissed: (_) {
                HapticFeedback.selectionClick();
                unawaited(notifier.remove(bookmark.id));
              },
              child: Semantics(
                button: true,
                hint: context.l10n.readerPageBookmarkOpenHint,
                customSemanticsActions: {
                  CustomSemanticsAction(label: context.l10n.commonDelete): () => notifier.remove(bookmark.id),
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _open(bookmark),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 24, top: 6, bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          context.l10n.readerPageBookmarkRow(bookmark.chapterName, bookmark.page + 1),
                          style: IosType.subheadline.copyWith(color: palette.onSurface),
                        ),
                        if (bookmark.note.isNotEmpty)
                          Text(
                            bookmark.note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption.copyWith(color: palette.secondaryText),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
