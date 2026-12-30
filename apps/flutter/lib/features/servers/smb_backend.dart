/// SMB behind an interface. WebDAV needs nothing native, SMB needs a protocol client and, to play, a loopback HTTP
/// bridge that answers range requests from the share (iOS `SMBShares.swift`, `SMBBridge.swift`).
///
/// Plugin plan: implement [SmbBackend] with the pure-Dart `smb_connect` package (SMB1/2/3, works on every platform,
/// no native code) and serve files through `dart:io` `HttpServer.bind(loopbackIPv4, 0)` with `Range` support; see the
/// servers report's "wiring" for the override of [smbBackendProvider].
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import 'share_models.dart';

/// One SMB share account. The password stays in memory only while the app browses or plays; [toString] never prints it.
class SmbAccount {
  SmbAccount({required SmbAddress address, required this.user, required this.password})
      : host = address.hostName,
        port = address.port ?? 445,
        share = address.share,
        root = address.path;

  final String host;
  final int port;
  final String share;

  /// The folder inside the share the user typed (`/` for the share's root).
  final String root;
  final String user;
  final String password;

  /// A share path (`/Movies/A.mkv`, relative to the typed folder) as the path inside the share, without a leading or
  /// trailing slash.
  String remote(String path) {
    var relative = path;
    while (relative.startsWith('/')) {
      relative = relative.substring(1);
    }
    return ShareListing.childPath(root, relative).split('/').where((s) => s.isNotEmpty).join('/');
  }

  /// A key for session caches: everything but the password.
  String get key => '$user@$host:$port/$share$root';

  @override
  String toString() => 'SmbAccount($host:$port/$share, user $user)';
}

abstract interface class SmbBackend {
  /// False when SMB can't be used on this build (no plugin installed).
  bool get isAvailable;

  /// A folder's folders and video files with the shared rules applied (`ShareListing.build`). Throws [ShareError].
  Future<List<ShareEntry>> list(SmbAccount account, String path);

  /// A `http://127.0.0.1:<port>/…` URL the player can open for the file, served by the loopback bridge.
  Future<String> streamUrl(SmbAccount account, String path);
}

class UnavailableSmbBackend implements SmbBackend {
  const UnavailableSmbBackend();

  static String get message => currentL10n().serversSmbUnavailable;

  @override
  bool get isAvailable => false;

  @override
  Future<List<ShareEntry>> list(SmbAccount account, String path) async => throw ShareMessage(message);

  @override
  Future<String> streamUrl(SmbAccount account, String path) async => throw ShareMessage(message);
}

/// The SMB client; the app overrides it with the `smb_connect` implementation.
final smbBackendProvider = Provider<SmbBackend>((ref) => const UnavailableSmbBackend());
