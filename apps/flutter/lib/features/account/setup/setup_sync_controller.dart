import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../data/account/setup/setup_mirror.dart';
import '../../../data/account/setup/setup_overview.dart';
import '../../../data/account/setup/setup_plan.dart';
import '../../../data/account/setup/setup_sync.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/js/js_sources_provider.dart';
import '../../../sources/media/media_providers.dart';
import '../../../sources/mihon/mihon_sources.dart';
import '../../../sources/mihon/repository_keys.dart';
import '../../../sources/novel/novel_providers.dart';
import '../../browse/browse_prefs.dart' show stringsSettingProvider;
import '../../sources/sources_catalog.dart' show mihonRepoUrlsProvider, mihonRepositoriesProvider;
import '../account_state.dart';
import 'mihon_setup_store.dart';
import 'setup_device.dart';
import 'setup_stores.dart';

/// Stores other builders add (Stremio add-ons, Nuvio, media and book servers, Aidoku): the integrator overrides
/// this provider with the list. Families with no store fail with "This version of Yorin can't set it up yet".
final extraSetupStoresProvider = Provider<List<SetupStore>>((ref) => const []);

/// Where the mirror lives; tests override it with a memory store.
final setupMirrorStorageProvider = FutureProvider<SetupMirrorStorage>((ref) async {
  final directory = await getApplicationSupportDirectory();
  return FileSetupMirrorStorage('${directory.path}${Platform.pathSeparator}Yorin${Platform.pathSeparator}setup-mirror.json');
});

class SetupSyncState {
  const SetupSyncState({
    this.enabled = true,
    this.skipped = const {},
    this.overview,
    this.notice,
    this.sheetOpen = false,
    this.busy = const {},
  });

  /// Settings › Account › Sources and extensions. On by default; off, the device neither pushes nor applies setup
  /// rows.
  final bool enabled;

  /// "Don't set up here" keys: this device only, never synced, not in backups.
  final Set<String> skipped;
  final SetupOverview? overview;

  /// "Set up 14 of 17 from your account" after a sync set something up; the shell shows it as a toast with "View".
  final String? notice;
  final bool sheetOpen;

  /// Keys whose Retry or "Set up here" runs.
  final Set<String> busy;

  bool get hasAny => (overview?.total ?? 0) > 0 || (overview?.unavailable.isNotEmpty ?? false);
  int get needsYou => overview?.needsYou.length ?? 0;

  /// "14 of 17 set up · 2 need you" (iOS `SetupSyncStatus.subtitle`; the overview's own line says "ready").
  String get subtitle {
    final overview = this.overview;
    final l10n = currentL10n();
    final parts = [l10n.accountSetupReadyOf(overview?.ready ?? 0, overview?.total ?? 0)];
    if (needsYou > 0) parts.add(l10n.accountSetupNeedYou(needsYou));
    final failed = overview?.failed.length ?? 0;
    if (failed > 0) parts.add(l10n.accountSetupFailedCount(failed));
    return parts.join(' · ');
  }

  SetupSyncState copyWith({
    bool? enabled,
    Set<String>? skipped,
    SetupOverview? overview,
    String? Function()? notice,
    bool? sheetOpen,
    Set<String>? busy,
  }) => SetupSyncState(
    enabled: enabled ?? this.enabled,
    skipped: skipped ?? this.skipped,
    overview: overview ?? this.overview,
    notice: notice == null ? this.notice : notice(),
    sheetOpen: sheetOpen ?? this.sheetOpen,
    busy: busy ?? this.busy,
  );
}

/// Setup sync on this device (iOS `SetupSyncController`, `docs/setup-sync.md`): the setting, the mirror of the
/// account's setup rows, the overview for the sheet, and the notice after a sync that set something up.
final setupSyncControllerProvider = NotifierProvider<SetupSyncController, SetupSyncState>(SetupSyncController.new);

class SetupSyncController extends Notifier<SetupSyncState> {
  SettingsStore? _store;
  SetupMirror? _mirror;
  AppSetupDevice? _device;
  final _retrying = <String>{};

  @override
  SetupSyncState build() {
    _store = ref.watch(settingsStoreProvider).value;
    final store = _store;
    return SetupSyncState(
      enabled: store?.get(AccountKeys.setupEnabled) ?? true,
      skipped: (store?.get(AccountKeys.setupSkipped) ?? const []).toSet(),
    );
  }

