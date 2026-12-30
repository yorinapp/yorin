import 'package:cupertino_ui/cupertino_ui.dart';
import '../../l10n/l10n.dart';

/// J2K's settings sections in the iOS order, titles, symbols and colours (`SettingsView.Section`).
enum SettingsSection {
  general(CupertinoIcons.gear_alt_fill, CupertinoColors.systemGrey),
  appearance(CupertinoIcons.paintbrush_fill, CupertinoColors.systemBlue),
  library(CupertinoIcons.rectangle_stack_fill, CupertinoColors.systemRed),
  reader(CupertinoIcons.book_fill, CupertinoColors.systemGreen),
  habits(CupertinoIcons.flame_fill, CupertinoColors.systemOrange),
  downloads(CupertinoIcons.arrow_down_circle_fill, CupertinoColors.systemTeal),
  browse(CupertinoIcons.compass_fill, CupertinoColors.systemCyan),
  tracking(CupertinoIcons.arrow_2_circlepath, CupertinoColors.systemOrange),
  discord(CupertinoIcons.bubble_left_bubble_right_fill, Color.fromRGBO(88, 101, 242, 1)),
  sync(CupertinoIcons.cloud_fill, CupertinoColors.systemBlue),
  backup(CupertinoIcons.archivebox_fill, CupertinoColors.systemPurple),
  security(CupertinoIcons.lock_fill, CupertinoColors.systemIndigo),
  advanced(CupertinoIcons.wrench_fill, Color(0xFF737373)),
  about(CupertinoIcons.info_circle_fill, CupertinoColors.systemGrey);

  const SettingsSection(this.icon, this.color);

  /// The section's title in [l10n]'s language.
  String titleIn(L10n l10n) => switch (this) {
        general => l10n.settingsSectionGeneral,
        appearance => l10n.settingsSectionAppearance,
        library => l10n.settingsSectionLibrary,
        reader => l10n.settingsSectionReader,
        habits => l10n.settingsSectionHabits,
        downloads => l10n.settingsSectionDownloads,
        browse => l10n.settingsSectionBrowse,
        tracking => l10n.settingsSectionTracking,
        discord => 'Discord',
        sync => l10n.settingsSectionSync,
        backup => l10n.backupTitle,
        security => l10n.settingsSectionSecurity,
        advanced => l10n.settingsSectionAdvanced,
        about => l10n.settingsSectionAbout,
      };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// What stands in for [symbol] where the host can't draw SF Symbols.
  final IconData icon;

  /// The iOS `SettingsView.Section.systemImage`.
  String get symbol => switch (this) {
        general => 'gearshape.fill',
        appearance => 'paintbrush.fill',
        library => 'books.vertical.fill',
        reader => 'book.fill',
        habits => 'flame.fill',
        downloads => 'arrow.down.circle.fill',
        browse => 'safari.fill',
        tracking => 'arrow.triangle.2.circlepath',
        discord => 'bubble.left.and.bubble.right.fill',
        sync => 'arrow.triangle.2.circlepath.icloud.fill',
        backup => 'externaldrive.fill',
        security => 'lock.fill',
        advanced => 'wrench.and.screwdriver.fill',
        about => 'info.circle.fill',
      };

  /// An iOS system colour (a `CupertinoDynamicColor`, resolved against the context) or a fixed one.
  final Color color;

