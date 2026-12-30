/// The Dart end of the iOS App Intents (`ios/Runner/AppDelegate.swift`, `YorinAppIntents`): Siri and Shortcuts run
/// an intent in the app's process, the Swift intent asks here, and [AppIntentHandler] acts and answers with what
/// the assistant says.
library;

import 'package:flutter/services.dart';

import 'app_intents.dart';

abstract final class AppIntentsChannel {
  static const channel = MethodChannel('app.yorin/app_intents');

  /// Answers `perform` with [handler]'s reply for the intent named in the call (an [AppIntentKind] name).
  static void install(AppIntentHandler Function() handler) {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'perform') throw MissingPluginException(call.method);
      final kind = AppIntentKind.values.where((k) => k.name == call.arguments).firstOrNull;
      if (kind == null) return null;
      return handler().perform(kind);
    });
  }

  static void uninstall() => channel.setMethodCallHandler(null);
}
