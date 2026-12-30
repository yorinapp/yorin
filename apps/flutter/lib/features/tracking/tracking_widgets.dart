/// Small pieces the tracking screens share: the tracker logo tile, sheets, pickers and rows.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../data/tracking/tracker_id.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/compact_date_picker.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../design/widgets/sheet_swipe_dismiss.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';
import '../../design/widgets/yorin_nav_bar.dart' show glassBarItem;

/// A tracker's logo on its coloured rounded tile, as J2K's tracker rows and tracking sheet. The service's initial
/// stands in for the bitmap logo.
class TrackerLogo extends StatelessWidget {
  const TrackerLogo({super.key, required this.tracker, this.size = 32});

  final TrackerId tracker;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = tracker.logoInitials;
    final asset = tracker.logoAsset;
    final fills = tracker.logoFillsTile;
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(size * 0.22));
    // iOS `TrackerLogo`: the bitmap on the tracker's colour (none for the ones whose logo is the whole tile), or
    // its initials.
    return ExcludeSemantics(
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          color: asset != null && fills ? null : tracker.logoColor,
          padding: asset != null && !fills ? EdgeInsets.all(size * 0.12) : null,
          child: asset != null
              ? Image.asset(asset, fit: BoxFit.contain, filterQuality: FilterQuality.medium)
              : Text(
                  initials,
                  style: TextStyle(
                    color: const Color(0xFFFFFFFF),
                    fontSize: size * (initials.length > 1 ? 0.38 : 0.5),
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
        ),
      ),
    );
  }
}

/// A modal bottom sheet in the page's palette, as the details page's sheets. With [detents], SwiftUI's
/// `.presentationDetents([.medium, .large])` (the tracking sheet, `MangaDetailsView`): floating at medium, dragged to
/// large.
Future<T?> showTrackerSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  double height = 0.85,
  bool detents = false,
}) {
  if (detents) {
    return showDetentSheet<T>(
      context,
      builder: (sheet) => DefaultTextStyle(
        style: IosType.body.copyWith(color: sheet.palette.onSurface),
        child: SafeArea(top: false, child: builder(sheet)),
      ),
    );
  }
  return showCupertinoModalPopup<T>(
    context: context,
    barrierColor: const Color(0x33000000),
    builder: (sheet) {
      final palette = sheet.palette;
      // An iOS 26 page sheet: 38-point top corners, closed by a downward swipe.
      return SheetSwipeToDismiss(
        child: Container(
          height: MediaQuery.sizeOf(sheet).height * height,
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: palette.background,
            shape: const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(SheetInsets.radius)),
            ),
          ),
          child: DefaultTextStyle(
            style: IosType.body.copyWith(color: palette.onSurface),
            child: SafeArea(top: false, child: builder(sheet)),
          ),
        ),
      );
    },
  );
}

/// The sheet's title bar: an iOS 26 sheet toolbar ([SheetToolbar]), its buttons on glass 16 points below the sheet's
/// top and from its sides, the title centred between them.
class TrackerSheetBar extends StatelessWidget {
  const TrackerSheetBar({super.key, required this.title, this.leading, this.trailing});

  final String title;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SheetToolbar(
    title: title,
    leading: leading == null ? null : glassBarItem(leading!),
    trailing: trailing == null ? null : glassBarItem(trailing!),
  );
}

class TrackerTextButton extends StatelessWidget {
  const TrackerTextButton(this.label, this.onPressed, {super.key, this.bold = false, this.destructive = false});

  final String label;
  final VoidCallback? onPressed;
  final bool bold;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? CupertinoColors.systemRed : context.palette.primary;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(44, 36),
      onPressed: onPressed,
      child: Text(label, style: (bold ? IosType.body.semibold : IosType.body).copyWith(color: color)),
    );
  }
}

