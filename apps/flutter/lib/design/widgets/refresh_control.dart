/// Pull to refresh as the iPhone app's `.refreshable` (UIRefreshControl) draws it on a page that scrolls under its
/// glass navigation bar: the spinner shows in the gap that opens under the bar, its ticks appearing one by one as
/// the page is pulled, then spins while the refresh runs.
///
/// `CupertinoSliverRefreshControl` puts its spinner 16 points below the top of the list; a list that starts under
/// the status bar and the navigation bar would draw it behind them, so nothing seemed to happen while pulling.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

class YorinRefreshControl extends StatelessWidget {
  const YorinRefreshControl({super.key, required this.onRefresh, this.topInset = 0});

  final RefreshCallback onRefresh;

  /// How far below the list's top the visible gap starts: the height of the bars the list scrolls under.
  final double topInset;

  /// UIRefreshControl's spinner.
  static const radius = 14.0;

  /// The gap between the bar and the spinner once the page is pulled far enough.
  static const margin = 16.0;

  /// Where the spinner's top sits below [topInset] for a gap [pulledExtent] tall: centred in the gap while it is
  /// small, then [margin] under the bar.
  static double spinnerTop(double pulledExtent) =>
      ((pulledExtent - 2 * radius) / 2).clamp(0.0, margin);

  /// The spinner for [mode]: ticks revealed by how far the page is pulled ([progress], 0 to 1), spinning once armed,
  /// shrinking away when done.
  static Widget indicator(RefreshIndicatorMode mode, double progress) => switch (mode) {
        RefreshIndicatorMode.drag => Opacity(
            opacity: const Interval(0.0, 0.35, curve: Curves.easeInOut).transform(progress),
            child: CupertinoActivityIndicator.partiallyRevealed(radius: radius, progress: progress),
          ),
        RefreshIndicatorMode.armed || RefreshIndicatorMode.refresh => const CupertinoActivityIndicator(radius: radius),
        RefreshIndicatorMode.done => CupertinoActivityIndicator(radius: radius * progress),
        RefreshIndicatorMode.inactive => const SizedBox.shrink(),
      };

  @override
  Widget build(BuildContext context) => CupertinoSliverRefreshControl(
        onRefresh: onRefresh,
        builder: (context, mode, pulledExtent, triggerDistance, indicatorExtent) {
          final progress = (pulledExtent / triggerDistance).clamp(0.0, 1.0);
          return Stack(
            // The spinner sits below the sliver's own box, in the header padding under the bars.
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: topInset + spinnerTop(pulledExtent),
                left: 0,
                right: 0,
                child: Center(child: indicator(mode, progress)),
              ),
            ],
          );
        },
      );
}
