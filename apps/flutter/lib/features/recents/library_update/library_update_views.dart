import 'dart:ui' show ImageFilter;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/large_title_page.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/search_field.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../../details/manga_header.dart' show statusIcon, statusTitle;
import '../../library/library_cells.dart' show trackStatusColor, trackStatusIcon;
import '../../library/library_logic.dart' show TrackStatusBadge;
import '../../library/title_aliases.dart' show titleAliasesProvider;
import '../../settings/library_settings_screen.dart' show LibrarySettingsScreen;
import '../../settings/library_update_categories_screen.dart' show LibraryUpdateCategoriesScreen;
import '../../update_errors/update_errors_screen.dart' show openUpdateErrors;
import '../../update_errors/update_errors_store.dart' show updateErrorsProvider;
import '../recent_row.dart' show openRecentManga;
import '../recents_hooks.dart';
import '../row_swipe_actions.dart';
import 'library_updater.dart';
import 'update_notifications.dart';
import 'update_rules.dart';
import '../../../design/widgets/yorin_page_route.dart';

/// An entry of the library update menu besides the built-in ones (the Library tab adds its own).
class LibraryUpdateMenuItem {
  const LibraryUpdateMenuItem({required this.title, required this.onPressed, this.icon, this.symbol});
  final String title;

  /// The row's icon in the Flutter menu and its SF Symbol in the native one (iOS `Button(_:systemImage:)`).
  final IconData? icon;
  final String? symbol;
  final void Function(BuildContext context) onPressed;
}

/// The Library update button (iOS `LibraryUpdateMenu`): a pull-down menu with "Update library", "What gets updated"
/// and "Upcoming", then [extras] in their own section.
class LibraryUpdateMenu extends ConsumerWidget {
  const LibraryUpdateMenu({super.key, this.extras = const []});

  final List<LibraryUpdateMenuItem> extras;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final updater = ref.watch(libraryUpdaterProvider);
    final actions = ref.watch(recentsActionsProvider);
    final errors = ref.watch(updateErrorsProvider);
    return Semantics(
      identifier: 'library-update-menu',
      child: YorinMenuButton(
        semanticLabel: context.l10n.libraryUpdateMenu,
        entries: () => [
          YorinMenuAction(
            label: context.l10n.libraryUpdateLibrary,
            icon: CupertinoIcons.arrow_clockwise,
            symbol: 'arrow.clockwise',
            disabled: updater.isRunning,
            onTap: () {
              ref.read(updateNotifierProvider).requestPermission();
              updater.start();
            },
          ),
          YorinMenuAction(
            label: context.l10n.libraryWhatGetsUpdated,
            icon: CupertinoIcons.list_bullet_below_rectangle,
            symbol: 'list.bullet.rectangle',
            onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const LibraryUpdatePreviewScreen())),
          ),
          YorinMenuAction(
            label: errors.count > 0 ? context.l10n.updateErrorsMenuCount(errors.count) : context.l10n.updateErrorsTitle,
            icon: CupertinoIcons.exclamationmark_triangle,
            symbol: 'exclamationmark.triangle',
            onTap: () => openUpdateErrors(context),
          ),
          if (actions.openUpcoming case final openUpcoming?)
            YorinMenuAction(label: context.l10n.libraryUpcoming, icon: CupertinoIcons.calendar, symbol: 'calendar', onTap: () => openUpcoming(context)),
          if (extras.isNotEmpty) const YorinMenuDivider(),
          for (final item in extras)
            YorinMenuAction(label: item.title, icon: item.icon, symbol: item.symbol, onTap: () => item.onPressed(context)),
        ],
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(CupertinoIcons.arrow_2_circlepath, size: 24, color: palette.readableAccent(palette.card(dark: context.isDark))),
        ),
      ),
    );
  }
}

