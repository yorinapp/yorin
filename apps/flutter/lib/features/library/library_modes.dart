/// The app-wide mode (Manga, Anime, Movies & TV, Books) picked from the chip or the title in Library, Recents,
/// Browse and Search. Ported from iOS `MediaMode`, `ModeFlags` and `MediaModeStore`.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../l10n/l10n.dart';

enum LibraryMode {
  manga('manga'),
  anime('anime'),
  moviesTV('moviesTV'),
  novels('novels');

  const LibraryMode(this.rawValue);
  final String rawValue;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        manga => l10n.libraryModeManga,
        anime => l10n.libraryModeAnime,
        moviesTV => l10n.libraryModeMoviesTV,
        novels => l10n.libraryModeNovels,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  /// The library's large title in this mode: the mode's name, but Books says "Library" (iOS
  /// `NovelLibraryView.navigationTitle`).
  String get libraryTitle => libraryTitleIn(currentL10n());

  /// [libraryTitle] in [l10n].
  String libraryTitleIn(L10n l10n) => this == novels ? l10n.libraryTitle : label(l10n);

  static LibraryMode? fromRaw(String? raw) {
    for (final m in values) {
      if (m.rawValue == raw) return m;
    }
    return null;
  }

  /// Anime and Movies & TV (the `media` table). Novels have their own tables and screens.
  bool get isMedia => this == anime || this == moviesTV;

  /// The tint as an icon on the app background: the Novels gold is darkened on light backgrounds.
  Color tint(Palette palette, {required bool dark}) => switch (this) {
        manga => palette.primary,
        anime => const Color(0xFFFF2D55),
        moviesTV => const Color(0xFFAF52DE),
        novels => dark ? YorinColors.novelsAccent : YorinColors.novelsAccentTextLight,
      };
}

/// The settings the mode store keeps, under the names iOS uses.
abstract final class ModeSettingKeys {
  static const mediaEnabled = BoolKey('media_enabled', SettingKind.bool, true, synced: false);
  static const novelsEnabled = BoolKey('novels_enabled', SettingKind.bool, false, synced: false);
  static const mode = StringKey('media_mode', SettingKind.string, 'manga', synced: false);
  static const hiddenModes = StringsKey('media_hidden_modes', SettingKind.strings, [], synced: false);
}

/// The four switches of Settings > Modes as the flags behind them. Pure, so the mapping is tested without a store.
///
/// - Manga is on while it is not hidden.
/// - Anime and Movies & TV are on while the media feature is on and they are not hidden.
/// - Books is on while its feature switch is on.
/// - One mode always stays on.
@immutable
class ModeFlags {
  const ModeFlags({required this.media, required this.novels, this.hidden = const {}});

  final bool media;
  final bool novels;
  final Set<LibraryMode> hidden;

  bool isOn(LibraryMode mode) => switch (mode) {
        LibraryMode.manga => !hidden.contains(LibraryMode.manga),
        LibraryMode.anime || LibraryMode.moviesTV => media && !hidden.contains(mode),
        LibraryMode.novels => novels && !hidden.contains(LibraryMode.novels),
      };

  List<LibraryMode> get onModes => [for (final m in LibraryMode.values) if (isOn(m)) m];

  /// False for the last switch that is on.
  bool canTurnOff(LibraryMode mode) => !isOn(mode) || onModes.length > 1;

  /// Anime or Movies & TV is on (iOS `isMediaOn`).
  bool get isMediaOn => isOn(LibraryMode.anime) || isOn(LibraryMode.moviesTV);

  /// The "Anime, Movies & TV" feature switch (What's new, the media showcase): on turns both modes on, off turns
  /// both off. Null when that would leave no mode on (iOS `settingMedia(on:)`).
  ModeFlags? settingMedia({required bool on}) {
    if (!on && !onModes.any((m) => m != LibraryMode.anime && m != LibraryMode.moviesTV)) return null;
    return ModeFlags(
      media: on,
      novels: novels,
      hidden: on ? ({...hidden}..removeAll(const {LibraryMode.anime, LibraryMode.moviesTV})) : hidden,
    );
  }

  ModeFlags _copy({bool? media, bool? novels, Set<LibraryMode>? hidden}) =>
      ModeFlags(media: media ?? this.media, novels: novels ?? this.novels, hidden: hidden ?? this.hidden);

  /// The flags with leftovers of the old "Show in the chip" list resolved.
  ModeFlags get normalized {
    var next = this;
    if (next.novels && next.hidden.contains(LibraryMode.novels)) {
      next = next._copy(novels: false, hidden: {...next.hidden}..remove(LibraryMode.novels));
    }
    if (next.media && !next.isOn(LibraryMode.anime) && !next.isOn(LibraryMode.moviesTV)) {
      next = next._copy(media: false);
    }
    if (next.onModes.isEmpty) next = next._copy(hidden: {...next.hidden}..remove(LibraryMode.manga));
    return next;
  }

