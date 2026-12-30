import '../../features/habits/habit_settings.dart' show HabitKeys;
import '../../features/habits/personal_store.dart' show PersonalKeys;
import '../../features/reader/reader_settings.dart' show ReaderKeys;
import '../../features/recents/recents_options.dart' show RecentsOptionKeys;
import '../tracking/tracking_options.dart' show TrackingKeys;
import '../translation/translation_settings.dart' show TranslationKeys;
import 'setting_value.dart';

/// A typed setting: its J2K/iOS key name, the kind it is stored with, and its default.
///
/// [name] is the key iOS `AppPreferences.Keys` uses (J2K's `PreferenceKeys.kt`), so a value means the same in a
/// backup's `ShioriExtras.settings`, in sync and after the one-time import of the native apps' preferences.
/// [synced] marks the keys iOS `SyncedSettings` carries between devices and into backups; the rest belong to one
/// device (security, timestamps, category display).
class SettingKey<T extends Object> {
  const SettingKey(this.name, this.kind, this.defaultValue, {this.synced = true});

  final String name;
  final SettingKind kind;
  final T defaultValue;
  final bool synced;

  /// [raw] as this key's type, or null when it was stored with another type.
  T? cast(Object? raw) {
    if (kind == SettingKind.strings) {
      return raw is List && raw.every((e) => e is String) ? List<String>.unmodifiable(raw.cast<String>()) as T : null;
    }
    if (kind == SettingKind.double && raw is int) return raw.toDouble() as T;
    return raw is T ? raw : null;
  }

  @override
  String toString() => 'SettingKey($name)';
}

typedef BoolKey = SettingKey<bool>;
typedef IntKey = SettingKey<int>;
typedef DoubleKey = SettingKey<double>;
typedef StringKey = SettingKey<String>;
typedef StringsKey = SettingKey<List<String>>;

/// The settings iOS `AppPreferences` stores, with its keys, encodings and defaults.
abstract final class SettingKeys {
  // Appearance.
  /// J2K's night mode as AppCompatDelegate's MODE_NIGHT_* value: -1 follow system, 1 light, 2 dark.
  static const nightMode = IntKey('night_mode', SettingKind.int, -1);

  /// `AppTheme.rawValue` of the light and dark themes (`DEFAULT`, `AIDOKU`, ...).
  static const lightTheme = StringKey('light_theme', SettingKind.string, 'DEFAULT');
  static const darkTheme = StringKey('dark_theme', SettingKind.string, 'DEFAULT');
  static const amoledDark = BoolKey('pref_theme_dark_amoled_key', SettingKind.bool, false);
  static const incognitoMode = BoolKey('incognito_mode', SettingKind.bool, false, synced: false);

  /// The folder the native Android app kept downloads, the local source and backups in (`__APP_STATE_storage_dir`, a
  /// `content://` tree URI or a path), remembered by the importer for `SafMigration`.
  static const androidStorageDir = StringKey('android_storage_dir', SettingKind.string, '', synced: false);

  /// When `SafMigration` finished copying that folder's `downloads/` and `local/` (Unix milliseconds), 0 before.
  static const androidStorageMigratedAt = IntKey('android_storage_migrated_at', SettingKind.int, 0, synced: false);

  /// Native Android `SecurityPreferences.hide_notification_content`: notifications of downloads and library updates
  /// show no titles.
  static const hideNotificationContent = BoolKey('hide_notification_content', SettingKind.bool, false, synced: false);

  // Browse.
  static const pinnedSources = StringsKey('pinned_catalogues', SettingKind.strings, []);
  static const hiddenSources = StringsKey('hidden_catalogues', SettingKind.strings, []);
  static const lastUsedSource = IntKey('last_catalogue_source', SettingKind.int, -1, synced: false);

  /// Default when never set: the device language, "en" and "all" (`AppPreferences.defaultLanguages`); callers that
  /// know the locale use [defaultLanguages]. The order is the user's: a source opens in the first it has.
  static const enabledLanguages = StringsKey('source_languages', SettingKind.strings, ['en', 'all']);

  /// "Show every language": no source is filtered by language (contracts/fixtures/sources/language-groups.json).
  static const showEveryLanguage = BoolKey('sources_show_every_language', SettingKind.bool, false);

