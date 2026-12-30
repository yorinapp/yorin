/// Phase 3 wiring: the provider overrides that connect the features to each other and to the device plugins. Each
/// feature kept a working default; this file is the one place that picks the real implementations (the integration
/// report lists what each line answers). Nothing here imports `lib/social/`.
library;

import '../features/cloudstream_companion/companion_overrides.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';

import '../data/account/folder/folder_sync_schedule.dart';
import '../data/backup/backup_providers.dart' show bingeQueueStoreProvider;
import '../data/db/media_records.dart' show MediaTrackRecord;
import '../data/downloads/download_automation.dart' show SeriesKey;
import '../features/account/continue_on/continue_on_opener.dart';
import '../features/account/sync/folder_sync_controller.dart';
import '../features/account/sync/sync_schedule.dart' show SyncFrequency;
import '../features/account/sync/sync_settings_page.dart';
import '../features/account/setup/setup_sync_sources_slot.dart' show setupSyncSourcesSlotOverride;
import '../features/details/details_hooks.dart' show detailsMarkedReadProvider;
import '../features/habits/personal_store.dart' show personalProvider;
import '../features/library/library_providers.dart'
    show libraryHiddenCategoriesProvider, libraryGroupsDecoratorProvider, librarySmartSortWriterProvider, librarySmartSortResetProvider;
import '../features/media_show/catalog/catalog_providers.dart' show aniListPlannerProvider;
import '../features/media_sources/anime_addon_play.dart';
import '../features/media_sources/play_stream_picker.dart';
import '../features/media_sources/stremio_play.dart';
import '../features/stremio/data/watch_extensions.dart' show watchExtensionOverrides;
import '../features/media_tracking/media_tracking_providers.dart' show animeTrackerServiceProvider;
import '../features/settings/app_icon.dart' show appIconPortProvider;
import '../features/settings/background_schedule.dart' show arenaRefreshHoursProvider;
import '../features/settings/browse_layout.dart' show browseMediaPinSourcesProvider, browseExtraEntriesProvider, BrowseSourceInfo;
import '../features/novels/books/books_modern_browse.dart' show booksPinSourcesProvider;
import '../features/settings/smart_categories.dart';
import '../features/tracking/track_status_summary.dart';
import '../player/player_model.dart' show StreamMemory;
import '../player/player_native_ports.dart';
import '../player/player_settings.dart' show playerSettingsProvider;
import 'services/app_icon_channel.dart';
import 'services/app_tv_transfer_source.dart';

import '../data/backup/backup_export.dart' show stremioSourceId;
import '../data/db/providers.dart' show chapterRepositoryProvider, mediaRepositoryProvider, novelLibraryProvider;
import '../features/recents/library_update/update_notifications.dart' show updateNotifierProvider;
import '../sources/manga_source.dart' show sourceByIdProvider;
import '../features/recents/media_update_service.dart' show mediaUpdateServiceProvider;
import '../data/settings/setting_keys.dart' show BoolKey;
import '../data/settings/setting_value.dart' show SettingKind;
import '../data/settings/settings_providers.dart' show boolSettingProvider;
import '../data/db/records.dart';
import '../data/db/repositories/chapter_repository.dart';
import '../data/db/repositories/manga_repository.dart';
import '../data/downloads/download_network.dart';
import '../data/downloads/download_providers.dart';
import '../data/downloads/media_download_models.dart';
import '../data/tracking/clients/anilist.dart';
import '../data/tracking/tracker_id.dart';
import '../data/tracking/tracker_models.dart' show TrackSyncResult, TrackerErrorKind, TrackerException;
import '../data/tracking/tracking_manager.dart';
import '../features/account/account_platform.dart';
import '../features/account/account_providers.dart';
import '../features/account/friends/account_friends_screen.dart';
import '../features/backup/backup_files.dart';
import '../features/browse/browse_mode_content.dart';
import '../features/browse/media_browse_sources.dart';
import '../features/browse/media_source_settings_page.dart';
import '../features/details/download_source_memory.dart';
import '../features/downloads/downloads_screen.dart' show DownloadsScreen;
import '../features/library/upcoming/upcoming_screen.dart' show openUpcoming;
import '../features/details/details_database.dart' show appDatabaseProvider;
import '../features/habits/binge_queue_screen.dart' show QueueNextOffer;
import '../features/habits/habit_open.dart' show openChapter;
import '../features/habits/habit_plan.dart' show afterFinishing;
import '../features/habits/reading_habits_settings.dart';
import '../features/habits/reading_lock.dart' show ReadingLockGate;
import '../features/habits/reading_time_scope.dart';
import '../features/habits/today_views.dart' show HabitsHeader, PlanNudgeCard, RecapReadyCard;
import '../features/habits/habits_navigation.dart' show openStats, openRecaps, openReadingDay;
import '../features/recents/recents_hooks.dart';
import '../features/account/continue_on/continue_on_widgets.dart' show ContinueOnSection, continueOnOpenerProvider;
import '../data/downloads/chapter_download_manager.dart';
import '../data/db/library_logic.dart' show LibraryLogic;
import '../features/account/friends/recommend_sheet.dart' show FromFriendsRow;
import '../features/account/account_controller.dart' show accountControllerProvider;
import 'social_features.dart';
import '../features/habits/recap_share.dart';
import '../features/habits/stats_screen.dart';
import '../features/library/library_hooks.dart';
import '../features/library/library_modes.dart';
import '../features/media_providers/nuvio_plugins.dart' show ExternalIdStore;
import '../features/media_providers/plugin_link_handler.dart';
import '../features/media_providers/providers.dart' show externalIdStoreProvider, tmdbFindProvider;
import '../features/media_show/show/tmdb_client.dart' show tmdbClientProvider;
import '../features/media_show/detail/episodes_tab.dart';
import '../features/media_show/detail/media_playback.dart';
import '../features/media_show/detail/anilist_title.dart' show AniListTitle, aniListStreamsProvider;
import '../features/media_show/detail/media_source_switcher.dart' show animeAddonsOnProvider, kitsuLookupProvider;
import '../features/media_tracking/ani_zip.dart' show aniZipClientProvider;
import '../features/stremio/data/kitsu_mapping_client.dart' show kitsuMappingClientProvider;
import '../features/media_show/discover/schedule_model.dart';
import '../features/media_library/media_library.dart';
import '../features/media_show/detail/media_detail_screen.dart' show pushTitle;
import '../features/media_show/media_show_routes.dart' show animeBrowseContent;
import '../features/media_tracking/media_track_rules.dart' as media show AniListScoreFormat;
import '../features/media_tracking/media_tracking_settings.dart';
import '../features/media_tracking/tracker_logins.dart';
import '../features/media_tracking/tracker_models.dart' as media;
import '../features/notifications/notification_backend.dart';
import '../features/notifications/notification_providers.dart';
import '../features/notifications/plugins/local_notifications_backend.dart';
import '../features/notifications/plugins/workmanager_scheduler.dart';
import '../features/reader/reader_hooks.dart';
import '../features/novels/books/book_browse_sections.dart';
import '../features/novels/books/book_importer.dart';
import '../features/novels/books/book_servers.dart' show bookServerStoreProvider;
import '../features/novels/books/books_platform.dart';
import '../features/novels/browse/novel_browse_tab.dart';
import '../features/novels/library/novel_library_screen.dart';
import '../features/novels/novel_hooks.dart';
import 'services/plugins/novel_browser_hosts_gateway.dart';
import '../sources/novel/novel_providers.dart' show novelBrowserHostsStoreProvider;
import '../features/novels/novels_routes.dart' show NovelRoutes, pushNovelPage;
import '../features/novels/reader/flutter_tts_engine.dart';
import '../features/novels/reader/novel_reader_host.dart';
import '../features/novels/reader/novel_speaker.dart';
import '../features/recents/library_update/library_updater.dart';
import '../features/recents/library_update/update_scheduling.dart';
import '../features/servers/servers.dart';
import '../features/servers/yorin_server_addons.dart' show yorinServerAddonOverrides;
import '../features/settings/settings_destinations.dart';
import '../features/settings/watching_settings_screen.dart';
import '../features/settings/widgets/settings_page.dart' show pushSettingsPage;
import '../features/tracking/tracking_settings_screen.dart';
import '../features/sources/repositories.dart';
import '../features/sources/sources_catalog.dart' show SourcesTab;
import '../features/sources/sources_settings_screen.dart';
import '../features/stremio/data/stremio_detail.dart';
import '../features/stremio/data/stremio_hub.dart';
import '../features/stremio/data/local_aniyomi_bridge.dart' show localAniyomiOverrides;
import '../features/browse/sources_screen.dart' show BrowseSourcesList;
import '../features/stremio/ui/addons_ui.dart';
import '../features/stremio/ui/stremio_browse_content.dart';
import '../features/stremio/ui/stremio_nav.dart';
import '../features/tracking/tracking_providers.dart';
import '../player/player_platform.dart';
import '../sources/media/media_models.dart' show MediaCallOptions;
import '../domain/media/sub_dub_choice.dart';
import '../sources/runtime/runtime_providers.dart';
import 'app_services.dart' show RuntimeCookieJar;
import 'router.dart';
import 'routes.dart';
import 'services/plugins/book_plugins.dart';
import 'services/plugins/device_plugins.dart';
import 'services/plugins/reader_plugins.dart';
import '../features/reader/reader_platform.dart' show readerPlatformProvider;
import '../design/widgets/yorin_page_route.dart';
import '../l10n/l10n.dart';

