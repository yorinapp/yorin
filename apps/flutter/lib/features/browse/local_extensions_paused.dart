/// Extensions running on this device while their runtime is paused (iOS `LocalExtensionsHub.isPaused` and
/// `LocalExtensionsPausedBanner`): the banner over Manga's and Anime's source lists, and the ids of the sources whose
/// rows are dimmed with "Paused" and do not open.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../sources/mihon/local_runtime.dart' show localExtensionsPauseStateProvider;
import '../sources/source_widgets.dart' show SourcesCard, secondaryLabel;
import '../../l10n/l10n.dart';

/// What the on-device extension runtime is doing, as Browse needs it.
class LocalExtensionsPause {
  const LocalExtensionsPause({this.paused = false, this.needsRuntime = false, this.sourceIds = const {}, this.retry});

  /// iOS `isPaused`: the runtime is on and has extensions, but failed to start or is not downloaded.
  final bool paused;

  /// The runtime is not downloaded yet (Try again downloads it); otherwise it failed to start.
  final bool needsRuntime;

  /// The sources of the extensions installed on this device (iOS `sourceIDs`).
  final Set<int> sourceIds;

  /// Try again: downloads the runtime, or starts it again.
  final VoidCallback? retry;

  static const none = LocalExtensionsPause();
}

/// The on-device extension runtime's pause (lib/sources/mihon/local_runtime.dart); none where it doesn't run.
final localExtensionsPauseProvider = Provider<LocalExtensionsPause>((ref) => ref.watch(localExtensionsPauseStateProvider));

/// iOS `LocalExtensionsPausedBanner`: the pause symbol, "Extensions on this iPhone are paused", the reason, Try again
/// and Settings, on a card with the list's margins.
class LocalExtensionsPausedBanner extends ConsumerWidget {
  const LocalExtensionsPausedBanner({super.key, required this.onSettings});

  /// Opens Manage sources on Manga.
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pause = ref.watch(localExtensionsPauseProvider);
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    final reason = pause.needsRuntime
        ? context.l10n.browseRuntimeNotDownloaded
        : context.l10n.browseRuntimeCouldNotStart;
    Widget capsule(String label, {required bool filled, VoidCallback? onTap}) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: filled ? palette.primary : palette.primary.withValues(alpha: 0.14),
              shape: const StadiumBorder(),
            ),
            child: Text(label, style: IosType.subheadline.semibold.copyWith(color: filled ? palette.onPrimary : accent)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Semantics(
        container: true,
        identifier: 'localExtensions.paused',
        child: SourcesCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: ShapeDecoration(
                  color: palette.primary.withValues(alpha: 0.16),
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(7)),
                ),
                child: ExcludeSemantics(child: Icon(CupertinoIcons.pause_fill, size: 13, color: accent)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.browseExtensionsPaused, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 4),
                    Text(reason, style: IosType.caption.copyWith(color: secondaryLabel(context))),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        capsule(context.l10n.browseTryAgain, filled: true, onTap: pause.retry),
                        const SizedBox(width: 8),
                        capsule(context.l10n.browseSettings, filled: false, onTap: onSettings),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Paused" label a paused row shows instead of Latest.
class PausedLabel extends StatelessWidget {
  const PausedLabel({super.key});

  @override
  Widget build(BuildContext context) =>
      Text(context.l10n.browsePaused, style: IosType.caption.semibold.copyWith(color: secondaryLabel(context)));
}
