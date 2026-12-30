import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/hybrid_player_engine.dart';
import '../../player/player_settings.dart';
import '../../player/player_engine.dart';
import '../../player/player_model.dart';
import '../media_providers/player_offers_live.dart';
import '../translation/translation_service.dart';

/// Makes the engine for one player screen; the screen disposes it. Tests override this with a fake.
final playerEngineFactoryProvider = Provider<PlayerEngine Function()>((ref) {
  final settings = ref.watch(playerSettingsProvider);
  return () => HybridPlayerEngine(
    preference: () => settings.engine,
    allowBackground: () => defaultTargetPlatform == TargetPlatform.android && settings.backgroundPlay,
  );
});

/// What the player model reads from outside (HTTP, mirror health, AniSkip, OpenSubtitles). Override
/// `onlineSubtitleSearch` to merge Stremio add-on subtitles; tests override the whole object.
final playerDepsProvider = Provider<PlayerDeps>(
  (ref) => PlayerDeps(offers: ref.watch(playerOffersProvider), translation: ref.watch(playerTranslationHostProvider)),
);
