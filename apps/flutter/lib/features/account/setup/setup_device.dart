/// This device's setup, read from and applied to the app's stores (iOS `SetupDevice.swift` and `SetupApplier.swift`,
/// `docs/setup-sync.md`). What it writes down never holds a secret.
///
/// Each family of setup items (JS manga extensions, media sources, novel plugins, Stremio add-ons, servers, source
/// choices) is a [SetupStore]. A family with no store on this build is neither collected nor tombstoned; its rows
/// are listed as failed with a plain reason, so nothing is lost and another device keeps them.
library;

import '../../../data/account/cloud_json.dart';
import '../../../data/account/setup/setup_key.dart';
import '../../../data/account/setup/setup_mirror.dart';
import '../../../data/account/setup/setup_overview.dart';
import '../../../data/account/setup/setup_plan.dart';
import '../../../data/account/setup/setup_row.dart';
import '../../../data/account/setup/setup_sync.dart';
import '../../../l10n/l10n.dart';
import 'setup_stores.dart' show MediaSetupStore, NovelSetupStore;

/// What carrying out one planned row ended in.
sealed class SetupOutcome {
  const SetupOutcome();
}

class SetupDone extends SetupOutcome {
  const SetupDone();
}

class SetupNeedsUser extends SetupOutcome {
  const SetupNeedsUser(this.reason);
  final String reason;
}

class SetupFailed extends SetupOutcome {
  const SetupFailed(this.reason);
  final String reason;
}

/// What one store found on this device.
class SetupGather {
  final items = <SetupItem>[];
  final present = <String>{};

  /// Key prefixes this collection read completely.
  final covered = <String>{};

  void add(SetupKey key, JsonMap data) {
    final text = key.string;
    if (text != null) items.add(SetupItem(key: text, data: data));
  }

  void addPresent(SetupKey key) {
    final text = key.string;
    if (text != null) present.add(text);
  }
}

/// One family of setup items on this device.
abstract interface class SetupStore {
  /// Adds what this device has to [gather].
  Future<void> collect(SetupGather gather);

  /// Whether this store sets up [key].
  bool handles(SetupKey key);

  /// Installs (or, with [updating], applies the row's state to) the item [row] names.
  Future<SetupOutcome> install(SetupRow row, SetupKey key, {required bool updating, required Map<String, SetupRow> mirror});

  /// Carries out a tombstone; false when it couldn't.
  Future<bool> remove(SetupRow row, SetupKey key);

  /// The ids of the sources this store has installed (for `source:<id>` rows).
  Future<Set<String>> installedSourceIds();
}

/// The repo row's own URL text when the mirror has one for this normalised URL.
Uri? setupRepoUrl(String format, String normalized, Map<String, SetupRow> mirror) {
  final key = SetupRepo(format, normalized).string ?? '';
  final text = mirror[key]?.text('url') ?? '';
  return Uri.tryParse(text.isEmpty ? normalized : text) ?? Uri.tryParse(normalized);
}

String setupNormalized(String url) => SetupUrl.normalize(url) ?? url;

JsonMap setupRepoData(String url, String kind) {
  final host = Uri.tryParse(url)?.host ?? '';
  return {'url': url, 'name': host.isEmpty ? url : host, 'kind': kind};
}

/// A short, plain reason for the Failed group.
String setupReason(Object error) {
  final text = error.toString();
  if (text.contains('does not match')) return currentL10n().accountSetupChecksum;
  return text.replaceFirst(RegExp(r'^(Exception|StateError|Bad state|Invalid argument\(s\)): '), '');
}

class AppSetupDevice implements SetupSyncDevice {
  AppSetupDevice({
    required this.stores,
    required this.platform,
    required this.skipped,
    required this.retrying,
    this.afterApply,
  });

  final List<SetupStore> stores;
  final SetupPlatform platform;

  /// "Don't set up here" keys, and the keys whose Retry is running.
  final Set<String> Function() skipped;
  final Set<String> Function() retrying;

  /// Called after applying, so the app reloads its sources.
  final Future<void> Function()? afterApply;

  @override
  Future<SetupCollection> collect() async {
    final gather = SetupGather();
    for (final store in stores) {
      try {
        await store.collect(gather);
      } catch (_) {
        // A store that can't be read this time covers nothing, so nothing of it is judged removed.
      }
    }
    final covered = Set.of(gather.covered);
    return SetupCollection(
      items: gather.items,
      present: gather.present,
      covers: (key) => covered.any(key.startsWith),
    );
  }

  Future<Set<String>> installedSourceIds() async => (await installedSourceKinds()).keys.toSet();

  /// Each installed source's decimal id with its `source` row kind: `manga`, `media` or `novel` (iOS
  /// `installedSourceKinds`; a source id that is in two stores is the manga one, then media).
  Future<Map<String, String>> installedSourceKinds() async {
    final kinds = <String, String>{};
    for (final store in [
      ...stores.whereType<NovelSetupStore>(),
      ...stores.whereType<MediaSetupStore>(),
      ...stores.where((s) => s is! NovelSetupStore && s is! MediaSetupStore),
    ]) {
      try {
        final kind = switch (store) {
          NovelSetupStore() => 'novel',
          MediaSetupStore() => 'media',
          _ => 'manga',
        };
        for (final id in await store.installedSourceIds()) {
          kinds[id] = kind;
        }
      } catch (_) {}
    }
    return kinds;
  }

