import '../library/library_modes.dart' show LibraryMode, modeProvider;
import 'package:cupertino_ui/cupertino_ui.dart';
import '../../app/social_features.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../browse/browse_prefs.dart';
import '../sources/source_widgets.dart' show stethoscopeIcon;
import '../habits/habit_settings.dart';
import '../library/library_settings.dart';
import '../recents/library_update/library_updater.dart';
import '../recents/library_update/update_notifications.dart';
import '../details/chapter_swipe.dart' show ChapterSwipeAction;
import '../recents/library_update/update_rules.dart';
import '../stremio/ui/import_ui.dart';
import 'background_schedule.dart';
import 'library_sections.dart';
import 'library_update_categories_screen.dart';
import 'settings_destinations.dart';
import 'smart_categories.dart';
import 'settings_format.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// J2K's Library settings: display defaults and library updates (iOS `LibrarySettingsView`).
class LibrarySettingsScreen extends ConsumerWidget {
  const LibrarySettingsScreen({super.key});

  static const stalledDayChoices = [14, 30, 60, 90];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lib = ref.watch(librarySettingsProvider);
    final libNotifier = ref.read(librarySettingsProvider.notifier);
    final ready = ref.watch(settingsStoreProvider).hasValue;
    bool flag(BoolKey k) => ref.watch(boolSettingProvider(k));
    Future<void> setFlag(BoolKey k, bool v) => ref.read(boolSettingProvider(k).notifier).set(v);
    final sections = ref.watch(librarySectionsProvider);
    final habits = ref.watch(stalledProvider);
    final interval = ref.watch(intSettingProvider(SettingKeys.libraryUpdateInterval));
    final restrictions = ref.watch(stringsSettingProvider(SettingKeys.libraryUpdateRestrictions)).toSet();
    final device = ref.watch(stringsSettingProvider(SettingKeys.libraryUpdateDeviceRestrictions)).toSet();
    final included = ref.watch(stringsSettingProvider(includedCategoriesKey)).toSet();
    final excluded = ref.watch(stringsSettingProvider(excludedCategoriesKey)).toSet();
    final lastUpdate = ref.watch(doubleSettingProvider(SettingKeys.lastLibraryUpdate));
    final updater = ref.watch(libraryUpdaterProvider);
    final healthOn = flag(AppSettingKeys.sourceHealthChecks);
    // Update categories, smart update, "What gets updated" and source health describe the manga library update: the
    // Anime, Movies & TV and Books updates have none of them, so those modes hide them (Android `SettingsLibraryScreen`).
    final manga = ref.watch(modeProvider).mode == LibraryMode.manga;

    Future<void> reschedule({int? hours, bool? health}) => ref.read(backgroundScheduleProvider).reschedule(
      intervalHours: hours ?? interval,
      healthChecks: health ?? healthOn,
    );

    final accent = context.palette.readableAccent(settingsCardColor(context));
    final l10n = context.l10n;
    final lastText = lastUpdate > 0
        ? l10n.settingsLibraryLastUpdated(
            relativeTime(DateTime.fromMillisecondsSinceEpoch((lastUpdate * 1000).round()), l10n: l10n),
          )
        : l10n.settingsLibraryNeverUpdated;

