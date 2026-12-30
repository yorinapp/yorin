/// J2K's Downloads settings (port of `DownloadSettingsView.swift`, `RollingDownloadsSection`, `QueueDownloadsSection`
/// and `DownloadStorageSection`): rolling downloads, storage used, new chapters (with its category picker), download
/// ahead while reading, the Up next queue, and deleting after reading. The CBZ option and the per-source limits are
/// new on this platform.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/background.dart' show scheduleQueueDownloads;
import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/downloads/chapter_download_logic.dart';
import '../../data/downloads/download_settings.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'download_storage_section.dart';
import 'downloads_screen.dart';

/// A settings row that picks one of [choices]: SwiftUI's `Picker` in a `Form`, the value in the accent with ⌃⌄ and
/// a menu ([SettingsPickerRow]).
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({super.key, required this.title, required this.value, required this.choices, required this.onChanged, this.subtitle});

  final String title;
  final T value;
  final List<(T, String)> choices;
  final ValueChanged<T> onChanged;
  final String? subtitle;

  @override
  Widget build(BuildContext context) =>
      SettingsPickerRow<T>(title: title, subtitle: subtitle, value: value, options: choices, onChanged: onChanged);
}

/// Reschedules the overnight Up next run (iOS `QueueDownloads.schedule()`). Tests override it.
final queueDownloadsSchedulerProvider =
    Provider<Future<void> Function({required bool enabled, required bool onlyWhileCharging})>(
      (ref) => scheduleQueueDownloads,
    );

class DownloadSettingsScreen extends ConsumerWidget {
  const DownloadSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool flag(SettingKey<bool> key) => ref.watch(boolSettingProvider(key));
    int number(SettingKey<int> key) => ref.watch(intSettingProvider(key));
    Future<void> setFlag(SettingKey<bool> key, bool v) => ref.read(boolSettingProvider(key).notifier).set(v);
    Future<void> setNumber(SettingKey<int> key, int v) => ref.read(intSettingProvider(key).notifier).set(v);

