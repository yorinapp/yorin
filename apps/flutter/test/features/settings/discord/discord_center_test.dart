import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/settings/discord/discord_center.dart';
import 'package:yorin/features/settings/discord/discord_presence.dart';
import 'package:yorin/features/settings/discord/discord_settings.dart';

class _Bridge implements DiscordBridge {
  bool available = true;
  DiscordAuthResult auth = DiscordAuthTokens(
    DiscordTokens(accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.now().add(const Duration(days: 7))),
  );
  final sent = <DiscordActivity>[];
  int clears = 0;
  int connects = 0;
  int disconnects = 0;
  Object? connectError;
  Object? authorizeError;

  @override
  set onTokenExpiring(void Function()? callback) {}
  @override
  set onDisconnected(void Function()? callback) {}
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<DiscordAuthResult> authorize() async {
    if (authorizeError case final error?) throw error;
    return auth;
  }
  @override
  Future<DiscordAuthResult> refresh(String refreshToken) async => auth;
  @override
  Future<({bool ok, String? name})> connect(String accessToken) async {
    connects++;
    if (connectError case final error?) throw error;
    return (ok: true, name: 'Mako');
  }

  @override
  void disconnect() => disconnects++;
  @override
  Future<double?> send(DiscordActivity activity) async {
    sent.add(activity);
    return null;
  }

  @override
  void clear() => clears++;
}

class _Tokens implements DiscordTokenStore {
  DiscordTokens? tokens;
  @override
  Future<DiscordTokens?> read() async => tokens;
  @override
  Future<void> write(DiscordTokens? value) async => tokens = value;
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Bridge bridge;
  late _Tokens tokens;
  late ProviderContainer container;

