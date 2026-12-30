/// Discord Rich Presence (iOS `DiscordPresenceCenter`, `docs/discord-presence.md`): the linked Discord account and
/// the one place that decides when the profile changes. The readers and players hand over what is playing or being
/// read; [DiscordPresence.activity] (the fixture-tested rules) says what to show; this sends it through the Social
/// SDK's platform bridge, never needing a Yorin account.
///
/// Updates go out only on change (play, pause, seek, unit change, a page debounced 15 s), newest wins, at most one per
/// 4 s (Discord allows 5 per 20 s; the SDK's `RetryAfter` is obeyed). No heartbeat: the timestamps run the clock.
/// Closing the player or reader clears it; so does 10 minutes of pause. Off by default, per device.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../domain/media/title_alias_rules.dart';
import 'discord_presence.dart';
import 'discord_settings.dart';

/// The linked account's tokens (public client: an access token for 7 days, a refresh token that does not expire).
class DiscordTokens {
  const DiscordTokens({required this.accessToken, required this.refreshToken, required this.expiresAt});

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  /// Refresh when less than a day is left.
  bool needsRefresh(DateTime now) => expiresAt.difference(now) < const Duration(days: 1);

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.millisecondsSinceEpoch,
  };

  static DiscordTokens? fromJson(Object? json) {
    if (json is! Map) return null;
    final access = json['accessToken'], refresh = json['refreshToken'], expires = json['expiresAt'];
    if (access is! String || refresh is! String || expires is! num) return null;
    return DiscordTokens(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires.toInt()),
    );
  }
}

/// iOS `DiscordAuthResult`.
sealed class DiscordAuthResult {
  const DiscordAuthResult();
}

class DiscordAuthTokens extends DiscordAuthResult {
  const DiscordAuthTokens(this.tokens);
  final DiscordTokens tokens;
}

class DiscordAuthCancelled extends DiscordAuthResult {
  const DiscordAuthCancelled();
}

class DiscordAuthFailed extends DiscordAuthResult {
  const DiscordAuthFailed(this.message);
  final String message;
}

/// What the centre needs from Discord (iOS `DiscordSink`): link an account, connect, set and clear the activity. The
/// real one is the Social SDK behind [MethodChannelDiscordBridge]; tests use their own.
abstract class DiscordBridge {
  /// Whether this build links the Social SDK (`YORIN_DISCORD`).
  Future<bool> isAvailable();
  Future<DiscordAuthResult> authorize();
  Future<DiscordAuthResult> refresh(String refreshToken);

  /// Connects with an access token; `ok` and the Discord display name.
  Future<({bool ok, String? name})> connect(String accessToken);
  void disconnect();

  /// Null when sent, else the seconds Discord asks to wait (rate limited).
  Future<double?> send(DiscordActivity activity);
  void clear();

  /// The SDK says the access token is about to expire, or the connection dropped.
  set onTokenExpiring(void Function()? callback);
  set onDisconnected(void Function()? callback);
}

