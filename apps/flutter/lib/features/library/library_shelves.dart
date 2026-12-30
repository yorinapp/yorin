/// The rows of the Library's overview besides Continue reading (iOS `LibraryShelfRows.swift`, `LibraryUpNext.swift`,
/// `SmartShelves.swift`, `UpNextLogic`): Up next, the Binge queue and the smart shelves, with the rules that pick
/// their series.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/tracking/tracking_manager.dart' show trackingManagerProvider;
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/yorin_menu.dart';
import '../habits/habits_navigation.dart' show openBingeQueue;
import '../habits/personal_store.dart' show SeriesKey, personalProvider;
import '../recents/recent_row.dart' show openRecentChapter;
import '../recents/recents_logic.dart' show visibleChapters;
import '../../l10n/l10n.dart';
import '../settings/library_sections.dart';
import 'library_cells.dart';

// MARK: Rules

/// The library's automatic, read-only shelves: rows of series picked by how far along they are (iOS `SmartShelf`).
enum SmartShelf {
  caughtUp(LibrarySection.caughtUp),
  newChapters(LibrarySection.newChapters),
  untouched(LibrarySection.untouched),
  almostFinished(LibrarySection.almostFinished);

  const SmartShelf(this.section);

  /// The section showing this shelf.
  final LibrarySection section;

  static SmartShelf? of(LibrarySection section) {
    for (final s in values) {
      if (s.section == section) return s;
    }
    return null;
  }
}

abstract final class SmartShelfLogic {
  static const day = 86400000;

  /// Series not opened for this long are "untouched".
  static const untouchedDays = 30;

  /// The share of chapters read that makes a series "almost finished".
  static const almostFinishedShare = 0.8;
  static const limit = 20;

  static bool matches(LibraryManga item, SmartShelf shelf, {required int now}) => switch (shelf) {
        SmartShelf.caughtUp => item.totalChapters > 0 && item.read > 0 && item.unread == 0,
        // Started, with chapters that arrived after the last read.
        SmartShelf.newChapters => item.lastRead > 0 && item.unread > 0 && item.latestFetch > item.lastRead,
        // Chapters left and nothing read for a month; never-started series count from when they were added.
        SmartShelf.untouched => () {
            final since = lastTouched(item);
            return item.unread > 0 && since > 0 && now - since >= untouchedDays * day;
          }(),
        SmartShelf.almostFinished => item.unread > 0 && item.totalChapters > 0 && share(item) >= almostFinishedShare,
      };

  static double share(LibraryManga item) => item.totalChapters > 0 ? item.read / item.totalChapters : 0;

  static int lastTouched(LibraryManga item) => item.lastRead > 0 ? item.lastRead : item.manga.dateAdded;

  /// The shelf's series, in the order that suits it, at most [limit].
  static List<LibraryManga> items(List<LibraryManga> items, SmartShelf shelf, {required int now, int limit = limit}) {
    final matching = [for (final i in items) if (matches(i, shelf, now: now)) i];
    switch (shelf) {
      case SmartShelf.caughtUp:
        matching.sort((a, b) => b.lastRead.compareTo(a.lastRead));
      case SmartShelf.newChapters:
        matching.sort((a, b) => b.latestFetch.compareTo(a.latestFetch));
      case SmartShelf.untouched:
        // The longest forgotten first.
        matching.sort((a, b) => lastTouched(a).compareTo(lastTouched(b)));
      case SmartShelf.almostFinished:
        // The closest to the end first.
        matching.sort((a, b) => share(a) != share(b) ? share(b).compareTo(share(a)) : a.unread.compareTo(b.unread));
    }
    return matching.take(limit).toList();
  }
}

/// A series in the up next row: the chapter to open and how many chapters arrived since it was last read.
class UpNextEntry {
  const UpNextEntry({required this.item, required this.next, required this.newChapters});
  final LibraryManga item;
  final ChapterRecord next;

  /// The unread chapters fetched after the last read.
  final List<ChapterRecord> newChapters;

  int get id => item.id;
  int get newCount => newChapters.length;

