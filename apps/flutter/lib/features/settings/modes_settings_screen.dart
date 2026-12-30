import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/haptics.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../data/db/providers.dart';
import '../library/library_modes.dart';
import '../media_library/media_library_state.dart' show mediaKindsOf;
import 'settings_destinations.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import 'reader_destination.dart';
import '../../l10n/l10n.dart';

/// Settings › Modes: one switch per mode. Off hides a mode everywhere; what was added stays. One mode stays on
/// (iOS `ManageModesView`). [showsSettings] adds the per-mode settings under the switches.
class ModesSettingsScreen extends ConsumerWidget {
  const ModesSettingsScreen({super.key, this.showsSettings = true});

  final bool showsSettings;

  static IconData iconOf(LibraryMode mode) => switch (mode) {
    LibraryMode.manga => CupertinoIcons.book_fill,
    LibraryMode.anime => CupertinoIcons.play_rectangle_fill,
    LibraryMode.moviesTV => CupertinoIcons.film_fill,
    LibraryMode.novels => CupertinoIcons.book_solid, // iOS book.closed.fill
  };

  /// `MediaMode.systemImage`: the SF Symbol each mode's icon draws ([iconOf] stands in where the host can't).
  static String symbolOf(LibraryMode mode) => switch (mode) {
    LibraryMode.manga => 'book.fill',
    LibraryMode.anime => 'play.rectangle.fill',
    LibraryMode.moviesTV => 'film.fill',
    LibraryMode.novels => 'book.closed.fill',
  };

  /// The settings icon colour: `MediaMode.tint`, with the Books orange at full strength in both appearances.
  static Color iconColor(LibraryMode mode, Palette palette, {required bool dark}) =>
      mode == LibraryMode.novels ? YorinColors.novelsAccent : mode.tint(palette, dark: dark);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final state = ref.watch(modeProvider);
    final flags = state.flags;
    final counts = ref.watch(libraryModeCountsProvider);
    final l10n = context.l10n;

    // iOS `MediaModeStore.countLabel`: each mode's library count ("0 in library"), "On" until it is known.
    int? count(LibraryMode mode) {
      final known = counts[mode];
      if (known != null) return known;
      return switch (mode) {
        LibraryMode.manga => ref.watch(libraryProvider).value?.length,
        LibraryMode.anime || LibraryMode.moviesTV => ref
            .watch(mediaLibraryProvider)
            .value
            ?.where((l) => mediaKindsOf(mode).contains(l.media.kind))
            .length,
        LibraryMode.novels => ref.watch(novelLibraryProvider).value?.length,
      };
    }

    String subtitle(LibraryMode mode) {
      if (!flags.isOn(mode)) return l10n.commonOff;
      final n = count(mode);
      return n == null ? l10n.settingsOn : l10n.settingsModesInLibrary(n);
    }

    return SettingsPage(
      title: l10n.settingsModesTitle,
      children: [
        SettingsGroup(
          footer: l10n.settingsModesFooterSwitches,
          children: [
            for (final mode in LibraryMode.values)
              SettingsSwitchRow(
                systemLabel: true,
                title: mode.title,
                subtitle: subtitle(mode),
                icon: iconOf(mode),
                symbol: symbolOf(mode),
                color: iconColor(mode, palette, dark: dark),
                value: flags.isOn(mode),
                onChanged: flags.canTurnOff(mode)
                    ? (on) {
                        // `if store.setOn(mode, on) { Haptics.play(.selection) }`.
                        if (ref.read(modeProvider.notifier).setOn(mode, on)) Haptics.play(HapticEvent.selection);
                      }
                    : null,
              ),
          ],
        ),
        if (showsSettings)
          SettingsGroup(
            header: l10n.settingsTitle,
            footer: l10n.settingsModesSettingsFooter,
            children: [
              if (flags.isOn(LibraryMode.manga))
                SettingsRow(
                  title: l10n.settingsModesManga,
                  subtitle: l10n.settingsModesMangaSubtitle,
                  icon: iconOf(LibraryMode.manga),
                  symbol: symbolOf(LibraryMode.manga),
                  color: LibraryMode.manga.tint(palette, dark: dark),
                  onTap: () => openReaderSettings(context),
                ),
              if (flags.isOn(LibraryMode.anime) || flags.isOn(LibraryMode.moviesTV))
                SettingsRow(
                  title: l10n.settingsModesAnimeMoviesTv,
                  subtitle: l10n.settingsModesAnimeSubtitle,
                  icon: CupertinoIcons.play_rectangle_fill,
                  symbol: 'play.rectangle.fill',
                  color: CupertinoColors.systemPink,
                  onTap: () => openSettingsDestination(context, ref, SettingsDestination.watching),
                ),
              if (flags.isOn(LibraryMode.novels))
                SettingsRow(
                  title: l10n.settingsModesBooks,
                  subtitle: l10n.settingsModesBooksSubtitle,
                  icon: iconOf(LibraryMode.novels),
                  symbol: symbolOf(LibraryMode.novels),
                  color: iconColor(LibraryMode.novels, palette, dark: dark),
                  onTap: () => openSettingsDestination(context, ref, SettingsDestination.bookSources),
                ),
            ],
          ),
      ],
    );
  }
}
