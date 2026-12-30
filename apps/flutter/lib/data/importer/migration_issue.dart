/// One thing the update from the native app could not bring over: what to tell the user (with how to fix it) and the
/// exact names of what is missing. Kept on the device ([MigrationIssueKeys.issues]) until the next import, so the list
/// is not lost when the welcome page is closed. No Flutter imports.
library;

import 'dart:convert';

import '../settings/setting_keys.dart';
import '../settings/setting_value.dart';
import '../settings/settings_store.dart';

/// Where in the app the user fixes it.
enum MigrationArea { titles, sources, servers, trackers, account, downloads, translation, settings }

class MigrationIssue {
  const MigrationIssue(this.message, {required this.area, this.items = const [], this.detail});

  /// A whole sentence in the app's language, with what to do.
  final String message;
  final MigrationArea area;

  /// Every missing thing by name, never cut short.
  final List<String> items;

  /// The technical reason, for a bug report; not shown.
  final String? detail;

  MigrationIssue withItems(List<String> items) => MigrationIssue(message, area: area, items: items, detail: detail);

  Map<String, Object?> toJson() => {'message': message, 'area': area.name, 'items': items, 'detail': ?detail};

  static MigrationIssue? fromJson(Object? json) {
    if (json is! Map || json['message'] is! String) return null;
    return MigrationIssue(
      json['message'] as String,
      area: MigrationArea.values.asNameMap()[json['area']] ?? MigrationArea.settings,
      items: [for (final i in (json['items'] as List? ?? const [])) '$i'],
      detail: json['detail'] as String?,
    );
  }

  @override
  String toString() => items.isEmpty ? message : '$message\n${items.join('\n')}';
}

abstract final class MigrationIssueKeys {
  /// The last import's issues as JSON, on this device only.
  static const issues = StringKey('migration_issues', SettingKind.string, '', synced: false);
}

Future<void> saveMigrationIssues(SettingsStore settings, List<MigrationIssue> issues) =>
    settings.set(MigrationIssueKeys.issues, issues.isEmpty ? '' : jsonEncode([for (final i in issues) i.toJson()]));

List<MigrationIssue> loadMigrationIssues(SettingsStore settings) {
  final text = settings.get(MigrationIssueKeys.issues);
  if (text.isEmpty) return const [];
  try {
    return [for (final i in jsonDecode(text) as List) ?MigrationIssue.fromJson(i)];
  } on Object {
    return const [];
  }
}
