// Field 105 (`BackupSourcePreferences`) and the extension parity of a restore: the preferences reach each source's own
// SharedPreferences (native `PreferenceRestorer.restoreSource`, apps/android/.../restore/restorers/PreferenceRestorer.kt),
// and a repository's signing key (106) is kept beside its address.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/backup_service.dart';
import 'package:yorin/data/backup/wire.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show sourcePreferencesJson;
import 'package:yorin/sources/mihon/repository_keys.dart';

const _sources = [
  BackupSourcePreferences(sourceKey: 'source_2499283573021220255', prefs: [
    BackupPreference(key: 'lang', value: BackupStringPreference('es')),
    BackupPreference(key: 'quality', value: BackupIntPreference(-3)),
    BackupPreference(key: 'stamp', value: BackupLongPreference(9000000000)),
    BackupPreference(key: 'ratio', value: BackupFloatPreference(1.5)),
    BackupPreference(key: 'flag', value: BackupBoolPreference(true)),
    BackupPreference(key: 'tags', value: BackupStringSetPreference(['a', 'b'])),
  ]),
  BackupSourcePreferences(sourceKey: 'source_1', prefs: [BackupPreference(key: 'zero', value: BackupFloatPreference(0))]),
];

void main() {
  test('105 survives a round trip, in kotlinx order before the extension repos', () {
    final backup = Backup(sourcePreferences: _sources, extensionRepos: [
      BackupExtensionRepo(indexUrl: 'https://r/index.min.json', name: 'R', signingKey: 'ab12', contactWebsite: ''),
    ]);
    final decoded = Backup.decode(backup.encode());
    expect(decoded.sourcePreferences, _sources);
    expect(decoded.extensionRepos.single.signingKey, 'ab12');
    // Field 105 is written before 106.
    final order = <int>[];
    final r = ProtoReader(backup.encode());
    while (r.next()) {
      order.add(r.field);
      r.skip();
    }
    expect(order, [105, 105, 106]);
  });

  test('a value is read as kotlinx writes it: the class name in 1, the value message in 2', () {
    // PreferenceValue sealed class: field 1 is the serial name, field 2 the message holding `value` in its field 1.
    final value = BackupPreferenceValue.decode(const BackupStringPreference('x').encode());
    expect(value, const BackupStringPreference('x'));
    expect(BackupPreferenceValue.decode(const BackupIntPreference(0).encode()), const BackupIntPreference(0));
    // A class this app does not know is skipped, not a failure.
    expect(BackupPreference.decode(BackupPreference(key: 'k', value: const BackupBoolPreference(true)).encode())!.key, 'k');
  });

  test('the host is given each preference with its type', () {
    final json = sourcePreferencesJson(_sources);
    expect(json.first['sourceKey'], 'source_2499283573021220255');
    final prefs = (json.first['prefs']! as List).cast<Map<String, Object?>>();
    expect([for (final p in prefs) (p['key'], p['type'])], [
      ('lang', 'string'),
      ('quality', 'int'),
      ('stamp', 'long'),
      ('ratio', 'float'),
      ('flag', 'boolean'),
      ('tags', 'stringSet'),
    ]);
    expect(prefs[1]['value'], -3);
    expect(prefs.last['value'], ['a', 'b']);
  });

  test('a restore applies 105 to the sources, and keeps each repository key with its address', () async {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final store = SettingsStore(MemorySettingsBackend());
    final applied = <BackupSourcePreferences>[];
    final service = BackupService(
      db: db,
      codec: const BackupCodec(appId: ShioriExtras.androidAppId),
      settings: store,
      restoresExtensionRepos: true,
      restoreSourcePreferences: (sources) async => applied.addAll(sources),
    );
    await service.restore(Backup(sourcePreferences: _sources, extensionRepos: [
      BackupExtensionRepo(indexUrl: 'https://Repo.example/index.min.json/', name: 'R', signingKey: 'ab12', contactWebsite: ''),
    ]));
    expect(applied, _sources);
    expect(store.get(SettingKeys.localExtensionRepositories), ['https://Repo.example/index.min.json/']);
    // Trusted before the index has ever been read: the host is told the key with the address.
    expect(
      repositoriesForHost(store.get(SettingKeys.localExtensionRepositories), store.get(SettingKeys.localExtensionRepositoryKeys)),
      [
        {'url': 'https://Repo.example/index.min.json/', 'signingKey': 'ab12'},
      ],
    );
  });

  test('without the host (iOS, desktop) a restore leaves 105 alone and still succeeds', () async {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final service = BackupService(db: db, codec: const BackupCodec(appId: ShioriExtras.iosAppId));
    final outcome = await service.restore(Backup(sourcePreferences: _sources));
    expect(outcome.result.sourcePreferences, _sources);
  });

  test('repository keys: kept per address, replaced, pruned with their repository', () {
    var lines = withRepositoryKey(const [], 'https://a.example/index.json', 'k1');
    lines = withRepositoryKey(lines, 'http://A.example/index.json/', 'k2');
    expect(decodeRepositoryKeys(lines), {'https://a.example/index.json': 'k2'});
    lines = withRepositoryKey(lines, 'https://b.example/i.json', 'k3');
    expect(decodeRepositoryKeys(pruneRepositoryKeys(lines, ['https://b.example/i.json'])), {'https://b.example/i.json': 'k3'});
    expect(decodeRepositoryKeys(withRepositoryKey(lines, 'https://b.example/i.json', '')).keys, ['https://a.example/index.json']);
    // A repository with no stored key is told to the host without one.
    expect(repositoriesForHost(['https://c.example/i.json'], lines), [
      {'url': 'https://c.example/i.json'},
    ]);
  });
}
