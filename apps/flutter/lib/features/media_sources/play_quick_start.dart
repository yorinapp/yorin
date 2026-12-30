/// Settings › Watching › "When I press Play" › Always ask (and Continue with last source without one): the rows Where to
/// watch opens with above the live list (port of `PlayQuickStart.swift`): a note when Continue with last source couldn't
/// play, "Continue with Seeder" and "Play best match", which both start at once.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';

class PlayQuickStart {
  const PlayQuickStart({this.remembered, this.note, required this.continueWithRemembered, required this.playBest});

  /// The title's remembered source, when it has one.
  final String? remembered;

  /// Why Where to watch opened instead of playing ("Seeder doesn't have this episode").
  final String? note;
  final VoidCallback continueWithRemembered;
  final VoidCallback playBest;
}

class PlayQuickStartSection extends StatelessWidget {
  const PlayQuickStartSection({super.key, required this.quickStart});

  final PlayQuickStart quickStart;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final note = quickStart.note;
    final remembered = quickStart.remembered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null)
          GroupedSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.exclamationmark_circle, size: 18, color: palette.secondaryText),
                    const SizedBox(width: Spacing.s),
                    Expanded(child: Text(note, style: IosType.subheadline.semibold.copyWith(color: palette.secondaryText))),
                  ],
                ),
              ),
            ],
          ),
        GroupedSection(
          children: [
            if (remembered != null)
              _row(
                context,
                title: context.l10n.mediaContinueWith(remembered),
                detail: context.l10n.mediaContinueWithDetail,
                icon: CupertinoIcons.arrow_uturn_right_circle_fill,
                action: quickStart.continueWithRemembered,
              ),
            _row(
              context,
              title: context.l10n.mediaPlayBestMatch,
              detail: context.l10n.mediaPlayBestMatchDetail,
              icon: CupertinoIcons.play_circle_fill,
              action: quickStart.playBest,
            ),
          ],
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required String title,
    required String detail,
    required IconData icon,
    required VoidCallback action,
  }) {
    final palette = context.palette;
    // iOS: the List row's own insets plus `.padding(.vertical, 6)` (about 70 pt).
    return PressableRow(
      minHeight: 70,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s + 6),
      onTap: () {
        HapticFeedback.lightImpact();
        action();
      },
      child: Row(
        children: [
          // `.foregroundStyle(.tint)` and `.primary` inside a List Button: both in the title kind's accent (gold for
          // movies, pink for anime), never swapped for black.
          Icon(icon, size: 30, color: palette.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: IosType.headline.copyWith(color: palette.primary)),
                Text(detail, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
