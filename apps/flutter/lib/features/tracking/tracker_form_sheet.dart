/// The tracker login sheets the native app shows as a `NavigationStack { Form { … } }` in a `.sheet`: an inline title,
/// Cancel on the left, the confirming action (or a spinner while it works) on the right, and the form's sections
/// (Hardcover's token, Trakt's pasted code). Also the form's link button (`Button(_, systemImage:)`) and its red
/// error label.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_group.dart';

/// Presents [builder] as a page sheet (SwiftUI `.sheet` with `.formSheetSizing()`, which is the large sheet on iPhone).
Future<T?> showTrackerFormSheet<T>(BuildContext context, WidgetBuilder builder) => showPageSheet<T>(context, builder);

class TrackerFormSheet extends StatelessWidget {
  const TrackerFormSheet({
    super.key,
    required this.title,
    required this.children,
    this.action,
    this.onAction,
    this.working = false,
  });

  /// The inline navigation title ("Log in to Hardcover").
  final String title;

  /// The confirmation action's label ("Log in"); none without it.
  final String? action;

  /// Null disables the action.
  final VoidCallback? onAction;

  /// Shows a spinner in place of the action, and the sheet can't be swiped away (`interactiveDismissDisabled`).
  final bool working;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PopScope(
      canPop: !working,
      child: CupertinoPageScaffold(
        backgroundColor: palette.background,
        navigationBar: YorinNavigationBar(
          middle: Text(title),
          backgroundColor: palette.background.withValues(alpha: 0.92),
          border: null,
          automaticallyImplyLeading: false,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.commonCancel),
          ),
          trailing: action == null
              ? null
              : working
              ? const CupertinoActivityIndicator()
              : CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: onAction,
                  child: Text(action!, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// A Form `Button(label, systemImage:)`: the symbol and the label in the accent colour.
class TrackerFormLinkRow extends StatelessWidget implements SettingsSeparatorInset {
  const TrackerFormLinkRow({super.key, required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  double get separatorInset => SettingsMetrics.inset;

  @override
  Widget build(BuildContext context) {
    final accent = context.palette.primary;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
      minimumSize: const Size(0, SettingsMetrics.rowHeight),
      alignment: Alignment.centerLeft,
      onPressed: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20, color: accent),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: IosType.body.copyWith(color: accent))),
        ],
      ),
    );
  }
}

/// `Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)` in a Form row.
class TrackerFormErrorRow extends StatelessWidget implements SettingsSeparatorInset {
  const TrackerFormErrorRow(this.message, {super.key});

  final String message;

  @override
  double get separatorInset => SettingsMetrics.inset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: CupertinoColors.systemRed),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(message, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed))),
      ],
    ),
  );
}