  setUp(() async {
    DiscordPresenceCenter.minimumSpacing = const Duration(milliseconds: 40);
    DiscordPresenceCenter.readingDebounce = const Duration(milliseconds: 100);
    DiscordPresenceCenter.pauseLimit = const Duration(milliseconds: 100);
    bridge = _Bridge();
    tokens = _Tokens();
    final store = SettingsStore(MemorySettingsBackend());
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        discordBridgeProvider.overrideWithValue(bridge),
        discordTokenStoreProvider.overrideWithValue(tokens),
        aniListCoverLookupProvider.overrideWithValue((kind, title, id) async => null),
      ],
    );
    await container.read(discordSdkAvailableProvider.future);
    container.read(discordLinkProvider);
    await _settle();
  });

  tearDown(() => container.dispose());

  const manga = DiscordPresenceEvent(kind: DiscordPresenceKind.manga, title: 'Dandadan', episode: 152, page: 8, pageCount: 20, openedAtMs: 1);

  test('without the SDK Discord is unavailable and has no sink', () async {
    final c = ProviderContainer(overrides: [discordBridgeProvider.overrideWithValue(null)]);
    addTearDown(c.dispose);
    expect(c.read(discordLinkProvider), isA<DiscordUnavailable>());
    expect(c.read(discordAvailableProvider), isFalse);
    expect(c.read(discordPresenceSinkProvider), isNull);
    expect(c.read(discordAccountProvider), isNull);
  });

  test('with the SDK: signed out, the row shows, Connect links the account', () async {
    expect(container.read(discordLinkProvider), isA<DiscordSignedOut>());
    expect(container.read(discordAvailableProvider), isTrue);
    await container.read(discordAccountProvider)!.connect();
    final link = container.read(discordLinkProvider);
    expect(link, isA<DiscordLinked>());
    expect((link as DiscordLinked).name, 'Mako');
    expect(tokens.tokens?.accessToken, 'a');
  });

  test('a cancelled sign-in goes back to signed out, a failure shows its message', () async {
    bridge.auth = const DiscordAuthCancelled();
    await container.read(discordAccountProvider)!.connect();
    expect(container.read(discordLinkProvider), isA<DiscordSignedOut>());
    bridge.auth = const DiscordAuthFailed('No network');
    await container.read(discordAccountProvider)!.connect();
    expect((container.read(discordLinkProvider) as DiscordFailed).message, 'No network');
  });

  test('shares only when on and linked, then clears on stop and on disconnect', () async {
    final sink = container.read(discordPresenceSinkProvider)!;
    await container.read(discordAccountProvider)!.connect();
    sink.update(manga);
    await _settle();
    expect(bridge.sent, isEmpty, reason: 'off by default');

    await container.read(boolSettingProvider(DiscordKeys.enabled).notifier).set(true);
    await _settle();
    expect(sink.enabled, isTrue);
    sink.update(manga);
    await _settle();
    expect(bridge.sent.single.details, 'Reading Dandadan');
    expect(bridge.sent.single.state, 'Chapter 152 · page 8/20');

    // The same activity again sends nothing.
    sink.update(manga);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(bridge.sent, hasLength(1));

    sink.stop();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(bridge.clears, 1);

    container.read(discordAccountProvider)!.disconnect();
    expect(container.read(discordLinkProvider), isA<DiscordSignedOut>());
    expect(tokens.tokens, isNull);
  });

  test('a page turn waits for the debounce; the newest event wins', () async {
    final sink = container.read(discordPresenceSinkProvider)!;
    await container.read(discordAccountProvider)!.connect();
    await container.read(boolSettingProvider(DiscordKeys.enabled).notifier).set(true);
    sink.update(manga);
    await _settle();
    expect(bridge.sent, hasLength(1));
    sink.update(
      const DiscordPresenceEvent(kind: DiscordPresenceKind.manga, title: 'Dandadan', episode: 152, page: 9, pageCount: 20, openedAtMs: 1),
      debounced: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(bridge.sent, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(bridge.sent.last.state, 'Chapter 152 · page 9/20');
  });

  test('paused video clears after the pause limit', () async {
    final sink = container.read(discordPresenceSinkProvider)!;
    await container.read(discordAccountProvider)!.connect();
    await container.read(boolSettingProvider(DiscordKeys.enabled).notifier).set(true);
    sink.update(const DiscordPresenceEvent(kind: DiscordPresenceKind.episode, title: 'Frieren', playback: DiscordPlayback.paused));
    await _settle();
    expect(bridge.sent.single.state, 'Paused');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(bridge.clears, 1);
  });

  test('turning presence off clears the profile and lets go of the SDK', () async {
    final sink = container.read(discordPresenceSinkProvider)!;
    await container.read(discordAccountProvider)!.connect();
    await container.read(boolSettingProvider(DiscordKeys.enabled).notifier).set(true);
    sink.update(manga);
    await _settle();
    await container.read(boolSettingProvider(DiscordKeys.enabled).notifier).set(false);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(bridge.clears, 1);
    expect(bridge.disconnects, greaterThan(0));
  });

  test('a saved account is linked at start', () async {
    final c = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
        discordBridgeProvider.overrideWithValue(bridge),
        discordTokenStoreProvider.overrideWithValue(
          _Tokens()..tokens = DiscordTokens(accessToken: 'x', refreshToken: 'y', expiresAt: DateTime(2100)),
        ),
      ],
    );
    addTearDown(c.dispose);
    await c.read(discordSdkAvailableProvider.future);
    c.read(discordLinkProvider);
    await _settle();
    expect(c.read(discordLinkProvider), isA<DiscordLinked>());
  });

  test('a sign-in that throws ends as failed, not stuck connecting', () async {
    bridge.authorizeError = StateError('bridge gone');
    await container.read(discordAccountProvider)!.connect();
    expect(container.read(discordLinkProvider), isA<DiscordFailed>());
  });

  test('a connect that throws is retried by the next update', () async {
    final sink = container.read(discordPresenceSinkProvider)!;
    await container.read(discordAccountProvider)!.connect();
    final enabled = container.read(boolSettingProvider(DiscordKeys.enabled).notifier);
    // Off lets go of the SDK, so the next update connects again.
    await enabled.set(true);
    await enabled.set(false);
    await _settle();
    bridge.connectError = StateError('socket');
    await enabled.set(true);
    sink.update(manga);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(bridge.sent, isEmpty);

    bridge.connectError = null;
    sink.update(
      const DiscordPresenceEvent(kind: DiscordPresenceKind.manga, title: 'Dandadan', episode: 153, page: 1, pageCount: 20, openedAtMs: 1),
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(bridge.sent.single.state, 'Chapter 153 · page 1/20');
  });
}
