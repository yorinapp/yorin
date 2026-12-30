/// "Select sources" (iOS `PreMigrationView`, J2K's `PreMigrationController`): the first page of every migration. Which
/// sources to search and in what order (switches and drag handles, a menu with all, none, pinned and enabled), saved
/// for next time; for a batch the carry-over options too. Then "Search N sources" starts the search.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../../data/settings/setting_keys.dart' show BoolKey;
import '../browse/browse_prefs.dart';
import '../browse/source_sections.dart';
import '../settings/settings_providers.dart' show stringSettingProvider;
import '../settings/widgets/settings_controls.dart' show SettingsSegmented;
import 'migration_logic.dart';
import 'sheet_frame.dart';
import 'source_widgets.dart';

class PreMigrationScreen extends ConsumerStatefulWidget {
  const PreMigrationScreen({super.key, this.excluding, this.batchCount, this.onExtraQuery, required this.onStart});

  /// The series' own source, left out of the list.
  final int? excluding;

  /// For a batch: how many series. The batch's options are set here too.
  final int? batchCount;

  /// Android's "Additional keywords" of a batch, called with the text just before [onStart].
  final ValueChanged<String>? onExtraQuery;

  /// Called with the enabled sources, in order.
  final void Function(List<MangaSource> sources) onStart;

  @override
  ConsumerState<PreMigrationScreen> createState() => _PreMigrationScreenState();
}

class _PreMigrationScreenState extends ConsumerState<PreMigrationScreen> {
  late List<MigrationSourceEntry> _entries;
  final _extra = TextEditingController();

  @override
  void dispose() {
    _extra.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _entries = MigrationSourceOrder.entries(
      sources: ref.read(sourcesProvider),
      saved: ref.read(stringSettingProvider(BrowseKeys.migrationSources)),
      hidden: ref.read(hiddenSourcesProvider),
      languages: ref.read(filterLanguagesProvider),
      excluding: widget.excluding,
    );
  }

  int get _enabledCount => _entries.where((e) => e.enabled).length;

  void _setAll(bool enabled) => setState(() {
    for (final e in _entries) {
      e.enabled = enabled;
    }
  });

  /// Enables exactly the sources [test] picks and moves them to the top, as J2K does.
  void _match(bool Function(MangaSource) test) => setState(() {
    for (final e in _entries) {
      e.enabled = test(e.source);
    }
    _entries = [..._entries.where((e) => e.enabled), ..._entries.where((e) => !e.enabled)];
  });

