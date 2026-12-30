/// Settings > Browse > Customize Browse (iOS `CustomizeBrowsePage`, `CustomizeBrowseForm`): the style, the look (cards,
/// cover size, hero), the sections to show and their order, pins and Reset. [CustomizeBrowseSheet] is the same form as a
/// sheet from the Browse page.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/palette_extras.dart';
import '../browse/browse_prefs.dart';
import '../../data/settings/setting_keys.dart';
import '../library/library_modes.dart';
import '../sources/source_widgets.dart';
import '../../design/haptics.dart';
import '../browse/browse_accent.dart';
import 'browse_layout.dart';
import 'browse_settings_screen.dart' show BrowseStylePicker;
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../downloads/downloads_widgets.dart' show confirmDestructive;
import '../../l10n/l10n.dart';

/// The Settings page: the form with a mode picker while more than one mode is on.
class CustomizeBrowseScreen extends ConsumerStatefulWidget {
  const CustomizeBrowseScreen({super.key});

  @override
  ConsumerState<CustomizeBrowseScreen> createState() => _CustomizeBrowseScreenState();
}

class _CustomizeBrowseScreenState extends ConsumerState<CustomizeBrowseScreen> {
  LibraryMode? _mode;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(modeProvider);
    final mode = _mode != null && state.visible.contains(_mode) ? _mode! : state.mode;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.settingsCustomizeBrowse),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(
        bottom: false,
        child: CustomizeBrowseForm(
          key: ValueKey(mode),
          mode: mode,
          modePicker: state.switchable ? (mode, state.visible, (m) => setState(() => _mode = m)) : null,
        ),
      ),
    );
  }
}

/// Customize as a sheet from the Browse page (iOS `CustomizeBrowseSheet`): medium and large detents starting at
/// medium, a drag indicator, an inline title with Done as a glass capsule, and the mode's accent (anime pink,
/// Movies & TV purple).
class CustomizeBrowseSheet extends StatelessWidget {
  const CustomizeBrowseSheet({super.key, required this.mode});
  final LibraryMode mode;

  /// Shows the sheet over the page.
  static Future<void> show(BuildContext context, LibraryMode mode) =>
      showDetentSheet<void>(context, builder: (_) => CustomizeBrowseSheet(mode: mode));

  @override
  Widget build(BuildContext context) {
    return BrowseAccent(
      mode: mode,
      child: Builder(
        builder: (context) {
          final accent = context.palette.primary;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The sheet's `NavigationStack` toolbar: Done 16 points below the sheet's top and from its side, the
              // inline title centred between. `ToolbarItem(.confirmationAction)`: iOS 26 draws Done as a neutral
              // glass capsule with the text in the accent.
              SheetToolbar(
                title: context.l10n.settingsCustomizeBrowse,
                trailing: _DoneCapsule(accent: accent, onPressed: () => Navigator.of(context).pop()),
              ),
              Expanded(child: CustomizeBrowseForm(mode: mode)),
            ],
          );
        },
      ),
    );
  }
}

class CustomizeBrowseForm extends ConsumerWidget {
  const CustomizeBrowseForm({super.key, required this.mode, this.modePicker});
  final LibraryMode mode;

  /// (current, choices, onChanged) while the page offers a mode picker.
  final (LibraryMode, List<LibraryMode>, ValueChanged<LibraryMode>)? modePicker;

  bool _isOn(String id, BrowseLayout layout, BrowseSectionCatalog catalog) =>
      BrowseLayoutLogic.isVisible(id, layout, catalog.defaultVisible);

  /// The Look footer's select value: what the carousel shows in [mode].
  String get _heroSource => switch (mode) {
    LibraryMode.manga => 'manga',
    LibraryMode.anime => 'anime',
    LibraryMode.moviesTV => 'moviesTV',
    LibraryMode.novels => 'novels',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final style = ref.watch(browseStyleProvider);
    final layout = ref.watch(browseLayoutProvider(mode));
    final catalog = ref.watch(browseCatalogProvider(mode));
    final actions = ref.read(browseLayoutActionsProvider);
    final traditional = style == BrowseStyle.traditional;
    final l10n = context.l10n;

    void update(BrowseLayout Function(BrowseLayout) change) => actions.update(mode, change);

    // Fixed sections and shelves that are on, in the page's order; manga shelves that are off are listed under Source
    // shelves instead, so a long source list doesn't bury the rest.
    final ids = [
      for (final id in BrowseLayoutLogic.ordered(
        stored: layout.order,
        available: catalog.available,
        defaults: BrowseSection.defaultOrder(mode),
      ))
        if (mode != LibraryMode.manga || catalog.entry(id)?.isShelf != true || _isOn(id, layout, catalog)) id,
    ];

    // iOS `.disabled(store.style == .traditional)`: the group stops taking touches and its whole content greys out
    // (labels, card drawings, switches, the segmented picker), while the rows keep the normal card colour
    // (`.themedRows()`). [dimContent] wraps a row's content, never its background.
    Widget dim(Widget child) => IgnorePointer(ignoring: traditional, child: child);
    Widget dimContent(Widget content) => Opacity(opacity: traditional ? 0.45 : 1, child: content);

    Widget pinButton({required bool pinned, required String name, required VoidCallback onTap}) => Semantics(
      button: true,
      label: pinned ? l10n.settingsCustomizeUnpin(name) : l10n.settingsCustomizePin(name),
      excludeSemantics: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(34, 34),
        onPressed: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Icon(
          pinned ? CupertinoIcons.pin_fill : CupertinoIcons.pin,
          size: 18,
          color: pinned ? palette.primary : palette.secondaryText,
        ),
      ),
    );

