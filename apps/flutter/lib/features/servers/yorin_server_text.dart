/// The English text behind each message key of the fixtures (`yorinServer.state.*`, `yorinServer.engine.*`,
/// `yorinServer.pairing.*`). Port of `YorinServerText`.
library;

import '../../l10n/l10n.dart';
import '../../sources/runtime/yorin_server/yorin_server_rules.dart';

abstract final class YorinServerText {
  static String state(ServerState state, [L10n? l10n]) => _state(l10n ?? currentL10n(), state);

  static String _state(L10n l10n, ServerState state) => switch (state) {
        ServerState.connected => l10n.serversStateConnected,
        ServerState.unreachable => l10n.serversStateUnreachable,
        ServerState.notYorinServer => l10n.serversStateNotYorinServer,
        ServerState.updateYorin => l10n.serversStateUpdateYorin,
        ServerState.differentServer => l10n.serversStateDifferentServer,
        ServerState.needsToken => l10n.serversStateNeedsToken,
        ServerState.wrongToken => l10n.serversStateWrongToken,
        ServerState.engineOff => l10n.serversStateEngineOff,
        ServerState.starting => l10n.serversStateStarting,
        ServerState.serverError => l10n.serversStateServerError,
      };

  static String pairing(PairingError error, [L10n? l10n]) => _pairing(l10n ?? currentL10n(), error);

  static String _pairing(L10n l10n, PairingError error) => switch (error) {
        PairingError.empty => l10n.serversPairingEmpty,
        PairingError.notServerLink => l10n.serversPairingNotServerLink,
        PairingError.missingUrl => l10n.serversPairingMissingUrl,
        PairingError.missingToken => l10n.serversPairingMissingToken,
        PairingError.badToken => l10n.serversPairingBadToken,
        PairingError.badPort => l10n.serversPairingBadPort,
        PairingError.badUrl => l10n.serversPairingBadUrl,
        PairingError.badScheme => l10n.serversPairingBadScheme,
      };

  static String bytes(int count) {
    const units = ['bytes', 'KB', 'MB', 'GB', 'TB'];
    var value = count.toDouble();
    var unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
      value /= 1000;
      unit++;
    }
    if (unit == 0) return currentL10n().serversBytes(count);
    return '${value >= 100 ? value.round() : value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} ${units[unit]}';
  }

  static String engine(Engine engine) {
    final l10n = currentL10n();
    switch (engine.status) {
      case 'running':
        switch (engine.id) {
          case YorinServerRules.cloudstream:
            final n = engine.extensions;
            return n == null ? l10n.serversEngineRunning : l10n.serversExtensionsCount(n);
          case YorinServerRules.suwayomi:
            return engine.version == null ? l10n.serversEngineRunning : 'Suwayomi ${engine.version}';
          default:
            return l10n.serversEngineRunning;
        }
      case 'downloading':
        final b = engine.downloadBytes;
        return b == null ? l10n.serversEngineDownloading : l10n.serversEngineDownloadingSize(bytes(b));
      case 'starting':
        return l10n.serversEngineStarting;
      case 'off':
        return l10n.commonOff;
      case 'failed':
        return engine.error == null ? l10n.serversEngineFailed : l10n.serversEngineFailedError(engine.error!);
      default:
        return l10n.serversEngineUnknown;
    }
  }
}
