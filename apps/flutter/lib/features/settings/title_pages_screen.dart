/// Settings > Appearance > Title pages (iOS `TitlePagesSettingsView`, `TitlePageEditor`, `TitleMenuOrderView`): pick a
/// kind of page, see its top live, and change the button bar, Share, the menu and the second title.
///
/// [TitlePageEditor] is also what a title page's "Customize page" sheet shows ([TitlePageEditorSheet]), with the open
/// title as [TitlePreviewContent].
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../browse/swipe_actions.dart';
import 'title_page_layout.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

class TitlePagesSettingsScreen extends StatefulWidget {
  const TitlePagesSettingsScreen({super.key});

  @override
  State<TitlePagesSettingsScreen> createState() => _TitlePagesSettingsScreenState();
}

class _TitlePagesSettingsScreenState extends State<TitlePagesSettingsScreen> {
  var _kind = TitlePageKind.manga;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.settingsTitlePagesTitle),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.m, Spacing.l, 0),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<TitlePageKind>(
                  groupValue: _kind,
                  backgroundColor: palette.onSurface.withValues(alpha: 0.08),
                  thumbColor: palette.surface,
                  onValueChanged: (v) {
                    if (v != null) setState(() => _kind = v);
                  },
                  children: {
                    for (final k in TitlePageKind.values)
                      k: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(k.titleIn(context.l10n), style: TextStyle(fontSize: 13, color: palette.onSurface)),
                      ),
                  },
                ),
              ),
            ),
            Expanded(
              child: TitlePageEditor(key: ValueKey(_kind), kind: _kind),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Customize page...": the editor in a sheet over the page.
class TitlePageEditorSheet extends StatelessWidget {
  const TitlePageEditorSheet({super.key, required this.kind, this.content});
  final TitlePageKind kind;
  final TitlePreviewContent? content;

  /// Shows the editor over the title page (its "Customize page…" menu item): `.presentationDetents([.medium,
  /// .large])` with `.presentationBackgroundInteraction(.enabled(upThrough: .medium))`, so the title page stays live
  /// and interactive behind the sheet at medium.
  static Future<void> show(BuildContext context, TitlePageKind kind, {TitlePreviewContent? content}) =>
      showDetentSheet<void>(
        context,
        backgroundInteraction: true,
        builder: (_) => TitlePageEditorSheet(kind: kind, content: content),
      );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.settingsTitlePagesCustomizePage),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: TitlePageEditor(kind: kind, content: content),
      ),
    );
  }
}

/// What the preview shows of the open title.
class TitlePreviewContent {
  const TitlePreviewContent({
    required this.title,
    this.otherTitle,
    this.details = const [],
    this.inLibrary = false,
    this.cover,
  });

  final String title;

  /// The other name (original or English), shown when the layout says so and it differs.
  final String? otherTitle;

  /// The lines under the name: an icon and its text.
  final List<(IconData, String)> details;
  final bool inLibrary;
  final Widget? cover;
}

/// A live preview of the header on top and the layout's settings under it.
class TitlePageEditor extends ConsumerStatefulWidget {
  const TitlePageEditor({super.key, required this.kind, this.content});
  final TitlePageKind kind;
  final TitlePreviewContent? content;

  @override
  ConsumerState<TitlePageEditor> createState() => _TitlePageEditorState();
}

class _TitlePageEditorState extends ConsumerState<TitlePageEditor> {
  late final TitleLayoutController _stored = TitleLayoutController(ref, widget.kind);

  TitlePageKind get kind => widget.kind;

  /// The In the bar section's Reorder / Done (`editMode` active: delete buttons and drag handles).
  var _reordering = false;

  /// iOS `Menu { Button(action.title, systemImage:) }` under "Add a button".
  Future<void> _addButton(TitlePageLayout layout) => showYorinMenu(context, [
    for (final a in TitleAction.available(kind))
      if (!layout.barButtons.contains(a))
        YorinMenuAction(
          label: a.titleIn(context.l10n),
          icon: a.icon,
          symbol: a.symbol,
          onTap: () => _stored.set(_stored.value.copyWith(barButtons: [..._stored.value.barButtons, a])),
        ),
  ]);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final layout = _stored.value;
    final offered = TitleAction.available(kind);
    final shown = [
      for (final b in layout.barButtons)
        if (offered.contains(b)) b,
    ];
    final addable = offered.where((a) => !layout.barButtons.contains(a)).toList();
    final menuCount = layout.menuItems([for (final i in TitleMenuItem.items(kind)) i.id]).length;

