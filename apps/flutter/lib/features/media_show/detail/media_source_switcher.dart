/// "Watching from" (port of `MediaSourceSwitcher.swift`): an anime title's source, switchable on its page. Switching
/// re-maps the stored entry to the new source (the strict match over AniList's titles), keeps progress per episode
/// number ([MediaRepository.moveMedia]) and is remembered with the entry itself.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/backup/backup_export.dart' show stremioSourceId;
import '../../../data/db/media_records.dart';
import '../../../data/settings/setting_keys.dart' show StringKey;
import '../../../data/db/providers.dart' show mediaRepositoryProvider;
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/source_label.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../domain/media/anime_match.dart' show AnimeMatch;
import '../../../domain/media/title_similarity.dart';
import '../../../domain/media/watch_source.dart';
import '../../../domain/media/watch_dock.dart' show SourceFound, SourceMissing, SourceStatus;
import '../catalog/catalog_models.dart';
import '../catalog/catalog_matcher.dart' show MatchableSource;
import '../catalog/catalog_providers.dart';
import '../catalog/media_store.dart';
import '../media_target.dart';
import '../../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../../sources/media/media_models.dart' show MediaDetail, MediaEpisode;
import '../../../sources/media/media_providers.dart' show installedMediaSourcesProvider;
import '../../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../../settings/settings_keys.dart' show AppSettingKeys;
import '../show/episode_extras.dart' show AniZipClient;
import '../show/tmdb_client.dart' show showHttpProvider;
import 'anilist_title.dart';
import 'media_detail_parts.dart' show rankAniListMatches;
import '../../../l10n/l10n.dart';

/// Whether a Stremio add-on is on for anime (iOS `app.media.stremio.animeRefs`); the Stremio feature overrides it.
final animeAddonsOnProvider = FutureProvider<bool>((ref) async => false);

/// Whether the add-ons can find an AniList title: Kitsu's (or ani.zip's) Kitsu id for it, as add-ons take Kitsu ids.
/// Null when the Stremio feature isn't there.
typedef KitsuLookup = Future<bool> Function(int anilist, int? mal);

final kitsuLookupProvider = Provider<KitsuLookup?>((ref) => null);

/// A CloudStream extension offered in "Watching from" (a managed Stremio add-on of a Yorin Server whose types include
/// anime, searched by title). The Stremio feature overrides [watchExtensionsProvider].
class WatchExtension {
  const WatchExtension({required this.key, required this.name, this.iconUrl});

  /// The add-on's `stremio_addon` row key.
  final String key;
  final String name;
  final String? iconUrl;
}

/// The anime CloudStream extensions, usable and with a searchable catalog (iOS `MediaSourceSwitcher.choices`).
final watchExtensionsProvider = Provider<List<WatchExtension>>((ref) => const []);

/// Every source a stream's label can belong to (installed add-ons, CloudStream extensions and media sources), so the
/// player can say where it is playing from (iOS `MediaSourceSwitcher.infos`). The Stremio feature adds the add-ons.
final watchAddonInfosProvider = Provider<List<WatchSourceInfo>>((ref) => const []);

/// Moves [media] to the CloudStream extension [addonKey] (searched by [titles] and [year], the strict
/// `CloudStreamAnimeMatch`, then the meta), keeping progress per episode number; null when the extension doesn't have
/// the title. Returns where the entry lives now (iOS `switchToExtension`). The Stremio feature overrides it.
typedef ExtensionSwitch = Future<MediaTarget?> Function({
  required String addonKey,
  required MediaRecord media,
  required List<String> titles,
  int? year,
});

final extensionSwitchProvider = Provider<ExtensionSwitch?>((ref) => null);

/// One "Watching from" choice: an installed anime source, a CloudStream extension, or the Stremio add-ons.
class WatchChoice {
  const WatchChoice({required this.key, required this.name, this.kind, this.iconUrl});

  static const addons = 'addons';

  final String key;
  final String name;
  final WatchSourceKind? kind;

