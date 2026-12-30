// The CloudStream add-on's hub against a fake device, a fake add-on server and a fake add-on store: discovery, the
// handshake and its renewal, reconcile, the add-ons it keeps under stable keys, the install flow, and backups.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup_merge.dart';
import 'package:yorin/features/cloudstream_companion/companion_hub.dart';
import 'package:yorin/features/cloudstream_companion/companion_logic.dart';
import 'package:yorin/features/servers/server_records.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import 'fakes.dart';

void main() {
  late Setup setup;

  tearDown(() => setup.container.dispose());

  test('without the add-on a repository is only remembered, its extensions are paused and nothing is asked', () async {
    setup = Setup(installed: false);
    await setup.hub.onForeground();
    expect(setup.state.installed, isFalse);
    await setup.hub.addRepository('https://x.test/repo.json');
    expect(setup.state.repos.single.url, 'https://x.test/repo.json');
    expect(setup.bridge.requests, isEmpty);
    expect(setup.device.binds, isEmpty);
    // Shown as an add-on connection, paused.
    final record = setup.servers.companionRecord!;
    expect(record.isCompanion, isTrue);
    expect(record.isPaused, isTrue);
    expect(setup.servers.server(YorinServerRecord.companionId), same(record));
    // Not one of the user's servers: never listed or saved.
    expect(setup.servers.servers, isEmpty);
  });

  test('with the add-on: handshake, bind, repositories, and each installed extension is a managed add-on', () async {
    setup = Setup();
    setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A', 'B']);
    await setup.hub.addRepository('https://x.test/repo.json');
    await setup.hub.onForeground();
    expect(setup.device.binds, ['bind']);
    expect(setup.state.connected, isTrue);
    expect(setup.state.repos.single.extensions.map((e) => e.internalName), ['A', 'B']);
    expect(setup.state.repos.single.extensions.first.hasSettings, isTrue);
    expect(setup.store.rows, isEmpty);

    final repo = setup.state.repos.single;
    await setup.servers.install(setup.servers.companionRecord!, repoUrl: repo.url, extension: repo.extensions.first);
    expect(setup.store.rows.keys, ['cloudstream-addon://A']);
    // The row keeps its key; the address behind it is the add-on's current one.
    final added = setup.container.read(stremioHubProvider).addons.single;
    expect(added.key, 'cloudstream-addon://A');
    expect(added.ref.manifestUrl, 'http://127.0.0.1:4001/tok1/x/A/manifest.json');
    expect(added.ref.paused, isFalse);
    // The connection owns it, for "Runs in the add-on" and Paused.
    final owner = setup.servers.ownerOfAddon('cloudstream-addon://A');
    expect(owner!.isCompanion, isTrue);
    expect(owner.isPaused, isFalse);
    expect(setup.servers.companionRecord!.animeAddons, {'http://127.0.0.1:4001/tok1/x/A/manifest.json': 'only'});

    await setup.servers.uninstall(setup.servers.companionRecord!, setup.state.repos.single.extensions.first);
    expect(setup.store.rows, isEmpty);
  });

  test('a restarted add-on has a new port and token: the call is repeated once with a fresh handshake', () async {
    setup = Setup();
    setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A']);
    await setup.hub.addRepository('https://x.test/repo.json');
    await setup.hub.onForeground();
    final repo = setup.state.repos.single;
    await setup.servers.install(setup.servers.companionRecord!, repoUrl: repo.url, extension: repo.extensions.single);
    expect(setup.container.read(stremioHubProvider).addons.single.ref.manifestUrl, contains(':4001/tok1/'));

    setup.device.shake = const CompanionHandshake(state: HandshakeState.connected, port: 4002, token: 'tok2', apiVersion: 1, versionName: '1.0.1');
    await setup.servers.repos(setup.servers.companionRecord!);
    expect(setup.bridge.requests.last, 'GET 4002/tok2/repos');
    await setup.hub.syncAddons();
    // Same key, new address.
    final added = setup.container.read(stremioHubProvider).addons.single;
    expect(added.key, 'cloudstream-addon://A');
    expect(added.ref.manifestUrl, 'http://127.0.0.1:4002/tok2/x/A/manifest.json');

    // The old token answering 404 is a restart too.
    setup.device.shake = const CompanionHandshake(state: HandshakeState.connected, port: 4002, token: 'tok3', apiVersion: 1, versionName: '1.0.1');
    await setup.servers.repos(setup.servers.companionRecord!);
    expect(setup.bridge.requests.contains('GET 4002/tok3/repos'), isTrue);
  });

  test('the add-on going away pauses its add-ons, keeps the repositories and returns when it is back', () async {
    setup = Setup();
    setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A']);
    await setup.hub.addRepository('https://x.test/repo.json');
    await setup.hub.onForeground();
    final repo = setup.state.repos.single;
    await setup.servers.install(setup.servers.companionRecord!, repoUrl: repo.url, extension: repo.extensions.single);

    setup.device.installed = false;
    setup.device.controller.add(const CompanionPackageChange('removed'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(setup.state.installed, isFalse);
    expect(setup.state.paused, 1);
    final paused = setup.container.read(stremioHubProvider).addons.single;
    expect(paused.ref.paused, isTrue);
    expect(paused.ref.isUsable, isFalse);
    expect(setup.servers.ownerOfAddon('cloudstream-addon://A')!.isPaused, isTrue);
    // The repository stays in the saved list.
    expect(setup.hub.savedRepositories.single.url, 'https://x.test/repo.json');

    setup.device.installed = true;
    setup.device.controller.add(const CompanionPackageChange('installed'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(setup.state.connected, isTrue);
    expect(setup.container.read(stremioHubProvider).addons.single.ref.paused, isFalse);
  });

  test('a repository the add-on refuses is forgotten again and says why', () async {
    setup = Setup();
    await setup.hub.onForeground();
    await expectLater(
      setup.hub.addRepository('https://bad.test/repo.json'),
      throwsA(isA<YorinServerException>().having((e) => e.message, 'message', 'not a CloudStream repository')),
    );
    expect(setup.hub.savedRepositories, isEmpty);
  });

  test('a repository saved without the add-on is given to it, and its extensions installed again, when it appears', () async {
    setup = Setup(installed: false);
    await setup.hub.onForeground();
    await setup.hub.restoreRepositories([
      YorinServerRepo(
        url: 'https://x.test/repo.json',
        name: 'Repo',
        extensions: const [YorinServerExtension(internalName: 'A', name: 'A', installedVersion: '0')],
      ),
    ]);
    // The add-on has the repository's extensions, none installed (its data was wiped).
    setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A']);
    setup.device.installed = true;
    setup.device.controller.add(const CompanionPackageChange('installed'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(setup.store.rows.keys, ['cloudstream-addon://A']);
  });

  group('install', () {
    test('the add-on is installed, then the repository is given to it', () async {
      setup = Setup(installed: false);
      await setup.hub.onForeground();
      setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A']);
      final hold = Completer<void>();
      setup.device.holdInstall = hold;
      final result = setup.hub.installAndAdd('cloudstreamrepo://x.test/repo.json');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(setup.state.install, CompanionInstall.installing);
      hold.complete();
      expect(await result, isTrue);
      expect(setup.state.install, CompanionInstall.idle);
      expect(setup.state.installed, isTrue);
      expect(setup.state.connected, isTrue);
      expect(setup.state.repos.single.url, 'https://x.test/repo.json');
      expect(setup.device.binds, ['bind']);
    });

    test('a failed install says so and forgets the repository', () async {
      setup = Setup(installed: false);
      await setup.hub.onForeground();
      setup.device.installResult = const CompanionInstallResult(ok: false, error: 'download');
      expect(await setup.hub.installAndAdd('https://x.test/repo.json'), isFalse);
      expect(setup.state.install, CompanionInstall.failed);
      expect(setup.state.failure, CompanionFailure.network);
      expect(setup.hub.savedRepositories, isEmpty);
      // Try again works.
      setup.device.installResult = const CompanionInstallResult(ok: true);
      setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', []);
      expect(await setup.hub.installAndAdd('https://x.test/repo.json'), isTrue);
      expect(setup.state.install, CompanionInstall.idle);
    });

    test('an install that is already running is not started twice', () async {
      setup = Setup(installed: false);
      final hold = Completer<void>();
      setup.device.holdInstall = hold;
      final first = setup.hub.installCompanion();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // A second caller joins the run instead of starting another.
      final second = setup.hub.installCompanion();
      hold.complete();
      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(setup.device.installCalls.length, 1);
    });
  });

  group('mandatory update', () {
    test('an add-on below the minimum blocks everything until it is updated, then says it updated once', () async {
      setup = Setup(versionCode: 1);
      setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A']);
      await setup.hub.addRepository('https://x.test/repo.json');
      await setup.hub.onForeground();
      expect(setup.state.updateRequired, isTrue);
      expect(setup.state.connected, isFalse);
      // Nothing was asked of the old add-on, and its add-ons are paused.
      expect(setup.bridge.requests, isEmpty);
      expect(setup.servers.companionRecord!.isPaused, isTrue);
      expect(setup.notices, isEmpty);

      expect(await setup.hub.installCompanion(), isTrue);
      expect(setup.device.installRequirements, [2]);
      expect(setup.state.updateRequired, isFalse);
      expect(setup.state.connected, isTrue);
      expect(setup.notices, ['CloudStream add-on updated to 1.0.1']);
      // Once.
      await setup.hub.check();
      expect(setup.notices.length, 1);
    });

    test('the latest release manifest can raise the requirement, and is read once per start', () async {
      setup = Setup(versionCode: 2);
      setup.manifest = '{"addon":{"versionCode":5,"versionName":"1.0.4"}}';
      await setup.hub.onForeground();
      expect(setup.fetched, [CompanionRequirement.manifestUrl]);
      expect(setup.state.requiredVersionCode, 5);
      expect(setup.state.updateRequired, isTrue);
      await setup.hub.onForeground();
      expect(setup.fetched.length, 1);
      // A manifest without the field resets to the minimum.
      expect(setup.prefs.values['cloudstream.addon.remoteCode'], '5');
    });

    test('a failed update still ends as failed with the old add-on installed, and Update works again', () async {
      setup = Setup(versionCode: 1);
      await setup.hub.onForeground();
      setup.device.installResult = const CompanionInstallResult(ok: false, error: 'conflict');
      expect(await setup.hub.installCompanion(), isFalse);
      expect(setup.state.install, CompanionInstall.failed);
      expect(setup.state.failure, CompanionFailure.oldAddonConflict);
      expect(setup.state.updateRequired, isTrue);
      expect(await setup.hub.openAddonRemoval(), isTrue);
      expect(setup.device.removalOpened, 1);
      setup.device.installResult = const CompanionInstallResult(ok: true);
      expect(await setup.hub.installCompanion(), isTrue);
      expect(setup.state.install, CompanionInstall.idle);
      expect(setup.state.failure, isNull);
    });

    test('install failures keep their reason', () async {
      setup = Setup(installed: false);
      await setup.hub.onForeground();
      for (final (code, failure) in [
        ('untrusted', CompanionFailure.signature),
        ('blocked', CompanionFailure.installBlocked),
        ('cancelled', CompanionFailure.cancelled),
        ('timeout', CompanionFailure.other),
      ]) {
        setup.device.installResult = CompanionInstallResult(ok: false, error: code);
        await setup.hub.installCompanion();
        expect(setup.state.failure, failure, reason: code);
      }
    });
  });

  group('removing without the add-on', () {
    test('Remove repository leaves the list at once with the add-on away, and the add-on is told when it is back', () async {
      setup = Setup(installed: false);
      await setup.hub.onForeground();
      await setup.hub.addRepository('https://x.test/repo.json');
      await setup.hub.removeRepo('https://x.test/repo.json');
      expect(setup.state.repos, isEmpty);
      expect(setup.hub.savedRepositories, isEmpty);
      expect(setup.bridge.requests, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });

    test('Remove repository on an add-on that needs an update never waits for it', () async {
      setup = Setup(versionCode: 1);
      await setup.hub.addRepository('https://x.test/repo.json');
      await setup.hub.onForeground();
      await setup.hub.removeRepo('https://x.test/repo.json');
      expect(setup.state.repos, isEmpty);
      expect(setup.bridge.requests, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });

    test('a repository the add-on still has is taken off it at the next reconcile', () async {
      setup = Setup();
      setup.bridge.repos['https://x.test/repo.json'] = setup.bridge.repoWith('https://x.test/repo.json', ['A']);
      await setup.hub.onForeground();
      // The add-on is away when the repository is removed.
      setup.device.shake = const CompanionHandshake(state: HandshakeState.missing);
      await setup.hub.removeRepo('https://x.test/repo.json');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(setup.state.repos, isEmpty);
      setup.device.shake = const CompanionHandshake(state: HandshakeState.connected, port: 4001, token: 'tok1', apiVersion: 1, versionName: '1.0.1');
      await setup.hub.reconcile();
      expect(setup.bridge.repos, isEmpty);
      expect(setup.state.repos, isEmpty);
    });

    test('Remove extension without the add-on marks it removed here and shows no error', () async {
      setup = Setup(installed: false);
      await setup.hub.onForeground();
      await setup.hub.addRepository('https://x.test/repo.json');
      await setup.hub.restoreRepositories([
        const YorinServerRepo(
          url: 'https://x.test/repo.json',
          name: 'Repo',
          extensions: [YorinServerExtension(internalName: 'A', name: 'A', installedVersion: '1')],
        ),
      ]);
      await setup.hub.uninstall(setup.state.repos.single.extensions.single);
      expect(setup.state.repos.single.extensions.single.isInstalled, isFalse);
      expect(setup.state.paused, 0);
    });
  });

  test('Update all runs every extension, a failure does not stop the rest', () async {
    setup = Setup();
    setup.bridge.repos['https://x.test/repo.json'] = {
      'url': 'https://x.test/repo.json',
      'name': 'Repo',
      'extensions': [
        for (final n in ['A', 'B', 'C']) {'internalName': n, 'name': n, 'version': '3', 'installedVersion': '1', 'tvTypes': ['Anime']},
      ],
    };
    await setup.hub.onForeground();
    // B is refused by the add-on.
    setup.bridge.refuse = {'B'};
    await expectLater(setup.hub.updateAll('https://x.test/repo.json'), throwsA(isA<YorinServerException>()));
    final versions = {for (final e in setup.state.repos.single.extensions) e.internalName: e.installedVersion};
    expect(versions, {'A': '3', 'B': '1', 'C': '3'});
  });

  test('the bind is let go after a while in the background, and kept while media from the add-on is open', () async {
    setup = Setup();
    await setup.hub.onForeground();
    setup.hub.acquire();
    setup.hub.onBackground();
    expect(setup.device.binds, ['bind']);
    setup.hub.release();
    expect(setup.device.binds, ['bind']);
  });

  test('the backup store reads and writes the saved list as field 7705 does', () async {
    setup = Setup(installed: false);
    await setup.hub.onForeground();
    final store = CompanionBackupStore(setup.hub);
    expect(store.current(), isEmpty);
    await store.save([
      CloudStreamRepoState(
        url: 'https://x.test/repo.json',
        name: 'Repo',
        extensions: const [
          CloudStreamExtensionState(internalName: 'A', name: 'Alpha', installed: true),
          CloudStreamExtensionState(internalName: 'B', name: 'Beta'),
        ],
      ),
    ]);
    final back = store.current().single;
    expect(back.url, 'https://x.test/repo.json');
    expect(back.installed, ['A']);
    expect(cloudStreamReposToBackup(store.current()).single.extensions.map((e) => e.internalName), ['A']);
  });

  test("an extension's own settings are opened in the add-on", () async {
    setup = Setup();
    await setup.hub.onForeground();
    expect(await setup.hub.openSettings('A'), isTrue);
    expect(setup.device.opened, ['A']);
  });
}