    void update(TitlePageLayout next) => _stored.set(next);

    void remove(TitleAction action) => update(
      layout.copyWith(
        barButtons: [
          for (final b in layout.barButtons)
            if (b != action) b,
        ],
      ),
    );
    final accent = palette.readableAccent(settingsCardColor(context));
    Widget barRow(TitleAction action, int index) {
      // `Label(action.title, systemImage:)`: the symbol in the tint, 13 pt in and 15 pt before the text.
      final label = Row(
        children: [
          SizedBox(
            width: 29,
            child: Center(
              child: SfSymbol(action.symbol, size: 17, color: accent, fallback: action.icon),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Text(
              action.titleIn(context.l10n),
              style: TextStyle(fontSize: SettingsMetrics.titleSize, color: palette.onSurface),
            ),
          ),
        ],
      );
      if (_reordering) {
        // Edit mode: the red delete button before the label and the drag handle at the end.
        return Container(
          key: ValueKey(action),
          color: settingsCardColor(context),
          constraints: const BoxConstraints(minHeight: SettingsMetrics.rowHeight),
          padding: const EdgeInsets.only(left: 13.3),
          child: Row(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => remove(action),
                child: Semantics(
                  button: true,
                  label: context.l10n.settingsDeleteNamed(action.titleIn(context.l10n)),
                  child: const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(CupertinoIcons.minus_circle_fill, size: 22, color: CupertinoColors.systemRed),
                  ),
                ),
              ),
              Expanded(child: label),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 12),
                  child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: settingsSecondaryLabel(context)),
                ),
              ),
            ],
          ),
        );
      }
      // Out of edit mode: swipe the row to delete it (`.onDelete`).
      return SwipeActionsRow(
        key: ValueKey(action),
        actions: [SwipeAction(label: context.l10n.commonDelete, color: CupertinoColors.systemRed, onTap: () => remove(action))],
        child: Container(
          color: settingsCardColor(context),
          constraints: const BoxConstraints(minHeight: SettingsMetrics.rowHeight),
          padding: const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11),
          child: label,
        ),
      );
    }

    // iOS: the preview is pinned above the `Form`; only the settings scroll.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(Spacing.l),
          child: TitlePagePreview(kind: kind, layout: layout, content: widget.content),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 40).plusBottomInset(context),
            children: [
              SettingsGroup(
                hasLeading: false,
                header: context.l10n.settingsTitlePagesButtonBar,
                children: [
                  // `Picker("Style").pickerStyle(.segmented)`.
                  SettingsSegmented<TitleBarStyle>(
                    value: layout.barStyle,
                    options: [for (final s in TitleBarStyle.values) (s, s.titleIn(context.l10n))],
                    onChanged: (v) => update(layout.copyWith(barStyle: v)),
                  ),
                  SettingsPickerRow<TitleIconColor>(
                    title: context.l10n.settingsTitlePagesIcons,
                    value: layout.iconColor,
                    options: [for (final c in TitleIconColor.values) (c, c.titleIn(context.l10n))],
                    onChanged: (v) => update(layout.copyWith(iconColor: v)),
                  ),
                ],
              ),
              SettingsGroup(
                hasLeading: true,
                header: context.l10n.settingsTitlePagesInTheBar,
                headerTrailing: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _reordering = !_reordering),
                  child: Text(
                    _reordering ? context.l10n.commonDone : context.l10n.settingsReorder,
                    style: TextStyle(fontSize: 15, color: palette.readableAccent(palette.background)),
                  ),
                ),
                footer: context.l10n.settingsTitlePagesInTheBarFooter(layout.barStyle.maxButtons, layout.barStyle.titleIn(context.l10n)),
                children: [
                  if (shown.isNotEmpty)
                    ReorderableList(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: shown.length,
                      onReorderItem: (from, to) {
                        final moved = [...shown];
                        moved.insert(to, moved.removeAt(from));
                        update(
                          layout.copyWith(
                            barButtons: TitlePageLayout.merged(layout.barButtons, shown: shown, reordered: moved),
                          ),
                        );
                      },
                      itemBuilder: (context, i) => barRow(shown[i], i),
                    ),
                  if (addable.isNotEmpty)
                    // `Menu { … } label: { Label("Add a button", systemImage: "plus") }`.
                    SettingsLabelRow(
                      title: context.l10n.settingsTitlePagesAddButton,
                      color: accent,
                      leading: Icon(CupertinoIcons.plus, size: 20, color: accent),
                      onTap: () => _addButton(layout),
                    ),
                ],
              ),
              SettingsGroup(
                hasLeading: false,
                header: context.l10n.settingsTitlePagesTopRight,
                children: [
                  SettingsSwitchRow(
                    title: context.l10n.settingsTitlePagesShareButton,
                    subtitle: context.l10n.settingsTitlePagesShareButtonSubtitle,
                    value: layout.topShare,
                    onChanged: (v) => update(layout.copyWith(topShare: v)),
                  ),
                ],
              ),
              SettingsGroup(
                hasLeading: false,
                header: context.l10n.settingsTitlePagesMenu,
                children: [
                  SettingsValueRow(
                    title: context.l10n.settingsTitlePagesChooseAndOrder,
                    value: context.l10n.settingsTitlePagesItemCount(menuCount),
                    onTap: () => Navigator.of(context).push(
                      YorinPageRoute<void>(
                        title: context.l10n.settingsTitlePagesMenu,
                        builder: (_) => TitleMenuOrderScreen(kind: kind),
                      ),
                    ),
                  ),
                ],
              ),
              SettingsGroup(
                hasLeading: false,
                header: context.l10n.settingsTitlePagesTitleHeader,
                children: [
                  SettingsSwitchRow(
                    title: context.l10n.settingsTitlePagesShowOtherTitle,
                    subtitle: context.l10n.settingsTitlePagesShowOtherTitleSubtitle,
                    value: layout.showOtherTitle,
                    onChanged: (v) => update(layout.copyWith(showOtherTitle: v)),
                  ),
                ],
              ),
              SettingsGroup(
                hasLeading: false,
                footer: context.l10n.settingsTitlePagesSameFooter,
                children: [
                  SettingsSwitchRow(
                    title: context.l10n.settingsTitlePagesSameForEvery,
                    value: _stored.sameForEveryType,
                    onChanged: _stored.setSameForEveryType,
                  ),
                  SettingsButtonRow(
                    title: context.l10n.settingsCustomizeResetAction,
                    destructive: true,
                    onTap: () async {
                      final ok = await confirmSettingsAction(
                        context,
                        title: context.l10n.settingsTitlePagesResetTitle,
                        confirmLabel: context.l10n.settingsCustomizeResetAction,
                      );
                      if (ok) await _stored.reset();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Which entries the menu shows and in what order; "Customize page..." stays last whatever is chosen.
class TitleMenuOrderScreen extends ConsumerWidget {
  const TitleMenuOrderScreen({super.key, required this.kind, this.social = false});
  final TitlePageKind kind;
  final bool social;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final stored = TitleLayoutController(ref, kind);
    final layout = stored.value;
    final items = TitleMenuItem.items(kind, social: social);
    final byId = {for (final i in items) i.id: i};
    final all = layout.arranged([for (final i in items) i.id]);
    // Actions are pinned at the top of the menu while they are not in the bar, so they are not listed here.
    final order = [
      for (final id in all)
        if (!TitlePageLayout.isAction(id)) id,
    ];

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.settingsTitlePagesMenu),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40).plusBottomInset(context),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.m),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: ReorderableList(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: order.length,
                  onReorderItem: (from, to) {
                    final moved = [...order];
                    moved.insert(to, moved.removeAt(from));
                    stored.set(
                      layout.copyWith(
                        menuOrder: TitlePageLayout.merged(all, shown: order, reordered: moved),
                      ),
                    );
                  },
                  itemBuilder: (context, i) {
                    final id = order[i];
                    final item = byId[id];
                    final visible = !layout.menuHidden.contains(id);
                    return Container(
                      key: ValueKey(id),
                      color: palette.surface,
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.only(left: Spacing.l),
                      child: Row(
                        children: [
                          Icon(
                            item?.icon ?? CupertinoIcons.circle,
                            size: 20,
                            color: palette.readableAccent(palette.surface),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              item?.titleIn(context.l10n) ?? id,
                              style: TextStyle(
                                fontSize: 17,
                                color: visible ? palette.onSurface : palette.secondaryText,
                              ),
                            ),
                          ),
                          CupertinoSwitch(
                            value: visible,
                            activeTrackColor: palette.primary,
                            onChanged: (on) => stored.set(
                              layout.copyWith(
                                menuHidden: [
                                  for (final h in layout.menuHidden)
                                    if (h != id) h,
                                  if (!on) id,
                                ],
                              ),
                            ),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: palette.secondaryText),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
              child: Text(
                context.l10n.settingsTitlePagesMenuFooter,
                style: TextStyle(fontSize: 13, color: palette.secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top of a title page drawn with the layout being edited: the back button and the Share / menu capsule, the cover
/// with the name, other name and detail lines, and the button bar.
class TitlePagePreview extends StatelessWidget {
  const TitlePagePreview({super.key, required this.kind, required this.layout, this.content});
  final TitlePageKind kind;
  final TitlePageLayout layout;
  final TitlePreviewContent? content;

  /// The sample lines when there is no [content]: an author's name, a status and a source's name.
  List<(IconData, String)> _details(L10n l10n) =>
      content?.details ??
      [
        (CupertinoIcons.person, 'Rin Aoki'),
        (CupertinoIcons.clock, l10n.settingsTitlePagesPreviewOngoing),
        (CupertinoIcons.compass, 'Example Source'),
      ];

  String? get _other {
    final c = content;
    if (c == null) return layout.showOtherTitle ? '月光のアーカイブ' : null;
    return TitlePageLayout.otherTitle(shown: c.title, other: c.otherTitle, enabled: layout.showOtherTitle);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final tint = layout.iconColor == TitleIconColor.white ? palette.onSurface : palette.readableAccent(card);
    final glass = palette.onSurface.withValues(alpha: 0.08);
    final other = _other;
    final buttons = layout.shownButtons(TitleAction.available(kind).toSet());

    Widget barButton(TitleAction action, {required bool beside}) {
      final inLibrary = action == TitleAction.library && (content?.inLibrary ?? true);
      final label = inLibrary ? context.l10n.settingsTitlePagesInLibrary : action.titleIn(context.l10n);
      final icon = inLibrary ? CupertinoIcons.heart_fill : action.icon;
      final color = layout.iconColor == TitleIconColor.white ? palette.onSurface : tint;
      switch (layout.barStyle) {
        case TitleBarStyle.connected:
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: beside
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 18, color: color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: color),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        Icon(icon, size: 20, color: color),
                        const SizedBox(height: 3),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: color),
                        ),
                      ],
                    ),
            ),
          );
        case TitleBarStyle.tiles:
          return Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: glass, borderRadius: BorderRadius.circular(10)),
              child: Column(
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: color),
                  ),
                ],
              ),
            ),
          );
        case TitleBarStyle.compact:
          return Expanded(
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: glass, shape: BoxShape.circle),
                  child: Icon(icon, size: 20, color: color),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: color),
                ),
              ],
            ),
          );
      }
    }

    Widget bar() {
      final beside = TitlePageLayout.labelsBeside(buttons.length);
      final children = [for (final b in buttons) barButton(b, beside: beside)];
      if (layout.barStyle == TitleBarStyle.connected) {
        return Container(
          decoration: BoxDecoration(color: glass, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              for (final (i, c) in children.indexed) ...[
                if (i > 0) Container(width: 0.5, height: 26, color: palette.separator),
                c,
              ],
            ],
          ),
        );
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }

    return IgnorePointer(
      child: Semantics(
        label: context.l10n.settingsTitlePagesPreview,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: glass, shape: BoxShape.circle),
                    child: Icon(CupertinoIcons.chevron_left, size: 18, color: tint),
                  ),
                  const Spacer(),
                  Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(color: glass, borderRadius: BorderRadius.circular(17)),
                    child: Row(
                      children: [
                        if (layout.topShare)
                          SizedBox(width: 38, child: Icon(CupertinoIcons.share, size: 18, color: tint)),
                        SizedBox(width: 38, child: Icon(CupertinoIcons.ellipsis, size: 18, color: tint)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 72,
                    height: 108,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [palette.primary, palette.primary.withValues(alpha: 0.4)],
                      ),
                    ),
                    child: content?.cover,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          content?.title ?? 'Moonlit Archive',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                        ),
                        if (other != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              other,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: palette.secondaryText),
                            ),
                          ),
                        for (final (icon, text) in _details(context.l10n))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                              children: [
                                Icon(icon, size: 12, color: palette.secondaryText),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: palette.secondaryText),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              bar(),
            ],
          ),
        ),
      ),
    );
  }
}
