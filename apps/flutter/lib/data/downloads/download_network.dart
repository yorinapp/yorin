/// What the download queues need to know about the network, behind an interface: the default says "online, not
/// metered" (nothing is held back), and the app's connectivity plugin overrides [downloadNetworkProvider] (wiring:
/// `connectivity_plus`; metered = mobile or a hotspot).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The network as the queues care about it.
class NetworkState {
  const NetworkState({required this.online, required this.expensive});

  final bool online;

  /// Cellular, a hotspot or Low Data Mode.
  final bool expensive;

  static const unrestricted = NetworkState(online: true, expensive: false);

  @override
  bool operator ==(Object other) => other is NetworkState && other.online == online && other.expensive == expensive;

  @override
  int get hashCode => Object.hash(online, expensive);
}

abstract interface class DownloadNetwork {
  NetworkState get current;

  /// Fires when [current] changes.
  Stream<NetworkState> get changes;

  /// Whether this device is charging (the Up next queue's "only while charging").
  Future<bool> isCharging();

  /// Whether an automatic download may run now: online, and not on an expensive network when [onlyOnWifi].
  Future<bool> allowsAutomatic({required bool onlyOnWifi});
}

/// Always online and unmetered; used until a connectivity plugin is wired.
class UnrestrictedNetwork implements DownloadNetwork {
  const UnrestrictedNetwork();
  @override
  NetworkState get current => NetworkState.unrestricted;
  @override
  Stream<NetworkState> get changes => const Stream.empty();
  @override
  Future<bool> isCharging() async => true;
  @override
  Future<bool> allowsAutomatic({required bool onlyOnWifi}) async => true;
}

final downloadNetworkProvider = Provider<DownloadNetwork>((ref) => const UnrestrictedNetwork());
