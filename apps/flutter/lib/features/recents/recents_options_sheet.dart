import 'dart:ui' show ImageFilter;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../search/search_widgets.dart' show InsetSection;
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import 'capsule_segments.dart';
import 'recents_logic.dart';
import 'recents_options.dart';
import '../../design/widgets/yorin_menu.dart';

enum RecentsOptionsTab {
  general,
  history,
  updates;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        general => l10n.recentsOptionsTabGeneral,
        history => l10n.recentsOptionsTabHistory,
        updates => l10n.recentsOptionsTabUpdates,
      };

  /// J2K opens the sheet on the tab of the list being shown.
  static RecentsOptionsTab forViewType(RecentsViewType type) => switch (type) {
        RecentsViewType.history => RecentsOptionsTab.history,
        RecentsViewType.updates => RecentsOptionsTab.updates,
        _ => RecentsOptionsTab.general,
      };
}

/// Shows J2K's `TabbedRecentsOptionsSheet`: General, History and Updates display options. [clearHistory] runs after
/// the user confirms "Clear history".
Future<void> showRecentsOptionsSheet(
  BuildContext context, {
  required RecentsOptionsTab startingTab,
  required VoidCallback clearHistory,
}) =>
    showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => DetentSheet(
        child: RecentsOptionsSheet(startingTab: startingTab, clearHistory: clearHistory),
      ),
    );

/// An iOS 26 sheet with `.presentationDetents([.medium, .large])`: at the medium detent it floats 8 points in from
/// the screen's edges with the device's corner radius; dragging the top up opens it to the large detent, dragging it
/// down goes back or dismisses.
class DetentSheet extends StatefulWidget {
  const DetentSheet({super.key, required this.child, this.dismissible = true, this.glass = false});
  final Widget child;

  /// The iOS 26 default sheet background: translucent glass (the page blurred through it) at the medium detent,
  /// opaque at the large one. The content draws no background of its own.
  final bool glass;

  /// False: `.interactiveDismissDisabled()`, dragging down from the medium detent springs back.
  final bool dismissible;

  /// The glass sheet's tint over the blurred page, and the blur.
  static const glassAlpha = 0.72;
  static const glassBlur = 24.0;

  @override
  State<DetentSheet> createState() => _DetentSheetState();
}

class _DetentSheetState extends State<DetentSheet> {
  bool _large = false;
  double _drag = 0;

