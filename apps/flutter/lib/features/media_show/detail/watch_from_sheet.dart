/// "Watch E5 from" (the approved "Simpler Play" redesign): Watching from and Where to watch in one sheet. Sub | Dub,
/// one row per source with its status for the episode, a check on the current one with "Servers" to its stream list,
/// and "Add-ons & torrents" last. Tapping a source switches Watching from to it and plays.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/detent_sheet.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/source_label.dart';
import '../../../domain/media/watch_dock.dart';
import '../../../domain/media/watch_source.dart';
import '../../../l10n/l10n.dart';
import '../show/show_parts.dart' show ShowSubDubToggle;
import 'media_source_switcher.dart' show WatchChoice;

/// What the sheet shows and does; the title page fills it in.
class WatchFromSheetConfig {
  const WatchFromSheetConfig({
    required this.episodeLabel,
    required this.title,
    required this.rows,
    required this.statusOf,
    required this.onPick,
    required this.onServers,
    required this.accent,
    required this.onAccent,
    this.showsSubDub = false,
    this.dub = false,
    this.onKind,
    this.offersAddons = false,
    this.onAddons,
    this.note,
    this.onRetry,
  });

  /// "E5".
  final String episodeLabel;
  final String title;
  final List<PlaySourceRow> rows;

  /// A row's status; null keeps the row's caption (a source that can't be checked without searching it).
  final Future<SourceStatus?> Function(PlaySourceChoice choice) statusOf;
  final ValueChanged<PlaySourceChoice> onPick;

  /// The current source's stream list.
  final VoidCallback onServers;
  final Color accent;
  final Color onAccent;
  final bool showsSubDub;
  final bool dub;
  final ValueChanged<bool>? onKind;
  final bool offersAddons;
  final VoidCallback? onAddons;

  /// "No source could play E5", with Retry.
  final String? note;
  final VoidCallback? onRetry;
}

Future<void> showWatchFromSheet(BuildContext context, WatchFromSheetConfig config) {
  final palette = context.palette;
  final dark = context.isDark;
  final cupertino = CupertinoTheme.of(context);
  return showDetentSheet<void>(
    context,
    builder: (_) => YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoTheme(data: cupertino, child: _WatchFromSheet(config: config)),
    ),
  );
}

class _WatchFromSheet extends StatelessWidget {
  const _WatchFromSheet({required this.config});
  final WatchFromSheetConfig config;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ColoredBox(
      color: palette.background,
      child: ListView(
        padding: const EdgeInsets.only(top: Spacing.xl, bottom: Spacing.xxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.m),
            child: Text(context.l10n.mediaWatchFromTitle(config.episodeLabel), style: IosType.title3.copyWith(color: palette.onSurface)),
          ),
          WatchFromList(
            config: config,
            // A pick closes the sheet, then acts.
            beforeAction: () => Navigator.of(context, rootNavigator: true).pop(),
          ),
        ],
      ),
    );
  }
}

/// The body of "Watch E5 from": the note, Sub | Dub, the source rows and "Add-ons & torrents". The sheet shows it
/// under its title ([beforeAction] closes the sheet); a tablet's title page keeps it in its panel, where Sub | Dub
/// sits in the panel's own heading ([showSubDub] false) and a pick leaves the list in place.
class WatchFromList extends StatefulWidget {
  const WatchFromList({super.key, required this.config, this.beforeAction, this.showSubDub = true, this.showFooter = true});
  final WatchFromSheetConfig config;
  final VoidCallback? beforeAction;
  final bool showSubDub;
  final bool showFooter;

  @override
  State<WatchFromList> createState() => _WatchFromListState();
}

class _WatchFromListState extends State<WatchFromList> {
  late bool _dub = widget.config.dub;
  late final Map<String, Future<SourceStatus?>> _statuses = {
    for (final r in widget.config.rows)
      r.id: widget.config.statusOf(r.choice),
  };

