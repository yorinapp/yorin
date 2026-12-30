import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/download_settings.dart';
import 'package:yorin/data/importer/legacy_settings.dart';
import 'package:yorin/data/importer/shared_prefs_xml.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/tracking/tracking_options.dart';
import 'package:yorin/features/account/account_state.dart';
import 'package:yorin/features/habits/personal_store.dart';

import 'legacy_fixtures.dart';

void main() {
  late SettingsStore store;

  setUp(() => store = SettingsStore(MemorySettingsBackend()));

  LegacyPreferences prefs() => LegacyPreferences(
    main: SharedPrefsFile(parseSharedPrefsXml(mainPrefsXml)),
    jsRepos: SharedPrefsFile(parseSharedPrefsXml(jsReposXml)),
    account: SharedPrefsFile(parseSharedPrefsXml(accountXml)),
  );

  test('maps the Android preferences to the iOS keys', () async {
    final result = await LegacySettingsImporter(store).apply(prefs());
    expect(store.get(SettingKeys.nightMode), 2);
    expect(store.get(SettingKeys.lightTheme), 'TOKYO_NIGHT');
    expect(store.get(SettingKeys.darkTheme), 'TOKYO_NIGHT');
    expect(store.get(SettingKeys.amoledDark), isTrue);
    expect(store.get(SettingKeys.dateFormat), 'dd/MM/yyyy');
    expect(store.get(SettingKeys.pinnedSources), ['100', '200']);
    expect(store.get(SettingKeys.enabledLanguages), ['en', 'ja']);
    expect(store.get(SettingKeys.lastUsedSource), 100);
    expect(store.get(SettingKeys.libraryLayout), 0);
    // Last read, newest first: Mihon's DESCENDING is J2K's inverted "ascending".
    expect(store.get(SettingKeys.librarySort), 1);
    expect(store.get(SettingKeys.librarySortAscending), isTrue);
    expect(store.get(SettingKeys.unreadBadge), 0);
    expect(store.get(SettingKeys.filterUnread), 1);
    expect(store.get(SettingKeys.filterCompleted), 2);
    expect(store.get(SettingKeys.defaultReadingMode), 4);
    expect(store.get(SettingKeys.invertTapping), 'HORIZONTAL');
    expect(store.get(SettingKeys.libraryUpdateInterval), 12);
    expect(store.get(SettingKeys.libraryUpdateDeviceRestrictions), ['ac', 'wifi']);
    expect(store.get(SettingKeys.downloadNewChapters), isTrue);
    expect(store.get(SettingKeys.useBiometrics), isTrue);
    expect(store.get(SettingKeys.lockAfter), 5);
    expect(store.get(SettingKeys.secureScreen), 'ALWAYS');
    expect(store.get(SettingKeys.extensionRepositories), ['https://js/index.json']);
    expect(store.get(AccountKeys.installId), '2D1B6C1E-0000-4000-8000-000000000001');
    expect(result.applied, contains(SettingKeys.nightMode.name));
  });

  test('settings never touched keep doing what the old app did', () async {
    await LegacySettingsImporter(store).apply(prefs());
    expect(store.get(TrackingKeys.trackMarkedAsRead), isTrue);
    expect(store.get(SettingKeys.libraryUpdateRefreshDetails), isFalse);
    expect(store.get(SettingKeys.keepScreenOn), isFalse);
    expect(store.get(SettingKeys.readerBackground), 1);
    expect(store.get(DownloadKeys.saveAsCbz), isTrue);
    expect(store.get(DownloadKeys.downloadAhead), 0);
    expect(store.get(DownloadKeys.parallelSources), 5);
    // Set in the old app: its value, not the default.
    expect(store.get(SettingKeys.libraryUpdateInterval), 12);
  });

  test('no old settings: nothing is written', () async {
    await LegacySettingsImporter(store).apply(const LegacyPreferences());
    expect(store.isSet(SettingKeys.keepScreenOn), isFalse);
    expect(store.isSet(TrackingKeys.trackMarkedAsRead), isFalse);
  });

  test('the queue, scores, notes and top lists move with Flutter series keys', () async {
    await LegacySettingsImporter(store).apply(prefs(), mangaNotes: {(100, '/title/one'): 'Best arc'});
    expect(jsonDecode(store.get(PersonalKeys.queue)), ['100\n/title/one', '200\n/comic/three']);
    expect(jsonDecode(store.get(PersonalKeys.dailyCounts)), {'100\n/title/one': 3});
    final ratings = jsonDecode(store.get(PersonalKeys.ratings)) as Map;
    expect(ratings['100\n/title/two'], {'score': 8, 'note': ''});
    expect(ratings['100\n/title/one'], {'note': 'Best arc'});
    final lists = jsonDecode(store.get(PersonalKeys.lists)) as List;
    expect(lists.single['name'], 'Favourites');
    expect(lists.single['series'], ['100\n/title/one']);
    expect(lists.single['id'], '00000000-0000-4000-8000-000000000001');
  });

  test('a setting already set here stays, and a second run adds nothing twice', () async {
    await store.set(SettingKeys.nightMode, 1);
    await store.set(PersonalKeys.queue, jsonEncode(['5\n/mine']));
    await LegacySettingsImporter(store).apply(prefs());
    await LegacySettingsImporter(store).apply(prefs());
    expect(store.get(SettingKeys.nightMode), 1);
    expect(jsonDecode(store.get(PersonalKeys.queue)), ['5\n/mine', '100\n/title/one', '200\n/comic/three']);
    expect((jsonDecode(store.get(PersonalKeys.lists)) as List), hasLength(1));
    expect(store.get(SettingKeys.extensionRepositories), ['https://js/index.json']);
  });

  test('conversions', () {
    expect(convertSeriesKey('123:/a:b'), '123\n/a:b');
    expect(convertSeriesKey('nope'), isNull);
    expect(androidTriState('DISABLED'), 0);
    expect(androidThemeToFlutter('MONET'), isNull);
    expect(androidLibrarySortToFlutter('ALPHABETICAL,ASCENDING'), (sort: 0, ascending: true));
    expect(androidLibrarySortToFlutter('UNREAD_COUNT,DESCENDING'), (sort: 3, ascending: false));
    expect(androidLibrarySortToFlutter('DATE_ADDED,ASCENDING'), (sort: 5, ascending: false));
    expect(androidLibrarySortToFlutter('RANDOM,ASCENDING'), isNull);
  });
}
