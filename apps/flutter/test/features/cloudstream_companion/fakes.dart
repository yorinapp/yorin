// Fakes for the CloudStream add-on's tests: the device, the add-on's local server, the add-on store.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin/features/cloudstream_companion/companion_hub.dart';
import 'package:yorin/features/servers/server_store.dart';
import 'package:yorin/features/servers/yorin_server_hub.dart';
import 'package:yorin/features/stremio/core/stremio_addons.dart';
import 'package:yorin/features/stremio/core/stremio_manifest.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/sources/runtime/http_models.dart';
import 'package:yorin/sources/runtime/runtime_providers.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class FakeDevice implements CloudStreamPlatform {
  FakeDevice({this.installed = true, this.versionCode = 2});
  bool installed;
  int versionCode;
  final installRequirements = <int>[];
  var settingsOpened = 0;
  var removalOpened = 0;
  CompanionHandshake shake = const CompanionHandshake(state: HandshakeState.connected, port: 4001, token: 'tok1', apiVersion: 1, versionName: '1.0.1');
  CompanionInstallResult installResult = const CompanionInstallResult(ok: true);
  final installCalls = <int>[];
  final binds = <String>[];
  final opened = <String>[];
  final controller = StreamController<CompanionEvent>.broadcast();
  Completer<void>? holdInstall;

  @override
  bool get supported => true;
  @override
  Future<CompanionInfo> info() async => CompanionInfo(installed: installed, versionName: installed ? '1.0.1' : null, versionCode: installed ? versionCode : null);
  @override
  Future<CompanionHandshake> handshake() async =>
      installed ? shake : const CompanionHandshake(state: HandshakeState.missing);
  @override
  Future<void> bind() async => binds.add('bind');
  @override
  Future<void> unbind() async => binds.add('unbind');
  @override
  Future<CompanionInstallResult> install({int requiredVersionCode = 0}) async {
    installCalls.add(1);
    installRequirements.add(requiredVersionCode);
    controller.add(const CompanionStage(CompanionInstallStage.installing));
    await holdInstall?.future;
    if (installResult.ok) {
      installed = true;
      if (requiredVersionCode > versionCode) versionCode = requiredVersionCode;
    }
    return installResult;
  }

  @override
  Future<bool> openInstallSettings() async => ++settingsOpened > 0;

  @override
  Future<bool> openAddonRemoval() async => ++removalOpened > 0;

  @override
  Future<bool> openSettings(String internalName) async {
    opened.add(internalName);
    return true;
  }

  @override
  Stream<CompanionEvent> events() => controller.stream;
}

/// The add-on's local server: repositories with extensions, answered under `/<token>/`.
class FakeBridge implements YorinServerHttp {
  FakeBridge(this.device);
  final FakeDevice device;
  final repos = <String, Map<String, Object?>>{};
  final requests = <String>[];

  /// Extensions the add-on refuses to install or update.
  Set<String> refuse = {};

  /// Only this port and token answer; others are refused (an old process) or a 404 (an old token).
  Map<String, Object?> repoWith(String url, List<String> names) => {
        'url': url,
        'name': 'Repo $url',
        'extensions': [
          for (final n in names) {'internalName': n, 'name': n, 'version': 2, 'installedVersion': null, 'tvTypes': ['Anime'], 'hasSettings': true},
        ],
      };

