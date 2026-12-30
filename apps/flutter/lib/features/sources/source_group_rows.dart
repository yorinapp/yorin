/// One row per source, whatever its languages, in the UI (iOS `SourceGroupRows.swift`): the rows of a list, the
/// language used last for each, the "EN ▾" switcher and the source page's title.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../data/settings/setting_keys.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../domain/sources/source_language_groups.dart';
import '../../domain/sources/source_rows.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/runtime/suwayomi/suwayomi_client.dart' show SuwayomiSource;
import '../browse/browse_prefs.dart';
import '../browse/media_browse_sources.dart' show onDeviceAnimeSourcesProvider;
import '../browse/source_sections.dart' show languageName;
import '../novels/browse/novel_hub.dart' show novelInstalledSortedProvider;
import 'source_languages_screen.dart';
import '../settings/browse_layout.dart' show BrowseLayout, BrowseSection;
import 'sources_catalog.dart';

/// The repository and package of everything installed, by source id.
final sourceOriginsProvider = Provider<Map<int, SourceOrigin>>((ref) {
  final origins = <int, SourceOrigin>{};
  for (final item in ref.watch(installedExtensionsProvider)) {
    final package = item.runtime == CatalogRuntime.mihon && item.mihon?.format == null ? item.pkg : null;
    for (final id in item.sourceIds) {
      origins[id] = SourceOrigin(repository: item.repository ?? '', package: package);
    }
  }
  return origins;
});

/// The language used last for each source, on this device: group id to language code.
final sourceLanguageMemoryProvider = Provider<Map<String, String>>((ref) => {
      for (final line in ref.watch(stringsSettingProvider(SettingKeys.sourceGroupLanguages)))
        if (line.lastIndexOf('\t') case final tab when tab > 0) line.substring(0, tab): line.substring(tab + 1),
    });

void rememberSourceLanguage(ProviderContainer container, String group, String lang) {
  final code = SourceLanguageGroups.code(lang);
  final known = container.read(sourceLanguageMemoryProvider);
  if (known[group] == code) return;
  final next = {...known, group: code};
  container.read(stringsSettingProvider(SettingKeys.sourceGroupLanguages).notifier).set([for (final e in next.entries) '${e.key}\t${e.value}']);
}

/// `ref.watch` of a widget or a provider.
typedef SourceWatch = T Function<T>(ProviderListenable<T> listenable);

/// The rows of [sources] under the Source languages setting.
List<SourceGroupRow<T>> watchSourceRows<T>(
  SourceWatch watch,
  List<T> sources, {
  required int Function(T) idOf,
  required String Function(T) nameOf,
  required String Function(T) langOf,
  Set<String> hidden = const {},
  Set<int> always = const {},
}) {
  final origins = watch(sourceOriginsProvider);
  final memory = watch(sourceLanguageMemoryProvider);
  return SourceGroupRow.make<T>(
    sources,
    idOf: idOf,
    nameOf: nameOf,
    langOf: langOf,
    originOf: (s) => s is SuwayomiSource ? SourceOrigin(repository: 'suwayomi:${s.serverId}') : origins[idOf(s)],
    hidden: hidden,
    languages: watch(languageOrderProvider),
    showEvery: watch(showEveryLanguageProvider),
    always: always,
    remembered: (group) => memory[group],
  );
}

/// Installed manga sources that aren't hidden, one row per source (Modern Browse and its Customize list).
final mangaSourceRowsProvider = Provider<List<SourceGroupRow<MangaSource>>>((ref) {
  return watchSourceRows<MangaSource>(
    ref.watch,
    ref.watch(browseSourcesProvider),
    idOf: (s) => s.id,
    nameOf: (s) => s.name,
    langOf: (s) => s.lang,
    hidden: ref.watch(hiddenSourcesProvider),
  );
});

/// The id a source's Modern shelf is stored under: the member [layout] already knows, else the smallest, so
/// switching the language keeps the shelf's place, visibility and Latest.
int shelfAnchor<T>(SourceGroupRow<T> row, BrowseLayout layout) {
  for (final id in row.ids) {
    final shelf = BrowseSection.sourceShelf(id);
    if (layout.visibility.containsKey(shelf) || layout.latestShelves.contains(shelf) || layout.order.contains(shelf)) return id;
  }
  return row.ids.reduce((a, b) => a < b ? a : b);
}

/// The language button of a tile whose selected source is [id]; null for a source in one language.
Widget? tileLanguageMenu<T>(
  BuildContext context,
  SourceGroupRow<T> row, {
  required int id,
  required int Function(T) idOf,
  required String Function(T) langOf,
}) {
  if (row.members.length < 2) return null;
  return SourceLanguageMenu<T>(
    row: row,
    selectedId: id,
    idOf: idOf,
    langOf: langOf,
    pick: (member) => rememberSourceLanguage(ProviderScope.containerOf(context, listen: false), row.id, langOf(member)),
  );
}

/// "English", or "12 languages".
String languageLine(BuildContext context, List<String> codes) =>
    codes.length == 1 ? languageName(codes.single) : context.l10n.browseLanguagesCount(codes.length);

/// Settings › Source languages.
void openSourceLanguages(BuildContext context) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const SourceLanguagesScreen()));