  /// The flags after switching [mode], or null when that would leave no mode on. Nothing is deleted: a mode that
  /// is turned off only stops showing.
  ModeFlags? setting(LibraryMode mode, {required bool on}) {
    if (isOn(mode) == on) return this;
    if (!on && !canTurnOff(mode)) return null;
    final hidden = {...this.hidden};
    var media = this.media;
    var novels = this.novels;
    switch (mode) {
      case LibraryMode.manga:
        on ? hidden.remove(LibraryMode.manga) : hidden.add(LibraryMode.manga);
      case LibraryMode.novels:
        novels = on;
        if (on) hidden.remove(LibraryMode.novels);
      case LibraryMode.anime || LibraryMode.moviesTV:
        final other = mode == LibraryMode.anime ? LibraryMode.moviesTV : LibraryMode.anime;
        if (on) {
          // Turning the feature on for one leaves the other as it was off.
          if (!media) hidden.add(other);
          media = true;
          hidden.remove(mode);
        } else {
          hidden.add(mode);
          // Both off: the feature switch goes off with them.
          if (!ModeFlags(media: media, novels: novels, hidden: hidden).isOn(other)) media = false;
        }
    }
    return ModeFlags(media: media, novels: novels, hidden: hidden);
  }

  @override
  bool operator ==(Object other) =>
      other is ModeFlags &&
      other.media == media &&
      other.novels == novels &&
      other.hidden.length == hidden.length &&
      other.hidden.containsAll(hidden);

  @override
  int get hashCode => Object.hash(media, novels, Object.hashAllUnordered(hidden));
}

@immutable
class ModeState {
  const ModeState({this.flags = const ModeFlags(media: true, novels: false), this.stored = LibraryMode.manga});

  final ModeFlags flags;

  /// The mode picked last; read [mode] for the one in effect.
  final LibraryMode stored;

  /// The modes the switch offers.
  List<LibraryMode> get visible => flags.onModes;

  /// Whether the switch shows: more than one mode is on.
  bool get switchable => visible.length > 1;

  /// The mode in effect: the stored one while it is on, else Manga, else the first mode that is on.
  LibraryMode get mode => flags.isOn(stored) ? stored : (visible.isEmpty ? LibraryMode.manga : visible.first);
}

class ModeNotifier extends Notifier<ModeState> {
  @override
  ModeState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const ModeState();
    final subscription = store.changes.listen((name) {
      if (const {'media_enabled', 'novels_enabled', 'media_mode', 'media_hidden_modes'}.contains(name)) {
        state = _load();
      }
    });
    ref.onDispose(subscription.cancel);
    return _load();
  }

  ModeState _load() {
    final store = ref.read(settingsStoreProvider).value!;
    final hidden = {
      for (final name in store.get(ModeSettingKeys.hiddenModes)) ?LibraryMode.fromRaw(name),
    };
    final flags = ModeFlags(
      media: store.get(ModeSettingKeys.mediaEnabled),
      novels: store.get(ModeSettingKeys.novelsEnabled),
      hidden: hidden,
    ).normalized;
    return ModeState(flags: flags, stored: LibraryMode.fromRaw(store.get(ModeSettingKeys.mode)) ?? LibraryMode.manga);
  }

  /// Switches mode; false (and nothing changes) when the mode is off or already current.
  bool select(LibraryMode mode) {
    if (!state.flags.isOn(mode) || mode == state.mode) return false;
    state = ModeState(flags: state.flags, stored: mode);
    unawaited(ref.read(settingsStoreProvider).value?.set(ModeSettingKeys.mode, mode.rawValue));
    return true;
  }

  /// Switching modes from the chip, the ⌃⌘1-4 shortcuts and What's new (iOS `MediaModeSwitch.select`): [select],
  /// with the selection haptic when the mode changed.
  bool switchTo(LibraryMode mode) {
    final changed = select(mode);
    if (changed) Haptics.play(HapticEvent.selection);
    return changed;
  }

  /// The "Anime, Movies & TV" switch (iOS `setMediaOn`); false when it would leave no mode on.
  bool setMediaOn(bool on) {
    final next = state.flags.settingMedia(on: on);
    if (next == null) return false;
    _apply(next);
    return true;
  }

  /// Turns [mode] on or off through [ModeFlags]; false when it is the last one on.
  bool setOn(LibraryMode mode, bool on) {
    final next = state.flags.setting(mode, on: on);
    if (next == null) return false;
    _apply(next);
    return true;
  }

  void _apply(ModeFlags next) {
    state = ModeState(flags: next, stored: state.stored);
    final store = ref.read(settingsStoreProvider).value;
    if (store != null) {
      unawaited(store.set(ModeSettingKeys.mediaEnabled, next.media));
      unawaited(store.set(ModeSettingKeys.novelsEnabled, next.novels));
      unawaited(store.set(ModeSettingKeys.hiddenModes, [for (final m in next.hidden) m.rawValue]..sort()));
    }
  }
}

final modeProvider = NotifierProvider<ModeNotifier, ModeState>(ModeNotifier.new);

/// Library counts per mode for the switch's menu ("12 in library"). Manga is filled by the library screen; media
/// and Books builders override [libraryModeCountsProvider] when their data lands.
final libraryModeCountsProvider = Provider<Map<LibraryMode, int>>((ref) => const {});