/// The Social SDK through the host (`app.yorin/discord`, `ios/Runner/DiscordPlugin.swift` around the native app's
/// `YorinDiscordBridge`). The host pumps the SDK's callbacks itself while it signs in or is connected.
class MethodChannelDiscordBridge implements DiscordBridge {
  MethodChannelDiscordBridge([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('app.yorin/discord') {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'tokenExpiring':
          _onTokenExpiring?.call();
        case 'disconnected':
          _onDisconnected?.call();
      }
    });
  }

  final MethodChannel _channel;
  void Function()? _onTokenExpiring;
  void Function()? _onDisconnected;

  @override
  set onTokenExpiring(void Function()? callback) => _onTokenExpiring = callback;

  @override
  set onDisconnected(void Function()? callback) => _onDisconnected = callback;

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  DiscordAuthResult _auth(Map<Object?, Object?>? reply, String fallback) {
    if (reply == null) return DiscordAuthFailed(fallback);
    if (reply['cancelled'] == true) return const DiscordAuthCancelled();
    final access = reply['accessToken'], refresh = reply['refreshToken'], expiresIn = reply['expiresIn'];
    final error = reply['error'];
    if (access is! String || error is String) return DiscordAuthFailed(error is String ? error : fallback);
    return DiscordAuthTokens(
      DiscordTokens(
        accessToken: access,
        refreshToken: refresh is String ? refresh : '',
        expiresAt: DateTime.now().add(Duration(seconds: expiresIn is num ? expiresIn.toInt() : 0)),
      ),
    );
  }

  @override
  Future<DiscordAuthResult> authorize() async {
    try {
      return _auth(await _channel.invokeMethod<Map<Object?, Object?>>('authorize'), 'Sign-in failed');
    } on PlatformException catch (e) {
      return DiscordAuthFailed(e.message ?? 'Sign-in failed');
    }
  }

  @override
  Future<DiscordAuthResult> refresh(String refreshToken) async {
    try {
      final result = _auth(
        await _channel.invokeMethod<Map<Object?, Object?>>('refresh', {'refreshToken': refreshToken}),
        'Refresh failed',
      );
      // The refresh token stays when Discord does not hand out a new one.
      if (result case DiscordAuthTokens(:final tokens) when tokens.refreshToken.isEmpty) {
        return DiscordAuthTokens(
          DiscordTokens(accessToken: tokens.accessToken, refreshToken: refreshToken, expiresAt: tokens.expiresAt),
        );
      }
      return result;
    } on PlatformException catch (e) {
      return DiscordAuthFailed(e.message ?? 'Refresh failed');
    }
  }

  @override
  Future<({bool ok, String? name})> connect(String accessToken) async {
    try {
      final reply = await _channel.invokeMethod<Map<Object?, Object?>>('connect', {'accessToken': accessToken});
      return (ok: reply?['connected'] == true, name: reply?['name'] as String?);
    } on PlatformException {
      return (ok: false, name: null);
    }
  }

  @override
  void disconnect() => unawaited(_channel.invokeMethod<void>('disconnect').catchError((_) {}));

  @override
  Future<double?> send(DiscordActivity activity) async {
    try {
      final reply = await _channel.invokeMethod<Map<Object?, Object?>>('update', {
        'type': activity.type == DiscordActivityType.watching ? 3 : 0,
        'details': activity.details,
        'state': activity.state,
        'startMs': activity.startMs == null || activity.startMs! < 0 ? 0 : activity.startMs,
        'endMs': activity.endMs == null || activity.endMs! < 0 ? 0 : activity.endMs,
        'largeImage': activity.largeImage,
        'largeText': activity.largeText,
        'smallImage': activity.smallImage,
        'smallText': activity.smallText,
        'buttonLabels': [for (final b in activity.buttons) b.label],
        'buttonUrls': [for (final b in activity.buttons) b.url],
      });
      if (reply?['ok'] == true) return null;
      final after = reply?['retryAfter'];
      return after is num && after > 1 ? after.toDouble() : 1;
    } on PlatformException {
      return 1;
    }
  }

  @override
  void clear() => unawaited(_channel.invokeMethod<void>('clear').catchError((_) {}));
}

/// The tokens in the Keychain (this device only) or the Android Keystore.
abstract class DiscordTokenStore {
  Future<DiscordTokens?> read();
  Future<void> write(DiscordTokens? tokens);
}

class SecureDiscordTokenStore implements DiscordTokenStore {
  const SecureDiscordTokenStore();

  static const _key = 'discord.presence.tokens';
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<DiscordTokens?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      return raw == null ? null : DiscordTokens.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(DiscordTokens? tokens) async {
    try {
      if (tokens == null) {
        await _storage.delete(key: _key);
      } else {
        await _storage.write(key: _key, value: jsonEncode(tokens.toJson()));
      }
    } catch (_) {}
  }
}

/// What AniList says about a title: its cover and whether it is 18+ (iOS `AniListCover`).
class AniListCover {
  const AniListCover({required this.id, required this.url, required this.adult});
  final int id;
  final String url;
  final bool adult;
}

/// The lookup's answer: [cover] null means AniList has no strong match (remembered for the run).
typedef AniListCoverAnswer = ({AniListCover? cover});

