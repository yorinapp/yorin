/// What the setup sheet and the Account row show, worked out from the mirror (iOS
/// `YorinAccount/Setup/SetupOverview.swift`, `docs/setup-sync.md`, "The notice"). No Flutter imports.
library;

import '../cloud_json.dart';
import '../cloud_row.dart';
import 'setup_key.dart';
import 'setup_mirror.dart';
import 'setup_row.dart';
import 'setup_skips.dart';
import '../../../l10n/l10n.dart';

class SetupOverviewItem {
  const SetupOverviewItem({
    required this.key,
    required this.kind,
    required this.name,
    required this.status,
    required this.reason,
    this.fields = const {},
  });

  final String key;
  final String kind;
  final String name;
  final SetupStatus status;

  /// The plan's or the install's reason (`secret`, `sign_in`, `system_installer`, `platform`, or an error text).
  final String reason;

  /// The row's text fields without secrets (name, url, user, preset...), to prefill a sign-in form.
  final Map<String, String> fields;

  String get id => key;

  String get monogram => name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase();

  /// The second line under the name.
  String get why => switch (reason) {
    'secret' => currentL10n().coreSetupWhySecret,
    'sign_in' => currentL10n().coreSetupWhySignIn,
    'system_installer' => currentL10n().coreSetupWhyInstaller,
    'platform' => currentL10n().coreSetupWhyPlatform,
    'unknown' => currentL10n().coreSetupWhyUnknown,
    _ => reason.isEmpty ? currentL10n().coreSetupWhyNotFinished : reason,
  };

  /// The button on a Needs you row.
  String get action => switch (reason) {
    'secret' => currentL10n().coreSetupAddLink,
    'system_installer' => currentL10n().browseInstall,
    _ => currentL10n().coreSetupSignIn,
  };

  /// Installed from the sheet itself (Install, Install all), not by opening a page.
  bool get installsHere => reason == 'system_installer';
}

class SetupOverview {
  /// Items on this device and everything that wants it.
  int ready = 0;
  int total = 0;
  final needsYou = <SetupOverviewItem>[];
  final failed = <SetupOverviewItem>[];

  /// "Not on this device": this device can't run them; the account keeps them for the ones that can.
  final unavailable = <SetupOverviewItem>[];
  final done = <SetupOverviewItem>[];

  /// Rows the user chose not to set up on this device ("Don't set up here").
  final skipped = <SetupOverviewItem>[];

  /// Not on this device and not yet shown once.
  int newUnavailable = 0;
  Millis? lastChange;

  bool get isEmpty => total == 0 && unavailable.isEmpty && skipped.isEmpty;

  /// "14 of 17 ready · 2 need you".
  String get subtitle {
    final parts = ['$ready of $total ready'];
    if (needsYou.isNotEmpty) parts.add('${needsYou.length} need${needsYou.length == 1 ? 's' : ''} you');
    if (failed.isNotEmpty) parts.add('${failed.length} failed');
    return parts.join(' · ');
  }

  /// "6 Android extensions, 1 server".
  String get unavailableLine {
    var android = 0, servers = 0, other = 0;
    for (final item in unavailable) {
      if (item.key.startsWith('ext:mihon-apk:') ||
          item.key.startsWith('ext:aniyomi-apk:') ||
          item.key.startsWith('repo:mihon-apk:') ||
          item.key.startsWith('repo:aniyomi-apk:')) {
        android++;
      } else if (item.kind == 'server') {
        servers++;
      } else {
        other++;
      }
    }
    return [
      if (android > 0) '$android Android extension${android == 1 ? '' : 's'}',
      if (servers > 0) '$servers server${servers == 1 ? '' : 's'}',
      if (other > 0) '$other other item${other == 1 ? '' : 's'}',
    ].join(', ');
  }

  /// "3 repos, 8 sources, 2 plugins, 1 add-on".
  String get doneLine {
    final counts = <String, int>{};
    for (final item in done) {
      counts.update(_noun(item.kind), (v) => v + 1, ifAbsent: () => 1);
    }
    const order = ['repo', 'source', 'plugin', 'add-on', 'server', 'setting'];
    return [
      for (final noun in order)
        if (counts[noun] != null) '${counts[noun]} ${counts[noun] == 1 ? noun : '${noun}s'}',
    ].join(', ');
  }

  static String _noun(String kind) => switch (kind) {
    'repo' => 'repo',
    'ext' || 'media' => 'source',
    'plugin' || 'nuvio' => 'plugin',
    'addon' => 'add-on',
    'server' => 'server',
    _ => 'setting',
  };

  /// Builds the overview. Tombstones and rows waiting for their source are not listed. A key in [skipped] that is
  /// Failed, Needs you or Not on this device moves to `skipped` and leaves the groups and the counts.
  static SetupOverview build(Map<String, SetupMirrorEntry> entries, {Millis? lastChange, Set<String> skipped = const {}}) {
    final overview = SetupOverview()..lastChange = lastChange;
    final dependents = SetupSkips.dependents(skipped, entries.values.map((e) => e.row).toList());
    final sorted = entries.values.toList()..sort((a, b) => a.row.key.compareTo(b.row.key));
    for (final entry in sorted) {
      if (entry.row.deleted) continue;
      final row = entry.row;
      final item = SetupOverviewItem(
        key: row.key,
        kind: row.kind,
        name: displayName(row),
        status: entry.status,
        reason: entry.reason ?? '',
        fields: {
          for (final e in row.data.entries)
            if (e.value is String && !SetupSecrets.isSecretKey(e.key)) e.key: e.value as String,
        },
      );
      if (dependents.contains(row.key) && !skipped.contains(row.key) && entry.status != SetupStatus.done) continue;
      if (skipped.contains(row.key) && entry.status != SetupStatus.done) {
        if (entry.status == SetupStatus.needsUser ||
            entry.status == SetupStatus.failed ||
            entry.status == SetupStatus.unavailable) {
          overview.skipped.add(item);
        }
        continue;
      }
      switch (entry.status) {
        case SetupStatus.done:
          overview.done.add(item);
        case SetupStatus.needsUser:
          overview.needsYou.add(item);
        case SetupStatus.failed:
          overview.failed.add(item);
        case SetupStatus.unavailable:
          overview.unavailable.add(item);
          if (!entry.noticed) overview.newUnavailable++;
        case SetupStatus.pending:
        case SetupStatus.later:
          break;
      }
    }
    overview.ready = overview.done.length;
    overview.total = overview.done.length + overview.needsYou.length + overview.failed.length;
    return overview;
  }

  static String displayName(SetupRow row) {
    for (final field in const ['name', 'title']) {
      final text = Cj.string(row.data[field]);
      if (text != null && text.isNotEmpty) return text;
    }
    final parsed = SetupKey.parse(row.key);
    if (parsed is! SetupKeyParsed) return row.key;
    String host(String url) {
      final h = Uri.tryParse(url)?.host ?? '';
      return h.isEmpty ? url : h;
    }

    return switch (parsed.key) {
      SetupRepo(:final url) || SetupAddon(:final url) || SetupServer(:final url) => host(url),
      SetupExt(:final pkg) => pkg,
      SetupMedia(:final id) || SetupNuvio(:final id) || SetupPluginKey(:final id) => id,
      SetupSource(:final id) => currentL10n().coreSetupSource(id),
      SetupLangs() => currentL10n().coreSetupLanguages,
    };
  }
}