    final ahead = number(DownloadKeys.downloadAhead);
    final slots = number(SettingKeys.removeAfterReadSlots);
    final rolling = RollingDownloads.current(downloadAhead: ahead, removeAfterReadSlots: slots);
    final newChapters = flag(SettingKeys.downloadNewChapters);
    final days = number(DownloadKeys.deleteAfterDays);
    final queueEnabled = flag(DownloadKeys.queueEnabled);
    final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];

    // iOS `.onChange(of: options.enabled)` and `.onChange(of: options.onlyWhileCharging)` reschedule the overnight
    // run as soon as either switch changes.
    Future<void> setQueue(SettingKey<bool> key, bool v) async {
      final enabled = key == DownloadKeys.queueEnabled ? v : queueEnabled;
      final charging = key == DownloadKeys.queueOnlyWhileCharging ? v : flag(DownloadKeys.queueOnlyWhileCharging);
      final schedule = ref.read(queueDownloadsSchedulerProvider);
      await setFlag(key, v);
      await schedule(enabled: enabled, onlyWhileCharging: charging);
    }

    Future<void> applyRolling(RollingDownloads r) async {
      if (ahead != r.downloadAhead) await setNumber(DownloadKeys.downloadAhead, r.downloadAhead);
      if (slots != r.removeAfterReadSlots) await setNumber(SettingKeys.removeAfterReadSlots, r.removeAfterReadSlots);
    }

    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.libraryDownloads,
      children: [
        SettingsGroup(
          children: [
            SettingsRow(
              title: l10n.downloadsManager,
              icon: CupertinoIcons.tray_arrow_down_fill,
              symbol: 'tray.and.arrow.down.fill',
              color: CupertinoColors.systemBlue,
              onTap: () => pushSettingsPage(context, l10n.libraryDownloads, const DownloadsScreen()),
            ),
          ],
        ),
        SettingsGroup(
          footer: l10n.downloadsRollingFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.downloadsRolling,
              subtitle: rolling?.summary ?? l10n.commonOff,
              icon: CupertinoIcons.arrow_2_circlepath,
              symbol: 'arrow.2.circlepath',
              // SwiftUI's `.teal` on iOS 26 (CupertinoColors.systemTeal is the paler pre-iOS 15 teal).
              color: const Color(0xFF00C3D0),
              value: rolling != null,
              onChanged: (on) async {
                if (on) {
                  await applyRolling(RollingDownloads.enabling(downloadAhead: ahead, removeAfterReadSlots: slots));
                } else {
                  await setNumber(DownloadKeys.downloadAhead, RollingDownloads.offDownloadAhead);
                  await setNumber(SettingKeys.removeAfterReadSlots, RollingDownloads.offRemoveAfterReadSlots);
                }
              },
            ),
            if (rolling != null) ...[
              // iOS: `Stepper { LabeledContent("Keep ahead", value: "2 unread") }`.
              SettingsStepperRow(
                title: l10n.downloadsKeepAhead,
                detail: l10n.downloadsUnreadCount(rolling.ahead),
                value: rolling.ahead,
                min: RollingDownloads.aheadRange.min,
                max: RollingDownloads.aheadRange.max,
                onChanged: (v) => applyRolling(rolling.copyWith(ahead: v)),
              ),
              SettingsStepperRow(
                title: l10n.downloadsDeleteBehind,
                detail: RollingDownloads.behindText(rolling.behind),
                value: rolling.behind,
                min: RollingDownloads.behindRange.min,
                max: RollingDownloads.behindRange.max,
                onChanged: (v) => applyRolling(rolling.copyWith(behind: v)),
              ),
            ],
          ],
        ),
        const DownloadStorageSection(),
        SettingsGroup(
          header: l10n.recentsNewChapters,
          footer: l10n.downloadsNewChaptersFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.downloadsNewChapters,
              value: newChapters,
              onChanged: (v) => setFlag(SettingKeys.downloadNewChapters, v),
            ),
            if (newChapters) ...[
              SettingsRow(
                title: l10n.libraryOptionsTabCategories,
                detail: categorySummary(
                  l10n: l10n,
                  included: ref.watch(stringsSettingProvider(DownloadKeys.newChapterCategories)).toSet(),
                  excluded: ref.watch(stringsSettingProvider(DownloadKeys.newChapterExcluded)).toSet(),
                  categories: categories,
                ),
                onTap: () => pushSettingsPage(context, l10n.libraryOptionsTabCategories, const AutoDownloadCategoriesScreen()),
              ),
              SettingsSwitchRow(
                title: l10n.downloadsOnlyOnWifi,
                value: flag(DownloadKeys.newChaptersOnlyOnWifi),
                onChanged: (v) => setFlag(DownloadKeys.newChaptersOnlyOnWifi, v),
              ),
              SettingsSwitchRow(
                title: l10n.downloadsNewUnreadOnly,
                subtitle: l10n.downloadsNewUnreadOnlyInfo,
                value: flag(DownloadKeys.newChaptersUnreadOnly),
                onChanged: (v) => setFlag(DownloadKeys.newChaptersUnreadOnly, v),
              ),
            ],
          ],
        ),
        SettingsGroup(
          header: l10n.downloadsWhileReading,
          footer: l10n.downloadsWhileReadingFooter,
          children: [
            ChoiceRow<int>(
              title: l10n.downloadsAhead,
              value: ahead,
              choices: [(0, l10n.commonOff), for (var i = 1; i <= 3; i++) (i, l10n.downloadsNextUnread(i))],
              onChanged: (v) => setNumber(DownloadKeys.downloadAhead, v),
            ),
            if (ahead > 0)
              SettingsSwitchRow(
                title: l10n.downloadsOnlyOnWifi,
                value: flag(DownloadKeys.downloadAheadOnlyOnWifi),
                onChanged: (v) => setFlag(DownloadKeys.downloadAheadOnlyOnWifi, v),
              ),
          ],
        ),
        SettingsGroup(
          header: l10n.downloadsQueueHeader,
          footer: l10n.downloadsQueueFooter(defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'other'),
          children: [
            SettingsSwitchRow(
              title: l10n.downloadsQueueAhead,
              value: queueEnabled,
              onChanged: (v) => setQueue(DownloadKeys.queueEnabled, v),
            ),
            if (queueEnabled) ...[
              ChoiceRow<int>(
                title: l10n.downloadsChaptersPerSeries,
                value: number(DownloadKeys.queueCount),
                choices: [for (final c in DownloadKeys.queueCountChoices) (c, '$c')],
                onChanged: (v) => setNumber(DownloadKeys.queueCount, v),
              ),
              SettingsSwitchRow(
                title: l10n.downloadsOnlyOnWifi,
                value: flag(DownloadKeys.queueOnlyOnWifi),
                onChanged: (v) => setFlag(DownloadKeys.queueOnlyOnWifi, v),
              ),
              SettingsSwitchRow(
                title: l10n.downloadsOnlyWhileCharging,
                value: flag(DownloadKeys.queueOnlyWhileCharging),
                onChanged: (v) => setQueue(DownloadKeys.queueOnlyWhileCharging, v),
              ),
            ],
          ],
        ),
        // Not on the iPhone (iOS `DownloadSettingsView` has no format or concurrency options).
        if (defaultTargetPlatform != TargetPlatform.iOS)
        SettingsGroup(
          header: l10n.downloadsFormat,
          footer: l10n.downloadsFormatFooter,
          children: [
            SettingsSwitchRow(
              title: l10n.downloadsSaveAsCbz,
              value: flag(DownloadKeys.saveAsCbz),
              onChanged: (v) => setFlag(DownloadKeys.saveAsCbz, v),
            ),
            ChoiceRow<int>(
              title: l10n.downloadsSourcesAtOnce,
              value: number(DownloadKeys.parallelSources),
              choices: [for (var i = 1; i <= 6; i++) (i, '$i')],
              onChanged: (v) => setNumber(DownloadKeys.parallelSources, v),
            ),
            ChoiceRow<int>(
              title: l10n.downloadsPagesAtOnce,
              value: number(DownloadKeys.parallelPages),
              choices: [for (var i = 1; i <= 8; i++) (i, '$i')],
              onChanged: (v) => setNumber(DownloadKeys.parallelPages, v),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.downloadsDeleteChapters,
          footer: days > 0 ? l10n.downloadsDeleteDaysFooter : null,
          children: [
            SettingsSwitchRow(
              title: l10n.downloadsWhenMarkedRead,
              value: flag(SettingKeys.removeAfterMarkedAsRead),
              onChanged: (v) => setFlag(SettingKeys.removeAfterMarkedAsRead, v),
            ),
            ChoiceRow<int>(
              title: l10n.downloadsAfterReading,
              value: slots,
              choices: [
                (-1, l10n.downloadsDisabled),
                (0, l10n.downloadsLastReadChapter),
                (1, l10n.downloadsSecondToLast),
                (2, l10n.downloadsThirdToLast),
                (3, l10n.downloadsFourthToLast),
                (4, l10n.downloadsFifthToLast),
              ],
              onChanged: (v) => setNumber(SettingKeys.removeAfterReadSlots, v),
            ),
            // Android's "Excluded categories" (`remove_exclude_categories`): titles there keep their read chapters.
            if (defaultTargetPlatform == TargetPlatform.android)
              SettingsRow(
                title: l10n.downloadsExcludedCategories,
                detail: _excludedSummary(ref.watch(stringsSettingProvider(DownloadKeys.removeExcludeCategoryNames)), categories),
                onTap: () => pushSettingsPage(context, l10n.downloadsExcludedCategories, const RemoveExcludedCategoriesScreen()),
              ),
            ChoiceRow<int>(
              title: l10n.downloadsDaysAfterReading,
              value: days,
              choices: [for (final d in DownloadKeys.cleanupDayChoices) (d, cleanupTitle(d))],
              onChanged: (v) => setNumber(DownloadKeys.deleteAfterDays, v),
            ),
            if (days > 0)
              SettingsSwitchRow(
                title: l10n.downloadsKeepBookmarked,
                value: flag(DownloadKeys.cleanupKeepsBookmarked),
                onChanged: (v) => setFlag(DownloadKeys.cleanupKeepsBookmarked, v),
              ),
          ],
        ),
      ],
    );
  }
}