  /// Settings inside this section, for J2K's settings search, in [l10n]'s language. Brand and service names
  /// (trackers, Face ID, Spotlight, Handoff, Rich Presence) stay as they are.
  List<String> searchTermsIn(L10n l10n) => switch (this) {
        general => [
            l10n.settingsGeneralStartingScreen, l10n.settingsGeneralDateFormat, l10n.settingsIncognitoMode, //
            l10n.settingsGeneralSearchTab, l10n.settingsGeneralHaptics, l10n.settingsGeneralPickUpAgain,
            l10n.settingsModesAnimeMoviesTv, l10n.settingsModesTitle,
          ],
        appearance => [
            l10n.settingsSearchTheme, l10n.settingsAppearanceLightTheme, l10n.settingsAppearanceDarkTheme, //
            l10n.settingsAppearancePureBlack, l10n.settingsSearchNightMode, l10n.settingsAppIcon,
            l10n.settingsTitlePagesTitle, l10n.settingsTitlePagesButtonBar, l10n.settingsTitlePagesShareButton,
            l10n.settingsTitlePagesOtherTitle, l10n.settingsTitlePagesOriginalTitle, l10n.settingsTitlePagesCustomizePage,
          ],
        library => [
            l10n.settingsLibraryLayout, l10n.settingsLibraryUnreadBadge, l10n.settingsSearchShowAllCategories, //
            l10n.settingsSearchNumberOfItems, l10n.settingsLibraryAutomaticUpdates, l10n.settingsLibraryOnlyOnWifi,
            l10n.settingsSearchSkipCompleted, l10n.settingsSearchSkipUnread, l10n.settingsSearchRefreshCovers,
            l10n.settingsLibraryCategoriesToUpdate, l10n.settingsSearchCompletedOnTracker, l10n.settingsWhatGetsUpdated,
            l10n.settingsCategories, l10n.settingsSmartCategories, l10n.settingsSearchHideDefault,
          ],
        reader => [
            l10n.settingsSearchReadingMode, l10n.settingsSearchBackground, l10n.settingsSearchPageNumber, //
            l10n.settingsSearchKeepScreenOn, l10n.settingsSearchPreload, l10n.settingsSearchTapZones,
            l10n.settingsSearchInvertTapping, l10n.settingsSearchSidePadding,
          ],
        habits => [
            l10n.settingsSearchDailyGoal, l10n.settingsSearchDailyReadingGoal, l10n.settingsSearchFromMyQueue, //
            l10n.settingsSearchChaptersADay, l10n.settingsSearchStreak, l10n.settingsSearchReadingLock,
            l10n.settingsSearchPin, l10n.settingsSearchForgotPin, l10n.settingsSearchStopWhenGoalMet,
            l10n.settingsSearchChapterCountInReader,
          ],
        downloads => [
            l10n.settingsSearchDownloadNewChapters, l10n.settingsSearchDownloadAhead, //
            l10n.settingsSearchAutoDownloadCategories, l10n.settingsSearchDeleteAfterReading,
            l10n.settingsSearchDeleteWhenMarkedRead, l10n.settingsSearchQueue,
          ],
        browse => [
            l10n.settingsBrowseStyle, l10n.settingsBrowseTraditional, l10n.settingsBrowseModern, //
            l10n.settingsCustomizeBrowse, l10n.settingsBrowseOnlyPinned, l10n.settingsBrowseHiddenSources,
            l10n.settingsBrowseGetMore, l10n.settingsBrowseEveryTypeTabs, l10n.settingsBrowseManageSources,
            l10n.settingsSearchExtensionRepos, l10n.settingsSearchLanguages,
          ],
        tracking => [
            'MyAnimeList', 'AniList', 'Kitsu', 'Shikimori', 'Bangumi', 'Komga', 'MangaUpdates', 'Kavita', 'Suwayomi', //
            'Hikka', 'MangaBaka', l10n.settingsSearchMoviesTv, 'Trakt', 'Simkl', l10n.settingsModesBooks, 'Hardcover',
            l10n.settingsSearchApiToken,
          ],
        discord => [
            l10n.settingsDiscordStatus, l10n.settingsDiscordShowOn, 'Rich Presence', l10n.settingsDiscordConnect, //
            l10n.settingsDiscordShowTitles, l10n.settingsDiscordShowCovers, l10n.settingsDiscordHideAdult,
            l10n.settingsDiscordAniListButton,
          ],
        sync => [
            l10n.settingsSearchSyncFolder,
            l10n.settingsSearchSyncNow,
            l10n.settingsSearchSyncAutomatically,
            l10n.settingsSearchDevices,
            'Spotlight',
            'Handoff',
          ],
        backup => [l10n.settingsSearchCreateBackup, l10n.settingsSearchRestoreBackup, l10n.backupAutomaticHeader],
        security => [
            l10n.settingsSecurityRequireUnlock,
            'Face ID',
            l10n.settingsSecurityLockWhenIdle,
            l10n.settingsSecurityHideAppContents,
            l10n.settingsIncognitoMode,
          ],
        advanced => [l10n.settingsAdvancedClearCoverCache, l10n.settingsAdvancedClearDatabase],
        about => [l10n.settingsSearchVersion, l10n.settingsAboutSourceCode, l10n.settingsSearchWelcomeScreens],
      };

  /// Sections in groups, as the iOS Settings app splits its list. About sits with Help at the end.
  static const groups = [
    [general, appearance],
    [library, reader, habits, downloads, browse],
    [tracking, discord, sync, backup],
    [security, advanced],
  ];

  /// [groups] as the list shows them: Discord only in a build that carries the Discord Social SDK
  /// (`Section.shownWhenAvailable`, `DiscordPresenceCenter.isAvailable`).
  static List<List<SettingsSection>> shownGroups({required bool discordAvailable}) => [
    for (final group in groups) [for (final section in group) if (section.isShown(discordAvailable: discordAvailable)) section],
  ];

  /// iOS `Section.shownWhenAvailable`: false only for Discord in a build without the Social SDK.
  bool isShown({required bool discordAvailable}) => this != discord || discordAvailable;
}

/// One settings-search hit: a setting's [term] and the [section] it opens.
typedef SettingsMatch = ({SettingsSection section, String term});

/// J2K's settings search: every setting whose name contains [query], case-insensitively, in section order. Discord's
/// settings are found only when [discordAvailable] (iOS searches `Section.allCases.flatMap(shownWhenAvailable)`).
/// Like iOS's `localizedCaseInsensitiveContains(query)`, the query is not trimmed: "Theme " finds only terms with
/// "theme " in them. (Page entries trim, as `PageEntry.matches` does.) The terms are in [l10n]'s language
/// ([currentL10n] by default).
List<SettingsMatch> searchSettings(String query, {bool discordAvailable = false, L10n? l10n}) {
  final needle = query.toLowerCase();
  if (needle.isEmpty) return const [];
  final strings = l10n ?? currentL10n();
  return [
    for (final section in SettingsSection.values)
      if (section.isShown(discordAvailable: discordAvailable))
        for (final term in section.searchTermsIn(strings))
          if (term.toLowerCase().contains(needle)) (section: section, term: term),
  ];
}

