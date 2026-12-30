/// The rest of the native Android preferences (the parity audit's B5, B6, M5 and the player, media and novel sets):
///
/// - The ones with a Flutter setting go there ([applyAndroidExtraSettings]), under the same names the Flutter code
///   reads (`player_*`, `media_*`, `novel_*`).
/// - **Every** preference, mapped or not, is also kept as a raw copy in [LegacyExtraKeys.rawPrefs]: the ones with no
///   Flutter setting yet (migration options, "hide in-library items", per-orientation columns, e-ink flash, ...) are
///   not lost, and a later settings screen reads them from there. Secrets are not copied (they move through
///   [LegacySecretsImporter] in their own way).
/// - The trusted extensions (`trusted_extensions`, `pkg:versionCode:signatureHash`) wait in
///   [LegacyExtraKeys.pendingTrusted] until the extension host is up, which then trusts each ([mihonSourcesProvider]).
library;

import 'dart:convert';

import '../../features/account/account_state.dart' show AccountKeys;
import '../../features/browse/browse_prefs.dart'
    show BrowseHintKeys, BrowseKeys;
import '../../features/habits/habit_settings.dart' show HabitKeys;
import '../../features/library/library_modes.dart' show LibraryMode;
import '../../features/media_library/media_library_logic.dart'
    show ContinueWatchingHides;
import '../../features/media_library/media_library_state.dart'
    show MediaLibraryKeys;
import '../../features/media_providers/torrent/torrent_settings.dart'
    show TorrentKeys;
import '../../features/media_show/detail/episode_display.dart'
    show EpisodeDisplayStore;
import '../../features/media_show/discover/discover_layout.dart'
    show DiscoverKeys;
import '../../features/recents/recents_options.dart' show RecentsOptionKeys;
import '../../features/reader/reader_android_options.dart'
    show ReaderAndroidKeys;
import '../../features/reader/reader_settings.dart' show ReaderKeys;
import '../../features/settings/browse_layout.dart' show BrowseLayoutKeys;
import '../../features/settings/settings_keys.dart' show AppSettingKeys;
import '../../features/settings/title_page_layout.dart' show TitlePageSettings;
import '../../player/player_settings.dart' show PlayerSettingKeys;
import '../downloads/download_settings.dart' show DownloadKeys;
import '../settings/setting_keys.dart';
import '../settings/setting_value.dart' show SettingKind;
import '../settings/settings_store.dart';
import '../tracking/tracking_options.dart' show TrackingKeys;
import 'legacy_settings.dart' show androidAppStatePrefix, androidPrivatePrefix;
import 'shared_prefs_xml.dart';

abstract final class LegacyExtraKeys {
  /// Every non-secret native preference as JSON (`{key: value}`, a set as a list).
  static const rawPrefs = StringKey(
    'android_legacy_prefs',
    SettingKind.string,
    '',
    synced: false,
  );

  /// Trusted extensions still to hand to the extension host.
  static const pendingTrusted = StringsKey(
    'android_pending_trusted_extensions',
    SettingKind.strings,
    [],
    synced: false,
  );
}

final _secretLike = RegExp(
  r'token|password|secret|credential|session|cookie|api_key|apikey',
  caseSensitive: false,
);

/// Whether a native preference holds something secret-like (never copied raw).
bool isSecretLikePreference(String key) => _secretLike.hasMatch(key);

/// The preferences that are copied raw: all but the secret-like ones.
Map<String, Object> rawCopyOf(SharedPrefsFile file) => {
  for (final e in file.values.entries)
    if (!isSecretLikePreference(e.key)) e.key: e.value,
};

/// `pkg:versionCode:signature` entries of the native trusted set that are well formed.
List<String> parseTrustedExtensions(Iterable<String>? entries) => [
  for (final e in entries ?? const <String>[])
    if (e.split(':').length == 3 && int.tryParse(e.split(':')[1]) != null) e,
];

Object _jsonValue(Object v) =>
    v is Set ? (v.map((e) => '$e').toList()..sort()) : v;

String _camel(String snake) {
  final parts = snake.toLowerCase().split('_');
  return parts.first +
      parts
          .skip(1)
          .map((p) => p.isEmpty ? p : p[0].toUpperCase() + p.substring(1))
          .join();
}

/// What the importer knows about the titles, to carry the per-title preferences: native keeps them under ids or
/// hashes of the OLD app, this app under its own ids. Everything is optional; a per-title preference with no entry
/// here stays in the raw copy.
class LegacyTitleIds {
  const LegacyTitleIds({
    this.mediaKeys = const [],
    this.novelIds = const {},
    this.mangaIds = const {},
    this.mediaIds = const {},
    this.mediaByKey = const {},
    this.categoryNames = const {},
  });

  /// `sourceId|url` of every media title (anime, movies and TV) in the old library, as native
  /// `MediaPlaybackLauncher.mediaKey` writes it. Native keys a title's preferences by `mediaKey.hashCode()`, which
  /// cannot be turned back into a title, so each candidate is hashed and matched.
  final Iterable<String> mediaKeys;

  /// Old novel id to the id the import gave it (`pref_novels_reader_settings_v2_<id>`, `novels_pdf_book_<id>`).
  final Map<int, int> novelIds;

  /// Old manga id to the new one (`auto_scroll_series_speeds`).
  final Map<int, int> mangaIds;

  /// Old media id to the new one (`pref_media_continue_hidden`).
  final Map<int, int> mediaIds;

  /// `sourceId|url` to the new media id (`pref_media_label_<hash>`).
  final Map<String, int> mediaByKey;

  /// Old category id to its name, 0 (the default category) as an empty name: the library update's category
  /// pickers are kept by name here.
  final Map<int, String> categoryNames;
}

/// Java's `String.hashCode()`, which native uses in its per-title preference keys.
int jvmStringHash(String text) {
  var h = 0;
  for (final unit in text.codeUnits) {
    h = (31 * h + unit) & 0xFFFFFFFF;
  }
  return h >= 0x80000000 ? h - 0x100000000 : h;
}

/// A native preferences file read through Mihon's key prefixes: a preference is stored under its plain name, or under
/// `__APP_STATE_<name>` / `__PRIVATE_<name>` (`Preference.appStateKey` / `privateKey`).
class _Prefs {
  const _Prefs(this.file);
  final SharedPrefsFile file;

  Object? raw(String key) =>
      file[key] ??
      file['$androidAppStatePrefix$key'] ??
      file['$androidPrivatePrefix$key'];

  String? string(String key) => raw(key) is String ? raw(key) as String : null;
  bool? boolean(String key) => raw(key) is bool ? raw(key) as bool : null;
  int? integer(String key) => raw(key) is int ? raw(key) as int : null;
  double? decimal(String key) => switch (raw(key)) {
    final double v => v,
    final int v => v.toDouble(),
    _ => null,
  };