    return SettingsPage(
      title: l10n.settingsSectionLibrary,
      children: [
        SettingsGroup(
          header: l10n.settingsLibraryDisplayHeader,
          hasLeading: false,
          children: [
            SettingsPickerRow<LibraryLayout>(
              title: l10n.settingsLibraryLayout,
              value: lib.layout,
              options: [for (final l in LibraryLayout.values) (l, l.title)],
              onChanged: libNotifier.setLayout,
            ),
            SettingsPickerRow<int>(
              title: l10n.settingsLibraryUnreadBadge,
              value: lib.unreadBadge,
              options: [(0, l10n.settingsLibraryBadgeHide), (1, l10n.settingsLibraryUnreadDot), (2, l10n.settingsLibraryUnreadCount)],
              onChanged: libNotifier.setUnreadBadge,
            ),
            SettingsSwitchRow(title: l10n.settingsLibraryDownloadBadge, value: lib.downloadBadge, onChanged: libNotifier.setDownloadBadge),
            SettingsSwitchRow(
              title: l10n.settingsLibraryTrackerStatusBadge,
              value: habits.statusBadges,
              onChanged: ready ? (on) => setFlag(HabitKeys.statusBadges, on) : null,
            ),
            SettingsValueRow(
              title: l10n.settingsLibrarySections,
              value: sections.summaryIn(l10n),
              onTap: () => pushSettingsPage(context, l10n.settingsLibrarySections, const LibrarySectionsScreen()),
            ),
            SettingsValueRow(
              title: l10n.settingsCategories,
              value: smartCategoriesSummary(ref.watch(smartCategoryStoreProvider), l10n),
              onTap: () => openSettingsDestination(context, ref, SettingsDestination.smartCategories),
            ),
            SettingsPickerRow<CategoryLayout>(
              title: l10n.settingsLibraryCategoryLayout,
              value: lib.categoryLayout,
              options: [for (final c in CategoryLayout.values) (c, c.title)],
              onChanged: libNotifier.setCategoryLayout,
            ),
            SettingsSwitchRow(title: l10n.settingsLibraryShowNumberOfItems, value: lib.itemCounts, onChanged: libNotifier.setItemCounts),
            SettingsPickerRow<bool>(
              title: l10n.settingsLibraryCategoryHeader,
              value: lib.stickyHeaders,
              options: [(true, l10n.settingsLibraryHeaderStick), (false, l10n.settingsLibraryHeaderScrollAway)],
              onChanged: libNotifier.setStickyHeaders,
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          footer: l10n.settingsLibraryEnglishTitlesFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsLibraryEnglishTitles,
              value: flag(AppSettingKeys.englishTitles),
              onChanged: ready ? (on) => setFlag(AppSettingKeys.englishTitles, on) : null,
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          footer: l10n.settingsLibrarySuggestionsFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsLibrarySuggestions,
              value: flag(AppSettingKeys.suggestions),
              onChanged: ready ? (on) => setFlag(AppSettingKeys.suggestions, on) : null,
            ),
            if (flag(AppSettingKeys.suggestions)) ...[
              SettingsSwitchRow(
                title: l10n.settingsLibrarySuggestionsFromSource,
                value: flag(AppSettingKeys.suggestionsFromSource),
                onChanged: ready ? (on) => setFlag(AppSettingKeys.suggestionsFromSource, on) : null,
              ),
              SettingsSwitchRow(
                title: l10n.settingsLibrarySuggestionsRecommended,
                value: flag(AppSettingKeys.suggestionsRecommended),
                onChanged: ready ? (on) => setFlag(AppSettingKeys.suggestionsRecommended, on) : null,
              ),
            ],
          ],
        ),
        SettingsGroup(
          header: l10n.settingsLibraryStalledHeader,
          hasLeading: false,
          footer: l10n.settingsLibraryStalledFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsLibraryMarkStalled,
              value: habits.stalledEnabled,
              onChanged: ready ? (on) => ref.read(stalledProvider.notifier).setEnabled(on) : null,
            ),
            SettingsSwitchRow(
              title: l10n.settingsLibraryScoreAndNotes,
              value: flag(AppSettingKeys.personalRows),
              onChanged: ready ? (on) => setFlag(AppSettingKeys.personalRows, on) : null,
            ),
            SettingsSwitchRow(
              title: l10n.settingsLibraryReadingTime,
              value: flag(AppSettingKeys.seriesStatsRow),
              onChanged: ready ? (on) => setFlag(AppSettingKeys.seriesStatsRow, on) : null,
            ),
            if (habits.stalledEnabled)
              SettingsPickerRow<int>(
                title: l10n.settingsLibraryNotReadFor,
                value: stalledDayChoices.contains(habits.stalledDays) ? habits.stalledDays : 30,
                options: [for (final d in stalledDayChoices) (d, l10n.settingsLibraryDays(d))],
                onChanged: ref.read(stalledProvider.notifier).setDays,
              ),
          ],
        ),
        // Android's Behavior group: what a swipe on a chapter row does (the iPhone app's swipes are fixed).
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsGroup(
            header: l10n.settingsLibraryBehaviorHeader,
            hasLeading: false,
            children: [
              for (final (key, title, fallback) in [
                (AppSettingKeys.chapterSwipeLeft, l10n.settingsLibrarySwipeLeft, ChapterSwipeAction.toggleBookmark),
                (AppSettingKeys.chapterSwipeRight, l10n.settingsLibrarySwipeRight, ChapterSwipeAction.toggleRead),
              ])
                SettingsPickerRow<ChapterSwipeAction>(
                  title: title,
                  value: ChapterSwipeAction.parse(ref.watch(stringSettingProvider(key)), fallback),
                  options: [
                    (ChapterSwipeAction.disabled, l10n.settingsLibrarySwipeDisabled),
                    (ChapterSwipeAction.toggleBookmark, l10n.readerBookmark),
                    (ChapterSwipeAction.toggleRead, l10n.detailsMarkAsRead),
                    (ChapterSwipeAction.download, l10n.detailsDownload),
                  ],
                  onChanged: (action) => ref.read(stringSettingProvider(key).notifier).set(action.raw),
                ),
            ],
          ),
        SettingsGroup(
          header: l10n.settingsLibraryAddingHeader,
          hasLeading: false,
          footer: l10n.settingsLibraryDuplicatesFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsLibraryWarnDuplicates,
              value: flag(AppSettingKeys.warnDuplicatesOnAdd),
              onChanged: ready ? (on) => setFlag(AppSettingKeys.warnDuplicatesOnAdd, on) : null,
            ),
          ],
        ),
        const StremioImportSettingsSection(),
        SettingsGroup(
          header: l10n.settingsLibraryUpdatesHeader,
          hasLeading: false,
          footer: [
            lastText,
            l10n.settingsLibraryUpdatesFooter(defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'other'),
          ].join(' '),
          children: [
            SettingsPickerRow<int>(
              title: l10n.settingsLibraryAutomaticUpdates,
              value: libraryUpdateIntervals.contains(interval) ? interval : libraryUpdateIntervals.first,
              options: [for (final h in {...libraryUpdateIntervals, interval}.toList()..sort()) (h, libraryIntervalTitle(h, l10n: l10n))],
              onChanged: (hours) async {
                await ref.read(intSettingProvider(SettingKeys.libraryUpdateInterval).notifier).set(hours);
                await reschedule(hours: hours);
              },
            ),
            SettingsSwitchRow(
              title: l10n.settingsLibraryOnlyOnWifi,
              value: device.contains('wifi'),
              onChanged: (on) => ref
                  .read(stringsSettingProvider(SettingKeys.libraryUpdateDeviceRestrictions).notifier)
                  .set(on ? [...device, 'wifi'] : [for (final d in device) if (d != 'wifi') d]),
            ),
            if (manga)
              SettingsValueRow(
                title: l10n.settingsLibraryUpdateCategories,
                value: LibraryUpdateCategoriesScreen.summary(included, excluded, l10n),
                onTap: () => pushSettingsPage(context, l10n.settingsLibraryCategoriesToUpdate, const LibraryUpdateCategoriesScreen()),
              ),
            if (manga)
              // Predict next release time is Android's (`MANGA_OUTSIDE_RELEASE_PERIOD`).
              for (final r in UpdateRestriction.values)
                if (r != UpdateRestriction.outsideReleasePeriod || defaultTargetPlatform == TargetPlatform.android)
                  SettingsSwitchRow(
                    title: r.title,
                    value: restrictions.contains(r.raw),
                    onChanged: (on) => ref
                        .read(stringsSettingProvider(SettingKeys.libraryUpdateRestrictions).notifier)
                        .set(on ? [...restrictions, r.raw] : [for (final x in restrictions) if (x != r.raw) x]),
                  ),
            // `Label("What gets updated", systemImage: "list.bullet.rectangle")` in a NavigationLink: the symbol in
            // the accent, no tile.
            if (manga)
              SettingsLabelRow(
                title: l10n.settingsWhatGetsUpdated,
                leading: Icon(CupertinoIcons.list_bullet_below_rectangle, size: 22, color: accent),
                chevron: true,
                onTap: () => openSettingsDestination(context, ref, SettingsDestination.libraryUpdatePreview),
              ),
            SettingsSwitchRow(
              title: l10n.settingsLibraryRefreshDetails,
              value: flag(SettingKeys.libraryUpdateRefreshDetails),
              onChanged: (on) => setFlag(SettingKeys.libraryUpdateRefreshDetails, on),
            ),
            SettingsButtonRow(
              title: l10n.settingsLibraryUpdateNow,
              onTap: updater.isRunning
                  ? null
                  : () {
                      ref.read(updateNotifierProvider).requestPermission();
                      updater.start();
                    },
            ),
          ],
        ),
        if (manga)
          SettingsGroup(
            header: l10n.settingsSourceHealth,
            hasLeading: false,
            footer: l10n.settingsLibrarySourceHealthFooter,
            children: [
              SettingsSwitchRow(
                title: l10n.settingsLibraryDailyHealthCheck,
                value: healthOn,
                onChanged: ready
                    ? (on) async {
                        await setFlag(AppSettingKeys.sourceHealthChecks, on);
                        await reschedule(health: on);
                      }
                    : null,
              ),
              SettingsLabelRow(
                title: l10n.settingsSourceHealth,
                leading: Icon(stethoscopeIcon, size: 22, color: accent),
                chevron: true,
                onTap: () => openSettingsDestination(context, ref, SettingsDestination.sourceHealth),
              ),
            ],
          ),
        // The Friends build's Library home switches (Arena, Cards), last as on iOS.
        ?ref.watch(socialFeaturesProvider)?.librarySettingsSection(),
      ],
    );
  }
}

