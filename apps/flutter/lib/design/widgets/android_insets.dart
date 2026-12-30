/// Android's status bar, measured against the iPhone the app's metrics come from. Edge to edge, the app draws under
/// Android's status bar as it does under iOS's, but Android's is short (about 24 to 32 dp, its icons filling it), where
/// iOS's safe area is 47 to 62 points with the clock centred in it and room under it. The iOS metrics put the bar's
/// buttons and the large title nearly against Android's status icons, so on Android [AndroidSystemInsets] adds
/// [AndroidInsets.topGap] to the top inset once, for every page, sheet and title page under it. The bottom (tab bars,
/// navigation bar) keeps the iOS placement.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

abstract final class AndroidInsets {
  /// The gap added under Android's status bar, a small one, so the bar and its buttons do not touch the status icons.
  static const topGap = 6.0;

  /// Tests set this to lay out as on Android (or not); null follows the platform the app runs on.
  @visibleForTesting
  static bool? debugIsAndroid;

  static bool get isAndroid => debugIsAndroid ?? (!kIsWeb && Platform.isAndroid);
}

/// Adds [AndroidInsets.topGap] to the top of `MediaQuery.padding` and `viewPadding` on Android, while the status bar
/// shows (a top inset above zero); elsewhere [child] as it is. Wraps the whole app once.
class AndroidSystemInsets extends StatelessWidget {
  const AndroidSystemInsets({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AndroidInsets.isAndroid) return child;
    final media = MediaQuery.of(context);
    EdgeInsets lower(EdgeInsets insets) =>
        insets.top > 0 ? insets.copyWith(top: insets.top + AndroidInsets.topGap) : insets;
    return MediaQuery(
      data: media.copyWith(padding: lower(media.padding), viewPadding: lower(media.viewPadding)),
      child: child,
    );
  }
}