  /// The source's own icon (its address), when it publishes one.
  final String? iconUrl;

  static String source(int id) => 'source:$id';

  static int? sourceIdOf(String key) => key.startsWith('source:') ? int.tryParse(key.substring('source:'.length)) : null;

  /// A CloudStream extension (a Stremio add-on, by its `stremio_addon` row key) searched by title.
  static String addon(String key) => 'addon:$key';

  static String? addonKeyOf(String key) => key.startsWith('addon:') ? key.substring('addon:'.length) : null;

  PlaySourceChoice get playChoice => PlaySourceChoice(key: key, name: name, kind: kind, iconUrl: iconUrl);

  @override
  bool operator ==(Object other) =>
      other is WatchChoice && other.key == key && other.name == name && other.kind == kind && other.iconUrl == iconUrl;

  @override
  int get hashCode => Object.hash(key, name, kind, iconUrl);
}

/// The chosen source doesn't have the title; the entry stays where it was.
class WatchSourceNotFound implements Exception {
  const WatchSourceNotFound({required this.tried, required this.current});
  final String tried;
  final String current;

  @override
  String toString() => currentL10n().mediaWatchSourceNotFound(tried, current);
}

/// Writing the switch failed; the entry stays where it was (the move is one transaction).
class WatchSourceFailed implements Exception {
  const WatchSourceFailed({required this.tried, required this.current, required this.reason});
  final String tried;
  final String current;
  final String reason;

  @override
  String toString() => currentL10n().mediaWatchSourceFailed(tried, current, reason);
}

abstract final class MediaSourceSwitcher {
  static String get allSources => currentL10n().mediaAllSources;

  /// Anime, from a source, AniList or a CloudStream extension (a Stremio entry).
  static bool supports({required int sourceId, required MediaKind kind}) => kind == MediaKind.anime;

  /// The extension an entry moved to by "Watching from" (kept with the entry's own url).
  static StringKey extensionKey(String url) => AniListTitle.watchExtensionKey(url);

  /// The Stremio add-ons (when one is on for anime), the anime CloudStream extensions (each searched by title), then
  /// the installed anime sources.
  static List<WatchChoice> choices(WidgetRef ref) => _choices(
        ref.watch(animeAddonsOnProvider).value ?? false,
        ref.read(watchExtensionsProvider),
        ref.read(animeSourcesProvider),
      );

  /// [choices] read once, outside a build (the player's "Watching from", iOS `playerSourceSwitch`).
  static List<WatchChoice> choicesNow(WidgetRef ref) => _choices(
        ref.read(animeAddonsOnProvider).value ?? false,
        ref.read(watchExtensionsProvider),
        ref.read(animeSourcesProvider),
      );

  static List<WatchChoice> _choices(bool addonsOn, List<WatchExtension> extensions, List<MatchableSource> sources) => [
        if (addonsOn)
          WatchChoice(
            key: WatchChoice.addons,
            name: currentL10n().mediaStremioAddons,
            kind: WatchSourceKind.stremio,
          ),
        for (final e in extensions)
          WatchChoice(
            key: WatchChoice.addon(e.key),
            name: e.name,
            kind: WatchSourceKind.cloudStream,
            iconUrl: WatchSourceInfo.icon([e.iconUrl]),
          ),
        for (final s in sources)
          WatchChoice(
            key: WatchChoice.source(s.id),
            name: s.name,
            kind: WatchSourceKind.forChoiceKey(WatchChoice.source(s.id), isLocalSource: s.isAniyomi),
            iconUrl: WatchSourceInfo.icon([s.iconUrl]),
          ),
      ];

