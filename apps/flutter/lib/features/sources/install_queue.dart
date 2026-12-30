/// Installs many extensions one after another in the background (iOS `SourceInstallQueue`): the Add sheet and the
/// repository page hand it their ticked extensions and close, and every row shows its own progress.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../settings/settings_providers.dart' show stringSettingProvider;

import '../../design/haptics.dart';

import '../../sources/hosted/hosted_sources.dart';
import '../../sources/js/js_sources_provider.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/mihon/mihon_sources.dart';
import '../../sources/novel/novel_providers.dart';
import '../../sources/runtime/aix/aix_sources.dart' show aixInstalledProvider;
import '../../sources/runtime/runtime_providers.dart' show aixRuntimeProvider;
import '../browse/source_sections.dart' show languageName;
import 'sources_catalog.dart';

sealed class InstallState {
  const InstallState();
  bool get isActive => this is InstallQueued || this is InstallWorking || this is InstallDownloading;
}

class InstallQueued extends InstallState {
  const InstallQueued();
}

class InstallWorking extends InstallState {
  const InstallWorking();
}

/// An Aidoku package downloading, with how much has arrived (0 to 1).
class InstallDownloading extends InstallState {
  const InstallDownloading(this.fraction);
  final double fraction;
}

class InstallDone extends InstallState {
  const InstallDone();
}

/// Nothing queued for the extension: a row shows its own Install button.
class InstallIdle extends InstallState {
  const InstallIdle();
}

class InstallFailed extends InstallState {
  const InstallFailed(this.message);
  final String message;
}

class InstallQueueState {
  const InstallQueueState({this.states = const {}, this.items = const [], this.finished = 0});

  final Map<String, InstallState> states;

  /// The current run's extensions, in order, for the "Installing" rows.
  final List<CatalogEntry> items;

  /// Grows with each finished install.
  final int finished;

  InstallState stateOf(String id) => states[id] ?? const InstallIdle();

  int get activeCount => states.values.where((s) => s.isActive).length;

  List<MapEntry<String, String>> get failures => [
        for (final MapEntry(:key, :value) in states.entries)
          if (value is InstallFailed) MapEntry(key, value.message),
      ];

  InstallQueueState copyWith({Map<String, InstallState>? states, List<CatalogEntry>? items, int? finished}) =>
      InstallQueueState(states: states ?? this.states, items: items ?? this.items, finished: finished ?? this.finished);
}

class InstallQueueNotifier extends Notifier<InstallQueueState> {
  final _waiting = <CatalogEntry>[];
  var _running = false;

  @override
  InstallQueueState build() => const InstallQueueState();

  /// Queues the extensions that can run here, are not installed (or have an update) and are not queued already.
  void enqueue(Iterable<CatalogEntry> list) {
    final fresh = [
      for (final item in list)
        if (item.runnable && !state.stateOf(item.id).isActive && (!item.installed || item.hasUpdate)) item,
    ];
    if (fresh.isEmpty) return;
    final states = {...state.states};
    for (final item in fresh) {
      states[item.id] = const InstallQueued();
    }
    state = state.copyWith(states: states, items: _running ? [...state.items, ...fresh] : fresh);
    _waiting.addAll(fresh);
    if (!_running) {
      _running = true;
      _drain();
    }
  }

  void dismissFailures() {
    state = state.copyWith(states: {
      for (final MapEntry(:key, :value) in state.states.entries)
        if (value is! InstallFailed) key: value,
    });
  }

  void _set(String id, InstallState value) => state = state.copyWith(states: {...state.states, id: value});

  Future<void> _drain() async {
    while (_waiting.isNotEmpty) {
      final item = _waiting.removeAt(0);
      if (!ref.mounted) return;
      _set(item.id, const InstallWorking());
      try {
        await _install(item);
        if (!ref.mounted) return;
        _set(item.id, const InstallDone());
      } catch (error) {
        if (!ref.mounted) return;
        _set(item.id, InstallFailed('${item.name}: ${installErrorMessage(error)}'));
      }
      state = state.copyWith(finished: state.finished + 1);
    }
    // iOS: `app.refreshSources()`, `media.refresh()` and `novels.refresh()` after the run, then once more `finished`.
    _refreshAll();
    state = state.copyWith(finished: state.finished + 1);
    _running = false;
    Haptics.play(state.failures.isEmpty ? HapticEvent.success : HapticEvent.failure);
  }

