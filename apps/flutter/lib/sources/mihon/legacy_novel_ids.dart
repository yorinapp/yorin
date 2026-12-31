/// Hosted sources that changed their id (IReader's, which was Mihon's formula and so equalled a Tsundoku source's for
/// the same site): what was saved under a legacy id moves to the new one (Android `HostedSourceIdMoves.kt`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/repositories/novel_repository.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_store.dart';
import '../../features/browse/browse_prefs.dart' show BrowseKeys;
import '../../features/novels/details/novel_catalog_service.dart' show NovelCoverKeys;
import '../hosted/server_hosted_sources.dart' show serverHostedSourcesProvider;
import 'mihon_models.dart';
import 'mihon_sources.dart';

/// Legacy id to current id of the novel sources in [sources] (every listed source), without the legacy ids a listed
/// source has now: what was saved under those is that source's.
Map<int, int> legacyNovelIdMoves(Iterable<MihonSourceInfo> sources) {
  final manga = [for (final s in sources) if (!s.isAnime) s];
  final owned = {for (final s in manga) s.id};
  final moves = <int, int>{};
  for (final source in manga) {
    if (!source.novel) continue;
    for (final old in source.legacyIds) {
      if (!owned.contains(old)) moves.putIfAbsent(old, () => source.id);
    }
  }
  return moves;
}

/// The moves of the loaded source list (on the device and on Yorin servers); empty until it has loaded.
final legacyNovelIdMovesProvider = Provider<Map<int, int>>((ref) {
  final local = ref.watch(mihonSourceInfosProvider);
  final server = ref.watch(serverHostedSourcesProvider);
  // The device's own list decides what is owned: nothing moves before it has loaded.
  if (local.isLoading || !local.hasValue) return const {};
  return legacyNovelIdMoves([...local.requireValue, for (final s in server) s.info]);
});

/// Moves saved novels and per-source choices to the new ids; does nothing for an id nothing is saved under.
Future<void> moveLegacyNovelIds(Map<int, int> moves, NovelRepository novels, SettingsStore settings) async {
  for (final MapEntry(key: from, value: to) in moves.entries) {
    novels.moveSource(from, to);
    for (final key in const [SettingKeys.pinnedSources, SettingKeys.hiddenSources, NovelCoverKeys.catalogFirstSources]) {
      final ids = settings.get(key);
      if (ids.contains('$from')) {
        await settings.set(key, [...ids.where((id) => id != '$from' && id != '$to'), '$to']);
      }
    }
    if (settings.get(BrowseKeys.lastNovel) == from) await settings.set(BrowseKeys.lastNovel, to);
  }
}