  @override
  Future<Answer> send(SourceHttpRequest request) async {
    final url = request.url;
    requests.add('${request.method} ${url.port}${url.path}');
    final shake = device.shake;
    if (url.port != shake.port) return Answer.unreachable;
    final segments = url.pathSegments;
    if (segments.isEmpty || segments.first != shake.token) return const Answer(404, 'not found');
    final path = segments.skip(1).join('/');
    final body = request.body == null ? null : jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
    switch ((request.method, path)) {
      case ('GET', 'repos'):
        return Answer(200, jsonEncode(repos.values.toList()));
      case ('POST', 'repos'):
        final repoUrl = body!['url']! as String;
        if (repoUrl.contains('bad')) return const Answer(400, '{"error":"not a CloudStream repository"}');
        return Answer(200, jsonEncode(repos.putIfAbsent(repoUrl, () => repoWith(repoUrl, const []))));
      case ('DELETE', 'repos'):
        repos.remove(url.queryParameters['url']);
        return const Answer(200, '{"ok":true}');
      case ('POST', 'extensions/install' || 'extensions/update'):
        if (refuse.contains(body!['internalName'])) return const Answer(500, '{"error":"no"}');
        final repo = repos[body['repoUrl']]!;
        for (final e in (repo['extensions']! as List).cast<Map<String, Object?>>()) {
          if (e['internalName'] == body['internalName']) e['installedVersion'] = e['version'];
        }
        return const Answer(200, '{"ok":true}');
      case ('GET', 'addons'):
        return Answer(
          200,
          jsonEncode([
            for (final repo in repos.values)
              for (final e in (repo['extensions']! as List).cast<Map<String, Object?>>())
                if (e['installedVersion'] != null)
                  {
                    'internalName': e['internalName'],
                    'name': e['name'],
                    'manifestUrl': 'http://127.0.0.1:${shake.port}/${shake.token}/x/${e['internalName']}/manifest.json',
                  },
          ]),
        );
      default:
        if (request.method == 'DELETE' && path.startsWith('extensions/')) {
          final name = path.substring('extensions/'.length);
          for (final repo in repos.values) {
            for (final e in (repo['extensions']! as List).cast<Map<String, Object?>>()) {
              if (e['internalName'] == name) e['installedVersion'] = null;
            }
          }
          return const Answer(200, '{"ok":true}');
        }
        return const Answer(404, 'not found');
    }
  }
}

/// The add-on store, without a database.
class FakeStremioHub extends StremioHubNotifier {
  final rows = <String, String>{};
  var reloads = 0;

  @override
  StremioHubState build() => const StremioHubState(started: true);

  @override
  Future<void> start() async {}

  @override
  Future<StremioAddonPreview> preview(String input) async {
    final name = Uri.parse(input).pathSegments[Uri.parse(input).pathSegments.length - 2];
    final manifest = StremioManifest.parseText(
      '{"id":"app.yorin.cloudstream.$name","name":"$name","version":"1","resources":["catalog","stream"],"types":["movie"],"idPrefixes":["cs3:$name:"]}',
    )!;
    return StremioAddonPreview(url: input, manifest: manifest);
  }

  @override
  Future<void> installManaged(String key, StremioAddonPreview preview) async => rows[key] = preview.manifest.raw;

  @override
  void removeManaged(String key) => rows.remove(key);

  @override
  Future<void> reload() async {
    reloads++;
    final urls = ref.read(cloudStreamUrlsProvider);
    state = StremioHubState(
      started: true,
      addons: [
        for (final MapEntry(:key, :value) in rows.entries)
          InstalledStremioAddon(
            key: key,
            ref: StremioAddonRef(
              manifestUrl: urls.get(key) ?? key,
              manifest: StremioManifest.parseText(value)!,
              position: 0,
              paused: urls.get(key) == null,
            ),
            addedAt: 0,
          ),
      ],
    );
  }
}

class Setup {
  Setup({bool installed = true, int versionCode = 2}) : device = FakeDevice(installed: installed, versionCode: versionCode) {
    bridge = FakeBridge(device);
    prefs = MemoryServerPrefs();
    container = ProviderContainer(
      overrides: [
        cloudStreamPlatformProvider.overrideWithValue(device),
        yorinServerClientProvider.overrideWithValue(YorinServerClient(http: bridge)),
        serverPrefsProvider.overrideWithValue(prefs),
        serverSecretStoreProvider.overrideWithValue(MemoryServerSecretStore()),
        stremioHubProvider.overrideWith(FakeStremioHub.new),
        companionFetchProvider.overrideWithValue((url) async {
          fetched.add(url);
          return manifest;
        }),
        companionNoticeProvider.overrideWithValue(notices.add),
      ],
    );
  }

  final FakeDevice device;

  /// What the release manifest says (null: unreachable), the addresses asked and the notices shown.
  String? manifest;
  final fetched = <String>[];
  final notices = <String>[];
  late final FakeBridge bridge;
  late final MemoryServerPrefs prefs;
  late final ProviderContainer container;

  CloudStreamCompanionHub get hub => container.read(cloudStreamCompanionProvider.notifier);
  CompanionState get state => container.read(cloudStreamCompanionProvider);
  YorinServerHub get servers => container.read(yorinServerHubProvider.notifier);
  FakeStremioHub get store => container.read(stremioHubProvider.notifier) as FakeStremioHub;
}