  /// When the newest of the new chapters was fetched.
  int get newestFetch => newChapters.fold(0, (m, c) => c.dateFetch > m ? c.dateFetch : m);
}

/// Picks the up next row: series read in the last few days that have unread chapters fetched after the last read.
abstract final class UpNextLogic {
  /// Series that might qualify, before their chapters are looked at.
  static List<LibraryManga> candidates(List<LibraryManga> items, {required int now, required int days}) {
    final cutoff = now - days * 86400000;
    return [
      for (final i in items)
        if (i.lastRead > 0 && i.lastRead >= cutoff && i.unread > 0 && i.latestFetch > i.lastRead) i,
    ];
  }

  /// The row, newest arrivals first. [chapters] holds each candidate's chapters.
  static List<UpNextEntry> entries(
    List<LibraryManga> items, {
    required Map<int, List<ChapterRecord>> chapters,
    required int now,
    required int days,
    int limit = 12,
  }) {
    final entries = <UpNextEntry>[];
    for (final item in candidates(items, now: now, days: days)) {
      final list = visibleChapters(chapters[item.id] ?? const [], item.manga);
      final fresh = [for (final c in list) if (!c.read && c.dateFetch > item.lastRead) c];
      final next = nextChapter(list);
      if (fresh.isEmpty || next == null) continue;
      entries.add(UpNextEntry(item: item, next: next, newChapters: fresh));
    }
    entries.sort((a, b) => a.newestFetch != b.newestFetch
        ? b.newestFetch.compareTo(a.newestFetch)
        : b.item.lastRead.compareTo(a.item.lastRead));
    return entries.take(limit).toList();
  }

  /// The first unread chapter after the furthest one read, in reading order (source order 0 is the newest), or the
  /// first unread one when nothing after it is left.
  static ChapterRecord? nextChapter(List<ChapterRecord> chapters) {
    final reading = [...chapters]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
    final furthest = reading.lastIndexWhere((c) => c.read);
    if (furthest >= 0) {
      for (final c in reading.skip(furthest + 1)) {
        if (!c.read) return c;
      }
    }
    for (final c in reading) {
      if (!c.read) return c;
    }
    return null;
  }
}

/// The up next row's series while its section is on (iOS `LibraryModel.upNext`).
final libraryUpNextProvider = Provider<List<UpNextEntry>>((ref) {
  final sections = ref.watch(librarySectionsProvider);
  if (!sections.isOn(LibrarySection.upNext)) return const [];
  final items = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
  final now = DateTime.now().millisecondsSinceEpoch;
  final candidates = UpNextLogic.candidates(items, now: now, days: sections.upNextDays);
  if (candidates.isEmpty) return const [];
  final chapters = ref.watch(chapterRepositoryProvider).chaptersOfMany([for (final c in candidates) c.id]);
  return UpNextLogic.entries(candidates, chapters: chapters, now: now, days: sections.upNextDays);
});

/// Queued library series in the queue's order (iOS `BingeQueueView.queued`).
List<LibraryManga> queuedLibraryItems(List<SeriesKey> queue, List<LibraryManga> items) {
  final byKey = {for (final i in items) SeriesKey.manga(i.manga): i};
  return [for (final key in queue) ?byKey[key]];
}

/// "Add to queue" or "Remove from queue" (iOS `BingeQueueButton`): the first series queued brings the queue's
/// library row back if it was hidden.
YorinMenuAction bingeQueueMenuAction(WidgetRef ref, MangaRecord manga, L10n l10n) {
  final key = SeriesKey.manga(manga);
  final personal = ref.read(personalProvider);
  if (personal.isQueued(key)) {
    return YorinMenuAction(
      label: l10n.libraryRemoveFromQueue,
      icon: CupertinoIcons.text_badge_minus,
      symbol: 'text.badge.minus',
      onTap: () {
        HapticFeedback.lightImpact();
        ref.read(personalProvider.notifier).removeFromQueue(key);
      },
    );
  }
  return YorinMenuAction(
    label: l10n.libraryAddToQueue,
    icon: CupertinoIcons.text_badge_plus,
    symbol: 'text.badge.plus',
    onTap: () {
      HapticFeedback.lightImpact();
      if (ref.read(personalProvider).queue.isEmpty) {
        ref.read(librarySectionsProvider.notifier).setOn(LibrarySection.queue, true);
      }
      ref.read(personalProvider.notifier).toggleQueued(key);
    },
  );
}

