/// The native Android app's preferences moved into the Flutter settings store (docs/flutter-rewrite.md section 3,
/// "Settings": the keys and meanings follow iOS `AppPreferences`, the `ShioriExtras.settings` names).
///
/// Android's Mihon keys and value encodings differ from J2K's in places (enums by name, tri-state filters, the
/// library sort as `TYPE,DIRECTION`), so each setting has an explicit rule; a preference with no equivalent here
/// stays behind. A setting the Flutter store already holds is left alone, so a retried import never overwrites
/// what the user changed since; the lists that merge (the Binge queue, ratings, top lists, JavaScript repos) are
/// unions. No Flutter imports.
library;

import 'dart:convert';

import '../../features/account/account_state.dart' show AccountKeys;
import '../../features/habits/habit_settings.dart' show HabitKeys;
import '../../features/habits/personal_store.dart' show PersonalKeys;
import '../downloads/download_settings.dart' show DownloadKeys;
import '../settings/setting_keys.dart';
import '../settings/settings_store.dart';
import '../tracking/tracking_options.dart' show TrackingKeys;
import 'legacy_settings_extra.dart';
import 'shared_prefs_xml.dart';
import 'migration_issue.dart';

/// The old app's preference files, read from `shared_prefs/`.
class LegacyPreferences {
  const LegacyPreferences({
    this.main = SharedPrefsFile.empty,
    this.jsRepos = SharedPrefsFile.empty,
    this.account = SharedPrefsFile.empty,
  });

  /// `<package>_preferences.xml`: Mihon's `PreferenceStore`.
  final SharedPrefsFile main;

  /// `js_extension_repos.xml` (`JsExtensionManager`).
  final SharedPrefsFile jsRepos;

  /// `yorin_account.xml` (`YorinAccount`: the encrypted session, the install id).
  final SharedPrefsFile account;

  bool get isEmpty => main.isEmpty && jsRepos.isEmpty && account.isEmpty;

  /// Reads the files from [sharedPrefsDir]. [packageName] names the main file (`app.yorin`, `app.yorin.friends`,
  /// `app.yorin.nightly`); when null, the first `app.yorin*_preferences.xml` found is used.
  static LegacyPreferences read(String sharedPrefsDir, {String? packageName}) => LegacyPreferences(
    main: SharedPrefsFile.read(sharedPrefsDir, '${packageName ?? 'app.yorin'}_preferences'),
    jsRepos: SharedPrefsFile.read(sharedPrefsDir, 'js_extension_repos'),
    account: SharedPrefsFile.read(sharedPrefsDir, 'yorin_account'),
  );
}

/// Mihon's key prefixes for app-state and private preferences (`Preference.kt`).
const androidAppStatePrefix = '__APP_STATE_';
const androidPrivatePrefix = '__PRIVATE_';

/// What the settings step did.
class SettingsImportResult {
  SettingsImportResult({required this.applied, required this.warnings});

  /// Setting names written.
  final Set<String> applied;
  final List<MigrationIssue> warnings;
}

/// Moves [LegacyPreferences] into a [SettingsStore].
class LegacySettingsImporter {
  LegacySettingsImporter(this.store);

  final SettingsStore store;

