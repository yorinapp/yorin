/// The native pieces the account screens use, behind small interfaces so the screens never import a plugin that
/// isn't in the pubspec. Each has a working default from packages already there; the integrator can override the
/// providers with better ones (wiring: flutter_web_auth_2, share_plus, qr_flutter, mobile_scanner).
library;

import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/theme.dart';
import '../../l10n/l10n.dart';

/// Opens [url] for sign-in and returns the callback URL with [callbackScheme] (`yorin://auth-callback?...`).
typedef WebAuthenticator = Future<Uri> Function(Uri url, String callbackScheme);

/// The user closed the sign-in page.
class WebAuthCancelled implements Exception {
  const WebAuthCancelled();
  @override
  String toString() => 'Sign-in was cancelled';
}

/// iOS: an in-app browser sheet (`ASWebAuthenticationSession`, as the native app; the Runner's `app.yorin/web_auth`
/// channel), which catches the callback itself and is cancelled silently. Android: the same channel opens a Custom
/// Tab and `WebAuthCallbackActivity` catches the callback (WebAuth.kt). Elsewhere: the system browser
/// (url_launcher), and the callback through the app's deep links (app_links).
final webAuthenticatorProvider = Provider<WebAuthenticator>(
  (ref) => !kIsWeb && (Platform.isIOS || Platform.isAndroid) ? channelWebAuthenticate : _browserAuthenticate,
);

const _webAuthChannel = MethodChannel('app.yorin/web_auth');

/// The Runner's `ASWebAuthenticationSession` with the shared Safari session (`preferredBrowserSession: .shared`), or
/// Android's Custom Tab.
/// Throws [WebAuthCancelled] when the user closes the sheet.
Future<Uri> channelWebAuthenticate(Uri url, String callbackScheme) async {
  try {
    final callback = await _webAuthChannel.invokeMethod<String>('authenticate', {
      'url': url.toString(),
      'callbackScheme': callbackScheme,
    });
    final uri = callback == null ? null : Uri.tryParse(callback);
    if (uri == null) throw const WebAuthCancelled();
    return uri;
  } on PlatformException catch (e) {
    if (e.code == 'cancelled') throw const WebAuthCancelled();
    throw Exception(e.message ?? currentL10n().accountSignInPageCouldntOpen);
  } on MissingPluginException {
    return _browserAuthenticate(url, callbackScheme);
  }
}

Future<Uri> _browserAuthenticate(Uri url, String callbackScheme) async {
  final links = AppLinks();
  final completer = Completer<Uri>();
  final subscription = links.uriLinkStream.listen((uri) {
    if (uri.scheme == callbackScheme && !completer.isCompleted) completer.complete(uri);
  });
  try {
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) throw const WebAuthCancelled();
    return await completer.future.timeout(const Duration(minutes: 10), onTimeout: () => throw const WebAuthCancelled());
  } finally {
    await subscription.cancel();
  }
}

/// Hands a file to the system's share sheet (Save to Files, AirDrop, ...). Returns false when it couldn't.
typedef FileSharer = Future<bool> Function(BuildContext context, File file);

/// Default: on desktop, opens the folder holding the file; elsewhere copies its path. With `share_plus` the
/// integrator overrides this with `SharePlus.instance.share(ShareParams(files: [XFile(file.path)]))`.
final fileSharerProvider = Provider<FileSharer>((ref) => (context, file) async {
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    return launchUrl(Uri.file(file.parent.path));
  }
  await Clipboard.setData(ClipboardData(text: file.path));
  return false;
});

/// Draws a QR code of [data] at [size]. Default: the pair code in large type inside a frame, so sign-in still works
/// by typing; the integrator overrides it with `qr_flutter`'s `QrImageView(data: data, size: size)`.
typedef QrCodeBuilder = Widget Function(BuildContext context, String data, double size);

final qrCodeBuilderProvider = Provider<QrCodeBuilder>((ref) => (context, data, size) {
  final palette = context.palette;
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(12)),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(12),
    child: Icon(CupertinoIcons.qrcode, size: size * 0.6, color: palette.onSurface.withValues(alpha: 0.25)),
  );
});

/// A live camera view that calls [onCode] with each QR's text. Null when this build can't scan (the screen then
/// offers only "paste the link"); the integrator provides one with `mobile_scanner` (`MobileScanner(onDetect:)`).
typedef QrScannerBuilder = Widget Function(BuildContext context, void Function(String text) onCode);

final qrScannerBuilderProvider = Provider<QrScannerBuilder?>((ref) => null);