  /// The language used last for each source, one `group<TAB>code` line each (iOS `source_group_language`, a dictionary there).
  static const sourceGroupLanguages = StringsKey('source_group_languages', SettingKind.strings, [], synced: false);
  static const browseAsList = BoolKey('pref_display_catalogue_as_list', SettingKind.bool, false);
  static const onlySearchPinned = BoolKey('only_search_pinned', SettingKind.bool, false);
  /// The JavaScript extension repositories (iOS `AppPreferences.extensionRepositories`); backups and the legacy
  /// importer carry them, and the JS extension manager adds any it lacks.
  static const extensionRepositories = StringsKey('extension_repos', SettingKind.strings, []);

  /// Mihon and Aniyomi repositories whose extensions run on this device (iOS `manga.localExtensions.repositories`),
  /// kept apart from the JavaScript ones and never synced.
  static const localExtensionRepositories =
      StringsKey('manga.localExtensions.repositories', SettingKind.strings, [], synced: false);

  /// The Shosetsu and IReader repositories whose extensions run on this device (Android, sources step 4), one
  /// `<format>|<address>` line each. Kept apart from the Mihon ones so the Mihon host never reads them as an index.
  /// Sync carries it as a setting; backups write its lines in `mangaRepos` (kinds `shosetsu`, `ireader`), never as a
  /// setting, so native Android restores them ([settingsNotInBackup]).
  static const hostedSourceRepositories = StringsKey('manga.hostedSources.repositories', SettingKind.strings, []);

  /// Backup manga repos of kinds this build doesn't run (a Kotatsu parsers file, a Shosetsu repository on the iPhone, a
  /// kind from a newer app), one JSON `{url, name, kind}` per line: kept as they came and written back in every
  /// backup (docs/media-backup-format.md, "ShioriExtras"). Never shown, fetched or run, never synced.
  static const keptMangaRepos = StringsKey('backup.keptMangaRepos', SettingKind.strings, [], synced: false);

  /// Native `SourcePreferences.incognitoExtensions` (`incognito_extensions`): the packages of the extensions whose
  /// reading history is paused (Extension details › Incognito mode).
  static const incognitoExtensions = StringsKey('incognito_extensions', SettingKind.strings, [], synced: false);

  /// The signing key of each device repository, one `url<TAB>key` line per repository: native keeps it in its
  /// `extension_store` table next to the address, so a repository added while offline, or restored from a backup that
  /// carries its key, still makes its extensions trusted (`TrustExtension`).
  static const localExtensionRepositoryKeys =
      StringsKey('manga.localExtensions.repositoryKeys', SettingKind.strings, [], synced: false);

  /// Native `BasePreferences.extensionInstaller` (`extension_installer`): how an extension chosen from a repository is
  /// installed. `packageInstaller` (native's default) hands it to Android's installer, `legacy` opens the system install
  /// screen, `private` keeps a private copy in this app. A restore from the account always installs privately.
  static const extensionInstaller = StringKey('extension_installer', SettingKind.string, 'packageInstaller', synced: false);

  /// The name of each device repository (its `repo.json` or index name), one `url<TAB>name` line per repository: native
  /// keeps it in its `extension_store` row, so the screens show "Keiyoushi" even while the index can't be read.
  static const localExtensionRepositoryNames =
      StringsKey('manga.localExtensions.repositoryNames', SettingKind.strings, [], synced: false);

  /// Native `SourcePreferences.enabledContentWarnings` (`enabled_content_warnings`): which `ContentWarning` names
  /// (`SAFE`, `MIXED`, `NSFW`) extensions may have to be offered and loaded.
  static const enabledContentWarnings =
      StringsKey('enabled_content_warnings', SettingKind.strings, ['SAFE', 'MIXED', 'NSFW'], synced: false);

  /// Native `SourcePreferences.applyContentWarningsToInstalled`: whether the filter also stops installed extensions
  /// from loading.
  static const applyContentWarningsToInstalled =
      BoolKey('apply_content_warnings_to_installed', SettingKind.bool, true, synced: false);

  // Library.
  /// 0 list, 1 compact grid, 2 comfortable grid, 3 cover only grid.
  static const libraryLayout = IntKey('pref_display_library_layout', SettingKind.int, 2);
  static const gridSize = DoubleKey('grid_size_float', SettingKind.double, 1, synced: false);
  static const uniformGrid = BoolKey('uniform_grid', SettingKind.bool, true);