/// iOS `AniListCoverResolver`: AniList's cover for a title whose own cover is not an AniList or TMDB URL. The AniList
/// id the title has, else a search by title with a strong match only (the normalised title equals the romaji,
/// English, native or a synonym). Null: a network error, try again later.
class AniListCoverResolver {
  AniListCoverResolver([Dio? dio])
    : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 15)));

  final Dio _dio;

  static ({String? id, String title}) keys(DiscordPresenceKind kind, String title, int? anilistId) {
    final reading = kind == DiscordPresenceKind.manga || kind == DiscordPresenceKind.novel;
    final tag = switch (kind) {
      DiscordPresenceKind.manga => 'manga',
      DiscordPresenceKind.novel => 'novel',
      _ => 'anime',
    };
    final id = anilistId != null && anilistId > 0 ? 'id:${reading ? 'manga' : 'anime'}:$anilistId' : null;
    return (id: id, title: 'title:$tag:${TitleAliasRules.normalise(title)}');
  }

  Future<AniListCoverAnswer?> resolve(DiscordPresenceKind kind, String title, int? anilistId) async {
    try {
      if (anilistId != null && anilistId > 0) {
        final data = await _run('query (\$id: Int) { Media(id: \$id) { id isAdult coverImage { large extraLarge } } }', {
          'id': anilistId,
        });
        final cover = coverOf(data['Media']);
        if (cover != null) return (cover: cover);
      }
      final key = TitleAliasRules.normalise(title);
      if (key.isEmpty) return (cover: null);
      final format = switch (kind) {
        DiscordPresenceKind.novel => 'format: NOVEL',
        DiscordPresenceKind.manga => 'format_not_in: [NOVEL]',
        _ => '',
      };
      final type = kind == DiscordPresenceKind.manga || kind == DiscordPresenceKind.novel ? 'MANGA' : 'ANIME';
      final data = await _run(
        'query (\$query: String, \$type: MediaType) { Page (perPage: 10) { media(search: \$query, type: \$type, '
        '$format) { id isAdult title { romaji english native } synonyms coverImage { large extraLarge } } } }',
        {'query': title, 'type': type},
      );
      final page = data['Page'];
      final list = page is Map ? page['media'] : null;
      for (final item in list is List ? list : const []) {
        if (item is! Map) continue;
        final titles = item['title'];
        final names = [
          if (titles is Map)
            for (final k in const ['romaji', 'english', 'native'])
              if (titles[k] case final String name) name,
          if (item['synonyms'] case final List<Object?> synonyms) ...synonyms.whereType<String>(),
        ];
        if (names.any((n) => TitleAliasRules.normalise(n) == key)) return (cover: coverOf(item));
      }
      return (cover: null);
    } catch (_) {
      return null;
    }
  }

  Future<Map<Object?, Object?>> _run(String query, Map<String, Object?> variables) async {
    final response = await _dio.post<Object?>(
      'https://graphql.anilist.co',
      data: {'query': query, 'variables': variables},
      options: Options(headers: {'Content-Type': 'application/json', 'Accept': 'application/json'}),
    );
    final body = response.data is String ? jsonDecode(response.data! as String) : response.data;
    final data = body is Map ? body['data'] : null;
    if (response.statusCode != 200 || data is! Map) throw StateError('AniList answered ${response.statusCode}');
    return data;
  }

  static AniListCover? coverOf(Object? media) {
    if (media is! Map) return null;
    final id = media['id'];
    if (id is! num) return null;
    final image = media['coverImage'];
    final url = image is Map ? (image['extraLarge'] ?? image['large']) : null;
    if (url is! String) return null;
    return AniListCover(id: id.toInt(), url: url, adult: media['isAdult'] == true);
  }
}

/// The Social SDK bridge: the host's on iOS, none elsewhere (the Android app has no Discord SDK yet).
final discordBridgeProvider = Provider<DiscordBridge?>(
  (ref) => defaultTargetPlatform == TargetPlatform.iOS ? MethodChannelDiscordBridge() : null,
);

/// Whether this build carries the Social SDK (iOS `DiscordPresenceCenter.isAvailable`).
final discordSdkAvailableProvider = FutureProvider<bool>((ref) async {
  final bridge = ref.watch(discordBridgeProvider);
  return bridge == null ? false : bridge.isAvailable();
});

final discordTokenStoreProvider = Provider<DiscordTokenStore>((ref) => const SecureDiscordTokenStore());

/// Resolves AniList covers (tests replace it).
final aniListCoverLookupProvider = Provider<Future<AniListCoverAnswer?> Function(DiscordPresenceKind, String, int?)>(
  (ref) => AniListCoverResolver().resolve,
);