  /// Every source a stream's label can belong to, for "Playing from" (iOS `MediaSourceSwitcher.infos`).
  static List<WatchSourceInfo> infos(WidgetRef ref) => [
        ...ref.read(watchAddonInfosProvider),
        for (final s in ref.read(installedMediaSourcesProvider).value ?? const <InstalledMediaSource>[])
          WatchSourceInfo(
            name: s.entry.name,
            kind: s.description.format == 'aniyomi' ? WatchSourceKind.aniyomi : WatchSourceKind.extensionSource,
            iconUrl: WatchSourceInfo.icon([s.entry.iconUrl?.toString()]),
          ),
      ];

  /// The current choice; null for an AniList-backed title that lists every source and add-on ("All sources").
  static String? current(int sourceId, String url, {required bool addonsOnly, String? extension}) {
    if (sourceId == stremioSourceId) return extension == null || extension.isEmpty ? null : WatchChoice.addon(extension);
    if (AniListTitle.isAniList(sourceId)) return addonsOnly ? WatchChoice.addons : null;
    return WatchChoice.source(sourceId);
  }

  /// [current] with the title's stored "add-ons only" choice and extension.
  static String? currentFor(WidgetRef ref, int sourceId, String url) {
    final store = ref.read(settingsStoreProvider).value;
    return current(
      sourceId,
      url,
      addonsOnly: store?.get(AniListTitle.addonsOnlyKey(url)) ?? false,
      extension: store?.get(extensionKey(url)),
    );
  }

  static String name(String? key, List<WatchChoice> choices) =>
      choices.where((c) => c.key == key).firstOrNull?.name ?? allSources;

  static WatchSourceKind? kind(String? key, List<WatchChoice> choices) =>
      choices.where((c) => c.key == key).firstOrNull?.kind;

  /// The AniList entry the match goes by: the linked one, else the confident result of a title search.
  static Future<CatalogMedia?> _entry(WidgetRef ref, int? anilistId, String title) async {
    final client = ref.read(aniListClientProvider);
    try {
      if (anilistId != null) return await client.media(anilistId).timeout(const Duration(seconds: 8));
      final text = TitleSimilarity.searchableMainTitle(title);
      if (text.isEmpty) return null;
      final found = await client.search(text).timeout(const Duration(seconds: 8));
      final best = rankAniListMatches(found, [title]).firstOrNull;
      return best != null && best.score >= AnimeMatch.accept ? best.media : null;
    } on Object {
      return null;
    }
  }

  /// The titles and year an extension is searched by: the entry's own title, then AniList's (iOS
  /// `matchOnExtension`).
  static Future<({List<String> titles, int? year})> searchBasis(WidgetRef ref, MediaRecord media) async {
    final id = media.id;
    final ids = id == null ? const <String, String>{} : ref.read(mediaRepositoryProvider).externalIds(id);
    final catalog = await _entry(ref, int.tryParse(ids[MediaExternalProvider.anilist] ?? ''), media.title);
    return (
      titles: [media.title, ...?catalog?.titles.where((t) => t != media.title)],
      year: catalog?.startYear ?? media.year,
    );
  }

  /// Whether an installed source has episode [number] of [media] (the watch sheet's status): matched through AniList
  /// like a switch, without moving the title. Null for a choice that can't be checked without searching it (a
  /// CloudStream extension, the add-ons).
  static Future<SourceStatus?> statusOf(WidgetRef ref, WatchChoice choice, {required MediaRecord media, required double number}) async {
    final target = WatchChoice.sourceIdOf(choice.key);
    if (target == null) return null;
    try {
      final id = media.id;
      final ids = id == null ? const <String, String>{} : ref.read(mediaRepositoryProvider).externalIds(id);
      final anilist = int.tryParse(ids[MediaExternalProvider.anilist] ?? '');
      final mal = int.tryParse(ids[MediaExternalProvider.mal] ?? '');
      final catalog = await _entry(ref, anilist, media.title);
      final wanted = catalog ?? CatalogMedia(id: 0, idMal: mal, romaji: media.title);
      final match = await ref.read(catalogMatcherProvider).matchOn(wanted, target);
      if (match == null) return const SourceMissing();
      final (_, episodes) = await _fetch(ref, target, match.url);
      return episodes.any((e) => e.number == number) ? const SourceFound(servers: null) : const SourceMissing();
    } on Object {
      return null;
    }
  }

