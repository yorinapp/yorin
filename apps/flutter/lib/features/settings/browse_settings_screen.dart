import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../sources/manga_source.dart';
import '../../sources/media/media_providers.dart' show installedMediaSourcesProvider;
import '../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../novels/browse/novel_hub.dart' show novelInstalledSortedProvider;
import '../stremio/data/stremio_hub.dart' show stremioHubProvider;
import '../../sources/mihon/mihon_sources.dart' show enabledContentWarningsProvider, mihonEnabledProvider;
import '../browse/browse_prefs.dart';
import '../../sources/mihon/content_warnings.dart';
import 'browse_layout.dart' show BrowseStyle, browseLayoutActionsProvider;
import 'settings_destinations.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// J2K's Browse settings: the style, what Browse › Sources shows, global search scope, listing display and hidden
/// sources; Manage sources opens Settings › Sources (iOS `BrowseSettingsView`).
class BrowseSettingsScreen extends ConsumerWidget {
  const BrowseSettingsScreen({super.key});

  /// The stored Browse styles.
  static const styles = {'traditional', 'modern'};

  /// What a Browse style shows, for its picker's accessibility hint.
  static String? styleSummary(String style, L10n l10n) => switch (style) {
    'traditional' => l10n.settingsBrowseTraditionalSummary,
    'modern' => l10n.settingsBrowseModernSummary,
    _ => null,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final ready = ref.watch(settingsStoreProvider).hasValue;
    final style = ref.watch(stringSettingProvider(AppSettingKeys.browseStyle));
    final onlyPinned = ref.watch(boolSettingProvider(SettingKeys.onlySearchPinned));
    final asList = ref.watch(boolSettingProvider(SettingKeys.browseAsList));
    final getMore = ref.watch(boolSettingProvider(BrowseKeys.showGetMore));
    final everyType = ref.watch(boolSettingProvider(BrowseKeys.everyTypeAsTabs));
    final hiddenIds = ref.watch(hiddenSourcesProvider);
    // iOS `hiddenSources`: the hidden sources of every kind (manga, media, book) and hidden add-ons, by Browse's key.
    final seen = <String>{};
    final hidden = <({String key, String name})>[
      for (final s in ref.watch(installedSourcesProvider)) (key: '${s.id}', name: '${s.name} (${s.lang.toUpperCase()})'),
      for (final s in ref.watch(installedMediaSourcesProvider).value ?? const <InstalledMediaSource>[])
        (key: '${s.id}', name: s.entry.name),
      for (final a in ref.watch(stremioHubProvider).addons) (key: a.key, name: a.name),
      for (final p in ref.watch(novelInstalledSortedProvider)) (key: '${p.id}', name: p.name),
    ].where((s) => hiddenIds.contains(s.key) && seen.add(s.key)).toList();
    Future<void> setFlag(BoolKey k, bool v) => ref.read(boolSettingProvider(k).notifier).set(v);
    final currentStyle = styles.contains(style) ? style : 'traditional';
    final l10n = context.l10n;

    return SettingsPage(
      title: l10n.settingsSectionBrowse,
      children: [
        SettingsGroup(
          header: l10n.settingsBrowseStyle,
          hasLeading: false,
          footer: l10n.settingsBrowseStyleFooter,
          children: [
            BrowseStylePicker(
              value: currentStyle,
              onChanged: (v) => ref.read(browseLayoutActionsProvider).setStyle(BrowseStyle.fromRaw(v)),
            ),
            // iOS `Label("Customize Browse", systemImage: "slider.horizontal.3")` in a NavigationLink: the symbol in
            // the accent, no tile.
            SettingsLabelRow(
              title: l10n.settingsCustomizeBrowse,
              leading: Icon(CupertinoIcons.slider_horizontal_3, size: 22, color: palette.readableAccent(settingsCardColor(context))),
              chevron: true,
              onTap: () => openSettingsDestination(context, ref, SettingsDestination.customizeBrowse),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsBrowseGlobalSearch,
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsBrowseOnlyPinned,
              value: onlyPinned,
              onChanged: ready ? (on) => setFlag(SettingKeys.onlySearchPinned, on) : null,
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsBrowseDisplayHeader,
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsBrowseSourcesAsList,
              value: asList,
              onChanged: ready ? (on) => setFlag(SettingKeys.browseAsList, on) : null,
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsBrowseHiddenSources,
          hasLeading: false,
          children: [
            if (hidden.isEmpty)
              SettingsRow(
                title: l10n.settingsNone,
                titleColor: settingsSecondaryLabel(context),
                chevron: false,
              ),
            for (final source in hidden)
              SettingsRow(
                // iOS `source.displayName`: "MangaDex (EN)".
                title: source.name,
                chevron: false,
                trailing: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 32),
                  onPressed: () => ref.read(sourcePrefsProvider).setKeysHidden([source.key], false),
                  child: Text(l10n.settingsBrowseShowSource, style: TextStyle(color: palette.primary)),
                ),
              ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsBrowseSourcesInBrowse,
          hasLeading: false,
          footer: l10n.settingsBrowseSourcesInBrowseFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsBrowseGetMore,
              subtitle: l10n.settingsBrowseGetMoreSubtitle,
              value: getMore,
              onChanged: ready ? (on) => setFlag(BrowseKeys.showGetMore, on) : null,
            ),
            SettingsSwitchRow(
              title: l10n.settingsBrowseEveryTypeTabs,
              subtitle: l10n.settingsBrowseEveryTypeTabsSubtitle,
              value: everyType,
              onChanged: ready ? (on) => setFlag(BrowseKeys.everyTypeAsTabs, on) : null,
            ),
          ],
        ),
        // Native Settings › Browse › Extensions: which content warnings extensions may have, on this device's APK
        // extensions (Android).
        if (ref.watch(mihonEnabledProvider)) _ContentWarningGroup(ready: ready),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsRow(
              title: l10n.settingsBrowseManageSources,
              subtitle: l10n.settingsBrowseManageSourcesSubtitle,
              onTap: () => openSettingsDestination(context, ref, SettingsDestination.sources),
            ),
          ],
        ),
      ],
    );
  }
}

