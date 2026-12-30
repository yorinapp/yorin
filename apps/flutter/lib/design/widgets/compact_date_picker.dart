/// SwiftUI's compact `DatePicker(displayedComponents: .date)` in a `List`, and the value side of a menu `Picker`:
/// the date in a grey pill that opens the calendar popover (`UIDatePicker`'s inline calendar), and the current choice
/// with the accent's up and down chevrons.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../haptics.dart';
import '../theme.dart';
import 'ios_type.dart';
import '../../l10n/l10n.dart';
import '../date_names.dart';

/// The weekday initials over the calendar, Sunday first ("SUN" … "SAT" in English).
List<String> _weekdays(L10n l10n) => [for (final day in const [7, 1, 2, 3, 4, 5, 6]) weekdayShortName(l10n, day).toUpperCase()];

/// `date.formatted(date: .abbreviated, time: .omitted)`: "Dec 17, 2026", as the compact picker shows it.
String abbreviatedDate(DateTime date, [L10n? l10n]) => abbreviatedDateText(l10n ?? currentL10n(), date);

/// [day]'s calendar day at [time]'s time of day: what the picker's binding receives when a day is tapped (UIKit keeps
/// the time of the date it was given).
DateTime dayKeepingTime(DateTime day, DateTime time) => DateTime(
  day.year,
  day.month,
  day.day,
  time.hour,
  time.minute,
  time.second,
  time.millisecond,
);

/// The trailing value of a menu `Picker` row: [text], then `chevron.up.chevron.down`, both in the accent colour.
class MenuPickerValue extends StatelessWidget {
  const MenuPickerValue(this.text, {super.key, this.enabled = true});
  final String text;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = enabled ? palette.primary : palette.secondaryText;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: IosType.body.copyWith(color: color),
          ),
        ),
        const SizedBox(width: 5),
        Icon(
          CupertinoIcons.chevron_up_chevron_down,
          size: 15,
          weight: 600,
          color: color,
        ),
      ],
    );
  }
}

/// The compact date picker's button: [date] in a grey capsule-cornered pill; a tap opens the calendar popover under
/// it, and each day picked there is passed to [onChanged] at once, as the SwiftUI binding is set.
class CompactDatePicker extends StatelessWidget {
  const CompactDatePicker({
    super.key,
    required this.date,
    required this.onChanged,
    this.label,
  });
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  /// The row's title, read with the date by VoiceOver.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fill = CupertinoColors.tertiarySystemFill.resolveFrom(context);
    return Semantics(
      button: true,
      label: label,
      value: abbreviatedDate(date, context.l10n),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () =>
            showCalendarPopover(context, initial: date, onChanged: onChanged),
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: ShapeDecoration(
            color: fill,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            abbreviatedDate(date, context.l10n),
            maxLines: 1,
            style: IosType.body.copyWith(color: palette.onSurface),
          ),
        ),
      ),
    );
  }
}

/// The compact picker's popover: a month calendar anchored under [context]'s widget, closed by a tap outside.
/// [onChanged] gets each picked day with [initial]'s time of day.
Future<void> showCalendarPopover(
  BuildContext context, {
  required DateTime initial,
  required ValueChanged<DateTime> onChanged,
}) {
  final box = context.findRenderObject() as RenderBox?;
  final anchor = box != null && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  return Navigator.of(context, rootNavigator: true).push(
    _CalendarPopoverRoute(
      anchor: anchor,
      initial: initial,
      onChanged: onChanged,
    ),
  );
}

class _CalendarPopoverRoute extends PopupRoute<void> {
  _CalendarPopoverRoute({
    required this.anchor,
    required this.initial,
    required this.onChanged,
  });
  final Rect? anchor;
  final DateTime initial;
  final ValueChanged<DateTime> onChanged;

  static const width = 320.0;
  static const height = 360.0;

  @override
  Color? get barrierColor => const Color(0x00000000);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => currentL10n().coreDismiss;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final w = math.min(width, screen.width - 32);
    final a =
        anchor ??
        Rect.fromCenter(
          center: screen.center(Offset.zero),
          width: 0,
          height: 0,
        );
    // Under the pill, its trailing edge lined up with the pill's; above it when there is no room below.
    final left = (a.right - w)
        .clamp(16.0, math.max(16.0, screen.width - w - 16))
        .toDouble();
    final below = a.bottom + 8;
    final fitsBelow = below + height <= screen.height - padding.bottom - 8;
    final top = fitsBelow
        ? below
        : math.max(padding.top + 8, a.top - 8 - height);
    final origin = Alignment(
      ((a.center.dx - left) / w * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      fitsBelow ? -1.0 : 1.0,
    );
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: w,
          child: FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              alignment: origin,
              scale: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutBack,
                reverseCurve: Curves.easeIn,
              ).drive(Tween(begin: 0.6, end: 1.0)),
              child: CalendarView(initial: initial, onChanged: onChanged),
            ),
          ),
        ),
      ],
    );
  }
}

