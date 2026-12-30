/// iOS `ExtensionIcons`: saves icons for installed extensions that have none, once per launch, so extensions
/// installed before their repository published icons get them without an update. Browse › Sources and Modern manga
/// Browse start it when they first show.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/js/js_sources_provider.dart' show jsExtensionManagerProvider;

abstract final class ExtensionIcons {
  static var _refreshed = false;

  /// Whether this launch has run it (tests reset it with [resetForTest]).
  static bool get refreshed => _refreshed;

  /// iOS `ExtensionIcons.refreshOnce`.
  static Future<void> refreshOnce(WidgetRef ref) async {
    if (_refreshed) return;
    _refreshed = true;
    try {
      final manager = await ref.read(jsExtensionManagerProvider.future);
      await manager.refreshAllIcons();
    } catch (_) {
      // An icon is never a reason to fail Browse.
    }
  }

  static void resetForTest() => _refreshed = false;
}
