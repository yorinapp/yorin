/// Settings > Library > Categories (iOS `SmartCategoriesView`): the stored categories (add, rename, reorder, delete,
/// show in the library), smart categories (switch each on or off, edit, reorder, delete) and whether Default hides
/// behind them. The editor has presets, rules and a live count of what would match.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../browse/swipe_actions.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/tokens.dart';
import '../browse/browse_prefs.dart';
import '../library/library_providers.dart';
import '../recents/library_update/library_updater.dart';
import 'smart_categories.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../l10n/l10n.dart';

class SmartCategoriesScreen extends ConsumerStatefulWidget {
  const SmartCategoriesScreen({super.key});

  @override
  ConsumerState<SmartCategoriesScreen> createState() => _SmartCategoriesScreenState();
}

class _SmartCategoriesScreenState extends ConsumerState<SmartCategoriesScreen> {
  final _newName = TextEditingController();

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  Future<String?> _askName(String title, String confirm, {String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CupertinoTextField(controller: controller, placeholder: context.l10n.settingsSmartName, autofocus: true),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(confirm),
          ),
        ],
      ),
    );
    controller.dispose();
    return name;
  }

  Future<void> _rename(CategoryRecord category) async {
    final id = category.id;
    final name = await _askName(context.l10n.settingsCategoriesRenameTitle, context.l10n.settingsCategoriesRename, initial: category.name);
    if (name == null || name.isEmpty || id == null || name == category.name) return;
    // The library update's include and exclude lists name categories, so they follow the rename.
    for (final key in [includedCategoriesKey, excludedCategoriesKey]) {
      final list = ref.read(stringsSettingProvider(key));
      if (list.contains(category.name)) {
        await ref.read(stringsSettingProvider(key).notifier).set([for (final n in list) n == category.name ? name : n]);
      }
    }
    ref.read(categoryRepositoryProvider).rename(id, name);
  }

  void _add(List<CategoryRecord> categories) {
    final name = _newName.text.trim();
    if (name.isEmpty || categories.any((c) => c.name.toLowerCase() == name.toLowerCase())) return;
    ref.read(categoryRepositoryProvider).create(name);
    _newName.clear();
    setState(() {});
  }

  void _openEditor(SmartCategory? category) {
    showPageSheet<void>(context, (_) => SmartCategoryEditor(category: category));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final categories = [
      for (final c in ref.watch(categoriesProvider).value ?? const <CategoryRecord>[])
        if (c.id != CategoryRecord.defaultId) c,
    ];
    final hidden = ref.watch(hiddenCategoryIdsProvider);
    final smart = ref.watch(smartCategoryStoreProvider);
    final context0 = ref.watch(libraryContextProvider);
    final repo = ref.read(categoryRepositoryProvider);
    final hideDefault = ref.watch(boolPrefProvider(SmartCategoryKeys.hideCoveredDefault));

    Widget visibility(int id) => CupertinoSwitch(
      value: !hidden.contains(id),
      activeTrackColor: palette.primary,
      onChanged: (on) => setCategoryHidden(ref, id, !on),
    );

    Widget handle(int index) => ReorderableDragStartListener(
      index: index,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: palette.secondaryText),
      ),
    );

    return SettingsPage(
      title: context.l10n.settingsCategories,
      children: [
        SettingsGroup(
          hasLeading: false,
          header: context.l10n.settingsCategories,
          footer: context.l10n.settingsCategoriesFooter,
          children: [
            SettingsRow(
              title: context.l10n.settingsDefaultCategory,
              icon: CupertinoIcons.tray_fill,
              color: CupertinoColors.systemGrey,
              chevron: false,
              trailing: visibility(CategoryRecord.defaultId),
            ),
          ],
        ),
        if (categories.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ReorderableList(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: categories.length,
                onReorderItem: (from, to) {
                  final ids = [for (final c in categories) ?c.id];
                  ids.insert(to, ids.removeAt(from));
                  repo.reorder(ids);
                },
                itemBuilder: (context, i) {
                  final c = categories[i];
                  final id = c.id ?? -1;
                  return Container(
                    key: ValueKey(id),
                    color: palette.surface,
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.only(left: Spacing.l),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.folder_fill, size: 18, color: palette.secondaryText),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 17, color: hidden.contains(id) ? palette.secondaryText : palette.onSurface),
                          ),
                        ),
                        visibility(id),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(36, 36),
                          onPressed: () => _rename(c),
                          child: Icon(CupertinoIcons.pencil, size: 18, color: palette.secondaryText),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(36, 36),
                          onPressed: () async {
                            final ok = await confirmSettingsAction(
                              context,
                              title: context.l10n.settingsCategoriesDeleteTitle(c.name),
                              message: context.l10n.settingsCategoriesDeleteMessage,
                              confirmLabel: context.l10n.commonDelete,
                            );
                            if (ok && c.id != null) repo.delete(c.id!);
                          },
                          child: const Icon(CupertinoIcons.trash, size: 18, color: CupertinoColors.systemRed),
                        ),
                        handle(i),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.m, Spacing.l, Spacing.l),
          child: DecoratedBox(
            decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                Expanded(
                  child: CupertinoTextField(
                    controller: _newName,
                    placeholder: context.l10n.settingsCategoriesNewPlaceholder,
                    decoration: null,
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 14),
                    style: TextStyle(fontSize: 17, color: palette.onSurface),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _add(categories),
                  ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  onPressed: _newName.text.trim().isEmpty ? null : () => _add(categories),
                  child: const Icon(CupertinoIcons.add_circled_solid, size: 26),
                ),
              ],
            ),
          ),
        ),
        SettingsGroup(
          hasLeading: false,
          header: context.l10n.settingsSmartCategories,
          footer:
              context.l10n.settingsSmartFooter(SmartCategory.marker),
          children: [
            for (final (i, c) in smart.indexed)
              // iOS `.accessibilityHint("Edits the smart category")` on the row's button.
              Semantics(
                key: ValueKey('smartCategory.row.${c.id}'),
                container: true,
                hint: context.l10n.settingsSmartEditHint,
                child: CupertinoListTile(
                backgroundColor: palette.surface,
                backgroundColorActivated: palette.onSurface.withValues(alpha: 0.08),
                title: Text(
                  c.displayName,
                  style: TextStyle(fontSize: 17, color: c.hidden ? palette.secondaryText : palette.onSurface),
                ),
                subtitle: Text(
                  SmartCategoryLogic.summary(c, sourceNames: context0.sourceNames, l10n: context.l10n),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.secondaryText),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CupertinoSwitch(
                      value: !c.hidden,
                      activeTrackColor: palette.primary,
                      onChanged: (on) => ref.read(smartCategoryStoreProvider.notifier).setHidden(c.id, !on),
                    ),
                    if (i > 0)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(32, 32),
                        onPressed: () => ref.read(smartCategoryStoreProvider.notifier).move(i, i - 1),
                        child: Icon(CupertinoIcons.arrow_up, size: 16, color: palette.secondaryText),
                      ),
                    if (i < smart.length - 1)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(32, 32),
                        onPressed: () => ref.read(smartCategoryStoreProvider.notifier).move(i, i + 2),
                        child: Icon(CupertinoIcons.arrow_down, size: 16, color: palette.secondaryText),
                      ),
                  ],
                ),
                onTap: () => _openEditor(c),
                ),
              ),
            SettingsButtonRow(
              title: context.l10n.settingsSmartNew,
              icon: CupertinoIcons.plus,
              color: CupertinoColors.systemGreen,
              onTap: () => _openEditor(null),
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          footer:
              context.l10n.settingsSmartHideDefaultFooter,
          children: [
            SettingsSwitchRow(
              title: context.l10n.settingsSmartHideDefault,
              value: hideDefault,
              onChanged: (on) => ref.read(boolPrefProvider(SmartCategoryKeys.hideCoveredDefault).notifier).set(on),
            ),
          ],
        ),
      ],
    );
  }
}

