/// Which Yorin server a CloudStream repository belongs to, and what an extension row shows. Pure, so the Browse list,
/// the repository page and the server page agree. Port of iOS `CloudStreamRepoLogic`.
library;

import 'dart:convert';

import 'yorin_server_client.dart';
import '../../../l10n/l10n.dart';

/// A server as far as routing needs it.
class CloudStreamHost {
  const CloudStreamHost({
    required this.serverId,
    required this.isOnThisIPhone,
    required this.isConnected,
    required this.repoUrls,
  });
  final int serverId;
  final bool isOnThisIPhone;
  final bool isConnected;
  final List<String> repoUrls;
}

/// What one extension row offers.
enum CloudStreamAction { install, update, remove }

/// The state of one row: idle, working (installing, updating, removing) or failed with the engine's message.
sealed class CloudStreamProgress {
  const CloudStreamProgress();

  /// "Installing…", "Updating…", "Removing…"; null when nothing runs.
  String? get workingText => switch (this) {
        CloudStreamWorking(action: CloudStreamAction.install) => 'Installing…',
        CloudStreamWorking(action: CloudStreamAction.update) => 'Updating…',
        CloudStreamWorking(action: CloudStreamAction.remove) => 'Removing…',
        _ => null,
      };
}

class CloudStreamIdle extends CloudStreamProgress {
  const CloudStreamIdle();

  @override
  bool operator ==(Object other) => other is CloudStreamIdle;

  @override
  int get hashCode => 0;
}

class CloudStreamWorking extends CloudStreamProgress {
  const CloudStreamWorking(this.action);
  final CloudStreamAction action;

  @override
  bool operator ==(Object other) => other is CloudStreamWorking && other.action == action;

  @override
  int get hashCode => action.hashCode;
}

class CloudStreamFailed extends CloudStreamProgress {
  const CloudStreamFailed(this.message);
  final String message;

  @override
  bool operator ==(Object other) => other is CloudStreamFailed && other.message == message;

  @override
  int get hashCode => message.hashCode;
}

/// Items split into the ones with no group and one list per group.
typedef CloudStreamGrouped<T> = ({List<T> plain, List<({String name, List<T> items})> groups});

abstract final class CloudStreamRepoLogic {
  /// A link compared without the scheme prefix, case, a trailing slash or a `cloudstreamrepo:` wrapper.
  static String key(String url) {
    var text = url.trim().toLowerCase();
    for (final prefix in const ['cloudstreamrepo://', 'cloudstreamrepo:', 'https://', 'http://']) {
      if (text.startsWith(prefix)) text = text.substring(prefix.length);
    }
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }

  /// The server that hosts [url]: one that lists it, a connected one before a paused one, this iPhone first.
  static int? serverHosting(String url, List<CloudStreamHost> hosts) {
    final wanted = key(url);
    final mine = [
      for (final h in hosts)
        if (h.repoUrls.any((u) => key(u) == wanted)) h,
    ];
    int rank(CloudStreamHost h) => (h.isConnected ? 0 : 2) + (h.isOnThisIPhone ? 0 : 1);
    // A stable sort, as Swift's `sorted` keeps equal ones in order here.
    final indexed = [for (var i = 0; i < mine.length; i++) (i, mine[i])]
      ..sort((a, b) {
        final r = rank(a.$2).compareTo(rank(b.$2));
        return r != 0 ? r : a.$1.compareTo(b.$1);
      });
    return indexed.firstOrNull?.$2.serverId;
  }

  /// Whether the repository offers a newer version than the installed one (numbers compare as numbers).
  static bool hasUpdate(YorinServerExtension ext) {
    final installed = ext.installedVersion;
    final latest = ext.version;
    if (installed == null || latest == null || installed == latest) return false;
    final a = int.tryParse(installed);
    final b = int.tryParse(latest);
    if (a != null && b != null) return b > a;
    return compareNumeric(latest, installed) > 0;
  }