  /// [mangaNotes] are the old manga notes by (source, url): Android keeps the personal rating's note there, so they
  /// fill the ratings' notes. [titleIds] carries what the per-title preferences need to find their title under the
  /// new ids (media keys, novel and manga id maps, category names); without it those stay in the raw copy.
  Future<SettingsImportResult> apply(
    LegacyPreferences prefs, {
    Map<(int, String), String> mangaNotes = const {},
    LegacyTitleIds titleIds = const LegacyTitleIds(),
  }) async {
    final applied = <String>{};
    final warnings = <MigrationIssue>[];
    final p = prefs.main;

    Future<void> put<T extends Object>(SettingKey<T> key, T? value) async {
      if (value == null || store.isSet(key)) return;
      await store.set(key, value);
      applied.add(key.name);
    }

    // Appearance.
    await put(SettingKeys.nightMode, switch (p.string('pref_theme_mode_key')) {
      'LIGHT' => 1,
      'DARK' => 2,
      'SYSTEM' => -1,
      _ => null,
    });
    final theme = androidThemeToFlutter(p.string('pref_app_theme'));
    await put(SettingKeys.lightTheme, theme);
    await put(SettingKeys.darkTheme, theme);
    await put(SettingKeys.amoledDark, p.boolean('pref_theme_dark_amoled_key'));
    await put(
      SettingKeys.incognitoMode,
      p.boolean('${androidAppStatePrefix}incognito_mode') ?? p.boolean('incognito_mode'),
    );
    await put(
      SettingKeys.hideNotificationContent,
      p.boolean('${androidAppStatePrefix}hide_notification_content') ?? p.boolean('hide_notification_content'),
    );
    await put(
      SettingKeys.androidStorageDir,
      p.string('${androidAppStatePrefix}storage_dir') ?? p.string('storage_dir'),
    );
    await put(SettingKeys.dateFormat, p.string('app_date_format'));

    // Browse.
    await put(SettingKeys.pinnedSources, p.stringSet('pinned_catalogues'));
    await put(SettingKeys.hiddenSources, p.stringSet('hidden_catalogues'));
    await put(SettingKeys.enabledLanguages, p.stringSet('source_languages'));
    await put(
      SettingKeys.lastUsedSource,
      p.integer('${androidAppStatePrefix}last_catalogue_source') ?? p.integer('last_catalogue_source'),
    );

    // Library.
    await put(SettingKeys.libraryLayout, switch (p.string('pref_display_mode_library')) {
      'LIST' => 0,
      'COMPACT_GRID' => 1,
      'COMFORTABLE_GRID' => 2,
      'COVER_ONLY_GRID' => 3,
      _ => null,
    });
    final sort = androidLibrarySortToFlutter(p.string('library_sorting_mode'));
    if (sort != null) {
      await put(SettingKeys.librarySort, sort.sort);
      await put(SettingKeys.librarySortAscending, sort.ascending);
    }
    await put(SettingKeys.unreadBadge, switch (p.boolean('display_unread_badge')) {
      true => 2,
      false => 0,
      null => null,
    });
    await put(SettingKeys.downloadBadge, p.boolean('display_download_badge'));
    await put(SettingKeys.categoryItemCounts, p.boolean('display_number_of_items'));
    await put(SettingKeys.filterUnread, androidTriState(p.string('pref_filter_library_unread_v2')));
    await put(SettingKeys.filterDownloaded, androidTriState(p.string('pref_filter_library_downloaded_v2')));
    await put(SettingKeys.filterCompleted, androidTriState(p.string('pref_filter_library_completed_v2')));
    await put(SettingKeys.filterBookmarked, androidTriState(p.string('pref_filter_library_bookmarked_v2')));

    // Reader.
    await put(SettingKeys.defaultReadingMode, p.integer('pref_default_reading_mode_key'));
    await put(SettingKeys.showPageNumber, p.boolean('pref_show_page_number_key'));
    await put(SettingKeys.keepScreenOn, p.boolean('pref_keep_screen_on_key'));
    await put(SettingKeys.pagerNavigation, p.integer('reader_navigation_mode_pager'));
    await put(SettingKeys.webtoonNavigation, p.integer('reader_navigation_mode_webtoon'));
    await put(SettingKeys.invertTapping, p.string('reader_tapping_inverted'));
    await put(SettingKeys.webtoonSidePadding, p.integer('webtoon_side_padding'));

    // Library updates and downloads.
    await put(SettingKeys.libraryUpdateInterval, p.integer('pref_library_update_interval_key'));
    await put(SettingKeys.libraryUpdateRestrictions, p.stringSet('library_update_manga_restriction'));
    await put(SettingKeys.libraryUpdateDeviceRestrictions, p.stringSet('library_update_restriction'));
    await put(SettingKeys.libraryUpdateRefreshDetails, p.boolean('auto_update_metadata'));
    await put(SettingKeys.downloadNewChapters, p.boolean('download_new'));
    await put(SettingKeys.removeAfterReadSlots, p.integer('remove_after_read_slots'));
    await put(SettingKeys.removeAfterMarkedAsRead, p.boolean('pref_remove_after_marked_as_read_key'));
    // Native `DownloadPreferences` under the names this app keeps them by (PARITY_AUDIT D3).
    final wifiOnly = p.boolean('pref_download_only_over_wifi_key');
    await put(DownloadKeys.newChaptersOnlyOnWifi, wifiOnly);
    await put(DownloadKeys.downloadAheadOnlyOnWifi, wifiOnly);
    await put(DownloadKeys.queueOnlyOnWifi, wifiOnly);
    await put(DownloadKeys.mediaWifiOnly, wifiOnly);
    await put(DownloadKeys.saveAsCbz, p.boolean('save_chapter_as_cbz'));
    await put(DownloadKeys.deleteAfterDays, p.integer('remove_after_read_days'));
    final removesBookmarked = p.boolean('pref_remove_bookmarked');
    await put(DownloadKeys.cleanupKeepsBookmarked, removesBookmarked == null ? null : !removesBookmarked);
    await put(DownloadKeys.newChaptersUnreadOnly, p.boolean('download_new_unread_chapters_only'));
    await put(DownloadKeys.parallelSources, p.integer('download_parallel_source_limit'));
    await put(DownloadKeys.parallelPages, p.integer('download_parallel_page_limit'));

    // Security.
    await put(SettingKeys.useBiometrics, p.boolean('use_biometric_lock'));
    await put(SettingKeys.lockAfter, p.integer('lock_app_after'));
    await put(SettingKeys.secureScreen, switch (p.string('secure_screen_v2')) {
      final String v when const {'ALWAYS', 'INCOGNITO', 'NEVER'}.contains(v) => v,
      _ => null,
    });

    // Tracking.
    await put(TrackingKeys.autoUpdateTrack, p.boolean('pref_auto_update_manga_sync_key'));

    // Reading habits.
    await put(HabitKeys.goalEnabled, p.boolean('habits_daily_goal_enabled'));
    await put(HabitKeys.dailyGoal, p.integer('habits_daily_goal'));
    await put(HabitKeys.goalMode, p.string('habits_goal_mode'));
    await put(HabitKeys.readingLock, p.boolean('habits_reading_lock'));
    await put(HabitKeys.metDays, p.stringSet('habits_met_days'));
    await put(HabitKeys.readerToast, p.boolean('habits_chapter_toast'));

    // The install id, so the account's device list and Continue on keep knowing this device.
    await put(AccountKeys.installId, prefs.account.string('install_id'));

    // Folder sync (`FolderSyncPreferences`): the document tree the user picked stays readable after the update (its
    // grant belongs to the app's uid), so the folder carries over and nobody picks it again. A folder switched off
    // in the native app (`folder_sync_enabled` false) is not carried, as "no folder" is how Flutter stops syncing.
    final treeUri = p.string('folder_sync_tree_uri');
    if (treeUri != null && treeUri.isNotEmpty && p.boolean('folder_sync_enabled') != false) {
      await put(AccountKeys.folderPath, treeUri);
      await put(AccountKeys.folderName, p.string('folder_sync_folder_name'));
      final last = p.integer('folder_sync_last_sync');
      await put(AccountKeys.folderLastSync, last);
    }

    // Personal data: the Binge queue, ratings and top lists, keyed `source:url` on Android and `source\nurl` here.
    if (await _mergeQueue(p)) applied.addAll([PersonalKeys.queue.name, PersonalKeys.dailyCounts.name]);
    if (await _mergeRatings(p, mangaNotes)) applied.add(PersonalKeys.ratings.name);
    if (await _mergeTopLists(p)) applied.add(PersonalKeys.lists.name);

    await _keepNativeDefaults(p, applied);

    // Player, media, novel preferences, the raw copy of all of them and the trusted extensions.
    applied.addAll(await applyAndroidExtraSettings(store, p, titleIds: titleIds));

    // The JavaScript source repositories.
    if (await _mergeJsRepos(prefs.jsRepos)) applied.add(SettingKeys.extensionRepositories.name);

    return SettingsImportResult(applied: applied, warnings: warnings);
  }