  /// The JS, media and novel lists follow their managers' change streams; the host-backed lists are read again.
  void _refreshAll() {
    ref
      ..invalidate(mihonInstalledProvider)
      ..invalidate(mihonSourceInfosProvider)
      ..invalidate(aixInstalledProvider);
  }

  Future<void> _install(CatalogEntry item) async {
    switch (item.runtime) {
      case CatalogRuntime.js:
        final manager = await ref.read(jsExtensionManagerProvider.future);
        await manager.install(item.js!);
      case CatalogRuntime.mihon:
        // Native's user install follows the installer preference (Android's installer by default): the extension
        // is loaded when the package broadcast arrives, so the row is done once the system has the APK.
        final installed = await ref.read(mihonExtensionsProvider).install(
              item.mihon!,
              repository: item.mihonRepository!,
              installer: defaultTargetPlatform == TargetPlatform.android ? ref.read(stringSettingProvider(SettingKeys.extensionInstaller)) : null,
            );
        if (installed.systemInstall) ref.invalidate(mihonSourceInfosProvider);
        ref.invalidate(mihonInstalledProvider);
        // iOS `await app.media.refresh()` after a local install, so an Aniyomi source is in Browse › Anime at once.
        ref.invalidate(mihonSourceInfosProvider);
      case CatalogRuntime.media:
        final manager = await ref.read(mediaSourceManagerProvider.future);
        await manager.install(item.media!);
      case CatalogRuntime.novel:
        final manager = await ref.read(novelSourceManagerProvider.future);
        await manager.install(item.novel!);
      case CatalogRuntime.provider:
        // Set up when its repository was added (iOS `case .provider: break`).
        break;
      case CatalogRuntime.hosted:
        // Kotatsu, Shosetsu and IReader (sources step 4): the host downloads and loads it; its sources are listed at
        // once, in Manga (Kotatsu) or Novels (Shosetsu, IReader).
        await ref.read(hostedSourcesProvider).install(item.hosted!);
        ref.invalidate(mihonInstalledProvider);
        ref.invalidate(hostedRepositoriesProvider);
      case CatalogRuntime.aidoku:
        // iOS `case let .aidoku(entry, list)`: MangaKit's `AixSourceManager.install(_:from:progress:)`, in the
        // plugin; the row shows the download's progress ring.
        final id = item.id;
        _set(id, const InstallDownloading(0));
        await ref.read(aixRuntimeProvider).install(item.aix!, onProgress: (fraction) {
          if (ref.mounted && state.stateOf(id) is InstallDownloading) _set(id, InstallDownloading(fraction));
        });
        ref.invalidate(aixInstalledProvider);
    }
  }

  /// Removes an extension and its sources.
  Future<void> uninstall(InstalledExtensionItem item) async {
    switch (item.runtime) {
      case CatalogRuntime.js:
        final manager = await ref.read(jsExtensionManagerProvider.future);
        await manager.uninstall(item.pkg);
      case CatalogRuntime.mihon:
        await ref.read(mihonExtensionsProvider).uninstall(item.pkg);
        ref.invalidate(mihonInstalledProvider);
      case CatalogRuntime.media:
        final id = int.tryParse(item.pkg);
        if (id != null) await (await ref.read(mediaSourceManagerProvider.future)).uninstall(id);
      case CatalogRuntime.novel:
        final manager = await ref.read(novelSourceManagerProvider.future);
        final plugin = manager.installed().valid.where((p) => p.pluginId == item.pkg).firstOrNull;
        if (plugin != null) manager.uninstall(plugin);
      case CatalogRuntime.provider:
        break;
      case CatalogRuntime.hosted:
        // Installed ones are the host's extensions, listed and removed as Mihon's (`mihon`).
        await ref.read(mihonExtensionsProvider).uninstall(item.pkg);
        ref.invalidate(mihonInstalledProvider);
        ref.invalidate(hostedRepositoriesProvider);
      case CatalogRuntime.aidoku:
        await ref.read(aixRuntimeProvider).uninstall(item.pkg);
        ref.invalidate(aixInstalledProvider);
    }
    if (ref.mounted) state = state.copyWith(finished: state.finished + 1);
  }
}

final installQueueProvider = NotifierProvider<InstallQueueNotifier, InstallQueueState>(InstallQueueNotifier.new);

/// A short sentence for an install failure.
String installErrorMessage(Object error) {
  final text = '$error';
  for (final prefix in const ['Exception: ', 'Bad state: ', 'Invalid argument(s): ']) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

/// "English, Japanese".
String languagesLine(Iterable<String> codes) => codes.map(languageName).join(', ');