/// The display name of the linked account, kept with the per-device settings.
const discordNameKey = StringKey('discord_presence_name', SettingKind.string, '', synced: false);

/// The centre; its state is the account's link.
final discordCenterProvider = NotifierProvider<DiscordPresenceCenter, DiscordLink>(DiscordPresenceCenter.new);

class DiscordPresenceCenter extends Notifier<DiscordLink> implements DiscordPresenceSink, DiscordAccount {
  /// Spacing, debounce and pause limit (iOS `minimumSpacing`, `readingDebounce`, `pauseLimit`); tests shorten them.
  @visibleForTesting
  static Duration minimumSpacing = const Duration(seconds: 4);
  @visibleForTesting
  static Duration readingDebounce = const Duration(seconds: 15);
  @visibleForTesting
  static Duration pauseLimit = const Duration(minutes: 10);

  DiscordBridge? _bridge;
  bool _connected = false;
  Future<bool>? _connecting;
  DiscordPresenceEvent? _current;
  DiscordActivity? _lastSent;
  DateTime _nextAllowed = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _flushTimer;
  DateTime? _flushAt;
  Timer? _pauseTimer;
  bool _flushing = false;
  final Map<String, AniListCover?> _coverCache = {};
  final Set<String> _lookingUp = {};
  bool _inBackground = false;
  AppLifecycleListener? _lifecycle;

  bool get _available => state is! DiscordUnavailable;
  bool get _isLinked => state is DiscordLinked;

  bool _flag(BoolKey key) => ref.read(boolSettingProvider(key));

  /// iOS `rules`: the switches, with `enabled` only when the switch is on and an account linked.
  DiscordPresenceSettings get _rules => DiscordPresenceSettings(
    enabled: _flag(DiscordKeys.enabled) && _available && _isLinked,
    showTitles: _flag(DiscordKeys.showTitles),
    showCovers: _flag(DiscordKeys.showCovers),
    anilistButton: _flag(DiscordKeys.anilistButton),
    hideAdult: _flag(DiscordKeys.hideAdult),
    shareVideo: _flag(DiscordKeys.shareVideo),
    shareManga: _flag(DiscordKeys.shareManga),
    shareBooks: _flag(DiscordKeys.shareBooks),
  );

  @override
  DiscordLink build() {
    final bridge = ref.watch(discordBridgeProvider);
    final available = ref.watch(discordSdkAvailableProvider).value ?? false;
    _bridge = bridge;
    ref.onDispose(() {
      _flushTimer?.cancel();
      _pauseTimer?.cancel();
      _lifecycle?.dispose();
      _lifecycle = null;
    });
    if (bridge == null || !available) return const DiscordUnavailable();
    bridge
      ..onTokenExpiring = _tokenExpiring
      ..onDisconnected = () => _connected = false;
    // Any switch changes what shows; turning presence off clears it and lets go of the SDK.
    for (final key in const [
      DiscordKeys.enabled,
      DiscordKeys.showTitles,
      DiscordKeys.showCovers,
      DiscordKeys.anilistButton,
      DiscordKeys.hideAdult,
      DiscordKeys.shareVideo,
      DiscordKeys.shareManga,
      DiscordKeys.shareBooks,
    ]) {
      ref.listen<bool>(boolSettingProvider(key), (old, value) {
        if (old == value) return;
        if (key == DiscordKeys.enabled && !value) {
          _current = null;
          _schedule(Duration.zero);
          _disconnectSdk();
        } else {
          _schedule(Duration.zero);
        }
      });
    }
    try {
      _lifecycle = AppLifecycleListener(onStateChange: (s) => sceneChanged(background: s != AppLifecycleState.resumed && s != AppLifecycleState.inactive));
    } catch (_) {}
    unawaited(_loadLink());
    return const DiscordSignedOut();
  }

  Future<void> _loadLink() async {
    final tokens = await ref.read(discordTokenStoreProvider).read();
    if (tokens == null || state is! DiscordSignedOut) return;
    final name = ref.read(settingsStoreProvider).value?.get(discordNameKey) ?? '';
    state = DiscordLinked(name.isEmpty ? null : name);
  }

  // MARK: Account

