import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../sources/migration_screens.dart';
import '../sources/source_widgets.dart';
import 'paperback_backup.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_page_route.dart';

/// The result sheet after restoring a `.pas4`: what came in, with each Paperback source's titles to move onto a Yorin
/// source (iOS `PaperbackRestoreView`).
Future<void> showPaperbackRestore(BuildContext context, PaperbackImport outcome) => Navigator.of(context, rootNavigator: true)
    .push(pageSheetRoute<void>((_) => PaperbackRestoreScreen(outcome: outcome)));

class PaperbackRestoreScreen extends ConsumerStatefulWidget {
  const PaperbackRestoreScreen({super.key, required this.outcome});

  final PaperbackImport outcome;

  @override
  ConsumerState<PaperbackRestoreScreen> createState() => _PaperbackRestoreScreenState();
}

class _PaperbackRestoreScreenState extends ConsumerState<PaperbackRestoreScreen> {
  /// Titles still stored under each placeholder source; a source whose titles all moved reads as done.
  Map<int, int> _remaining = const {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  List<MangaRecord> _library() => [for (final l in ref.read(mangaRepositoryProvider).library()) l.manga];

  void _refresh() {
    final library = _library();
    setState(() {
      _remaining = {
        for (final s in widget.outcome.sources) s.id: library.where((m) => m.source == s.id).length,
      };
    });
  }

  List<PaperbackSource> get _toConnect => [for (final s in widget.outcome.sources) if (_remaining[s.id] != 0) s];

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));
    // Back from Find or a migration, so a fully migrated source reads as done.
    if (mounted) _refresh();
  }

  void _find(PaperbackSource source) {
    final library = [for (final m in _library()) if (m.source == source.id) m];
    if (source.isMatched && library.isNotEmpty) {
      _open(BatchMigrationScreen(series: library));
    } else {
      _open(MigrationMangaScreen(sourceId: source.id));
    }
  }

  void _findAll() {
    final ids = {for (final s in _toConnect) s.id};
    final library = [for (final m in _library()) if (ids.contains(m.source)) m];
    if (library.isNotEmpty) _open(BatchMigrationScreen(series: library));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final outcome = widget.outcome;
    final sources = ref.watch(sourcesProvider);
    final l10n = context.l10n;
    Widget countRow(String title, int value, {bool last = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: palette.separator, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: TextStyle(fontSize: 17, color: palette.onSurface)),
          Text('$value', style: TextStyle(fontSize: 17, color: palette.secondaryText, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
    final card = BoxDecoration(color: palette.card(dark: dark), borderRadius: BorderRadius.circular(Radii.card + 4));

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonDone, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16).plusBottomInset(context),
          children: [
            Icon(CupertinoIcons.checkmark, size: 30, color: palette.primary),
            const SizedBox(height: 6),
            Text(
              l10n.backupPaperbackRestoredTitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: palette.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.backupPaperbackRestoredMessage,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: palette.secondaryText),
            ),
            const SizedBox(height: 20),
            Container(
              decoration: card,
              child: Column(
                children: [
                  countRow(l10n.backupPaperbackTitles, outcome.titles),
                  countRow(l10n.backupPaperbackCategories, outcome.categories),
                  countRow(l10n.backupPaperbackChapters, outcome.chapters),
                  countRow(l10n.backupPaperbackRead, outcome.read, last: true),
                ],
              ),
            ),
            if (outcome.sources.isNotEmpty) ...[
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  l10n.backupPaperbackSourcesHeader(outcome.sources.length),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.secondaryText),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: card,
                child: Column(
                  children: [
                    for (final source in outcome.sources) _sourceRow(context, source, sources),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  l10n.backupPaperbackSourcesFooter,
                  style: TextStyle(fontSize: 13, color: palette.secondaryText),
                ),
              ),
              const SizedBox(height: 16),
              CupertinoButton.filled(
                color: palette.primary,
                borderRadius: BorderRadius.circular(14),
                onPressed: _toConnect.isEmpty ? null : _findAll,
                child: Text(l10n.backupPaperbackFindAll, style: TextStyle(color: palette.onPrimary, fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sourceRow(BuildContext context, PaperbackSource source, List<MangaSource> installed) {
    final palette = context.palette;
    final moved = _remaining[source.id] == 0;
    final count = _remaining[source.id] ?? source.titles;
    final l10n = context.l10n;
    final titles = l10n.backupPaperbackTitleCount(count);
    final match = source.installedId == null ? null : installed.where((s) => s.id == source.installedId).firstOrNull;
    final detail = moved
        ? l10n.backupPaperbackMoved
        : match != null
        ? l10n.backupPaperbackSameName(titles, match.name)
        : l10n.backupPaperbackNotInstalled(titles);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SourceIconView(name: source.name, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, color: palette.onSurface)),
                Text(detail, style: TextStyle(fontSize: 12, color: palette.secondaryText)),
              ],
            ),
          ),
          if (moved)
            Row(
              children: [
                Icon(CupertinoIcons.checkmark, size: 14, color: palette.secondaryText),
                const SizedBox(width: 4),
                Text(l10n.commonDone, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: palette.secondaryText)),
              ],
            )
          else
            GestureDetector(
              onTap: () => _find(source),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(100)),
                child: Text(l10n.backupPaperbackFind, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.readableAccent(palette.background))),
              ),
            ),
        ],
      ),
    );
  }
}
