/// The Anime and Movies & TV library's sheets (iOS `MediaLibrarySheets.swift`): the three-state categories sheet for
/// the selected titles, the Display sheet (sort, what shows) and the categories editor.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../design/haptics.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../domain/library_pins.dart';
import '../../design/theme.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/tokens.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../browse/browse_prefs.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../library/library_modes.dart';
import 'media_library_logic.dart';
import 'media_library_state.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

Future<String?> _askName(BuildContext context, {required String title, required String confirm, String initial = ''}) async {
  final controller = TextEditingController(text: initial);
  final name = await showCupertinoDialog<String>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: CupertinoTextField(controller: controller, placeholder: context.l10n.mediaCategoryName, autofocus: true),
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(), child: Text(context.l10n.commonCancel)),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(dialog).pop(controller.text),
          child: Text(confirm),
        ),
      ],
    ),
  );
  controller.dispose();
  return name;
}

/// A sheet page (iOS `.presentationDetents([.medium, .large])` on a `NavigationStack`): an iOS 26 sheet floating 8
/// points in with 36-point corners over the dimmed library, no status-bar inset inside it. A drag on the grabber
/// moves it between its detents (down from medium closes it), and pages it pushes stay inside it.
Future<void> _showSheet(BuildContext context, Widget Function(BuildContext) builder, {bool grabber = false}) =>
    showCupertinoModalPopup<void>(
      context: context,
      builder: (sheet) => _DetentSheet(builder: builder, grabber: grabber),
    );

class _DetentSheet extends StatefulWidget {
  const _DetentSheet({required this.builder, required this.grabber});
  final Widget Function(BuildContext) builder;

  /// iOS `.presentationDragIndicator(.visible)`.
  final bool grabber;

  @override
  State<_DetentSheet> createState() => _DetentSheetState();
}

class _DetentSheetState extends State<_DetentSheet> {
  bool _large = false;
  double _drag = 0;

