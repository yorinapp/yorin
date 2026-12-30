import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// The shell tests are about the iPhone tab bar: they run on a phone-sized screen, since the default 800 × 600 test
/// screen counts as a tablet and gets the iPad sidebar (`AdaptiveLayout.isTabletDevice`).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view = binding.platformDispatcher.views.first;
    view.display.size = const Size(1179, 2556);
    view.physicalSize = const Size(1179, 2556);
    view.devicePixelRatio = 3;
    view.display.devicePixelRatio = 3;
  });
  tearDown(() {
    final view = binding.platformDispatcher.views.first;
    view.display.resetSize();
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    view.display.resetDevicePixelRatio();
  });
  await testMain();
}
