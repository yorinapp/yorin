import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/settings/advanced_actions.dart';
import 'package:yorin/features/settings/settings_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late YorinDatabase db;
  late MangaRepository repo;
  tearDown(() => db.raw.close());
  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    repo = MangaRepository(db);
  });

  const renamed = SourceManga(url: '', title: 'Renamed by source');

  test('Reset per-series reader settings puts every series on the app reader settings', () {
    final a = repo.save(const MangaRecord(source: 1, url: '/a', title: 'A', favorite: true)).id!;
    final b = repo.save(const MangaRecord(source: 1, url: '/b', title: 'B')).id!;
    repo.setViewerFlags(a, 5);
    repo.setViewerFlags(b, 9);
    repo.resetViewerFlags();
    expect(repo.byId(a)!.viewerFlags, 0);
    expect(repo.byId(b)!.viewerFlags, 0);
  });

  test('a library series keeps its title unless told to follow the source; others always follow it', () {
    final inLibrary = repo.save(const MangaRecord(source: 1, url: '/a', title: 'Mine', favorite: true)).id!;
    repo.updateDetails(inLibrary, renamed, keepTitle: true);
    expect(repo.byId(inLibrary)!.title, 'Mine');
    repo.updateDetails(inLibrary, renamed);
    expect(repo.byId(inLibrary)!.title, 'Renamed by source');

    final browsed = repo.save(const MangaRecord(source: 1, url: '/a2', title: 'Old')).id!;
    repo.updateDetails(browsed, renamed, keepTitle: true);
    expect(repo.byId(browsed)!.title, 'Renamed by source');
  });

  test('the titles switch is the native preference, off by default', () {
    expect(AppSettingKeys.updateLibraryTitles.name, 'pref_update_library_manga_titles');
    expect(AppSettingKeys.updateLibraryTitles.defaultValue, false);
  });

  test('the Android actions call the platform channel and report a failure as false', () async {
    final calls = <String>[];
    const channel = MethodChannel('test/advanced');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'openNotificationSettings') throw PlatformException(code: 'none');
      return call.method == 'clearWebViewData' ? true : null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    const actions = AndroidActions(channel);
    expect(await actions.clearWebViewData(), isTrue);
    await actions.clearWebViewCookies();
    expect(await actions.openNotificationSettings(), isFalse);
    expect(calls, ['clearWebViewData', 'clearWebViewCookies', 'openNotificationSettings']);
  });

  test('Reset per-series reader settings reports success through the provider', () async {
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(c.dispose);
    final id = repo.save(const MangaRecord(source: 1, url: '/a', title: 'A')).id!;
    repo.setViewerFlags(id, 3);
    expect(await c.read(resetViewerFlagsProvider)(), isTrue);
    expect(repo.byId(id)!.viewerFlags, 0);
  });
}
