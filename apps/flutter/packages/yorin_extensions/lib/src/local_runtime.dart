import 'dart:convert';

import 'package:flutter/services.dart';

import 'method_channel_host.dart';

/// The runtime behind extensions on this iPhone (docs/ios-on-device-extensions.md): the Java VM a build may link, its
/// files (bundled in a dev build, or the signed download) and whether it has started, as the plugin's iOS side
/// reports them (`YorinExtensionsPlugin.info()`). Android runs extensions in-process: [LocalRuntimeInfo.android].
class LocalRuntimeInfo {
  const LocalRuntimeInfo({
    required this.hasVM,
    this.started = false,
    this.starting = false,
    this.hasFiles = false,
    this.bundled = false,
    this.configured = false,
    this.outdated = false,
    this.updateNotice,
    this.failure,
    this.startTimes,
    this.downloadedVersion,
    this.runtimeBytes,
    this.announcedBytes,
    this.download = const RuntimeDownload.idle(),
  });

  factory LocalRuntimeInfo.fromJson(Map<String, Object?> json) {
    final failure = json['failure'];
    final times = json['startTimes'];
    final downloaded = json['downloaded'];
    final download = json['download'];
    return LocalRuntimeInfo(
      hasVM: json['hasVM'] == true,
      started: json['started'] == true,
      starting: json['starting'] == true,
      hasFiles: json['hasFiles'] == true,
      bundled: json['bundled'] == true,
      configured: json['configured'] == true,
      outdated: json['outdated'] == true,
      updateNotice: (json['updateNotice'] as num?)?.toInt(),
      failure: failure is Map ? ((failure['code'] as String?) ?? 'failed', (failure['message'] as String?) ?? '') : null,
      startTimes: times is Map ? ((times['vm'] as num?)?.toDouble() ?? 0, (times['host'] as num?)?.toDouble() ?? 0) : null,
      downloadedVersion: downloaded is Map ? downloaded['version'] as String? : null,
      runtimeBytes: (json['runtimeBytes'] as num?)?.toInt(),
      announcedBytes: (json['announcedBytes'] as num?)?.toInt(),
      download: download is Map ? RuntimeDownload.fromJson(download.cast<String, Object?>()) : const RuntimeDownload.idle(),
    );
  }

  /// Android: extensions run in the app's own process, always ready, nothing to download.
  static const android = LocalRuntimeInfo(hasVM: true, hasFiles: true);

  /// No plugin, or a platform without extensions.
  static const none = LocalRuntimeInfo(hasVM: false);

  /// This build has the VM's code (native `LocalExtensionJVM.hasVM`, `hub.isInBuild`).
  final bool hasVM;
  final bool started;

  /// A call or Try again is starting it now.
  final bool starting;

  /// The runtime's files are here (downloaded, or bundled in a dev build).
  final bool hasFiles;

  /// The files are bundled with the app (a dev build).
  final bool bundled;

  /// The build knows where to download the runtime from and which key signs it.
  final bool configured;

  /// A runtime older than the build needs is on this iPhone (native `LocalRuntimeDownload.isOutdated`): it downloads
  /// again by itself, and the download says "Updating".
  final bool outdated;

  /// The version just installed over an older one and not announced yet: the app says so once, then calls
  /// [LocalRuntimeChannel.acknowledgeUpdateNotice].
  final int? updateNotice;

  /// Why the start failed (`code`, `message`); the VM can't be created twice, so it stays until Yorin restarts.
  final (String code, String message)? failure;

  /// What starting took, in milliseconds: the VM, then the host.
  final (double vm, double host)? startTimes;
  final String? downloadedVersion;

  /// The runtime's size here, or the download's when it isn't here yet.
  final int? runtimeBytes;

  /// The size the download's manifest announces, once read.
  final int? announcedBytes;
  final RuntimeDownload download;
}

enum RuntimeDownloadState { idle, checking, downloading, verifying, failed }

/// The signed download (native `LocalRuntimeDownload.State`).
class RuntimeDownload {
  const RuntimeDownload({required this.state, this.received = 0, this.total = 0, this.secondsLeft, this.error});
  const RuntimeDownload.idle() : this(state: RuntimeDownloadState.idle);

  factory RuntimeDownload.fromJson(Map<String, Object?> json) => RuntimeDownload(
        state: RuntimeDownloadState.values.asNameMap()[json['state']] ?? RuntimeDownloadState.idle,
        received: (json['received'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        secondsLeft: (json['secondsLeft'] as num?)?.toInt(),
        error: json['error'] as String?,
      );

  final RuntimeDownloadState state;
  final int received;
  final int total;
  final int? secondsLeft;
  final String? error;

  bool get isBusy => switch (state) {
        RuntimeDownloadState.checking || RuntimeDownloadState.downloading || RuntimeDownloadState.verifying => true,
        RuntimeDownloadState.idle || RuntimeDownloadState.failed => false,
      };

  /// 0…1 while downloading, else null.
  double? get fraction => state == RuntimeDownloadState.downloading && total > 0 ? (received / total).clamp(0.0, 1.0) : null;
}

/// The runtime's methods on `yorin/extensions` (iOS only; see `YorinExtensionsPlugin.swift`), and its changes on the
/// events channel (`{"type": "runtime", ...}`).
class LocalRuntimeChannel {
  const LocalRuntimeChannel({this.host = const MethodChannelExtensionHost()});

  final MethodChannelExtensionHost host;

  MethodChannel get _channel => host.channel;

  Future<LocalRuntimeInfo> _info(String method, [Map<String, Object?>? args]) async {
    try {
      final answer = await _channel.invokeMethod<String>(method, args);
      if (answer == null) return LocalRuntimeInfo.none;
      return LocalRuntimeInfo.fromJson((jsonDecode(answer) as Map).cast<String, Object?>());
    } on MissingPluginException {
      return LocalRuntimeInfo.none;
    }
  }

  Future<LocalRuntimeInfo> info() => _info('runtimeInfo');

  /// Forgets a removed repository's remembered listing (iOS; Android remembers none).
  Future<void> forgetRepository(String url) async {
    try {
      await _channel.invokeMethod<void>('forgetRepository', {'url': url});
    } on MissingPluginException {
      // No plugin here: nothing is remembered.
    }
  }

  /// Starts the VM now (Try again, before a repository is read); downloads the runtime first when it isn't here.
  Future<LocalRuntimeInfo> start() => _info('start');

  /// Reads the download's manifest for its size.
  Future<LocalRuntimeInfo> announce() => _info('announce');
  Future<LocalRuntimeInfo> download() => _info('downloadRuntime');
  Future<LocalRuntimeInfo> cancelDownload() => _info('cancelDownload');

  /// The "updated" notice was answered: that version is announced for good.
  Future<LocalRuntimeInfo> acknowledgeUpdateNotice() => _info('acknowledgeUpdateNotice');

  /// Deletes the downloaded runtime (a running VM keeps what it opened until Yorin quits).
  Future<LocalRuntimeInfo> remove() => _info('removeRuntime');

  /// Where to download from instead of the build's address (`file://…/runtime.json` in the Simulator); empty: the
  /// build's.
  Future<LocalRuntimeInfo> setRuntimeURL(String url) => _info('setRuntimeURL', {'url': url});

  /// Every change the plugin reports.
  Stream<LocalRuntimeInfo> changes() =>
      host.events().where((e) => e.type == 'runtime').map((e) => LocalRuntimeInfo.fromJson(e.data));
}