/// iOS `BrowseStylePicker`: Traditional and Modern side by side as small drawings of each page, the picked one
/// outlined in the accent, with a radio check and the name under each.
class BrowseStylePicker extends StatelessWidget {
  const BrowseStylePicker({super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = settingsSecondaryLabel(context);
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    Widget option(String style, String title) {
      final selected = value == style;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: title,
          hint: BrowseSettingsScreen.styleSummary(style, context.l10n),
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (selected) return;
              HapticFeedback.selectionClick();
              onChanged(style);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 92,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    foregroundDecoration: ShapeDecoration(
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: selected ? palette.primary : palette.onSurface.withValues(alpha: 0.1),
                          width: selected ? 2.5 : 1,
                          strokeAlign: BorderSide.strokeAlignInside,
                        ),
                      ),
                    ),
                    child: _StyleThumbnail(style: style),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                      size: 20,
                      color: selected ? palette.primary : secondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      title,
                      style: base.copyWith(fontSize: 15, height: 20 / 15, letterSpacing: -0.23, fontWeight: FontWeight.w600, color: palette.onSurface),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          option('traditional', context.l10n.settingsBrowseTraditional),
          const SizedBox(width: 12),
          option('modern', context.l10n.settingsBrowseModern),
        ],
      ),
    );
  }
}

/// A miniature of a Browse style (iOS `StyleThumbnail`).
class _StyleThumbnail extends StatelessWidget {
  const _StyleThumbnail({required this.style});

  final String style;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ink = palette.onSurface.withValues(alpha: 0.16);
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12));
    Widget box(double w, double h, Color color, double radius) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)));
    final Widget content = style == 'modern'
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 40,
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(6)),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [palette.primary.withValues(alpha: 0.85), palette.primary.withValues(alpha: 0.35)],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerLeft, child: box(40, 5, ink, 2.5)),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    box(18, 27, i == 0 ? palette.primary.withValues(alpha: 0.5) : ink, 3),
                  ],
                ],
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var row = 0; row < 5; row++) ...[
                if (row > 0) const SizedBox(height: 7),
                Row(
                  children: [
                    box(14, 14, row == 0 ? palette.primary.withValues(alpha: 0.7) : ink, 3),
                    const SizedBox(width: 6),
                    box(row.isEven ? 54 : 42, 5, ink, 2.5),
                    const Spacer(),
                    box(18, 7, palette.primary.withValues(alpha: 0.35), 3.5),
                  ],
                ),
              ],
            ],
          );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: context.isDark ? 0.3 : 0.06), blurRadius: 4, offset: const Offset(0, 2))],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: ColoredBox(
          color: palette.background,
          // The drawing overflows the tile at the bottom, as on iOS (clipped by the rounded tile).
          child: OverflowBox(
            alignment: Alignment.topLeft,
            maxHeight: double.infinity,
            child: Padding(padding: const EdgeInsets.all(10), child: content),
          ),
        ),
      ),
    );
  }
}

/// Native `SettingsBrowseScreen`'s Extensions group: `enabledContentWarnings` (Safe, Mixed, 18+) and
/// `applyContentWarningsToInstalled`, with the info line. An extension whose warning is off is hidden from the lists of
/// available extensions and, while "also apply to installed" is on, does not load.
class _ContentWarningGroup extends ConsumerWidget {
  const _ContentWarningGroup({required this.ready});

  final bool ready;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final enabled = ref.watch(enabledContentWarningsProvider);
    final apply = ref.watch(boolSettingProvider(SettingKeys.applyContentWarningsToInstalled));
    Future<void> toggle(String warning, bool on) {
      final next = {...enabled};
      on ? next.add(warning) : next.remove(warning);
      return ref
          .read(stringsSettingProvider(SettingKeys.enabledContentWarnings).notifier)
          .set([for (final w in ContentWarnings.all) if (next.contains(w)) w]);
    }

    return SettingsGroup(
      header: l10n.settingsBrowseAllowedWarnings,
      hasLeading: false,
      footer: l10n.settingsBrowseWarningsInfo,
      children: [
        SettingsSwitchRow(
          title: l10n.settingsBrowseWarningSafe,
          value: enabled.contains(ContentWarnings.safe),
          onChanged: ready ? (on) => toggle(ContentWarnings.safe, on) : null,
        ),
        SettingsSwitchRow(
          title: l10n.settingsBrowseWarningMixed,
          value: enabled.contains(ContentWarnings.mixed),
          onChanged: ready ? (on) => toggle(ContentWarnings.mixed, on) : null,
        ),
        SettingsSwitchRow(
          title: l10n.settingsBrowseWarningNsfw,
          value: enabled.contains(ContentWarnings.nsfw),
          onChanged: ready ? (on) => toggle(ContentWarnings.nsfw, on) : null,
        ),
        SettingsSwitchRow(
          title: l10n.settingsBrowseApplyWarningsToInstalled,
          subtitle: l10n.settingsBrowseApplyWarningsToInstalledSubtitle,
          value: apply,
          onChanged: ready
              ? (on) => ref.read(boolSettingProvider(SettingKeys.applyContentWarningsToInstalled).notifier).set(on)
              : null,
        ),
      ],
    );
  }
}