/// `UIDatePicker`'s inline calendar: the month and year with the month arrows, the weekdays, and the days, the picked
/// one on an accent disc. Tapping the month and year swaps the days for a month and year wheel.
class CalendarView extends StatefulWidget {
  const CalendarView({
    super.key,
    required this.initial,
    required this.onChanged,
  });
  final DateTime initial;
  final ValueChanged<DateTime> onChanged;

  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  late DateTime _selected = widget.initial;
  late DateTime _month = DateTime(widget.initial.year, widget.initial.month);
  bool _choosingMonth = false;

  void _step(int by) {
    Haptics.play(HapticEvent.selection);
    setState(() => _month = DateTime(_month.year, _month.month + by));
  }

  void _pick(DateTime day) {
    Haptics.play(HapticEvent.selection);
    final picked = dayKeepingTime(day, _selected);
    setState(() => _selected = picked);
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final surface = dark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF);
    return Container(
      height: _CalendarPopoverRoute.height,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: ShapeDecoration(
        color: surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        shadows: [
          BoxShadow(
            color: const Color(0xFF000000).withValues(alpha: dark ? 0.5 : 0.18),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Semantics(
                      button: true,
                      label: monthYear(context.l10n, _month),
                      hint: _choosingMonth
                          ? context.l10n.coreDatePickerShowsDays
                          : context.l10n.coreDatePickerChoosesMonth,
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _choosingMonth = !_choosingMonth),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                monthYear(context.l10n, _month),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.body.semibold.copyWith(
                                  color: _choosingMonth
                                      ? palette.primary
                                      : palette.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            AnimatedRotation(
                              turns: _choosingMonth ? 0.25 : 0,
                              duration: const Duration(milliseconds: 200),
                              child: Icon(
                                CupertinoIcons.chevron_forward,
                                size: 15,
                                weight: 700,
                                color: palette.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (!_choosingMonth) ...[
                  _Arrow(
                    icon: CupertinoIcons.chevron_back,
                    label: context.l10n.coreDatePickerPreviousMonth,
                    onTap: () => _step(-1),
                  ),
                  const SizedBox(width: 18),
                  _Arrow(
                    icon: CupertinoIcons.chevron_forward,
                    label: context.l10n.coreDatePickerNextMonth,
                    onTap: () => _step(1),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _choosingMonth
                ? CupertinoDatePicker(
                    mode: CupertinoDatePickerMode.monthYear,
                    initialDateTime: _month,
                    onDateTimeChanged: (d) =>
                        setState(() => _month = DateTime(d.year, d.month)),
                  )
                : _days(context),
          ),
        ],
      ),
    );
  }

  Widget _days(BuildContext context) {
    final palette = context.palette;
    final today = DateTime.now();
    final first = DateTime(_month.year, _month.month);
    final lead = first.weekday % 7; // Sunday first
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    bool same(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    return Column(
      children: [
        Row(
          children: [
            for (final d in _weekdays(context.l10n))
              Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: IosType.caption2.semibold.copyWith(
                      color: CupertinoColors.tertiaryLabel.resolveFrom(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final rows = ((lead + count) / 7).ceil();
              final cell = math.min(
                constraints.maxWidth / 7,
                constraints.maxHeight / 6,
              );
              return Column(
                children: [
                  for (var r = 0; r < rows; r++)
                    SizedBox(
                      height: cell,
                      child: Row(
                        children: [
                          for (var c = 0; c < 7; c++)
                            Expanded(
                              child: Builder(
                                builder: (context) {
                                  final n = r * 7 + c - lead + 1;
                                  if (n < 1 || n > count) {
                                    return const SizedBox.shrink();
                                  }
                                  final day = DateTime(
                                    _month.year,
                                    _month.month,
                                    n,
                                  );
                                  final selected = same(day, _selected);
                                  final isToday = same(day, today);
                                  final Color text;
                                  Color? disc;
                                  if (selected && isToday) {
                                    text = palette.onPrimary;
                                    disc = palette.primary;
                                  } else if (selected) {
                                    text = palette.primary;
                                    disc = palette.primary.withValues(
                                      alpha: 0.15,
                                    );
                                  } else {
                                    text = isToday
                                        ? palette.primary
                                        : palette.onSurface;
                                  }
                                  return Semantics(
                                    button: true,
                                    selected: selected,
                                    label: abbreviatedDate(day, context.l10n),
                                    excludeSemantics: true,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _pick(day),
                                      child: Center(
                                        child: Container(
                                          width: cell - 4,
                                          height: cell - 4,
                                          alignment: Alignment.center,
                                          decoration: disc == null
                                              ? null
                                              : BoxDecoration(
                                                  color: disc,
                                                  shape: BoxShape.circle,
                                                ),
                                          child: Text(
                                            '$n',
                                            style: IosType.title3.copyWith(
                                              color: text,
                                              fontWeight: selected || isToday
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 32,
        height: 44,
        child: Icon(
          icon,
          size: 20,
          weight: 700,
          color: context.palette.primary,
        ),
      ),
    ),
  );
}