/// The "EN ▾" button of a source with several languages.
class SourceLanguageMenu<T> extends StatelessWidget {
  const SourceLanguageMenu({super.key, required this.row, required this.selectedId, required this.idOf, required this.langOf, required this.pick});
  final SourceGroupRow<T> row;
  final int selectedId;
  final int Function(T) idOf;
  final String Function(T) langOf;
  final void Function(T) pick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected = row.members.firstWhere((m) => idOf(m) == selectedId, orElse: () => row.open);
    return Semantics(
      container: true,
      value: languageName(langOf(selected)),
      child: YorinMenuButton(
        semanticLabel: context.l10n.browseLanguageFor(row.name),
        entries: () => [
          YorinMenuHeader(context.l10n.browseOpensIn(row.name)),
          for (final member in row.members)
            YorinMenuAction(label: languageName(langOf(member)), selected: idOf(member) == selectedId, onTap: () => pick(member)),
          if (row.otherLanguages > 0) ...[
            const YorinMenuDivider(),
            YorinMenuAction(label: context.l10n.browseMoreSourceLanguages(row.otherLanguages), onTap: () => openSourceLanguages(context)),
          ],
        ],
        child: ExcludeSemantics(
          child: SizedBox(
            height: 44,
            child: Center(
              widthFactor: 1,
              child: Container(
                height: 28,
                padding: const EdgeInsets.only(left: 10, right: 8),
                decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(SourceLanguageGroups.shortCode(langOf(selected)), style: IosType.caption.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface)),
                    const SizedBox(width: 3),
                    Icon(CupertinoIcons.chevron_down, size: 9, weight: 800, color: palette.onSurface),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// MARK: Source page title

enum SourceTitleKind { manga, media, novel }

typedef _TitleSource = ({int id, String name, String lang});

List<_TitleSource> _titleSources(WidgetRef ref, SourceTitleKind kind) => switch (kind) {
      SourceTitleKind.manga => [for (final s in ref.watch(sourcesProvider)) (id: s.id, name: s.name, lang: s.lang)],
      SourceTitleKind.media => [
          for (final s in ref.watch(installedMediaSourcesProvider).value ?? const []) (id: s.id, name: s.entry.name, lang: s.entry.lang),
          for (final s in ref.watch(onDeviceAnimeSourcesProvider)) (id: s.id, name: s.name, lang: s.lang),
        ],
      SourceTitleKind.novel => [for (final p in ref.watch(novelInstalledSortedProvider)) (id: p.id, name: p.name, lang: p.lang)],
    };

/// A source page whose language can change in place: the page is made again for the picked source.
class SwitchingSource extends StatefulWidget {
  const SwitchingSource({super.key, required this.sourceId, required this.builder});
  final int sourceId;
  final Widget Function(int sourceId) builder;

  @override
  State<SwitchingSource> createState() => _SwitchingSourceState();
}

class _SwitchingSourceState extends State<SwitchingSource> {
  late int _id = widget.sourceId;

  void _switch(int id) => setState(() => _id = id);

  @override
  Widget build(BuildContext context) => _SwitchSource(
        switchTo: _switch,
        child: KeyedSubtree(key: ValueKey(_id), child: widget.builder(_id)),
      );
}

class _SwitchSource extends InheritedWidget {
  const _SwitchSource({required this.switchTo, required super.child});
  final void Function(int) switchTo;

  @override
  bool updateShouldNotify(_SwitchSource old) => false;
}

/// The source page's title: [title], with the language button for a source that has several. Also remembers the
/// language the page was opened in.
class SourceLanguageTitle extends ConsumerStatefulWidget {
  const SourceLanguageTitle({super.key, required this.sourceId, required this.kind, required this.title, this.plain});
  final int sourceId;
  final SourceTitleKind kind;
  final String title;

  /// Drawn when the source has one language, instead of [title].
  final Widget? plain;

  @override
  ConsumerState<SourceLanguageTitle> createState() => _SourceLanguageTitleState();
}

class _SourceLanguageTitleState extends ConsumerState<SourceLanguageTitle> {
  /// The language is remembered once, when the page opens (iOS `.task`).
  var _remembered = false;

  @override
  Widget build(BuildContext context) {
    final SourceLanguageTitle(:sourceId, :kind, :title) = widget;
    final plain = widget.plain ?? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
    final row = watchSourceRows<_TitleSource>(
      ref.watch,
      _titleSources(ref, kind),
      idOf: (s) => s.id,
      nameOf: (s) => s.name,
      langOf: (s) => s.lang,
      // The open source stays listed even when its language is filtered out.
      always: {sourceId},
    ).where((r) => r.contains(sourceId)).firstOrNull;
    if (row == null) return plain;
    final current = row.members.firstWhere((s) => s.id == sourceId);
    final container = ProviderScope.containerOf(context, listen: false);
    if (!_remembered) {
      _remembered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) rememberSourceLanguage(container, row.id, current.lang);
      });
    }
    final switcher = context.dependOnInheritedWidgetOfExactType<_SwitchSource>();
    if (switcher == null || row.members.length < 2) return plain;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 8),
        SourceLanguageMenu<_TitleSource>(
          row: row,
          selectedId: sourceId,
          idOf: (s) => s.id,
          langOf: (s) => s.lang,
          pick: (member) {
            rememberSourceLanguage(container, row.id, member.lang);
            switcher.switchTo(member.id);
          },
        ),
      ],
    );
  }
}
