/// Settings › Source languages (iOS `SourceLanguagesView`, board sc-i-languages): your languages in order, how a
/// multi-language source opens, "Show every language", and the languages to add with how many sources each has.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../domain/sources/source_language_groups.dart';
import '../../l10n/l10n.dart';
import '../browse/browse_prefs.dart';
import '../browse/source_sections.dart' show languageName, sortedLanguages;
import 'sheet_frame.dart' show SwitchRow;
import 'source_widgets.dart';
import 'sources_catalog.dart';
import 'sources_languages_sheet.dart' show commonSourceLanguages;

class SourceLanguagesScreen extends ConsumerStatefulWidget {
  const SourceLanguagesScreen({super.key});

  @override
  ConsumerState<SourceLanguagesScreen> createState() => _SourceLanguagesScreenState();
}

class _SourceLanguagesScreenState extends ConsumerState<SourceLanguagesScreen> {
  final _search = TextEditingController();
  var _editing = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// `all` is not a language of yours: multi-language sources always show.
  static bool _isMine(String code) => SourceLanguageGroups.code(code) != 'all';

  /// Stores your languages in [mine]'s order; `all` keeps its place at the end.
  Future<void> _store(List<String> mine) => ref.read(stringsSettingProvider(SettingKeys.enabledLanguages).notifier).set([
        ...mine,
        for (final c in ref.read(languageOrderProvider))
          if (!_isMine(c)) c,
      ]);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final mine = [for (final c in ref.watch(languageOrderProvider)) if (_isMine(c)) c];
    final counts = <String, int>{};
    for (final e in ref.watch(uniqueCatalogProvider)) {
      final code = SourceLanguageGroups.code(e.lang);
      if (code != 'all') counts.update(code, (n) => n + 1, ifAbsent: () => 1);
    }
    final chosen = {for (final c in mine) SourceLanguageGroups.code(c)};
    final seen = <String>{};
    final text = _search.text.trim().toLowerCase();
    final others = [
      for (final c in sortedLanguages([...ref.watch(offeredLanguagesProvider), ...commonSourceLanguages]))
        if (SourceLanguageGroups.code(c) case final code
            when code != 'all' && code != 'other' && !chosen.contains(code) && seen.add(code))
          if (text.isEmpty || languageName(c).toLowerCase().contains(text)) c,
    ];
    final secondary = secondaryLabel(context);
    final accent = palette.readableAccent(palette.background);

    Widget label(String title, {Widget? trailing}) => SourcesSectionLabel(title, trailing: trailing);
    Widget card(List<Widget> rows) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SourcesCard(children: rows));
    Widget row(String title, {String? detail, Widget? trailing}) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                      if (detail != null) Text(detail, style: IosType.caption.copyWith(color: secondary)),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        );

    Widget mineRow(int i) => KeyedSubtree(
          key: ValueKey(mine[i]),
          // `ReorderableList` draws no hairlines of its own.
          child: DecoratedBox(
            decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: palette.separator, width: 1 / 3))),
            child: row(
            languageName(mine[i]),
            detail: i == 0 ? l10n.browseOpensFirst : null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_editing)
                  Semantics(
                    button: true,
                    label: l10n.browseRemoveLanguage(languageName(mine[i])),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _store([...mine]..removeAt(i)),
                      child: const Padding(
                        padding: EdgeInsets.only(right: 12),
                        child: Icon(CupertinoIcons.minus_circle_fill, size: 22, color: CupertinoColors.systemRed),
                      ),
                    ),
                  ),
                ReorderableDragStartListener(index: i, child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: secondary)),
              ],
            ),
          ),
          ),
        );

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(middle: Text(l10n.browseSourceLanguagesTitle), backgroundColor: palette.background.withValues(alpha: 0.92), border: null),
      child: SafeArea(
        bottom: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(l10n.browseSourceLanguagesIntro, style: IosType.subheadline.copyWith(color: secondary)),
            ),
            label(
              l10n.browseYourLanguages,
              trailing: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _editing = !_editing),
                child: Text(_editing ? l10n.commonDone : l10n.browseEdit, style: IosType.footnote.semibold.copyWith(color: accent)),
              ),
            ),
            card([
              // The widgets list, not `ReorderableListView`: that one needs Material localizations.
              ReorderableList(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: mine.length,
                itemBuilder: (_, i) => mineRow(i),
                onReorderItem: (from, to) => _store(List.of(mine)
                  ..removeAt(from)
                  ..insert(to, mine[from])),
              ),
            ]),
            label(l10n.browseMultiLanguageSources),
            card([
              row(l10n.browseOpenIn, trailing: Text(l10n.browseFirstOfMine, style: IosType.subheadline.copyWith(color: secondary))),
              SwitchRow(
                title: l10n.browseShowEveryLanguage,
                subtitle: l10n.browseShowEveryLanguageDetail,
                value: ref.watch(showEveryLanguageProvider),
                onChanged: (on) => ref.read(boolPrefProvider(SettingKeys.showEveryLanguage).notifier).set(on),
              ),
            ]),
            label(l10n.browseAddLanguage),
            SearchFieldRow(controller: _search, placeholder: l10n.browseSearchLanguages, onChanged: (_) => setState(() {})),
            card([
              for (final code in others)
                SwitchRow(
                  title: languageName(code),
                  subtitle: counts[SourceLanguageGroups.code(code)] == null ? null : l10n.browseCountSources(counts[SourceLanguageGroups.code(code)]!),
                  value: false,
                  onChanged: (on) {
                    if (on) _store([...mine, code]);
                  },
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
