import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/mihon/local_runtime.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

void main() {
  LocalRuntimeView view(Map<String, Object?> json, {bool enabled = true}) =>
      LocalRuntimeView.of(LocalRuntimeInfo.fromJson(json), enabled: enabled);

  group('LocalRuntimeView (iOS LocalExtensionsHub.runtime)', () {
    test('a build without the VM is not in the build, whatever the switch says', () {
      expect(view({'hasVM': false}).status, LocalRuntimeStatus.notInBuild);
      expect(view({'hasVM': false}, enabled: false).status, LocalRuntimeStatus.notInBuild);
    });

    test('off, needs the runtime, ready, starting, running, failed', () {
      expect(view({'hasVM': true, 'hasFiles': true}, enabled: false).status, LocalRuntimeStatus.off);
      expect(view({'hasVM': true}).status, LocalRuntimeStatus.needsRuntime);
      expect(view({'hasVM': true, 'hasFiles': true}).status, LocalRuntimeStatus.ready);
      expect(view({'hasVM': true, 'hasFiles': true, 'starting': true}).status, LocalRuntimeStatus.starting);
      final running = view({
        'hasVM': true,
        'hasFiles': true,
        'started': true,
        'startTimes': {'vm': 80.5, 'host': 400},
      });
      expect(running.status, LocalRuntimeStatus.running);
      expect(running.info.startTimes, (80.5, 400.0));
      final failed = view({
        'hasVM': true,
        'hasFiles': true,
        'failure': {'code': 'startFailed', 'message': 'JNI_CreateJavaVM failed (-1)'},
      });
      expect(failed.status, LocalRuntimeStatus.failed);
      expect(failed.failureReason, 'JNI_CreateJavaVM failed (-1)');
    });

    test('paused: failed, or the runtime missing and not downloading, with extensions installed', () {
      final failed = view({'hasVM': true, 'hasFiles': true, 'failure': {'code': 'startFailed', 'message': 'x'}});
      expect(failed.isPaused(installedCount: 1), isTrue);
      expect(failed.isPaused(installedCount: 0), isFalse);
      expect(view({'hasVM': true}).isPaused(installedCount: 2), isTrue);
      final downloading = view({
        'hasVM': true,
        'download': {'state': 'downloading', 'received': 5000000, 'total': 20000000},
      });
      expect(downloading.isPaused(installedCount: 2), isFalse);
      expect(downloading.download.fraction, 0.25);
      expect(view({'hasVM': true, 'hasFiles': true}).isPaused(installedCount: 2), isFalse);
      expect(view({'hasVM': true}, enabled: false).isPaused(installedCount: 2), isFalse);
    });

    test('the download state and the switch size line', () {
      final info = LocalRuntimeInfo.fromJson({
        'hasVM': true,
        'configured': true,
        'announcedBytes': 20500000,
        'runtimeBytes': 20500000,
        'download': {'state': 'failed', 'error': 'The download is incomplete.'},
      });
      expect(info.download.state, RuntimeDownloadState.failed);
      expect(info.download.error, 'The download is incomplete.');
      expect(info.download.isBusy, isFalse);
      expect(LocalRuntimeView.of(info, enabled: false).needsDownload, isTrue);
      expect(LocalRuntimeView.of(LocalRuntimeInfo.fromJson({'hasVM': true, 'bundled': true, 'hasFiles': true}), enabled: false).needsDownload,
          isFalse);
    });

    test('Android is always in the build and ready', () {
      expect(LocalRuntimeView.of(LocalRuntimeInfo.android, enabled: true).status, LocalRuntimeStatus.ready);
    });
  });

  group('an outdated runtime (iOS resumeRuntimeUpdate)', () {
    test('is read from the plugin, needs the runtime and says it is updating', () {
      final outdated = view({'hasVM': true, 'configured': true, 'outdated': true, 'updateNotice': 8});
      expect(outdated.info.outdated, isTrue);
      expect(outdated.info.updateNotice, 8);
      expect(outdated.status, LocalRuntimeStatus.needsRuntime);
      expect(view({'hasVM': true, 'hasFiles': true}).info.outdated, isFalse);
    });

    test('downloads again at launch with the switch on, without waiting for a source', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final runtime = _OutdatedChannel();
      final container = ProviderContainer(overrides: [
        localRuntimeChannelProvider.overrideWithValue(runtime),
        localExtensionsEnabledProvider.overrideWithValue(true),
      ]);
      addTearDown(container.dispose);
      await container.read(localRuntimeActionsProvider).resumeUpdate();
      await pumpEventQueue();
      expect(runtime.downloads, 1);
    });

    test('does nothing with the switch off, a bundled runtime, no download set up, or one already running', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      Future<int> downloadsWith(LocalRuntimeInfo info, {bool enabled = true}) async {
        final runtime = _OutdatedChannel(info);
        final container = ProviderContainer(overrides: [
          localRuntimeChannelProvider.overrideWithValue(runtime),
          localExtensionsEnabledProvider.overrideWithValue(enabled),
        ]);
        addTearDown(container.dispose);
        await container.read(localRuntimeActionsProvider).resumeUpdate();
        await pumpEventQueue();
        return runtime.downloads;
      }

      const outdated = LocalRuntimeInfo(hasVM: true, configured: true, outdated: true);
      expect(await downloadsWith(outdated, enabled: false), 0);
      expect(await downloadsWith(const LocalRuntimeInfo(hasVM: true, configured: true, outdated: true, bundled: true)), 0);
      expect(await downloadsWith(const LocalRuntimeInfo(hasVM: true, outdated: true)), 0);
      expect(await downloadsWith(const LocalRuntimeInfo(hasVM: true, configured: true, hasFiles: true)), 0);
      // On by default: a runtime that was never downloaded is fetched at launch too.
      expect(await downloadsWith(const LocalRuntimeInfo(hasVM: true, configured: true)), 1);
      expect(
        await downloadsWith(const LocalRuntimeInfo(
          hasVM: true,
          configured: true,
          outdated: true,
          download: RuntimeDownload(state: RuntimeDownloadState.downloading),
        )),
        0,
      );
    });

    test('the updated notice is acknowledged once answered', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final runtime = _OutdatedChannel();
      final container = ProviderContainer(overrides: [localRuntimeChannelProvider.overrideWithValue(runtime)]);
      addTearDown(container.dispose);
      await container.read(localRuntimeActionsProvider).acknowledgeUpdateNotice();
      await pumpEventQueue();
      expect(runtime.acknowledged, 1);
      expect(container.read(localRuntimeInfoProvider).updateNotice, isNull);
    });
  });

  group('the runtime starting reloads the installed sources (native reconcileInstalled)', () {
    test('no circular dependency: the sources reload themselves when the runtime reports started', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final runtime = _FakeRuntimeChannel();
      final host = _CountingHost();
      final container = ProviderContainer(overrides: [
        localRuntimeChannelProvider.overrideWithValue(runtime),
        extensionHostProvider.overrideWithValue(host),
        localExtensionsEnabledProvider.overrideWithValue(true),
      ]);
      addTearDown(container.dispose);
      final errors = <Object>[];
      container.listen(mihonSourceInfosProvider, (_, next) {
        if (next.hasError) errors.add(next.error!);
      }, fireImmediately: true);

      // The plugin's first report (the `_load` in build) and its started event, as at launch.
      runtime.controller.add(const LocalRuntimeInfo(hasVM: true, hasFiles: true));
      await pumpEventQueue();
      await container.read(mihonSourceInfosProvider.future);
      final before = host.sourcesCalls;
      expect(before, greaterThan(0));

      runtime.controller.add(const LocalRuntimeInfo(hasVM: true, hasFiles: true, started: true));
      await pumpEventQueue();
      await container.read(mihonSourceInfosProvider.future);
      expect(host.sourcesCalls, before + 1, reason: "after a start the host's list is read again");

      // Another report that doesn't change `started` (download progress, …) doesn't ask the host again.
      container.read(localRuntimeInfoProvider.notifier).update(
            const LocalRuntimeInfo(hasVM: true, hasFiles: true, started: true, bundled: true),
          );
      await pumpEventQueue();
      await container.read(mihonSourceInfosProvider.future);
      expect(host.sourcesCalls, before + 1);
      expect(errors, isEmpty);
    });
  });
}