/// What start-up learned about the device for the overrides (package_info_plus, device_info_plus).
class DeviceIdentity {
  const DeviceIdentity({this.version, this.build, this.bundleId, this.deviceName});
  final String? version;
  final int? build;
  final String? bundleId;
  final String? deviceName;
}

/// The shared network watcher (downloads, the library updater, the player).
final pluginNetworkProvider = Provider<PluginNetwork>((ref) {
  final network = PluginNetwork();
  ref.onDispose(network.dispose);
  return network;
});

List<Override> featureOverrides({required bool television, DeviceIdentity identity = const DeviceIdentity()}) => [
  // Aniyomi extensions on this device as add-ons (native LocalAniyomiBridge).
  ...localAniyomiOverrides,
  // Notifications and background work (P2b).
  ...notificationOverrides(LocalNotificationsBackend()),
  libraryUpdateSchedulerProvider.overrideWithValue(WorkmanagerLibraryUpdateScheduler()),
  networkGateProvider.overrideWith((ref) => ref.watch(pluginNetworkProvider)),
  // Sources › Yorin account and Browse's "Copy from your other devices" card (iOS `SetupSyncSourcesSlot`).
  setupSyncSourcesSlotOverride,
  // A Yorin server's CloudStream extensions become managed Stremio add-ons (iOS `YorinServerHub.syncAddons`).
  ...yorinServerAddonOverrides,
  // The CloudStream add-on on Android (docs/cloudstream-companion.md).
  ...cloudStreamCompanionOverrides(),
  downloadNetworkProvider.overrideWith((ref) => ref.watch(pluginNetworkProvider)),
  episodeReminderSchedulerProvider.overrideWith((ref) => _BackendReminders(ref.watch(notificationBackendProvider))),

  // Downloads (P8) and tracking (P9, P10).
  ...downloadsOverrides(),
  // "Remove after marking as read" from the title page.
  detailsMarkedReadProvider.overrideWith(
    (ref) => (chapters, manga) =>
        unawaited(ref.read(downloadAutomationProvider).markedRead(chapters, manga: manga).catchError((Object _) {})),
  ),
  // Up next (the personal Binge queue) for the queue downloads, and its backup field (`queue`).
  upNextSeriesProvider.overrideWith(
    (ref) => () async => [
      for (final key in ref.read(personalProvider).queue)
        if ((key.source, key.url) case (final int source, final String url)) SeriesKey(source: source, url: url),
    ],
  ),
  bingeQueueStoreProvider.overrideWith((ref) => ref.watch(personalProvider.notifier)),
  // The stream a title last played on, tried first by its downloads (the player's StreamMemory).
  mediaRememberedLabelProvider.overrideWith((ref) {
    final settings = ref.watch(playerSettingsProvider);
    return (mediaId) => StreamMemory(read: () => settings.streamMemoryRaw, write: (_) {}).label(mediaId);
  }),
  // "Plan to watch" for a Discover title no source has: AniList's Planning list when logged in.
  aniListPlannerProvider.overrideWith((ref) => (catalog) => _planOnAniList(ref, catalog.id, catalog.title)),
  ...trackingProviderOverrides(),
  trackerLoginsProvider.overrideWith(TrackingManagerLogins.new),
  // One Tracking page for manga, books and Movies & TV (P9's, with P10's sections), as iOS.
  mediaTrackingSettingsLauncherProvider.overrideWithValue(
    (context) => pushSettingsPage(context, context.l10n.coreTrackingTitle, const TrackingSettingsScreen()),
  ),

  // The Library tab: the updater, the downloads button, auto-download of new chapters, the other modes' bodies.
  libraryHooksProvider.overrideWith(_libraryHooks),
  libraryUpdateProgressProvider.overrideWith(_libraryUpdateProgress),
  libraryUpdateAutoDownloadProvider.overrideWith(
    (ref) => (MangaRecord manga, List<ChapterRecord> unread, List<int> categoryIds) async {
      final automation = ref.read(downloadAutomationProvider);
      await automation.downloadNewChapters(manga, unread, allowed: await automation.newChaptersAllowed());
    },
  ),
  // Movies & TV and Anime: the media library (categories, filters, sort, selection) with the servers strip on top.
  libraryModeSliversProvider.overrideWithValue({
    LibraryMode.novels: novelLibrarySlivers,
    LibraryMode.anime: mediaLibrarySliversFor(LibraryMode.anime, header: const [LibraryServersStrip()]),
    LibraryMode.moviesTV: mediaLibrarySliversFor(LibraryMode.moviesTV, header: const [LibraryServersStrip()]),
  }),
  // iOS `.refreshable`: Anime and Movies & TV run the media update, Books reloads.
  libraryModeRefreshProvider.overrideWithValue({
    LibraryMode.anime: (ref) => ref.read(mediaUpdateServiceProvider).refresh(),
    LibraryMode.moviesTV: (ref) => ref.read(mediaUpdateServiceProvider).refresh(),
    LibraryMode.novels: (ref) async => ref.invalidate(novelLibraryProvider),
  }),
  // Books refreshes only once loaded and not empty (iOS: no `.refreshable` on the skeleton or "No novels yet").
  libraryModeCanRefreshProvider.overrideWithValue({
    LibraryMode.novels: (ref) => ref.watch(novelLibraryProvider).value?.isNotEmpty ?? false,
  }),
  // A media category header's "Update category": refreshes that category's titles.
  mediaCategoryUpdateProvider.overrideWithValue((ref, ids) => ref.read(mediaUpdateServiceProvider).refresh(only: ids).ignore()),
  libraryModeBottomProvider.overrideWithValue({LibraryMode.novels: (_) => const NovelLibraryUpdateStatus()}),
  libraryModeActionsProvider.overrideWithValue({
    LibraryMode.novels: novelLibraryActions,
    LibraryMode.anime: mediaLibraryActionsFor(LibraryMode.anime),
    LibraryMode.moviesTV: mediaLibraryActionsFor(LibraryMode.moviesTV),
  }),
  mediaLibraryBrowseActionProvider.overrideWithValue((context) => GoRouter.of(context).go(Routes.browse)),
  // Smart categories after the stored ones (Default hidden when they cover it), and "Show in library".
  libraryHiddenCategoriesProvider.overrideWith((ref) => ref.watch(hiddenCategoryIdsProvider)),
  // Smart categories from the filtered, searched series, sorted and hidden with the others (iOS `LibraryModel`).
  libraryGroupsDecoratorProvider.overrideWithValue(decorateLibraryGroups),
  librarySmartSortWriterProvider.overrideWith(
    (ref) => (groupId, code) => ref.read(smartCategoryStoreProvider.notifier).setSort(code, groupId: groupId).ignore(),
  ),
  librarySmartSortResetProvider.overrideWith((ref) => () => ref.read(smartCategoryStoreProvider.notifier).clearSorts().ignore()),
  // Tracker statuses for the smart categories and the updater, and "Refresh on library update".
  ...trackStatusOverrides(),
  // Movies & TV pins in Customize Browse: every add-on (iOS `app.media.stremio.addons`, Cinemeta and OpenSubtitles
  // included). Reading them starts the hub, as iOS `app.media.start()` does from Browse, so the list is never empty
  // just because the Sources segment was not opened first.
  browseMediaPinSourcesProvider(LibraryMode.moviesTV).overrideWith((ref) {
    Future.microtask(() => ref.read(stremioHubProvider.notifier).start());
    return [
      for (final a in ref.watch(stremioHubProvider).addons)
        BrowseSourceInfo(
          id: a.key,
          name: a.name,
          // iOS `ModernMediaSources.tile(_:pinned:icon:)`: a CloudStream add-on shows its repository's icon.
          iconUrl: ref.watch(stremioAddonIconProvider(a.key)) ?? a.manifest.logo,
          // iOS `ModernMediaSources.tile(_ addon:)`.
          subtitle: a.ref.needsSetup
              ? currentL10n().coreAddonNeedsSetup
              : (a.ref.enabled ? a.servesLine : currentL10n().commonOff),
        ),
    ];
  }),

  // Modern Browse's add-on catalog shelves (Movies & TV), in Customize.
  browseExtraEntriesProvider(LibraryMode.moviesTV).overrideWith((ref) {
    Future.microtask(() => ref.read(stremioHubProvider.notifier).start());
    return stremioBrowseEntries(ref.watch(stremioHubProvider).refs);
  }),
  // Books has no extra sections in Customize (iOS `BrowseSectionCatalog` for `.novels`: the fixed ones only).
  browseMediaPinSourcesProvider(LibraryMode.novels).overrideWith((ref) => ref.watch(booksPinSourcesProvider)),

  // Browse and Sources: each mode's Discover and source lists, the link handlers and the per-type extras.
  browseModeContentProvider.overrideWithValue({
    // iOS `BrowseSourcesView`: the mode's installed sources, then the servers and shared folders there are, then
    // the add-ons (Anime: those that take anime ids).
    LibraryMode.anime: animeBrowseContent(
      sources: (context) => _mediaSourcesList(LibraryMode.anime, const [
        MediaBrowseSourcesSections(mode: LibraryMode.anime),
        MediaServersBrowseSection(),
        MediaSharesBrowseSection(),
        StremioBrowseAddonsSection(animeOnly: true),
      ]),
    ),
    LibraryMode.moviesTV: stremioBrowseContent().withSources(
      (context) => _mediaSourcesList(LibraryMode.moviesTV, const [
        MediaBrowseSourcesSections(mode: LibraryMode.moviesTV),
        MediaServersBrowseSection(),
        MediaSharesBrowseSection(),
        StremioBrowseAddonsSection(),
      ]),
    ),
    LibraryMode.novels: booksBrowseContent(),
  }),
  // Stremio add-ons, plugin repositories and servers are listed in the type's card (ADD-ONS, SERVERS, CATALOGS), as
  // on iOS; Books has no extra "Book sources" row there (iOS `SettingsSourcesPage.section`).
  // Settings › Sources › SERVERS (CATALOGS in Books), inside each type's card (iOS `SourcesPageModel.serverItems`).
  sourcesServerItemsProvider.overrideWith((ref) => [
        ...sourcesServerItems(ref),
        for (final server in ref.watch(bookServerStoreProvider).servers)
          SourcesServerItem(
            id: 'book:${server.sourceId}',
            tabs: const {SourcesTab.novels},
            name: server.name,
            tag: 'OPDS',
            detail: currentL10n().coreBookServerDetail(server.preset.title),
            open: (context) => pushNovelPage(context, NovelRoutes.bookServer(server.sourceId)),
            // iOS `ServerRemovalTarget(.book(id))`: long-press Remove server.
            remove: (context, ref) => showServerRowMenu(
              context,
              ref,
              ServerRemovalTarget(kind: ServerRemovalKind.book, id: server.sourceId, name: server.name),
            ),
          ),
      ]),
  sourceLinkHandlersProvider.overrideWith(
    (ref) => [
      ref.watch(stremioLinkHandlerProvider),
      ref.watch(pluginLinkHandlerProvider),
      ref.watch(novelRepoLinkHandlerProvider),
    ],
  ),

  // Movies & TV and Anime pages (P14, P16).
  stremioOpenTitleProvider.overrideWith((ref) => (context, target) => pushTitle(context, target)),
  streamResolversProvider.overrideWith(
    (ref) => {
      stremioSourceId: (episodeUrl, kind) =>
          stremioEpisodeStreams(ref.read(stremioHubProvider.notifier), entryUrl: episodeUrl, episodeUrl: episodeUrl),
      // An AniList-backed anime: every installed source that matches it (iOS `AniListStreams`).
      AniListTitle.sourceId: (episodeUrl, kind) => ref.read(aniListStreamsProvider).streams(episodeUrl, kind),
    },
  ),
  // Play on a Movies & TV title: the live lookup Where to watch shares, add-ons then plugins, torrents as offers.
  playLookupResolversProvider.overrideWith(
    (ref) => {
      stremioSourceId: ({required media, required episodeUrl, required waitAll, required prefersRemembered}) =>
          stremioPlayStreams(
            ref,
            media: media,
            episodeUrl: episodeUrl,
            waitAll: waitAll,
            prefersRemembered: prefersRemembered,
          ),
    },
  ),
  // "Watching from: Stremio add-ons" (iOS `MediaSourceSwitcher`): offered while an add-on is on for anime, and only
  // for a title whose Kitsu id is known (Kitsu's mapping, else ani.zip's).
  animeAddonsOnProvider.overrideWith((ref) async {
    ref.watch(stremioHubProvider);
    final hub = ref.read(stremioHubProvider.notifier);
    await hub.start();
    return hub.animeRefs.isNotEmpty;
  }),
  ...watchExtensionOverrides,
  kitsuLookupProvider.overrideWith(
    (ref) => (anilist, mal) async {
      if (await ref.read(kitsuMappingClientProvider).entry(anilist: anilist, mal: mal) != null) return true;
      final zip = await (await ref.read(aniZipClientProvider.future)).mappings({'anilist': '$anilist'});
      return zip?.ids['kitsu'] != null;
    },
  ),
  rememberedAddonProvider.overrideWith(
    (ref) => (media) async => media.sourceId == stremioSourceId
        ? ref.read(stremioHubProvider.notifier).rememberedAddon(media.url)
        : null,
  ),
  animeAddonStreamsProvider.overrideWith(
    (ref) => ({required media, required episode, required movie}) =>
        animeAddonPlayStreams(ref, media: media, episode: episode, movie: movie),
  ),
  mediaStreamResolverProvider.overrideWith(
    (ref) => (MediaDownloadItem item) async {
      final custom = ref.read(streamResolversProvider)[item.sourceId];
      if (custom != null) return custom(item.episodeUrl, null);
      final host = await ref.read(mediaHostProvider(item.sourceId).future);
      if (host == null) return const [];
      return host.getVideoSources(
        SubDubChoice.episodeUrl(item.episodeUrl, null),
        options: item.category == null ? MediaCallOptions.none : MediaCallOptions(category: item.category),
      );
    },
  ),
  episodeDownloaderProvider.overrideWith(
    (ref) => (media, episode, {from}) async {
      final mediaId = media.id;
      final episodeId = episode.id;
      if (mediaId == null || episodeId == null) return;
      final center = await ref.read(mediaDownloadCenterProvider.future);
      center.download(
        MediaDownloadItem(
          episodeId: episodeId,
          mediaId: mediaId,
          sourceId: media.sourceId,
          mediaTitle: media.title,
          mediaKind: media.kind.code,
          episodeTitle: MediaPlayback.episodeNumberText(episode) + (episode.name.isEmpty ? '' : ' · ${episode.name}'),
          episodeNumber: episode.episodeNumber,
          season: episode.seasonNumber > 0 ? episode.seasonNumber.toInt() : null,
          episodeUrl: episode.url,
          artworkUrl: media.thumbnailUrl,
          queuedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        from: from,
      );
    },
  ),

  // Play's "Where to watch": P15's full picker (add-ons, plugins, the title's source), as iOS.
  playStreamPickerProvider.overrideWithValue(showPlayStreamPicker),

  // Plugins and torrents (P15): the title's external ids in the database, TMDB lookups with the build's token.
  externalIdStoreProvider.overrideWith((ref) => _DatabaseExternalIds(ref)),
  tmdbFindProvider.overrideWith(
    (ref) => ({required String imdbId, required bool isTv}) => ref.read(tmdbClientProvider).find(imdbId, isTv: isTv),
  ),

  // The manga library's overview rows and toolbar (P12 habits, P11 Friends recommendations, social's league and
  // cards), as iOS `LibraryView`.
  libraryTopRowsProvider.overrideWithValue(
    LibraryTopRows(
      fromFriends: (context, ref, mode) {
        ref.watch(accountControllerProvider);
        final media = ref.watch(modeProvider).flags.media;
        if (ref.read(accountControllerProvider.notifier).unseenInbox(mode.rawValue, mediaEnabled: media).isEmpty) return null;
        return FromFriendsRow(mode: mode.rawValue, mediaEnabled: media);
      },
      habits: (context, ref) => const HabitsHeader(padding: EdgeInsets.fromLTRB(16, 4, 16, 0)),
      league: (context, ref) {
        final social = ref.watch(socialFeaturesProvider);
        if (social == null || !social.isConfigured || !ref.watch(boolSettingProvider(_showsArena))) return null;
        return social.libraryLeagueCard();
      },
      cardsRow: (context, ref, {required narrowed}) => ref
          .watch(socialFeaturesProvider)
          ?.libraryCardsRow(enabled: ref.watch(boolSettingProvider(_showsCardsSection)), narrowed: narrowed),
    ),
  ),
  libraryBarButtonsProvider.overrideWith((ref) => (context, ref) {
    final social = ref.watch(socialFeaturesProvider);
    if (social == null || !social.isConfigured) return const [];
    return [social.libraryArenaButton(), social.libraryCardsButton()];
  }),

  // Recents (P4 downloads, P12 habits, P11 Continue on): download buttons, its links and the header cards.
  recentsDownloadsProvider.overrideWith((ref) {
    ref.watch(chapterDownloadQueueProvider);
    return _RecentsChapterDownloads(ref);
  }),
  recentsActionsProvider.overrideWith(
    (ref) => RecentsActions(
      // Inside the Recents tab, as iOS pushes `DownloadsView` there: the tab bar stays.
      openDownloads: (context) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const DownloadsScreen())),
      openStats: openStats,
      openRecaps: openRecaps,
      openToday: (context) => openReadingDay(context, DateTime.now()),
      habitsHeader: (context, showsToday) => HabitsHeader(
        showsPickUpAgain: true,
        showsToday: showsToday,
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      ),
      // iOS `LibraryUpdateMenu` always lists Upcoming.
      openUpcoming: openUpcoming,
      header: [
        (_) => const ContinueOnSection(),
      ],
      // iOS `RecentsView`: the recap-ready card comes after the reading stats card.
      afterStats: [
        (_) => const RecapReadyCard(),
      ],
    ),
  ),

  // The manga reader (P4 downloads, P9 tracking, P12 habits).
  readerHooksProvider.overrideWith(_readerHooks),

  // Novels and Books (P19a, P19b, P19c).
  novelPlatformProvider.overrideWith((ref) => ref.watch(booksNovelPlatformProvider)),
  // iOS `NovelBrowseView`: the Discover shelves, then Book servers; the Sources list's Catalogs.
  novelBrowseSectionsProvider.overrideWithValue(const [bookDiscoverSection, bookBrowseSection]),
  novelBrowseCatalogsProvider.overrideWithValue(bookCatalogsSection),
  novelHasBookServersProvider.overrideWith((ref) => ref.watch(bookHasServersProvider)),
  novelReaderHostProvider.overrideWith(AppNovelReaderHost.new),
  novelSpeechEngineProvider.overrideWith((ref) => FlutterTtsNovelEngine()),
  novelBrowserHostsProvider.overrideWith((ref) {
    final hosts = ref.watch(novelBrowserHostsStoreProvider).value;
    return hosts == null ? null : StoreNovelBrowserHostsGateway(hosts);
  }),
  novelClearCookiesProvider.overrideWith((ref) => (site) => _clearCookies(ref, site)),
  bookFilePickerProvider.overrideWithValue(const FilePickerBooks()),
  pdfProbeProvider.overrideWithValue(const PdfrxProbe()),
  // The title page's Contents for a PDF (iOS `NovelPDFOutline.entries(at:)`).
  bookPdfOutlineProvider.overrideWithValue(pdfrxOutlineEntries),

  // Files, sharing, QR codes (P6, P18, P20, P21).
  backupFilesPortProvider.overrideWithValue(const FilePickerBackupFiles()),
  imageSharerProvider.overrideWithValue(const SharePlusImageSharer()),
  // The reader's wake lock, brightness, page sharing and Save to Photos.
  readerPlatformProvider.overrideWithValue(const PluginReaderPlatform()),
  fileSharerProvider.overrideWithValue(shareFile),
  // Tracker logins in the in-app sign-in sheet on iOS, as the native app (AniList, MyAnimeList).
  if (!kIsWeb && Platform.isIOS)
    trackerWebAuthProvider.overrideWithValue((url, scheme) async {
      try {
        return await channelWebAuthenticate(url, scheme);
      } on WebAuthCancelled {
        return null;
      }
    }),
  qrCodeBuilderProvider.overrideWithValue(qrCode),
  if (!television) qrScannerBuilderProvider.overrideWithValue(qrScannerView),
  if (!television) qrScannerProvider.overrideWithValue(CameraQrScanner(rootNavigatorKey)),

  // The player's device ports (P13), with the Runner's Picture in Picture and background audio channels on phones
  // and tablets (not on desktop; no PiP on a TV).
  playerPlatformProvider.overrideWith(
    (ref) => PlayerPlatform.basic().copyWith(
      keepAwake: const WakelockKeepAwake(),
      levels: PluginLevelControls(),
      network: ref.watch(pluginNetworkProvider),
      files: const FilePickerSubtitles(),
      background: _mobile ? ChannelBackgroundPlayback() : null,
      pip: _mobile && !television ? ChannelPictureInPicture() : null,
    ),
  ),

  // Settings pages other features own (P21).
  settingsPagesProvider.overrideWithValue({
    ...defaultSettingsPages,
    SettingsDestination.habits: (_) => const ReadingHabitsSettingsScreen(),
    SettingsDestination.stats: (_) => const StatsScreen(),
    SettingsDestination.watching: (_) => const WatchingSettingsScreen(),
    SettingsDestination.friends: (_) => const AccountFriendsScreen(),
    SettingsDestination.sync: (_) => const SyncSettingsPage(),
    // iOS `SettingsSourcesPage(jump: .novels)`: the Sources page, at Books.
    SettingsDestination.bookSources: (_) => const SourcesSettingsScreen(jump: SourcesTab.novels),
  }),

  // Continue on: opens what another device was reading or watching.
  continueOnOpenerProvider.overrideWithValue(const DefaultContinueOnOpener()),

  // Servers (LAN): SMB shares in Dart, Yorin server discovery (Bonjour on Apple, mDNS elsewhere), Send to TV.
  smbBackendProvider.overrideWith((ref) {
    final backend = DartSmbBackend();
    ref.onDispose(backend.dispose);
    return backend;
  }),
  yorinDiscoveryProvider.overrideWithValue(platformYorinDiscovery()),
  if (!television)
    tvTransferSourceProvider.overrideWith(
      (ref) => AppTvTransferSource(ref, deviceName: identity.deviceName ?? currentL10n().coreThisDevice),
    ),

  // The background refresh's Friends interval, and the home screen icon.
  arenaRefreshHoursProvider.overrideWith((ref) => ref.watch(socialFeaturesProvider)?.backgroundRefreshHours()),
  folderSyncRefreshHoursProvider.overrideWith((ref) {
    final s = ref.watch(folderSyncControllerProvider);
    return folderSyncRefreshHours(configured: s.isConfigured, daily: s.frequency == SyncFrequency.daily);
  }),
  if (!television && _mobile) appIconPortProvider.overrideWithValue(const ChannelAppIconPort()),

  // A media source's settings page, and the source a title's downloads last came from.
  mediaSourceSettingsBuilderProvider.overrideWith(mediaSourceSettingsBuilder),
  mediaDownloadSourceLabelProvider.overrideWith(downloadSourceLabelReader),

  // This install's identity.
  if (identity.version != null) accountAppVersionProvider.overrideWithValue(identity.version!),
  if (identity.version != null) serverClientVersionProvider.overrideWithValue(identity.version!),
  if (identity.deviceName != null) systemDeviceNameProvider.overrideWithValue(identity.deviceName!),
  accountIsTvProvider.overrideWithValue(television),
];

