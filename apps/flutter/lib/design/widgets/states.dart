import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens.dart';
import 'ios_type.dart';
import 'primary_button.dart';
import '../../l10n/l10n.dart';

/// A spinner with room around it (SwiftUI `ProgressView().padding(24)`).
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Center(child: CupertinoActivityIndicator(color: color)),
      );
}

/// iOS `ContentUnavailableView`: a large glyph, a bold title, an optional message and actions.
class EmptyStateView extends StatelessWidget {
  const EmptyStateView({super.key, required this.icon, required this.title, this.message, this.actions = const []});

  final IconData icon;
  final String title;
  final String? message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.xxl, vertical: Spacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: palette.secondaryText),
          const SizedBox(height: Spacing.m),
          Text(title, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          if (message != null) ...[
            const SizedBox(height: Spacing.s),
            Text(message!, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: Spacing.l),
            Wrap(spacing: Spacing.s, runSpacing: Spacing.s, alignment: WrapAlignment.center, children: actions),
          ],
        ],
      ),
    );
  }
}

/// A failed load: the message in footnote and a Retry button (the iOS browse footer).
class ErrorStateView extends StatelessWidget {
  const ErrorStateView({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: IosType.footnote.copyWith(color: context.palette.secondaryText),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: Spacing.m),
              BorderedButton(label: context.l10n.commonRetry, onPressed: onRetry),
            ],
          ],
        ),
      );
}

/// A readable message for an error a source threw.
String describeError(Object error) {
  final text = '$error';
  return text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text;
}