  /// Moves [media] to [choice]'s source and returns where it lives now. The Stremio add-ons move it to its AniList
  /// page (`anime/<id>`) with "add-ons only" stored for it, as the add-ons go by its Kitsu id; a CloudStream extension
  /// moves it to the extension's own entry (a Stremio entry), searched by the anime's titles.
  /// Throws [WatchSourceNotFound] when that source doesn't have the title (or the add-ons can't map it) and
  /// [WatchSourceFailed] when writing the switch failed; the title is still on its old source then.
  static Future<MediaTarget> switchTo(
    WidgetRef ref,
    WatchChoice choice, {
    required MediaRecord media,
    required String currentName,
  }) async {
    try {
      return await _move(ref, choice, media: media, currentName: currentName);
    } on WatchSourceNotFound {
      rethrow;
    } on Object catch (error) {
      // The move is one transaction: the title is still on its old source.
      throw WatchSourceFailed(tried: choice.name, current: currentName, reason: '$error');
    }
  }

  static Future<MediaTarget> _move(
    WidgetRef ref,
    WatchChoice choice, {
    required MediaRecord media,
    required String currentName,
  }) async {
    final notFound = WatchSourceNotFound(tried: choice.name, current: currentName);
    final mediaId = media.id;
    if (mediaId == null) throw notFound;
    final repo = ref.read(mediaRepositoryProvider);
    final ids = repo.externalIds(mediaId);
    final anilist = int.tryParse(ids[MediaExternalProvider.anilist] ?? '');
    final mal = int.tryParse(ids[MediaExternalProvider.mal] ?? '');
    final extensionKey = WatchChoice.addonKeyOf(choice.key);
    if (extensionKey != null) {
      return _moveToExtension(ref, extensionKey, media: media, anilist: anilist, mal: mal, notFound: notFound);
    }
    final int sourceId;
    final String url;
    if (choice.key == WatchChoice.addons) {
      final kitsu = ref.read(kitsuLookupProvider);
      if (anilist == null || kitsu == null || !await kitsu(anilist, mal)) throw notFound;
      sourceId = AniListTitle.sourceId;
      url = AniListTitle.url(anilist);
    } else {
      final target = WatchChoice.sourceIdOf(choice.key);
      if (target == null) throw notFound;
      final catalog = await _entry(ref, anilist, media.title);
      final wanted = catalog ?? CatalogMedia(id: 0, idMal: mal, romaji: media.title);
      final match = await ref.read(catalogMatcherProvider).matchOn(wanted, target);
      if (match == null) throw notFound;
      sourceId = target;
      url = match.url;
    }
    final store = ref.read(settingsStoreProvider).value;
    await store?.set(AniListTitle.addonsOnlyKey(url), choice.key == WatchChoice.addons);
    final moved = MediaTarget(sourceId: sourceId, url: url, title: media.title, coverUrl: media.thumbnailUrl);
    if (sourceId == media.sourceId && url == media.url) return moved;
    final (detail, episodes) = await _fetch(ref, sourceId, url);
    if (episodes.isEmpty) throw notFound;
    repo.moveMedia(mediaId, sourceId: sourceId, url: url, incoming: MediaStore.records(episodes, mediaId));
    repo.setExternalIds(mediaId, {
      if (detail?.anilistId != null) MediaExternalProvider.anilist: '${detail!.anilistId}',
      if (detail?.malId != null) MediaExternalProvider.mal: '${detail!.malId}',
    });
    return moved;
  }