  void _then(VoidCallback action) {
    HapticFeedback.selectionClick();
    widget.beforeAction?.call();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final palette = context.palette;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
          if (c.note != null)
            GroupedSection(children: [
              Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Row(children: [
                  Icon(CupertinoIcons.exclamationmark_circle, size: 18, color: palette.secondaryText),
                  const SizedBox(width: Spacing.s),
                  Expanded(child: Text(c.note!, style: IosType.subheadline.semibold.copyWith(color: palette.secondaryText))),
                  if (c.onRetry != null)
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: () => _then(c.onRetry!),
                      child: Text(l10n.commonRetry),
                    ),
                ]),
              ),
            ]),
          if (c.showsSubDub && widget.showSubDub)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.l),
              child: Center(
                child: ShowSubDubToggle(
                  dub: _dub,
                  accent: c.accent,
                  onAccent: c.onAccent,
                  onChoose: (dub) {
                    setState(() => _dub = dub);
                    c.onKind?.call(dub);
                  },
                ),
              ),
            ),
          GroupedSection(
            footer: widget.showFooter ? l10n.mediaWatchFromFooter(c.title) : null,
            children: [
              for (final row in c.rows)
                _SourceRow(
                  row: row,
                  status: _statuses[row.id]!,
                  episodeLabel: c.episodeLabel,
                  onTap: () => _then(() => c.onPick(row.choice)),
                  onServers: row.isCurrent ? () => _then(c.onServers) : null,
                ),
              if (c.offersAddons && c.onAddons != null)
                PressableRow(
                  minHeight: 52,
                  onTap: () => _then(c.onAddons!),
                  child: Row(children: [
                    Icon(CupertinoIcons.square_stack_3d_up_fill, size: 26, color: palette.secondaryText),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l10n.mediaAddonsTorrents, style: IosType.body.copyWith(color: palette.onSurface)),
                        Text(l10n.mediaAddonsTorrentsDetail, style: IosType.caption.copyWith(color: palette.secondaryText)),
                      ]),
                    ),
                  ]),
                ),
            ],
          ),
      ],
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.row,
    required this.status,
    required this.episodeLabel,
    required this.onTap,
    this.onServers,
  });

  final PlaySourceRow row;
  final Future<SourceStatus?> status;
  final String episodeLabel;
  final VoidCallback onTap;
  final VoidCallback? onServers;

  String _text(BuildContext context, SourceStatus? s) {
    final l10n = context.l10n;
    return switch (s) {
      null => row.caption,
      SourceChecking() => l10n.mediaSourceChecking,
      SourceMissing() => l10n.mediaSourceLacksEpisode(episodeLabel),
      SourceFound(:final servers, :final quality) => servers == null
          ? (quality ?? l10n.mediaSourceHasEpisode(episodeLabel))
          : quality == null
              ? l10n.mediaSourceCount(servers)
              : l10n.mediaSourceStatusServers(quality, servers),
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return FutureBuilder<SourceStatus?>(
      future: status,
      builder: (context, snapshot) {
        final s = snapshot.connectionState == ConnectionState.done ? snapshot.data : const SourceChecking();
        final missing = s is SourceMissing;
        final choice = row.choice;
        return PressableRow(
          minHeight: 52,
          onTap: onTap,
          child: Opacity(
            opacity: missing ? 0.5 : 1,
            child: Semantics(
              container: true,
              label: '${WatchSourceKind.spoken(name: choice.name, kind: choice.kind)}, ${_text(context, s)}',
              excludeSemantics: true,
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SourceLabel(
                        name: choice.name,
                        kind: choice.kind,
                        iconUrl: choice.iconUrl,
                        size: 26,
                        textStyle: IosType.body.copyWith(color: palette.onSurface),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        _text(context, s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption.copyWith(color: palette.secondaryText),
                      ),
                    ),
                  ]),
                ),
                if (row.isCurrent) ...[
                  Icon(CupertinoIcons.checkmark_alt, size: 18, color: palette.primary),
                  if (onServers != null)
                    CupertinoButton(
                      padding: const EdgeInsets.only(left: Spacing.m),
                      minimumSize: Size.zero,
                      onPressed: onServers,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(context.l10n.mediaSourceServers, style: IosType.subheadline.copyWith(color: palette.primary)),
                        Icon(CupertinoIcons.chevron_right, size: 12, color: palette.primary),
                      ]),
                    ),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// The bottom dock of an anime page: the source chip on the left (opens the sheet) and the Play capsule on the right
/// (a long press opens the sheet too).
class WatchDockBar extends StatelessWidget {
  const WatchDockBar({
    super.key,
    required this.choices,
    required this.source,
    required this.dub,
    required this.switching,
    required this.playLabel,
    required this.accent,
    required this.onAccent,
    required this.onChip,
    required this.onPlay,
    required this.onChoose,
  });

  final List<WatchChoice> choices;

  /// The source the chip names; null says "Best match".
  final ({String name, WatchChoice? choice})? source;

  /// Sub or Dub in the chip's small line; null when the title has no choice.
  final bool? dub;
  final bool switching;
  final String playLabel;
  final Color accent;
  final Color onAccent;
  final VoidCallback onChip;
  final VoidCallback onPlay;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = CupertinoColors.label.resolveFrom(context);
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final name = source?.name ?? l10n.mediaBestMatch;
    final small = dub == null
        ? l10n.mediaWatchingFromLabel
        : l10n.mediaDockWatchingFrom(dub! ? l10n.mediaDub : l10n.mediaSub);
    final choice = source?.choice;
    return Row(children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            label: '$small, $name',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: switching ? null : onChip,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
                  shape: StadiumBorder(side: BorderSide(color: label.withValues(alpha: 0.12), width: 0.5)),
                  shadows: const [BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 4))],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    WatchSourceIcon(kind: choice?.kind, iconUrl: choice?.iconUrl, size: 28),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(small, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(fontSize: 11, color: secondary)),
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: label)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    if (switching)
                      const CupertinoActivityIndicator(radius: 7)
                    else
                      Icon(CupertinoIcons.chevron_up, size: 11, weight: 700, color: secondary),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Semantics(
        button: true,
        label: playLabel,
        customSemanticsActions: {CustomSemanticsAction(label: l10n.mediaChooseSource): onChoose},
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onPlay,
          onLongPress: () {
            HapticFeedback.mediumImpact();
            onChoose();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: accent,
              shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 6))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(CupertinoIcons.play_fill, size: 18, color: onAccent),
              const SizedBox(width: 8),
              Text(playLabel, style: IosType.headline.copyWith(color: onAccent)),
            ]),
          ),
        ),
      ),
    ]);
  }
}
