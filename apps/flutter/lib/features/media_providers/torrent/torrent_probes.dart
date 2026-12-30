import 'dart:io';

import 'package:flutter/services.dart';

import '../core/torrent_models.dart';

/// Whether a VPN is connected ("Only with a VPN"). Best effort: it can't know whether a split-tunnel VPN routes
/// BitTorrent, and a proxy-only "VPN" doesn't count.
abstract interface class VpnProbe {
  Future<VpnCheck> check();
}

/// The system's network interfaces by name: `tun`, `wg`, `ppp`, `ipsec`, `tap` on Android, Windows, Linux and macOS.
/// (iOS lists idle system `utun` interfaces here, so it uses [ChannelVpnProbe].)
class InterfaceVpnProbe implements VpnProbe {
  const InterfaceVpnProbe();

  @override
  Future<VpnCheck> check() async {
    try {
      final interfaces = await NetworkInterface.list(includeLoopback: false, includeLinkLocal: false);
      return VpnDetector.check([for (final i in interfaces) i.name]);
    } on SocketException {
      return const VpnCheck(active: false);
    }
  }
}

/// iOS: the interfaces in the system proxy settings' `__SCOPED__` dictionary (`CFNetworkCopySystemProxySettings`), from
/// a tiny method channel in the Runner (see the wiring notes): `app.yorin/vpn` → `scopedInterfaces` returns the names.
/// A connected VPN adds its tunnel there (`utun4`, `ipsec0`, `ppp0`, `tun0`, `tap0`); without one it lists only Wi-Fi
/// and cellular (`en0`, `pdp_ip0`). Without the channel, no VPN is detected.
class ChannelVpnProbe implements VpnProbe {
  const ChannelVpnProbe([this.channel = const MethodChannel('app.yorin/vpn')]);

  final MethodChannel channel;

  @override
  Future<VpnCheck> check() async {
    try {
      final names = await channel.invokeListMethod<String>('scopedInterfaces') ?? const [];
      return VpnDetector.check(names);
    } on MissingPluginException {
      return const VpnCheck(active: false);
    } on PlatformException {
      return const VpnCheck(active: false);
    }
  }
}

/// The platform's probe.
VpnProbe platformVpnProbe() => Platform.isIOS ? const ChannelVpnProbe() : const InterfaceVpnProbe();

/// Free bytes where torrents download (what the OS can clear for it counts too). Null when unknown: an unknown size
/// never blocks, the engine checks again.
abstract interface class FreeSpaceProbe {
  Future<int?> freeBytes();
}

class UnknownFreeSpace implements FreeSpaceProbe {
  const UnknownFreeSpace();

  @override
  Future<int?> freeBytes() async => null;
}

/// Free space through a method channel (`app.yorin/storage` → `freeBytes`) the Runner and the Android host answer
/// (iOS `volumeAvailableCapacityForImportantUsage`, Android `StatFs`); unknown without it.
class ChannelFreeSpace implements FreeSpaceProbe {
  const ChannelFreeSpace([this.channel = const MethodChannel('app.yorin/storage')]);

  final MethodChannel channel;

  @override
  Future<int?> freeBytes() async {
    try {
      return await channel.invokeMethod<int>('freeBytes');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