class _FakeRuntimeChannel implements LocalRuntimeChannel {
  final controller = StreamController<LocalRuntimeInfo>.broadcast();

  @override
  Stream<LocalRuntimeInfo> changes() => controller.stream;

  @override
  Future<LocalRuntimeInfo> info() async => const LocalRuntimeInfo(hasVM: true, hasFiles: true, configured: true, announcedBytes: 1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingHost implements ExtensionHost {
  var sourcesCalls = 0;

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    if (method == 'sources') sourcesCalls++;
    return {'result': const <Object?>[]};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

class _OutdatedChannel implements LocalRuntimeChannel {
  _OutdatedChannel([this.report = const LocalRuntimeInfo(hasVM: true, configured: true, outdated: true)]);
  final LocalRuntimeInfo report;
  var downloads = 0;
  var acknowledged = 0;

  @override
  Stream<LocalRuntimeInfo> changes() => const Stream.empty();

  @override
  Future<LocalRuntimeInfo> info() async => report;

  @override
  Future<LocalRuntimeInfo> announce() async => report;

  @override
  Future<LocalRuntimeInfo> download() async {
    downloads++;
    return const LocalRuntimeInfo(hasVM: true, configured: true, outdated: true, download: RuntimeDownload(state: RuntimeDownloadState.checking));
  }

  @override
  Future<LocalRuntimeInfo> acknowledgeUpdateNotice() async {
    acknowledged++;
    return const LocalRuntimeInfo(hasVM: true, hasFiles: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
