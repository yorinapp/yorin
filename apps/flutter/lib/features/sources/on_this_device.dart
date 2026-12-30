/// Settings › Sources › Manga and Anime, "On this iPhone" (iOS `LocalExtensionsSection`, boards ios-ExtOff,
/// ios-ExtDownloading, ios-ExtOn, ios-ExtFailed in docs/design/ios-on-device-extensions). Browse's paused banner is
/// browse/local_extensions_paused.dart, fed by `localExtensionsPauseStateProvider`.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../sources/mihon/local_runtime.dart';
import '../../sources/mihon/mihon_sources.dart';
import 'source_widgets.dart';
import '../../l10n/l10n.dart';

String get _device => defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'other';

/// iOS `ByteCountFormatter.string(fromByteCount:countStyle: .file)`: decimal units.
String runtimeMegabytes(int bytes) {
  if (bytes < 1000) return '$bytes bytes';
  if (bytes < 1000 * 1000) return '${(bytes / 1000).round()} KB';
  final mb = bytes / 1e6;
  return mb < 100 ? '${mb.toStringAsFixed(1)} MB' : '${mb.round()} MB';
}

/// iOS `seconds(_:)`: milliseconds under a second, else one decimal of seconds.
String runtimeSeconds(double milliseconds) =>
    milliseconds < 1000 ? '${milliseconds.round()} ms' : '${(milliseconds / 1000).toStringAsFixed(1)} s';

/// The beta switch, its caption and status, the failure callout and the redownload button. The switch always shows
/// the stored value (iOS `hub.enabled`) and is greyed where the build has no runtime (iOS `.notInBuild`).
class OnThisDeviceSection extends ConsumerWidget {
  const OnThisDeviceSection({super.key});