  /// Searches the CloudStream extension by the anime's titles, takes the strict match (`CloudStreamAnimeMatch`) and
  /// moves the entry to it as a Stremio entry: the same page and streams as when the anime is opened from Movies & TV,
  /// with progress kept per episode number.
  static Future<MediaTarget> _moveToExtension(
    WidgetRef ref,
    String addonKey, {
    required MediaRecord media,
    required int? anilist,
    required int? mal,
    required WatchSourceNotFound notFound,
  }) async {
    final move = ref.read(extensionSwitchProvider);
    if (move == null) throw notFound;
    final catalog = await _entry(ref, anilist, media.title);
    final titles = [media.title, ...?catalog?.titles.where((t) => t != media.title)];
    final moved = await move(addonKey: addonKey, media: media, titles: titles, year: catalog?.startYear ?? media.year);
    if (moved == null) throw notFound;
    await ref.read(settingsStoreProvider).value?.set(AniListTitle.addonsOnlyKey(moved.url), false);
    return moved;
  }

  static Future<(MediaDetail?, List<MediaEpisode>)> _fetch(WidgetRef ref, int sourceId, String url) async {
    if (AniListTitle.isAniList(sourceId)) {
      final id = AniListTitle.idOf(url);
      final entry = id == null ? null : await ref.read(aniListClientProvider).media(id);
      if (entry == null) return (null, const <MediaEpisode>[]);
      final extras = await AniZipClient.episodes(ref.read(showHttpProvider), anilistId: entry.id);
      final english = ref.read(settingsStoreProvider).value?.get(AppSettingKeys.englishTitles) ?? false;
      final detail = AniListTitle.detail(entry, extras: extras, english: english);
      return (detail, detail.episodes);
    }
    final source = ref.read(animeSourcesProvider).where((s) => s.id == sourceId).firstOrNull;
    if (source == null) return (null, const <MediaEpisode>[]);
    return MediaStore.fetch(source.host, url);
  }
}

/// "Watching from (icon) TestMedia (kind) ⌄" above Play (iOS `WatchingFromMenu`): the sources with their icons and kind
/// badges, the current one checked; a spinner while it switches.
class WatchingFromMenu extends StatelessWidget {
  const WatchingFromMenu({
    super.key,
    required this.choices,
    required this.current,
    required this.switching,
    required this.onPick,
  });

  final List<WatchChoice> choices;
  final String? current;
  final bool switching;
  final ValueChanged<WatchChoice> onPick;

  @override
  Widget build(BuildContext context) {
    final name = MediaSourceSwitcher.name(current, choices);
    final kind = MediaSourceSwitcher.kind(current, choices);
    final iconUrl = choices.where((c) => c.key == current).firstOrNull?.iconUrl;
    final label = CupertinoColors.label.resolveFrom(context);
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    return DecoratedBox(
      decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 4))]),
      child: YorinMenuButton(
        enabled: !switching,
        semanticLabel: context.l10n.mediaWatchingFrom(WatchSourceKind.spoken(name: name, kind: kind)),
        entries: () => [
          for (final choice in choices)
            YorinMenuAction(
              label: choice.kind == null ? choice.name : '${choice.name} · ${choice.kind!.label}',
              icon: watchSourceKindIcon(choice.kind),
              selected: choice.key == current,
              onTap: () {
                if (choice.key != current) onPick(choice);
              },
            ),
        ],
        // A neutral fill with primary text (readable in light, dark and every palette), as iOS.
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
            shape: StadiumBorder(side: BorderSide(color: label.withValues(alpha: 0.12), width: 0.5)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(
                context.l10n.mediaWatchingFromLabel,
                style: IosType.caption.copyWith(fontWeight: FontWeight.w500, color: secondary),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: current != null
                    ? SourceLabel(
                        name: name,
                        kind: kind,
                        iconUrl: iconUrl,
                        textStyle: IosType.subheadline.semibold.copyWith(color: label),
                      )
                    : Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.subheadline.semibold.copyWith(color: label),
                      ),
              ),
              const SizedBox(width: 8),
              if (switching)
                const CupertinoActivityIndicator(radius: 7)
              else
                Icon(CupertinoIcons.chevron_down, size: 11, weight: 700, color: secondary),
            ]),
          ),
        ),
      ),
    );
  }
}