  /// The browser sheet (the SDK's own, OAuth2 with PKCE as a public client), then the connection.
  @override
  Future<void> connect() async {
    final bridge = _bridge;
    if (bridge == null || !_available || state is DiscordConnecting) return;
    state = const DiscordConnecting();
    DiscordAuthResult result;
    try {
      result = await bridge.authorize();
    } catch (_) {
      // Never left on "Connecting…": a sign-in that throws is a failed one.
      result = const DiscordAuthFailed('Sign-in failed');
    }
    if (!ref.mounted) return;
    switch (result) {
      case DiscordAuthCancelled():
        state = const DiscordSignedOut();
      case DiscordAuthFailed(:final message):
        state = DiscordFailed(message);
      case DiscordAuthTokens(:final tokens):
        await ref.read(discordTokenStoreProvider).write(tokens);
        String? name;
        try {
          name = await _connect(tokens);
        } catch (_) {
          _connected = false;
        }
        if (!ref.mounted) return;
        if (_connected) {
          await ref.read(settingsStoreProvider).value?.set(discordNameKey, name ?? '');
          state = DiscordLinked(name);
          _schedule(Duration.zero);
        } else {
          state = const DiscordFailed('Discord did not connect.');
          await ref.read(discordTokenStoreProvider).write(null);
        }
    }
  }

  /// Forgets the account on this device and clears the profile.
  @override
  void disconnect() {
    _bridge?.clear();
    _disconnectSdk();
    unawaited(ref.read(discordTokenStoreProvider).write(null));
    unawaited(ref.read(settingsStoreProvider).value?.set(discordNameKey, ''));
    state = _available ? const DiscordSignedOut() : const DiscordUnavailable();
    _lastSent = null;
  }

  // MARK: Events (from the readers and players)

  @override
  bool get enabled => _rules.enabled;

  /// Something is playing or being read. [debounced]: a page turn within a chapter already shown (15 s).
  @override
  void update(DiscordPresenceEvent event, {bool debounced = false}) {
    if (event.incognito || event.friends) return;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _current = event;
    _lookUpCover(event);
    _schedule(debounced && _lastSent != null ? readingDebounce : Duration.zero);
  }

