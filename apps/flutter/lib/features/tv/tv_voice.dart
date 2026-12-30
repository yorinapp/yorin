/// Voice search on TV (Android `TvSearch.kt`): the system speech recogniser behind a small channel, so the mic shows
/// only on a device that has one.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tv/is_television.dart' show platformChannel;

/// Whether a recogniser exists (`RecognizerIntent.ACTION_RECOGNIZE_SPEECH` resolves). False off Android and when
/// the channel is missing.
Future<bool> detectVoiceSearch({
  MethodChannel channel = platformChannel,
  TargetPlatform? platform,
}) async {
  if (kIsWeb || (platform ?? defaultTargetPlatform) != TargetPlatform.android) {
    return false;
  }
  try {
    return await channel.invokeMethod<bool>('voiceSearchAvailable') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// Opens the recogniser; the first phrase it heard, or null when it was cancelled or heard nothing.
Future<String?> listenForVoice({
  MethodChannel channel = platformChannel,
}) async {
  try {
    final spoken = (await channel.invokeMethod<String>('voiceSearch'))?.trim();
    return spoken == null || spoken.isEmpty ? null : spoken;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

final tvVoiceAvailableProvider = FutureProvider<bool>(
  (ref) => detectVoiceSearch(),
);

/// The recogniser, as a provider so a test can swap it.
final tvVoiceListenProvider = Provider<Future<String?> Function()>(
  (ref) => listenForVoice,
);