  /// 0 hidden, 1 dot, 2 count.
  static const unreadBadge = IntKey('unread_badge_type', SettingKind.int, 2);
  static const downloadBadge = BoolKey('display_download_badge', SettingKind.bool, false);
  static const showAllCategories = BoolKey('show_all_categories', SettingKind.bool, true);
  static const categoryTitleOnly = BoolKey('library_category_title_only', SettingKind.bool, false, synced: false);

  /// `stick` or `scrollAway`.
  static const categoryHeader = StringKey('library_category_header', SettingKind.string, 'stick', synced: false);
  static const collapsedCategories = StringsKey('collapsed_categories', SettingKind.strings, [], synced: false);
  static const categoryItemCounts = BoolKey('display_number_of_items', SettingKind.bool, true);
  static const librarySort = IntKey('library_sorting_mode', SettingKind.int, 0);
  static const librarySortAscending = BoolKey('library_sorting_ascending', SettingKind.bool, true);

  /// Library filters: 0 off, 1 include, 2 exclude.
  static const filterUnread = IntKey('pref_filter_unread_key', SettingKind.int, 0);
  static const filterDownloaded = IntKey('pref_filter_downloaded_key', SettingKind.int, 0);
  static const filterCompleted = IntKey('pref_filter_completed_key', SettingKind.int, 0);
  static const filterTracked = IntKey('pref_filter_tracked_key', SettingKind.int, 0);
  static const filterBookmarked = IntKey('pref_filter_bookmarked_key', SettingKind.int, 0);
  static const filterMangaType = IntKey('pref_filter_manga_type_key', SettingKind.int, 0);
  static const hideStartReadingButton = BoolKey('hide_reading_button', SettingKind.bool, false);

  // Reader.
  /// J2K reading mode; 2 is right to left.
  static const defaultReadingMode = IntKey('pref_default_reading_mode_key', SettingKind.int, 2);

  /// 2 is the smart page background.
  static const readerBackground = IntKey('pref_reader_theme_key', SettingKind.int, 2);
  static const showPageNumber = BoolKey('pref_show_page_number_key', SettingKind.bool, true);
  static const keepScreenOn = BoolKey('pref_keep_screen_on_key', SettingKind.bool, true);
  static const readerPreloadSize = IntKey('preload_size', SettingKind.int, 6);
  static const pagerNavigation = IntKey('reader_navigation_mode_pager', SettingKind.int, 0);
  static const webtoonNavigation = IntKey('reader_navigation_mode_webtoon', SettingKind.int, 0);

  /// J2K's `TappingInvertMode` name.
  static const invertTapping = StringKey('reader_tapping_inverted', SettingKind.string, 'NONE');
  static const webtoonSidePadding = IntKey('webtoon_side_padding', SettingKind.int, 0);
  static const sliderPlacement = StringKey('reader_slider_placement', SettingKind.string, 'bottom');
  static const readerShowWebButton = BoolKey('reader_show_web_button', SettingKind.bool, false);
  static const readerShowTapZonesOnOpen = BoolKey('reader_show_tap_zones_on_open', SettingKind.bool, false);
  static const showNavigationOverlayNewUser = BoolKey(
    'reader_navigation_overlay_new_user',
    SettingKind.bool,
    true,
    synced: false,
  );
  static const overlayNewUserWebtoon = BoolKey(
    'reader_navigation_overlay_new_user_webtoon',
    SettingKind.bool,
    true,
    synced: false,
  );

  // Library updates and downloads.
  /// Hours between automatic library updates; 0 manual only.
  static const libraryUpdateInterval = IntKey('pref_library_update_interval_key', SettingKind.int, 24);

  /// J2K's MANGA_* restrictions; every restriction is on by default on iOS.
  static const libraryUpdateRestrictions = StringsKey('library_update_manga_restriction', SettingKind.strings, [
    'manga_ongoing',
    'manga_fully_read',
    'manga_started',
    'manga_tracker_finished',
  ]);
  static const libraryUpdateDeviceRestrictions = StringsKey('library_update_restriction', SettingKind.strings, [
    'wifi',
  ]);
  static const libraryUpdateRefreshDetails = BoolKey('refresh_covers_too', SettingKind.bool, true);
  static const downloadNewChapters = BoolKey('download_new', SettingKind.bool, false);

