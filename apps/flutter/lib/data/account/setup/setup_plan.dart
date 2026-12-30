/// `plan(rows, local, platform)`: pure, the same on every app (iOS `YorinAccount/Setup/SetupPlan.swift`, `README`,
/// "Setup › Apply plan"). No Flutter imports.
library;

import '../cloud_json.dart';
import 'setup_key.dart';
import 'setup_row.dart';

enum SetupOs { ios, android, desktop }

class SetupPlatform {
  const SetupPlatform(this.os, {this.installer});

  final SetupOs os;

  /// Android and TV: `private`, `shizuku`, `packageinstaller` or `legacy`; null counts as the system installer.
  final String? installer;

  static const ios = SetupPlatform(SetupOs.ios);

  /// The formats this platform runs (`README`, "Setup › Formats per platform").
  Set<String> get formats => switch (os) {
    SetupOs.ios || SetupOs.desktop => const {'yorin-js', 'aidoku', 'shiori', 'zangetsu', 'lnreader', 'nuvio'},
    SetupOs.android => const {'mihon-apk', 'aniyomi-apk', 'yorin-js', 'shiori', 'zangetsu', 'lnreader', 'nuvio'},
  };
}

/// What this device has: the setup keys of its installed items and the ids of its installed sources.
class SetupLocal {
  const SetupLocal({this.installed = const {}, this.sources = const {}});
  final Set<String> installed;
  final Set<String> sources;
}

class SetupPlanEntry {
  const SetupPlanEntry(this.key, this.reason);
  final String key;
  final String reason;

  @override
  bool operator ==(Object other) => other is SetupPlanEntry && other.key == key && other.reason == reason;
  @override
  int get hashCode => Object.hash(key, reason);
  @override
  String toString() => '$key ($reason)';
}

class SetupPlanResult {
  final install = <String>[];
  final update = <String>[];
  final remove = <String>[];
  final needsUser = <SetupPlanEntry>[];
  final unavailable = <SetupPlanEntry>[];
  final failed = <SetupPlanEntry>[];
  final later = <String>[];
}

abstract final class SetupPlan {
  static const repoFormats = {
    'mihon-apk', 'aniyomi-apk', 'yorin-js', 'aidoku', 'shiori', 'zangetsu', 'lnreader', 'nuvio', //
  };
  static const extFormats = {'mihon-apk', 'aniyomi-apk', 'yorin-js', 'aidoku'};
  static const servers = {'opds', 'jellyfin', 'suwayomi'};

  static SetupPlanResult plan(List<SetupRow> rows, SetupLocal local, SetupPlatform platform) {
    final out = SetupPlanResult();
    for (final row in rows) {
      _place(row, local, platform, out);
    }
    out.install.sort(codePointCompare);
    out.update.sort(codePointCompare);
    out.remove.sort(codePointCompare);
    out.later.sort(codePointCompare);
    for (final list in [out.needsUser, out.unavailable, out.failed]) {
      list.sort((a, b) => codePointCompare(a.key, b.key));
    }
    return out;
  }

  /// UTF-8 byte order (Swift's `utf8.lexicographicallyPrecedes`); for valid strings it equals code point order.
  static int codePointCompare(String a, String b) {
    final ra = a.runes.toList(), rb = b.runes.toList();
    final n = ra.length < rb.length ? ra.length : rb.length;
    for (var i = 0; i < n; i++) {
      if (ra[i] != rb[i]) return ra[i].compareTo(rb[i]);
    }
    return ra.length.compareTo(rb.length);
  }

  static void _place(SetupRow row, SetupLocal local, SetupPlatform platform, SetupPlanResult out) {
    final key = row.key;
    // 1. Tombstones remove what this device has, and are never shown.
    if (row.deleted) {
      if (local.installed.contains(key)) out.remove.add(key);
      return;
    }
    // 2. Invalid keys, and rows whose kind isn't the key's first segment.
    final parsed = SetupKey.parse(key);
    final colon = key.indexOf(':');
    final firstSegment = colon < 0 ? key : key.substring(0, colon);
    if (parsed is SetupKeyInvalid || row.kind != firstSegment) {
      out.failed.add(SetupPlanEntry(key, 'invalid'));
      return;
    }
    // 3. Unknown kinds, formats and servers.
    if (parsed is! SetupKeyParsed || !_isKnown(parsed.key)) {
      out.unavailable.add(SetupPlanEntry(key, 'unknown'));
      return;
    }
    final item = parsed.key;
    // 4. Formats this platform can't run.
    final format = _runnableFormat(item);
    if (format != null && !platform.formats.contains(format)) {
      out.unavailable.add(SetupPlanEntry(key, 'platform'));
      return;
    }
    // 5. Already here: apply the row's state.
    if (local.installed.contains(key)) {
      out.update.add(key);
      return;
    }
    // 6. Required fields.
    final field = _requiredField(item);
    if (field != null && row.text(field).isEmpty) {
      out.failed.add(SetupPlanEntry(key, 'invalid'));
      return;
    }
    switch (item) {
      case SetupAddon() when Cj.boolean(row.data['needs_secret']) == true:
        out.needsUser.add(SetupPlanEntry(key, 'secret'));
      case SetupServer(:final server, :final user):
        if (server == 'jellyfin' || user.isNotEmpty) {
          out.needsUser.add(SetupPlanEntry(key, 'sign_in'));
        } else {
          out.install.add(key);
        }
      case SetupExt(:final format) when format == 'mihon-apk' || format == 'aniyomi-apk':
        final installer = platform.installer ?? 'packageinstaller';
        final silent = format == 'mihon-apk'
            ? (installer == 'private' || installer == 'shizuku')
            : installer == 'shizuku';
        if (silent) {
          out.install.add(key);
        } else {
          out.needsUser.add(SetupPlanEntry(key, 'system_installer'));
        }
      case SetupSource(:final id):
        if (local.sources.contains(id)) {
          out.install.add(key);
        } else {
          out.later.add(key);
        }
      default:
        out.install.add(key);
    }
  }

  static bool _isKnown(SetupKey item) => switch (item) {
    SetupRepo(:final format) => repoFormats.contains(format),
    SetupExt(:final format) => extFormats.contains(format),
    SetupPluginKey(:final format) => format == 'lnreader',
    SetupAddon(:final format) => format == 'stremio',
    SetupServer(:final server) => servers.contains(server),
    _ => true,
  };

  static String? _runnableFormat(SetupKey item) => switch (item) {
    SetupRepo(:final format) => format,
    SetupExt(:final format) => format,
    _ => null,
  };

  static String? _requiredField(SetupKey item) => switch (item) {
    SetupExt() || SetupMedia() || SetupPluginKey() || SetupNuvio() => 'repo_url',
    SetupAddon() => 'transport_url',
    SetupServer() => 'url',
    _ => null,
  };
}
