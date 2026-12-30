/// Small pieces the tracking screens share: the tracker's logo tile, the poster badge, a wheel picker sheet and a
/// date picker sheet.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// The tracker's logo on its tile (`TrackerLogo`): its initials, white on its colour.
class TrackerLogo extends StatelessWidget {
  const TrackerLogo({super.key, required this.tracker, this.size = 28});

  final MediaTracker tracker;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = tracker.logoInitials;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color(tracker.logoColor),
          borderRadius: BorderRadius.circular(size * 0.22),
        ),
        child: Text(
          initials,
          style: TextStyle(
            fontSize: size * (initials.length > 1 ? 0.38 : 0.5),
            fontWeight: FontWeight.w700,
            color: CupertinoColors.white,
          ),
        ),
      ),
    );
  }
}

/// The status colours of the poster badge and chips.
Color statusColor(AnimeStatus status) => switch (status) {
      AnimeStatus.watching || AnimeStatus.rewatching => const Color(0xFF007AFF),
      AnimeStatus.completed => const Color(0xFF34C759),
      AnimeStatus.onHold => const Color(0xFFFF9500),
      AnimeStatus.dropped => const Color(0xFF8E8E93),
      AnimeStatus.planToWatch => const Color(0xFFAF52DE),
    };

/// The poster's status dot (`MediaTrackBadgeView`): the tracker's letter on the status colour, a red ring when the
/// last sync failed.
class MediaTrackBadgeView extends StatelessWidget {
  const MediaTrackBadgeView({super.key, required this.tracker, required this.status, this.failed = false});

  final MediaTracker tracker;
  final AnimeStatus status;
  final bool failed;

  @override
  Widget build(BuildContext context) => Semantics(
        label: failed
            ? context.l10n.mediaTrackerBadgeLabelFailed(tracker.title, status.title(tracker, context.l10n))
            : context.l10n.mediaTrackerBadgeLabel(tracker.title, status.title(tracker, context.l10n)),
        excludeSemantics: true,
        child: Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: statusColor(status),
            shape: BoxShape.circle,
            border: failed ? Border.all(color: CupertinoColors.systemRed, width: 2) : null,
            boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 2)],
          ),
          child: Text(
            tracker.initial,
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: CupertinoColors.white, height: 1),
          ),
        ),
      );
}

/// A wheel picker in a bottom sheet with Done; returns the chosen index, null when dismissed.
Future<int?> showWheelPicker(
  BuildContext context, {
  required String title,
  required List<String> items,
  required int initial,
}) async {
  var selected = initial.clamp(0, items.length - 1);
  final palette = context.palette;
  final chosen = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (context) => Container(
      height: 300,
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.primary)),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: IosType.headline.copyWith(color: palette.onSurface),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CupertinoPicker(
                itemExtent: 36,
                scrollController: FixedExtentScrollController(initialItem: selected),
                onSelectedItemChanged: (i) => selected = i,
                children: [
                  for (final item in items)
                    Center(child: Text(item, style: IosType.title3.copyWith(color: palette.onSurface))),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return chosen == true ? selected : null;
}

/// A date wheel in a bottom sheet with Done; returns the day as milliseconds, null when dismissed.
Future<int?> showDatePickerSheet(BuildContext context, {required String title, required int initialMillis}) async {
  var selected = DateTime.fromMillisecondsSinceEpoch(initialMillis > 0 ? initialMillis : DateTime.now().millisecondsSinceEpoch);
  final palette = context.palette;
  final chosen = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (context) => Container(
      height: 300,
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.primary)),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: IosType.headline.copyWith(color: palette.onSurface),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: selected,
                maximumDate: DateTime.now().add(const Duration(days: 3650)),
                onDateTimeChanged: (d) => selected = d,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return chosen == true ? selected.millisecondsSinceEpoch : null;
}

/// A destructive-choice sheet; returns the index of the pressed action, null when cancelled. Without [title] the
/// sheet has none (`.confirmationDialog` with the default title visibility on iPhone).
Future<int?> showActionSheet(
  BuildContext context, {
  String? title,
  String? message,
  required List<(String, bool)> actions,
}) =>
    showCupertinoModalPopup<int>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: title == null ? null : Text(title),
        message: message == null ? null : Text(message),
        actions: [
          for (var i = 0; i < actions.length; i++)
            CupertinoActionSheetAction(
              isDestructiveAction: actions[i].$2,
              onPressed: () => Navigator.of(context).pop(i),
              child: Text(actions[i].$1),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
      ),
    );

/// A short formatted day ("Jan 5, 2026").
String formatDay(int millis) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}
