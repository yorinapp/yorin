/// The installed Stremio add-ons (`stremio_addon`, in priority order) and every request made to them (port of
/// `App/Media/Stremio/StremioHub.swift`). Cinemeta and OpenSubtitles v3 are seeded once from bundled manifests (so
/// they work offline on the first launch); manifests refresh once a day; each request's outcome goes to source health
/// under `md5("stremio-addon/<manifest id>")`. Configured URLs (tokens in the query or path) are kept in the secure
/// store; backups carry only the placeholder.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../settings/settings_providers.dart' show appInfoProvider;
import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../domain/media/media_http.dart';
import '../../../domain/media/media_models.dart';
import '../../../sources/runtime/source_ids.dart';
import '../../sources/source_health.dart';
import '../../../domain/media/cloudstream_anime.dart' show CloudStreamChoice;
import '../core/anime_stremio.dart';
import '../core/stremio_addons.dart';
import '../core/stremio_client.dart';
import '../core/stremio_defaults.dart';
import '../core/stremio_manifest.dart';
import '../core/stremio_models.dart';
import '../core/stremio_routes.dart';
import '../../cloudstream_companion/companion_logic.dart' show CloudStreamAddonSync, CloudStreamUrls;
import '../core/stremio_streams.dart';
import 'stremio_storage.dart';
import '../../../l10n/l10n.dart';

/// An installed Stremio add-on: its `stremio_addon` row key (the manifest URL, or a `stremio-secret://` placeholder
/// for a configured URL kept in the secure store) and what the client needs.
class InstalledStremioAddon {
  const InstalledStremioAddon({required this.key, required this.ref, required this.addedAt});
  final String key;
  final StremioAddonRef ref;
  final int addedAt;

  StremioManifest get manifest => ref.manifest;
  String get name => ref.name;
  bool get isBuiltIn => StremioDefaults.isDefault(key);

  /// "Catalogs · Show info · Streams · Subtitles".
  String get servesLine {
    final l10n = currentL10n();
    final names = [
      ('catalog', l10n.browseServesCatalogs),
      ('meta', l10n.browseServesShowInfo),
      ('stream', l10n.browseServesStreams),
      ('subtitles', l10n.browseServesSubtitles),
    ];
    return [for (final (resource, label) in names) if (manifest.serves(resource)) label].join(' · ');
  }
}

/// A manifest fetched for the "Add add-on" preview card, not installed yet.
class StremioAddonPreview {
  const StremioAddonPreview({required this.url, required this.manifest});
  final String url;
  final StremioManifest manifest;
}

class StremioHubException implements Exception {
  const StremioHubException(this.message);
  final String message;

  /// The pasted text is not an add-on link.
  static StremioHubException get badLink => StremioHubException(currentL10n().browseBadAddonLink);

  @override
  String toString() => message;
}

class StremioHubState {
  const StremioHubState({this.addons = const [], this.started = false});
  final List<InstalledStremioAddon> addons;
  final bool started;

  List<StremioAddonRef> get refs => [for (final a in addons) a.ref];

  /// Whether any installed add-on serves streams (the bundled ones serve only metadata and subtitles).
  bool get hasStreamAddons => addons.any((a) => a.manifest.serves('stream'));

  InstalledStremioAddon? byKey(String key) => addons.where((a) => a.key == key).firstOrNull;
}

/// The HTTP the add-on requests go through (overridden by the app to route through its client).
final stremioHttpProvider = Provider<MediaHttp>((ref) => DioMediaHttp());

/// Catalogs and metas are cached under the cache directory (`stremio`); null disables the disk cache.
final stremioCacheDirectoryProvider = FutureProvider<Directory?>((ref) async {
  try {
    final root = await getApplicationCacheDirectory();
    return Directory(p.join(root.path, 'stremio'));
  } catch (_) {
    return null;
  }
});

