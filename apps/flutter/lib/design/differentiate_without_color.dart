/// iOS `@Environment(\.accessibilityDifferentiateWithoutColor)`: Settings > Accessibility > Display & Text Size >
/// Differentiate Without Colour, which Flutter's MediaQuery does not report. The iOS Runner answers it on the
/// `app.yorin/accessibility` channel; elsewhere (Android, desktop, tests) it is off. Read again whenever the app comes
/// back, since the switch lives in the Settings app.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _channel = MethodChannel('app.yorin/accessibility');

final differentiateWithoutColorProvider =
    NotifierProvider<DifferentiateWithoutColor, bool>(DifferentiateWithoutColor.new);

class DifferentiateWithoutColor extends Notifier<bool> {
  @override
  bool build() {
    final lifecycle = AppLifecycleListener(onResume: () => unawaited(_read()));
    ref.onDispose(lifecycle.dispose);
    unawaited(_read());
    return false;
  }

  Future<void> _read() async {
    bool on;
    try {
      on = await _channel.invokeMethod<bool>('differentiateWithoutColor') ?? false;
    } catch (_) {
      // No Runner channel here.
      on = false;
    }
    if (ref.mounted && on != state) state = on;
  }
}
