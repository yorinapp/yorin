import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import '../../data/settings/setting_keys.dart' show StringsKey;
import '../../data/settings/setting_value.dart' show SettingKind;
import '../../features/browse/browse_prefs.dart' show stringsSettingProvider;
import '../../features/browse/local_extensions_paused.dart' show LocalExtensionsPause;
import 'mihon_models.dart';
import 'mihon_source.dart';
import 'mihon_sources.dart';

/// The runtime half of the native `LocalExtensionsHub` (apps/ios/App/LocalExtensions/LocalExtensionsHub.swift,
/// docs/ios-on-device-extensions.md): on iPhone, Mihon and Aniyomi extensions run in the app's own Java VM, which a
/// build may link (`hasVM`), whose files are bundled (dev builds) or downloaded once, and which starts on first use.
/// Android runs extensions in-process: always ready.
enum LocalRuntimeStatus {
  /// This build has no VM (iOS `.notInBuild`).
  notInBuild,
  off,

  /// On, but the runtime's files aren't here: downloading, or the download failed.
  needsRuntime,

  /// On, not started: it starts when a source is opened.
  ready,
  starting,
  running,
  failed,
}

/// What Settings › Sources and Browse show (iOS `hub.runtime`, `hub.download`, `hub.isPaused`).
class LocalRuntimeView {
  const LocalRuntimeView({required this.status, required this.info, required this.enabled});

  /// iOS `LocalExtensionsHub.init` and `setEnabled`: the state from the build, the switch and the plugin's report.
  factory LocalRuntimeView.of(LocalRuntimeInfo info, {required bool enabled}) {
    final status = !info.hasVM
        ? LocalRuntimeStatus.notInBuild
        : !enabled
            ? LocalRuntimeStatus.off
            : info.failure != null
                ? LocalRuntimeStatus.failed
                : info.started
                    ? LocalRuntimeStatus.running
                    : info.starting
                        ? LocalRuntimeStatus.starting
                        : !info.hasFiles
                            ? LocalRuntimeStatus.needsRuntime
                            : LocalRuntimeStatus.ready;
    return LocalRuntimeView(status: status, info: info, enabled: enabled);
  }

  final LocalRuntimeStatus status;
  final LocalRuntimeInfo info;
  final bool enabled;

  bool get isInBuild => info.hasVM;
  RuntimeDownload get download => info.download;

  /// The start's failure message (iOS `.failed(reason)`).
  String? get failureReason => info.failure?.$2;

  /// iOS `isPaused`: installed extensions wait for the runtime, which failed to start or isn't here.
  bool isPaused({required int installedCount}) {
    if (!enabled || installedCount == 0) return false;
    return switch (status) {
      LocalRuntimeStatus.failed => true,
      LocalRuntimeStatus.needsRuntime => !download.isBusy,
      _ => false,
    };
  }

  /// Turning the switch on would download the runtime (iOS `sizeLine`): none bundled and none downloaded.
  bool get needsDownload => info.hasVM && !info.hasFiles && !info.bundled;
}

/// The plugin's runtime channel. Tests override it.
final localRuntimeChannelProvider = Provider<LocalRuntimeChannel>((ref) => const LocalRuntimeChannel());

/// The plugin's report, kept current by its events. Android: [LocalRuntimeInfo.android]; iOS: [LocalRuntimeInfo.none]
/// until the first report arrives.
final localRuntimeInfoProvider = NotifierProvider<LocalRuntimeInfoNotifier, LocalRuntimeInfo>(LocalRuntimeInfoNotifier.new);

class LocalRuntimeInfoNotifier extends Notifier<LocalRuntimeInfo> {
  StreamSubscription<LocalRuntimeInfo>? _changes;

  @override
  LocalRuntimeInfo build() {
    if (kIsWeb) return LocalRuntimeInfo.none;
    if (defaultTargetPlatform == TargetPlatform.android) return LocalRuntimeInfo.android;
    if (defaultTargetPlatform != TargetPlatform.iOS) return LocalRuntimeInfo.none;
    final channel = ref.watch(localRuntimeChannelProvider);
    _changes = channel.changes().listen(_set, onError: (_) {});
    ref.onDispose(() => _changes?.cancel());
    unawaited(_load(channel));
    if (kDebugMode && _demoLink.isNotEmpty) unawaited(Future<void>.delayed(const Duration(seconds: 3), _demo));
    return LocalRuntimeInfo.none;
  }