  /// A string set, sorted.
  List<String>? stringSet(String key) => raw(key) is Set<String>
      ? ((raw(key) as Set<String>).toList()..sort())
      : null;

  /// Every preference whose plain name matches [pattern] (group 1 is the id), with the value.
  Iterable<(String, Object)> matching(RegExp pattern) sync* {
    for (final e in file.values.entries) {
      final name = e.key
          .replaceFirst(androidAppStatePrefix, '')
          .replaceFirst(androidPrivatePrefix, '');
      if (pattern.hasMatch(name)) yield (name, e.value);
    }
  }
}

/// `mihon.feature.media.core` `SkipMode`, `ResumeBehaviour`, `PlayButton`, ... as the Flutter codes.
const _skipModes = {'OFF': 0, 'BUTTON': 1, 'AUTO': 2};
const _cellular = {'ASK': 0, 'ALWAYS': 1, 'NEVER': 2};
const _playFits = {'FIT': 0, 'FILL': 1, 'STRETCH': 2};
const _playButtons = {'ASK': 0, 'BEST': 1, 'LAST_SOURCE': 2};

/// `SubtitleStyle.SUBTITLE_COLORS` (ARGB) in the order of Flutter's `SubtitleColor` codes.
const _subtitleColors = [
  0xFFFFFFFF,
  0xFFFFE14D,
  0xFF5CE1E6,
  0xFF7CFC8A,
  0xFFFF7AD9,
  0xFFC7C7CC,
];

/// `PlayerPreferences.SUBTITLE_LANGUAGES`: the priority order of the preferred set.
const _subtitleLanguageOrder = [
  'en',
  'es',
  'pt',
  'fr',
  'de',
  'it',
  'ar',
  'ru',
  'pl',
  'tr',
  'id',
  'vi',
  'th',
  'ja',
  'ko',
  'zh',
  'nl',
  'sv',
  'et',
  'fi',
  'uk',
  'cs',
  'hu',
  'ro',
  'el',
  'he',
  'hi',
];

/// `PlayerPreferences.orderedLanguages`: the known languages in their order, then the rest sorted.
List<String> orderedSubtitleLanguages(Iterable<String> selected) {
  final set = selected.toSet();
  return [
    for (final l in _subtitleLanguageOrder)
      if (set.contains(l)) l,
    ...(set.where((l) => !_subtitleLanguageOrder.contains(l)).toList()..sort()),
  ];
}

/// Native `TriState` name as a plain on/off: only "is" turns a filter on.
bool? _triStateOn(String? name) => switch (name) {
  'ENABLED_IS' => true,
  'DISABLED' || 'ENABLED_NOT' => false,
  _ => null,
};