/// Creating or editing one smart category, with a live count of the series it would hold.
class SmartCategoryEditor extends ConsumerStatefulWidget {
  const SmartCategoryEditor({super.key, this.category});

  /// Null for a new one.
  final SmartCategory? category;

  @override
  ConsumerState<SmartCategoryEditor> createState() => _SmartCategoryEditorState();
}

class _SmartCategoryEditorState extends ConsumerState<SmartCategoryEditor> {
  late final SmartCategory _draft = widget.category?.copy() ?? SmartCategory(name: '');
  late final bool _isNew = widget.category == null;
  late final TextEditingController _name = TextEditingController(text: _draft.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave => _draft.name.trim().isNotEmpty && _draft.rules.isNotEmpty;

  void _save() {
    _draft.name = _draft.name.trim();
    ref.read(smartCategoryStoreProvider.notifier).save(_draft);
    // iOS `Haptics.play(.success)` on Save.
    HapticFeedback.successNotification();
    Navigator.of(context).pop();
  }

  SmartRule _newRule(SmartRuleKind kind, _Options options) => switch (kind) {
    SmartRuleKind.genreIs || SmartRuleKind.genreIsNot => SmartRule(kind, text: options.genres.firstOrNull ?? ''),
    SmartRuleKind.sourceIs => SmartRule(kind, value: options.sources.firstOrNull?.$1 ?? 0),
    SmartRuleKind.inCategory => SmartRule(kind, text: options.categories.firstOrNull ?? ''),
    _ => SmartRule(kind),
  };

  _Options _options() {
    final items = ref.read(libraryProvider).value ?? const <LibraryManga>[];
    final genres = <String, String>{};
    for (final item in items) {
      for (final genre in (item.manga.genre ?? '').split(',')) {
        final g = genre.trim();
        if (g.isNotEmpty) genres.putIfAbsent(g.toLowerCase(), () => g);
      }
    }
    final names = ref.read(libraryContextProvider).sourceNames;
    return _Options(
      genres: genres.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      sources: names.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => a.$2.compareTo(b.$2)),
      categories: [for (final c in ref.read(categoriesProvider).value ?? const <CategoryRecord>[]) if (c.id != CategoryRecord.defaultId) c.name],
    );
  }

