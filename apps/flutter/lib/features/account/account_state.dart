import '../../data/account/account_models.dart';
import '../../data/account/account_session.dart';
import '../../data/account/cloud_sync_engine.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../l10n/l10n.dart';

/// The account's keys in the settings store (iOS `AccountController.Keys` and friends). Device-only: never synced,
/// never in backups.
abstract final class AccountKeys {
  static const enabled = BoolKey('yorin_account_beta', SettingKind.bool, false, synced: false);
  static const syncState = StringKey('yorin_account_sync_state', SettingKind.string, '', synced: false);
  static const lastSync = IntKey('yorin_account_last_sync', SettingKind.int, 0, synced: false);
  static const posted = StringsKey('yorin_account_posted_activity', SettingKind.strings, [], synced: false);
  static const dismissedRecommendations =
      StringsKey('account_dismissed_recommendations', SettingKind.strings, [], synced: false);

  /// This install's id, as the device list, Continue on and the sync folder know it: one id for both, under the
  /// native app's key (iOS `SyncController.Keys.installID`, which `AccountController.deviceID` reuses).
  static const installId = StringKey('sync_install_id', SettingKind.string, '', synced: false);

  /// The name the user gave this device (Settings › Sync › This device); empty uses the system's. The native key
  /// (`SyncController.Keys.deviceName`).
  static const deviceName = StringKey('sync_device_name', SettingKind.string, '', synced: false);

  /// The keys earlier Flutter builds kept them under; read once when the new ones are empty.
  static const legacyInstallId = StringKey('yorin_install_id', SettingKind.string, '', synced: false);
  static const legacyDeviceName = StringKey('yorin_device_name', SettingKind.string, '', synced: false);

  /// Settings › Sync › Continuity (iOS `SyncController.Keys.spotlight`, `.handoff`), on unless turned off.
  static const spotlight = BoolKey('spotlight_enabled', SettingKind.bool, true, synced: false);
  static const handoff = BoolKey('handoff_enabled', SettingKind.bool, true, synced: false);

  static const continueOnShare = BoolKey('continue_on_share', SettingKind.bool, true, synced: false);
  static const continueOnShow = BoolKey('continue_on_show', SettingKind.bool, true, synced: false);
  static const continueOnDismissed = StringKey('continue_on_dismissed', SettingKind.string, '[]', synced: false);
  static const setupEnabled = BoolKey('yorin_setup_sync_enabled', SettingKind.bool, true, synced: false);
  /// Folder sync (Settings › Sync): the picked folder's path, how often it runs, and what the last run saw.
  static const folderPath = StringKey('sync_folder_path', SettingKind.string, '', synced: false);
  /// The picked folder's display name where the path is a document-tree URI (Android).
  static const folderName = StringKey('sync_folder_name', SettingKind.string, '', synced: false);
  static const folderFrequency = StringKey('sync_frequency', SettingKind.string, 'automatic', synced: false);
  static const folderLastSync = IntKey('sync_last', SettingKind.int, 0, synced: false);
  static const folderPeers = StringKey('sync_peers', SettingKind.string, '[]', synced: false);

  static const setupSkipped = StringsKey('yorin_setup_skipped_keys', SettingKind.strings, [], synced: false);
}

/// What the account screens show (iOS `AccountController`'s observed state).
class AccountState {
  const AccountState({
    this.available = false,
    this.enabled = false,
    this.session,
    this.profile,
    this.devices = const [],
    this.isSyncing = false,
    this.lastSync,
    this.lastSummary,
    this.lastError,
    this.beta,
    this.counts,
    this.friends = const [],
    this.inbox = const [],
    this.feed = const [],
    this.pendingApprovalCode,
    this.dismissed = const {},
    this.clockOffset = 0,
    this.deviceId = '',
  });

  /// False when this build has no project configured.
  final bool available;

  /// The beta switch. Off hides everything and stops syncing; signing out is separate.
  final bool enabled;
  final AccountSession? session;
  final AccountProfile? profile;
  final List<AccountDevice> devices;
  final bool isSyncing;
  final DateTime? lastSync;
  final CloudSyncSummary? lastSummary;
  final String? lastError;