/// A capsule button in the theme colour ("Log in", "Paste token").
class TrackerCapsuleButton extends StatelessWidget {
  const TrackerCapsuleButton(this.label, this.onPressed, {super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      minimumSize: const Size(0, 30),
      color: palette.primary,
      disabledColor: palette.primary.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(15),
      onPressed: onPressed,
      child: Text(label, style: IosType.subheadline.semibold.copyWith(color: palette.onPrimary)),
    );
  }
}

/// A grouped row: a title, a value and an optional chevron or trailing widget.
class TrackerRow extends StatelessWidget {
  const TrackerRow({
    super.key,
    required this.title,
    this.value,
    this.onTap,
    this.trailing,
    this.leading,
    this.color,
    this.chevron = false,
  });

  final String title;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? leading;
  final Color? color;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: Spacing.m)],
          Expanded(
            child: Text(title, style: IosType.body.copyWith(color: color ?? palette.onSurface)),
          ),
          if (value != null)
            Flexible(
              child: Text(
                value!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: IosType.body.copyWith(color: palette.secondaryText),
              ),
            ),
          ?trailing,
          if (chevron) ...[
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_forward, size: 14, color: palette.secondaryText),
          ],
        ],
      ),
    );
  }
}

/// The grey caption under a section.
class TrackerFooter extends StatelessWidget {
  const TrackerFooter(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
    child: Text(text, style: IosType.footnote.copyWith(color: context.palette.secondaryText)),
  );
}

/// An error line with a warning glyph.
class TrackerErrorLine extends StatelessWidget {
  const TrackerErrorLine(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: CupertinoColors.systemRed),
        const SizedBox(width: 6),
        Expanded(
          child: Text(message, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed)),
        ),
      ],
    ),
  );
}

/// A section header with the tracker's 22-point logo and its name, as iOS 26 draws an inset-grouped `List` header:
/// title case, 17-point semibold, in the secondary colour.
class TrackerSectionHeader extends StatelessWidget {
  const TrackerSectionHeader(this.tracker, {super.key});
  final TrackerId tracker;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Spacing.xl, 2, Spacing.l, 10),
    child: Row(
      children: [
        TrackerLogo(tracker: tracker, size: 22),
        const SizedBox(width: 8),
        Flexible(
          child: Semantics(
            header: true,
            child: Text(tracker.title, style: IosType.headline.copyWith(color: context.palette.secondaryText)),
          ),
        ),
      ],
    ),
  );
}

/// A menu `Picker` row in a `List`: [title], then the current choice ([value], or `titles[selected]`) with the
/// accent's up and down chevrons; a tap opens [titles] as a menu from the row with a check on [selected].
class TrackerMenuRow extends StatelessWidget {
  const TrackerMenuRow({
    super.key,
    required this.title,
    required this.titles,
    required this.selected,
    required this.onPicked,
    this.value,
  });

  final String title;
  final List<String> titles;
  final int selected;
  final String? value;
  final ValueChanged<int> onPicked;

  @override
  Widget build(BuildContext context) {
    final shown = value ?? (selected >= 0 && selected < titles.length ? titles[selected] : '');
    return Builder(
      builder: (row) => TrackerRow(
        title: title,
        trailing: Flexible(child: MenuPickerValue(shown)),
        onTap: () async {
          final picked = await showYorinPicker<int>(
            row,
            options: [for (var i = 0; i < titles.length; i++) i],
            titleOf: (i) => titles[i],
            current: selected,
            alignEnd: true,
          );
          if (picked != null && picked != selected) onPicked(picked);
        },
      ),
    );
  }
}

/// SwiftUI `.confirmationDialog(title, titleVisibility: .visible) { destructive action } message: { … }`: an action
/// sheet with the title, the message, the destructive [action] and Cancel. True when [action] was chosen.
Future<bool> confirmTracker(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final result = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (sheet) => CupertinoActionSheet(
      title: Text(title),
      message: Text(message),
      actions: [
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(sheet).pop(true),
          child: Text(action),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(sheet).pop(false),
        child: Text(context.l10n.commonCancel),
      ),
    ),
  );
  return result ?? false;
}