  /// -1 off, 0 the chapter just read, 1 the one before it, and so on.
  static const removeAfterReadSlots = IntKey('remove_after_read_slots', SettingKind.int, -1);
  static const removeAfterMarkedAsRead = BoolKey('pref_remove_after_marked_as_read_key', SettingKind.bool, false);
  static const lastLibraryUpdate = DoubleKey('library_update_last_timestamp', SettingKind.double, 0, synced: false);

  // General and security.
  /// 0 Library, 1 Recents, 2 Browse.
  static const startingTab = IntKey('starting_tab', SettingKind.int, 0);

  /// Date pattern; empty uses the system format.
  static const dateFormat = StringKey('app_date_format', SettingKind.string, '');
  static const useBiometrics = BoolKey('use_biometrics', SettingKind.bool, false, synced: false);

  /// Minutes in the background before locking again; 0 always, -1 never.
  static const lockAfter = IntKey('lock_after', SettingKind.int, 0, synced: false);

  /// `ALWAYS`, `INCOGNITO` or `NEVER`.
  static const secureScreen = StringKey('secure_screen_v2', SettingKind.string, 'INCOGNITO', synced: false);

  // Backup and restore (iOS `BackupView`), per device.
  static const backupIncludeNovels = BoolKey('backup_include_novels', SettingKind.bool, true, synced: false);
  static const backupFullNovelChapters = BoolKey('backup_full_novel_chapters', SettingKind.bool, false, synced: false);
  static const restoreIncludeNovels = BoolKey('restore_include_novels', SettingKind.bool, true, synced: false);

  static const List<SettingKey<Object>> all = [
    nightMode, lightTheme, darkTheme, amoledDark, incognitoMode, hideNotificationContent, androidStorageDir, androidStorageMigratedAt, //
    pinnedSources, hiddenSources, lastUsedSource, enabledLanguages, showEveryLanguage, sourceGroupLanguages, browseAsList, onlySearchPinned,
    extensionRepositories, localExtensionRepositories, hostedSourceRepositories, keptMangaRepos, //
    libraryLayout, gridSize, uniformGrid, unreadBadge, downloadBadge, showAllCategories, categoryTitleOnly,
    categoryHeader, collapsedCategories, categoryItemCounts, librarySort, librarySortAscending, filterUnread,
    filterDownloaded, filterCompleted, filterTracked, filterBookmarked, filterMangaType, hideStartReadingButton, //
    defaultReadingMode, readerBackground, showPageNumber, keepScreenOn, readerPreloadSize, pagerNavigation,
    webtoonNavigation, invertTapping, webtoonSidePadding, sliderPlacement, readerShowWebButton,
    readerShowTapZonesOnOpen, showNavigationOverlayNewUser, overlayNewUserWebtoon, //
    libraryUpdateInterval, libraryUpdateRestrictions, libraryUpdateDeviceRestrictions, libraryUpdateRefreshDetails,
    downloadNewChapters, removeAfterReadSlots, removeAfterMarkedAsRead, lastLibraryUpdate, //
    startingTab, dateFormat, useBiometrics, lockAfter, secureScreen, //
    backupIncludeNovels, backupFullNovelChapters, restoreIncludeNovels,
    // Keys other parts own that travel in backups and sync (Phase 3): tracking's switches, the reading habits and
    // the personal lists (ratings, the binge queue, top lists, page bookmarks) and the reader's synced settings.
    ...TrackingKeys.all, ...HabitKeys.synced, ...PersonalKeys.synced, ...ReaderKeys.synced, ...RecentsOptionKeys.synced,
    ...TranslationKeys.synced,
  ];

  static final Map<String, SettingKey<Object>> byName = {for (final key in all) key.name: key};

  /// The first preferred language, "en" and "all", as `AppPreferences.defaultLanguages`.
  static List<String> defaultLanguages(String? preferredLanguageTag) {
    final first = preferredLanguageTag?.split(RegExp('[-_]')).first;
    return <String>{if (first != null && first.isNotEmpty) first, 'en', 'all'}.toList();
  }
}