// MARK: Rows

/// The title above one of the library's horizontal rows (iOS `LibraryRowHeader`): title3 bold, 6 points above.
class LibraryRowHeader extends StatelessWidget {
  const LibraryRowHeader({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Semantics(header: true, child: Text(title, style: IosType.title3.bold.copyWith(color: context.palette.onSurface))),
    );
    if (trailing == null) return text;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [Expanded(child: text), trailing!],
    );
  }
}

/// A horizontal row of library cards that open the series, each with the queue in its menu (iOS
/// `LibraryCardScroller`).
class LibraryCardScroller extends ConsumerWidget {
  const LibraryCardScroller({super.key, required this.items, required this.titleOf, required this.onOpen, this.subtitle, this.queueMenu = true});
  final List<LibraryManga> items;

  /// Off for Continue reading: iOS draws those cards as plain NavigationLinks with no context menu.
  final bool queueMenu;
  final String Function(LibraryManga) titleOf;
  final ValueChanged<LibraryManga> onOpen;
  final String? Function(LibraryManga)? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            for (final item in items)
              if (!queueMenu)
                ContinueReadingCard(key: ValueKey(item.id), item: item, title: titleOf(item), subtitle: subtitle?.call(item), onTap: () => onOpen(item))
              else
              YorinContextMenu(
                key: ValueKey(item.id),
                cornerRadius: 8,
                iconTint: context.palette.primary,
                entries: () => [bingeQueueMenuAction(ref, item.manga, context.l10n)],
                child: ContinueReadingCard(item: item, title: titleOf(item), subtitle: subtitle?.call(item), onTap: () => onOpen(item)),
              ),
          ],
        ),
      );
}

/// A smart shelf (iOS `SmartShelfRow`): its series as continue reading cards, with a line that suits the shelf.
class SmartShelfRow extends StatelessWidget {
  const SmartShelfRow({super.key, required this.shelf, required this.items, required this.titleOf, required this.onOpen});
  final SmartShelf shelf;
  final List<LibraryManga> items;
  final String Function(LibraryManga) titleOf;
  final ValueChanged<LibraryManga> onOpen;