  /// What the old app did without a stored value, where this app's own default does something else: whoever never
  /// touched the setting keeps the behaviour they had. Looks keep this app's defaults.
  Future<void> _keepNativeDefaults(SharedPrefsFile p, Set<String> applied) async {
    if (p.isEmpty) return;
    Future<void> keep<T extends Object>(String native, SettingKey<T> key, T value) async {
      if (p.values.containsKey(native) || store.isSet(key)) return;
      await store.set(key, value);
      applied.add(key.name);
    }

    await keep('pref_auto_update_manga_on_mark_read', TrackingKeys.trackMarkedAsRead, true);
    await keep('pref_library_update_interval_key', SettingKeys.libraryUpdateInterval, 0);
    await keep('auto_update_metadata', SettingKeys.libraryUpdateRefreshDetails, false);
    await keep('library_update_manga_restriction', SettingKeys.libraryUpdateRestrictions, const [
      'manga_fully_read',
      'manga_ongoing',
      'manga_started',
      'manga_outside_release_period',
    ]);
    await keep('pref_keep_screen_on_key', SettingKeys.keepScreenOn, false);
    await keep('save_chapter_as_cbz', DownloadKeys.saveAsCbz, true);
    await keep('auto_download_while_reading', DownloadKeys.downloadAhead, 0);
    await keep('download_parallel_source_limit', DownloadKeys.parallelSources, 5);
    await keep('download_parallel_page_limit', DownloadKeys.parallelPages, 5);
    await keep('pref_reader_theme_key', SettingKeys.readerBackground, 1); // black
  }

