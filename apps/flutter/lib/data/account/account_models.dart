/// The account's models (iOS `YorinAccount/AccountModels.swift`). No Flutter imports.
library;

import 'cloud_json.dart';
import 'cloud_row.dart';
import '../../l10n/l10n.dart';

/// What can go wrong talking to the account backend.
sealed class AccountError implements Exception {
  const AccountError();

  /// The beta status a refusal stands for.
  BetaStatus? get betaStatus => switch (this) {
    AccountWaitlist() => BetaStatus.waitlist,
    AccountBetaBlocked() => BetaStatus.blocked,
    _ => null,
  };

  String get message;

  @override
  String toString() => message;
}

class AccountSignedOut extends AccountError {
  const AccountSignedOut();
  @override
  String get message => currentL10n().coreAccountSignedOut;
}

class AccountInvalidResponse extends AccountError {
  const AccountInvalidResponse();
  @override
  String get message => currentL10n().coreAccountInvalidResponse;
}

class AccountHttpError extends AccountError {
  const AccountHttpError(this.status, this.text);
  final int status;
  final String text;
  @override
  String get message => text.isEmpty ? currentL10n().coreAccountServerSaid(status) : text;
}

/// A QR sign-in code that ran out.
class AccountCodeExpired extends AccountError {
  const AccountCodeExpired();
  @override
  String get message => currentL10n().coreAccountCodeExpired;
}

/// A QR sign-in code that was already used.
class AccountCodeUsed extends AccountError {
  const AccountCodeUsed();
  @override
  String get message => currentL10n().coreAccountCodeUsed;
}

/// The closed beta: this account waits for approval (HTTP 403 `beta_waitlist`).
class AccountWaitlist extends AccountError {
  const AccountWaitlist();
  @override
  String get message => currentL10n().coreAccountWaitlist;
}

/// The account was refused for the beta (HTTP 403 `beta_blocked`).
class AccountBetaBlocked extends AccountError {
  const AccountBetaBlocked();
  @override
  String get message => currentL10n().coreAccountSyncUnavailable;
}

/// A message for any error, as `localizedDescription` gives it.
String accountErrorText(Object error) => error is AccountError ? error.message : error.toString();

/// `profiles` (`README`, "Profile and device").
class AccountProfile {
  const AccountProfile({required this.displayName, this.avatarUrl, required this.friendCode, this.shareActivity = false});

  factory AccountProfile.fromJson(JsonMap json) => AccountProfile(
    displayName: Cj.string(json['display_name']) ?? '',
    avatarUrl: Cj.string(json['avatar_url']),
    friendCode: Cj.string(json['friend_code']) ?? '',
    shareActivity: Cj.boolean(json['share_activity']) ?? false,
  );

  final String displayName;
  final String? avatarUrl;
  final String friendCode;
  final bool shareActivity;

  AccountProfile copyWith({String? displayName, bool? shareActivity}) => AccountProfile(
    displayName: displayName ?? this.displayName,
    avatarUrl: avatarUrl,
    friendCode: friendCode,
    shareActivity: shareActivity ?? this.shareActivity,
  );

  @override
  bool operator ==(Object other) =>
      other is AccountProfile &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl &&
      other.friendCode == friendCode &&
      other.shareActivity == shareActivity;

  @override
  int get hashCode => Object.hash(displayName, avatarUrl, friendCode, shareActivity);
}

/// The `platform` a device reports.
enum AccountPlatform {
  ios('iOS'),
  android('Android'),
  tv('Android TV'),
  desktop('Desktop');

  const AccountPlatform(this._name);
  final String _name;

  /// The platform's name (iOS, Android and Android TV are names; Desktop is translated).
  String get title => this == desktop ? currentL10n().coreAccountPlatformDesktop : _name;

  static AccountPlatform? fromName(String name) {
    for (final p in values) {
      if (p.name == name) return p;
    }
    return null;
  }
}

class AccountDevice {
  const AccountDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.appVersion,
    this.lastSeen,
  });

  static AccountDevice? fromJson(JsonMap json) {
    final id = Cj.string(json['id']);
    if (id == null) return null;
    final seen = CloudTime.parse(Cj.string(json['last_seen']) ?? '');
    return AccountDevice(
      id: id.toLowerCase(),
      name: Cj.string(json['name']) ?? '',
      platform: Cj.string(json['platform']) ?? '',
      appVersion: Cj.string(json['app_version']) ?? '',
      lastSeen: seen == null ? null : DateTime.fromMillisecondsSinceEpoch(seen),
    );
  }

  final String id;
  final String name;
  final String platform;
  final String appVersion;
  final DateTime? lastSeen;
}

