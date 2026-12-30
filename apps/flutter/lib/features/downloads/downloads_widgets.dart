/// Small pieces the download screens share: confirm sheets, swipe to delete, covers, the progress bar and the count
/// pill of the title.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';

/// A confirmation sheet with one destructive action (SwiftUI `confirmationDialog`); true when it was chosen.
Future<bool> confirmDestructive(BuildContext context, {required String title, required String action, String? message}) async {
  final result = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (context) => CupertinoActionSheet(
      title: Text(title),
      message: message == null ? null : Text(message),
      actions: [
        CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(false), child: Text(context.l10n.commonCancel)),
    ),
  );
  return result ?? false;
}

class SheetChoice {
  const SheetChoice(this.title, this.onPressed, {this.destructive = false});
  final String title;
  final VoidCallback onPressed;
  final bool destructive;
}

/// An action sheet of choices (the rows' context menus).
Future<void> showChoices(BuildContext context, {String? title, required List<SheetChoice> choices}) => showYorinMenu(context, [for (final choice in choices) YorinMenuAction(label: choice.title, selected: false, onTap: () { choice.onPressed(); })]);

/// A row you swipe from the trailing edge to delete or cancel (SwiftUI `.swipeActions`). [confirm] runs before it is
/// dismissed; when it answers false the row springs back.
class SwipeToDelete extends StatelessWidget {
  const SwipeToDelete({super.key, required this.id, required this.child, required this.onDelete, this.label, this.confirm});

  final String id;
  final Widget child;
  /// The action's title; Delete when null.
  final String? label;
  final Future<void> Function() onDelete;
  final Future<bool> Function()? confirm;

  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey(id),
    direction: DismissDirection.endToStart,
    confirmDismiss: (_) async {
      if (confirm != null && !await confirm!()) return false;
      await onDelete();
      return false;
    },
    background: Container(
      color: CupertinoColors.systemRed,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: Spacing.l),
      child: Text(label ?? context.l10n.commonDelete, style: IosType.body.semibold.copyWith(color: const Color(0xFFFFFFFF))),
    ),
    child: child,
  );
}

/// A thin progress bar in the theme's colour (SwiftUI `ProgressView(value:)`).
class DownloadProgressBar extends StatelessWidget {
  const DownloadProgressBar({super.key, required this.value, this.color});
  final double value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: palette.onSurface.withValues(alpha: 0.12))),
            FractionallySizedBox(
              widthFactor: value.clamp(0, 1),
              child: ColoredBox(color: color ?? palette.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small filled capsule with a count (the title's pill).
class CountPill extends StatelessWidget {
  const CountPill(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(50)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text('$count', style: IosType.caption.bold.tabular.copyWith(color: palette.onPrimary)),
      ),
    );
  }
}

/// A trailing bar button with an icon (the "..." menu).
class BarIcon extends StatelessWidget {
  const BarIcon({super.key, required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    child: CupertinoButton(padding: EdgeInsets.zero, minimumSize: const Size(36, 36), onPressed: onPressed, child: Icon(icon, size: 22)),
  );
}

void tap() => HapticFeedback.selectionClick();
