// Sign-in restore of Mihon and Aniyomi extensions, as native Android's AndroidSetupDevice does it: the account's
// `repo:mihon-apk:` rows add the repositories, its `ext:mihon-apk:` rows install the extensions from them without
// asking (Android's private installer), and a .tachibk restore brings back the extension repos (106).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/setup/setup_key.dart';
import 'package:yorin/data/account/setup/setup_mirror.dart';
import 'package:yorin/data/account/setup/setup_plan.dart';
import 'package:yorin/data/account/setup/setup_row.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_service.dart';
import 'package:yorin/features/account/setup/mihon_setup_store.dart';
import 'package:yorin/features/account/setup/setup_device.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

const _repo = 'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json';
const _key = '9add655a78e96c4ec7a53ef89dccb557cb5d767489fac5e785d671a5a75d4da2';

/// The extension host: one repository listing two extensions; `install` installs them.
class _Host implements ExtensionHost {
  final calls = <String>[];
  final installed = <Map<String, Object?>>[];

  Map<String, Object?> _ext(String pkg, String lang) => {
        'name': 'Tachiyomi: $pkg',
        'pkg': pkg,
        'apk': '$pkg.apk',
        'apkUrl': 'https://example.org/$pkg.apk',
        'lib': 1.4,
        'libVersion': 1.4,
        'code': 10,
        'versionCode': 10,
        'version': '1.4.10',
        'versionName': '1.4.10',
        'lang': lang,
        'nsfw': 0,
        'sources': const [],
      };

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add(method);
    switch (method) {
      case 'repo':
        return {
          'result': {
            'store': {'indexUrl': args['url'], 'name': 'Keiyoushi', 'signingKey': _key},
            'extensions': [_ext('eu.kanade.tachiyomi.extension.all.mangadex', 'all'), _ext('eu.kanade.tachiyomi.extension.en.asura', 'en')],
          },
        };
      case 'installed':
        return {'result': installed};
      case 'install':
        final pkg = args['pkgName']! as String;
        expect(args['signingKeys'], [_key], reason: 'trusted through the repository key, as native');
        final ext = {
          'pkgName': pkg,
          'name': 'Tachiyomi: $pkg',
          'versionName': '1.4.10',
          'versionCode': 10,
          'libVersion': 1.4,
          'lang': 'all',
          'loaded': true,
          'sources': [
            {'id': '2499283573021220255', 'name': 'MangaDex', 'lang': 'en', 'pkgName': pkg},
          ],
        };
        installed.add(ext);
        return {'result': ext};
      default:
        return {'result': null};
    }
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

void main() {
  late _Host host;
  late List<String> repos;
  late MihonSetupStore store;

  setUp(() {
    host = _Host();
    repos = [];
    store = MihonSetupStore(MihonSetupDeps(
      extensions: MihonExtensions(host, onChanged: () {}),
      repositoryUrls: () => repos,
      rememberRepository: (url) async => repos.add(url),
      forgetRepository: (url) async => repos.remove(url),
    ));
  });

  test('on Android, the account\'s Mihon extensions install without asking (private installer)', () {
    final ext = SetupExt('mihon-apk', 'eu.kanade.tachiyomi.extension.all.mangadex').string!;
    final repo = SetupRepo('mihon-apk', _repo).string!;
    final rows = [
      SetupRow(key: repo, data: {'url': _repo, 'kind': 'manga'}, updatedAt: 1),
      SetupRow(key: ext, data: {'repo_url': _repo, 'name': 'MangaDex'}, updatedAt: 1),
    ];
    final plan = SetupPlan.plan(rows, const SetupLocal(), const SetupPlatform(SetupOs.android, installer: 'private'));
    expect(plan.install, containsAll([repo, ext]));
    expect(plan.needsUser, isEmpty);
    // Without the private installer they would wait for the user ("Install it with Android's installer").
    final system = SetupPlan.plan(rows, const SetupLocal(), const SetupPlatform(SetupOs.android));
    expect(system.needsUser.map((e) => e.key), [ext]);
  });

  test('a repo row adds the repository; an ext row installs the extension from its repository', () async {
    expect(store.handles(const SetupRepo('mihon-apk', _repo)), isTrue);
    expect(store.handles(const SetupExt('aniyomi-apk', 'x')), isTrue);
    expect(store.handles(const SetupExt('yorin-js', 'x')), isFalse);

    final repoRow = SetupRow(key: SetupRepo('mihon-apk', _repo).string!, data: {'url': _repo});
    expect(await store.install(repoRow, const SetupRepo('mihon-apk', _repo), updating: false, mirror: {}), isA<SetupDone>());
    expect(repos, [_repo]);

    const pkg = 'eu.kanade.tachiyomi.extension.all.mangadex';
    final extRow = SetupRow(key: SetupExt('mihon-apk', pkg).string!, data: {'repo_url': _repo, 'name': 'MangaDex'});
    final mirror = {repoRow.key: repoRow};
    expect(await store.install(extRow, const SetupExt('mihon-apk', pkg), updating: false, mirror: mirror), isA<SetupDone>());
    expect(host.calls, contains('install'));
    // Its sources now count as installed, so `source:<id>` rows (pinned, hidden) apply.
    expect(await store.installedSourceIds(), {'2499283573021220255'});

    // Installed already (by the step above, or as a shared app): nothing to do.
    host.calls.clear();
    expect(await store.install(extRow, const SetupExt('mihon-apk', pkg), updating: false, mirror: mirror), isA<SetupDone>());
    expect(host.calls, isNot(contains('install')));
  });

  test('an extension its repository no longer lists fails with native\'s reason; with no repository it is invalid', () async {
    final row = SetupRow(key: SetupExt('mihon-apk', 'gone').string!, data: {'repo_url': _repo});
    final outcome = await store.install(row, const SetupExt('mihon-apk', 'gone'), updating: false, mirror: {});
    expect(outcome, isA<SetupFailed>());
    final noRepo = SetupRow(key: SetupExt('mihon-apk', 'x').string!, data: {});
    expect(await store.install(noRepo, const SetupExt('mihon-apk', 'x'), updating: false, mirror: {}), isA<SetupFailed>());
  });

  test('collect writes the repositories and the extensions they list, as native', () async {
    repos.add(_repo);
    host.installed.add({
      'pkgName': 'eu.kanade.tachiyomi.extension.en.asura',
      'name': 'Tachiyomi: Asura Scans',
      'versionName': '1.4.10',
      'versionCode': 10,
      'lang': 'en',
      'isShared': true,
      'sources': const [],
    });
    final gather = SetupGather();
    await store.collect(gather);
    final keys = gather.items.map((i) => i.key).toList();
    expect(keys, contains(SetupRepo('mihon-apk', _repo).string));
    expect(keys, contains(SetupExt('mihon-apk', 'eu.kanade.tachiyomi.extension.en.asura').string));
    final repoData = gather.items.firstWhere((i) => i.key.startsWith('repo:')).data;
    expect(repoData['signing_key'], _key);
    expect(gather.covered, contains('ext:mihon-apk:'));
  });

  test('an extension the user removed here is a tombstone, and a stale copy of its row never brings it back', () async {
    const pkg = 'eu.kanade.tachiyomi.extension.all.mangadex';
    final extKey = SetupExt('mihon-apk', pkg).string!;
    repos.add(_repo);
    // The account's row, applied here earlier: the mirror holds it.
    final mirror = SetupMirror(MemorySetupMirrorStorage());
    mirror.debugFill([
      SetupMirrorEntry(SetupRow(key: extKey, data: {'repo_url': _repo, 'name': 'MangaDex'}, updatedAt: 1000))
        ..held = true
        ..appliedAt = 1000
        ..status = SetupStatus.done,
    ]);
    // The user removes it on the device (nothing installed now); the repository still reads.
    final gather = SetupGather();
    await store.collect(gather);
    final collection = SetupCollection(
      items: gather.items,
      present: gather.present,
      covers: (key) => gather.covered.any(key.startsWith),
    );
    // The extension's tombstone, and the repository row the mirror did not hold yet.
    expect(mirror.collect(collection, now: 5000), 2);
    expect(mirror.entries[extKey]!.row.deleted, isTrue);
    expect(mirror.entries[extKey]!.dirty, isTrue);

    // The next pull still carries the old live row: the newer tombstone wins and nothing is planned to install.
    mirror.merge([SetupRow(key: extKey, data: {'repo_url': _repo, 'name': 'MangaDex'}, updatedAt: 1000)], firstSync: false, now: 6000);
    expect(mirror.entries[extKey]!.row.deleted, isTrue);
    final plan = SetupPlan.plan(mirror.toPlan(), const SetupLocal(), const SetupPlatform(SetupOs.android, installer: 'private'));
    expect(plan.install, isNot(contains(extKey)));
    expect(host.calls, isNot(contains('install')));
  });

  test('a .tachibk restore adds the backup\'s extension repos the device lacks, once', () {
    final backup = [
      BackupExtensionRepo(indexUrl: _repo, name: 'Keiyoushi', signingKey: _key, contactWebsite: ''),
      BackupExtensionRepo(indexUrl: '$_repo/', name: 'Keiyoushi again', signingKey: _key, contactWebsite: ''),
      BackupExtensionRepo(indexUrl: 'https://example.org/index.min.json', name: 'Other', signingKey: 'k', contactWebsite: ''),
    ];
    expect(extensionReposToRestore(backup, const []), [_repo, 'https://example.org/index.min.json']);
    expect(extensionReposToRestore(backup, ['https://RAW.githubusercontent.com/keiyoushi/extensions/repo/index.min.json']),
        ['https://example.org/index.min.json']);
  });
}