  /// The player or reader closed.
  @override
  void stop() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _current = null;
    _schedule(Duration.zero);
  }

  /// In the background reading and paused video leave the profile (the SDK's socket does not run there).
  void sceneChanged({required bool background}) {
    if (background == _inBackground) return;
    _inBackground = background;
    _schedule(Duration.zero);
  }

  // MARK: Sending

  DiscordActivity? _activityFor(DiscordPresenceEvent? event) {
    if (event == null) return null;
    if (_inBackground) {
      final playing = event.playback == DiscordPlayback.playing &&
          (event.kind == DiscordPresenceKind.episode || event.kind == DiscordPresenceKind.movie);
      if (!playing) return null;
    }
    return DiscordPresence.activity(event, _rules, now: DateTime.now().millisecondsSinceEpoch);
  }

  void _schedule(Duration delay) {
    final at = DateTime.now().add(delay);
    final pending = _flushAt;
    if (_flushTimer != null && pending != null && !pending.isAfter(at)) return;
    _flushTimer?.cancel();
    _flushAt = at;
    _flushTimer = Timer(delay, () => unawaited(_flush()));
  }

  Future<void> _flush() async {
    _flushTimer = null;
    _flushAt = null;
    if (_flushing) {
      _schedule(const Duration(milliseconds: 50));
      return;
    }
    // At most one update per [minimumSpacing]: wait for the slot, the newest event wins.
    final wait = _nextAllowed.difference(DateTime.now());
    if (wait > Duration.zero) {
      _schedule(wait);
      return;
    }
    _flushing = true;
    try {
      final wanted = _activityFor(_current);
      if (wanted == _lastSent) return;
      if (wanted == null) {
        if (_lastSent != null) {
          _bridge?.clear();
          _nextAllowed = DateTime.now().add(minimumSpacing);
          _lastSent = null;
        }
        return;
      }
      if (!_rules.enabled || !await _ensureConnected() || !ref.mounted) return;
      final bridge = _bridge;
      if (bridge == null) return;
      _nextAllowed = DateTime.now().add(minimumSpacing);
      double? retry;
      try {
        retry = await bridge.send(wanted);
      } catch (_) {
        retry = 1;
      }
      // Disposed while sending: no timers on a centre that is gone.
      if (!ref.mounted) return;
      if (retry == null) {
        _lastSent = wanted;
        final event = _current;
        if (event != null &&
            event.playback == DiscordPlayback.paused &&
            (event.kind == DiscordPresenceKind.episode || event.kind == DiscordPresenceKind.movie)) {
          _startPauseTimer();
        }
      } else {
        final after = Duration(milliseconds: (retry * 1000).round());
        _nextAllowed = DateTime.now().add(after);
        _schedule(after);
      }
    } finally {
      _flushing = false;
    }
  }

  /// Paused for ten minutes: the profile is cleared (the next play brings it back).
  void _startPauseTimer() {
    _pauseTimer?.cancel();
    _pauseTimer = Timer(pauseLimit, () {
      _current = null;
      _schedule(Duration.zero);
    });
  }

  // MARK: Covers

  void _lookUpCover(DiscordPresenceEvent event) {
    final keys = AniListCoverResolver.keys(event.kind, event.title, event.anilistId);
    // An answer already known is used at once; otherwise the logo goes out first.
    final hit = _coverCache[keys.id ?? ''] ?? _coverCache[keys.title];
    if (hit != null) {
      _current = _apply(hit, event);
      return;
    }
    final rules = _rules;
    final wants = rules.enabled &&
        rules.showTitles &&
        rules.showCovers &&
        event.title.trim().isNotEmpty &&
        !(event.cover != null && DiscordPresence.publicCover(event.cover!)) &&
        !(rules.hideAdult && event.adult);
    if (!wants || _coverCache.containsKey(keys.title) || !_lookingUp.add(keys.title)) return;
    final (kind, title, id) = (event.kind, event.title, event.anilistId);
    unawaited(() async {
      final answer = await ref.read(aniListCoverLookupProvider)(kind, title, id);
      if (!ref.mounted) return;
      _lookingUp.remove(keys.title);
      if (answer == null) return;
      _coverCache[keys.title] = answer.cover;
      if (keys.id case final key?) _coverCache[key] = answer.cover;
      final cover = answer.cover;
      final now = _current;
      if (cover == null || now == null || now.kind != kind || now.title != title) return;
      _current = _apply(cover, now);
      _schedule(Duration.zero);
    }());
  }

  DiscordPresenceEvent _apply(AniListCover cover, DiscordPresenceEvent event) =>
      event.copyWith(resolvedCover: cover.url, adult: event.adult || cover.adult);

  // MARK: Connection

  Future<bool> _ensureConnected() async {
    if (_connected) return true;
    final pending = _connecting;
    if (pending != null) return pending;
    final tokens = await ref.read(discordTokenStoreProvider).read();
    if (!ref.mounted || tokens == null || _bridge == null) return false;
    // A connect that throws is a failed connect: the next update tries again instead of awaiting this one forever.
    final task = _connect(tokens).then((_) => _connected, onError: (Object _) => _connected = false);
    _connecting = task;
    try {
      return await task;
    } finally {
      if (identical(_connecting, task)) _connecting = null;
    }
  }

  /// Refreshes the token when it is close to expiring, hands it to the SDK and connects. Returns the display name.
  Future<String?> _connect(DiscordTokens tokens) async {
    final bridge = _bridge;
    if (bridge == null) return null;
    var current = tokens;
    if (current.needsRefresh(DateTime.now())) {
      switch (await bridge.refresh(current.refreshToken)) {
        case DiscordAuthTokens(:final tokens):
          current = tokens;
          await ref.read(discordTokenStoreProvider).write(tokens);
        case DiscordAuthCancelled() || DiscordAuthFailed():
          // A refresh the account refuses means it was unlinked on Discord; a network error keeps it.
          if (current.expiresAt.isBefore(DateTime.now())) disconnect();
          return null;
      }
    }
    final result = await bridge.connect(current.accessToken);
    _connected = result.ok;
    return result.ok ? result.name : null;
  }

  void _tokenExpiring() {
    _connected = false;
    unawaited(() async {
      final tokens = await ref.read(discordTokenStoreProvider).read();
      if (tokens == null) return;
      await _connect(
        DiscordTokens(
          accessToken: tokens.accessToken,
          refreshToken: tokens.refreshToken,
          expiresAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
      );
    }());
  }

  void _disconnectSdk() {
    _bridge?.disconnect();
    _connected = false;
    _connecting = null;
  }
}
