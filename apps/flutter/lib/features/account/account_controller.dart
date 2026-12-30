import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/account/account_api.dart';
import '../../data/account/account_models.dart';
import '../../data/account/account_session.dart';
import '../../data/account/cloud_database.dart';
import '../../data/account/cloud_json.dart';
import '../../data/account/cloud_row.dart';
import '../../data/account/cloud_sync_engine.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import '../../l10n/l10n.dart';
import 'account_providers.dart';
import 'account_state.dart';
import 'continue_on/continue_on_center.dart';
import 'setup/setup_sync_controller.dart';

/// The optional Yorin account (both builds, behind Settings › Yorin account (beta)): the session, the profile and
/// devices, cloud sync of the library (on launch, on coming back, 10 s after a change, and "Sync now"), friends,
/// recommendations and the feed (iOS `AccountController`). The contract is `contracts/fixtures/sync/README.md`.
final accountControllerProvider = NotifierProvider<AccountController, AccountState>(AccountController.new);

class AccountController extends Notifier<AccountState> {
  /// Time between a change and the sync it triggers.
  static const debounce = Duration(seconds: 10);

  AccountApi? _api;
  SettingsStore? _store;
  StreamSubscription<Set<String>>? _observation;
  Timer? _scheduled;
  Future<void>? _running;
  bool _runAgain = false;
  bool _cancelled = false;
  Timer? _polling;
  DateTime? _lastSocialRefresh;
  AppLifecycleListener? _lifecycle;
  bool _started = false;
  bool _startRequested = false;
  bool _foreground = true;

  AccountApi? get api => _api;

  @override
  AccountState build() {
    // Read, not watched: Riverpod 3 makes a new notifier on every rebuild, and anything the old one had in flight
    // (a sign-in, a sync, the timers) would throw on it. iOS's `AccountController` is one long-lived object, so
    // this one never rebuilds: the API is fixed for the build, and a settings store that arrives late (it is
    // pre-seeded in the app) is picked up by the listener below.
    _api = ref.read(accountApiProvider);
    _store = ref.read(settingsStoreProvider).value;
    ref.listen(settingsStoreProvider, (_, next) {
      final store = next.value;
      if (store == null || identical(store, _store)) return;
      _store = store;
      state = _fresh(state.session);
      if (_startRequested) unawaited(start());
    });
    ref.onDispose(_dispose);
    return _fresh(null);
  }

  AccountState _fresh(AccountSession? session) {
    final store = _store;
    final lastSync = store?.get(AccountKeys.lastSync) ?? 0;
    return AccountState(
      available: _api != null,
      enabled: store?.get(AccountKeys.enabled) ?? false,
      session: session,
      lastSync: lastSync > 0 ? DateTime.fromMillisecondsSinceEpoch(lastSync) : null,
      dismissed: (store?.get(AccountKeys.dismissedRecommendations) ?? const []).toSet(),
      clockOffset: _loadState().offset,
      deviceId: _deviceId(),
    );
  }

  void _dispose() {
    _cancelled = true;
    _stopObserving();
    _polling?.cancel();
    _polling = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  CloudDatabase get _database => ref.read(cloudDatabaseProvider);
  SetupSyncController get _setup => ref.read(setupSyncControllerProvider.notifier);
  ContinueOnCenter get _continueOn => ref.read(continueOnCenterProvider.notifier);

  /// This install's id: made once, then kept.
  String _deviceId() {
    final store = _store;
    if (store == null) return '';
    var id = store.get(AccountKeys.installId);
    if (id.isEmpty) {
      final legacy = store.get(AccountKeys.legacyInstallId);
      id = legacy.isEmpty ? _uuid() : legacy;
      unawaited(store.set(AccountKeys.installId, id));
    }
    return id.toLowerCase();
  }

  static String _uuid() {
    final rng = math.Random.secure();
    final b = List<int>.generate(16, (_) => rng.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int from, int to) => b.sublist(from, to).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  String get deviceName {
    final name = storedDeviceName.trim();
    return name.isEmpty ? ref.read(accountDeviceInfoProvider).name : name;
  }

  /// The name typed in Settings › Sync › This device (empty: the system's).
  String get storedDeviceName {
    final store = _store;
    if (store == null) return '';
    final name = store.get(AccountKeys.deviceName);
    return name.isEmpty ? store.get(AccountKeys.legacyDeviceName) : name;
  }

  Future<void> setDeviceName(String name) async => _store?.set(AccountKeys.deviceName, name);

  // Lifecycle.

  /// Launch: picks up a saved session and syncs. Safe to call more than once.
  Future<void> start() async {
    final api = _api;
    _startRequested = true;
    if (_started || api == null) return;
    // Settings not open yet: the sync state, the install id and the switches live there. The store's arrival
    // (the listener in [build]) starts the account then.
    if (_store == null) return;
    _started = true;
    api.onSignedOut = _sessionEnded;
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        _foreground = true;
        appBecameActive();
      },
      onHide: () {
        _foreground = false;
        _continueOn.appEnteredBackground();
      },
    );
    final session = await api.loadSession();
    state = state.copyWith(session: () => session);
    if (!state.isSignedIn) return;
    _continueOn.appBecameActive();
    _observeChanges();
    await sync('launch');
    await refreshSocial();
    _pollSocial();
  }