  /// Simulator check (native `-local-extensions-demo <link>`): `--dart-define=YORIN_EXT_DEMO=<repository link>` and
  /// optionally `YORIN_EXT_DEMO_PKG=<package>` turn the switch on, read the repository, install the extension and
  /// list its first source's popular titles through the app's own [MihonSource], printing `[ext-demo]` lines.
  static const _demoLink = String.fromEnvironment('YORIN_EXT_DEMO');
  static const _demoPkg = String.fromEnvironment('YORIN_EXT_DEMO_PKG');

  Future<void> _demo() async {
    void log(String line) => debugPrint('[ext-demo] $line');
    try {
      final watch = Stopwatch()..start();
      await ref.read(localRuntimeActionsProvider).setEnabled(true);
      while (state.download.isBusy || (!state.hasFiles && state.hasVM)) {
        if (state.download.state == RuntimeDownloadState.failed) throw StateError('download failed: ${state.download.error}');
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      log('runtime: hasVM=${state.hasVM} files=${state.hasFiles} bundled=${state.bundled}');
      final extensions = ref.read(mihonExtensionsProvider);
      final repository = await extensions.repository(_demoLink);
      log('repository ${repository.name}: ${repository.extensions.length} extensions (${watch.elapsedMilliseconds} ms)');
      final pick = repository.extensions.firstWhere(
        (e) => _demoPkg.isEmpty ? (!e.isAnime && e.isSupportedLib && e.lang == 'en') : e.pkg == _demoPkg,
      );
      final installed = await extensions.install(pick, repository: repository);
      log('installed ${installed.pkgName} ${installed.versionName}: ${installed.sources.length} sources (${watch.elapsedMilliseconds} ms)');
      final times = state.startTimes;
      if (times != null) log('started: VM ${times.$1.round()} ms, host ${times.$2.round()} ms');
      // The app's own MihonSource over the host (read directly: the source providers depend on this one).
      final host = ref.read(extensionHostProvider);
      final infos = mihonObjects(await host.result('sources')).map(MihonSourceInfo.fromJson);
      final source = MihonSource(infos.firstWhere((i) => installed.sources.any((s) => s.id == i.id)), host, memos: MihonMemos());
      final page = await source.popular(1);
      log('${source.name} popular: ${page.mangas.length} titles (${watch.elapsedMilliseconds} ms)');
      for (final manga in page.mangas.take(8)) {
        log('  ${manga.title}');
      }
    } catch (error, stack) {
      log('failed: $error\n$stack');
    }
  }

  Future<void> _load(LocalRuntimeChannel channel) async {
    final info = await channel.info();
    _set(info);
    // The switch's "Turning it on downloads about 20 MB" (iOS `download.announce()`).
    if (info.hasVM && !info.hasFiles && info.configured && info.announcedBytes == null) {
      _set(await channel.announce());
    }
  }

  /// After a start the host's list wins (native `reconcileInstalled`): [mihonSourceInfosProvider] watches `started`,
  /// so it reloads itself. Invalidating it from here would be a cycle: it depends on this provider.
  void _set(LocalRuntimeInfo info) => state = info;

  /// Replaces the report with an answer of one of the channel's methods.
  void update(LocalRuntimeInfo info) => _set(info);
}

/// The runtime's state for the switch, its status line, the failure callout and Browse's paused banner.
final localRuntimeProvider = Provider<LocalRuntimeView>(
  (ref) => LocalRuntimeView.of(ref.watch(localRuntimeInfoProvider), enabled: ref.watch(localExtensionsEnabledProvider)),
);

/// iOS `hub.isPaused`, with the installed extensions counted from the remembered list (no VM start).
final localExtensionsPausedProvider = Provider<bool>((ref) {
  // Android runs its extensions natively: nothing there to pause, turn on or download.
  if (defaultTargetPlatform == TargetPlatform.android) return false;
  final view = ref.watch(localRuntimeProvider);
  if (!view.enabled || view.status == LocalRuntimeStatus.notInBuild) return false;
  final infos = ref.watch(mihonSourceInfosProvider).value ?? const [];
  return view.isPaused(installedCount: {for (final s in infos) s.pkgName ?? s.id}.length);
});

/// Browse's banner and dimmed rows (features/browse/local_extensions_paused.dart, iOS `isPaused`, `sourceIDs`).
final localExtensionsPauseStateProvider = Provider<LocalExtensionsPause>((ref) {
  if (!ref.watch(localExtensionsPausedProvider)) return LocalExtensionsPause.none;
  final needsRuntime = ref.watch(localRuntimeProvider).status == LocalRuntimeStatus.needsRuntime;
  final infos = ref.watch(mihonSourceInfosProvider).value ?? const [];
  final actions = ref.read(localRuntimeActionsProvider);
  return LocalExtensionsPause(
    paused: true,
    needsRuntime: needsRuntime,
    sourceIds: {for (final s in infos) s.id},
    retry: () => unawaited(needsRuntime ? actions.downloadRuntime() : actions.start()),
  );
});

/// The actions on the runtime (iOS `LocalExtensionsHub.setEnabled`, `downloadRuntime`, `redownloadRuntime`, `start`).
final localRuntimeActionsProvider = Provider<LocalRuntimeActions>(LocalRuntimeActions.new);

class LocalRuntimeActions {
  LocalRuntimeActions(this.ref);