  /// The closed beta as the last sync found it; null before the first one.
  final BetaStatus? beta;
  final CloudLocalCounts? counts;
  final List<AccountFriend> friends;
  final List<AccountRecommendation> inbox;
  final List<AccountActivity> feed;

  /// A `yorin://login?code=` link opened while signed in: the approval sheet shows it.
  final String? pendingApprovalCode;

  /// Recommendations swiped away on this device.
  final Set<String> dismissed;

  /// Server clock minus this device's clock, as the last sync found it.
  final int clockOffset;

  /// This install's id (lowercased).
  final String deviceId;

  bool get isSignedIn => enabled && session != null;

  /// Waitlisted or refused: no syncing on changes and no friends; Settings shows the waitlist instead.
  bool get isHeld => beta == BetaStatus.waitlist || beta == BetaStatus.blocked;

  String get displayName {
    final name = profile?.displayName ?? '';
    if (name.isNotEmpty) return name;
    return session?.providerName ?? session?.email ?? currentL10n().accountYorinAccount;
  }

  String? get avatarUrl => profile?.avatarUrl ?? session?.providerAvatar;

  List<AccountFriend> get friendRequests => friends.where((f) => !f.isFriend).toList();
  List<AccountFriend> get acceptedFriends => friends.where((f) => f.isFriend).toList();

  int get unseenRecommendations => inbox.where((r) => !r.seen && !dismissed.contains(r.id)).length;
  int get incomingRequests => friends.where((f) => !f.isFriend && f.incoming).length;

  /// Unseen recommendations plus incoming friend requests: the Settings tab's and Friends row's badge.
  int get badgeCount => isSignedIn ? unseenRecommendations + incomingRequests : 0;

  /// A friend's name (or mine) for a user id.
  String nameOf(String userId) {
    if (userId == session?.userId) return currentL10n().accountYou;
    for (final friend in friends) {
      if (friend.userId == userId) return friend.displayName;
    }
    return currentL10n().accountAFriend;
  }

  AccountState copyWith({
    bool? available,
    bool? enabled,
    AccountSession? Function()? session,
    AccountProfile? Function()? profile,
    List<AccountDevice>? devices,
    bool? isSyncing,
    DateTime? Function()? lastSync,
    CloudSyncSummary? Function()? lastSummary,
    String? Function()? lastError,
    BetaStatus? Function()? beta,
    CloudLocalCounts? Function()? counts,
    List<AccountFriend>? friends,
    List<AccountRecommendation>? inbox,
    List<AccountActivity>? feed,
    String? Function()? pendingApprovalCode,
    Set<String>? dismissed,
    int? clockOffset,
    String? deviceId,
  }) => AccountState(
    available: available ?? this.available,
    enabled: enabled ?? this.enabled,
    session: session == null ? this.session : session(),
    profile: profile == null ? this.profile : profile(),
    devices: devices ?? this.devices,
    isSyncing: isSyncing ?? this.isSyncing,
    lastSync: lastSync == null ? this.lastSync : lastSync(),
    lastSummary: lastSummary == null ? this.lastSummary : lastSummary(),
    lastError: lastError == null ? this.lastError : lastError(),
    beta: beta == null ? this.beta : beta(),
    counts: counts == null ? this.counts : counts(),
    friends: friends ?? this.friends,
    inbox: inbox ?? this.inbox,
    feed: feed ?? this.feed,
    pendingApprovalCode: pendingApprovalCode == null ? this.pendingApprovalCode : pendingApprovalCode(),
    dismissed: dismissed ?? this.dismissed,
    clockOffset: clockOffset ?? this.clockOffset,
    deviceId: deviceId ?? this.deviceId,
  );
}

/// What this install tells the account about itself.
class AccountDeviceInfo {
  const AccountDeviceInfo({required this.name, required this.platform, required this.appVersion});
  final String name;
  final AccountPlatform platform;
  final String appVersion;
}