/// A row of `friend_list()`: a friend, or a request either way.
class AccountFriend {
  const AccountFriend({
    required this.userId,
    required this.displayName,
    this.avatarUrl,
    required this.status,
    required this.incoming,
    this.createdAt,
  });

  static AccountFriend? fromJson(JsonMap json) {
    final id = Cj.string(json['user_id']);
    if (id == null) return null;
    final created = CloudTime.parse(Cj.string(json['created_at']) ?? '');
    return AccountFriend(
      userId: id,
      displayName: Cj.string(json['display_name']) ?? '',
      avatarUrl: Cj.string(json['avatar_url']),
      status: Cj.string(json['status']) ?? 'pending',
      incoming: Cj.boolean(json['incoming']) ?? false,
      createdAt: created == null ? null : DateTime.fromMillisecondsSinceEpoch(created),
    );
  }

  final String userId;
  final String displayName;
  final String? avatarUrl;

  /// `pending` or `accepted`.
  final String status;

  /// They asked me.
  final bool incoming;
  final DateTime? createdAt;

  bool get isFriend => status == 'accepted';
}

/// The closed beta (`README`, "Closed beta"): only approved accounts sync or use friends.
enum BetaStatus {
  approved,
  waitlist,
  blocked;

  static BetaStatus? fromName(String? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

/// What `redeem_invite` answered.
enum InviteResult {
  approved('approved'),
  invalid('invalid'),
  expired('expired'),
  blocked('blocked'),
  usedUp('used_up');

  const InviteResult(this.raw);
  final String raw;

  /// What to tell the user, in the device's language.
  String get message => switch (this) {
        approved => currentL10n().coreInviteApproved,
        invalid => currentL10n().coreInviteInvalid,
        expired => currentL10n().coreInviteExpired,
        blocked => currentL10n().coreAccountSyncUnavailable,
        usedUp => currentL10n().coreInviteUsedUp,
      };

  static InviteResult? fromRaw(String? raw) {
    for (final r in values) {
      if (r.raw == raw) return r;
    }
    return null;
  }
}

/// What `request_friend` answered.
enum FriendRequestResult {
  requested('requested'),
  accepted('accepted'),
  notFound('not_found'),
  self('self');

  const FriendRequestResult(this.raw);
  final String raw;

  static FriendRequestResult? fromRaw(String? raw) {
    for (final r in values) {
      if (r.raw == raw) return r;
    }
    return null;
  }
}

/// A title in a recommendation or a feed event: `{title, cover, item_key, external_ids, source_id, url}`.
class SharedTitle {
  const SharedTitle({
    required this.title,
    this.cover,
    required this.itemKey,
    this.externalIds = const {},
    this.sourceId,
    this.url,
  });

  factory SharedTitle.fromJson(JsonMap json) {
    final ids = <String, String>{};
    for (final entry in (Cj.object(json['external_ids']) ?? const <String, Object?>{}).entries) {
      final v = entry.value;
      final text = v is String ? v : (v is num ? Cj.integer(v).toString() : null);
      if (text != null) ids[entry.key] = text;
    }
    final itemKey = Cj.string(json['item_key']) ?? '';
    final rawSource = json['source_id'];
    var sourceId = rawSource is String ? int.tryParse(rawSource) : Cj.integer(rawSource);
    var url = Cj.string(json['url']);
    if (sourceId == null || url == null) {
      final parsed = CloudKeys.parseItem(itemKey);
      if (parsed != null) {
        sourceId ??= parsed.source;
        url ??= parsed.url;
      }
    }
    return SharedTitle(
      title: Cj.string(json['title']) ?? '',
      cover: Cj.string(json['cover']),
      itemKey: itemKey,
      externalIds: ids,
      sourceId: sourceId,
      url: url,
    );
  }

  /// The title a library row describes.
  factory SharedTitle.fromLibraryRow(CloudRow row) {
    final ids = <String, String>{};
    for (final entry in (Cj.object(row.data['external_ids']) ?? const <String, Object?>{}).entries) {
      final text = Cj.string(entry.value);
      if (text != null) ids[entry.key] = text;
    }
    final parsed = CloudKeys.parseItem(row.itemKey);
    return SharedTitle(
      title: Cj.string(row.data['title']) ?? '',
      cover: Cj.string(row.data['cover']),
      itemKey: row.itemKey,
      externalIds: ids,
      sourceId: parsed?.source,
      url: parsed?.url,
    );
  }

  final String title;
  final String? cover;
  final String itemKey;
  final Map<String, String> externalIds;

  /// The source's decimal id (a string in JSON: 64-bit ids don't survive JSON numbers in JavaScript).
  final int? sourceId;
  final String? url;

  JsonMap toJson() => {
    'title': title,
    'cover': cover,
    'item_key': itemKey,
    'external_ids': externalIds,
    'source_id': sourceId?.toString(),
    'url': url,
  };

  /// Manga keys start with `manga:`.
  bool get isManga => itemKey.startsWith('manga:');

  @override
  bool operator ==(Object other) =>
      other is SharedTitle && Cj.equals(other.toJson(), toJson());

  @override
  int get hashCode => Cj.hash(toJson());
}

class AccountRecommendation {
  const AccountRecommendation({
    required this.id,
    required this.sender,
    required this.recipient,
    required this.kind,
    required this.item,
    this.note = '',
    this.seen = false,
    this.createdAt,
  });

  static AccountRecommendation? fromJson(JsonMap json) {
    final id = Cj.string(json['id']);
    if (id == null) return null;
    final created = CloudTime.parse(Cj.string(json['created_at']) ?? '');
    return AccountRecommendation(
      id: id,
      sender: Cj.string(json['sender']) ?? '',
      recipient: Cj.string(json['recipient']) ?? '',
      kind: Cj.string(json['kind']) ?? 'manga',
      item: SharedTitle.fromJson(Cj.object(json['item']) ?? const {}),
      note: Cj.string(json['note']) ?? '',
      seen: Cj.boolean(json['seen']) ?? false,
      createdAt: created == null ? null : DateTime.fromMillisecondsSinceEpoch(created),
    );
  }

  final String id;
  final String sender;
  final String recipient;

  /// `manga`, `anime`, `movie` or `tv`.
  final String kind;
  final SharedTitle item;
  final String note;
  final bool seen;
  final DateTime? createdAt;

  AccountRecommendation markedSeen() => AccountRecommendation(
    id: id,
    sender: sender,
    recipient: recipient,
    kind: kind,
    item: item,
    note: note,
    seen: true,
    createdAt: createdAt,
  );
}

/// A feed event: `added`, `finished`, `started` or `rated`.
class AccountActivity {
  const AccountActivity({required this.id, required this.userId, required this.kind, required this.item, this.createdAt});

  static AccountActivity? fromJson(JsonMap json) {
    final id = Cj.string(json['id']);
    if (id == null) return null;
    final created = CloudTime.parse(Cj.string(json['created_at']) ?? '');
    return AccountActivity(
      id: id,
      userId: Cj.string(json['user_id']) ?? '',
      kind: Cj.string(json['kind']) ?? 'added',
      item: SharedTitle.fromJson(Cj.object(json['item']) ?? const {}),
      createdAt: created == null ? null : DateTime.fromMillisecondsSinceEpoch(created),
    );
  }

  final String id;
  final String userId;
  final String kind;
  final SharedTitle item;
  final DateTime? createdAt;
}

/// What the new device shows: the code for its QR (`yorin://login?code=`) and the 4-digit pair code.
class DeviceLoginStart {
  const DeviceLoginStart({required this.code, required this.pairCode, required this.expiresAt});

  final String code;
  final String pairCode;
  final DateTime expiresAt;

  static const redirectScheme = 'yorin';

  /// The QR code's text.
  String get link => Uri(scheme: redirectScheme, host: 'login', queryParameters: {'code': code}).toString();

  /// The code in a `yorin://login?code=` link (scanned or opened); null for anything else.
  static String? codeFrom(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.scheme.toLowerCase() != redirectScheme || uri.host.toLowerCase() != 'login') return null;
    final code = uri.queryParameters['code'];
    if (code == null || code.length < 20 || code.length > 64) return null;
    return code;
  }

  @override
  bool operator ==(Object other) =>
      other is DeviceLoginStart && other.code == code && other.pairCode == pairCode && other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(code, pairCode, expiresAt);
}

sealed class DeviceLoginPoll {
  const DeviceLoginPoll();
}

class DeviceLoginPending extends DeviceLoginPoll {
  const DeviceLoginPending();
}

class DeviceLoginExpired extends DeviceLoginPoll {
  const DeviceLoginExpired();
}

class DeviceLoginApproved extends DeviceLoginPoll {
  const DeviceLoginApproved(this.tokenHash);
  final String tokenHash;
}

/// What approving answered: which device to check the pair code on.
class DeviceLoginApproval {
  const DeviceLoginApproval({required this.deviceName, required this.platform, this.pairCode});
  final String deviceName;
  final String platform;
  final String? pairCode;
}
