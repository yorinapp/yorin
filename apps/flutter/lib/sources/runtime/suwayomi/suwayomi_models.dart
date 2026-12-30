import '../../../l10n/l10n.dart';

/// What a Suwayomi server is.
class SuwayomiAbout {
  const SuwayomiAbout({required this.name, required this.version});
  final String name;
  final String version;
}

/// An installed source on the server. Stored with the server record so its titles keep a source offline.
class SuwayomiSourceInfo {
  const SuwayomiSourceInfo({
    required this.id,
    required this.name,
    required this.lang,
    required this.displayName,
    this.iconUrl,
    this.isNsfw = false,
    this.supportsLatest = false,
  });

  /// The source's id on the server (a Tachiyomi source id, as text).
  final String id;
  final String name;
  final String lang;
  final String displayName;

  /// Server path of the icon (`/api/v1/extension/icon/…`).
  final String? iconUrl;
  final bool isNsfw;
  final bool supportsLatest;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'lang': lang,
        'displayName': displayName,
        'iconURL': iconUrl,
        'isNSFW': isNsfw,
        'supportsLatest': supportsLatest,
      };

  /// Reads both this app's and the iOS record's key spellings.
  factory SuwayomiSourceInfo.fromJson(Map<String, Object?> json) => SuwayomiSourceInfo(
        id: '${json['id']}',
        name: (json['name'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? 'all',
        displayName: (json['displayName'] as String?) ?? (json['name'] as String?) ?? '',
        iconUrl: (json['iconURL'] ?? json['iconUrl']) as String?,
        isNsfw: (json['isNSFW'] ?? json['isNsfw']) == true,
        supportsLatest: json['supportsLatest'] == true,
      );
}

class SuwayomiExtension {
  const SuwayomiExtension({
    required this.pkgName,
    required this.name,
    required this.lang,
    required this.versionName,
    this.iconUrl,
    this.isInstalled = false,
    this.hasUpdate = false,
    this.isObsolete = false,
    this.isNsfw = false,
  });

  final String pkgName;
  final String name;
  final String lang;
  final String versionName;
  final String? iconUrl;
  final bool isInstalled;
  final bool hasUpdate;
  final bool isObsolete;
  final bool isNsfw;

  String get id => pkgName;
}

enum SuwayomiBrowseType {
  popular('POPULAR'),
  latest('LATEST'),
  search('SEARCH');

  const SuwayomiBrowseType(this.value);
  final String value;
}

enum SuwayomiExtensionAction { install, update, uninstall }

enum SuwayomiFailure { invalidAddress, unauthorized, notSuwayomi, server, removed }

class SuwayomiException implements Exception {
  const SuwayomiException(this.failure, {this.status, this.message});
  final SuwayomiFailure failure;
  final int? status;
  final String? message;

  @override
  String toString() => switch (failure) {
        SuwayomiFailure.invalidAddress => currentL10n().coreSuwayomiInvalidAddress,
        SuwayomiFailure.unauthorized => currentL10n().coreSuwayomiUnauthorized,
        SuwayomiFailure.notSuwayomi => currentL10n().coreSuwayomiNotFound(status ?? 0),
        SuwayomiFailure.server => currentL10n().coreSuwayomiServerSaid(message ?? ''),
        SuwayomiFailure.removed => currentL10n().coreSuwayomiRemoved,
      };
}
