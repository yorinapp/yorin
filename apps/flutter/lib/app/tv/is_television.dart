import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's own platform channel (MainActivity.kt on Android).
const platformChannel = MethodChannel('yorin/platform');

/// Whether the app runs on a TV: Android answers from its UI mode (`TELEVISION`) or the leanback feature; every
/// other platform, and an Android without the channel, is not a TV.
Future<bool> detectTelevision({MethodChannel channel = platformChannel, TargetPlatform? platform}) async {
  if (kIsWeb || (platform ?? defaultTargetPlatform) != TargetPlatform.android) return false;
  try {
    return await channel.invokeMethod<bool>('isTelevision') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// True on Android TV; the shell swaps the tab bar for the side menu. Bootstrap may override it with a value it
/// awaited before the first frame, so a TV never shows the tab bar for a frame.
final isTelevisionProvider = FutureProvider<bool>((ref) => detectTelevision());