  /// The shelf's own line under a title, or null for "N chapters left".
  static String? subtitle(SmartShelf shelf, LibraryManga item, {required int now, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    switch (shelf) {
      case SmartShelf.caughtUp:
        return s.libraryShelfAllRead(item.totalChapters);
      case SmartShelf.newChapters || SmartShelf.almostFinished:
        return null;
      case SmartShelf.untouched:
        final days = (now - SmartShelfLogic.lastTouched(item)) ~/ SmartShelfLogic.day;
        return item.lastRead > 0 ? s.libraryShelfReadDaysAgo(days) : s.libraryShelfAddedDaysAgo(days);
    }
  }

  /// The row's widgets (header and cards), empty when the shelf has nothing.
  static List<Widget> children({
    required SmartShelf shelf,
    required List<LibraryManga> items,
    required String Function(LibraryManga) titleOf,
    required ValueChanged<LibraryManga> onOpen,
    L10n? l10n,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final shelved = SmartShelfLogic.items(items, shelf, now: now);
    if (shelved.isEmpty) return const [];
    return [
      LibraryRowHeader(title: shelf.section.title),
      LibraryCardScroller(items: shelved, titleOf: titleOf, onOpen: onOpen, subtitle: (i) => subtitle(shelf, i, now: now, l10n: l10n)),
    ];
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: children(shelf: shelf, items: items, titleOf: titleOf, onOpen: onOpen),
      );
}

/// The binge queue in the library (iOS `BingeQueueRow`): queued library series in the reader's order, with a link
/// to reorder them.
abstract final class BingeQueueRow {
  static List<Widget> children(
    BuildContext context, {
    required List<LibraryManga> queued,
    required String Function(LibraryManga) titleOf,
    required ValueChanged<LibraryManga> onOpen,
  }) {
    if (queued.isEmpty) return const [];
    final palette = context.palette;
    return [
      LibraryRowHeader(
        title: LibrarySection.queue.title,
        trailing: Semantics(
          button: true,
          label: context.l10n.libraryEditBingeQueue,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => openBingeQueue(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(context.l10n.commonEdit, style: IosType.subheadline.copyWith(color: palette.primary)),
            ),
          ),
        ),
      ),
      LibraryCardScroller(items: queued, titleOf: titleOf, onOpen: onOpen),
    ];
  }
}

/// The library's up next row (iOS `UpNextRow`): new chapters of series read lately. Tapping a card opens the reader
/// at the next chapter; holding it offers the series and marking chapters read.
abstract final class UpNextRow {
  static List<Widget> children(
    BuildContext context,
    WidgetRef ref, {
    required List<UpNextEntry> entries,
    required String Function(LibraryManga) titleOf,
    required ValueChanged<LibraryManga> onOpen,
  }) {
    if (entries.isEmpty) return const [];
    void markRead(List<ChapterRecord> chapters) {
      HapticFeedback.lightImpact();
      final ids = [for (final c in chapters) ?c.id];
      if (ids.isEmpty) return;
      ref.read(chapterRepositoryProvider).setRead(ids, true);
      ref.read(trackingManagerProvider.notifier).chaptersMarkedRead(chapters);
    }

    return [
      LibraryRowHeader(title: context.l10n.libraryUpNext),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            for (final entry in entries)
              YorinContextMenu(
                key: ValueKey(entry.id),
                cornerRadius: 8,
                iconTint: context.palette.primary,
                entries: () => [
                  YorinMenuAction(label: context.l10n.libraryOpenSeries, icon: CupertinoIcons.book, symbol: 'book', onTap: () => onOpen(entry.item)),
                  YorinMenuAction(
                    label: context.l10n.libraryMarkChapterRead(entry.next.name),
                    icon: CupertinoIcons.eye,
                    symbol: 'eye',
                    onTap: () => markRead([entry.next]),
                  ),
                  if (entry.newCount > 1)
                    YorinMenuAction(
                      label: context.l10n.libraryMarkNewChaptersRead(entry.newCount),
                      icon: CupertinoIcons.eye_fill,
                      symbol: 'eye.fill',
                      onTap: () => markRead(entry.newChapters),
                    ),
                ],
                child: UpNextCard(
                  entry: entry,
                  title: titleOf(entry.item),
                  onTap: () => openRecentChapter(context, ref, entry.item.manga, entry.next),
                ),
              ),
          ],
        ),
      ),
    ];
  }
}

/// A series in the up next row (iOS `UpNextCard`): the cover with how many chapters are new, the title and the
/// chapter it opens at.
class UpNextCard extends ConsumerWidget {
  const UpNextCard({super.key, required this.entry, required this.title, required this.onTap});
  final UpNextEntry entry;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final width = (100 * MediaQuery.textScalerOf(context).scale(1)).clamp(100.0, 180.0);
    final caption = IosType.caption.semibold.copyWith(color: palette.onSurface, height: 1.2);
    return Semantics(
      button: true,
      label: title,
      value: context.l10n.libraryUpNextValue(entry.newCount, entry.next.name),
      hint: context.l10n.detailsOpensReaderHint,
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  CoverImage(url: entry.item.manga.thumbnailUrl, headers: sourceHeaders(ref, entry.item.manga.source)),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: ShapeDecoration(
                        color: palette.primary,
                        shape: const StadiumBorder(),
                        shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
                      ),
                      child: Text('+${entry.newCount}', style: IosType.caption2.bold.tabular.copyWith(color: palette.onPrimary)),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
                      child: const Icon(CupertinoIcons.play_fill, size: 10, color: Color(0xFFFFFFFF)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: caption.fontSize! * caption.height! * 2,
                      child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: caption),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      entry.next.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption2.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