  void _end(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_drag < -60 || velocity < -700) {
      setState(() {
        _large = true;
        _drag = 0;
      });
    } else if (_drag > 90 || velocity > 700) {
      if (_large) {
        setState(() {
          _large = false;
          _drag = 0;
        });
      } else {
        Navigator.of(context).pop();
      }
    } else {
      setState(() => _drag = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final bottomGap = padding.bottom > 0 ? 8.0 : 0.0;
    final medium = screen.height * 0.513;
    final large = screen.height - padding.top - 10 - bottomGap;
    final height = ((_large ? large : medium) - (_drag < 0 || _large ? _drag : 0)).clamp(medium * 0.5, large);
    final dark = context.isDark;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Transform.translate(
        offset: Offset(0, _drag > 0 && !_large ? _drag : 0),
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, 0, 8, bottomGap),
          child: AnimatedContainer(
            duration: _drag == 0 ? const Duration(milliseconds: 280) : Duration.zero,
            curve: Curves.easeOutCubic,
            height: height,
            constraints: const BoxConstraints(maxWidth: 640),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(SheetInsets.radius),
              // The sheet's toolbar sits [SheetInsets.barTop] below its top edge, as an iOS 26 sheet's does.
              child: MediaQuery(
                data: SheetInsets.inside(MediaQuery.of(context)).removePadding(removeBottom: true),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: HeroControllerScope.none(
                        child: Navigator(
                          onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (context, _, _) => widget.builder(context)),
                        ),
                      ),
                    ),
                    // The top edge takes the drag that moves the sheet between its detents.
                    Positioned(
                      left: 80,
                      right: 80,
                      top: 0,
                      height: 22,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
                        onVerticalDragEnd: _end,
                        child: widget.grabber
                            ? Align(
                                alignment: Alignment.topCenter,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Container(
                                    width: 36,
                                    height: 5,
                                    decoration: ShapeDecoration(
                                      color: dark ? const Color(0xFF616166) : const Color(0xFFB7B7BA),
                                      shape: const StadiumBorder(),
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Categories for the selected titles, with three-state checks: a dash for a category only some have (left alone
/// unless tapped). Changes apply when the sheet closes.
///
/// [section] is the library the titles are in: only its categories (and the shared ones) are offered, and a new one
/// joins it.
Future<void> showMediaCategoriesSheet(
  BuildContext context,
  List<MediaLibraryItem> items, {
  MediaCategorySection? section,
  VoidCallback? onApplied,
}) =>
    _showSheet(context, (_) => MediaCategoriesSheet(items: items, section: section, onApplied: onApplied));

/// The tune button's sheet: sort, what shows, and Edit categories; with a drag indicator and no Done button.
Future<void> showMediaLibraryDisplaySheet(BuildContext context, {LibraryMode mode = LibraryMode.anime}) =>
    _showSheet(context, (_) => MediaLibraryDisplaySheet(mode: mode), grabber: true);

class MediaCategoriesSheet extends ConsumerStatefulWidget {
  const MediaCategoriesSheet({super.key, required this.items, this.section, this.onApplied});
  final List<MediaLibraryItem> items;
  final MediaCategorySection? section;
  final VoidCallback? onApplied;

  @override
  ConsumerState<MediaCategoriesSheet> createState() => _MediaCategoriesSheetState();
}

class _MediaCategoriesSheetState extends ConsumerState<MediaCategoriesSheet> {
  final Map<int, MediaCategoryCheck> _checks = {};
  var _changed = false;
  late final MediaLibraryActions _actions = ref.read(mediaLibraryActionsProvider);

  @override
  void dispose() {
    // Closing the sheet applies the choices.
    if (_changed) {
      _actions.applyCategories(MediaCategorySelection.apply(_checks, widget.items));
      widget.onApplied?.call();
    }
    super.dispose();
  }

  Future<void> _create(List<MediaCategoryRecord> categories) async {
    final all = ref.read(mediaCategoriesProvider).value ?? categories;
    final name = await _askName(context, title: context.l10n.mediaNewCategory, confirm: context.l10n.mediaCreate);
    if (name == null) return;
    final created = _actions.createCategory(name, all, section: widget.section);
    if (created == null) {
      Haptics.play(HapticEvent.failure);
      return;
    }
    setState(() {
      final id = created.id;
      if (id != null) _checks[id] = MediaCategoryCheck.on;
      _changed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final categories = mediaCategoriesShownIn(ref.watch(mediaCategoriesProvider).value ?? const <MediaCategoryRecord>[], widget.section);
    final fresh = MediaCategorySelection.checks([for (final c in categories) ?c.id], widget.items);
    for (final e in fresh.entries) {
      _checks.putIfAbsent(e.key, () => e.value);
    }
    final items = widget.items;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        middle: Text(items.length == 1 ? items.first.title : context.l10n.mediaSelectedCount(items.length), overflow: TextOverflow.ellipsis),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
          children: [
            SettingsGroup(
              hasLeading: false,
              children: [
                for (final c in categories)
                  Builder(
                    builder: (context) {
                      final id = c.id ?? -1;
                      final check = _checks[id] ?? MediaCategoryCheck.off;
                      // iOS: HStack(spacing: 12) of the check symbol (title3, tertiary when off) and the name.
                      return SettingsRowBody(
                        minHeight: SettingsMetrics.rowHeight,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _checks[id] = check.tapped;
                            _changed = true;
                          });
                        },
                        child: Semantics(
                          value: switch (check) {
                            MediaCategoryCheck.on => context.l10n.mediaChecked,
                            MediaCategoryCheck.mixed => context.l10n.mediaSomeTitles,
                            MediaCategoryCheck.off => context.l10n.mediaNotChecked,
                          },
                          child: Row(
                            children: [
                              Icon(
                                switch (check) {
                                  MediaCategoryCheck.on => CupertinoIcons.checkmark_square_fill,
                                  MediaCategoryCheck.off => CupertinoIcons.square,
                                  MediaCategoryCheck.mixed => CupertinoIcons.minus_square_fill,
                                },
                                size: 22,
                                color: check == MediaCategoryCheck.off ? palette.onSurface.withValues(alpha: 0.3) : palette.primary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  c.name,
                                  style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                                    color: palette.onSurface,
                                    fontSize: SettingsMetrics.titleSize,
                                    letterSpacing: -0.43,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            SettingsGroup(
              hasLeading: false,
              children: [
                // iOS: plain Labels, the symbols in the tint, no coloured tiles.
                MediaLabelRow(title: context.l10n.mediaNewCategory, icon: CupertinoIcons.plus, tintTitle: true, onTap: () => _create(categories)),
                MediaLabelRow(
                  title: context.l10n.mediaEditCategories,
                  icon: CupertinoIcons.pencil,
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    YorinPageRoute<void>(title: context.l10n.mediaEditCategories, builder: (_) => MediaCategoriesEditor(section: widget.section)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MediaLibraryDisplaySheet extends ConsumerWidget {
  const MediaLibraryDisplaySheet({super.key, this.mode = LibraryMode.anime});

  /// Anime adds "Group anime seasons".
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final display = ref.watch(mediaLibraryDisplayProvider);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        middle: Text(context.l10n.mediaDisplay),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
          children: [
            SettingsGroup(
              hasLeading: false,
              header: context.l10n.mediaOptionsSort,
              children: [
                for (final option in MediaLibrarySort.values)
                  SettingsRow(
                    title: option.label,
                    chevron: false,
                    trailing: display.sort == option ? Icon(CupertinoIcons.checkmark, size: 18, color: palette.primary) : null,
                    onTap: () => ref.read(stringSettingProvider(MediaLibraryKeys.sort).notifier).set(option.name),
                  ),
                SettingsSwitchRow(
                  title: context.l10n.mediaReverseOrder,
                  value: display.reversed,
                  onChanged: (v) => ref.read(boolPrefProvider(MediaLibraryKeys.reversed).notifier).set(v),
                ),
              ],
            ),
            SettingsGroup(
              hasLeading: false,
              header: context.l10n.mediaOptionsShow,
              children: [
                SettingsSwitchRow(
                  title: context.l10n.mediaContinueWatching,
                  value: display.showsContinue,
                  onChanged: (v) => ref.read(boolPrefProvider(MediaLibraryKeys.continueWatching).notifier).set(v),
                ),
                SettingsSwitchRow(
                  title: context.l10n.mediaShowCountsOnCategories,
                  value: display.showsCounts,
                  onChanged: (v) => ref.read(boolPrefProvider(MediaLibraryKeys.counts).notifier).set(v),
                ),
              ],
            ),
            if (mode == LibraryMode.anime)
              SettingsGroup(
                hasLeading: false,
                footer: context.l10n.mediaGroupSeasonsFooter,
                children: [
                  SettingsSwitchRow(
                    title: context.l10n.mediaGroupAnimeSeasons,
                    value: ref.watch(boolPrefProvider(MediaLibraryKeys.groupSeasons)),
                    onChanged: (v) => ref.read(boolPrefProvider(MediaLibraryKeys.groupSeasons).notifier).set(v),
                  ),
                ],
              ),
            // iOS `Label("Edit categories", systemImage: "folder")` in a NavigationLink: a tinted symbol, no tile.
            SettingsGroup(
              hasLeading: false,
              children: [
                MediaLabelRow(
                  title: context.l10n.mediaEditCategories,
                  icon: CupertinoIcons.folder,
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    YorinPageRoute<void>(title: context.l10n.mediaEditCategories, builder: (_) => MediaCategoriesEditor(section: mediaSectionOf(mode))),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Create, rename, reorder and delete media categories (iOS `MediaCategoriesEditor`): a list in edit mode, red
/// delete controls that reveal Delete, drag handles, a tap on a row renames it, + in the bar. Deleting a category
/// leaves its titles in their others. Every change plays the success haptic.
class MediaCategoriesEditor extends ConsumerStatefulWidget {
  const MediaCategoriesEditor({super.key, this.section});

  /// The library whose categories are listed (its own and the shared ones); null lists all.
  final MediaCategorySection? section;

  @override
  ConsumerState<MediaCategoriesEditor> createState() => _MediaCategoriesEditorState();
}

class _MediaCategoriesEditorState extends ConsumerState<MediaCategoriesEditor> {
  /// The row whose red control was tapped, showing its Delete button.
  int? _deleting;

  /// iOS `Picker("Show in")`: Anime, Movies & TV or Both.
  void _showIn(BuildContext rowContext, MediaCategoryRecord category, MediaLibraryActions actions) {
    final id = category.id;
    if (id == null) return;
    final l10n = context.l10n;
    showYorinMenu(rowContext, [
      for (final (label, section) in [
        (l10n.libraryModeAnime, MediaCategorySection.anime),
        (l10n.libraryModeMoviesTV, MediaCategorySection.movies),
        (l10n.mediaCategoryBoth, null),
      ])
        YorinMenuAction(
          label: label,
          selected: category.section == section,
          onTap: () {
            actions.setCategorySection(id, section);
            HapticFeedback.successNotification();
          },
        ),
    ]);
  }

  /// "Anime", "Movies & TV" or "Both" (iOS `MediaCategorySections.label`).
  String _sectionLabel(BuildContext context, MediaCategorySection? section) => switch (section) {
        MediaCategorySection.anime => context.l10n.libraryModeAnime,
        MediaCategorySection.movies => context.l10n.libraryModeMoviesTV,
        null => context.l10n.mediaCategoryBoth,
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final all = ref.watch(mediaCategoriesProvider).value ?? const <MediaCategoryRecord>[];
    final categories = mediaCategoriesShownIn(all, widget.section);
    final actions = ref.read(mediaLibraryActionsProvider);
    void changed() => HapticFeedback.successNotification();

    Future<void> create() async {
      final name = await _askName(context, title: context.l10n.mediaNewCategory, confirm: context.l10n.mediaCreate);
      if (name == null || name.trim().isEmpty) return;
      if (actions.createCategory(name, all, section: widget.section) == null) {
        if (context.mounted) {
          await showSettingsAlert(context, title: context.l10n.mediaNameTaken, message: context.l10n.mediaNameTakenMessage);
        }
      } else {
        changed();
      }
    }

    Future<void> rename(MediaCategoryRecord c) async {
      final id = c.id;
      final name = await _askName(context, title: context.l10n.mediaRenameCategory, confirm: context.l10n.mediaRename, initial: c.name);
      if (name == null || name.trim().isEmpty || id == null) return;
      if (!actions.renameCategory(id, name, all)) {
        if (context.mounted) {
          await showSettingsAlert(context, title: context.l10n.mediaNameTaken, message: context.l10n.mediaNameTakenMessage);
        }
      } else {
        changed();
      }
    }

    final card = palette.card(dark: context.isDark);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.mediaEditCategories),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        trailing: Semantics(
          button: true,
          label: context.l10n.mediaNewCategory,
          excludeSemantics: true,
          child: CupertinoButton(padding: EdgeInsets.zero, onPressed: create, child: const Icon(CupertinoIcons.add, size: 24)),
        ),
      ),
      child: SafeArea(
        child: categories.isEmpty
            ? EmptyStateView(icon: CupertinoIcons.folder, title: context.l10n.mediaNoCategories, message: context.l10n.mediaTapPlusToAdd)
            : ReorderableList(
                padding: const EdgeInsets.all(Spacing.l),
                itemCount: categories.length,
                onReorderItem: (from, to) {
                  final shown = [for (final c in categories) ?c.id];
                  final ids = [...shown];
                  ids.insert(to, ids.removeAt(from));
                  actions.reorderCategories(MediaCategorySection.mergedOrder(all: [for (final c in all) ?c.id], shown: shown, reorderedShown: ids));
                  changed();
                },
                itemBuilder: (context, i) {
                  final c = categories[i];
                  final deleting = _deleting != null && _deleting == c.id;
                  final first = i == 0;
                  final last = i == categories.length - 1;
                  return ClipRRect(
                    key: ValueKey(c.id),
                    borderRadius: BorderRadius.vertical(
                      top: first ? const Radius.circular(12) : Radius.zero,
                      bottom: last ? const Radius.circular(12) : Radius.zero,
                    ),
                    child: Container(
                      color: card,
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          // The edit-mode delete control.
                          Semantics(
                            button: true,
                            label: context.l10n.mediaDeleteName(c.name),
                            excludeSemantics: true,
                            child: CupertinoButton(
                              padding: const EdgeInsets.only(left: 12, right: 8),
                              minimumSize: const Size(40, 44),
                              onPressed: () => setState(() => _deleting = deleting ? null : c.id),
                              child: AnimatedRotation(
                                turns: deleting ? -0.25 : 0,
                                duration: const Duration(milliseconds: 200),
                                child: const Icon(CupertinoIcons.minus_circle_fill, size: 22, color: CupertinoColors.systemRed),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => deleting ? setState(() => _deleting = null) : rename(c),
                              onLongPress: () => _showIn(context, c, actions),
                              child: Semantics(
                                button: true,
                                value: _sectionLabel(context, c.section),
                                hint: context.l10n.mediaRenamesCategoryShowIn,
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.folder, size: 18, color: palette.primary),
                                    const SizedBox(width: 12),
                                    Expanded(child: Text(c.name, style: TextStyle(fontSize: 17, color: palette.onSurface))),
                                    // iOS: the library it shows in, in secondary text; a tap changes it.
                                    CupertinoButton(
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: const Size(44, 44),
                                      onPressed: () => _showIn(context, c, actions),
                                      child: Text(
                                        _sectionLabel(context, c.section),
                                        style: TextStyle(fontSize: 15, color: palette.secondaryText),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (deleting)
                            GestureDetector(
                              onTap: () {
                                final id = c.id;
                                setState(() => _deleting = null);
                                if (id != null) {
                                  actions.deleteCategory(id);
                                  changed();
                                }
                              },
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 48),
                                color: CupertinoColors.systemRed,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                alignment: Alignment.center,
                                child: Text(context.l10n.commonDelete, style: const TextStyle(fontSize: 17, color: Color(0xFFFFFFFF))),
                              ),
                            )
                          else
                            ReorderableDragStartListener(
                              index: i,
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: palette.secondaryText),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// SwiftUI's `Label(title, systemImage:)` in a list row: the symbol in the tint with no tile, then the title. A
/// Button's label (New category) is all in the tint; a NavigationLink's title stays primary, with a chevron.
class MediaLabelRow extends StatelessWidget {
  const MediaLabelRow({super.key, required this.title, required this.icon, required this.onTap, this.chevron = false, this.tintTitle = false});
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool chevron;
  final bool tintTitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(settingsCardColor(context));
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: SettingsRowBody(
        minHeight: SettingsMetrics.rowHeight,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11),
        child: Row(
          children: [
            SizedBox(width: 28, child: Icon(icon, size: 20, color: accent)),
            const SizedBox(width: 15),
            Expanded(
              child: Text(
                title,
                style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                  color: tintTitle ? accent : palette.onSurface,
                  fontSize: SettingsMetrics.titleSize,
                  letterSpacing: -0.43,
                ),
              ),
            ),
            if (chevron) const SettingsChevron(),
          ],
        ),
      ),
    );
  }
}
