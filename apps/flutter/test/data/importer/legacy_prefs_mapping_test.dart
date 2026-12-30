import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/tracking/tracking_options.dart';
import 'package:yorin/features/settings/settings_keys.dart';
import 'package:yorin/features/details/chapter_defaults.dart';
import 'package:yorin/features/library/library_settings.dart';
import 'package:yorin/data/downloads/download_settings.dart' show DownloadKeys;
import 'package:yorin/data/importer/legacy_settings_extra.dart';
import 'package:yorin/features/reader/reader_android_options.dart' show ReaderAndroidKeys;
import 'package:yorin/data/importer/shared_prefs_xml.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/setting_value.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/media_library/media_library_state.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart';
import 'package:yorin/features/media_providers/torrent/torrent_settings.dart';
import 'package:yorin/features/media_show/detail/episode_display.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/recents/recents_options.dart' show RecentsOptionKeys;
import 'package:yorin/player/player_settings.dart';

String xml(String body) =>
    '<?xml version="1.0" encoding="utf-8" standalone="yes" ?>\n<map>\n$body\n</map>';

void main() {
  late SettingsStore store;
  setUp(() => store = SettingsStore(MemorySettingsBackend()));

  Future<Set<String>> apply(
    String body, {
    LegacyTitleIds ids = const LegacyTitleIds(),
  }) => applyAndroidExtraSettings(
    store,
    SharedPrefsFile(parseSharedPrefsXml(xml(body))),
    titleIds: ids,
  );

  test('the Recents "Show recently added" switch comes over under the shared key', () async {
    await apply('<boolean name="show_recently_added" value="true" />');
    expect(store.get(RecentsOptionKeys.showRecentlyAdded), isTrue);
  });

  test('the reader options of 0.23.0 come over under their native names, an absent one keeps the native default', () async {
    await apply('''
<boolean name="fullscreen" value="false" />
<boolean name="always_show_chapter_transition" value="false" />
<boolean name="pref_reader_load_ahead_only_over_wifi" value="false" />
<boolean name="pref_dual_page_rotate" value="true" />
<boolean name="pref_dual_page_rotate_invert" value="true" />
<boolean name="pref_dual_page_split_webtoon" value="true" />
<boolean name="pref_dual_page_invert_webtoon" value="true" />
<boolean name="pref_dual_page_rotate_webtoon" value="true" />
<boolean name="webtoon_disable_zoom_out" value="true" />
<string name="reader_tapping_inverted_webtoon">HORIZONTAL</string>
''');
    expect(store.get(ReaderAndroidKeys.fullscreen), isFalse);
    expect(store.get(ReaderAndroidKeys.alwaysShowChapterTransition), isFalse);
    expect(store.get(ReaderAndroidKeys.loadAheadOnlyOverWifi), isFalse);
    expect(store.get(ReaderAndroidKeys.dualPageRotate), isTrue);
    expect(store.get(ReaderAndroidKeys.dualPageRotateInvert), isTrue);
    expect(store.get(ReaderAndroidKeys.dualPageSplitWebtoon), isTrue);
    expect(store.get(ReaderAndroidKeys.dualPageInvertWebtoon), isTrue);
    expect(store.get(ReaderAndroidKeys.dualPageRotateWebtoon), isTrue);
    // Not in the file: the native default, which is this app's default.
    expect(store.get(ReaderAndroidKeys.dualPageRotateInvertWebtoon), isFalse);
    expect(store.get(ReaderAndroidKeys.webtoonDisableZoomOut), isTrue);
    expect(store.get(ReaderAndroidKeys.invertTappingWebtoon), 'HORIZONTAL');
    final bare = SettingsStore(MemorySettingsBackend());
    await applyAndroidExtraSettings(bare, SharedPrefsFile(parseSharedPrefsXml(xml(''))), titleIds: const LegacyTitleIds());
    expect(bare.get(ReaderAndroidKeys.fullscreen), isTrue);
    expect(bare.get(ReaderAndroidKeys.alwaysShowChapterTransition), isTrue);
    expect(bare.get(ReaderAndroidKeys.loadAheadOnlyOverWifi), isTrue);
  });

  test('"Excluded categories" come over by category name', () async {
    await apply(
      '<set name="remove_exclude_categories"><string>0</string><string>3</string><string>9</string></set>',
      ids: const LegacyTitleIds(categoryNames: {0: '', 3: 'Seasonal'}),
    );
    expect(store.get(DownloadKeys.removeExcludeCategoryNames).toSet(), {'', 'Seasonal'});
  });

  test('Keep playing in the background comes over from the Android key', () async {
    await apply('<boolean name="pref_player_background_play" value="true" />');
    expect(store.get(PlayerSettingKeys.backgroundPlay), isTrue);
  });

  test('cover badges and the chapter list defaults come over as they are', () async {
    await apply('''
<boolean name="display_language_badge" value="true" />
<boolean name="display_continue_reading_button" value="true" />
<long name="default_chapter_filter_by_read" value="2" />
<long name="default_chapter_sort_by_source_or_number" value="256" />
<long name="default_chapter_sort_by_ascending_or_descending" value="1" />
''');
    expect(store.get(LibrarySettingKeys.languageBadge), isTrue);
    expect(store.get(LibrarySettingKeys.continueButton), isTrue);
    expect(ChapterDefaults.read(store), 2 | 256 | 1);
  });

  test('Downloaded only, the chapter swipes and Ask before updating trackers come over', () async {
    await apply('''
<boolean name="__APP_STATE_pref_downloaded_only" value="true" />
<boolean name="auto_clear_chapter_cache" value="true" />
<string name="pref_chapter_swipe_start_action">Download</string>
<string name="pref_auto_update_manga_on_mark_read">ASK</string>
''');
    expect(store.get(AppSettingKeys.downloadedOnly), isTrue);
    expect(store.get(AppSettingKeys.autoClearChapterCache), isTrue);
    expect(store.get(AppSettingKeys.chapterSwipeRight), 'Download');
    expect(store.get(TrackingKeys.markedAsReadMode), 'ASK');
  });

  test('JVM String.hashCode', () {
    expect(jvmStringHash('a'), 97);
    expect(jvmStringHash('hello'), 99162322);
    expect(
      jvmStringHash('The quick brown fox jumps over the lazy dog'),
      isNegative,
    );
  });

  test('player enums, units and the ARGB subtitle colour', () async {
    await apply('''
<string name="pref_player_skip_intro">AUTO</string>
<string name="pref_player_skip_outro">BUTTON</string>
<string name="pref_player_resume">START_OVER</string>
<string name="pref_player_play_button">ASK</string>
<string name="pref_player_cellular_streaming">NEVER</string>
<string name="pref_player_fit">STRETCH</string>
<int name="pref_player_watched_percent" value="85" />
<int name="pref_player_subtitle_size" value="150" />
<string name="pref_player_subtitle_weight">BOLD</string>
<int name="pref_player_subtitle_color" value="-1056491443" />
<int name="pref_player_subtitle_bg_opacity" value="40" />
<string name="pref_player_subtitle_outline">SHADOW</string>
<int name="pref_player_subtitle_vertical" value="10" />
<set name="pref_player_subtitle_languages"><string>ja</string><string>en</string><string>zz</string><string>es</string></set>
''');
    expect(store.get(PlayerSettingKeys.skipIntro), 2);
    expect(store.get(PlayerSettingKeys.skipOutro), 1);
    expect(store.get(PlayerSettingKeys.resume), 1);
    expect(
      store.get(IntKey('player_play_press', SettingKind.int, 2, synced: false)),
      0,
    );
    expect(store.get(PlayerSettingKeys.cellularPolicy), 2);
    expect(store.get(PlayerSettingKeys.fit), 2);
    expect(store.get(PlayerSettingKeys.watchedThreshold), closeTo(0.85, 1e-9));
    expect(store.get(PlayerSettingKeys.subtitleSize), closeTo(30, 1e-9));
    expect(store.get(PlayerSettingKeys.subtitleWeight), 3);
    expect(
      store.get(PlayerSettingKeys.subtitleBackgroundOpacity),
      closeTo(0.4, 1e-9),
    );
    expect(store.get(PlayerSettingKeys.subtitleEdge), 3);
    expect(store.get(PlayerSettingKeys.subtitlePosition), closeTo(0.1, 1e-9));
    expect(store.get(PlayerSettingKeys.subtitleLanguages), [
      'en',
      'es',
      'ja',
      'zz',
    ]);
  });

  test('a signed ARGB int finds its palette index', () async {
    // 0xFFFFE14D as Kotlin's Int: -7859.
    await apply(
      '<int name="pref_player_subtitle_color" value="${0xFFFFE14D - 0x100000000}" />',
    );
    expect(store.get(PlayerSettingKeys.subtitleColor), 1);
  });

  test('the legacy subtitle background seeds box and edge only when the new keys are absent', () async {
    await apply('<string name="pref_player_subtitle_background">BOX</string>');
    expect(
      store.get(PlayerSettingKeys.subtitleBackgroundOpacity),
      closeTo(0.6, 1e-9),
    );
    expect(store.get(PlayerSettingKeys.subtitleEdge), 0);
  });

  test(
    'app-state and private prefixes are read, and a value already set stays',
    () async {
      await store.set(DiscoverKeys.adult, false);
      await apply('''
<boolean name="__APP_STATE_media_onboarded" value="true" />
<boolean name="pref_discover_adult" value="true" />
<boolean name="__APP_STATE_torrent_warning_seen" value="true" />
<boolean name="pref_torrent_streaming" value="true" />
<int name="pref_torrent_cache_gb" value="5" />
''');
      expect(store.get(DiscoverKeys.adult), isFalse);
      expect(
        store.get(BoolKey('media_onboarded', SettingKind.bool, false)),
        isTrue,
      );
      expect(store.get(TorrentKeys.acknowledged), isTrue);
      expect(store.get(TorrentKeys.enabled), isTrue);
      expect(store.get(TorrentKeys.cacheGb), 5);
    },
  );

  test(
    'media library: Anime wins over Movies & TV over the old global key',
    () async {
      await apply('''
<string name="pref_media_library_sort">TITLE</string>
<string name="pref_media_library_sort_MOVIES_TV">DATE_ADDED</string>
<boolean name="pref_media_library_sort_desc_MOVIES_TV" value="true" />
<string name="pref_media_library_display_MOVIES_TV">LIST</string>
<boolean name="pref_media_library_badge_unwatched_ANIME" value="true" />
<boolean name="pref_media_library_group_seasons_ANIME" value="true" />
<string name="pref_media_library_source_ANIME">addons</string>
<string name="pref_media_library_source_MOVIES_TV">42</string>
''');
      expect(store.get(MediaLibraryKeys.sort), 'dateAdded');
      expect(store.get(MediaLibraryKeys.reversed), isTrue);
      expect(store.get(MediaLibraryKeys.layout), 0);
      expect(store.get(MediaLibraryKeys.newBadge), 2);
      expect(store.get(MediaLibraryKeys.groupSeasons), isTrue);
    },
  );

  test('reader: renames, theme swap, orientation flags, shortcuts and the minimal buttons', () async {
    await apply('''
<int name="pref_reader_theme_key" value="2" />
<int name="pref_default_orientation_type_key" value="24" />
<string name="pref_dual_page_view">WIDE</string>
<string name="reader_style">MINIMAL</string>
<string name="__APP_STATE_reader_minimal_buttons">rotationLock,cropBorders</string>
<string name="reader_shortcut_long_press">STYLED_SCREENSHOT</string>
<string name="reader_shortcut_double_tap">BOOKMARK_PAGE</string>
<boolean name="reader_hide_controls_on_scroll" value="true" />
<int name="webtoon_page_gap" value="8" />
<string name="auto_scroll_series_speeds">12=8,99=3</string>
''', ids: const LegacyTitleIds(mangaIds: {12: 120}));
    expect(store.get(SettingKeys.readerBackground), 3);
    expect(store.get(ReaderKeys.orientation), 3);
    expect(store.get(ReaderKeys.pageLayout), 2);
    expect(store.get(ReaderKeys.overlayStyle), 'minimal');
    expect(store.get(ReaderKeys.minimalButtons), [
      'rotationLock',
      'cropBorders',
    ]);
    expect(store.get(ReaderKeys.shortcuts), [
      'longPress=stylisedScreenshot',
      'doubleTap=bookmarkPage',
    ]);
    expect(store.get(ReaderKeys.hideControlsWhenScrolling), isTrue);
    expect(store.get(ReaderKeys.webtoonPageGap), 8);
    expect(jsonDecode(store.get(ReaderKeys.seriesAutoScrollSpeeds)), {
      '120': 8,
    });
  });

  test(
    'per-title keys: hashed media keys, novel ids, category names',
    () async {
      const key = '7|/watch/some-title';
      final hash = jvmStringHash(key);
      await apply(
        '''
<string name="pref_media_episode_display_$hash">d=1;g=0;a=0;r=1;w=0;f=0</string>
<boolean name="pref_media_addons_only_$hash" value="true" />
<string name="pref_media_episode_display_1234">d=1;g=1;a=0;r=1;w=0;f=0</string>
<string name="pref_novels_reader_settings_v2_5">{"fontSize":20}</string>
<string name="__PRIVATE_novels_pdf_book_5">{"fit":"width","zoom":1.5}</string>
<string name="pref_novels_reader_settings_v2_6">{"fontSize":11}</string>
<set name="library_update_categories"><string>0</string><string>3</string><string>9</string></set>
''',
        ids: const LegacyTitleIds(
          mediaKeys: [key],
          novelIds: {5: 50},
          categoryNames: {0: '', 3: 'Seasonal'},
        ),
      );
      expect(
        store.get(
          StringKey(
            EpisodeDisplayStore.keyFor(key),
            SettingKind.string,
            '',
            synced: false,
          ),
        ),
        'd=1;g=0;a=0;r=1;w=0;f=0',
      );
      expect(
        store.get(
          BoolKey(
            'media.addonsOnly./watch/some-title',
            SettingKind.bool,
            false,
            synced: false,
          ),
        ),
        isTrue,
      );
      expect(
        store.get(
          StringKey(
            'novel_reader_settings_v2_50',
            SettingKind.string,
            '',
            synced: false,
          ),
        ),
        '{"fontSize":20}',
      );
      expect(
        store.get(
          StringKey(
            'novel_reader_settings_v2_6',
            SettingKind.string,
            '',
            synced: false,
          ),
        ),
        '',
      );
      expect(
        store.get(
          StringKey('yorin.pdf.book.50', SettingKind.string, '', synced: false),
        ),
        contains('width'),
      );
      expect(
        store.get(
          StringsKey(
            'library_update_category_names',
            SettingKind.strings,
            const [],
            synced: false,
          ),
        ),
        ['', 'Seasonal'],
      );
    },
  );

  test(
    'the title page layout enums go from Kotlin names to lower camel case',
    () {
      final out = jsonDecode(
        titlePageLayoutFromNative(
          '{"barStyle":"CONNECTED","iconColor":"THEME","barButtons":["LIBRARY","WEB_VIEW"],"topShare":true}',
        )!,
      ) as Map;
      expect(out['barStyle'], 'connected');
      expect(out['iconColor'], 'theme');
      expect(out['barButtons'], ['library', 'webView']);
      expect(out['topShare'], true);
      expect(titlePageLayoutFromNative('nope'), isNull);
    },
  );

  test('library layout and sections', () async {
    await apply('''
<string name="library_category_layout">TitleOnly</string>
<string name="library_sections_order">Summary,SmartShelves,Queue</string>
<int name="library_stalled_days" value="0" />
<string name="library_filter_stalled">ENABLED_IS</string>
''');
    expect(store.get(SettingKeys.categoryTitleOnly), isTrue);
    expect(store.get(SettingKeys.showAllCategories), isFalse);
  });
}