/// iOS `LibraryHomeSettings` (the Friends build's switches in Settings > Library; this device only).
const _showsArena = BoolKey('library_show_arena', SettingKind.bool, true, synced: false);
const _showsCardsSection = BoolKey('library_show_cards_section', SettingKind.bool, true, synced: false);

bool get _mobile => !kIsWeb && (Platform.isIOS || Platform.isAndroid);

// MARK: AniList planning

/// Adds an AniList anime to the user's Planning list (iOS `CatalogPlanner`); false without an AniList login.
Future<bool> _planOnAniList(Ref ref, int aniListId, String title) async {
  try {
    final service = await ref.read(animeTrackerServiceProvider.future);
    if (!service.isLoggedIn(media.MediaTracker.aniList)) return false;
    if (await service.findEntry(aniListId, media.MediaTracker.aniList) != null) return true;
    await service.save(
      MediaTrackRecord(
        mediaId: 0,
        trackerId: media.MediaTracker.aniList.id,
        remoteId: aniListId,
        title: title,
        status: media.AnimeStatus.planToWatch.value,
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

// MARK: Browse helpers

/// A media kind's Browse › Sources (iOS `BrowseSourcesView`): Browse's list around the kind's own sections, which
/// waits for the add-ons and servers before showing the first-run card.
Widget _mediaSourcesList(LibraryMode mode, List<Widget> children) => _MediaSourcesList(mode: mode, children: children);

/// Starts the add-on hub when the list first builds (iOS `SourcesPageModel.load` awaits `stremio.start()`), so the
/// installed add-ons, and the seeded Cinemeta and OpenSubtitles on a fresh install, are listed after every launch.
class _MediaSourcesList extends ConsumerStatefulWidget {
  const _MediaSourcesList({required this.mode, required this.children});
  final LibraryMode mode;
  final List<Widget> children;

  @override
  ConsumerState<_MediaSourcesList> createState() => _MediaSourcesListState();
}

class _MediaSourcesListState extends ConsumerState<_MediaSourcesList> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(stremioHubProvider.notifier).start().ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final hub = ref.watch(stremioHubProvider);
    return BrowseSourcesList(
      mode: widget.mode,
      hasExtras: hub.addons.isNotEmpty ||
          ref.watch(jellyfinHubProvider).records.isNotEmpty ||
          ref.watch(shareHubProvider).records.isNotEmpty,
      extrasLoaded: hub.started,
      extrasMatch: () {
        final query = ref.watch(browseSourcesQueryProvider);
        if (query.isEmpty) return false;
        final listed = stremioBrowseListedAddons(ref, query: query, animeOnly: widget.mode == LibraryMode.anime);
        return listed.addons.isNotEmpty || listed.repos.isNotEmpty;
      }(),
      children: widget.children,
    );
  }
}

// MARK: Library

LibraryHooks _libraryHooks(Ref ref) {
  final updater = ref.watch(libraryUpdaterProvider);
  // iOS `LibraryUpdater.requestNotificationPermission()` before an update the user starts.
  Future<void> askToNotify() async {
    try {
      await ref.read(updateNotifierProvider).requestPermission();
    } catch (_) {}
  }

  return LibraryHooks(
    updateLibrary: () async {
      await askToNotify();
      updater.start().ignore();
    },
    // A cover's "Update" (iOS `LibraryView.updateManga`): the series' chapters fetched and synced.
    updateManga: (item) async {
      await askToNotify();
      final source = ref.read(sourceByIdProvider(item.manga.source));
      if (source == null) return;
      try {
        final chapters = await source.chapters(item.manga.sourceManga);
        if (chapters.isNotEmpty) ref.read(chapterRepositoryProvider).syncChapters(chapters, item.manga);
      } catch (_) {}
    },
    updateCategory: (categoryId) => updater.start(categoryId: categoryId).ignore(),
    cancelUpdate: updater.cancel,
    // Inside the Library tab, as iOS pushes `DownloadsView` there: the tab bar stays. Only while chapters are
    // queued (iOS shows the button while `app.downloads.queue` is not empty).
    openDownloads: ref.watch(chapterDownloadQueueProvider.select((q) => q.value?.isEmpty ?? true))
        ? null
        : () =>
            libraryNavigatorKey.currentState?.push(YorinPageRoute<void>(builder: (_) => const DownloadsScreen())),
  );
}

LibraryUpdateProgress? _libraryUpdateProgress(Ref ref) {
  final updater = ref.watch(libraryUpdaterProvider);
  void changed() => ref.invalidateSelf();
  updater.progress.addListener(changed);
  ref.onDispose(() => updater.progress.removeListener(changed));
  final p = updater.progress.value;
  return p == null ? null : LibraryUpdateProgress(done: p.done, total: p.total, current: p.current);
}

// MARK: Novels

/// iOS `NovelSourceSettings.clearCookies`: removes the site's and its subdomains' cookies from the sources' jar (the
/// WebView shares it through the hand-off).
Future<void> _clearCookies(Ref ref, String site) async {
  final host = Uri.tryParse(site)?.host ?? site;
  if (host.isEmpty) return;
  final jar = RuntimeCookieJar(() => ref.read(cookieStoreProvider.future));
  for (final cookie in await jar.all()) {
    final domain = cookie.domain.startsWith('.') ? cookie.domain.substring(1) : cookie.domain;
    if (domain == host || domain.endsWith('.$host') || host.endsWith('.$domain')) await jar.delete(cookie);
  }
}

// MARK: External ids

class _DatabaseExternalIds implements ExternalIdStore {
  _DatabaseExternalIds(this.ref);
  final Ref ref;

  @override
  Future<Map<String, String>> externalIds(int mediaId) async => ref.read(mediaRepositoryProvider).externalIds(mediaId);

  @override
  Future<void> setExternalIds(int mediaId, Map<String, String> ids) async =>
      ref.read(mediaRepositoryProvider).setExternalIds(mediaId, ids);
}

// MARK: Reminders

/// Discover's "Remind me" on the notification backend, asking for permission first (iOS `ScheduleModel`).
class _BackendReminders implements EpisodeReminderScheduler {
  _BackendReminders(this.backend);
  final NotificationBackend backend;

  static String _identifier(String id) => 'episode-reminder-$id';

  @override
  Future<bool> schedule({required String id, required String title, required String body, required DateTime at}) async {
    switch (await backend.permission()) {
      case NotificationPermission.denied:
        return false;
      case NotificationPermission.notDetermined:
        if (!await backend.requestPermission()) return false;
      case NotificationPermission.granted:
        break;
    }
    final earliest = DateTime.now().add(const Duration(seconds: 1));
    await backend.schedule(
      AppNotification(
        identifier: _identifier(id),
        title: title,
        body: body,
        channel: NotificationChannel.reminders,
        thread: 'episode-reminders',
        sound: true,
      ),
      at: at.isAfter(earliest) ? at : earliest,
    );
    return true;
  }

  @override
  Future<void> cancel(String id) => backend.cancel(_identifier(id));
}

// MARK: Tracker logins

/// The anime trackers' logins (AniList, MyAnimeList, Kitsu) for the Movies & TV and anime tracking, over the manga
/// tracking's sessions: one login per service, as on iOS. Trakt and Simkl are the media tracking's own.
class TrackingManagerLogins implements TrackerLogins {
  TrackingManagerLogins(this.ref);
  final Ref ref;

  static TrackerId? _id(media.MediaTracker tracker) => switch (tracker) {
        media.MediaTracker.aniList => TrackerId.aniList,
        media.MediaTracker.myAnimeList => TrackerId.myAnimeList,
        media.MediaTracker.kitsu => TrackerId.kitsu,
        _ => null,
      };

  /// Where the expired mark lives: the manga tracking's shared set (`tracker_expired_logins`), Trakt and Simkl too.
  static TrackerId? _expiryId(media.MediaTracker tracker) => switch (tracker) {
        media.MediaTracker.trakt => TrackerId.trakt,
        media.MediaTracker.simkl => TrackerId.simkl,
        _ => _id(tracker),
      };

  TrackingManager get _manager => ref.read(trackingManagerProvider.notifier);

  @override
  bool isLoggedIn(media.MediaTracker tracker) {
    final id = _id(tracker);
    return id != null && ref.read(trackingManagerProvider).isLoggedIn(id);
  }

  @override
  Future<String> accessToken(media.MediaTracker tracker, {bool forceRefresh = false}) async {
    final id = _id(tracker);
    if (id == null || !isLoggedIn(tracker)) throw const media.NotLoggedInError();
    try {
      return await _manager.client(id).accessToken(forceRefresh: forceRefresh);
    } on TrackerException catch (e) {
      if (e.kind == TrackerErrorKind.loginExpired) throw media.LoginExpiredError(tracker);
      if (e.kind == TrackerErrorKind.notLoggedIn) throw const media.NotLoggedInError();
      throw media.TrackerApiError(e.message);
    }
  }

  @override
  String? userId(media.MediaTracker tracker) {
    final id = _id(tracker);
    return id == null ? null : _manager.client(id).userId;
  }

  @override
  void markExpired(media.MediaTracker tracker) {
    final id = _id(tracker);
    if (id == null) {
      // Trakt and Simkl have already dropped their token; only the mark is left to keep.
      final tv = _expiryId(tracker);
      if (tv != null) _manager.expireLogin(tv);
      return;
    }
    try {
      _manager.client(id).expire();
    } catch (_) {}
  }

  @override
  bool isExpired(media.MediaTracker tracker) {
    final id = _expiryId(tracker);
    return id != null && ref.read(trackingManagerProvider).expired.contains(id);
  }

  @override
  void clearExpired(media.MediaTracker tracker) {
    final id = _expiryId(tracker);
    if (id != null) unawaited(_manager.clearExpiredLogin(id));
  }

  @override
  media.AniListScoreFormat get aniListScoreFormat {
    final client = _manager.client(TrackerId.aniList);
    final api = client is AniListClient ? client.scoreFormat.api : null;
    return media.AniListScoreFormat.fromApi(api);
  }
}

// MARK: Recents downloads

class _RecentsChapterDownloads implements RecentsDownloads {
  _RecentsChapterDownloads(this.ref);
  final Ref ref;

  ChapterDownloadManager get _manager => ref.read(chapterDownloadManagerProvider);

  @override
  bool supports(MangaRecord manga) => manga.source != LibraryLogic.localSourceId;

  @override
  DownloadIndicator indicator(ChapterRecord chapter) {
    final id = chapter.id;
    if (id == null) return const DownloadNone();
    final snapshot = _manager.snapshot;
    final item = snapshot.itemFor(id);
    if (item != null) {
      return switch (item.phase) {
        ChapterDownloadPhase.downloading => DownloadRunning(item.progress),
        ChapterDownloadPhase.failed => const DownloadFailed(),
        ChapterDownloadPhase.queued || ChapterDownloadPhase.paused => const DownloadQueued(),
      };
    }
    return snapshot.downloaded.contains(id) ? const DownloadDone() : const DownloadNone();
  }

  @override
  void toggle(ChapterRecord chapter, MangaRecord manga) {
    final gateway = ref.read(chapterDownloadsGatewayProvider);
    final name = downloadSourceName(ref, manga.source);
    switch (indicator(chapter)) {
      case DownloadDone():
        gateway.delete([chapter], manga, sourceName: name);
      case DownloadQueued() || DownloadRunning():
        gateway.cancel(chapter);
      case DownloadFailed():
        gateway.cancel(chapter);
        gateway.enqueue([chapter], manga, sourceName: name);
      case DownloadNone():
        gateway.enqueue([chapter], manga, sourceName: name);
    }
  }

  @override
  void scan(MangaRecord manga, List<ChapterRecord> chapters) =>
      unawaited(_manager.scan(chapters, manga, downloadSourceName(ref, manga.source)));
}

// MARK: Reader

/// The reader's hooks (iOS `ReaderModel`): downloaded pages first, download ahead, and on a finished chapter the
/// trackers, the reading goal's toast and delete-after-reading.
ReaderHooks _readerHooks(Ref ref) => ReaderHooks(
  localPages: (chapter, manga) => ref.read(localChapterPagesProvider).localPages(chapter, manga),
  isDownloaded: (chapter, manga) => ref.read(localChapterPagesProvider).isDownloaded(chapter, manga),
  chapterOpened: (chapter, manga) {
    // Called for every page shown: the series' chapters are read only when the chapter changed.
    unawaited(ref.read(downloadAutomationProvider).pageShown(
          chapter: chapter,
          manga: manga,
          chaptersOldestFirst: () => _oldestFirst(ref, manga.id!),
        ));
  },
  lastPageReached: (widgetRef, {required mangaId, required chapter, required track}) async {
    // iOS `saveProgress` at the last page: sync is told and delete after reading runs every time; the trackers once
    // per chapter while the reader is open (the reader asks again after a failure).
    ref.read(folderSyncControllerProvider.notifier).chapterFinished();
    final db = await ref.read(appDatabaseProvider.future);
    final manga = MangaRepository(db).byId(mangaId);
    if (manga != null) {
      final chapters = _oldestFirst(ref, mangaId);
      final stored = chapters.where((c) => c.url == chapter.url).firstOrNull;
      if (stored != null) {
        unawaited(ref.read(downloadAutomationProvider).chapterFinished(stored, manga: manga, chaptersOldestFirst: chapters));
      }
    }
    if (!track || !widgetRef.context.mounted) return const ReaderTrackOutcome();
    try {
      final results = await widgetRef.read(trackingManagerProvider.notifier).chapterRead(mangaId, chapter.chapterNumber);
      return ReaderTrackOutcome(
        message: TrackSyncResult.message(results),
        trackers: results.length,
        failures: results.where((r) => r.error != null).length,
      );
    } catch (_) {
      return const ReaderTrackOutcome(failures: 1);
    }
  },
  chapterFinished: (widgetRef, {required mangaId, required chapter, required wantsToast}) async {
    final db = await ref.read(appDatabaseProvider.future);
    final manga = MangaRepository(db).byId(mangaId);
    if (!widgetRef.context.mounted) return const ReaderFinish();
    // iOS: the plan's line only when nothing else is said.
    final habit = afterFinishing(widgetRef, manga: manga, wantsToast: wantsToast);
    final nudge = habit.nudge;
    return ReaderFinish(
      toast: habit.toast,
      nudge: nudge == null
          ? null
          : (context, dismiss, closeReader) => Consumer(
                builder: (context, ref, _) => PlanNudgeCard(
                  nudge: nudge,
                  onDismiss: dismiss,
                  onOpenNext: (next) {
                    // iOS dismisses the reader, then opens the next series' chapter; this context lives on while the
                    // reader's page animates away.
                    dismiss();
                    closeReader();
                    if (next.nextChapterId != null) openChapter(context, ref, next.manga, next.nextChapterId!);
                  },
                ),
              ),
    );
  },
  queueOffer: (context, manga) => QueueNextOffer(manga: manga),
  wrap: (context, reader, {required chapter, required close}) =>
      ReadingTimeScope(child: ReadingLockGate(chapter: chapter, onClose: close, child: reader)),
);

List<ChapterRecord> _oldestFirst(Ref ref, int mangaId) {
  final db = ref.read(appDatabaseProvider).value;
  if (db == null) return const [];
  return ChapterRepository(db).chaptersOf(mangaId).reversed.toList();
}
