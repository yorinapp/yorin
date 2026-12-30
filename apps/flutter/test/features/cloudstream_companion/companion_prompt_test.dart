// The prompt flow (docs/cloudstream-companion.md "Behaviour" 1): adding a CloudStream repository without the add-on
// shows the install sheet with its texts; Install downloads and installs it and adds the repository; Not now leaves
// nothing behind; with the add-on the repository is added at once and the banner offers a missing add-on.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/features/cloudstream_companion/companion_hub.dart';
import 'package:yorin/features/cloudstream_companion/companion_ui.dart';
import 'package:yorin/features/servers/server_store.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/sources/runtime/runtime_providers.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import 'fakes.dart';

class _Pages extends MediaHttp {
  const _Pages();

  static const files = {
    'https://x.test/repo.json': '{"name":"My repo","pluginLists":["plugins.json"]}',
    'https://x.test/plugins.json': '[{"internalName":"A","url":"A.cs3"},{"internalName":"B","url":"B.cs3"}]',
  };

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) async {
    final body = files[url];
    return MediaHttpResponse.text(body == null ? 404 : 200, body ?? '');
  }
}

void main() {
  late FakeDevice device;
  late FakeBridge bridge;
  late ProviderContainer container;
  var added = <bool>[];

  Future<void> pump(WidgetTester tester, {required bool installed}) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    device = FakeDevice(installed: installed);
    bridge = FakeBridge(device);
    added = [];
    final palette = AppTheme.tachiyomi.palette(dark: false);
    container = ProviderContainer(
      overrides: [
        cloudStreamPlatformProvider.overrideWithValue(device),
        yorinServerClientProvider.overrideWithValue(YorinServerClient(http: bridge)),
        serverPrefsProvider.overrideWithValue(MemoryServerPrefs()),
        serverSecretStoreProvider.overrideWithValue(MemoryServerSecretStore()),
        serverHttpProvider.overrideWithValue(const _Pages()),
        stremioHubProvider.overrideWith(FakeStremioHub.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          localizationsDelegates: l10nDelegates,
          theme: cupertinoTheme(palette, dark: false),
          home: CupertinoPageScaffold(
            child: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  CupertinoButton(
                    child: const Text('open'),
                    onPressed: () async => added.add(await addCloudStreamRepository(context, ref, 'cloudstreamrepo://x.test/repo.json')),
                  ),
                  const CloudStreamBanner(),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    await container.read(cloudStreamCompanionProvider.notifier).onForeground();
    await tester.pump();
  }

  testWidgets('without the add-on: the sheet says what it is, Install adds the repository', (tester) async {
    await pump(tester, installed: false);
    bridge.repos['https://x.test/repo.json'] = bridge.repoWith('https://x.test/repo.json', ['A', 'B']);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('CloudStream extensions need the CloudStream add-on'), findsOneWidget);
    expect(find.textContaining('A small free add-on runs them for Yorin'), findsOneWidget);
    expect(find.text('My repo'), findsOneWidget);
    expect(find.text('2 extensions'), findsOneWidget);
    expect(find.text('Yorin downloads the add-on (about 20 MB) and Android asks you to install it.'), findsOneWidget);
    expect(find.text('The repository is added. Pick the extensions you want on its page.'), findsOneWidget);
    expect(find.text('Install add-on'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.text('Open source (GPL-3.0) · Not affiliated with CloudStream'), findsOneWidget);
    // Nothing was added or asked of the add-on before Install.
    expect(device.installCalls, isEmpty);

    await tester.tap(find.text('Install add-on'));
    await tester.pumpAndSettle();
    expect(device.installCalls.length, 1);
    expect(added, [true]);
    expect(container.read(cloudStreamCompanionProvider).installed, isTrue);
    expect(container.read(cloudStreamCompanionProvider).repos.single.url, 'https://x.test/repo.json');
    expect(find.text('Install add-on'), findsNothing);
  });

  testWidgets('a failed install keeps the sheet open with the reason, and Not now leaves nothing behind', (tester) async {
    await pump(tester, installed: false);
    device.installResult = const CompanionInstallResult(ok: false, error: 'download');
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install add-on'));
    await tester.pumpAndSettle();
    expect(find.text("The add-on couldn't be installed. Check your connection and try again."), findsOneWidget);
    expect(added, isEmpty);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(added, [false]);
    expect(container.read(cloudStreamCompanionProvider.notifier).savedRepositories, isEmpty);
  });

  testWidgets('with the add-on the repository is added at once, with no sheet', (tester) async {
    await pump(tester, installed: true);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Install add-on'), findsNothing);
    expect(added, [true]);
    expect(bridge.repos.keys, ['https://x.test/repo.json']);
  });

  testWidgets('a link that is not a CloudStream repository is not read as one', (tester) async {
    await pump(tester, installed: true);
    final hub = container.read(cloudStreamCompanionProvider.notifier);
    expect(await hub.readLink('https://nowhere.test/repo.json'), isNull);
    expect(await hub.readLink('https://x.test/repo.json'), isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('the banner offers Install while extensions are paused for lack of the add-on', (tester) async {
    await pump(tester, installed: false);
    final hub = container.read(cloudStreamCompanionProvider.notifier);
    expect(find.text('CloudStream add-on not installed'), findsNothing);
    await hub.restoreRepositories([
      YorinServerRepo(
        url: 'https://x.test/repo.json',
        name: 'Repo',
        extensions: const [
          YorinServerExtension(internalName: 'A', name: 'A', installedVersion: '1'),
          YorinServerExtension(internalName: 'B', name: 'B', installedVersion: '1'),
        ],
      ),
    ]);
    await tester.pump();
    expect(find.text('CloudStream add-on not installed'), findsOneWidget);
    expect(find.text('2 extensions are paused. Your library and progress are kept.'), findsOneWidget);
    bridge.repos['https://x.test/repo.json'] = bridge.repoWith('https://x.test/repo.json', ['A', 'B']);
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(device.installCalls.length, 1);
    expect(find.text('CloudStream add-on not installed'), findsNothing);
  });
}