  /// Back in the foreground: a sync when the last one is older than 30 s, and friends' counts when they are older
  /// than 15 s.
  void appBecameActive() {
    if (!state.isSignedIn) return;
    _continueOn.appBecameActive();
    final now = DateTime.now();
    final syncDue = now.difference(state.lastSync ?? DateTime(0)).inSeconds > 30;
    final socialDue = now.difference(_lastSocialRefresh ?? DateTime(0)).inSeconds > 15;
    if (!syncDue && !socialDue) return;
    unawaited(() async {
      if (syncDue) await sync('foreground');
      await refreshSocial();
    }());
  }

  /// New recommendations and friend requests every 2 minutes while the app is in use.
  void _pollSocial() {
    _polling ??= Timer.periodic(const Duration(minutes: 2), (_) {
      if (state.isSignedIn && _foreground) unawaited(refreshSocial());
    });
  }

  void _observeChanges() {
    _observation ??= _database.observeChanges(_changed);
  }

  void _stopObserving() {
    _observation?.cancel();
    _observation = null;
    _scheduled?.cancel();
    _scheduled = null;
  }

  /// A tracked change: sync 10 s after the last one.
  void _changed() {
    if (!state.isSignedIn || state.isSyncing || state.isHeld) return;
    _scheduled?.cancel();
    _scheduled = Timer(debounce, () => unawaited(sync('change')));
  }

  void _sessionEnded() {
    _continueOn.reset();
    _stopObserving();
    state = state.copyWith(
      session: () => null,
      profile: () => null,
      lastError: () => currentL10n().accountSignedOutError,
    );
  }

  /// The beta switch (iOS `enabled`'s `didSet`): off stops observing changes; on does nothing more until the next
  /// launch or foreground sync.
  Future<void> setEnabled(bool on) async {
    await _store?.set(AccountKeys.enabled, on);
    state = state.copyWith(enabled: on);
    if (!on) _stopObserving();
  }

  // Sign in and out.

  /// Google or Discord: [authenticate] opens the page in the system's web authentication session and returns the
  /// `yorin://auth-callback` URL.
  Future<void> signIn(AccountProvider provider, Future<Uri> Function(Uri url, String callbackScheme) authenticate) async {
    final api = _api;
    if (api == null) return;
    final pkce = Pkce.random();
    final callback = await authenticate(api.authorizeUrl(provider, pkce), AccountConfig.redirectScheme);
    final session = await api.completeSignIn(callback, pkce);
    state = state.copyWith(session: () => session);
    await _didSignIn();
  }

  /// The QR sign-in finished on this device. Returns once the session is adopted (only verifying the link can
  /// fail); the first sync and the social refresh go on in the background, as on iOS where the sheet goes away
  /// with the signed-out section. [isCancelled] is checked before the session is adopted: a sheet closed while
  /// the link was verified signs nothing in (iOS cancels the task).
  Future<void> completeDeviceSignIn(String tokenHash, {bool Function()? isCancelled}) async {
    final api = _api;
    if (api == null) return;
    final session = await api.verifyMagicLink(tokenHash);
    if (isCancelled?.call() ?? false) return;
    state = state.copyWith(session: () => session);
    unawaited(_didSignIn());
  }