  void _end(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_drag < -60 || velocity < -600) {
      setState(() {
        _large = true;
        _drag = 0;
      });
    } else if (_drag > 80 || velocity > 600) {
      if (_large) {
        setState(() {
          _large = false;
          _drag = 0;
        });
      } else if (widget.dismissible) {
        Navigator.of(context).pop();
      } else {
        setState(() => _drag = 0);
      }
    } else {
      setState(() => _drag = 0);
    }
  }

  /// A drag in the sheet's list (iOS: the list's pan drives the sheet first). At medium, dragging the list up grows
  /// the sheet to large instead of scrolling it; at large, pulling the list down past its top goes back to medium.
  /// Works through nested navigators (Where to watch), whose routes each bring their own scroll controller.
  bool _listScrolled(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (!_large && notification is ScrollUpdateNotification && notification.dragDetails != null) {
      final delta = notification.scrollDelta ?? 0;
      if (delta > 0) {
        setState(() => _large = true);
        // The list stays at its top: the drag went to the sheet.
        final position = Scrollable.maybeOf(notification.context!)?.position;
        if (position != null) position.jumpTo(position.minScrollExtent);
      }
    } else if (_large && _pulledPastTop(notification)) {
      setState(() => _large = false);
    }
    return false;
  }

  /// A finger pulling the list down past its top: an overscroll (clamping) or a bounce below it (iOS physics).
  static bool _pulledPastTop(ScrollNotification n) => switch (n) {
        OverscrollNotification(:final dragDetails?, :final overscroll) when overscroll < 0 => dragDetails.delta.dy > 0,
        ScrollUpdateNotification(:final dragDetails?, :final scrollDelta?) =>
          scrollDelta < 0 && dragDetails.delta.dy > 0 && n.metrics.pixels < n.metrics.minScrollExtent - 24,
        _ => false,
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final media = MediaQuery.of(context);
    final medium = media.size.height * 0.5;
    final large = media.size.height - media.padding.top - 10;
    final height = ((_large ? large : medium) - _drag).clamp(120.0, large);
    final inset = _large ? 0.0 : 8.0;
    return Align(
      alignment: Alignment.bottomCenter,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.fromLTRB(inset, 0, inset, inset),
        child: AnimatedContainer(
          duration: Duration(milliseconds: _drag == 0 ? 280 : 0),
          curve: Curves.easeOutCubic,
          height: height,
          constraints: const BoxConstraints(maxWidth: 640),
          decoration: ShapeDecoration(
            color: widget.glass && !_large ? palette.background.withValues(alpha: DetentSheet.glassAlpha) : palette.background,
            shape: RoundedSuperellipseBorder(
              borderRadius: _large
                  ? const BorderRadius.vertical(top: Radius.circular(38))
                  : BorderRadius.circular(38),
            ),
            shadows: const [BoxShadow(color: Color(0x26000000), blurRadius: 24)],
          ),
          clipBehavior: Clip.antiAlias,
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: !_large,
            child: Stack(
              children: [
                if (widget.glass && !_large)
                  Positioned.fill(
                    child: GlassBackdrop(
                      solid: context.palette.background,
                      filter: ImageFilter.blur(sigmaX: DetentSheet.glassBlur, sigmaY: DetentSheet.glassBlur),
                      child: const SizedBox.expand(),
                    ),
                  ),
                Positioned.fill(
                  child: NotificationListener<ScrollNotification>(onNotification: _listScrolled, child: widget.child),
                ),
                // The grabber, and the strip it sits in, take the drags.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 22,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
                    onVerticalDragEnd: _end,
                    child: Align(
                      alignment: const Alignment(0, -0.2),
                      child: Container(
                        width: 36,
                        height: 5,
                        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.2), shape: const StadiumBorder()),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RecentsOptionsSheet extends ConsumerStatefulWidget {
  const RecentsOptionsSheet({super.key, required this.startingTab, required this.clearHistory});

  final RecentsOptionsTab startingTab;
  final VoidCallback clearHistory;

  @override
  ConsumerState<RecentsOptionsSheet> createState() => _RecentsOptionsSheetState();
}

class _RecentsOptionsSheetState extends ConsumerState<RecentsOptionsSheet> {
  late RecentsOptionsTab _tab = widget.startingTab;

  void _update(RecentsOptions Function(RecentsOptions) change) =>
      ref.read(recentsOptionsProvider.notifier).update(change);

  Future<void> _confirmClear() async {
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(context.l10n.recentsClearHistoryConfirm),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.libraryClear),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (confirmed == true) widget.clearHistory();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final options = ref.watch(recentsOptionsProvider);
    return DefaultTextStyle(
        // The theme's text style, so the sheet keeps the system font family.
        style: CupertinoTheme.of(context).textTheme.textStyle.merge(IosType.body.copyWith(color: palette.onSurface)),
        child: Column(
          children: [
            // `.navigationTitle("Display options")`, inline; the sheet has no buttons.
            SizedBox(
              height: 64,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    header: true,
                    child: Text(context.l10n.recentsDisplayOptions, style: IosType.headline.copyWith(color: palette.onSurface)),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 4, Spacing.l, 20),
              child: CapsuleSegments<RecentsOptionsTab>(
                values: RecentsOptionsTab.values,
                selected: _tab,
                titleOf: (t) => t.label(context.l10n),
                onChanged: (t) => setState(() => _tab = t),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Spacing.l),
                children: switch (_tab) {
                  RecentsOptionsTab.general => _general(options),
                  RecentsOptionsTab.history => _history(options),
                  RecentsOptionsTab.updates => _updates(options),
                },
              ),
            ),
          ],
        ),
    );
  }

  List<Widget> _general(RecentsOptions o) => [
        InsetSection(
          children: [
            OptionToggle(
              title: context.l10n.recentsOptionToday,
              subtitle: context.l10n.recentsOptionTodayDetail,
              value: o.showToday,
              onChanged: (v) => _update((s) => s.copyWith(showToday: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionStatsCard,
              subtitle: context.l10n.recentsOptionStatsCardDetail,
              value: o.showReadingStats,
              onChanged: (v) => _update((s) => s.copyWith(showReadingStats: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionRecentlyAdded,
              subtitle: context.l10n.recentsOptionRecentlyAddedDetail,
              value: o.showRecentlyAdded,
              onChanged: (v) => _update((s) => s.copyWith(showRecentlyAdded: v)),
            ),
            OptionPicker<RecentsDownloadButtons>(
              title: context.l10n.recentsOptionDownloadButtons,
              value: o.showDownloads,
              values: RecentsDownloadButtons.values,
              label: (v) => v.label(context.l10n),
              onChanged: (v) => _update((s) => s.copyWith(showDownloads: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionTitleFirst,
              value: o.showTitleFirst,
              onChanged: (v) => _update((s) => s.copyWith(showTitleFirst: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionReadInAll,
              value: o.showReadInAll,
              onChanged: (v) => _update((s) => s.copyWith(showReadInAll: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionRemoveHistory,
              subtitle: context.l10n.recentsOptionRemoveHistoryDetail,
              value: o.showRemoveHistory,
              onChanged: (v) => _update((s) => s.copyWith(showRemoveHistory: v)),
            ),
          ],
        ),
      ];

  List<Widget> _history(RecentsOptions o) => [
        InsetSection(
          children: [
            OptionPicker<RecentsHistoryGrouping>(
              title: context.l10n.recentsOptionGroupChapters,
              value: o.historyGrouping,
              values: RecentsHistoryGrouping.values,
              label: (v) => v.label(context.l10n),
              onChanged: (v) => _update((s) => s.copyWith(historyGrouping: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionCollapse,
              value: o.collapseHistory,
              onChanged: (v) => _update((s) => s.copyWith(collapseHistory: v)),
            ),
          ],
        ),
        const SizedBox(height: 35),
        InsetSection(
          children: [
            PressableRow(
              minHeight: 52,
              onTap: _confirmClear,
              child: Text(context.l10n.recentsClearHistory, style: IosType.body.copyWith(color: CupertinoColors.destructiveRed)),
            ),
          ],
        ),
      ];

  List<Widget> _updates(RecentsOptions o) => [
        InsetSection(
          children: [
            OptionPicker<RecentsHistoryGrouping>(
              title: context.l10n.recentsOptionGroupChapters,
              value: o.updatesGrouping,
              values: RecentsHistoryGrouping.values,
              label: (v) => v.label(context.l10n),
              onChanged: (v) => _update((s) => s.copyWith(updatesGrouping: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionUpdatedTime,
              value: o.showUpdatedTime,
              onChanged: (v) => _update((s) => s.copyWith(showUpdatedTime: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionSortFetched,
              value: o.sortFetchedTime,
              onChanged: (v) => _update((s) => s.copyWith(sortFetchedTime: v)),
            ),
            OptionToggle(
              title: context.l10n.recentsOptionCollapse,
              value: o.collapseUpdates,
              onChanged: (v) => _update((s) => s.copyWith(collapseUpdates: v)),
            ),
          ],
        ),
      ];
}

/// A switch row of a form.
class OptionToggle extends StatelessWidget {
  const OptionToggle({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      toggled: value,
      label: title,
      hint: subtitle,
      excludeSemantics: true,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                    if (subtitle != null)
                      Text(subtitle!, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              const SizedBox(width: Spacing.m),
              CupertinoSwitch(value: value, activeTrackColor: palette.primary, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that picks one of [values] from an action sheet (a SwiftUI menu `Picker`).
class OptionPicker<T> extends StatelessWidget {
  const OptionPicker({
    super.key,
    required this.title,
    required this.value,
    required this.values,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final T value;
  final List<T> values;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      minHeight: 52,
      onTap: () async {
        final picked = await showYorinPicker<T>(context, options: values, titleOf: label, current: value, alignEnd: true);
        if (picked != null) onChanged(picked);
      },
      child: Row(
        children: [
          Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
          // A menu-style Picker's value is in the accent, with the up-down chevrons (`settings-reader`).
          Text(label(value), style: IosType.body.copyWith(color: palette.readableAccent(palette.card(dark: context.isDark)))),
          const SizedBox(width: 6),
          Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: palette.readableAccent(palette.card(dark: context.isDark))),
        ],
      ),
    );
  }
}