  Future<void> _addRule() async {
    final options = _options();
    await showYorinMenu(context, [
      for (final k in SmartRuleKind.values)
        YorinMenuAction(label: k.titleIn(context.l10n), onTap: () => setState(() => _draft.rules.add(_newRule(k, options)))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final options = _options();
    final items = ref.watch(libraryProvider).value;
    final smartContext = ref.watch(smartRuleContextProvider);
    final matching = [
      for (final i in items ?? const <LibraryManga>[])
        if (SmartCategoryLogic.matches(i, _draft, smartContext)) i,
    ];
    final stalled = ref.watch(libraryContextProvider).stalledDays ?? 30;

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(_isNew ? context.l10n.settingsSmartNew : context.l10n.settingsSmartEdit),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _canSave ? _save : null,
          child: Text(context.l10n.commonSave, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
          children: [
            if (_isNew && _draft.rules.isEmpty)
              SettingsGroup(
                hasLeading: false,
                header: context.l10n.settingsSmartPresetHeader,
                children: [
                  for (final preset in SmartCategoryLogic.presets(stalledDays: stalled, l10n: context.l10n))
                    SettingsRow(
                      title: preset.name,
                      subtitle: SmartCategoryLogic.presetDescriptions(context.l10n)[preset.name],
                      chevron: false,
                      onTap: () => setState(() {
                        _draft.name = preset.name;
                        _name.text = preset.name;
                        _draft.matchAll = preset.matchAll;
                        _draft.rules = preset.rules;
                      }),
                    ),
                ],
              ),
            SettingsGroup(
              hasLeading: false,
              children: [
                CupertinoListTile(
                  backgroundColor: palette.surface,
                  title: CupertinoTextField(
                    controller: _name,
                    placeholder: context.l10n.settingsSmartName,
                    decoration: null,
                    padding: EdgeInsets.zero,
                    style: TextStyle(fontSize: 17, color: palette.onSurface),
                    onChanged: (v) => setState(() => _draft.name = v),
                  ),
                ),
                SettingsPickerRow<bool>(
                  title: context.l10n.settingsSmartMustMatch,
                  value: _draft.matchAll,
                  options: [(true, context.l10n.settingsSmartAllRules), (false, context.l10n.settingsSmartAnyRule)],
                  onChanged: (v) => setState(() => _draft.matchAll = v),
                ),
                SettingsSwitchRow(
                  title: context.l10n.settingsSmartShowInLibrary,
                  value: !_draft.hidden,
                  onChanged: (on) => setState(() => _draft.hidden = !on),
                ),
              ],
            ),
            SettingsGroup(
              hasLeading: false,
              header: context.l10n.settingsSmartRules,
              footer: context.l10n.settingsSmartRulesFooter,
              children: [
                for (final (i, rule) in _draft.rules.indexed)
                  _RuleRow(
                    key: ObjectKey(rule),
                    rule: rule,
                    options: options,
                    onChanged: () => setState(() {}),
                    onRemove: () => setState(() => _draft.rules.removeAt(i)),
                  ),
                // `Menu { … } label: { Label("Add rule", systemImage: "plus.circle") }`.
                SettingsLabelRow(
                  title: context.l10n.settingsSmartAddRule,
                  color: palette.readableAccent(settingsCardColor(context)),
                  leading: Icon(
                    CupertinoIcons.plus_circle,
                    size: 20,
                    color: palette.readableAccent(settingsCardColor(context)),
                  ),
                  onTap: _addRule,
                ),
              ],
            ),
            SettingsGroup(
              hasLeading: false,
              header: context.l10n.settingsSmartMatchesNow,
              children: [
                if (items == null)
                  const Padding(padding: EdgeInsets.all(16), child: CupertinoActivityIndicator())
                else if (matching.isEmpty)
                  SettingsRow(
                    title: _draft.rules.isEmpty ? context.l10n.settingsSmartAddRuleHint : context.l10n.settingsSmartNoMatches,
                    chevron: false,
                  )
                else ...[
                  SettingsRow(title: context.l10n.settingsSmartSeriesCount(matching.length), chevron: false),
                  for (final m in matching.take(5)) SettingsRow(title: m.manga.title, chevron: false),
                  if (matching.length > 5) SettingsRow(title: context.l10n.settingsSmartAndMore(matching.length - 5), chevron: false),
                ],
              ],
            ),
            if (!_isNew)
              SettingsGroup(
                hasLeading: false,
                children: [
                  SettingsButtonRow(
                    title: context.l10n.settingsSmartDelete,
                    destructive: true,
                    onTap: () async {
                      final ok = await confirmSettingsAction(
                        context,
                        title: context.l10n.settingsCategoriesDeleteTitle(_draft.name),
                        message: context.l10n.settingsCategoriesDeleteMessage,
                        confirmLabel: context.l10n.commonDelete,
                      );
                      if (!ok || !context.mounted) return;
                      await ref.read(smartCategoryStoreProvider.notifier).delete(_draft.id);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Options {
  const _Options({this.genres = const [], this.sources = const [], this.categories = const []});
  final List<String> genres;
  final List<(int, String)> sources;
  final List<String> categories;
}

/// One rule: what it checks and its value.
class _RuleRow extends StatelessWidget {
  const _RuleRow({super.key, required this.rule, required this.options, required this.onChanged, required this.onRemove});

  final SmartRule rule;
  final _Options options;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  List<String> _withCurrent(List<String> values, String current) =>
      current.isEmpty || values.contains(current) ? values : [current, ...values];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget parameter() {
      switch (rule.kind) {
        case SmartRuleKind.unreadAtLeast:
          return SettingsStepperRow(
            title: context.l10n.settingsSmartChapters(rule.value),
            value: rule.value,
            min: 1,
            max: 999,
            onChanged: (v) {
              rule.value = v;
              onChanged();
            },
          );
        case SmartRuleKind.updatedWithin:
        case SmartRuleKind.lastReadWithin:
        case SmartRuleKind.lastReadOlderThan:
          return SettingsStepperRow(
            title: context.l10n.settingsLibraryDays(rule.value),
            value: rule.value,
            min: 1,
            max: 365,
            onChanged: (v) {
              rule.value = v;
              onChanged();
            },
          );
        case SmartRuleKind.genreIs:
        case SmartRuleKind.genreIsNot:
          if (options.genres.isEmpty) {
            return CupertinoListTile(
              backgroundColor: palette.surface,
              title: CupertinoTextField(
                controller: TextEditingController(text: rule.text),
                placeholder: context.l10n.settingsSmartGenre,
                decoration: null,
                padding: EdgeInsets.zero,
                style: TextStyle(fontSize: 17, color: palette.onSurface),
                onChanged: (v) => rule.text = v,
              ),
            );
          }
          return SettingsPickerRow<String>(
            title: context.l10n.settingsSmartValue,
            value: rule.text,
            options: [for (final g in _withCurrent(options.genres, rule.text)) (g, g)],
            onChanged: (v) {
              rule.text = v;
              onChanged();
            },
          );
        case SmartRuleKind.sourceIs:
          final known = options.sources.any((s) => s.$1 == rule.value);
          return SettingsPickerRow<int>(
            title: context.l10n.settingsSmartValue,
            value: rule.value,
            options: [
              ...[for (final s in options.sources) (s.$1, s.$2)],
              if (!known) (rule.value, context.l10n.backupSourceFallback('${rule.value}')),
            ],
            onChanged: (v) {
              rule.value = v;
              onChanged();
            },
          );
        case SmartRuleKind.trackerStatus:
          return SettingsPickerRow<int>(
            title: context.l10n.settingsSmartValue,
            value: rule.value,
            options: [for (final s in SmartTrackStatus.values) (s.index, s.titleIn(context.l10n))],
            onChanged: (v) {
              rule.value = v;
              onChanged();
            },
          );
        case SmartRuleKind.sourceStatus:
          return SettingsPickerRow<int>(
            title: context.l10n.settingsSmartValue,
            value: rule.value,
            options: SmartRule.sourceStatuses(context.l10n),
            onChanged: (v) {
              rule.value = v;
              onChanged();
            },
          );
        case SmartRuleKind.inCategory:
          if (options.categories.isEmpty && rule.text.isEmpty) {
            return SettingsRow(title: context.l10n.settingsSmartNoCategories, chevron: false);
          }
          return SettingsPickerRow<String>(
            title: context.l10n.settingsSmartValue,
            value: rule.text,
            options: [for (final c in _withCurrent(options.categories, rule.text)) (c, c)],
            onChanged: (v) {
              rule.text = v;
              onChanged();
            },
          );
        case SmartRuleKind.hasUnread:
        case SmartRuleKind.downloaded:
          return const SizedBox.shrink();
      }
    }

    // iOS `.onDelete`: swipe the rule to remove it.
    return SwipeActionsRow(
      actions: [SwipeAction(label: context.l10n.commonDelete, color: CupertinoColors.systemRed, onTap: onRemove)],
      child: ColoredBox(
        color: settingsCardColor(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 10, Spacing.l, 0),
              child: Text(
                rule.kind.titleIn(context.l10n),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.onSurface),
              ),
            ),
            parameter(),
          ],
        ),
      ),
    );
  }
}