/// Settings pages that are not J2K sections, for the search (`SettingsView.Page` on iOS). Their pages are not
/// ported yet, so each opens a placeholder with [title].
enum SettingsPage {
  modes,
  watching,
  torrentStreaming,
  torbox;

  String titleIn(L10n l10n) => switch (this) {
        modes => l10n.settingsModesTitle,
        watching => l10n.settingsWatching,
        torrentStreaming => l10n.settingsTorrentStreaming,
        torbox => 'TorBox',
      };
}

/// A setting on one of the [SettingsPage]s, for the search (`SettingsView.PageSearchEntry`): what it is called,
/// the words that also find it, and where it is ("Watching").
class PageSearchEntry {
  const PageSearchEntry({
    required this.title,
    required this.location,
    required this.keywords,
    required this.page,
    required this.icon,
    required this.symbol,
    required this.color,
  });

  final String title;
  final String location;
  final List<String> keywords;
  final SettingsPage page;
  final IconData icon;

  /// The iOS `PageSearchEntry.systemImage`; [icon] stands in where the host can't draw it.
  final String symbol;
  final Color color;

  /// Whether the trimmed [query] is in the title or a keyword, case-insensitively.
  bool matches(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return false;
    return [title, ...keywords].any((word) => word.toLowerCase().contains(needle));
  }

  /// Search words (English, kept as they are so an English word finds the setting in any language).
  static const _torrent = ['torrent', 'torrents', 'P2P', 'peer-to-peer', 'BitTorrent', 'magnet', 'VPN', 'seeding'];

  /// [entries] in the device's language.
  static List<PageSearchEntry> get all => entries(currentL10n());

  /// The iOS `SettingsView.pageSearchEntries`, in their order, titled in [l10n]'s language.
  static List<PageSearchEntry> entries(L10n l10n) {
    final torrentLocation = '${l10n.settingsWatching} › ${l10n.settingsTorrentStreaming}';
    return [
    PageSearchEntry(
      title: l10n.settingsModesTitle,
      location: l10n.settingsTitle,
      keywords: ['Manga', 'Anime', 'Movies & TV', 'Books', 'Show', 'Hide', 'Turn off', 'mode switch'],
      page: SettingsPage.modes,
      icon: CupertinoIcons.square_grid_2x2_fill,
      symbol: 'square.grid.2x2.fill',
      color: CupertinoColors.systemPink,
    ),
    PageSearchEntry(
      title: l10n.settingsTorrentStreaming,
      location: l10n.settingsWatching,
      keywords: [..._torrent, 'Stremio', 'infoHash'],
      page: SettingsPage.torrentStreaming,
      icon: CupertinoIcons.antenna_radiowaves_left_right,
      symbol: 'point.3.connected.trianglepath.dotted',
      color: CupertinoColors.systemOrange,
    ),
    PageSearchEntry(
      title: l10n.settingsSearchOnlyWithVpn,
      location: torrentLocation,
      keywords: _torrent,
      page: SettingsPage.torrentStreaming,
      icon: CupertinoIcons.lock_shield_fill,
      symbol: 'lock.shield.fill',
      color: CupertinoColors.systemGreen,
    ),
    PageSearchEntry(
      title: l10n.settingsSearchTorrentUpload,
      location: torrentLocation,
      keywords: ['upload', 'seeding', 'share', 'P2P'],
      page: SettingsPage.torrentStreaming,
      icon: CupertinoIcons.arrow_up_circle_fill,
      symbol: 'arrow.up.circle.fill',
      color: CupertinoColors.systemBlue,
    ),
    PageSearchEntry(
      title: l10n.settingsSearchTorrentCache,
      location: torrentLocation,
      keywords: ['cache', 'clear', 'storage', 'magnet', 'P2P'],
      page: SettingsPage.torrentStreaming,
      icon: CupertinoIcons.tray_full_fill,
      symbol: 'internaldrive.fill',
      color: CupertinoColors.systemPurple,
    ),
    PageSearchEntry(
      title: 'TorBox',
      location: l10n.settingsWatching,
      keywords: ['debrid', 'API key', 'cached', 'torrent', 'Stremio'],
      page: SettingsPage.torbox,
      icon: CupertinoIcons.bolt_horizontal_circle_fill,
      symbol: 'bolt.horizontal.circle.fill',
      color: CupertinoColors.systemTeal,
    ),
    ];
  }
}

/// The page entries [query] finds, as iOS `SettingsView.pageMatches`, in [l10n]'s language ([currentL10n] by default).
List<PageSearchEntry> searchSettingsPages(String query, {L10n? l10n}) => [
  for (final entry in PageSearchEntry.entries(l10n ?? currentL10n()))
    if (entry.matches(query)) entry,
];