/// The default category, then the user's, as ids and names.
List<({String id, String name})> categoryChoices(List<CategoryRecord> categories, {L10n? l10n}) => [
  (id: '${CategoryRecord.defaultId}', name: (l10n ?? currentL10n()).libraryDefaultCategory),
  for (final c in categories)
    if (c.id != null && c.id != CategoryRecord.defaultId) (id: '${c.id}', name: c.name),
];

/// Not chosen, included, excluded, not chosen.
({Set<String> included, Set<String> excluded}) cycleCategory(String id, Set<String> included, Set<String> excluded) {
  final inc = {...included};
  final exc = {...excluded};
  if (inc.contains(id)) {
    inc.remove(id);
    exc.add(id);
  } else if (exc.contains(id)) {
    exc.remove(id);
  } else {
    inc.add(id);
  }
  return (included: inc, excluded: exc);
}

String categorySummary({
  required Set<String> included,
  required Set<String> excluded,
  required List<CategoryRecord> categories,
  L10n? l10n,
}) {
  final s = l10n ?? currentL10n();
  final names = {for (final c in categoryChoices(categories, l10n: s)) c.id: c.name};
  final include = [for (final id in included) ?names[id]]..sort();
  final exclude = [for (final id in excluded) ?names[id]]..sort();
  final parts = [include.isEmpty ? s.downloadsCategoriesAll : include.join(', ')];
  if (exclude.isNotEmpty) parts.add(s.downloadsCategoriesNot(exclude.join(', ')));
  return parts.join('; ');
}