  /// SwiftUI's `.caption` measures about 13 pt wide in Flutter's SF Pro, on 16-pt lines.
  static final _caption = IosType.caption.copyWith(fontSize: 13, height: 16 / 13);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final view = ref.watch(localRuntimeProvider);
    final paused = ref.watch(localExtensionsPausedProvider);
    final actions = ref.read(localRuntimeActionsProvider);
    final enabled = view.enabled;
    final accent = palette.readableAccent(palette.background);
    final secondary = secondaryLabel(context);
    final failure = enabled ? _failure(view, actions) : null;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Semantics(
              header: true,
              child: Text(context.l10n.browseOnThisDeviceHeader(_device), style: IosType.caption.semibold.copyWith(letterSpacing: 0.7, color: secondary)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SourcesCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: ShapeDecoration(color: const Color(0xFF5856D6), shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(8))),
                          // iOS: SF `iphone`, 15 pt semibold, white on indigo.
                          child: const Icon(CupertinoIcons.device_phone_portrait, size: 15, weight: 600, color: Color(0xFFFFFFFF)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Flexible(
                                    child: Text(
                                      context.l10n.browseRunExtensions(_device),
                                      textWidthBasis: TextWidthBasis.longestLine,
                                      style: IosType.body.semibold.copyWith(color: palette.onSurface),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Semantics(
                                    label: context.l10n.browseBetaLabel,
                                    excludeSemantics: true,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(5)),
                                      child: Text(context.l10n.browseBetaBadge, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: accent)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                enabled
                                    ? context.l10n.browseRunsHere
                                    : '${context.l10n.browseRunsHereOff}${_sizeLine(view)}',
                                style: _caption.copyWith(color: secondary),
                              ),
                              if (enabled) ...[
                                const SizedBox(height: 4),
                                _StatusLine(view: view, actions: actions),
                              ],
                            ],
                          ),
                        ),
                        // iOS `Spacer(minLength: 8)` before the toggle.
                        const SizedBox(width: 8),
                        Semantics(
                          label: context.l10n.browseRunExtensionsBeta(_device),
                          child: CupertinoSwitch(
                            value: enabled,
                            activeTrackColor: palette.primary,
                            onChanged: view.isInBuild ? (on) => unawaited(actions.setEnabled(on)) : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Board ios-ExtFailed: the callout and its button across the card, under the switch.
                  if (failure != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      child: _FailureCallout(title: failure.title, reason: failure.reason, action: failure.action, onPressed: failure.perform),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(_footnote(view, paused, ref), style: IosType.footnote.copyWith(color: secondary)),
          ),
          if (enabled && view.status == LocalRuntimeStatus.failed && view.info.downloadedVersion != null)
            _Redownload(bytes: view.info.runtimeBytes ?? 0, onPressed: () => unawaited(actions.redownloadRuntime())),
        ],
      ),
    );
  }

  /// iOS `sizeLine`: nothing without the runtime in the build.
  static String _sizeLine(LocalRuntimeView view) {
    if (!view.isInBuild || defaultTargetPlatform != TargetPlatform.iOS) return '';
    final bytes = view.info.runtimeBytes;
    if (view.needsDownload) {
      return bytes == null
          ? ' ${currentL10n().browseDownloadsRuntime}'
          : ' ${currentL10n().browseDownloadsAbout(runtimeMegabytes(bytes))}';
    }
    return bytes == null ? '' : ' ${currentL10n().browseRuntimeTakes(runtimeMegabytes(bytes))}';
  }

  static String _footnote(LocalRuntimeView view, bool paused, WidgetRef ref) {
    if (view.status == LocalRuntimeStatus.notInBuild) {
      return currentL10n().browseNoRuntimeInBuild;
    }
    if (paused) {
      final infos = ref.read(mihonSourceInfosProvider).value ?? const [];
      final count = {for (final s in infos) s.pkgName ?? s.id}.length;
      return currentL10n().browseExtensionsPausedCount(count);
    }
    if (view.status == LocalRuntimeStatus.needsRuntime && view.download.isBusy) {
      return currentL10n().browseDownloadCarriesOn;
    }
    // iOS: "on iPhone" (no "this").
    return currentL10n().browseBetaSomeDontWork(_device);
  }

  /// iOS `failureState`: the runtime failed to start, or its download failed.
  static ({String title, String reason, String action, VoidCallback perform})? _failure(LocalRuntimeView view, LocalRuntimeActions actions) {
    if (view.status == LocalRuntimeStatus.failed) {
      return (
        title: currentL10n().browseCouldNotStartRuntime,
        reason: view.failureReason ?? '',
        action: currentL10n().browseTryAgain,
        perform: () => unawaited(actions.start()),
      );
    }
    if (view.status == LocalRuntimeStatus.needsRuntime && view.download.state == RuntimeDownloadState.failed) {
      return (
        title: currentL10n().browseCouldNotDownloadRuntime,
        reason: view.download.error ?? '',
        action: currentL10n().commonRetry,
        perform: () => unawaited(actions.downloadRuntime()),
      );
    }
    return null;
  }
}

/// iOS `statusLine`: Ready, Starting…, Running, or the download (board ios-ExtDownloading).
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.view, required this.actions});
  final LocalRuntimeView view;
  final LocalRuntimeActions actions;

  @override
  Widget build(BuildContext context) {
    final secondary = secondaryLabel(context);
    final accent = context.palette.readableAccent(context.palette.background);
    switch (view.status) {
      case LocalRuntimeStatus.ready:
        return _status(context, context.l10n.browseRuntimeReady);
      case LocalRuntimeStatus.starting:
        return Row(
          children: [
            const CupertinoActivityIndicator(radius: 6),
            const SizedBox(width: 6),
            Text(context.l10n.browseRuntimeStarting, style: IosType.caption.copyWith(color: secondary)),
          ],
        );
      case LocalRuntimeStatus.running:
        final times = view.info.startTimes;
        return _status(context, times == null ? context.l10n.browseRuntimeRunning : context.l10n.browseRuntimeRunningIn(runtimeSeconds(times.$1 + times.$2)));
      case LocalRuntimeStatus.needsRuntime:
        final download = view.download;
        if (download.state == RuntimeDownloadState.failed) return const SizedBox.shrink();
        if (!download.isBusy) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(actions.downloadRuntime()),
            child: Text(context.l10n.browseDownloadRuntime, style: IosType.caption.semibold.copyWith(color: accent)),
          );
        }
        return _Downloading(view: view, onCancel: () => unawaited(actions.cancelDownload()));
      case LocalRuntimeStatus.failed || LocalRuntimeStatus.off || LocalRuntimeStatus.notInBuild:
        return const SizedBox.shrink();
    }
  }

  Widget _status(BuildContext context, String text) => Row(
        children: [
          Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF34C759), shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: IosType.caption.copyWith(color: secondaryLabel(context)))),
        ],
      );
}

