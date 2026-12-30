/// Personal top lists: user-named, ordered lists of series (iOS `TopListsView`, `TopListView`, `TopListPicker`,
/// `TopListMenu`, the naming alert). Create, rename, reorder, delete.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import 'habit_open.dart';
import 'habit_plan.dart';
import 'habit_widgets.dart';
import 'habits_navigation.dart';
import 'personal_store.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_alert.dart';

/// The alert naming a new top list or renaming one; saves it. [list] with an empty name is a new list.
Future<void> showTopListNaming(BuildContext context, WidgetRef ref, TopList list, {required bool isNew}) async {
  final controller = TextEditingController(text: list.name);
  final saved = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(isNew ? context.l10n.habitsNewTopList : context.l10n.habitsRenameList),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CupertinoTextField(controller: controller, placeholder: context.l10n.habitsListName, autofocus: true, textCapitalization: TextCapitalization.sentences),
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(false), child: Text(context.l10n.commonCancel)),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(dialog).pop(true), child: Text(context.l10n.commonSave)),
      ],
    ),
  );
  final name = controller.text.trim();
  controller.dispose();
  if (saved == true && name.isNotEmpty) {
    await ref.read(personalProvider.notifier).saveList(list.copyWith(name: name));
  }
}

class TopListsScreen extends ConsumerStatefulWidget {
  const TopListsScreen({super.key});

  @override
  ConsumerState<TopListsScreen> createState() => _TopListsScreenState();
}

