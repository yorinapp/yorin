/// The CloudStream add-on's Android side (docs/cloudstream-companion.md): finding it, its handshake, the keep-alive
/// bind, installing it and its settings, over the channel `yorin/cloudstream` (Kotlin `CloudStreamChannel`). The
/// repositories and extensions are HTTP to the add-on, spoken by the app.
library;

import 'dart:async';

import 'package:flutter/services.dart';

/// What the device says about the add-on's package.
class CompanionInfo {
  const CompanionInfo({required this.installed, this.versionName, this.versionCode, this.nightly = false});
  final bool installed;
  final String? versionName;

  /// The installed add-on's version code (null when it isn't installed): below the one Yorin needs it must be updated.
  final int? versionCode;

  /// This is Yorin Nightly, which pairs with the Nightly add-on.
  final bool nightly;

  static const missing = CompanionInfo(installed: false);
}

enum HandshakeState { connected, missing, denied, failed }

/// The add-on's answer to the handshake: the port and token of its local server, new on every process start.
class CompanionHandshake {
  const CompanionHandshake({required this.state, this.port = 0, this.token = '', this.apiVersion = 0, this.versionName = '', this.message});
  final HandshakeState state;
  final int port;
  final String token;
  final int apiVersion;
  final String versionName;
  final String? message;

  bool get isConnected => state == HandshakeState.connected;

  /// `http://127.0.0.1:<port>`, the base the add-on's calls go to (with the token as the first path segment).
  String get baseUrl => 'http://127.0.0.1:$port';

  @override
  bool operator ==(Object other) =>
      other is CompanionHandshake && other.state == state && other.port == port && other.token == token && other.apiVersion == apiVersion;

  @override
  int get hashCode => Object.hash(state, port, token, apiVersion);
}

/// Where the add-on's own install stands (native `CompanionInstall`).
enum CompanionInstallStage { downloading, installing }

/// How an install ended; [error] is `download`, `malformed`, `untrusted`, `install`, `timeout`, `blocked` (Android
/// does not let Yorin install apps), `conflict` (an add-on signed with another key is installed) or `cancelled`.
class CompanionInstallResult {
  const CompanionInstallResult({required this.ok, this.error});
  final bool ok;
  final String? error;
}

/// Something the platform tells without being asked.
sealed class CompanionEvent {
  const CompanionEvent();
}

/// The install moved to [stage].
class CompanionStage extends CompanionEvent {
  const CompanionStage(this.stage);
  final CompanionInstallStage stage;
}

/// The add-on's package was installed, updated or removed (`installed`, `removed`).
class CompanionPackageChange extends CompanionEvent {
  const CompanionPackageChange(this.change);
  final String change;
}

/// The device side of the add-on. Tests use a fake; Android uses [MethodChannelCloudStreamPlatform].
abstract interface class CloudStreamPlatform {
  /// Whether the platform has an add-on at all (Android only).
  bool get supported;

  Future<CompanionInfo> info();
  Future<CompanionHandshake> handshake();

  /// Holds the add-on's server up until [unbind].
  Future<void> bind();
  Future<void> unbind();

  /// Downloads the add-on, checks its signing key and hands it to Android's installer, then waits for it to appear.
  /// With the add-on installed already this is an update, done once its version code reaches [requiredVersionCode].
  Future<CompanionInstallResult> install({int requiredVersionCode = 0});

  /// Android's "Install unknown apps" page for Yorin.
  Future<bool> openInstallSettings();

  /// The old add-on's uninstall prompt, or its app info when that can't open.
  Future<bool> openAddonRemoval();

  /// The extension's own settings screen, in the add-on.
  Future<bool> openSettings(String internalName);

  Stream<CompanionEvent> events();
}

/// No add-on on this platform.
class NoCloudStreamPlatform implements CloudStreamPlatform {
  const NoCloudStreamPlatform();

