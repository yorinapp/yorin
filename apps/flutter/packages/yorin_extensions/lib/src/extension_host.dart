/// The extension host as the app sees it: one call taking and answering JSON objects, plus events.
abstract interface class ExtensionHost {
  /// Runs [method] (`repo`, `install`, `installed`, `uninstall`, `sources`, `popular`, `latest`, `search`,
  /// `filters`, `details`, `chapters`, `pages`, `image`, `cover`, `preferences`) with [args].
  ///
  /// Answers the host's answer object, `{'result': ...}` (the result may be any JSON value, a list for `sources`);
  /// an `{'error': {code, message}}` answer throws [ExtensionHostException].
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args);

  /// Install progress and log lines.
  Stream<HostEvent> events();
}

extension ExtensionHostResult on ExtensionHost {
  /// The `result` of [call].
  Future<Object?> result(String method, [Map<String, Object?> args = const {}]) async =>
      (await call(method, args))['result'];
}

/// An `error` answer: its code (`network`, `http`, `unsupported`, `untrusted`, `unknownSource`, …) and message.
///
/// An `http` error may carry [details] (Android host): `{status: int, host: String, headers: {server, cf-mitigated,
/// retry-after, content-type: String}, body: String (at most 2 KB)}`, what the source resilience classifier reads.
class ExtensionHostException implements Exception {
  const ExtensionHostException(this.code, this.message, {this.details});

  final String code;
  final String message;

  /// The failed answer's status, headers and body start, when the host sent them.
  final Map<String, Object?>? details;

  /// True when the host does not run on this platform (the iOS stub, or no plugin at all).
  bool get isUnsupported => code == 'unsupported' || code == 'missingPlugin';

  @override
  String toString() => 'ExtensionHostException($code): $message';
}

/// Something the host reports outside a call: `install` progress (`stage`, `pkgName`) or a `log` line
/// (`level`, `message`).
class HostEvent {
  const HostEvent(this.type, this.data);

  factory HostEvent.fromJson(Map<String, Object?> json) => HostEvent((json['type'] as String?) ?? 'unknown', json);

  final String type;
  final Map<String, Object?> data;

  String? get stage => data['stage'] as String?;
  String? get pkgName => data['pkgName'] as String?;
  String? get message => data['message'] as String?;
}