final stremioClientProvider = FutureProvider<StremioClient>((ref) async {
  final dir = await ref.watch(stremioCacheDirectoryProvider.future);
  return StremioClient(
    http: ref.watch(stremioHttpProvider),
    cacheDirectory: dir,
    userAgent: 'Yorin/${ref.watch(appInfoProvider).version}',
  );
});

/// Who manages an add-on besides the user (the Yorin server). Null for the user's own. The servers feature overrides
/// this; a managed add-on has no switch and no Remove.
class StremioAddonOwner {
  const StremioAddonOwner({required this.name, this.isPaused = false, this.isCompanion = false});
  final String name;
  final bool isPaused;

  /// The CloudStream add-on on this phone (Android), not a Yorin server: its pages say so in their own words.
  final bool isCompanion;
}

final stremioAddonOwnerProvider = Provider.family<StremioAddonOwner?, String>((ref, key) => null);

/// The icon a Yorin server's CloudStream repository lists for the add-on stored under the key (iOS
/// `YorinServerHub.iconURL(forAddon:)`); null for every other add-on. The servers feature overrides it.
final stremioAddonIconProvider = Provider.family<String?, String>((ref, key) => null);

/// The CloudStream repository an add-on came from (iOS `repoName(forAddon:)`), so lists group it under that name;
/// null for a plain add-on. The app sets it from its Yorin servers.
final stremioAddonRepoNameProvider = Provider.family<String?, String>((ref, key) => null);

/// The types (`tvTypes`) of the CloudStream extension behind an installed add-on (by its `stremio_addon` row key; iOS
/// `YorinServerHub.extensionTypes(forAddon:)`), null for a plain add-on. The servers feature overrides it.
final stremioAddonExtensionTypesProvider = Provider.family<List<String>?, String>((ref, key) => null);

/// One CloudStream repository a Yorin server holds, as Settings › Sources and Browse list it.
typedef StremioCloudStreamRepo = ({int serverId, String url, String name, int installed, int total, int updates, bool paused});

/// Every Yorin server's CloudStream repositories (iOS `SourcesPageModel.addonItems`); none until the app sets it.
final stremioCloudStreamReposProvider = Provider<List<StremioCloudStreamRepo>>((ref) => const []);

/// The current manifest address of each CloudStream add-on managed add-on (`cloudstream-addon://<name>` rows): the
/// add-on's port and token change on every start, so the row keeps a stable key and this holds the address (native
/// `CloudStreamUrls`). Empty while the add-on is away: its rows are paused.
final cloudStreamUrlsProvider = Provider<CloudStreamUrls>((ref) => CloudStreamUrls());

/// Wakes the phone's CloudStream add-on and reads its address again (its port changes on every start). The add-on
/// feature sets it; without it nothing is woken.
final engineAddonWakeProvider = Provider<Future<void> Function()>((ref) => () async {});

/// How an add-on (by manifest URL) is anime though its catalogs say series and movie: a Yorin server's CloudStream
/// anime extension, `only` (its search results go under Anime) or `also` (it is listed under Anime as well). Null for
/// every other add-on. The servers feature overrides this.
final stremioAddonAnimeKindProvider = Provider.family<String?, String>((ref, manifestUrl) => null);

/// Extension add-ons running on this device (Aniyomi extensions, `local_aniyomi_bridge.dart`), after the user's own;
/// not stored, so never backed up or synced. `localAniyomiOverrides` overrides this.
final stremioLocalAddonsProvider = Provider<List<StremioAddonRef>>((ref) => const []);

/// The health source id of an add-on: `md5("stremio-addon/<manifest id>")`.
int stremioHealthId(String manifestId) => md5SourceId('stremio-addon/$manifestId');

final stremioHubProvider = NotifierProvider<StremioHubNotifier, StremioHubState>(StremioHubNotifier.new);

class StremioHubNotifier extends Notifier<StremioHubState> {
  static const refreshInterval = Duration(hours: 24);

  Future<void>? _start;

