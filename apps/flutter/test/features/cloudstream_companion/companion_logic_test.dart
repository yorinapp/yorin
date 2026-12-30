// The CloudStream add-on's pure rules, as native's `CloudStreamLinks` and `CloudStreamAddonSync` (unit tests there).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/cloudstream_companion/companion_logic.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';

CompanionAddon addon(String name) => CompanionAddon(internalName: name, name: name, manifestUrl: 'http://127.0.0.1:1/t/x/$name/manifest.json');

YorinServerRepo repo(String url, List<(String, bool)> extensions) => YorinServerRepo(
      url: url,
      name: url,
      extensions: [
        for (final (name, installed) in extensions)
          YorinServerExtension(internalName: name, name: name, installedVersion: installed ? '1' : null),
      ],
    );

void main() {
  requirementTests();
  group('links', () {
    test('a cloudstreamrepo link is the https address of the file; an http(s) link stays', () {
      expect(CloudStreamLinks.isCloudStreamLink('  cloudstreamrepo://example.com/repo.json '), isTrue);
      expect(CloudStreamLinks.httpUrl('cloudstreamrepo://example.com/repo.json'), 'https://example.com/repo.json');
      expect(CloudStreamLinks.httpUrl('cloudstreamrepo:///example.com/r.json'), 'https://example.com/r.json');
      expect(CloudStreamLinks.httpUrl('http://example.com/r.json'), 'http://example.com/r.json');
      expect(CloudStreamLinks.httpUrl('ftp://example.com/r.json'), isNull);
      expect(CloudStreamLinks.httpUrl('cloudstreamrepo://'), isNull);
      expect(CloudStreamLinks.httpUrl('not a link'), isNull);
    });

    test('an entry is for CloudStream when it is a .cs3 file or has CloudStream keys', () {
      expect(CloudStreamLinks.isCloudStreamEntry({'url': 'https://x.test/A.cs3?raw=1'}), isTrue);
      expect(CloudStreamLinks.isCloudStreamEntry({'internalName': 'A'}), isTrue);
      expect(CloudStreamLinks.isCloudStreamEntry({'url': 'https://x.test/A.sky'}), isFalse);
      expect(CloudStreamLinks.isCloudStreamList('[{"url":"a.cs3"}]'), isTrue);
      expect(CloudStreamLinks.isCloudStreamList('[{"url":"a.sky"}]'), isFalse);
      expect(CloudStreamLinks.isCloudStreamList('not json'), isFalse);
    });

    test('plugin lists are resolved against the repository address and capped', () {
      final lists = [for (var i = 0; i < 14; i++) '"p$i.json"'].join(',');
      final found = CloudStreamLinks.pluginLists('https://x.test/dir/repo.json', '{"pluginLists":[$lists]}');
      expect(found.length, 10);
      expect(found.first, 'https://x.test/dir/p0.json');
      expect(CloudStreamLinks.pluginLists('https://x.test/repo.json', '{"pluginLists":["https://y.test/a.json"]}'), ['https://y.test/a.json']);
      expect(CloudStreamLinks.pluginLists('https://x.test/repo.json', '[]'), isEmpty);
    });

    test('a repository is read from its plugin lists; a SkyStream one is not CloudStream', () async {
      final files = {
        'https://x.test/repo.json': '{"name":"My repo","pluginLists":["plugins.json"]}',
        'https://x.test/plugins.json': '[{"internalName":"A","url":"A.cs3"},{"internalName":"B","url":"B.cs3"}]',
        'https://s.test/repo.json': '{"pluginLists":["plugins.json"]}',
        'https://s.test/plugins.json': '[{"packageName":"a","url":"a.sky"}]',
        'https://y.test/plugins.json': '[{"internalName":"C","url":"C.cs3"}]',
      };
      Future<String?> fetch(String url) async => files[url];
      final info = await CloudStreamLinks.read('cloudstreamrepo://x.test/repo.json', fetch);
      expect(info!.name, 'My repo');
      expect(info.extensions, 2);
      expect(info.url, 'https://x.test/repo.json');
      expect(await CloudStreamLinks.read('https://s.test/repo.json', fetch), isNull);
      // A plugin list on its own is a repository named for its host.
      final list = await CloudStreamLinks.read('https://y.test/plugins.json', fetch);
      expect((list!.name, list.extensions), ('y.test', 1));
      expect(await CloudStreamLinks.read('https://missing.test/x.json', fetch), isNull);
    });
  });

  group('add-on sync', () {
    test('keys are stable and tell managed rows apart', () {
      expect(CloudStreamAddonSync.key('Example'), 'cloudstream-addon://Example');
      expect(CloudStreamAddonSync.internalName('cloudstream-addon://Example'), 'Example');
      expect(CloudStreamAddonSync.isManaged('cloudstream-addon://x'), isTrue);
      expect(CloudStreamAddonSync.isManaged('https://example.com/manifest.json'), isFalse);
    });

    test('the plan adds new add-ons, keeps present ones and removes the gone, never touching others', () {
      final plan = CloudStreamAddonSync.plan(
        [addon('A'), addon('B'), addon('A')],
        ['cloudstream-addon://B', 'cloudstream-addon://C', 'https://example.com/manifest.json', 'stremio-secret://h/1'],
      );
      expect(plan.add.map((a) => a.internalName), ['A']);
      expect(plan.keep.map((a) => a.internalName), ['B']);
      expect(plan.remove, ['cloudstream-addon://C']);
    });

    test('extensions the add-on lost are installed again from the saved list', () {
      final saved = [
        repo('r1', [('A', true), ('B', false), ('C', true)]),
        repo('r2', [('D', true)]),
      ];
      final remote = [
        repo('r1', [('A', true), ('B', false), ('C', false)]),
      ];
      expect(CloudStreamAddonSync.toReinstall(saved, remote), [('r1', 'C')]);
    });

    test('paused extensions count the installed ones while the add-on is away', () {
      final repos = [repo('r', [('A', true), ('B', false), ('C', true)])];
      expect(pausedExtensions(installed: true, connected: true, repos: repos), 0);
      expect(pausedExtensions(installed: true, connected: false, repos: repos), 2);
      expect(pausedExtensions(installed: false, connected: false, repos: repos), 2);
    });

    test('the URL registry answers the current address of a key', () {
      final urls = CloudStreamUrls()..set({'cloudstream-addon://A': 'http://127.0.0.1:9/t/x/A/manifest.json'});
      expect(urls.get('cloudstream-addon://A'), 'http://127.0.0.1:9/t/x/A/manifest.json');
      urls.set(const {});
      expect(urls.get('cloudstream-addon://A'), isNull);
    });
  });
}

