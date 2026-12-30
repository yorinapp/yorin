import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens.dart';
import 'bottom_inset.dart';
import 'yorin_nav_bar.dart';
import '../../l10n/l10n.dart';

/// A large-title page for a screen that is not ported yet.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({super.key, required this.title, this.message});

  final String title;
  /// The text under the title ("Coming in a later phase." when null).
  final String? message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: CustomScrollView(
        slivers: [
          YorinSliverNavigationBar(largeTitle: Text(title)),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.xl),
                child: Text(message ?? context.l10n.corePlaceholderMessage, textAlign: TextAlign.center, style: TextStyle(color: palette.secondaryText)),
              ),
            ),
          ),
          const SliverBottomInset(),
        ],
      ),
    );
  }
}
