/// iOS `@Environment(\.accessibilityReduceTransparency)`: Settings > Accessibility > Display & Text Size > Reduce
/// Transparency, which Flutter's MediaQuery does not report. The iOS Runner answers it on the
/// `app.yorin/accessibility` channel; elsewhere (Android, desktop, tests) it is off. Read again whenever the app comes
/// back, since the switch lives in the Settings app. A plain [ValueListenable], so glass drawn outside a
/// ProviderScope can follow it too.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract final class ReduceTransparency {
  static const _channel = MethodChannel('app.yorin/accessibility');

  static ValueNotifier<bool>? _enabled;
  static AppLifecycleListener? _lifecycle;

  /// Whether Reduce Transparency is on; read from the system on first use and whenever the app comes back.
  static ValueListenable<bool> get enabled => _enabled ??= _start();

  /// Sets the value as if read from the system (tests).
  @visibleForTesting
  static set debugValue(bool? on) {
    if (on == null) {
      _lifecycle?.dispose();
      _lifecycle = null;
      _enabled = null;
      return;
    }
    (_enabled ??= ValueNotifier(false)).value = on;
  }

  static ValueNotifier<bool> _start() {
    final notifier = ValueNotifier(false);
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_read(notifier)));
    unawaited(_read(notifier));
    return notifier;
  }

  static Future<void> _read(ValueNotifier<bool> notifier) async {
    bool on;
    try {
      on = await _channel.invokeMethod<bool>('reduceTransparency') ?? false;
    } catch (_) {
      // No Runner channel here.
      on = false;
    }
    if (identical(_enabled, notifier)) notifier.value = on;
  }
}
