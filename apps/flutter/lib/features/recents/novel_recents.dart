/// The Recents tab in the Novels mode (iOS `NovelRecentsView`): a History | Updates picker; History is the last
/// chapter read of each novel, newest first, Updates the chapters library updates found. Both open the reader at that
/// chapter.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import '../library/library_modes.dart' show LibraryMode;
import 'recents_options.dart' show RecentsOptionKeys;
import 'recently_added_row.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/novel_repository.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../domain/novels/novel_reading.dart';
import '../browse/sources_screen.dart' show BrowseSegmentedControl;
import '../../l10n/l10n.dart';
import '../novels/library/novel_components.dart';
import '../novels/novels_routes.dart';
import '../search/search_widgets.dart' show InsetSection;
import 'recents_logic.dart' show RelativeDateText;

/// Chapters library updates found in library novels, newest first, live (iOS `novelUpdates()`).
final novelUpdatesProvider = StreamProvider<List<NovelUpdate>>((ref) {
  final repository = ref.watch(novelRepositoryProvider);
  return repository.db.watch({'novel', 'novel_chapter'}, () => repository.updates());
});

/// A History row's status line: "Finished" or the chapter's percent, then when it was read ("42% · 2 hours ago").
String novelRecentStatus(NovelRecent item, {DateTime? now, L10n? l10n}) {
  final s = l10n ?? currentL10n();
  // iOS `Date.formatted(.relative(presentation: .named))`.
  final when = RelativeDateText.format(DateTime.fromMillisecondsSinceEpoch(item.lastRead), now ?? DateTime.now(), rounded: true, l10n: s);
  final progress = item.chapterRead ? s.recentsNovelFinished : NovelReadingMath.percentLabel(item.chapterProgress);
  return [?progress, when].join(' · ');
}

/// The body under the toolbar: the large title, the picker, then the list. As iOS `NovelRecentsView` puts the
/// segmented picker in a VStack above the List, the title and picker stay put while the rows scroll beneath them.
class NovelRecentsBody extends ConsumerStatefulWidget {
  const NovelRecentsBody({super.key, required this.largeTitle});

  /// The page's large title ("Recents").
  final Widget largeTitle;

  @override
  ConsumerState<NovelRecentsBody> createState() => _NovelRecentsBodyState();
}

class _NovelRecentsBodyState extends ConsumerState<NovelRecentsBody> {
  bool _showUpdates = false;

  void _open(NovelRecordId target) => context.push(NovelRoutes.reader(target.novelId, target.chapterId));

  @override
  Widget build(BuildContext context) {
    final picker = Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.l, Spacing.l, 8),
        child: Semantics(
          label: context.l10n.recentsShow,
          child: BrowseSegmentedControl(
            selected: _showUpdates ? 1 : 0,
            labels: [context.l10n.recentsViewTypeHistory, context.l10n.recentsViewTypeUpdates],
            onChanged: (i) => setState(() => _showUpdates = i == 1),
          ),
        ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.largeTitle,
        if (ref.watch(boolSettingProvider(RecentsOptionKeys.showRecentlyAdded)))
          RecentlyAddedRow(
            mode: LibraryMode.novels,
            entries: ref.watch(recentlyAddedProvider(LibraryMode.novels)).value ?? const [],
          ),
        picker,
        Expanded(
          child: CustomScrollView(
            key: ValueKey(_showUpdates),
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              ...(_showUpdates ? _updates(context) : _history(context)),
              SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 90)),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _empty(IconData icon, String title, String message) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: EmptyStateView(icon: icon, title: title, message: message)),
        ),
      ];

  List<Widget> _updates(BuildContext context) {
    final updates = ref.watch(novelUpdatesProvider).value ?? const <NovelUpdate>[];
    if (updates.isEmpty) {
      return _empty(CupertinoIcons.sparkles, context.l10n.recentsNoNewChapters, context.l10n.recentsNoNewChaptersMessage);
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: InsetSection(
            separatorIndent: Spacing.l + 48 + 12,
            children: [
              for (final item in updates)
                if (item.novel.id case final id?)
                  _NovelRecentRow(
                    novel: item,
                    title: item.novel.title,
                    chapter: item.chapterName,
                    chapterDimmed: item.chapterRead,
                    caption: RelativeDateText.format(
                      DateTime.fromMillisecondsSinceEpoch(item.fetched),
                      DateTime.now(),
                      rounded: true,
                      l10n: context.l10n,
                    ),
                    onTap: () => _open((novelId: id, chapterId: item.chapterId)),
                  ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _history(BuildContext context) {
    final recents = ref.watch(novelRecentsProvider);
    final items = recents.value;
    if (items == null) {
      // A redacted placeholder while the first load runs (iOS `.redacted(reason: .placeholder)`).
      final fill = context.palette.onSurface.withValues(alpha: 0.12);
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ExcludeSemantics(
              child: InsetSection(
                children: [
                  for (var i = 0; i < 6; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 13),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: 190,
                          height: 14,
                          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ];
    }
    if (items.isEmpty) {
      return _empty(CupertinoIcons.clock, context.l10n.recentsNothingRead, context.l10n.recentsNothingReadMessage);
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: InsetSection(
            separatorIndent: Spacing.l + 48 + 12,
            children: [
              for (final item in items)
                if (item.novel.id case final id?)
                  _NovelRecentRow(
                    novel: item,
                    title: item.novel.title,
                    chapter: item.chapterName,
                    chapterDimmed: true,
                    muted: true,
                    caption: novelRecentStatus(item, l10n: context.l10n),
                    onTap: () => _open((novelId: id, chapterId: item.chapterId)),
                  ),
            ],
          ),
        ),
      ),
    ];
  }
}

typedef NovelRecordId = ({int novelId, int chapterId});

/// One row: the cover (48 wide), the title (medium, up to two lines), the chapter and a caption; a `NavigationLink`
/// row, with its chevron.
class _NovelRecentRow extends StatelessWidget {
  const _NovelRecentRow({
    required this.novel,
    required this.title,
    required this.chapter,
    required this.chapterDimmed,
    this.muted = false,
    required this.caption,
    required this.onTap,
  });

  /// The [NovelRecent] or [NovelUpdate] the row shows.
  final Object novel;
  final String title;
  final String chapter;

  /// The chapter line dimmed: History's always (muted), Updates' once read (secondary).
  final bool chapterDimmed;

  /// History's muted colour for the dimmed chapter line rather than the secondary one.
  final bool muted;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final record = switch (novel) {
      NovelRecent(:final novel) => novel,
      NovelUpdate(:final novel) => novel,
      _ => null,
    };
    return Semantics(
      button: true,
      label: '$title, $chapter, $caption',
      excludeSemantics: true,
      child: PressableRow(
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(width: 48, child: record == null ? null : NovelCover.novel(record, radius: 4)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.medium.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 3),
                  Text(
                    chapter,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.subheadline.copyWith(
                      color: !chapterDimmed ? palette.onSurface : (muted ? context.novelsMuted : palette.secondaryText),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(caption, style: IosType.caption.copyWith(color: context.novelsMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
          ],
        ),
      ),
    );
  }
}