  /// Never throws (iOS `didSignIn` is non-throwing): once the session is set the device is signed in, whatever
  /// a step here runs into.
  Future<void> _didSignIn() async {
    try {
      await _setUpSignedIn();
    } catch (error) {
      // Gone (the app closing) or a step that failed outside its own handling: the session stays.
      if (ref.mounted) _report(error);
    }
  }

  Future<void> _setUpSignedIn() async {
    state = state.copyWith(lastError: () => null, beta: () => null);
    // A new account starts from scratch: everything here is pushed (merged, never replaced), then pulled.
    try {
      await _saveState(CloudSyncState());
    } catch (_) {}
    try {
      await _database.forget();
    } catch (_) {}
    try {
      await _setup.forget();
    } catch (_) {}
    await _registerDevice();
    await refreshProfile();
    _continueOn.appBecameActive();
    _observeChanges();
    await sync('sign-in');
    await refreshSocial();
    _pollSocial();
  }

  Future<void> _registerDevice() async {
    final info = ref.read(accountDeviceInfoProvider);
    try {
      await _api?.registerDevice(
        id: state.deviceId,
        name: deviceName,
        platform: info.platform,
        appVersion: info.appVersion,
      );
    } catch (_) {
      // Registration is retried on the next sign-in; syncing doesn't depend on it.
    }
  }

  /// Signs out; the library stays on this device and this device leaves the account's list.
  Future<void> signOut() async {
    _stopObserving();
    // Removing the device also deletes its now-playing row.
    _continueOn.reset();
    try {
      await _api?.removeDevice(state.deviceId);
    } catch (_) {}
    await _api?.signOut();
    await _forgetLocally();
  }

  /// Deletes the account and all its data on the server. The library stays here.
  Future<void> deleteAccount() async {
    await _api?.deleteAccount();
    _stopObserving();
    _continueOn.reset();
    await _forgetLocally();
  }