  final Ref ref;

  LocalRuntimeChannel get _channel => ref.read(localRuntimeChannelProvider);
  LocalRuntimeInfoNotifier get _info => ref.read(localRuntimeInfoProvider.notifier);

  /// The switch. On: downloads the runtime when it isn't here; off: stops a download.
  Future<void> setEnabled(bool on) async {
    final view = ref.read(localRuntimeProvider);
    if (!view.isInBuild) return;
    await ref.read(boolSettingProvider(localExtensionsEnabledKey).notifier).set(on);
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    if (on) {
      final now = ref.read(localRuntimeProvider);
      if (now.status == LocalRuntimeStatus.needsRuntime && !now.download.isBusy) await downloadRuntime();
    } else {
      _info.update(await _channel.cancelDownload());
    }
  }

  /// The switch, Retry, or the status line's "Download the runtime".
  Future<void> downloadRuntime() async => _info.update(await _channel.download());

  Future<void> cancelDownload() async => _info.update(await _channel.cancelDownload());

  /// The Failed board's second button: deletes the downloaded runtime and fetches it again.
  Future<void> redownloadRuntime() async {
    _info.update(await _channel.remove());
    await downloadRuntime();
  }

  /// At launch: with the switch on, a runtime older than the minimum downloads again without waiting for a source
  /// (iOS `LocalExtensionsHub.resumeRuntimeUpdate`).
  Future<void> resumeUpdate() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    if (!ref.read(localExtensionsEnabledProvider)) return;
    final info = await _channel.info();
    _info.update(info);
    // On by default: a runtime that was never fetched downloads now too, without waiting for a source.
    if (!info.hasVM || info.bundled || !info.configured || info.download.isBusy) return;
    if (!info.outdated && info.hasFiles) return;
    await downloadRuntime();
  }

  /// The "updated" alert was answered.
  Future<void> acknowledgeUpdateNotice() async => _info.update(await _channel.acknowledgeUpdateNotice());

  /// Try again: starts the runtime now (or downloads it when it isn't here).
  Future<void> start() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    _info.update(await _channel.start());
  }
}

/// Extensions whose install the host refused as not runnable here (iOS `hub.unsupported`, a "Not supported on iPhone
/// yet" badge): `pkg<TAB>reason` lines, on this device only.
const localUnsupportedKey = StringsKey('yorin.localExtensions.unsupported', SettingKind.strings, [], synced: false);

/// Package → why it can't run here.
final localUnsupportedExtensionsProvider = Provider<Map<String, String>>((ref) => {
      for (final line in ref.watch(stringsSettingProvider(localUnsupportedKey)))
        if (line.contains('\t')) line.substring(0, line.indexOf('\t')): line.substring(line.indexOf('\t') + 1),
    });

/// The host codes that mark an extension as not runnable here (iOS `install`'s catch).
const localUnsupportedCodes = {'unsupportedLibVersion', 'failed'};

/// Remembers ([reason] non-null) or forgets an extension's refusal.
Future<void> setLocalUnsupported(Ref ref, String pkg, String? reason) async {
  final current = ref.read(localUnsupportedExtensionsProvider);
  if (current[pkg] == reason) return;
  final next = {...current}..remove(pkg);
  if (reason != null) next[pkg] = reason.replaceAll('\n', ' ');
  await ref.read(stringsSettingProvider(localUnsupportedKey).notifier).set([for (final e in next.entries) '${e.key}\t${e.value}']);
}