class _TopListsScreenState extends ConsumerState<TopListsScreen> {
  bool _editing = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final lists = ref.watch(personalProvider.select((p) => p.lists));
    final notifier = ref.read(personalProvider.notifier);
    return InlineTitlePage(
      title: context.l10n.habitsTopLists,
      trailing: lists.isEmpty
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              onPressed: () => setState(() => _editing = !_editing),
              child: Text(_editing ? context.l10n.commonDone : context.l10n.commonEdit),
            ),
      child: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 32).plusBottomInset(context),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DecoratedBox(
              decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(10)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Column(
                  children: [
                    ReorderableList(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: lists.length,
                      onReorderItem: (from, to) => notifier.moveLists(from, to),
                      itemBuilder: (context, i) {
                        final list = lists[i];
                        return Dismissible(
                          key: ValueKey(list.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: const Color(0xFFFF3B30),
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            child: const Icon(CupertinoIcons.delete, color: Color(0xFFFFFFFF)),
                          ),
                          onDismissed: (_) => notifier.deleteList(list.id),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => openTopList(context, list.id),
                            onLongPress: () => showTopListNaming(context, ref, list, isNew: false),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: palette.card(dark: context.isDark),
                                border: Border(bottom: BorderSide(color: palette.separator, width: 0.5)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                child: Row(
                                  children: [
                                    Expanded(child: Text(list.name, style: IosType.body.copyWith(color: palette.onSurface))),
                                    Text('${list.series.length}', style: IosType.body.copyWith(color: palette.secondaryText)),
                                    const SizedBox(width: 8),
                                    if (_editing) ...[
                                      GestureDetector(
                                        onTap: () => showTopListNaming(context, ref, list, isNew: false),
                                        child: Icon(CupertinoIcons.pencil, size: 18, color: palette.primary),
                                      ),
                                      const SizedBox(width: 8),
                                      ReorderableDragStartListener(
                                        index: i,
                                        child: Icon(CupertinoIcons.line_horizontal_3, size: 20, color: palette.secondaryText),
                                      ),
                                    ] else
                                      Icon(CupertinoIcons.chevron_right, size: 13, color: palette.secondaryText),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => showTopListNaming(context, ref, TopList.create(), isNew: true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          spacing: 8,
                          children: [
                            Icon(CupertinoIcons.add, size: 18, color: palette.primary),
                            Text(context.l10n.habitsNewList, style: IosType.body.copyWith(color: palette.primary)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
            child: Text(context.l10n.habitsTopListsFooter, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ),
        ],
      ),
    );
  }
}

/// One top list: its series in rank order. Drag to rerank, swipe to remove, add from the library.
class TopListScreen extends ConsumerWidget {
  const TopListScreen({super.key, required this.listId});

  final String listId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final list = ref.watch(personalProvider.select((p) => p.list(listId)));
    final personal = ref.watch(personalProvider);
    final notifier = ref.read(personalProvider.notifier);
    final resolved = ref.watch(resolvedSeriesProvider(list?.series ?? const []));
    if (list == null) return InlineTitlePage(title: context.l10n.habitsTopList, child: const SizedBox.shrink());
    return InlineTitlePage(
      title: list.name,
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        onPressed: () => showTopListNaming(context, ref, list, isNew: false),
        child: Text(context.l10n.habitsRename),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 32).plusBottomInset(context),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DecoratedBox(
              decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(10)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Column(
                  children: [
                    ReorderableList(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: list.series.length,
                      onReorderItem: (from, to) =>
                          notifier.saveList(list.copyWith(series: BingeQueueLogic.moving(list.series, from, to))),
                      itemBuilder: (context, rank) {
                        final key = list.series[rank];
                        final s = resolved[key];
                        final score = personal.rating(key).score;
                        return Dismissible(
                          key: ValueKey('${list.id}-${key.rawValue}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: const Color(0xFFFF3B30),
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            child: const Icon(CupertinoIcons.delete, color: Color(0xFFFFFFFF)),
                          ),
                          onDismissed: (_) => notifier.saveList(list.copyWith(series: BingeQueueLogic.removing(key, list.series))),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette.card(dark: context.isDark),
                              border: Border(bottom: BorderSide(color: palette.separator, width: 0.5)),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              child: s == null
                                  ? Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      child: Text(context.l10n.habitsSeriesNotFound, style: IosType.body.copyWith(color: palette.secondaryText)),
                                    )
                                  : Row(
                                      spacing: 10,
                                      children: [
                                        SizedBox(width: 24, child: Text('${rank + 1}', style: IosType.headline.tabular.copyWith(color: palette.secondaryText))),
                                        Expanded(
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => openSeries(context, s.manga),
                                            child: SeriesRow(
                                              title: s.manga.title,
                                              sourceId: s.manga.source,
                                              coverUrl: s.manga.thumbnailUrl,
                                              subtitle: score == null ? null : context.l10n.habitsYourScore(score),
                                            ),
                                          ),
                                        ),
                                        ReorderableDragStartListener(
                                          index: rank,
                                          child: Icon(CupertinoIcons.line_horizontal_3, size: 20, color: palette.secondaryText),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // `.sheet { TopListPicker }` (`TopListsView.swift`): a page sheet.
                      onTap: () => showPageSheet<void>(context, (_) => TopListPicker(listId: listId)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          spacing: 8,
                          children: [
                            Icon(CupertinoIcons.add, size: 18, color: palette.primary),
                            Text(context.l10n.habitsAddSeries, style: IosType.body.copyWith(color: palette.primary)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks library series to add to a top list; already listed ones show a checkmark. iOS `TopListPicker`: a
/// `NavigationStack` `List` with `.searchable("Search library")`, the inline title "Add series" and Done
/// (`.confirmationAction`) on the sheet's toolbar; each toggle plays the selection haptic.
class TopListPicker extends ConsumerStatefulWidget {
  const TopListPicker({super.key, required this.listId});

  final String listId;

  @override
  ConsumerState<TopListPicker> createState() => _TopListPickerState();
}

class _TopListPickerState extends ConsumerState<TopListPicker> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final library = ref.watch(libraryProvider).value ?? const [];
    final listed = ref.watch(personalProvider.select((p) => p.list(widget.listId)?.series.toSet() ?? <SeriesKey>{}));
    final q = _query.text.trim().toLowerCase();
    final items = [for (final i in library) if (q.isEmpty || i.manga.title.toLowerCase().contains(q)) i];
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        middle: Text(context.l10n.habitsAddSeries),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
        ),
      ),
      child: DefaultTextStyle(
        style: IosType.body.copyWith(color: palette.onSurface, decoration: TextDecoration.none),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SearchFieldRow(
                controller: _query,
                placeholder: context.l10n.habitsSearchLibrary,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: Spacing.m)),
            SliverGroupedList(
              itemCount: items.length,
              separatorIndent: Spacing.l + 40 + Spacing.m,
              itemBuilder: (context, i) {
                final item = items[i];
                final key = SeriesKey.manga(item.manga);
                final on = listed.contains(key);
                return Semantics(
                  button: true,
                  selected: on,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      Haptics.play(HapticEvent.selection);
                      ref.read(personalProvider.notifier).toggleInList(key, widget.listId);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: SeriesRow(
                              title: item.manga.title,
                              sourceId: item.manga.source,
                              coverUrl: item.manga.thumbnailUrl,
                            ),
                          ),
                          Icon(
                            on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                            color: on ? palette.primary : palette.secondaryText,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}

/// "Add to top list" for the details page: each list, ticked when the series is on it, and a new one.
class TopListMenuButton extends ConsumerWidget {
  const TopListMenuButton({super.key, required this.manga});

  final MangaRecord manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final key = SeriesKey.manga(manga);
    return CupertinoButton(
      padding: const EdgeInsets.all(7),
      minimumSize: Size.zero,
      color: palette.primary.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(8),
      onPressed: () {
        final lists = ref.read(personalProvider).lists;
        showYorinMenu(context, [
          for (final list in lists)
            YorinMenuAction(label: list.series.contains(key) ? '✓ ${list.name}' : list.name, onTap: () { ref.read(personalProvider.notifier).toggleInList(key, list.id); }),
          YorinMenuAction(label: context.l10n.habitsNewListEllipsis, onTap: () { showTopListNaming(context, ref, TopList.create(series: [key]), isNew: true); }),
        ]);
      },
      child: Icon(CupertinoIcons.list_number, size: 18, color: palette.primary, semanticLabel: context.l10n.habitsTopLists),
    );
  }
}
