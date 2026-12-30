/// Providers of the TV pages: which menu sections show, the Continue watching removals and the pages' seam.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tv/tv_section.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../domain/media/player_policies.dart';
import '../library/library_modes.dart';
import 'tv_rules.dart';

/// The titles removed from Continue watching, kept as iOS and Android keep them (`media_continue_hidden`).
const continueHiddenKey = StringKey('media_continue_hidden', SettingKind.string, '', synced: false);

class TvContinueHiddenNotifier extends Notifier<ContinueWatchingHides> {
  @override
  ContinueWatchingHides build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return ContinueWatchingHides();
    final subscription = store.changes.where((name) => name == continueHiddenKey.name).listen((_) => state = _read());
    ref.onDispose(subscription.cancel);
    return _read();
  }

  ContinueWatchingHides _read() {
    final raw = ref.read(settingsStoreProvider).value?.get(continueHiddenKey) ?? '';
    if (raw.isEmpty) return ContinueWatchingHides();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?> ? ContinueWatchingHides.fromJson(json) : ContinueWatchingHides();
    } on FormatException {
      return ContinueWatchingHides();
    }
  }

  /// Removes a title from Continue watching only; its history, progress and library entry stay.
  void hide(int mediaId, {int? nowMs}) {
    final next = ContinueWatchingHides(state.hiddenAt)..hide(mediaId, nowMs ?? DateTime.now().millisecondsSinceEpoch);
    state = next;
    final store = ref.read(settingsStoreProvider).value;
    if (store != null) unawaited(store.set(continueHiddenKey, jsonEncode(next.toJson())));
  }

  /// Undo of a removal (the toast's Undo): the card shows again.
  void unhide(int mediaId) {
    final next = ContinueWatchingHides(state.hiddenAt)..unhide(mediaId);
    state = next;
    final store = ref.read(settingsStoreProvider).value;
    if (store != null) unawaited(store.set(continueHiddenKey, jsonEncode(next.toJson())));
  }
}

/// The same store under the name the phone pages use (iOS `ContinueWatchingStore.shared`).
final continueWatchingHiddenProvider = tvContinueHiddenProvider;

final tvContinueHiddenProvider = NotifierProvider<TvContinueHiddenNotifier, ContinueWatchingHides>(
  TvContinueHiddenNotifier.new,
);

/// The menu's sections: the ones whose mode is on (Settings > Modes).
final tvSectionsProvider = Provider<List<TvSection>>((ref) {
  final flags = ref.watch(modeProvider.select((s) => s.flags));
  return TvRules.visibleSections(flags.isOn);
});

/// Whether Anime or Movies & TV is on, for the pages that mix them (Home).
final tvAnimeOnProvider = Provider<bool>((ref) => ref.watch(modeProvider.select((s) => s.flags.isOn(LibraryMode.anime))));
final tvMoviesOnProvider = Provider<bool>((ref) => ref.watch(modeProvider.select((s) => s.flags.isOn(LibraryMode.moviesTV))));