void requirementTests() {
  group('CompanionRequirement (native CloudStreamRequirementTest)', () {
    test('reads the add-on version code from the manifest', () {
      expect(CompanionRequirement.parseManifest('{"x":1,"addon":{"versionCode":5,"versionName":"1.0.4"}}'), 5);
      expect(CompanionRequirement.parseManifest('{"addon":{"versionCode":"7"}}'), 7);
    });

    test('a manifest without the field or broken gives null', () {
      for (final body in ['{"version":"1"}', '{"addon":{"versionName":"1"}}', '{"addon":{"versionCode":"x"}}', '{"addon":{"versionCode":0}}', '{"addon":3}', 'not json', '[]']) {
        expect(CompanionRequirement.parseManifest(body), isNull, reason: body);
      }
    });

    test('required is the larger of the minimum and the remote code; nightly uses only the minimum', () {
      expect(CompanionRequirement.required(nightly: false), 2);
      expect(CompanionRequirement.required(nightly: false, remote: 1), 2);
      expect(CompanionRequirement.required(nightly: false, remote: 7), 7);
      expect(CompanionRequirement.required(nightly: true, remote: 9), 2);
    });

    test('an update is required only for an installed older add-on', () {
      expect(CompanionRequirement.updateRequired(1, 2), isTrue);
      expect(CompanionRequirement.updateRequired(2, 2), isFalse);
      expect(CompanionRequirement.updateRequired(3, 2), isFalse);
      expect(CompanionRequirement.updateRequired(null, 2), isFalse);
    });

    test('the manifest is fetched once per start and every six hours', () {
      const hour = 3600 * 1000;
      bool fetch(int now, int at, bool run) => CompanionRequirement.shouldFetch(nowMs: now, fetchedAtMs: at, fetchedThisRun: run);
      expect(fetch(10 * hour, 9 * hour, false), isTrue);
      expect(fetch(10 * hour, 9 * hour, true), isFalse);
      expect(fetch(16 * hour, 10 * hour, true), isTrue);
      expect(fetch(10 * hour, 0, true), isTrue);
      expect(fetch(5 * hour, 10 * hour, true), isTrue);
    });

    test('a failed update with the old add-on still installed is a failure; a first install is done once it is there', () {
      bool ok(bool was, bool now, bool finished, int? code) => CompanionRequirement.installSucceeded(
            wasInstalled: was,
            installedNow: now,
            finishedInstalled: finished,
            versionCode: code,
            requiredVersionCode: 2,
          );
      expect(ok(true, true, false, 1), isFalse);
      expect(ok(true, true, false, 2), isTrue);
      expect(ok(true, true, true, 1), isTrue);
      expect(ok(false, true, false, null), isTrue);
      expect(ok(false, false, false, null), isFalse);
    });
  });

  group('CompanionFailure (native CloudStreamFailureTest)', () {
    test('install error codes read as reasons', () {
      expect(CompanionFailure.ofCode('download'), CompanionFailure.network);
      expect(CompanionFailure.ofCode('untrusted'), CompanionFailure.signature);
      expect(CompanionFailure.ofCode('blocked'), CompanionFailure.installBlocked);
      expect(CompanionFailure.ofCode('conflict'), CompanionFailure.oldAddonConflict);
      expect(CompanionFailure.ofCode('timeout'), CompanionFailure.other);
      expect(CompanionFailure.ofCode(null), isNull);
    });

    test('a closed installer is cancelled, or blocked when Android does not let Yorin install apps', () {
      expect(CompanionFailure.resolve(closedByUser: true, canInstall: true), CompanionFailure.cancelled);
      expect(CompanionFailure.resolve(closedByUser: true, canInstall: false), CompanionFailure.installBlocked);
      expect(CompanionFailure.resolve(closedByUser: false, canInstall: true), CompanionFailure.other);
      expect(CompanionFailure.resolve(recorded: CompanionFailure.signature, closedByUser: true, canInstall: false), CompanionFailure.signature);
    });

    test('the page a failure leads to', () {
      expect(CompanionFailure.installBlocked.action, CompanionFailureAction.openInstallSettings);
      expect(CompanionFailure.oldAddonConflict.action, CompanionFailureAction.openAddonRemoval);
      expect(CompanionFailure.network.action, CompanionFailureAction.none);
    });
  });
}
