import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../design/widgets/placeholder_screen.dart';
import '../../player/playback_session.dart';
import '../../player/player_args.dart';
import 'player_screen.dart';
import '../../l10n/l10n.dart';

/// The player, full screen above the tabs. Open it with `context.push(Routes.player, extra: PlaybackSession(...))`
/// (a title with episodes) or `extra: PlayerArgs(...)` (one URL).
GoRoute playerRoute(GlobalKey<NavigatorState> rootKey) => GoRoute(
      path: Routes.player,
      parentNavigatorKey: rootKey,
      builder: (context, state) => switch (state.extra) {
        final PlaybackSession session => PlayerScreen(session: session),
        final PlayerArgs args => PlayerScreen(args: args),
        _ => PlaceholderScreen(title: currentL10n().mediaPlayer, message: currentL10n().mediaNothingToPlay),
      },
    );