  @override
  bool get supported => false;
  @override
  Future<CompanionInfo> info() async => CompanionInfo.missing;
  @override
  Future<CompanionHandshake> handshake() async => const CompanionHandshake(state: HandshakeState.missing);
  @override
  Future<void> bind() async {}
  @override
  Future<void> unbind() async {}
  @override
  Future<CompanionInstallResult> install({int requiredVersionCode = 0}) async =>
      const CompanionInstallResult(ok: false, error: 'unsupported');
  @override
  Future<bool> openInstallSettings() async => false;
  @override
  Future<bool> openAddonRemoval() async => false;
  @override
  Future<bool> openSettings(String internalName) async => false;
  @override
  Stream<CompanionEvent> events() => const Stream.empty();
}

class MethodChannelCloudStreamPlatform implements CloudStreamPlatform {
  MethodChannelCloudStreamPlatform({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('yorin/cloudstream') {
    _channel.setMethodCallHandler(_fromPlatform);
  }

  final MethodChannel _channel;
  final _events = StreamController<CompanionEvent>.broadcast();

  @override
  bool get supported => true;

  Future<Object?> _fromPlatform(MethodCall call) async {
    final args = call.arguments is Map ? (call.arguments as Map).cast<String, Object?>() : const <String, Object?>{};
    switch (call.method) {
      case 'stage':
        final stage = switch (args['stage']) {
          'installing' => CompanionInstallStage.installing,
          _ => CompanionInstallStage.downloading,
        };
        _events.add(CompanionStage(stage));
      case 'package':
        _events.add(CompanionPackageChange('${args['change']}'));
    }
    return null;
  }

  Future<Map<String, Object?>?> _call(String method, [Map<String, Object?>? args]) async {
    try {
      final answer = await _channel.invokeMethod<Object?>(method, args);
      return answer is Map ? answer.cast<String, Object?>() : null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<CompanionInfo> info() async {
    final map = await _call('info');
    if (map == null) return CompanionInfo.missing;
    return CompanionInfo(
      installed: map['installed'] == true,
      versionName: map['versionName'] as String?,
      versionCode: (map['versionCode'] as num?)?.toInt(),
      nightly: map['nightly'] == true,
    );
  }

  @override
  Future<CompanionHandshake> handshake() async {
    final Map<String, Object?>? map;
    try {
      map = await _call('handshake');
    } on PlatformException catch (e) {
      return CompanionHandshake(state: HandshakeState.failed, message: e.message);
    }
    if (map == null) return const CompanionHandshake(state: HandshakeState.missing);
    final state = switch (map['state']) {
      'connected' => HandshakeState.connected,
      'denied' => HandshakeState.denied,
      'failed' => HandshakeState.failed,
      _ => HandshakeState.missing,
    };
    return CompanionHandshake(
      state: state,
      port: (map['port'] as num?)?.toInt() ?? 0,
      token: (map['token'] as String?) ?? '',
      apiVersion: (map['apiVersion'] as num?)?.toInt() ?? 0,
      versionName: (map['versionName'] as String?) ?? '',
      message: map['message'] as String?,
    );
  }

  @override
  Future<void> bind() async {
    try {
      await _call('bind');
    } on PlatformException {
      // The add-on does not answer binds: its server is started by the handshake alone.
    }
  }

  @override
  Future<void> unbind() async {
    try {
      await _call('unbind');
    } on PlatformException {
      // Nothing was bound.
    }
  }

  @override
  Future<CompanionInstallResult> install({int requiredVersionCode = 0}) async {
    try {
      final map = await _call('install', {'requiredVersionCode': requiredVersionCode});
      if (map == null) return const CompanionInstallResult(ok: false, error: 'unsupported');
      return CompanionInstallResult(ok: map['ok'] == true, error: map['error'] as String?);
    } on PlatformException catch (e) {
      return CompanionInstallResult(ok: false, error: e.message ?? e.code);
    }
  }

  Future<bool> _open(String method) async {
    try {
      return await _channel.invokeMethod<Object?>(method) == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> openInstallSettings() => _open('openInstallSettings');

  @override
  Future<bool> openAddonRemoval() => _open('openAddonRemoval');

  @override
  Future<bool> openSettings(String internalName) async {
    try {
      final answer = await _channel.invokeMethod<Object?>('openSettings', {'internalName': internalName});
      return answer == true;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Stream<CompanionEvent> events() => _events.stream;
}