  /// Everything the account holds, as a JSON file to share or save.
  Future<File> exportData() async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    final data = await api.exportAccount();
    final now = DateTime.now();
    final date = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/${currentL10n().accountExportFileName(date)}.json');
    await file.writeAsString(data, flush: true);
    return file;
  }

  Future<void> _forgetLocally() async {
    await _database.forget();
    await _setup.forget();
    final store = _store;
    if (store != null) {
      await store.reset(AccountKeys.syncState);
      await store.reset(AccountKeys.lastSync);
      await store.reset(AccountKeys.posted);
    }
    state = AccountState(
      available: state.available,
      enabled: state.enabled,
      dismissed: state.dismissed,
      deviceId: state.deviceId,
    );
  }

  // Profile and devices.

  Future<void> refreshProfile() async {
    final api = _api;
    if (api == null || state.session == null) return;
    try {
      final profile = await api.profile();
      final devices = await api.devices();
      state = state.copyWith(profile: () => profile, devices: devices);
    } catch (error) {
      _report(error);
    }
  }

  Future<void> rename(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.profile?.displayName) return;
    try {
      await _api?.updateProfile(displayName: trimmed);
      final profile = state.profile;
      if (profile != null) {
        final kept = trimmed.length > 40 ? trimmed.substring(0, 40) : trimmed;
        state = state.copyWith(profile: () => profile.copyWith(displayName: kept));
      }
    } catch (error) {
      _report(error);
    }
  }

  Future<void> setShareActivity(bool on) async {
    final previous = state.profile;
    if (previous == null) return;
    state = state.copyWith(profile: () => previous.copyWith(shareActivity: on));
    try {
      await _api?.updateProfile(shareActivity: on);
    } catch (error) {
      state = state.copyWith(profile: () => previous);
      _report(error);
    }
  }

  Future<void> removeDevice(AccountDevice device) async {
    try {
      await _api?.removeDevice(device.id);
      state = state.copyWith(devices: state.devices.where((d) => d.id != device.id).toList());
    } catch (error) {
      _report(error);
    }
  }

  void _report(Object error) {
    if (error is AccountSignedOut) {
      _sessionEnded();
      return;
    }
    state = state.copyWith(lastError: () => accountErrorText(error));
  }

  // Sync.

  CloudSyncState _loadState() {
    final text = _store?.get(AccountKeys.syncState) ?? '';
    if (text.isEmpty) return CloudSyncState();
    try {
      return CloudSyncState.fromJson(jsonDecode(text));
    } on FormatException {
      return CloudSyncState();
    }
  }

  Future<void> _saveState(CloudSyncState value) async {
    await _store?.set(AccountKeys.syncState, jsonEncode(value.toJson()));
    state = state.copyWith(clockOffset: value.offset);
  }

  /// Settings › Sync now.
  Future<void> syncNow() => sync('manual');

  /// One sync at a time; a request while one runs makes it run once more.
  Future<void> sync(String reason) async {
    final api = _api;
    if (!state.isSignedIn || api == null || _store == null) return;
    final running = _running;
    if (running != null) {
      _runAgain = true;
      await running;
      return;
    }
    final task = _runSync(api);
    _running = task;
    try {
      await task;
    } finally {
      _running = null;
    }
    if (_runAgain) {
      _runAgain = false;
      await sync('again');
    }
  }

  Future<void> _runSync(AccountApi api) async {
    state = state.copyWith(isSyncing: true);
    final engine = CloudSyncEngine(
      local: _database,
      remote: api,
      setup: await _setup.hooks(),
      isCancelled: () => _cancelled,
      // Each page's cursor is kept, so a sync cut short goes on from there next time.
      onPulled: (state) async {
        if (ref.mounted) await _saveState(state);
      },
    );
    final start = _loadState();
    try {
      final (next, summary) = await engine.sync(start);
      await _saveState(next);
      final now = DateTime.now();
      await _store?.set(AccountKeys.lastSync, now.millisecondsSinceEpoch);
      state = state.copyWith(
        lastSummary: () => summary,
        lastSync: () => now,
        lastError: () => null,
        beta: () => BetaStatus.approved,
      );
      await _setup.synced(summary.setup);
      try {
        await api.touchDevice(id: state.deviceId, appVersion: ref.read(accountAppVersionProvider));
      } catch (_) {}
      if (start.pushedUntil != null) await _postAdded(summary.pushedLibrary);
    } on CloudSyncCancelled {
      return;
    } on AccountError catch (error) {
      if (error.betaStatus != null) {
        // The waitlist isn't a sync failure: Settings shows it with the invite-code field.
        state = state.copyWith(beta: () => error.betaStatus, lastError: () => null);
      } else {
        _report(error);
      }
    } catch (error) {
      _report(error);
    } finally {
      state = state.copyWith(isSyncing: false);
    }
    await refreshCounts();
  }

  Future<void> refreshCounts() async {
    try {
      final counts = await _database.counts();
      state = state.copyWith(counts: () => counts);
    } catch (_) {}
  }

  /// The feed: titles added to the library since the last sync, while sharing is on. The first sync never posts,
  /// so signing in doesn't announce the whole library.
  Future<void> _postAdded(List<CloudRow> rows) async {
    final api = _api;
    final store = _store;
    if (state.profile?.shareActivity != true || api == null || store == null) return;
    final posted = store.get(AccountKeys.posted).toList();
    final dayAgo = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
    final fresh = rows.where((row) {
      if (Cj.boolean(row.data['favorite']) != true || posted.contains(row.itemKey)) return false;
      final added = CloudTime.parse(Cj.string(row.data['added_at']) ?? '');
      return added != null && added > dayAgo;
    });
    for (final row in fresh.take(5)) {
      try {
        await api.postActivity(kind: 'added', item: SharedTitle.fromLibraryRow(row));
        posted.add(row.itemKey);
      } catch (_) {
        break;
      }
    }
    await store.set(AccountKeys.posted, posted.length > 500 ? posted.sublist(posted.length - 500) : posted);
  }

  // Friends, recommendations, feed.

  /// Redeems a closed-beta invite code; once approved, syncs and loads friends at once.
  Future<InviteResult> redeemInvite(String code) async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    final result = await api.redeemInvite(code);
    switch (result) {
      case InviteResult.approved:
        state = state.copyWith(beta: () => BetaStatus.approved);
        await sync('invite');
        await refreshSocial();
      case InviteResult.blocked:
        state = state.copyWith(beta: () => BetaStatus.blocked);
      default:
        break;
    }
    return result;
  }

  Future<void> refreshSocial() async {
    final api = _api;
    if (api == null || !state.isSignedIn || state.isHeld) return;
    try {
      final results = await Future.wait([api.friendList(), api.inbox(), api.feed()]);
      state = state.copyWith(
        friends: results[0] as List<AccountFriend>,
        inbox: results[1] as List<AccountRecommendation>,
        feed: results[2] as List<AccountActivity>,
      );
      _lastSocialRefresh = DateTime.now();
    } catch (error) {
      _report(error);
    }
  }

  Future<FriendRequestResult> addFriend(String code) async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    final result = await api.requestFriend(code);
    await refreshSocial();
    return result;
  }

  Future<void> accept(AccountFriend friend) async {
    try {
      await _api?.acceptFriend(friend.userId);
      await refreshSocial();
    } catch (error) {
      _report(error);
    }
  }

  Future<void> remove(AccountFriend friend) async {
    try {
      await _api?.removeFriend(friend.userId);
      state = state.copyWith(friends: state.friends.where((f) => f.userId != friend.userId).toList());
    } catch (error) {
      _report(error);
    }
  }

  Future<void> recommend(SharedTitle title, {required String kind, required List<AccountFriend> to, required String note}) async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    for (final friend in to) {
      await api.recommend(to: friend.userId, kind: kind, item: title, note: note);
    }
  }

  Future<void> markSeen(AccountRecommendation recommendation) async {
    if (recommendation.seen) return;
    final index = state.inbox.indexWhere((r) => r.id == recommendation.id);
    if (index < 0) return;
    final inbox = [...state.inbox]..[index] = recommendation.markedSeen();
    state = state.copyWith(inbox: inbox);
    try {
      await _api?.markSeen(recommendation.id);
    } catch (_) {}
  }

  /// The library's From friends row dismissed: everything it showed counts as seen.
  Future<void> markAllSeen(List<AccountRecommendation> recommendations) async {
    for (final r in recommendations) {
      await markSeen(r);
    }
  }

  /// Swiped away on this device (the backend has no delete for a recommendation); also marked seen.
  Future<void> dismiss(AccountRecommendation recommendation) async {
    final dismissed = {...state.dismissed, recommendation.id};
    state = state.copyWith(dismissed: dismissed);
    await _store?.set(AccountKeys.dismissedRecommendations, dismissed.toList()..sort());
    await markSeen(recommendation);
  }

  /// Unseen recommendations for one library mode, newest first: `manga` (every kind while the media modes are off),
  /// `anime`, `moviesTV`; `novels` has none.
  List<AccountRecommendation> unseenInbox(String mode, {required bool mediaEnabled}) {
    if (!state.isSignedIn) return const [];
    final list = state.inbox.where((r) {
      if (r.seen || state.dismissed.contains(r.id)) return false;
      final manga = r.kind == 'manga' || r.item.isManga;
      return switch (mode) {
        'manga' => manga || !mediaEnabled,
        'anime' => !manga && r.kind == 'anime',
        'moviesTV' => r.kind == 'movie' || r.kind == 'tv',
        _ => false,
      };
    }).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return list;
  }

  // QR sign-in.

  Future<DeviceLoginApproval> approve(String code) async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    final approval = await api.approveDeviceLogin(code);
    unawaited(refreshProfile());
    return approval;
  }

  Future<DeviceLoginStart> startDeviceLogin() async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    // The system's name, not the one typed in Settings › Sync (iOS sends `UIDevice.current.name`).
    return api.startDeviceLogin(
      deviceName: ref.read(accountDeviceInfoProvider).name,
      platform: ref.read(accountPlatformProvider),
    );
  }

  Future<DeviceLoginPoll> pollDeviceLogin(String code) async {
    final api = _api;
    if (api == null) throw const AccountSignedOut();
    return api.pollDeviceLogin(code);
  }

  /// `yorin://login?code=…` opened from outside (a QR scanned with the camera app). True when it was one.
  bool handleUrl(Uri url) {
    final code = DeviceLoginStart.codeFrom(url.toString());
    if (code == null || !state.isSignedIn) return false;
    state = state.copyWith(pendingApprovalCode: () => code);
    return true;
  }

  void clearPendingApproval() => state = state.copyWith(pendingApprovalCode: () => null);
}