/// The stalled-series settings as the habits store keeps them (`library_stalled_enabled`, `library_stalled_days`).
/// The library reads `library_stalled_days` as 0 for off, so turning stalled off also writes 0 and turning it on
/// writes 30 when the days are 0.
class StalledState {
  const StalledState({this.stalledEnabled = true, this.stalledDays = 30, this.statusBadges = true});
  final bool stalledEnabled;
  final int stalledDays;
  final bool statusBadges;
}

class StalledNotifier extends Notifier<StalledState> {
  @override
  StalledState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const StalledState();
    final names = {HabitKeys.stalledEnabled.name, HabitKeys.stalledDays.name, HabitKeys.statusBadges.name};
    final sub = store.changes.where(names.contains).listen((_) => state = _read());
    ref.onDispose(sub.cancel);
    return _read();
  }

  StalledState _read() {
    final s = ref.read(settingsStoreProvider).value!;
    return StalledState(
      stalledEnabled: s.get(HabitKeys.stalledEnabled) && s.get(HabitKeys.stalledDays) > 0,
      stalledDays: s.get(HabitKeys.stalledDays),
      statusBadges: s.get(HabitKeys.statusBadges),
    );
  }

  Future<void> setEnabled(bool on) async {
    final s = ref.read(settingsStoreProvider).value;
    if (s == null) return;
    await s.set(HabitKeys.stalledEnabled, on);
    final days = s.get(HabitKeys.stalledDays);
    if (!on) await s.set(HabitKeys.stalledDays, 0);
    if (on && days <= 0) await s.set(HabitKeys.stalledDays, 30);
  }

  Future<void> setDays(int days) async => ref.read(settingsStoreProvider).value?.set(HabitKeys.stalledDays, days);
}

final stalledProvider = NotifierProvider<StalledNotifier, StalledState>(StalledNotifier.new);