  Future<bool> _mergeQueue(SharedPrefsFile p) async {
    final old = _jsonStrings(p.string('binge_queue'));
    if (old.isEmpty) return false;
    final local = _jsonStrings(store.get(PersonalKeys.queue));
    final merged = [...local];
    for (final key in old) {
      final converted = convertSeriesKey(key);
      if (converted != null && !merged.contains(converted)) merged.add(converted);
    }
    final counts = _jsonIntMap(store.get(PersonalKeys.dailyCounts));
    _jsonIntMap(p.string('binge_daily_counts')).forEach((key, count) {
      final converted = convertSeriesKey(key);
      if (converted != null && merged.contains(converted)) counts.putIfAbsent(converted, () => count);
    });
    await store.set(PersonalKeys.queue, jsonEncode(merged));
    await store.set(PersonalKeys.dailyCounts, jsonEncode({for (final k in counts.keys.toList()..sort()) k: counts[k]}));
    return true;
  }

  Future<bool> _mergeRatings(SharedPrefsFile p, Map<(int, String), String> notes) async {
    final scores = _jsonIntMap(p.string('personal_scores'));
    if (scores.isEmpty && notes.isEmpty) return false;
    final ratings = _jsonMap(store.get(PersonalKeys.ratings));
    var changed = false;
    void merge(String key, {int? score, String? note}) {
      final existing = ratings[key] is Map ? Map<String, Object?>.from(ratings[key] as Map) : <String, Object?>{};
      if (score != null && existing['score'] == null) {
        existing['score'] = score.clamp(1, 10);
        changed = true;
      }
      if (note != null && note.isNotEmpty && ((existing['note'] as String?) ?? '').isEmpty) {
        existing['note'] = note.length > 500 ? note.substring(0, 500) : note;
        changed = true;
      }
      existing.putIfAbsent('note', () => '');
      ratings[key] = existing;
    }

    scores.forEach((key, score) {
      final converted = convertSeriesKey(key);
      if (converted != null) merge(converted, score: score);
    });
    notes.forEach((series, note) => merge('${series.$1}\n${series.$2}', note: note));
    if (!changed) return false;
    await store.set(PersonalKeys.ratings, jsonEncode({for (final k in ratings.keys.toList()..sort()) k: ratings[k]}));
    return true;
  }

  Future<bool> _mergeTopLists(SharedPrefsFile p) async {
    final text = p.string('personal_top_lists');
    if (text == null || text.isEmpty) return false;
    final Object? old;
    try {
      old = jsonDecode(text);
    } on FormatException {
      return false;
    }
    if (old is! List || old.isEmpty) return false;
    final local = _jsonList(store.get(PersonalKeys.lists));
    final names = {
      for (final l in local)
        if (l is Map) l['name'],
    };
    var added = 0;
    for (final list in old) {
      if (list is! Map) continue;
      final name = '${list['name'] ?? ''}';
      if (names.contains(name)) continue;
      local.add({
        // Android's ids are 1, 2, 3...; a deterministic UUID-shaped id keeps a retried import from adding twice.
        'id': legacyTopListId(list['id']),
        'name': name,
        'series': [
          for (final e in (list['entries'] as List? ?? const []))
            if (e is String) ?convertSeriesKey(e),
        ],
      });
      names.add(name);
      added++;
    }
    if (added == 0) return false;
    await store.set(PersonalKeys.lists, jsonEncode(local));
    return true;
  }