  @override
  StremioHubState build() {
    // Native LocalExtensionsHub.publishAnime then StremioHub.reload: the on-device add-ons follow the installed
    // anime extensions.
    ref.listen(stremioLocalAddonsProvider, (_, _) {
      if (state.started) unawaited(reload());
    });
    return const StremioHubState();
  }

  List<StremioAddonRef> get refs => state.refs;

  /// Seeds the defaults once, loads the add-ons, and refreshes the manifests when a day has passed.
  Future<void> start() => _start ??= _run();

  Future<void> _run() async {
    try {
      await _seedAndLoad();
    } finally {
      // A failed start still ends the wait, so Browse shows its empty state instead of spinning.
      if (ref.mounted && !state.started) state = StremioHubState(addons: state.addons, started: true);
    }
  }

  Future<void> _seedAndLoad() async {
    final prefs = await ref.read(stremioPreferencesProvider.future);
    final repo = ref.read(mediaRepositoryProvider);
    if (!(prefs.getBool(StremioKeys.seeded) ?? false)) {
      final existing = {for (final a in repo.stremioAddons()) a.transportUrl};
      for (final snapshot in StremioDefaults.snapshots) {
        if (existing.contains(snapshot.manifestUrl)) continue;
        repo.saveStremioAddon(
          StremioAddonRecord(
            transportUrl: snapshot.manifestUrl,
            manifestJson: snapshot.manifestJson,
            position: snapshot.position,
            enabled: true,
            addedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
      await prefs.setBool(StremioKeys.seeded, true);
    }
    await reload();
    state = StremioHubState(addons: state.addons, started: true);
    final last = (prefs.getInt(StremioKeys.lastRefresh) ?? 0) / 1000;
    if (DateTime.now().millisecondsSinceEpoch / 1000 - last > refreshInterval.inSeconds) {
      unawaited(refreshManifests());
    }
  }

  Future<void> reload() async {
    final secrets = ref.read(stremioSecretStoreProvider);
    final rows = ref.read(mediaRepositoryProvider).stremioAddons();
    final addons = <InstalledStremioAddon>[];
    for (final row in rows) {
      final manifest = StremioManifest.parseText(row.manifestJson);
      if (manifest == null) continue;
      var url = row.transportUrl;
      var needsSetup = false;
      var paused = false;
      if (CloudStreamAddonSync.isManaged(row.transportUrl)) {
        // The CloudStream add-on's extensions keep their key; only the address changes between its starts.
        final current = ref.read(cloudStreamUrlsProvider).get(row.transportUrl);
        if (current != null) {
          url = current;
        } else {
          paused = true;
        }
      } else if (StremioSecrets.isPlaceholder(row.transportUrl)) {
        final secret = await secrets.read(StremioKeys.secretKey(row.transportUrl));
        if (secret != null) {
          url = secret;
        } else {
          needsSetup = true;
        }
      }
      addons.add(
        InstalledStremioAddon(
          key: row.transportUrl,
          ref: StremioAddonRef(
            manifestUrl: url,
            manifest: manifest,
            enabled: row.enabled,
            needsSetup: needsSetup,
            position: row.position,
            paused: paused,
            engine: CloudStreamAddonSync.isManaged(row.transportUrl),
          ),
          addedAt: row.addedAt,
        ),
      );
    }
    addons.sort((a, b) => a.ref.position.compareTo(b.ref.position));
    var last = addons.isEmpty ? -1 : addons.map((a) => a.ref.position).reduce((a, b) => a > b ? a : b);
    for (final local in ref.read(stremioLocalAddonsProvider)) {
      last += 1;
      addons.add(InstalledStremioAddon(key: local.manifestUrl, ref: local.copyWith(position: last), addedAt: 0));
    }
    if (!ref.mounted) return;
    state = StremioHubState(addons: addons, started: state.started);
  }

  bool _isLocal(InstalledStremioAddon addon) => ref.read(stremioLocalAddonsProvider).any((l) => l.manifestUrl == addon.key);

  // Managing

  /// Fetches the manifest behind what the user pasted.
  Future<StremioAddonPreview> preview(String input) async {
    final url = StremioRoutes.normalizeInstallLink(input);
    if (url == null) throw StremioHubException.badLink;
    final client = await ref.read(stremioClientProvider.future);
    return StremioAddonPreview(url: url, manifest: await client.manifest(url));
  }

  /// The installed add-on a preview would replace (same manifest id).
  InstalledStremioAddon? replacedBy(StremioAddonPreview preview) =>
      state.addons.where((a) => a.manifest.id == preview.manifest.id).firstOrNull;

  /// Installs at the end of the list, or in place of the add-on with the same id (keeping its position and switch),
  /// which is how a reconfigured URL is applied.
  Future<void> install(StremioAddonPreview preview) async {
    await start();
    final secrets = ref.read(stremioSecretStoreProvider);
    final repo = ref.read(mediaRepositoryProvider);
    final replaced = replacedBy(preview);
    String key;
    if (StremioSecrets.isSecret(manifestUrl: preview.url, configurable: preview.manifest.configurable)) {
      key = StremioSecrets.placeholderKey(preview.url);
      await secrets.write(StremioKeys.secretKey(key), preview.url);
    } else {
      key = preview.url;
    }
    if (replaced != null && replaced.key != key) {
      repo.removeStremioAddon(replaced.key);
      if (StremioSecrets.isPlaceholder(replaced.key)) await secrets.write(StremioKeys.secretKey(replaced.key), null);
    }
    final positions = state.addons.map((a) => a.ref.position);
    repo.saveStremioAddon(
      StremioAddonRecord(
        transportUrl: key,
        manifestJson: preview.manifest.raw,
        position: replaced?.ref.position ?? ((positions.isEmpty ? -1 : positions.reduce((a, b) => a > b ? a : b)) + 1),
        enabled: replaced?.ref.enabled ?? true,
        addedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await reload();
  }

  /// Keeps a CloudStream add-on extension under its stable [key] (`cloudstream-addon://<name>`), in place when it is
  /// there. The manifest is [preview]'s; its address is [cloudStreamUrlsProvider]'s.
  Future<void> installManaged(String key, StremioAddonPreview preview) async {
    await start();
    final repo = ref.read(mediaRepositoryProvider);
    final existing = state.addons.where((a) => a.key == key).firstOrNull;
    final positions = state.addons.map((a) => a.ref.position);
    repo.saveStremioAddon(
      StremioAddonRecord(
        transportUrl: key,
        manifestJson: preview.manifest.raw,
        position: existing?.ref.position ?? ((positions.isEmpty ? -1 : positions.reduce((a, b) => a > b ? a : b)) + 1),
        enabled: existing?.ref.enabled ?? true,
        addedAt: existing?.addedAt ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// Removes a managed row by its key, without reloading (the caller does, once).
  void removeManaged(String key) => ref.read(mediaRepositoryProvider).removeStremioAddon(key);

  Future<void> remove(InstalledStremioAddon addon) async {
    if (_isLocal(addon)) return;
    ref.read(mediaRepositoryProvider).removeStremioAddon(addon.key);
    if (StremioSecrets.isPlaceholder(addon.key)) {
      await ref.read(stremioSecretStoreProvider).write(StremioKeys.secretKey(addon.key), null);
    }
    await reload();
  }

  Future<void> setEnabled(InstalledStremioAddon addon, bool enabled) async {
    // An extension on this device is managed in Settings, never stored here.
    if (_isLocal(addon)) return;
    ref.read(mediaRepositoryProvider).saveStremioAddon(_record(addon, enabled: enabled));
    await reload();
  }

  /// Saves the list's order as the stream priority.
  Future<void> reorder(List<InstalledStremioAddon> ordered) async {
    state = StremioHubState(addons: ordered, started: state.started);
    final repo = ref.read(mediaRepositoryProvider);
    for (final (index, addon) in ordered.indexed) {
      if (addon.ref.position != index && !_isLocal(addon)) repo.saveStremioAddon(_record(addon, position: index));
    }
    await reload();
  }

  /// Re-reads every manifest; a failing add-on keeps its last one and is marked in source health.
  Future<void> refreshManifests() async {
    final client = await ref.read(stremioClientProvider.future);
    final prefs = await ref.read(stremioPreferencesProvider.future);
    final repo = ref.read(mediaRepositoryProvider);
    for (final addon in state.addons) {
      if (addon.ref.needsSetup || addon.ref.paused || _isLocal(addon)) continue;
      try {
        final manifest = await client.manifest(addon.ref.manifestUrl);
        _record2(addon.ref, SourceOperation.details, null);
        if (manifest.raw != addon.manifest.raw) {
          final row = _record(addon);
          repo.saveStremioAddon(
            StremioAddonRecord(
              transportUrl: row.transportUrl,
              manifestJson: manifest.raw,
              position: row.position,
              enabled: row.enabled,
              addedAt: row.addedAt,
            ),
          );
        }
      } catch (error) {
        _record2(addon.ref, SourceOperation.details, error);
      }
    }
    await prefs.setInt(StremioKeys.lastRefresh, DateTime.now().millisecondsSinceEpoch);
    if (ref.mounted) await reload();
  }

  StremioAddonRecord _record(InstalledStremioAddon addon, {bool? enabled, int? position}) => StremioAddonRecord(
    transportUrl: addon.key,
    manifestJson: addon.manifest.raw,
    position: position ?? addon.ref.position,
    enabled: enabled ?? addon.ref.enabled,
    addedAt: addon.addedAt,
  );

  // Requests

  /// The show info: the first meta add-on that answers (Cinemeta by default), then the next on failure.
  Future<StremioMeta?> meta({required String type, required String id}) async =>
      (await metaAnswer(type: type, id: id))?.meta;

  /// [meta], with the key (`stremio_addon` row) of the add-on that answered.
  Future<({StremioMeta meta, String? addonKey})?> metaAnswer({required String type, required String id}) async {
    await start();
    lastMetaFailure = null;
    final client = await ref.read(stremioClientProvider.future);
    for (final addon in StremioSelection.answering(refs, resource: 'meta', type: type, id: id)) {
      try {
        final meta = await _engineCall(addon, (a) => client.meta(a.manifestUrl, type: type, id: id));
        _record2(addon, SourceOperation.details, null);
        if (meta != null) {
          return (meta: meta, addonKey: state.addons.where((a) => a.ref.manifestUrl == addon.manifestUrl).firstOrNull?.key);
        }
      } catch (error) {
        _record2(addon, SourceOperation.details, error);
        lastMetaFailure = metaFailureText(addon.name, error);
      }
    }
    return null;
  }

  /// Why the last [metaAnswer] found nothing when an add-on that should have it failed, for the show page.
  String? lastMetaFailure;

  /// The show page's message for an add-on whose meta request failed (iOS `StremioHub.metaAnswer`).
  static String metaFailureText(String addonName, Object error) =>
      "$addonName couldn't open this title (${StremioError.text(error)}). The add-on or its site may not work right now.";

  /// The show page's error when no add-on gave the title's meta: the last failure, else whether any add-on serves meta.
  String metaMissingText() =>
      lastMetaFailure ??
      (state.addons.any((a) => a.ref.isUsable && a.manifest.serves('meta'))
          ? currentL10n().browseNoAddonHasTitle
          : currentL10n().browseNoAddonGivesInfo);

  /// Every enabled stream add-on that answers, merged in add-on order.
  Future<StremioStreamResult> streams({required String type, required String videoId}) async {
    await start();
    final client = await ref.read(stremioClientProvider.future);
    final (:result, :outcomes) = await client.streamsFrom(refs, type: type, videoId: videoId);
    _recordOutcomes(outcomes);
    return result;
  }

  /// The usable add-ons that answer `stream/<type>/<videoId>`, in order (one row each in the live stream list).
  List<StremioAddonRef> streamAddons({required String type, required String videoId}) =>
      StremioSelection.answering(refs, resource: 'stream', type: type, id: videoId);

  /// [answering] with the CloudStream extension an anime was switched to ("Watching from", its `stremio_addon` row key
  /// [chosenKey]) asked first, whatever its manifest says about this id (iOS `StreamJobs.stremio`). Without a usable
  /// extension that serves streams, [answering] as it is.
  List<StremioAddonRef> chosenFirst(List<StremioAddonRef> answering, String? chosenKey) {
    if (chosenKey == null || chosenKey.isEmpty) return answering;
    final chosen = state.addons.where((a) => a.key == chosenKey).firstOrNull?.ref;
    if (chosen == null || !chosen.isUsable || !chosen.manifest.serves('stream')) return answering;
    final pool = [...answering, if (!answering.any((a) => a.manifestUrl == chosen.manifestUrl)) chosen];
    return [
      for (final url in CloudStreamChoice.ordered([for (final a in pool) a.manifestUrl], chosen: chosen.manifestUrl))
        pool.firstWhere((a) => a.manifestUrl == url),
    ];
  }

  /// How long the live stream list lets [addon] take: the CloudStream add-on on this phone gets 60 s (an all-in-one
  /// extension checks dozens of sites), every other add-on the default (null).
  Duration? lookupTimeout(StremioAddonRef addon) {
    final key = state.addons.where((a) => a.ref.manifestUrl == addon.manifestUrl).firstOrNull?.key;
    return key != null && ref.read(stremioAddonOwnerProvider(key))?.isCompanion == true ? const Duration(seconds: 60) : null;
  }

  /// One add-on's streams, grouped under its name; its failure is thrown and counted for its health.
  Future<StremioStreamResult> streamsFrom(StremioAddonRef addon, {required String type, required String videoId}) async {
    final client = await ref.read(stremioClientProvider.future);
    try {
      final streams = await _engineCall(
        addon,
        (a) => client.streams(a.manifestUrl, type: type, videoId: videoId, engine: a.engine),
      );
      _record2(addon, SourceOperation.details, null);
      return StremioStreams.map(streams, addonName: addon.name);
    } catch (error) {
      _record2(addon, SourceOperation.details, _Failure(StremioError.text(error)));
      rethrow;
    }
  }

  // Anime

  /// Installed add-ons that take anime ids (Kitsu, or IMDb only), in order.
  List<InstalledStremioAddon> get animeAddons => [
    for (final a in state.addons)
      if (AnimeStremio.support(a.manifest) != AnimeStremioSupport.none) a,
  ];

  /// Usable add-ons that answer anime ids: every one is asked for anime (`docs/stremio-anime.md`).
  List<StremioAddonRef> get animeRefs => [
    for (final a in refs)
      if (a.isUsable && AnimeStremio.usedForAnime(a.manifest)) a,
  ];

  /// Anime episodes: each add-on on for anime asked for the first of [videoRefs] it answers, merged in add-on order.
  /// Nothing is asked when no add-on would answer.
  Future<StremioStreamResult> bridgeStreams(List<StremioRef> videoRefs) async {
    await start();
    final requests = AnimeStremioBridge.requests(animeRefs, videoRefs);
    if (requests.isEmpty) return StremioStreams.merge(const []);
    final byUrl = {for (final r in requests.reversed) r.addon.manifestUrl: r.ref};
    final client = await ref.read(stremioClientProvider.future);
    final outcomes = await StremioClient.ask<StremioStreamResult>([for (final r in requests) r.addon], (addon) async {
      final request = byUrl[addon.manifestUrl];
      if (request == null) return StremioStreams.merge(const []);
      final streams = await client.streams(addon.manifestUrl, type: request.type, videoId: request.id);
      return StremioStreams.map(streams, addonName: addon.name);
    });
    _recordOutcomes(outcomes);
    return StremioStreams.merge([for (final o in outcomes) ?o.value]);
  }

  /// Subtitles from every subtitle add-on that answers `subtitles/<movie|series>/<imdb>[:S:E]`.
  Future<List<SubtitleRef>> subtitles({required String type, required String videoId, StremioFileHints? hints}) async {
    await start();
    final client = await ref.read(stremioClientProvider.future);
    final (:subtitles, :outcomes) = await client.subtitlesFrom(refs, type: type, videoId: videoId, hints: hints);
    _recordOutcomes(outcomes);
    return subtitles;
  }

  /// The player's online subtitles: every subtitle add-on that answers (OpenSubtitles v3 when it is installed).
  Future<List<SubtitleRef>> playerSubtitles({required String imdb, int? season, int? episode}) {
    final type = season == null ? 'movie' : 'series';
    final videoId = season == null ? imdb : '$imdb:$season:${episode ?? 1}';
    return subtitles(type: type, videoId: videoId);
  }

  Future<List<StremioMetaPreview>> catalog(
    StremioAddonRef addon,
    StremioCatalog catalog, {
    List<StremioExtraValue> extras = const [],
  }) async {
    final client = await ref.read(stremioClientProvider.future);
    try {
      final items = await _engineCall(addon, (a) => client.catalog(a.manifestUrl, catalog, extras: extras));
      _record2(addon, SourceOperation.browse, null);
      return items;
    } catch (error) {
      _record2(addon, SourceOperation.browse, error);
      rethrow;
    }
  }

  // Remembered add-on per title

  Future<String?> rememberedAddon(String entryUrl) async =>
      RememberedAddons(await ref.read(stremioPreferencesProvider.future)).forEntry(entryUrl);

  Future<void> remember(String addonName, String entryUrl) async =>
      RememberedAddons(await ref.read(stremioPreferencesProvider.future)).remember(addonName, entryUrl);

  // Health

  /// [call] for [addon]; for the CloudStream add-on, a refused connection (it restarted on another port, or stopped)
  /// wakes it, reads its new address and asks once more, as native `StremioProvider.streamsAnswer` asks again.
  Future<T> _engineCall<T>(StremioAddonRef addon, Future<T> Function(StremioAddonRef addon) call) async {
    try {
      return await call(addon);
    } catch (error) {
      if (!addon.engine || !_refused(error)) rethrow;
      final key = state.addons.where((a) => a.ref.manifestUrl == addon.manifestUrl).firstOrNull?.key;
      await ref.read(engineAddonWakeProvider)();
      final fresh = state.addons.where((a) => a.key == key).firstOrNull?.ref;
      if (key == null || fresh == null || fresh.paused) rethrow;
      return call(fresh);
    }
  }

  static bool _refused(Object error) {
    final text = error.toString();
    return error is SocketException || text.contains('Connection refused') || text.contains('connection error');
  }


  void _record2(StremioAddonRef addon, SourceOperation operation, Object? error) {
    if (error is CancellationException) return;
    ref.read(sourceHealthProvider.notifier).record(stremioHealthId(addon.manifest.id), operation, error: error);
  }

  void _recordOutcomes(List<StremioAddonOutcome<Object?>> outcomes) {
    for (final o in outcomes) {
      _record2(o.addon, SourceOperation.details, o.errorText == null ? null : _Failure(o.errorText!));
    }
  }
}

/// Thrown by nothing here; a marker so cancelled requests are not counted against an add-on.
class CancellationException implements Exception {
  const CancellationException();
}

/// An add-on's failure as source health records it.
class _Failure implements Exception {
  const _Failure(this.text);
  final String text;

  @override
  String toString() => text;
}