/// The progress strip of a running update: a bar, "done/total" and Cancel (iOS Recents' `updateProgress`).
class LibraryUpdateProgressBar extends ConsumerWidget {
  const LibraryUpdateProgressBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updater = ref.watch(libraryUpdaterProvider);
    final palette = context.palette;
    return ValueListenableBuilder<UpdateProgress?>(
      valueListenable: updater.progress,
      builder: (context, progress, _) {
        if (progress == null) return const SizedBox.shrink();
        final total = progress.total < 1 ? 1 : progress.total;
        return Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 6, Spacing.l, 6),
          child: Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: Stack(
                      children: [
                        Positioned.fill(child: ColoredBox(color: palette.onSurface.withValues(alpha: 0.1))),
                        FractionallySizedBox(
                          widthFactor: (progress.done / total).clamp(0.0, 1.0),
                          child: ColoredBox(color: palette.primary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                label: context.l10n.recentsUpdatedProgress(progress.done, progress.total),
                excludeSemantics: true,
                child: Text(
                  '${progress.done}/${progress.total}',
                  style: IosType.caption.tabular.copyWith(color: palette.secondaryText),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: context.l10n.commonCancel,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: updater.cancel,
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: Icon(CupertinoIcons.xmark_circle_fill, size: 20, color: palette.secondaryText),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Which list "What gets updated" shows (iOS `LibraryUpdatePreviewView.Filter`).
enum LibraryUpdatePreviewFilter {
  willUpdate,
  skipped;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        willUpdate => l10n.recentsPreviewFilterWillUpdate,
        skipped => l10n.recentsPreviewFilterSkipped,
      };
}

/// "What gets updated" (iOS `LibraryUpdatePreviewView`): the series a full library update checks, and the skipped
/// ones grouped by reason, each reason with the setting behind it. Series can be set to never or always update here.
class LibraryUpdatePreviewScreen extends ConsumerStatefulWidget {
  const LibraryUpdatePreviewScreen({super.key});

  @override
  ConsumerState<LibraryUpdatePreviewScreen> createState() => _LibraryUpdatePreviewScreenState();
}

class _LibraryUpdatePreviewScreenState extends ConsumerState<LibraryUpdatePreviewScreen> {
  final _query = TextEditingController();
  LibraryUpdatePreview? _preview;
  var _filter = LibraryUpdatePreviewFilter.willUpdate;
  LibraryUpdater? _updater;

  @override
  void initState() {
    super.initState();
    final updater = ref.read(libraryUpdaterProvider);
    updater.progress.addListener(_progressChanged);
    _updater = updater;
    _load();
  }

  @override
  void dispose() {
    _updater?.progress.removeListener(_progressChanged);
    _query.dispose();
    super.dispose();
  }

  /// iOS `.onChange(of: app.updater.isRunning)`: reload when an update ends; rebuild for the button's progress.
  void _progressChanged() {
    if (!mounted) return;
    if (_updater?.progress.value == null) {
      _load();
    } else {
      setState(() {});
    }
  }

  Future<void> _load() async {
    final updater = ref.read(libraryUpdaterProvider);
    LibraryUpdatePreview preview;
    try {
      final settings = await updater.config();
      final names = {for (final s in ref.read(sourcesProvider)) s.id: s.name};
      var badges = const <int, TrackStatusBadge>{};
      try {
        badges = {
          for (final MapEntry(:key, :value) in ref.read(trackRepositoryProvider).libraryTracks().entries)
            key: ?TrackStatusBadge.summary([for (final t in value) (t.syncId, t.status)]),
        };
      } catch (_) {}
      preview = LibraryUpdatePreview.build(
        ref.read(mangaRepositoryProvider).library(),
        updater.rules(settings),
        trackStatuses: updater.trackStatuses?.call() ?? const {},
        sourceNames: names,
        trackBadges: badges,
      );
    } catch (_) {
      // iOS reads with `try?`: an unreadable library is an empty one.
      preview = const LibraryUpdatePreview();
    }
    if (mounted) setState(() => _preview = preview);
  }

  Future<void> _setNeverUpdates(PreviewEntry entry, bool never) async {
    Haptics.play(HapticEvent.press);
    try {
      ref.read(mangaRepositoryProvider).save(
            entry.item.manga.copyWith(updateStrategy: never ? updateStrategyOnlyFetchOnce : 0),
          );
    } catch (_) {}
    await _load();
  }

  /// Opens a reason's setting, then rebuilds the preview from what it changed (iOS reloads on the restrictions and
  /// the categories).
  Future<void> _openSetting(LibraryUpdateSkipReason reason) async {
    final link = reason.settingsLinkIn(context.l10n);
    if (link == null) return;
    await Navigator.of(context).push(
      YorinPageRoute<void>(
        title: link.categories ? context.l10n.recentsCategoriesToUpdate : context.l10n.libraryTitle,
        builder: (_) => link.categories ? const LibraryUpdateCategoriesScreen() : const LibrarySettingsScreen(),
      ),
    );
    if (mounted) await _load();
  }

  void _update() {
    Haptics.play(HapticEvent.press);
    ref.read(updateNotifierProvider).requestPermission();
    ref.read(libraryUpdaterProvider).start();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final shown = preview?.matching(_query.text);
    final searching = _query.text.trim().isNotEmpty;
    return InlineTitlePage(
      title: context.l10n.libraryWhatGetsUpdated,
      child: Column(
        children: [
          Expanded(
            child: SafeArea(
              bottom: false,
              child: Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.only(bottom: Spacing.xl),
                    children: [
                      SearchFieldRow(controller: _query, placeholder: context.l10n.recentsSearchSeries, onChanged: (_) => setState(() {})),
                      const SizedBox(height: Spacing.l),
                      GroupedSection(children: [_summaryCard(context, preview)]),
                      if (shown != null) ..._content(context, shown, searching),
                    ],
                  ),
                  if (preview == null) const Center(child: CupertinoActivityIndicator()),
                ],
              ),
            ),
          ),
          _UpdateBar(
            updater: ref.watch(libraryUpdaterProvider),
            nothingToUpdate: preview?.willUpdate.isEmpty ?? true,
            onPressed: _update,
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(BuildContext context, LibraryUpdatePreview? preview) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 15, Spacing.l, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            identifier: 'update-preview-summary',
            child: Text(
              preview?.summaryIn(context.l10n) ?? context.l10n.recentsCheckingLibrary,
              style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
            ),
          ),
          const SizedBox(height: 10),
          CupertinoSlidingSegmentedControl<LibraryUpdatePreviewFilter>(
            groupValue: _filter,
            backgroundColor: palette.onSurface.withValues(alpha: 0.08),
            thumbColor: palette.surface,
            onValueChanged: (v) {
              if (v != null) setState(() => _filter = v);
            },
            children: {
              for (final f in LibraryUpdatePreviewFilter.values)
                f: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(f.label(context.l10n), style: TextStyle(fontSize: 13, color: palette.onSurface)),
                ),
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, LibraryUpdatePreview shown, bool searching) {
    final palette = context.palette;
    Widget footerOnly(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
          child: Text(text, style: IosType.footnote.copyWith(color: palette.secondaryText, letterSpacing: -0.08)),
        );
    switch (_filter) {
      case LibraryUpdatePreviewFilter.willUpdate:
        if (shown.willUpdate.isEmpty) {
          return [footerOnly(searching ? context.l10n.recentsNoMatches : context.l10n.recentsChecksNothing)];
        }
        return [
          GroupedSection(
            separatorIndent: Spacing.l + 40 + 12,
            children: [for (final e in shown.willUpdate) _row(e)],
          ),
        ];
      case LibraryUpdatePreviewFilter.skipped:
        return [
          if (shown.skipped.isEmpty) footerOnly(searching ? context.l10n.recentsNoMatches : context.l10n.recentsNothingSkipped),
          for (final group in shown.skipped)
            GroupedSection(
              header: '${group.reason.label(context.l10n)} · ${group.entries.length}',
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
                  child: Text(group.reason.explanationIn(context.l10n), style: IosType.footnote.copyWith(color: palette.secondaryText)),
                ),
                if (group.reason.settingsLinkIn(context.l10n) case final link?)
                  PressableRow(
                    onTap: () => _openSetting(group.reason),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.gear, size: 18, color: palette.readableAccent(palette.card(dark: context.isDark))),
                        const SizedBox(width: 12),
                        Expanded(child: Text(link.title, style: IosType.subheadline.copyWith(color: palette.onSurface))),
                        const _Chevron(),
                      ],
                    ),
                  ),
                for (final e in group.entries) _row(e),
              ],
            ),
        ];
    }
  }

  Widget _row(PreviewEntry entry) {
    final never = entry.neverUpdates;
    final strategy = RowSwipeAction(
      label: never ? context.l10n.recentsAlwaysUpdate : context.l10n.recentsNeverUpdateThis,
      icon: never ? CupertinoIcons.arrow_clockwise : CupertinoIcons.nosign,
      color: never ? CupertinoColors.systemBlue : CupertinoColors.systemOrange,
      onTap: () => _setNeverUpdates(entry, !never),
    );
    return RowSwipeActions(
      key: ValueKey('update-preview-${entry.id}'),
      trailing: [strategy],
      child: ColoredBox(
        color: context.palette.card(dark: context.isDark),
        child: YorinContextMenu(
          cornerRadius: 16,
          previewBackground: context.palette.card(dark: context.isDark),
          entries: () => [
            YorinMenuAction(
              label: context.l10n.libraryOpenSeries,
              icon: CupertinoIcons.book,
              symbol: 'book',
              onTap: () => openRecentManga(context, entry.item.manga),
            ),
            YorinMenuAction(
              label: strategy.label,
              icon: strategy.icon,
              symbol: never ? 'arrow.clockwise' : 'nosign',
              onTap: strategy.onTap,
            ),
          ],
          child: PressableRow(
            onTap: () => openRecentManga(context, entry.item.manga),
            padding: const EdgeInsets.fromLTRB(Spacing.l, 6, Spacing.m, 6),
            child: LibraryUpdatePreviewRow(entry: entry),
          ),
        ),
      ),
    );
  }
}

/// The bottom safe-area bar of "What gets updated": a prominent "Update these now" ("Updating X of Y…" while an
/// update runs) on the bar material.
class _UpdateBar extends StatelessWidget {
  const _UpdateBar({required this.updater, required this.nothingToUpdate, required this.onPressed});
  final LibraryUpdater updater;
  final bool nothingToUpdate;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ClipRect(
      child: GlassBackdrop(
        solid: palette.background,
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: (context.isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF9F9F9)).withValues(alpha: 0.8),
            border: Border(top: BorderSide(color: palette.separator, width: 1 / 3)),
          ),
          padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + MediaQuery.paddingOf(context).bottom),
          child: ValueListenableBuilder<UpdateProgress?>(
            valueListenable: updater.progress,
            builder: (context, progress, _) {
              final running = updater.isRunning || progress != null;
              return SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  color: palette.primary,
                  disabledColor: palette.onSurface.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(100),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  minimumSize: const Size(0, 50),
                  onPressed: running || nothingToUpdate ? null : onPressed,
                  child: Text(
                    progress != null ? context.l10n.recentsUpdatingProgress(progress.done, progress.total) : context.l10n.recentsUpdateTheseNow,
                    style: IosType.headline.copyWith(
                      color: running || nothingToUpdate ? palette.onSurface.withValues(alpha: 0.3) : palette.onPrimary,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Icon(CupertinoIcons.chevron_forward, size: 14, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
      );
}

/// A series in the update preview (iOS `LibraryUpdatePreviewRow`): a 40-point cover, the title, the source, and its
/// source and tracker statuses, then the list's disclosure chevron.
class LibraryUpdatePreviewRow extends ConsumerWidget {
  const LibraryUpdatePreviewRow({super.key, required this.entry});
  final PreviewEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final manga = entry.item.manga;
    final source = ref.watch(sourceByIdProvider(manga.source));
    final title = ref.watch(titleAliasesProvider).display(manga.title);
    final status = entry.sourceStatus;
    final badge = entry.trackBadge;
    final hasChips = status != null || badge != null || entry.neverUpdates;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: CoverImage(url: manga.thumbnailUrl, headers: source?.headers ?? const {}, radius: 5),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                  ),
                  if (entry.sourceName.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      entry.sourceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption.copyWith(color: palette.secondaryText),
                    ),
                  ],
                  if (hasChips) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (status != null)
                          _StatusChip(title: statusTitle(status, l10n: context.l10n), icon: statusIcon(status), color: palette.secondaryText),
                        if (badge != null)
                          _StatusChip(title: badge.label(context.l10n), icon: trackStatusIcon(badge), color: trackStatusColor(badge)),
                        if (entry.neverUpdates)
                          _StatusChip(title: context.l10n.recentsNeverUpdates, icon: CupertinoIcons.nosign, color: CupertinoColors.systemOrange),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const _Chevron(),
          ],
        ),
      ),
    );
  }
}

/// iOS `StatusChip`: an icon and title in caption2 medium, tinted, on a capsule of the tint at 14%.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.title, required this.icon, required this.color});
  final String title;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tint = color is CupertinoDynamicColor ? (color as CupertinoDynamicColor).resolveFrom(context) : color;
    return DecoratedBox(
      decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(100)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10, color: tint),
            const SizedBox(width: 3),
            Text(title, maxLines: 1, style: IosType.caption2.copyWith(fontWeight: FontWeight.w500, color: tint)),
          ],
        ),
      ),
    );
  }
}
