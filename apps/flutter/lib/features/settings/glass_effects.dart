import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import 'settings_providers.dart' show stringSettingProvider;
import '../../design/widgets/glass.dart' show GlassEffects;
import 'settings_keys.dart';

/// Whether glass surfaces blur. iOS is always on; elsewhere it is Settings > Appearance > Glass effects, off until
/// turned on (a blur behind every bar costs frames on slower phones). Keeps [GlassEffects.enabled], which the glass
/// widgets read, in step.
final glassEffectsProvider = Provider<bool>((ref) {
  final on = defaultTargetPlatform == TargetPlatform.iOS || ref.watch(boolSettingProvider(AppSettingKeys.glassEffects));
  // Not inside a build: a listener's setState would throw.
  if (GlassEffects.enabled.isWatched) {
    scheduleMicrotask(() => GlassEffects.enabled.value = on);
  } else {
    GlassEffects.enabled.value = on;
  }
  final transparent = ref.watch(stringSettingProvider(AppSettingKeys.glassOffStyle)) == 'transparent';
  if (GlassEffects.transparent.isWatched) {
    scheduleMicrotask(() => GlassEffects.transparent.value = transparent);
  } else {
    GlassEffects.transparent.value = transparent;
  }
  return on;
});

/// Whether the Glass effects row is shown: only where it can change anything.
bool get glassEffectsConfigurable => defaultTargetPlatform != TargetPlatform.iOS;