  Future<SetupMirror> _loadMirror() async {
    final existing = _mirror;
    if (existing != null) return existing;
    final made = SetupMirror(await ref.read(setupMirrorStorageProvider.future));
    _mirror = made;
    return made;
  }

  /// Android installs Mihon extensions into the app's private folder, so they are set up without asking, as native
  /// with its private installer (`PlanPlatform("android", "private")`).
  static SetupPlatform get _platform => switch (defaultTargetPlatform) {
    TargetPlatform.iOS => const SetupPlatform(SetupOs.ios),
    TargetPlatform.android => const SetupPlatform(SetupOs.android, installer: 'private'),
    _ => const SetupPlatform(SetupOs.desktop),
  };

  Future<AppSetupDevice?> _loadDevice() async {
    final existing = _device;
    if (existing != null) return existing;
    final store = _store;
    if (store == null) return null;
    final mirror = await _loadMirror();
    final stores = <SetupStore>[];
    Future<void> add(Future<SetupStore> Function() make) async {
      try {
        stores.add(await make());
      } catch (_) {
        // A runtime that can't start on this device covers nothing.
      }
    }

    await add(() async => JsSetupStore(await ref.read(jsExtensionManagerProvider.future)));
    await add(() async => MediaSetupStore(await ref.read(mediaSourceManagerProvider.future)));
    await add(() async => NovelSetupStore(await ref.read(novelSourceManagerProvider.future)));
    // Native's `repo:mihon-apk:` / `ext:mihon-apk:` (and Aniyomi's): where extensions run on this device.
    if (defaultTargetPlatform == TargetPlatform.android && ref.read(mihonEnabledProvider)) {
      stores.add(MihonSetupStore(MihonSetupDeps(
        extensions: ref.read(mihonExtensionsProvider),
        repositoryUrls: () => ref.read(mihonRepoUrlsProvider),
        rememberRepository: (url) async {
          final urls = ref.read(mihonRepoUrlsProvider);
          if (!urls.contains(url)) {
            await ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositories).notifier).set([...urls, url]);
          }
          ref.invalidate(mihonRepositoriesProvider);
        },
        forgetRepository: (url) async {
          final urls = ref.read(mihonRepoUrlsProvider).where((u) => u != url).toList();
          await ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositories).notifier).set(urls);
          final lines = ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositoryKeys));
          await ref.read(stringsSettingProvider(SettingKeys.localExtensionRepositoryKeys).notifier).set(pruneRepositoryKeys(lines, urls));
          ref.invalidate(mihonRepositoriesProvider);
        },
      )));
    }
    stores.addAll(ref.read(extraSetupStoresProvider));
    late final AppSetupDevice device;
    stores.add(ChoicesSetupStore(
      store,
      installedKinds: () => device.installedSourceKinds(),
      mirrorKeys: () => mirror.entries.keys,
      sourceSettings: defaultTargetPlatform == TargetPlatform.android && ref.read(mihonEnabledProvider)
          ? _MihonSourceSettings(ref.read(mihonExtensionsProvider))
          : null,
    ));
    device = AppSetupDevice(
      stores: stores,
      platform: _platform,
      skipped: () => state.skipped,
      retrying: () => _retrying,
    );
    _device = device;
    return device;
  }

  Future<void> setEnabled(bool on) async {
    await _store?.set(AccountKeys.setupEnabled, on);
    state = state.copyWith(enabled: on);
  }

  /// The setup half of a sync, or null while the setting is off.
  Future<SetupSyncHooks?> hooks() async {
    if (!state.enabled) return null;
    final device = await _loadDevice();
    if (device == null) return null;
    return SetupSyncHooks(mirror: await _loadMirror(), device: device);
  }

  /// Reads the mirror into what the screens show.
  Future<void> refresh() async {
    final mirror = await _loadMirror();
    // A skipped row that was deleted or is gone has nothing left to skip.
    final kept = mirror.prunedSkips(state.skipped);
    if (!setEquals(kept, state.skipped)) await _saveSkipped(kept);
    state = state.copyWith(
      overview: SetupOverview.build(mirror.entries, lastChange: mirror.lastChange, skipped: state.skipped),
    );
  }

  Future<void> _saveSkipped(Set<String> keys) async {
    state = state.copyWith(skipped: keys);
    await _store?.set(AccountKeys.setupSkipped, keys.toList()..sort());
  }

  /// After a sync: the overview, and a notice when the sync set something up here.
  Future<void> synced(SetupSyncReport? report) async {
    if (report != null && report.changedDevice) {
      (await _loadMirror()).setLastChange(DateTime.now().millisecondsSinceEpoch);
    }
    await refresh();
    final overview = state.overview;
    if (report == null || !report.changedDevice || state.sheetOpen || overview == null) return;
    final l10n = currentL10n();
    var message = l10n.accountSetupNotice(overview.ready, overview.total);
    final detail = [
      if (overview.needsYou.isNotEmpty) l10n.accountSetupNeedYou(overview.needsYou.length),
      if (overview.failed.isNotEmpty) l10n.accountSetupFailedCount(overview.failed.length),
    ];
    if (detail.isNotEmpty) message += '\n${detail.join(' · ')}';
    state = state.copyWith(notice: () => message);
  }

  void clearNotice() => state = state.copyWith(notice: () => null);

  void setSheetOpen(bool open) => state = state.copyWith(sheetOpen: open, notice: open ? () => null : null);

  /// "Don't set up here": the row leaves the groups and the counts, and is never retried, until undone.
  Future<void> skip(String key) async {
    await _saveSkipped({...state.skipped, key});
    await refresh();
  }

  /// "Set up here": the row goes back to its group. With setup sync on, just that row (and what depends on it, for
  /// a repository) is looked at again; with it off, nothing is installed.
  Future<void> unskip(String key) async {
    await _saveSkipped({...state.skipped}..remove(key));
    final device = state.enabled ? await _loadDevice() : null;
    if (device == null) {
      await refresh();
      return;
    }
    final mirror = await _loadMirror();
    final keys = mirror.keysWithDependents(key);
    _retrying.addAll(keys);
    state = state.copyWith(busy: {...state.busy, key});
    try {
      await device.applyOnly(mirror, keys);
    } finally {
      _retrying.removeAll(keys);
      state = state.copyWith(busy: {...state.busy}..remove(key));
    }
    await refresh();
  }

  /// Retry on a failed row: plans it again and carries it out.
  Future<void> retry(String key) async {
    final device = await _loadDevice();
    if (device == null) return;
    _retrying.add(key);
    state = state.copyWith(busy: {...state.busy, key});
    try {
      await device.apply(await _loadMirror());
    } finally {
      _retrying.remove(key);
      state = state.copyWith(busy: {...state.busy}..remove(key));
    }
    await refresh();
  }

  /// Install (one row) and Install all on rows waiting for an installer (native `installAllSetup`).
  Future<void> installNow(Set<String> keys) async {
    final device = await _loadDevice();
    if (device == null || keys.isEmpty) return;
    state = state.copyWith(busy: {...state.busy, ...keys});
    try {
      await device.installNow(await _loadMirror(), keys);
    } finally {
      state = state.copyWith(busy: {...state.busy}..removeAll(keys));
    }
    await refresh();
  }

  /// Looks at the rows waiting on the user or a source again (after the user added a link or signed in), without
  /// a sync.
  Future<void> reevaluate() async {
    if (!state.enabled) return;
    final device = await _loadDevice();
    if (device == null) return;
    await device.apply(await _loadMirror());
    await refresh();
  }

  /// The sheet was shown: "Not on this device" is folded from now on.
  Future<void> noticedUnavailable() async {
    (await _loadMirror()).markNoticed();
    await refresh();
  }

  /// Sign-out: the mirror belongs to the account.
  Future<void> forget() async {
    (await _loadMirror()).forget();
    state = state.copyWith(overview: SetupOverview());
  }
}

/// The extension host's source settings (native `AndroidSetupDevice.sourcePrefs` and `writeSourcePrefs`).
class _MihonSourceSettings implements SourceSettingsAccess {
  _MihonSourceSettings(this._extensions);
  final MihonExtensions _extensions;

  @override
  Future<Map<String, Object?>> read(String id) => _extensions.sourceSettings(id);

  @override
  Future<void> write(String id, Map<String, Object?> settings) => _extensions.writeSourceSettings(id, settings);
}