/// Native `TitlePageLayout` JSON (`mihon.feature.titlepage`) as the Flutter one: the same keys, but its enums are
/// stored by Kotlin name (`WEB_VIEW`) where this app stores the lower camel case one (`webView`).
String? titlePageLayoutFromNative(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final Object? json;
  try {
    json = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (json is! Map) return null;
  Object? camel(Object? v) => v is String ? _camel(v) : v;
  return jsonEncode({
    for (final e in json.entries)
      '${e.key}': switch ('${e.key}') {
        'barStyle' || 'iconColor' => camel(e.value),
        'barButtons' =>
          e.value is List
              ? [for (final b in e.value as List) camel(b)]
              : e.value,
        _ => e.value,
      },
  });
}

/// Returns the setting names written. [titleIds] lets the per-title preferences move too (see [LegacyTitleIds]).
Future<Set<String>> applyAndroidExtraSettings(
  SettingsStore store,
  SharedPrefsFile file, {
  LegacyTitleIds titleIds = const LegacyTitleIds(),
}) async {
  final p = _Prefs(file);
  final applied = <String>{};
  Future<void> put<T extends Object>(SettingKey<T> key, T? value) async {
    if (value == null || store.isSet(key)) return;
    await store.set(key, value);
    applied.add(key.name);
  }

  BoolKey b(String n, [bool d = false]) =>
      BoolKey(n, SettingKind.bool, d, synced: false);
  IntKey i(String n, [int d = 0]) =>
      IntKey(n, SettingKind.int, d, synced: false);
  DoubleKey dbl(String n, [double d = 0]) =>
      DoubleKey(n, SettingKind.double, d, synced: false);
  StringKey s(String n) => StringKey(n, SettingKind.string, '', synced: false);
  StringsKey l(String n) =>
      StringsKey(n, SettingKind.strings, const [], synced: false);

  // Player (PlayerPreferences.kt → PlayerSettingKeys).
  await put(
    i('player_double_tap_step', 10),
    p.integer('pref_player_double_tap_seconds'),
  );
  await put(
    b('player_start_fullscreen'),
    p.boolean('pref_player_start_fullscreen'),
  );
  await put(b('player_autoplay', true), p.boolean('pref_player_autoplay'));
  await put(b('player_skip_filler'), p.boolean('pref_player_skip_filler'));
  await put(b('player_auto_skip_op'), p.boolean('pref_player_auto_skip_op'));
  await put(b('player_auto_skip_ed'), p.boolean('pref_player_auto_skip_ed'));
  await put(
    b('player_auto_skip_recap'),
    p.boolean('pref_player_auto_skip_recap'),
  );
  await put(
    i('player_default_quality'),
    p.integer('pref_player_default_quality'),
  );
  await put(
    i('player_default_quality_cellular'),
    p.integer('pref_player_default_quality_cellular'),
  );
  await put(
    b('player_volume_boost', true),
    p.boolean('pref_player_volume_boost'),
  );
  await put(b('player_auto_pip', true), p.boolean('pref_player_pip_on_leave'));
  await put(b('player_background_play', false), p.boolean('pref_player_background_play'));
  // The languages in the priority order native reads them in (a Flutter list is ordered, a native set is not).
  final languages = p.stringSet('pref_player_subtitle_languages');
  await put(
    l('player_subtitle_languages'),
    languages == null ? null : orderedSubtitleLanguages(languages),
  );
  // PlayerPreferences.kt:93-103: the three skip modes (`SkipMode` OFF/BUTTON/AUTO = Flutter `SkipMode.code`) and
  // "When playback resumes" (RESUME_WITH_PILL and RESUME both resume, START_OVER is "Always start over").
  await put(
    PlayerSettingKeys.skipIntro,
    _skipModes[p.string('pref_player_skip_intro')],
  );
  await put(
    PlayerSettingKeys.skipOutro,
    _skipModes[p.string('pref_player_skip_outro')],
  );
  await put(
    PlayerSettingKeys.skipRecap,
    _skipModes[p.string('pref_player_skip_recap')],
  );
  await put(PlayerSettingKeys.resume, switch (p.string('pref_player_resume')) {
    'RESUME_WITH_PILL' || 'RESUME' => 0,
    'START_OVER' => 1,
    _ => null,
  });
  await put(
    PlayerSettingKeys.cellularPolicy,
    _cellular[p.string('pref_player_cellular_streaming')],
  );
  await put(PlayerSettingKeys.fit, _playFits[p.string('pref_player_fit')]);
  // "When I press Play" (`PlayButton`) is `player_play_press` (0 ask, 1 best, 2 last source).
  await put(
    i('player_play_press', 2),
    _playButtons[p.string('pref_player_play_button')],
  );
  // Watched threshold: native percent (75/85/90), Flutter a fraction.
  final watched = p.integer('pref_player_watched_percent');
  await put(
    PlayerSettingKeys.watchedThreshold,
    watched != null && watched >= 50 && watched <= 100 ? watched / 100 : null,
  );
  // Subtitle style (PlayerPreferences.kt:126-144). Size is a percent of the default (Flutter's default is 20 points),
  // weight REGULAR/MEDIUM/BOLD, colour an ARGB from a fixed palette (Flutter stores the palette index), the box a
  // percent (Flutter 0...1), the edge NONE/SOFT/OUTLINE/SHADOW (same order as Flutter's codes), the lift a percent of
  // the height (Flutter 0...0.4).
  final size = p.integer('pref_player_subtitle_size');
  await put(
    PlayerSettingKeys.subtitleSize,
    size == null ? null : size.clamp(50, 200) * 20 / 100,
  );
  await put(PlayerSettingKeys.subtitleWeight, switch (p.string(
    'pref_player_subtitle_weight',
  )) {
    'REGULAR' => 0,
    'MEDIUM' => 1,
    'BOLD' => 3,
    _ => null,
  });
  final color = p.integer('pref_player_subtitle_color');
  final colorIndex = color == null
      ? -1
      : _subtitleColors.indexOf(color & 0xFFFFFFFF);
  await put(
    PlayerSettingKeys.subtitleColor,
    colorIndex < 0 ? null : colorIndex,
  );
  // The pre-style-sheet `pref_player_subtitle_background` (NONE/SHADOW/BOX) seeds the box and the edge until the
  // new keys exist, as native does.
  final legacyBackground = p.string('pref_player_subtitle_background');
  final opacity =
      p.integer('pref_player_subtitle_bg_opacity') ??
      (legacyBackground == 'BOX' ? 60 : null);
  await put(
    PlayerSettingKeys.subtitleBackgroundOpacity,
    opacity == null ? null : opacity.clamp(0, 100) / 100,
  );
  final outline = p.string('pref_player_subtitle_outline');
  const edges = {'NONE': 0, 'SOFT': 1, 'OUTLINE': 2, 'SHADOW': 3};
  await put(
    PlayerSettingKeys.subtitleEdge,
    edges[outline] ??
        (outline == null && legacyBackground != null
            ? (legacyBackground == 'SHADOW' ? 1 : 0)
            : null),
  );
  final lift = p.integer('pref_player_subtitle_vertical');
  await put(
    PlayerSettingKeys.subtitlePosition,
    lift == null ? null : lift.clamp(0, 40) / 100,
  );

  // Media (MediaPreferences.kt, MediaDownloadPreferences.kt).
  await put(b('media_enabled', true), p.boolean('pref_media_enabled'));
  await put(b('novels_enabled'), p.boolean('pref_novels_enabled'));
  const modes = {
    'MANGA': 'manga',
    'ANIME': 'anime',
    'MOVIES_TV': 'moviesTV',
    'NOVELS': 'novels',
  };
  await put(
    StringKey('media_mode', SettingKind.string, 'manga', synced: false),
    modes[p.string('pref_media_mode')],
  );
  final hidden = p.stringSet('pref_media_hidden_modes');
  if (hidden != null) {
    await put(l('media_hidden_modes'), [for (final m in hidden) ?modes[m]]);
  }
  await put(
    b('media_download_wifi_only', true),
    p.boolean('pref_media_download_wifi_only'),
  );
  await put(
    i('media_download_concurrent', 2),
    p.integer('pref_media_download_concurrent'),
  );
  await put(
    i('media_download_quality', 720),
    p.integer('pref_media_download_quality'),
  );
  await put(
    b('media_download_subtitles', true),
    p.boolean('pref_media_download_subtitles'),
  );
  await put(
    b('media_download_delete_after_watching'),
    p.boolean('pref_media_download_delete_watched'),
  );
  await put(
    i('media_cache_images_mb', 250),
    p.integer('pref_media_cache_images_mb'),
  );
  await put(
    i('media_cache_info_mb', 50),
    p.integer('pref_media_cache_metadata_mb'),
  );
  await put(
    i('media_cache_stremio_mb', 25),
    p.integer('pref_media_cache_stremio_mb'),
  );
  await _mediaLibrary(p, put, b, s);

  // Torrent streaming (TorrentPreferences.kt:18-26).
  await put(TorrentKeys.enabled, p.boolean('pref_torrent_streaming'));
  await put(TorrentKeys.requireVpn, p.boolean('pref_torrent_require_vpn'));
  await put(TorrentKeys.cacheGb, switch (p.integer('pref_torrent_cache_gb')) {
    final int gb when gb > 0 => gb,
    _ => null,
  });
  await put(TorrentKeys.acknowledged, p.boolean('torrent_warning_seen'));

  // Discover, Schedule and the media onboarding (DiscoverLayout.kt:78-98): the same names and shapes.
  await put(DiscoverKeys.order, p.string('pref_discover_order'));
  await put(DiscoverKeys.hidden, p.stringSet('pref_discover_hidden'));
  await put(DiscoverKeys.adult, p.boolean('pref_discover_adult'));
  await put(
    DiscoverKeys.browseSegment,
    p.integer('pref_discover_browse_segment'),
  );
  await put(
    DiscoverKeys.scheduleLibraryOnly,
    p.boolean('pref_schedule_library_only'),
  );
  await put(DiscoverKeys.onboarded, p.boolean('media_onboarded'));
  await put(DiscoverKeys.chipCoachShown, p.boolean('media_chip_coach'));

  // Novels (NovelPreferences.kt).
  const sorts = {'TITLE', 'LAST_READ', 'DATE_ADDED', 'UNREAD'};
  final sort = p.string('pref_novels_library_sort');
  if (sort != null && sorts.contains(sort)) {
    await put(s('novel_library_sort'), _camel(sort));
  }
  await put(
    l('novels_hidden_sources'),
    p.stringSet('pref_novels_hidden_sources'),
  );
  await put(
    s('novel_reader_settings_v2'),
    p.string('pref_novels_reader_settings_v2'),
  );
  await put(
    StringKey('novel_reader_profiles', SettingKind.string, '[]', synced: false),
    p.string('pref_novels_reader_profiles'),
  );
  await put(
    b('novel_reader_continuous'),
    p.boolean('pref_novels_reader_continuous'),
  );
  await put(i('novel_reader_wpm'), p.integer('pref_novels_reader_wpm'));
  // NovelPreferences.kt:52-53 and the measured reading speed (words as a float, milliseconds as a long).
  await put(dbl('novel_read_words'), p.decimal('pref_novels_pace_words'));
  await put(i('novel_read_ms'), p.integer('pref_novels_pace_ms'));
  // "Covers: Catalog first" (a private set of source ids), and the PDF view of every book.
  await put(
    l('novel_catalog_first_sources'),
    p.stringSet('novels_cover_catalog_first'),
  );
  await put(s('yorin.pdf.view'), p.string('pref_novels_pdf_view'));
  await _novelsPerTitle(p, titleIds, put, s);

  await _reader(p, titleIds, put, b, i);
  await _library(p, titleIds, put, b, i, s, l);
  await _browseAndApp(p, put, b, i, s, l);
  await _mediaPerTitle(p, titleIds, put, b);

  // The raw copy of everything, and the trusted extensions for the host.
  final raw = rawCopyOf(file);
  if (raw.isNotEmpty && !store.isSet(LegacyExtraKeys.rawPrefs)) {
    await store.set(
      LegacyExtraKeys.rawPrefs,
      jsonEncode({
        for (final k in raw.keys.toList()..sort()) k: _jsonValue(raw[k]!),
      }),
    );
    applied.add(LegacyExtraKeys.rawPrefs.name);
  }
  final trusted = parseTrustedExtensions(p.stringSet('trusted_extensions'));
  if (trusted.isNotEmpty) {
    await store.set(
      LegacyExtraKeys.pendingTrusted,
      {...store.get(LegacyExtraKeys.pendingTrusted), ...trusted}.toList(),
    );
    applied.add(LegacyExtraKeys.pendingTrusted.name);
  }
  return applied;
}

typedef _Put = Future<void> Function<T extends Object>(
  SettingKey<T> key,
  T? value,
);

/// The Anime and Movies & TV library (MediaPreferences.kt:121-221, MediaLibraryDisplayPrefs.kt). Native keeps most
/// options per mode (`..._ANIME`, `..._MOVIES_TV`) with the old app-wide key as the fallback; this app keeps one set,
/// so Anime's value wins, then Movies & TV's, then the old app-wide one.
Future<void> _mediaLibrary(
  _Prefs p,
  _Put put,
  BoolKey Function(String, [bool]) b,
  StringKey Function(String) s,
) async {
  const suffixes = ['_ANIME', '_MOVIES_TV', ''];
  T? firstOf<T>(String base, T? Function(String key) read) {
    for (final suffix in suffixes) {
      final v = read('$base$suffix');
      if (v != null) return v;
    }
    return null;
  }

  // Sort and its direction come from the same mode. `MediaLibrarySort` TITLE, LAST_WATCHED, DATE_ADDED and
  // NEW_EPISODES have a Flutter name; UNWATCHED_EPISODES has none.
  const sortNames = {
    'TITLE': 'title',
    'LAST_WATCHED': 'lastWatched',
    'DATE_ADDED': 'dateAdded',
    'NEW_EPISODES': 'newEpisodes',
  };
  for (final suffix in suffixes) {
    final name = sortNames[p.string('pref_media_library_sort$suffix')];
    if (name == null) continue;
    await put(MediaLibraryKeys.sort, name);
    // `descending`: flipped from the natural order, which is what Flutter's `reversed` means.
    await put(
      MediaLibraryKeys.reversed,
      p.boolean('pref_media_library_sort_desc$suffix'),
    );
    break;
  }
  await put(
    MediaLibraryKeys.continueWatching,
    firstOf('pref_media_library_continue', p.boolean),
  );
  await put(
    MediaLibraryKeys.counts,
    firstOf('pref_media_library_counts', p.boolean),
  );
  await put(
    MediaLibraryKeys.groupSeasons,
    firstOf('pref_media_library_group_seasons', p.boolean),
  );
  // `MediaDisplayMode` as Flutter's layout code (0 list, 1 compact, 2 comfortable, 3 cover only).
  await put(
    MediaLibraryKeys.layout,
    firstOf(
      'pref_media_library_display',
      (k) => const {
        'LIST': 0,
        'COMPACT_GRID': 1,
        'COMFORTABLE_GRID': 2,
        'COVER_ONLY_GRID': 3,
      }[p.string(k)],
    ),
  );
  // `MediaCategoryLayout.index`: sections 0, tabs 1, title only 2 (native offers Tabs and Sections).
  await put(
    MediaLibraryKeys.categoryLayout,
    firstOf(
      'pref_media_library_category_layout',
      (k) => const {'Sections': 0, 'Tabs': 1, 'TitleOnly': 2}[p.string(k)],
    ),
  );
  // The posters' new-episode badge (hidden 0, dot 1, count 2) and the download badge.
  final unwatched = firstOf('pref_media_library_badge_unwatched', p.boolean);
  await put(
    MediaLibraryKeys.newBadge,
    unwatched == null ? null : (unwatched ? 2 : 0),
  );
  await put(
    MediaLibraryKeys.downloadBadge,
    firstOf('pref_media_library_badge_downloads', p.boolean),
  );
  // Library › source filter per mode: `all`, `addons` or a server's source id (Flutter writes `server:<id>`).
  for (final mode in const {
    'ANIME': LibraryMode.anime,
    'MOVIES_TV': LibraryMode.moviesTV,
  }.entries) {
    final raw = p.string('pref_media_library_source_${mode.key}');
    final id = raw == null ? null : int.tryParse(raw);
    await put(
      MediaLibraryKeys.source(mode.value),
      raw == 'all' || raw == 'addons'
          ? raw
          : (id == null ? null : 'server:$id'),
    );
  }
  // The Episodes tab defaults (EpisodeDisplay.encode, the same `d=0;g=0;...` text), the season row.
  await put(
    s('pref_media_episode_display'),
    p.string('pref_media_episode_display'),
  );
  await put(
    b('anime.seasons.showExtras'),
    p.boolean('pref_media_anime_season_extras'),
  );
  final cards = p.boolean('pref_media_season_cards');
  await put(
    s('media.seasons.style'),
    cards == null ? null : (cards ? 'cards' : 'tabs'),
  );
}

/// Per-novel settings, for the novels whose new id is known: the reader settings of a title that has its own
/// (`pref_novels_reader_settings_v2_<id>`, JSON) and the PDF's fit and zoom (`novels_pdf_book_<id>`, JSON).
Future<void> _novelsPerTitle(
  _Prefs p,
  LegacyTitleIds ids,
  _Put put,
  StringKey Function(String) s,
) async {
  if (ids.novelIds.isEmpty) return;
  for (final (name, value) in p.matching(
    RegExp(r'^pref_novels_reader_settings_v2_(\d+)$'),
  )) {
    final id =
        ids.novelIds[int.parse(name.substring(name.lastIndexOf('_') + 1))];
    if (id != null && value is String && value.isNotEmpty) {
      await put(s('novel_reader_settings_v2_$id'), value);
    }
  }
  for (final (name, value) in p.matching(RegExp(r'^novels_pdf_book_(\d+)$'))) {
    final id =
        ids.novelIds[int.parse(name.substring(name.lastIndexOf('_') + 1))];
    if (id != null && value is String && value.isNotEmpty) {
      await put(s('yorin.pdf.book.$id'), value);
    }
  }
}

/// The reader (ReaderPreferences.kt). Most keys keep their native name here (`reader_android_options.dart` and
/// `reader_settings.dart` were written to carry them); the rest are converted below.
Future<void> _reader(
  _Prefs p,
  LegacyTitleIds ids,
  _Put put,
  BoolKey Function(String, [bool]) b,
  IntKey Function(String, [int]) i,
) async {
  // Page display, filters and gestures: same name, same value.
  await put(ReaderKeys.scaleType, p.integer('pref_image_scale_type_key'));
  await put(ReaderKeys.zoomStart, p.integer('pref_zoom_start_key'));
  await put(ReaderKeys.cropBorders, p.boolean('crop_borders'));
  await put(ReaderKeys.cropBordersWebtoon, p.boolean('crop_borders_webtoon'));
  await put(ReaderKeys.navigateToPan, p.boolean('navigate_pan'));
  await put(ReaderKeys.doubleTapSpeed, p.integer('pref_double_tap_anim_speed'));
  await put(
    ReaderKeys.customBrightness,
    p.boolean('pref_custom_brightness_key'),
  );
  await put(ReaderKeys.brightness, p.integer('custom_brightness_value'));
  await put(ReaderKeys.colorFilter, p.boolean('pref_color_filter_key'));
  await put(ReaderKeys.colorFilterValue, p.integer('color_filter_value'));
  await put(ReaderKeys.colorFilterMode, p.integer('color_filter_mode'));
  await put(ReaderKeys.grayscale, p.boolean('pref_grayscale'));
  await put(ReaderKeys.invertedColors, p.boolean('pref_inverted_colors'));
  await put(ReaderKeys.longTapActions, p.boolean('reader_long_tap'));
  await put(ReaderKeys.showPageSlider, p.boolean('reader_show_page_slider'));
  await put(
    ReaderKeys.showChapterButtons,
    p.boolean('reader_show_chapter_buttons'),
  );
  await put(
    ReaderKeys.showRotationLock,
    p.boolean('reader_show_rotation_lock'),
  );
  await put(ReaderKeys.showCropButton, p.boolean('reader_show_crop_button'));
  await put(
    ReaderKeys.webtoonWideSidePadding,
    p.integer('webtoon_wide_side_padding'),
  );
  await put(ReaderKeys.autoScrollSpeed, p.integer('auto_scroll_speed'));
  await put(ReaderKeys.autoPageInterval, p.integer('auto_page_interval'));
  // Renamed in this app: webtoon page gap, hide controls, enhance, "show tap zones on open", the overlay hints.
  await put(ReaderKeys.webtoonPageGap, p.integer('webtoon_page_gap'));
  await put(
    ReaderKeys.hideControlsWhenScrolling,
    p.boolean('reader_hide_controls_on_scroll'),
  );
  await put(ReaderKeys.enhancePages, p.boolean('pref_reader_enhance'));
  await put(
    SettingKeys.readerShowTapZonesOnOpen,
    p.boolean('reader_navigation_overlay_on_start'),
  );
  await put(
    SettingKeys.showNavigationOverlayNewUser,
    p.boolean('reader_navigation_overlay_new_user'),
  );
  await put(
    SettingKeys.overlayNewUserWebtoon,
    p.boolean('reader_navigation_overlay_new_user'),
  );
  // Page background: native WHITE 0, BLACK 1, GRAY 2, AUTOMATIC 3; J2K (this app) 0 white, 1 black, 2 smart, 3 gray.
  await put(SettingKeys.readerBackground, switch (p.integer(
    'pref_reader_theme_key',
  )) {
    0 => 0,
    1 => 1,
    2 => 3,
    3 => 2,
    _ => null,
  });
  // Orientation: native stores `ReaderOrientation.flagValue` (the code shifted by 3); REVERSE_PORTRAIT has none.
  final orientation = p.integer('pref_default_orientation_type_key');
  await put(
    ReaderKeys.orientation,
    orientation == null || orientation & ~0x38 != 0 || (orientation >> 3) > 5
        ? null
        : orientation >> 3,
  );
  // `DualPageView` NEVER/ALWAYS/WIDE as the page layout (single, dual, automatic).
  await put(
    ReaderKeys.pageLayout,
    const {'NEVER': 0, 'ALWAYS': 1, 'WIDE': 2}[p.string('pref_dual_page_view')],
  );
  // Regular or Minimal controls, and the Minimal layout (kept under app-state keys on native).
  await put(
    ReaderKeys.overlayStyle,
    const {'REGULAR': 'regular', 'MINIMAL': 'minimal'}[p.string(
      'reader_style',
    )],
  );
  await put(
    ReaderKeys.minimalSliderSide,
    p.string('reader_minimal_slider_side'),
  );
  await put(
    ReaderKeys.minimalSliderPlacement,
    p.string('reader_minimal_slider_placement'),
  );
  final buttonsSide = p.string('reader_minimal_buttons_side');
  await put(
    ReaderKeys.minimalButtonsSide,
    buttonsSide == null || buttonsSide.isEmpty ? null : buttonsSide,
  );
  final buttons = p.string('reader_minimal_buttons');
  if (buttons != null) {
    // Comma separated `MinimalAction.id`s, the same names Flutter's `MinimalButtonKind` has.
    await put(ReaderKeys.minimalButtons, [
      for (final id in buttons.split(','))
        if (id.trim().isNotEmpty) id.trim(),
    ]);
  }
  // The shortcuts button's gestures: `ReaderShortcut` names as Flutter's `ShortcutAction` names.
  final shortcuts = <String>[];
  for (final gesture in const {
    'longPress': 'reader_shortcut_long_press',
    'doubleTap': 'reader_shortcut_double_tap',
    'swipeRight': 'reader_shortcut_swipe_right',
    'swipeLeft': 'reader_shortcut_swipe_left',
  }.entries) {
    final action = p.string(gesture.value);
    if (action != null) {
      // Native `STYLED_SCREENSHOT` is `stylisedScreenshot` here.
      final name = action == 'STYLED_SCREENSHOT' ? 'stylisedScreenshot' : _camel(action);
      shortcuts.add('${gesture.key}=$name');
    }
  }
  await put(ReaderKeys.shortcuts, shortcuts.isEmpty ? null : shortcuts);
  const shotLayouts = {'FOOTER': 'footer', 'CHIP': 'chip'};
  await put(
    StringKey(
      'reader_shot_layout',
      SettingKind.string,
      'footer',
      synced: false,
    ),
    shotLayouts[p.string('reader_shot_layout')],
  );

  // The Android reader options (ReaderAndroidKeys): same names.
  await put(ReaderAndroidKeys.landscapeZoom, p.boolean('landscape_zoom'));
  await put(
    ReaderAndroidKeys.verticalNavigator,
    p.stringSet('pref_vertical_navigator'),
  );
  await put(
    ReaderAndroidKeys.verticalNavigatorOnLeft,
    p.boolean('pref_vertical_navigator_on_left'),
  );
  await put(
    ReaderAndroidKeys.verticalNavigatorHeight,
    p.integer('pref_vertical_navigator_height'),
  );
  await put(
    ReaderAndroidKeys.showReadingMode,
    p.boolean('pref_show_reading_mode'),
  );
  await put(ReaderAndroidKeys.showPagePill, p.boolean('reader_show_page_pill'));
  await put(ReaderAndroidKeys.hideThreshold, p.string('reader_hide_threshold'));
  await put(ReaderAndroidKeys.flash, p.boolean('pref_reader_flash'));
  await put(
    ReaderAndroidKeys.flashDuration,
    p.integer('pref_reader_flash_duration'),
  );
  await put(
    ReaderAndroidKeys.flashInterval,
    p.integer('pref_reader_flash_interval'),
  );
  await put(ReaderAndroidKeys.flashColor, p.string('pref_reader_flash_mode'));
  await put(ReaderAndroidKeys.drawUnderCutout, p.boolean('cutout_short'));
  await put(
    ReaderAndroidKeys.webtoonDoubleTapZoom,
    p.boolean('pref_enable_double_tap_zoom_webtoon'),
  );
  await put(ReaderAndroidKeys.skipRead, p.boolean('skip_read'));
  await put(ReaderAndroidKeys.skipFiltered, p.boolean('skip_filtered'));
  await put(ReaderAndroidKeys.skipDuplicate, p.boolean('skip_dupe'));
  await put(ReaderAndroidKeys.dualPageSplit, p.boolean('pref_dual_page_split'));
  await put(
    ReaderAndroidKeys.dualPageInvert,
    p.boolean('pref_dual_page_invert'),
  );
  await put(ReaderAndroidKeys.volumeKeys, p.boolean('reader_volume_keys'));
  await put(
    ReaderAndroidKeys.volumeKeysInverted,
    p.boolean('reader_volume_keys_inverted'),
  );
  await put(
    ReaderAndroidKeys.pageTransitions,
    p.boolean('pref_enable_transitions_key'),
  );
  await put(
    ReaderAndroidKeys.folderPerManga,
    p.boolean('create_folder_per_manga'),
  );
  await put(
    ReaderAndroidKeys.disallowNonAscii,
    p.boolean('disallow_non_ascii_filenames'),
  );
  // Fullscreen, chapter transitions, Wi-Fi only loading and the long strip's own options: native names, native
  // defaults (an absent key keeps the Flutter default, which is the same).
  await put(ReaderAndroidKeys.fullscreen, p.boolean('fullscreen'));
  await put(
    ReaderAndroidKeys.alwaysShowChapterTransition,
    p.boolean('always_show_chapter_transition'),
  );
  await put(
    ReaderAndroidKeys.loadAheadOnlyOverWifi,
    p.boolean('pref_reader_load_ahead_only_over_wifi'),
  );
  await put(
    ReaderAndroidKeys.dualPageRotate,
    p.boolean('pref_dual_page_rotate'),
  );
  await put(
    ReaderAndroidKeys.dualPageRotateInvert,
    p.boolean('pref_dual_page_rotate_invert'),
  );
  await put(
    ReaderAndroidKeys.dualPageSplitWebtoon,
    p.boolean('pref_dual_page_split_webtoon'),
  );
  await put(
    ReaderAndroidKeys.dualPageInvertWebtoon,
    p.boolean('pref_dual_page_invert_webtoon'),
  );
  await put(
    ReaderAndroidKeys.dualPageRotateWebtoon,
    p.boolean('pref_dual_page_rotate_webtoon'),
  );
  await put(
    ReaderAndroidKeys.dualPageRotateInvertWebtoon,
    p.boolean('pref_dual_page_rotate_invert_webtoon'),
  );
  await put(
    ReaderAndroidKeys.webtoonDisableZoomOut,
    p.boolean('webtoon_disable_zoom_out'),
  );
  await put(
    ReaderAndroidKeys.invertTappingWebtoon,
    p.string('reader_tapping_inverted_webtoon'),
  );

  // Auto-scroll levels set while reading a series: native `id=level,id=level` by old manga id, here a JSON object by
  // the new id.
  final speeds = p.string('auto_scroll_series_speeds');
  if (speeds != null && speeds.isNotEmpty && ids.mangaIds.isNotEmpty) {
    final mapped = <String, int>{};
    for (final entry in speeds.split(',')) {
      final parts = entry.split('=');
      final id = parts.length == 2
          ? ids.mangaIds[int.tryParse(parts[0])]
          : null;
      final level = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (id != null && level != null) mapped['$id'] = level.clamp(1, 10);
    }
    await put(
      ReaderKeys.seriesAutoScrollSpeeds,
      mapped.isEmpty ? null : jsonEncode(mapped),
    );
  }
}

/// The manga library, updates, downloads, tracking, habits and the account switches that have a Flutter setting.
Future<void> _library(
  _Prefs p,
  LegacyTitleIds ids,
  _Put put,
  BoolKey Function(String, [bool]) b,
  IntKey Function(String, [int]) i,
  StringKey Function(String) s,
  StringsKey Function(String) l,
) async {
  // LibraryPreferences.kt: details page and downloads switches that exist here under their own names.
  await put(AppSettingKeys.personalRows, p.boolean('details_personal_box'));
  await put(AppSettingKeys.suggestions, p.boolean('details_more_like_this'));
  await put(
    b('details.moreLikeThisExpanded', true),
    p.boolean('details_more_like_this_expanded'),
  );
  await put(AppSettingKeys.englishTitles, p.boolean('pref_english_titles'));
  await put(
    DownloadKeys.downloadAhead,
    p.integer('auto_download_while_reading'),
  );

  // LibraryExtras.kt: the Library home sections (`Summary`... as `summary`..., SmartShelves has no Flutter section),
  // Up next, stalled series, tracker badges and the category layout (Tabs, Sections or TitleOnly is two booleans here).
  String? section(String name) => switch (name) {
    'Summary' => 'summary',
    'ContinueReading' => 'continueReading',
    'UpNext' => 'upNext',
    'Queue' => 'queue',
    _ => null,
  };
  final order = p.string('library_sections_order');
  if (order != null && order.isNotEmpty) {
    await put(
      AppSettingKeys.librarySectionsOrder,
      [for (final n in order.split(',')) ?section(n.trim())].join(','),
    );
  }
  final enabled = p.stringSet('library_sections_enabled');
  if (enabled != null) {
    await put(
      AppSettingKeys.librarySectionsEnabled,
      [for (final n in enabled) ?section(n)].join(','),
    );
  }
  await put(AppSettingKeys.upNextDays, p.integer('library_up_next_days'));
  final stalledDays = p.integer('library_stalled_days');
  if (stalledDays != null) {
    // 0 turns the badge off; Flutter has a switch and a day count.
    await put(HabitKeys.stalledEnabled, stalledDays > 0);
    if (stalledDays > 0) await put(HabitKeys.stalledDays, stalledDays);
  }
  await put(
    HabitKeys.stalledFilter,
    _triStateOn(p.string('library_filter_stalled')),
  );
  await put(HabitKeys.statusBadges, p.boolean('library_tracker_badges'));
  switch (p.string('library_category_layout')) {
    case 'Tabs':
      await put(SettingKeys.showAllCategories, false);
      await put(SettingKeys.categoryTitleOnly, false);
    case 'Sections':
      await put(SettingKeys.showAllCategories, true);
      await put(SettingKeys.categoryTitleOnly, false);
    case 'TitleOnly':
      await put(SettingKeys.showAllCategories, false);
      await put(SettingKeys.categoryTitleOnly, true);
  }
  await put(
    s('library_smart_categories'),
    p.string('library_smart_categories'),
  );
  await put(
    b('library_hide_covered_default'),
    p.boolean('library_hide_covered_default'),
  );

  // The badges and the button on library covers, and the chapter list's defaults (the same flag bits in both apps).
  for (final name in ['display_language_badge', 'display_continue_reading_button']) {
    await put(b(name), p.boolean(name));
  }
  for (final name in [
    'default_chapter_filter_by_read',
    'default_chapter_filter_by_downloaded',
    'default_chapter_filter_by_bookmarked',
    'default_chapter_sort_by_source_or_number',
    'default_chapter_display_by_name_or_number',
    'default_chapter_sort_by_ascending_or_descending',
  ]) {
    await put(i(name), p.integer(name));
  }

  // Series skipped on "Track your library" ("trackerId:mangaId"), by the ids they have here.
  await put(l('library_tracking_skipped'), switch (p.stringSet('track_library_skipped')) {
    final skips? => [
      for (final skip in skips)
        if (skip.split(':') case [final tracker, final manga])
          if (ids.mangaIds[int.tryParse(manga)] case final id?) '$tracker:$id',
    ],
    null => null,
  });

  // More > Downloaded only, the chapter swipes and the Advanced switches.
  for (final key in [AppSettingKeys.downloadedOnly, AppSettingKeys.autoClearChapterCache, AppSettingKeys.updateLibraryTitles]) {
    await put(key, p.boolean(key.name));
  }
  for (final key in [AppSettingKeys.chapterSwipeRight, AppSettingKeys.chapterSwipeLeft]) {
    await put(key, p.string(key.name));
  }

  // Library update categories: native keeps category ids, this app names (the default category is '').
  if (ids.categoryNames.isNotEmpty) {
    List<String>? names(String key) {
      final set = p.stringSet(key);
      if (set == null) return null;
      return [for (final id in set) ?ids.categoryNames[int.tryParse(id)]];
    }

    await put(
      l('library_update_category_names'),
      names('library_update_categories'),
    );
    await put(
      l('library_update_category_names_exclude'),
      names('library_update_categories_exclude'),
    );
    // "Don't remove on read" categories: native ids, here names.
    await put(
      DownloadKeys.removeExcludeCategoryNames,
      names('remove_exclude_categories'),
    );
  }

  // SourcePreferences.kt: the sources list as a list (LIST) or a grid, content warnings, incognito extensions and the
  // batch migration options (flags: chapters 1, categories 2, the third bit is trackers here and always on native).
  await put(SettingKeys.browseAsList, switch (p.string(
    'pref_display_mode_catalogue',
  )) {
    'LIST' => true,
    'COMPACT_GRID' || 'COMFORTABLE_GRID' || 'COVER_ONLY_GRID' => false,
    _ => null,
  });
  final warnings = p.stringSet('enabled_content_warnings');
  await put(
    SettingKeys.enabledContentWarnings,
    warnings == null
        ? null
        : [
            for (final w in warnings)
              if (const {'SAFE', 'MIXED', 'NSFW'}.contains(w)) w,
          ],
  );
  await put(
    SettingKeys.applyContentWarningsToInstalled,
    p.boolean('apply_content_warnings_to_installed'),
  );
  await put(
    SettingKeys.incognitoExtensions,
    p.stringSet('incognito_extensions'),
  );
  final flags = p.integer('migration_flags');
  await put(BrowseKeys.migrateFlags, flags == null ? null : ((flags & 3) | 4));
  for (final key in [
    BrowseKeys.migrationDeepSearch,
    BrowseKeys.migrationPrioritizeByChapters,
    BrowseKeys.migrationHideUnmatched,
    BrowseKeys.migrationHideWithoutUpdates,
  ]) {
    await put(key, p.boolean(key.name));
  }
  await put(BrowseKeys.migrationSorting, p.string('pref_migration_sorting'));
  await put(BrowseKeys.migrationDirection, p.string('pref_migration_direction'));
  final sources = p.string('migration_sources');
  if (sources != null && sources.isNotEmpty) {
    final sourceIds = [for (final id in sources.split(',')) ?int.tryParse(id)];
    await put(
      BrowseKeys.migrationSources,
      sourceIds.isEmpty ? null : sourceIds.join('/'),
    );
  }

  // UiPreferences.kt and UpdatesPreferences.kt.
  await put(AppSettingKeys.tabletUiMode, switch (p.string('tablet_ui_mode')) {
    final String v
        when const {'AUTOMATIC', 'ALWAYS', 'LANDSCAPE', 'NEVER'}.contains(v) =>
      v,
    _ => null,
  });
  await put(TitlePageSettings.sameKey, p.boolean('title_page_same'));
  await put(
    TitlePageSettings.sharedKey,
    titlePageLayoutFromNative(p.string('title_page_all')),
  );
  for (final kind in const ['manga', 'anime', 'movies', 'books']) {
    await put(
      StringKey('title_page_$kind', SettingKind.string, ''),
      titlePageLayoutFromNative(p.string('title_page_$kind')),
    );
  }
  await put(
    s('group_chapters_updates_type'),
    p.string('group_chapters_updates_type'),
  );
  await put(
    b('group_chapters_updates', true),
    p.boolean('collapse_grouped_updates'),
  );
  // "Show recently added" (UiPreferences.showRecentlyAdded): the same setting as iOS `recents_recently_added`.
  await put(
    RecentsOptionKeys.showRecentlyAdded,
    p.boolean('show_recently_added'),
  );

  // BackupPreferences.kt, NetworkPreferences.kt, TrackPreferences.kt.
  await put(i('backup_interval', 12), p.integer('backup_interval'));
  await put(AppSettingKeys.dohProvider, p.integer('doh_provider'));
  await put(AppSettingKeys.defaultUserAgent, p.string('default_user_agent'));
  await put(AppSettingKeys.verboseLogging, p.boolean('verbose_logging'));
  await put(
    AppSettingKeys.redactHeaders,
    p.boolean('redact_sensitive_headers'),
  );
  // "Update progress after marking as read": ALWAYS is on, NEVER off; ASK is kept in Android's own setting.
  if (p.string('pref_auto_update_manga_on_mark_read') == 'ASK') {
    await put(TrackingKeys.markedAsReadMode, 'ASK');
  }
  await put(TrackingKeys.trackMarkedAsRead, switch (p.string(
    'pref_auto_update_manga_on_mark_read',
  )) {
    'ALWAYS' => true,
    'ASK' || 'NEVER' => false,
    _ => null,
  });
  await put(
    TrackingKeys.libraryTrackingOffered,
    p.stringSet('track_library_offered'),
  );

  // HabitsPreferences.kt (private keys): the PIN unlock and the "Forgot PIN" request, epoch milliseconds.
  await put(HabitKeys.unlockedUntil, p.integer('habits_lock_unlocked_until'));
  await put(
    HabitKeys.resetRequestedAt,
    p.integer('habits_lock_reset_requested_at'),
  );

  // AccountPreferences.kt, FriendsPreferences.kt, SourceHealthPreferences.kt, BasePreferences.kt.
  await put(AccountKeys.enabled, p.boolean('yorin_account_beta'));
  await put(AccountKeys.setupEnabled, p.boolean('yorin_account_sync_setup'));
  await put(AccountKeys.continueOnShare, p.boolean('yorin_continue_on_share'));
  await put(AccountKeys.continueOnShow, p.boolean('continue_on_show'));
  await put(
    b('arena_alerts_overtake', true),
    p.boolean('friends_overtake_alerts'),
  );
  await put(b('arena_alerts_social', true), p.boolean('friends_social_alerts'));
  await put(b('library_show_arena', true), p.boolean('friends_library_banner'));
  await put(
    b('library_show_cards_button', true),
    p.boolean('friends_library_cards_button'),
  );
  await put(
    b('library_show_cards_section', true),
    p.boolean('friends_library_cards'),
  );
  await put(
    AppSettingKeys.sourceHealthChecks,
    p.boolean('source_health_daily_check'),
  );
  await put(
    AppSettingKeys.onboardingCompleted,
    p.boolean('onboarding_complete'),
  );
}

/// Browse (BrowseStylePreferences.kt) and the little app switches.
Future<void> _browseAndApp(
  _Prefs p,
  _Put put,
  BoolKey Function(String, [bool]) b,
  IntKey Function(String, [int]) i,
  StringKey Function(String) s,
  StringsKey Function(String) l,
) async {
  final style = p.string('pref_browse_style');
  await put(
    AppSettingKeys.browseStyle,
    style == 'traditional' || style == 'modern' ? style : null,
  );
  await put(
    BrowseHintKeys.dismissed,
    p.boolean('pref_browse_modern_hint_dismissed'),
  );
  await put(BrowseHintKeys.visits, p.integer('pref_browse_visits'));
  await put(
    BrowseHintKeys.shownAtVisit,
    p.integer('pref_browse_hint_shown_at'),
  );
  // Each mode's Modern Browse layout is the same JSON on both platforms (`pref_browse_layout_<mode>`).
  for (final mode in LibraryMode.values) {
    await put(
      BrowseLayoutKeys.layout(mode),
      p.string('pref_browse_layout_${mode.rawValue}'),
    );
  }
  // "Show in Sources": named differently on native (and kept under app-state keys).
  await put(BrowseKeys.showLastUsed, p.boolean('browse_sources_last_used'));
  await put(BrowseKeys.showPinned, p.boolean('browse_sources_pinned'));
  await put(
    BrowseKeys.groupByLanguage,
    p.boolean('browse_sources_group_by_language'),
  );
  await put(BrowseKeys.showGetMore, p.boolean('browse_sources_get_more'));
  await put(
    BrowseKeys.everyTypeAsTabs,
    p.boolean('browse_sources_every_type_tabs'),
  );
}

/// The per-title media preferences of the titles in [ids]: the Episodes tab's own options and "Watching from: Stremio
/// add-ons". Native's keys carry `mediaKey.hashCode()`, so each candidate `sourceId|url` is hashed and looked up.
Future<void> _mediaPerTitle(
  _Prefs p,
  LegacyTitleIds ids,
  _Put put,
  BoolKey Function(String, [bool]) b,
) async {
  for (final key in ids.mediaKeys) {
    final hash = jvmStringHash(key);
    final display = p.string('pref_media_episode_display_$hash');
    if (display != null && display.isNotEmpty) {
      await put(
        StringKey(
          EpisodeDisplayStore.keyFor(key),
          SettingKind.string,
          '',
          synced: false,
        ),
        display,
      );
    }
    final split = key.indexOf('|');
    final addonsOnly = p.boolean('pref_media_addons_only_$hash');
    if (addonsOnly != null && split > 0) {
      await put(b('media.addonsOnly.${key.substring(split + 1)}'), addonsOnly);
    }
    final extension = p.string('${androidAppStatePrefix}pref_media_watch_extension_$hash');
    if (extension != null && extension.isNotEmpty && split > 0) {
      await put(
        StringKey('media.watchExtension.${key.substring(split + 1)}', SettingKind.string, '', synced: false),
        extension,
      );
    }
  }
  // Titles removed from Continue watching: native `id:hiddenAt`, here JSON by the new id.
  final hidden = <int, int>{};
  for (final entry in p.stringSet('pref_media_continue_hidden') ?? const <String>[]) {
    final parts = entry.split(':');
    final id = parts.length == 2 ? ids.mediaIds[int.tryParse(parts[0])] : null;
    final at = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (id != null && at != null) hidden[id] = at;
  }
  if (hidden.isNotEmpty) {
    await put(MediaLibraryKeys.continueHidden, ContinueWatchingHides(hidden).encode());
  }
  // The server the user last ended up on for a title.
  final labels = <String, String>{
    for (final MapEntry(:key, :value) in ids.mediaByKey.entries)
      if (p.string('pref_media_label_${jvmStringHash(key)}') case final label? when label.isNotEmpty) '$value': label,
  };
  if (labels.isNotEmpty) await put(PlayerSettingKeys.streamMemory, jsonEncode(labels));
}