    Widget shelfButton({required bool on, required String name, required ValueChanged<bool> set}) => Semantics(
      button: true,
      label: on ? l10n.settingsCustomizeRemoveShelf(name) : l10n.settingsCustomizeAddShelf(name),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          set(!on);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: ShapeDecoration(
            color: on ? palette.primary : palette.primary.withValues(alpha: 0.12),
            shape: const StadiumBorder(),
          ),
          child: Text(
            on ? l10n.settingsCustomizeShelf : l10n.settingsCustomizeAdd,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: on ? palette.onPrimary : palette.readableAccent(palette.background),
            ),
          ),
        ),
      ),
    );

    Widget sourceRow({required String name, String? iconUrl, SourceIconData? iconData, required List<Widget> trailing}) =>
        Container(
          color: settingsCardColor(context),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4),
          child: dimContent(
            Row(
              children: [
                SourceIconView(name: name, url: iconUrl, data: iconData, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, color: palette.onSurface)),
                ),
                ...trailing,
              ],
            ),
          ),
        );

    Widget card(String label, BrowseCardStyle option) {
      final selected = layout.cardStyle == option;
      final fill = selected ? palette.primary.withValues(alpha: 0.75) : palette.onSurface.withValues(alpha: 0.25);
      final line = palette.onSurface.withValues(alpha: 0.2);
      Widget box(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(3)),
      );
      final drawing = switch (option) {
        BrowseCardStyle.cover => Row(mainAxisSize: MainAxisSize.min, children: [box(22, 33), const SizedBox(width: 4), box(22, 33)]),
        BrowseCardStyle.coverTitle => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 2; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  box(20, 30),
                  const SizedBox(height: 3),
                  Container(width: 18, height: 3, color: line),
                  const SizedBox(height: 3),
                  Container(width: 12, height: 3, color: line),
                ],
              ),
            ],
          ],
        ),
        BrowseCardStyle.wide => Stack(
          alignment: Alignment.bottomLeft,
          children: [
            box(56, 35),
            Padding(
              padding: const EdgeInsets.all(5),
              child: Container(width: 26, height: 3, color: const Color(0xCCFFFFFF)),
            ),
          ],
        ),
      };
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              update((l) => l.copyWith(cardStyle: option));
            },
            child: Column(
              children: [
                Container(
                  height: 70,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? palette.primary.withValues(alpha: 0.12) : palette.onSurface.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: selected ? palette.primary : const Color(0x00000000), width: 2),
                  ),
                  child: drawing,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? palette.onSurface : palette.secondaryText,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // iOS: a regular `Section("Sections")` whose rows are in edit mode: about 54 pt each on the 26 pt card.
    Widget sectionsList() {
      return ReorderableList(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: ids.length,
        onReorderItem: (from, to) => update((l) => l.copyWith(order: BrowseLayoutLogic.move(ids, from, to > from ? to + 1 : to))),
        itemBuilder: (context, i) {
          final entry = catalog.entry(ids[i]);
          final id = ids[i];
          if (entry == null) return SizedBox(key: ValueKey(id));
          // Rows separated by a hairline from the text's start, as an inset-grouped list in edit mode draws them.
          // iOS draws no reorder handle here: a long press picks the row up (`.onMove`).
          return ReorderableDelayedDragStartListener(
            key: ValueKey(id),
            index: i,
            enabled: !traditional,
            child: Container(
            constraints: const BoxConstraints(minHeight: _sectionRowHeight),
            padding: const EdgeInsets.only(left: SettingsMetrics.inset),
            foregroundDecoration: i == ids.length - 1
                ? null
                : _InsetSeparator(color: CupertinoColors.separator.resolveFrom(context), inset: SettingsMetrics.inset + 34),
            color: settingsCardColor(context),
            child: dimContent(Row(
              children: [
                if (entry.isShelf)
                  SourceIconView(name: entry.title, url: entry.iconUrl, data: entry.iconData, size: 24)
                else
                  SizedBox(
                    width: 24,
                    child: Center(
                      child: entry.symbol == null
                          ? Icon(entry.icon, size: 19, color: palette.primary)
                          : SfSymbol(entry.symbol!, size: 19, color: palette.primary, fallback: entry.icon),
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, color: palette.onSurface))),
                Padding(
                  padding: const EdgeInsets.only(right: SettingsMetrics.inset),
                  child: SettingsSwitch(
                    value: _isOn(id, layout, catalog),
                    onChanged: (on) => update((l) => l.copyWith(visibility: {...l.visibility, id: on})),
                  ),
                ),
              ],
            )),
          ),
          );
        },
      );
    }

    List<Widget> sources() {
      switch (mode) {
        case LibraryMode.manga:
          final shelves = [for (final e in catalog.entries) if (e.isShelf) e];
          if (shelves.isEmpty) return const [];
          final pinnedIds = ref.watch(pinnedSourcesProvider);
          return [
            dim(
              SettingsGroup(
                hasLeading: false,
                header: l10n.settingsCustomizeSourceShelves,
                footer:
                    l10n.settingsCustomizeSourceShelvesFooter,
                children: [
                  for (final entry in shelves)
                    sourceRow(
                      name: entry.title,
                      iconUrl: entry.iconUrl,
                      iconData: entry.iconData,
                      trailing: [
                        pinButton(
                          pinned: pinnedIds.contains('${BrowseSection.sourceId(entry.id) ?? 0}'),
                          name: entry.title,
                          onTap: () => ref.read(sourcePrefsProvider).setPinned(
                            BrowseSection.sourceId(entry.id) ?? 0,
                            !pinnedIds.contains('${BrowseSection.sourceId(entry.id) ?? 0}'),
                          ),
                        ),
                        shelfButton(
                          on: _isOn(entry.id, layout, catalog),
                          name: entry.title,
                          set: (on) => update((l) => l.copyWith(visibility: {...l.visibility, entry.id: on})),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ];
        case LibraryMode.anime:
        case LibraryMode.moviesTV:
          final pins = ref.watch(browseMediaPinSourcesProvider(mode));
          if (pins.isEmpty) return const [];
          return [
            dim(
              SettingsGroup(
                hasLeading: false,
                header: mode == LibraryMode.moviesTV ? l10n.settingsCustomizePinnedAddons : l10n.settingsBrowseShelfPinnedSources,
                footer: l10n.settingsCustomizePinnedFooter,
                children: [
                  for (final s in pins)
                    sourceRow(
                      name: s.name,
                      iconUrl: s.iconUrl,
                      trailing: [
                        pinButton(
                          pinned: ref.watch(pinnedSourcesProvider).contains(s.id),
                          name: s.name,
                          // Shared with Traditional and synced: every kind pins through the same list.
                          onTap: () => ref.read(sourcePrefsProvider).setKey(SettingKeys.pinnedSources, s.id, !ref.read(pinnedSourcesProvider).contains(s.id)),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ];
        case LibraryMode.novels:
          return const [];
      }
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 40).plusBottomInset(context),
      children: [
        // Style: Traditional and Modern side by side.
        // iOS `BrowseStylePicker`: the two drawn thumbnails with check circles.
        SettingsGroup(
          hasLeading: false,
          footer: style.summaryIn(l10n),
          children: [
            BrowseStylePicker(
              value: style.name,
              onChanged: (name) => actions.setStyle(BrowseStyle.values.byName(name)),
            ),
          ],
        ),
        if (modePicker case (final current, final choices, final onChanged))
          // A bare segmented control: the row has a clear background and no insets.
          SettingsGroup(
            hasLeading: false,
            background: const Color(0x00000000),
            footer: l10n.settingsCustomizeModeFooter,
            children: [
              SettingsSegmented<LibraryMode>(
                value: current,
                options: [for (final m in choices) (m, m.title)],
                onChanged: onChanged,
              ),
            ],
          ),
        dim(
          SettingsGroup(
            hasLeading: false,
            header: l10n.settingsCustomizeLook,
            footer: l10n.settingsCustomizeLookFooter(_heroSource),
            children: [
              Container(
                color: settingsCardColor(context),
                padding: const EdgeInsets.all(Spacing.l),
                child: dimContent(Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.settingsCustomizeCards, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.onSurface)),
                    const SizedBox(height: 10),
                    Row(
                      spacing: 10,
                      children: [for (final s in BrowseCardStyle.values) card(s.titleIn(l10n), s)],
                    ),
                  ],
                )),
              ),
              // iOS: "Cover size" over a segmented picker.
              Container(
                color: settingsCardColor(context),
                padding: const EdgeInsets.fromLTRB(Spacing.l, 14, Spacing.l, 14),
                child: dimContent(Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.settingsCustomizeCoverSize, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.onSurface)),
                    const SizedBox(height: 10),
                    SegmentedCapsule<BrowseCoverSize>(
                      value: layout.coverSize,
                      options: [for (final s in BrowseCoverSize.values) (s, s.titleIn(l10n))],
                      onChanged: (v) => update((l) => l.copyWith(coverSize: v)),
                    ),
                  ],
                )),
              ),
              // `Toggle { Label("Featured carousel", systemImage:) }`: a plain symbol in the accent, not an icon tile.
              // Under `.disabled` the row's content greys out with the rest of the section.
              _CarouselRow(
                value: layout.showsHero,
                dimmed: traditional,
                onChanged: (on) => update((l) => l.copyWith(showsHero: on)),
              ),
            ],
          ),
        ),
        dim(
          SettingsGroup(
            hasLeading: false,
            header: l10n.settingsLibrarySectionsHeader,
            footer: l10n.settingsCustomizeSectionsFooter,
            children: [sectionsList()],
          ),
        ),
        ...sources(),
        SettingsGroup(
          hasLeading: false,
          footer: l10n.settingsCustomizeResetFooter(mode.title),
          children: [
            // `Button("Reset to default", role: .destructive).frame(maxWidth: .infinity)`: centred red text.
            SettingsRowBody(
              minHeight: SettingsMetrics.rowHeight,
              identifier: 'browse.customize.reset',
              onTap: () async {
                // `.confirmationDialog(titleVisibility: .visible)`: an action sheet with one destructive action.
                final ok = await confirmDestructive(
                  context,
                  title: l10n.settingsCustomizeResetTitle(mode.title),
                  action: l10n.settingsCustomizeResetAction,
                );
                if (ok) {
                  Haptics.play(HapticEvent.success);
                  await actions.reset(mode);
                }
              },
              child: Center(
                child: Text(
                  l10n.settingsCustomizeResetAction,
                  style: TextStyle(fontSize: 17, letterSpacing: -0.43, color: CupertinoColors.systemRed.resolveFrom(context)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The height of a row in the Sections list (an inset-grouped row in edit mode).
const double _sectionRowHeight = 54;

/// The Featured carousel switch: `Toggle { Label(..., systemImage: "rectangle.on.rectangle.angled") }`, the symbol
/// 13 pt in and 15 pt before the title; [dimmed] (Traditional) greys out the whole content, not the row background.
class _CarouselRow extends StatelessWidget implements SettingsSeparatorInset {
  const _CarouselRow({required this.value, required this.dimmed, required this.onChanged});
  final bool value;
  final bool dimmed;
  final ValueChanged<bool> onChanged;

  @override
  double get separatorInset => 13.3 + 29 + 15;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SettingsRowBody(
      minHeight: SettingsMetrics.rowHeight,
      padding: const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11),
      child: Opacity(
        opacity: dimmed ? 0.45 : 1,
        child: Row(
        children: [
          SizedBox(
            width: 29,
            child: Center(
              child: SfSymbol(
                'rectangle.on.rectangle.angled',
                size: 19,
                color: palette.primary,
                fallback: CupertinoIcons.rectangle_on_rectangle_angled,
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Text(
              context.l10n.settingsCustomizeFeaturedCarousel,
              style: TextStyle(fontSize: 17, height: 22 / 17, letterSpacing: -0.43, color: palette.onSurface),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Transform.translate(
              offset: const Offset(1.3, 0),
              child: SettingsSwitch(value: value, onChanged: onChanged),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// A hairline along the bottom edge, starting [inset] in (where the row's text starts).
class _InsetSeparator extends Decoration {
  const _InsetSeparator({required this.color, required this.inset});
  final Color color;
  final double inset;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _InsetSeparatorPainter(this);
}

class _InsetSeparatorPainter extends BoxPainter {
  _InsetSeparatorPainter(this.decoration);
  final _InsetSeparator decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    canvas.drawRect(
      Rect.fromLTWH(offset.dx + decoration.inset, offset.dy + size.height - 0.5, size.width - decoration.inset, 0.5),
      Paint()..color = decoration.color,
    );
  }
}

/// Done as iOS 26 draws a `.confirmationAction` toolbar item here: a neutral glass capsule with the text in the accent.
class _DoneCapsule extends StatelessWidget {
  const _DoneCapsule({required this.accent, required this.onPressed});
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.commonDone,
      onTap: onPressed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          height: 44,
          child: LiquidGlass(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: accent)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