  /// `String.compare(options: .numeric)`: runs of digits compare as numbers, the rest as text.
  static int compareNumeric(String a, String b) {
    final pattern = RegExp(r'\d+|\D+');
    final x = pattern.allMatches(a).map((m) => m.group(0)!).toList();
    final y = pattern.allMatches(b).map((m) => m.group(0)!).toList();
    for (var i = 0; i < x.length && i < y.length; i++) {
      final nx = int.tryParse(x[i]);
      final ny = int.tryParse(y[i]);
      final c = nx != null && ny != null ? nx.compareTo(ny) : x[i].compareTo(y[i]);
      if (c != 0) return c;
    }
    return x.length.compareTo(y.length);
  }

  /// The buttons a row shows when nothing is running.
  static List<CloudStreamAction> actions(YorinServerExtension ext) {
    if (!ext.isInstalled) return const [CloudStreamAction.install];
    return hasUpdate(ext) ? const [CloudStreamAction.update, CloudStreamAction.remove] : const [CloudStreamAction.remove];
  }

  /// Updates first, then installed, then the rest, each by name.
  static List<YorinServerExtension> ordered(List<YorinServerExtension> list) {
    int rank(YorinServerExtension e) => hasUpdate(e) ? 0 : (e.isInstalled ? 1 : 2);
    return [...list]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  }

  /// "Installed · v4", "v4", "Update to v5 · installed v4".
  static String versionLine(YorinServerExtension ext) {
    final installed = ext.installedVersion;
    final latest = ext.version;
    if (hasUpdate(ext) && installed != null && latest != null) {
      return currentL10n().coreExtensionUpdateLine(latest, installed);
    }
    if (installed != null) return currentL10n().coreExtensionInstalledLine(installed);
    return latest == null ? '' : 'v$latest';
  }

  /// What a paused engine says: this iPhone's engine starts with the app, a server may be off.
  static String? stateLine({required bool isOnThisIPhone, required bool isConnected, required bool isChecking}) {
    if (isConnected) return null;
    if (isOnThisIPhone && isChecking) return currentL10n().coreExtensionsStartingOnIphone;
    return isOnThisIPhone ? currentL10n().coreExtensionsPausedOnIphone : currentL10n().coreServerNotAnswering;
  }

  /// Items split into the ones with no group and one list per group, groups in first-seen order; within a group the
  /// [isLead] item (the repository row) comes first.
  static CloudStreamGrouped<T> grouped<T>(List<T> items, {required String? Function(T) group, required bool Function(T) isLead}) {
    final plain = <T>[];
    final names = <String>[];
    final buckets = <String, List<T>>{};
    for (final item in items) {
      final name = group(item);
      if (name == null) {
        plain.add(item);
        continue;
      }
      if (!buckets.containsKey(name)) names.add(name);
      (buckets[name] ??= []).add(item);
    }
    return (
      plain: plain,
      groups: [
        for (final name in names)
          (
            name: name,
            items: [...buckets[name]!.where(isLead), ...buckets[name]!.where((i) => !isLead(i))],
          ),
      ],
    );
  }

  /// The saved form of the repositories each server listed (keys are server IDs as text).
  static String encodeCache(Map<int, List<YorinServerRepo>> cache) => jsonEncode({
        for (final entry in cache.entries) '${entry.key}': [for (final r in entry.value) r.toJson()],
      });

  static Map<int, List<YorinServerRepo>> decodeCache(String? text) {
    if (text == null) return {};
    try {
      final raw = jsonDecode(text);
      if (raw is! Map) return {};
      return {
        for (final entry in raw.entries)
          if (int.tryParse('${entry.key}') case final id? when entry.value is List)
            id: [for (final r in entry.value as List) ?YorinServerRepo.fromJson(r)],
      };
    } on FormatException {
      return {};
    }
  }

  /// The installed extension's name in a managed add-on key (`yorin-server://<serverId>/<internalName>`).
  static String? internalNameOfKey(String managedKey) {
    final parts = managedKey.split('/');
    return parts.isEmpty ? null : parts.last;
  }
}

/// "AllMovieLand installed": what the repository page tells after an action finishes, with Open when the add-on exists.
class CloudStreamNotice {
  const CloudStreamNotice({required this.id, required this.name, required this.action, this.addonKey});
  final int id;
  final String name;
  final CloudStreamAction action;
  final String? addonKey;

  String get text => switch (action) {
        CloudStreamAction.install => '$name installed. Find it in Browse.',
        CloudStreamAction.update => '$name updated.',
        CloudStreamAction.remove => '$name removed.',
      };
}