/// J2K's include / exclude category picker for new chapter downloads: tap to include, tap again to exclude, again to
/// clear. With nothing included, every category is.
class AutoDownloadCategoriesScreen extends ConsumerWidget {
  const AutoDownloadCategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
    final included = ref.watch(stringsSettingProvider(DownloadKeys.newChapterCategories)).toSet();
    final excluded = ref.watch(stringsSettingProvider(DownloadKeys.newChapterExcluded)).toSet();
    Widget icon(String id) {
      if (excluded.contains(id)) {
        return Icon(CupertinoIcons.minus_circle_fill, color: CupertinoColors.systemRed, semanticLabel: context.l10n.downloadsExcluded);
      }
      if (included.contains(id)) return Icon(CupertinoIcons.checkmark_circle_fill, color: palette.primary, semanticLabel: context.l10n.downloadsIncluded);
      return Icon(CupertinoIcons.circle, color: palette.secondaryText, semanticLabel: context.l10n.downloadsNotChosen);
    }

    return SettingsPage(
      title: context.l10n.libraryOptionsTabCategories,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.downloadsCategoriesFooter,
          children: [
            for (final choice in categoryChoices(categories, l10n: context.l10n))
              SettingsRow(
                title: choice.name,
                trailing: icon(choice.id),
                onTap: () async {
                  final next = cycleCategory(choice.id, included, excluded);
                  await ref.read(stringsSettingProvider(DownloadKeys.newChapterCategories).notifier).set(next.included.toList()..sort());
                  await ref.read(stringsSettingProvider(DownloadKeys.newChapterExcluded).notifier).set(next.excluded.toList()..sort());
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// The names of the categories kept by "Excluded categories", or null when none is.
String? _excludedSummary(List<String> names, List<CategoryRecord> categories) {
  final shown = [
    for (final n in names)
      if (n.isEmpty) currentL10n().libraryDefaultCategory else if (categories.any((c) => c.name == n)) n,
  ]..sort();
  return shown.isEmpty ? null : shown.join(', ');
}

/// Android's "Excluded categories" picker: the categories whose titles keep their read chapters when "Delete after
/// reading" runs (several can be ticked).
class RemoveExcludedCategoriesScreen extends ConsumerWidget {
  const RemoveExcludedCategoriesScreen({super.key});

  /// [chosen] with [name] added or removed.
  static List<String> toggled(List<String> chosen, String name) =>
      chosen.contains(name) ? [for (final n in chosen) if (n != name) n] : [...chosen, name]..sort();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
    final chosen = ref.watch(stringsSettingProvider(DownloadKeys.removeExcludeCategoryNames));
    return SettingsPage(
      title: context.l10n.downloadsExcludedCategories,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [
            for (final choice in categoryChoices(categories, l10n: context.l10n))
              Builder(builder: (context) {
                // The default category is kept as the empty name.
                final key = choice.id == '${CategoryRecord.defaultId}' ? '' : choice.name;
                final on = chosen.contains(key);
                return SettingsRow(
                  title: choice.name,
                  trailing: Icon(
                    on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                    color: on ? palette.primary : palette.secondaryText,
                    semanticLabel: on ? context.l10n.downloadsExcluded : context.l10n.downloadsNotChosen,
                  ),
                  onTap: () => ref.read(stringsSettingProvider(DownloadKeys.removeExcludeCategoryNames).notifier).set(toggled(chosen, key)),
                );
              }),
          ],
        ),
      ],
    );
  }
}
