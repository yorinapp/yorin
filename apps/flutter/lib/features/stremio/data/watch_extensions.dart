/// CloudStream extensions as "Watching from" sources (port of the extension half of `MediaSourceSwitcher.swift`): the
/// anime extensions of the Yorin servers are offered next to the installed anime sources; picking one searches it by
/// the anime's titles (the strict `CloudStreamAnimeMatch`) and moves the entry to the extension's own meta, as a Stremio
/// entry, in one transaction with progress kept per episode number.
library;

import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../data/db/providers.dart' show mediaRepositoryProvider;
import '../../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../../domain/media/cloudstream_anime.dart';
import '../../../domain/media/watch_source.dart';
import '../../media_show/detail/anilist_title.dart' show AniListTitle;
import '../../media_show/detail/media_source_switcher.dart';
import '../../media_show/media_target.dart';
import '../core/stremio_addons.dart';
import '../core/stremio_client.dart';
import '../core/stremio_library.dart';
import '../core/stremio_models.dart';
import 'stremio_entry_store.dart';
import 'stremio_hub.dart';

/// How long one extension search may take, like the rest of the app's source calls.
const watchExtensionSearchTimeout = Duration(seconds: 25);

/// Anime extensions with a searchable catalog (iOS `app.yorinServer.modes(forAddon:).anime`).
List<WatchExtension> watchExtensionsOf(StremioHubState hub, List<String>? Function(String key) typesOf, String? Function(String key) iconOf) => [
      for (final a in hub.addons)
        if (a.ref.isUsable &&
            typesOf(a.key) != null &&
            CloudStreamModes.serves(typesOf(a.key)).anime &&
            StremioSelection.searchCatalogs([a.ref]).isNotEmpty)
          WatchExtension(key: a.key, name: a.name, iconUrl: iconOf(a.key) ?? a.manifest.logo),
    ];

final watchExtensionOverrides = <Override>[
  watchExtensionsProvider.overrideWith((ref) {
    final hub = ref.watch(stremioHubProvider);
    return watchExtensionsOf(
      hub,
      (key) => ref.watch(stremioAddonExtensionTypesProvider(key)),
      (key) => ref.watch(stremioAddonIconProvider(key)),
    );
  }),
  watchAddonInfosProvider.overrideWith((ref) => [
        for (final a in ref.watch(stremioHubProvider).addons)
          WatchSourceInfo(
            name: a.name,
            kind: ref.watch(stremioAddonOwnerProvider(a.key)) == null
                ? WatchSourceKind.stremio
                : WatchSourceKind.cloudStream,
            iconUrl: WatchSourceInfo.icon([ref.watch(stremioAddonIconProvider(a.key)), a.manifest.logo]),
          ),
      ]),
  extensionSwitchProvider.overrideWith((ref) => ({required addonKey, required media, required titles, year}) async {
    final mediaId = media.id;
    if (mediaId == null) return null;
    final hub = ref.read(stremioHubProvider.notifier);
    await hub.start();
    final addon = ref.read(stremioHubProvider).addons.where((a) => a.key == addonKey).firstOrNull;
    if (addon == null) return null;
    final answer = await matchOnExtension(hub, addon, titles: titles, year: year);
    if (answer == null) return null;
    final repo = ref.read(mediaRepositoryProvider);
    final rows = StremioEntryStore.episodeRecords(answer.meta, mediaId);
    if (rows.isEmpty) return null;
    final url = StremioLibrary.entryUrlOf(answer.meta);
    repo.moveMedia(mediaId, sourceId: StremioLibrary.sourceId, url: url, incoming: rows);
    final store = ref.read(settingsStoreProvider).value;
    await store?.set(AniListTitle.watchExtensionKey(url), addonKey);
    // Play continues on the extension: it is the title's remembered source, over what the old one played from.
    await hub.remember(addon.name, url);
    return MediaTarget(
      sourceId: StremioLibrary.sourceId,
      url: url,
      title: media.title,
      coverUrl: media.thumbnailUrl,
    );
  }),
];

/// The extension's own entry for the anime: searched by the anime's titles, the strict match, then its meta (iOS
/// `matchOnExtension`, shared by "Watching from" and the Play sheet's extension rows).
Future<({StremioMeta meta, String? addonKey})?> matchOnExtension(
  StremioHubNotifier hub,
  InstalledStremioAddon addon, {
  required List<String> titles,
  int? year,
}) async {
  final candidates = <CloudStreamCandidate>[];
  for (final pair in StremioSelection.searchCatalogs([addon.ref])) {
    for (final title in titles.take(2)) {
      List<StremioMetaPreview> found;
      try {
        found = await StremioClient.withTimeout(
          watchExtensionSearchTimeout,
          () => hub.catalog(pair.addon, pair.catalog, extras: [(name: 'search', value: title)]),
        );
      } on Object {
        found = const [];
      }
      candidates.addAll([for (final f in found) CloudStreamCandidate(id: f.id, type: f.type, name: f.name, year: f.year)]);
    }
  }
  final match = CloudStreamAnimeMatch.best(titles: titles, year: year, candidates: candidates);
  if (match == null) return null;
  return hub.metaAnswer(type: match.type, id: match.id);
}
