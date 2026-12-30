/// "Translate…" in the player's subtitle menu: the row that opens the Translate sheet, and the banner while a
/// translation runs or stopped part way ("Translated up to 12:40", Retry, Try another way).
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../../player/player_model.dart';
import '../translation/translate_sheet.dart';
import '../translation/translation_ui.dart';
import 'player_widgets.dart';

class PlayerTranslateSubtitles extends StatelessWidget {
  const PlayerTranslateSubtitles({super.key, required this.model});

  final PlayerModel model;

  Future<void> _open(BuildContext context) async {
    final source = model.translatableSubtitle;
    if (source == null) {
      model.flash(context.l10n.translationNeedsFile);
      return;
    }
    final fromPosition = ValueNotifier<bool>(true);
    final choice = await showTranslateSheet(
      context,
      title: context.l10n.translationTranslateEllipsis,
      options: (context) => ValueListenableBuilder<bool>(
        valueListenable: fromPosition,
        builder: (context, value, _) => Row(
          children: [
            Expanded(child: Text(context.l10n.translationStartAtPosition, style: const TextStyle(fontSize: 15))),
            CupertinoSwitch(value: value, onChanged: (v) => fromPosition.value = v),
          ],
        ),
      ),
    );
    if (choice == null) return;
    await model.translateSubtitle(
      source,
      from: choice.source,
      to: choice.target,
      mode: choice.mode,
      fromPosition: fromPosition.value,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final st = model.subtitleTranslation;
    final error = st.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: PlayerPanelButton(
            title: l10n.translationTranslateEllipsis,
            icon: CupertinoIcons.globe,
            onTap: st.running ? null : () => _open(context),
          ),
        ),
        if (st.running)
          _Banner(
            leading: const CupertinoActivityIndicator(color: playerWhite),
            text: st.totalCues > 0 ? '${l10n.translationTranslating} ${l10n.translationProgress(st.translatedCues, st.totalCues)}' : l10n.translationTranslating,
            actions: [(l10n.translationStopTranslating, model.cancelSubtitleTranslation)],
          )
        else if (st.status == SubtitleTranslationStatus.partial)
          _Banner(
            leading: const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: CupertinoColors.systemYellow),
            text: [
              l10n.translationUpTo(translationClock(st.upToMs ?? 0)),
              if (error != null) translationErrorText(l10n, error),
            ].join('\n'),
            actions: [
              (l10n.commonRetry, model.retrySubtitleTranslation),
              (l10n.translationTryAnother, () => _open(context)),
            ],
          ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.leading, required this.text, required this.actions});

  final Widget leading;
  final String text;
  final List<(String, VoidCallback)> actions;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: leading),
            Expanded(child: Text(text, style: playerText(IosType.subheadline))),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final (title, onTap) in actions)
              PlayerTap(
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(100)),
                  child: Text(title, style: playerText(IosType.subheadline, weight: FontWeight.w600)),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
