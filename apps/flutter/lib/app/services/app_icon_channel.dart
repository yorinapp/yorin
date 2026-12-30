/// [AppIconPort] over the Runner's `app.yorin/app_icon` channel (iOS `UIApplication.setAlternateIconName`, with the
/// icon sets of apps/ios in the Runner's asset catalog). Android answers the same calls from `AppIconChannel.kt`, which
/// switches launcher activity aliases (the icons are in the res folders).
library;

import 'package:flutter/services.dart';

import '../../features/settings/app_icon.dart';
import '../../l10n/l10n.dart';

class ChannelAppIconPort implements AppIconPort {
  const ChannelAppIconPort([this._channel = const MethodChannel('app.yorin/app_icon')]);
  final MethodChannel _channel;

  @override
  Future<bool> supportsAlternateIcons() async {
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<String?> currentAlternateName() async {
    try {
      return await _channel.invokeMethod<String>('current');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> setAlternateName(String? name) async {
    try {
      await _channel.invokeMethod<void>('set', {'name': name});
    } on PlatformException catch (error) {
      throw AppIconError(error.message ?? currentL10n().coreAppIconFailed);
    }
  }
}

class AppIconError implements Exception {
  const AppIconError(this.message);
  final String message;
  @override
  String toString() => message;
}