  void _start() {
    ref.read(stringSettingProvider(BrowseKeys.migrationSources).notifier).set(MigrationSourceOrder.encode(_entries));
    widget.onExtraQuery?.call(_extra.text);
    widget.onStart([
      for (final e in _entries)
        if (e.enabled) e.source,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final icons = ref.watch(sourceIconsProvider);
    final pinned = ref.read(pinnedSourcesProvider);
    final hidden = ref.read(hiddenSourcesProvider);
    final batch = widget.batchCount;
    final count = _enabledCount;
    final sources = l10n.browseSourcesCount(count);
    return InlineTitlePage(
      title: l10n.browseSelectSources,
      trailing: YorinMenuButton(
        semanticLabel: l10n.browseSelectionMenu,
        entries: () => [
          YorinMenuAction(label: l10n.browseBatchSelectAll, icon: CupertinoIcons.checkmark_circle, onTap: () => _setAll(true)),
          YorinMenuAction(label: l10n.browseSelectNone, icon: CupertinoIcons.circle, onTap: () => _setAll(false)),
          YorinMenuAction(label: l10n.browseMatchPinned, icon: CupertinoIcons.pin, onTap: () => _match((s) => pinned.contains('${s.id}'))),
          YorinMenuAction(label: l10n.browseMatchEnabled, icon: CupertinoIcons.eye, onTap: () => _match((s) => !hidden.contains('${s.id}'))),
        ],
        child: SizedBox(width: 44, height: 44, child: Icon(CupertinoIcons.ellipsis_circle, color: palette.primary)),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: _entries.isEmpty
                  ? Center(
                      child: EmptyStateView(icon: CupertinoIcons.compass, title: l10n.browseNoOtherSources, message: l10n.browseNoOtherSourcesMessage),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(top: Spacing.m, bottom: Spacing.xxl).plusBottomInset(context),
                      children: [
                        GroupedSection(
                          header: l10n.browseSourcesToSearch,
                          footer: batch == null ? l10n.browseSourcesToSearchFooter : l10n.browseSourcesToSearchBatchFooter,
                          separatorIndent: Spacing.l + 30 + Spacing.m,
                          children: [
                            ReorderableList(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _entries.length,
                              onReorderItem: (from, to) => setState(() => _entries.insert(to, _entries.removeAt(from))),
                              itemBuilder: (context, index) => _row(context, index, icons),
                            ),
                          ],
                        ),
                        if (batch != null) ..._batchOptions(context),
                        if (batch != null && defaultTargetPlatform == TargetPlatform.android) ..._androidOptions(context),
                      ],
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, MediaQuery.paddingOf(context).bottom + Spacing.l),
              child: GestureDetector(
                onTap: count == 0 ? null : _start,
                child: Opacity(
                  opacity: count == 0 ? 0.5 : 1,
                  child: Container(
                    height: 50,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                    child: Text(
                      batch == null ? l10n.browseSearchSourcesButton(sources) : l10n.browseFindSeriesOnSources(batch, sources),
                      style: IosType.body.bold.copyWith(color: palette.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int index, Map<int, SourceIconData> icons) {
    final palette = context.palette;
    final entry = _entries[index];
    final source = entry.source;
    return Container(
      key: ValueKey(source.id),
      color: palette.card(dark: context.isDark),
      padding: const EdgeInsets.only(left: Spacing.l, top: 6, bottom: 6),
      child: Row(
        children: [
          SourceIconView(name: source.name, lang: source.lang, size: 30, data: icons[source.id]),
          const SizedBox(width: Spacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(source.name, style: IosType.body.copyWith(color: palette.onSurface)),
                Text(sourceSubtitle(source), style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          CupertinoSwitch(value: entry.enabled, activeTrackColor: palette.primary, onChanged: (on) => setState(() => entry.enabled = on)),
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
              child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: palette.secondaryText),
            ),
          ),
        ],
      ),
    );
  }

  /// Android's batch options (`MigrationConfigScreenSheet`): additional keywords, hide entries, advanced search.
  List<Widget> _androidOptions(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    Widget toggle(String title, String? subtitle, BoolKey key) => SwitchRow(
      title: title,
      subtitle: subtitle,
      value: ref.watch(boolPrefProvider(key)),
      onChanged: (on) => ref.read(boolPrefProvider(key).notifier).set(on),
    );
    return [
      GroupedSection(
        footer: l10n.browseMigrationExtraKeywordsFooter,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
            child: CupertinoTextField.borderless(
              controller: _extra,
              placeholder: l10n.browseMigrationExtraKeywords,
              padding: const EdgeInsets.symmetric(vertical: Spacing.s),
              style: IosType.body.copyWith(color: palette.onSurface),
              textInputAction: TextInputAction.done,
            ),
          ),
        ],
      ),
      GroupedSection(
        children: [
          toggle(l10n.browseMigrationHideUnmatched, null, BrowseKeys.migrationHideUnmatched),
          toggle(l10n.browseMigrationHideWithoutUpdates, l10n.browseMigrationHideWithoutUpdatesFooter, BrowseKeys.migrationHideWithoutUpdates),
        ],
      ),
      GroupedSection(
        footer: l10n.browseMigrationEnhancedWarning,
        children: [
          toggle(l10n.browseMigrationDeepSearch, l10n.browseMigrationDeepSearchFooter, BrowseKeys.migrationDeepSearch),
          toggle(l10n.browseMigrationPrioritizeByChapters, l10n.browseMigrationPrioritizeByChaptersFooter, BrowseKeys.migrationPrioritizeByChapters),
        ],
      ),
    ];
  }

  /// iOS `BatchMigrationOptionsSections`: what to carry over, then Migrate or Copy.
  List<Widget> _batchOptions(BuildContext context) {
    final l10n = context.l10n;
    final flags = MigrationFlags(ref.watch(intSettingProvider(BrowseKeys.migrateFlags)));
    final notifier = ref.read(intSettingProvider(BrowseKeys.migrateFlags).notifier);
    final replace = ref.watch(boolPrefProvider(BrowseKeys.migrateReplace));
    return [
      GroupedSection(
        header: l10n.browseCarryOver,
        children: [
          SwitchRow(
            title: l10n.browseCarryChapters,
            value: flags.has(MigrationFlags.chapters),
            onChanged: (on) => notifier.set(flags.toggled(MigrationFlags.chapters, on).flags),
          ),
          SwitchRow(
            title: l10n.browseCarryCategories,
            value: flags.has(MigrationFlags.categories),
            onChanged: (on) => notifier.set(flags.toggled(MigrationFlags.categories, on).flags),
          ),
          SwitchRow(
            title: l10n.browseCarryTracking,
            value: flags.has(MigrationFlags.tracking),
            onChanged: (on) => notifier.set(flags.toggled(MigrationFlags.tracking, on).flags),
          ),
        ],
      ),
      GroupedSection(
        footer: replace ? l10n.browseMigrateReplaceFooter : l10n.browseMigrateCopyFooter,
        children: [
          Semantics(
            label: l10n.browseWhenMigrating,
            child: SettingsSegmented<bool>(
              value: replace,
              options: [(true, l10n.browseMigrate), (false, l10n.browseCopy)],
              onChanged: (v) => ref.read(boolPrefProvider(BrowseKeys.migrateReplace).notifier).set(v),
            ),
          ),
          // iOS: only with Migrate; Copy keeps the old entries, so their downloads stay.
          if (replace)
            SwitchRow(
              title: l10n.browseDeleteOldDownloads,
              value: ref.watch(boolPrefProvider(BrowseKeys.migrateDeleteDownloads)),
              onChanged: (on) => ref.read(boolPrefProvider(BrowseKeys.migrateDeleteDownloads).notifier).set(on),
            ),
        ],
      ),
    ];
  }
}