  static bool _hasInstalledKind(String key) =>
      const ['repo:', 'ext:', 'media:', 'plugin:', 'nuvio:', 'addon:', 'server:'].any(key.startsWith);

  @override
  Future<SetupSyncReport> apply(SetupMirror mirror) => applyOnly(mirror, null);

  Future<SetupSyncReport> applyOnly(SetupMirror mirror, Set<String>? only) async {
    final report = SetupSyncReport();
    final rows = mirror.toPlan(including: retrying(), skipping: skipped(), only: only);
    if (rows.isEmpty) return report;

    final collection = await collect();
    final installed = {
      ...collection.items.map((i) => i.key).where(_hasInstalledKind),
      ...collection.present.where(_hasInstalledKind),
    };
    final local = SetupLocal(installed: installed, sources: await installedSourceIds());
    final plan = SetupPlan.plan(rows, local, platform);
    final byKey = {for (final row in rows) row.key: row};
    final mirrorRows = {for (final e in mirror.entries.entries) e.key: e.value.row};

    for (final entry in plan.unavailable) {
      mirror.record(entry.key, SetupStatus.unavailable, reason: entry.reason);
    }
    for (final entry in plan.failed) {
      mirror.record(entry.key, SetupStatus.failed, reason: entry.reason);
    }
    for (final entry in plan.needsUser) {
      mirror.record(entry.key, SetupStatus.needsUser, reason: entry.reason);
    }
    for (final key in plan.later) {
      mirror.record(key, SetupStatus.later, applied: false);
    }

    // Removals first, then repos before what comes from them, then the rest.
    for (final key in plan.remove) {
      final row = byKey[key];
      if (row == null) continue;
      if (await _remove(row)) {
        mirror.recordRemoved(key);
        report.removed++;
      } else {
        mirror.record(key, SetupStatus.failed, reason: currentL10n().accountSetupCouldntRemove, applied: false);
      }
    }
    const order = ['repo', 'ext', 'media', 'plugin', 'nuvio', 'addon', 'server', 'langs', 'source'];
    int rank(String key) {
      final index = order.indexOf(byKey[key]?.kind ?? '');
      return index < 0 ? order.length : index;
    }

    final work = [...plan.install, ...plan.update]
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.compareTo(b);
      });
    final updating = plan.update.toSet();
    for (final key in work) {
      final row = byKey[key];
      if (row == null) continue;
      final outcome = await _install(row, mirrorRows, updating: updating.contains(key));
      switch (outcome) {
        case SetupDone():
          mirror.record(key, SetupStatus.done);
          if (!updating.contains(key)) report.installed++;
        case SetupNeedsUser(:final reason):
          mirror.record(key, SetupStatus.needsUser, reason: reason);
        case SetupFailed(:final reason):
          mirror.record(key, SetupStatus.failed, reason: reason);
      }
    }
    mirror.commit();
    await afterApply?.call();
    final overview = SetupOverview.build(mirror.entries, skipped: skipped());
    report
      ..needsUser = overview.needsYou.length
      ..failed = overview.failed.length;
    return report;
  }

  /// Native `SetupSync.installAll`: installs rows waiting on the user's go-ahead (`system_installer`), whatever the
  /// plan would say.
  Future<void> installNow(SetupMirror mirror, Set<String> keys) async {
    final mirrorRows = {for (final e in mirror.entries.entries) e.key: e.value.row};
    for (final key in keys) {
      final row = mirrorRows[key];
      if (row == null || row.deleted) continue;
      switch (await _install(row, mirrorRows, updating: false)) {
        case SetupDone():
          mirror.record(key, SetupStatus.done);
        case SetupNeedsUser(:final reason):
          mirror.record(key, SetupStatus.needsUser, reason: reason);
        case SetupFailed(:final reason):
          mirror.record(key, SetupStatus.failed, reason: reason);
      }
    }
    mirror.commit();
    await afterApply?.call();
  }

  SetupStore? _storeFor(SetupKey key) {
    for (final store in stores) {
      if (store.handles(key)) return store;
    }
    return null;
  }

  Future<SetupOutcome> _install(SetupRow row, Map<String, SetupRow> mirror, {required bool updating}) async {
    final parsed = SetupKey.parse(row.key);
    if (parsed is! SetupKeyParsed) return const SetupFailed('invalid');
    final store = _storeFor(parsed.key);
    if (store == null) return SetupFailed(currentL10n().accountSetupUnsupported);
    try {
      return await store.install(row, parsed.key, updating: updating, mirror: mirror);
    } catch (error) {
      return SetupFailed(setupReason(error));
    }
  }

  Future<bool> _remove(SetupRow row) async {
    final parsed = SetupKey.parse(row.key);
    if (parsed is! SetupKeyParsed) return true;
    final store = _storeFor(parsed.key);
    if (store == null) return true;
    try {
      return await store.remove(row, parsed.key);
    } catch (_) {
      return false;
    }
  }
}