  Future<bool> _mergeJsRepos(SharedPrefsFile file) async {
    final repos = _jsonStrings(file.string('repositories'));
    if (repos.isEmpty) return false;
    final local = store.get(SettingKeys.extensionRepositories);
    final merged = [
      ...local,
      for (final r in repos)
        if (!local.contains(r)) r,
    ];
    if (merged.length == local.length) return false;
    await store.set(SettingKeys.extensionRepositories, merged.toSet().toList());
    return true;
  }
}

/// Android's series key (`source:url`, `SeriesKey.kt`) as the Flutter one (`source\nurl`); null when malformed.
String? convertSeriesKey(String key) {
  final split = key.indexOf(':');
  if (split <= 0) return null;
  final source = int.tryParse(key.substring(0, split));
  if (source == null) return null;
  return '$source\n${key.substring(split + 1)}';
}

/// A stable id for an Android top list (`1` → `00000000-0000-4000-8000-000000000001`).
String legacyTopListId(Object? id) {
  final n = id is num ? id.toInt() : int.tryParse('$id') ?? 0;
  return '00000000-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0').toUpperCase()}';
}

/// Mihon's `TriState` name as the J2K filter value: 0 off, 1 include, 2 exclude.
int? androidTriState(String? name) => switch (name) {
  'DISABLED' => 0,
  'ENABLED_IS' => 1,
  'ENABLED_NOT' => 2,
  _ => null,
};

/// Android's `AppTheme` name as the Flutter one (`AppTheme.rawValue`); null for themes with no counterpart
/// (Material You, Catppuccin, Nord...), which leave the default.
String? androidThemeToFlutter(String? name) => switch (name) {
  'DEFAULT' => 'DEFAULT',
  'LAVENDER' => 'LAVENDER',
  'MIDNIGHT_DUSK' => 'SPRING_AND_DUSK',
  'STRAWBERRY_DAIQUIRI' => 'STRAWBERRIES',
  'TAKO' => 'TAKO',
  'TEALTURQUOISE' => 'TEAL_AND_SAPPHIRE',
  'YINYANG' => 'YIN_AND_YANG',
  'YOTSUBA' => 'YOTSUBA',
  'TOKYONIGHT' => 'TOKYO_NIGHT',
  'GREEN_APPLE' => 'LIME',
  _ => null,
};

/// Mihon's `library_sorting_mode` (`TYPE,ASCENDING|DESCENDING`) as J2K's sort number and direction. J2K stores the
/// direction of its "newest first" sorts inverted (`LibrarySort.hasInvertedSort`). Sorts J2K lacks (last manga
/// update, tracker mean, random) give null and leave the default.
({int sort, bool ascending})? androidLibrarySortToFlutter(String? stored) {
  if (stored == null || stored.isEmpty) return null;
  final parts = stored.split(',');
  final ascending = parts.length > 1 && parts[1] == 'ASCENDING';
  final (int, bool)? mapped = switch (parts[0]) {
    'ALPHABETICAL' => (0, false),
    'LAST_READ' => (1, true),
    'LATEST_CHAPTER' => (2, true),
    'UNREAD_COUNT' => (3, false),
    'TOTAL_CHAPTERS' => (4, false),
    'DATE_ADDED' => (5, true),
    'CHAPTER_FETCH_DATE' => (6, true),
    'MY_SCORE' => (8, true),
    _ => null,
  };
  if (mapped == null) return null;
  final (sort, inverted) = mapped;
  return (sort: sort, ascending: inverted ? !ascending : ascending);
}

List<String> _jsonStrings(String? text) {
  final list = _jsonList(text);
  return [
    for (final e in list)
      if (e is String) e,
  ];
}

List<Object?> _jsonList(String? text) {
  if (text == null || text.isEmpty) return [];
  try {
    final v = jsonDecode(text);
    return v is List ? [...v] : [];
  } on FormatException {
    return [];
  }
}

Map<String, Object?> _jsonMap(String? text) {
  if (text == null || text.isEmpty) return {};
  try {
    final v = jsonDecode(text);
    return v is Map ? {for (final e in v.entries) '${e.key}': e.value} : {};
  } on FormatException {
    return {};
  }
}

Map<String, int> _jsonIntMap(String? text) => {
  for (final e in _jsonMap(text).entries)
    if (e.value is num) e.key: (e.value as num).toInt(),
};