/// Board ios-ExtDownloading: what it's doing, the bar, MB and time left with Cancel, and the signing-key note.
class _Downloading extends StatelessWidget {
  const _Downloading({required this.view, required this.onCancel});
  final LocalRuntimeView view;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = secondaryLabel(context);
    final download = view.download;
    final title = switch (download.state) {
      RuntimeDownloadState.checking => view.info.outdated ? context.l10n.browseUpdatingRuntime : context.l10n.browseCheckingRuntime,
      RuntimeDownloadState.verifying => context.l10n.browseUnpacking,
      _ => view.info.outdated ? context.l10n.browseUpdatingRuntime : context.l10n.browseDownloadingRuntime,
    };
    String progress;
    if (download.state == RuntimeDownloadState.downloading) {
      int mb(int bytes) => (bytes / 1e6).round();
      progress = context.l10n.browseDownloadProgress(mb(download.received), mb(download.total));
      final left = download.secondsLeft;
      if (left != null) {
        progress += ' · ${left < 60 ? context.l10n.browseSecondsLeft(left < 1 ? 1 : left) : context.l10n.browseMinutesLeft(left ~/ 60 + 1)}';
      }
    } else {
      progress = view.info.runtimeBytes == null ? '' : runtimeMegabytes(view.info.runtimeBytes!);
    }
    final fraction = download.fraction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: IosType.caption.copyWith(color: secondary)),
        const SizedBox(height: 8),
        // iOS `ProgressView(value: nil)` while checking or verifying: an indeterminate spinner, not an empty bar.
        if (fraction == null)
          const Align(alignment: AlignmentDirectional.centerStart, child: CupertinoActivityIndicator(radius: 9))
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 4,
              child: LinearProgressBar(fraction: fraction, color: palette.primary, track: palette.onSurface.withValues(alpha: 0.1)),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text(progress, style: IosType.caption.copyWith(color: secondary, fontFeatures: const [FontFeature.tabularFigures()]))),
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onCancel,
                child: Text(context.l10n.commonCancel, style: IosType.caption.semibold.copyWith(color: palette.readableAccent(palette.background))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(CupertinoIcons.checkmark_shield, size: 12, color: secondary),
            const SizedBox(width: 4),
            Flexible(child: Text(context.l10n.browseSigningKeyNote, style: IosType.caption2.copyWith(color: secondary))),
          ],
        ),
      ],
    );
  }
}

/// A bar filled to [fraction].
class LinearProgressBar extends StatelessWidget {
  const LinearProgressBar({super.key, required this.fraction, required this.color, required this.track});
  final double fraction;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: track),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: fraction, heightFactor: 1, child: DecoratedBox(decoration: BoxDecoration(color: color))),
        ),
      );
}

/// The red callout and its button (board ios-ExtFailed).
class _FailureCallout extends StatelessWidget {
  const _FailureCallout({required this.title, required this.reason, required this.action, required this.onPressed});
  final String title;
  final String reason;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // Dark enough for 4.5:1 on its tint in light mode.
    final red = context.isDark ? const Color(0xFFFF736B) : const Color(0xFFB81A1A);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFF3B30).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(CupertinoIcons.exclamationmark_triangle, size: 16, color: red),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: IosType.subheadline.semibold.copyWith(color: red)),
                      const SizedBox(height: 2),
                      Text(reason, style: IosType.caption.copyWith(color: palette.onSurface)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(12)),
              child: Text(action, style: IosType.body.semibold.copyWith(color: palette.onPrimary)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Board ios-ExtFailed's second button: when trying again doesn't help, a fresh copy of the runtime.
class _Redownload extends StatelessWidget {
  const _Redownload({required this.bytes, required this.onPressed});
  final int bytes;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        children: [
          Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                child: Text(context.l10n.browseDownloadRuntimeAgain, style: IosType.body.semibold.copyWith(color: palette.readableAccent(palette.background))),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            context.l10n.browseRedownloadNote(runtimeMegabytes(bytes)),
            textAlign: TextAlign.center,
            style: IosType.footnote.copyWith(color: secondaryLabel(context)),
          ),
        ],
      ),
    );
  }
}
