/// A catalog page (iOS `BookCatalogView`): its navigation links and books, search, paging, and every state (loading,
/// empty, sign-in refused, offline, failed). The first page of a server or of Project Gutenberg is the root and
/// holds the search.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/search_field.dart';
import '../../../design/widgets/states.dart';
import '../library/novel_components.dart';
import 'book_catalog_client.dart';
import 'book_catalog_model.dart';
import 'book_publication_sheet.dart';
import 'book_server_sheet.dart';
import 'book_servers.dart';
import 'book_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../servers/server_widgets.dart' show ServerRemoveRow, ServerRemovalKind, ServerRemovalTarget;
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

class BookCatalogScreen extends ConsumerStatefulWidget {
  const BookCatalogScreen({super.key, required this.context, this.startUrl, required this.title, this.isRoot = false});

  final BookCatalogContext context;
  final String? startUrl;
  final String title;
  final bool isRoot;

  @override
  ConsumerState<BookCatalogScreen> createState() => _BookCatalogScreenState();
}

class _BookCatalogScreenState extends ConsumerState<BookCatalogScreen> {
  late final BookCatalogModel _model;
  final _search = TextEditingController();

  BookCatalogContext get _context => widget.context;

  @override
  void initState() {
    super.initState();
    _model = BookCatalogModel(context: _context, startUrl: widget.startUrl ?? _context.startUrl, title: widget.title)
      ..addListener(_changed);
    _model.loadIfNeeded();
  }

  final _scroll = ScrollController();

  void _changed() {
    if (!mounted) return;
    setState(() {});
    // A first page shorter than the screen never scrolls: ask for the next one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.position.maxScrollExtent < 1) _model.loadMore();
    });
  }

  @override
  void dispose() {
    _model
      ..removeListener(_changed)
      ..dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _open(BookEntry entry) => showBookPublicationSheet(context, entry: entry, context: _context);

  void _push(String url, String title) => Navigator.of(context).push(
        YorinPageRoute<void>(builder: (_) => BookCatalogScreen(context: _context, startUrl: url, title: title)),
      );

  /// iOS `ServerRemoveRow(target: .book(sourceID))`: the red card, its note, and the shared confirmation dialog.
  Widget _removeRow(BuildContext context) => ServerRemoveRow(
        target: ServerRemovalTarget(kind: ServerRemovalKind.book, id: _context.sourceId, name: _context.name),
        onRemoved: () {
          if (mounted) Navigator.of(context).maybePop();
        },
      );

  Future<void> _editServer() async {
    final server = ref.read(bookServerStoreProvider.notifier).server(_context.sourceId);
    if (server == null) return;
    await showBookServerSheet(context, editing: server);
    if (mounted) await _model.reload();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = _model.title.isEmpty ? _context.name : _model.title;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background,
        middle: Text(title),
        previousPageTitle: context.l10n.novelsBooksBack,
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (widget.isRoot && _model.canSearch)
              SearchFieldRow(
                controller: _search,
                placeholder: context.l10n.novelsBooksSearch,
                onSubmitted: (text) => _model.submitSearch(text),
                onChanged: (text) {
                  if (text.isEmpty) _model.clearSearch();
                },
              ),
            Expanded(child: _content(context)),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    switch (_model.phase) {
      case BookCatalogPhase.loading:
        return _skeleton(context);
      case BookCatalogPhase.failed:
        return _failure(context, _model.error ?? BookCatalogError.message(context.l10n.novelsBooksErrorUnknown));
      case BookCatalogPhase.loaded:
        if (_model.isEmpty) {
          final searched = _model.searched;
          return ListView(children: [
            EmptyStateView(
              icon: searched == null ? CupertinoIcons.book : CupertinoIcons.search,
              title: searched == null ? context.l10n.novelsBooksNothingHere : context.l10n.novelsBooksNoResults,
              message: searched == null ? context.l10n.novelsBooksListEmpty : context.l10n.novelsBooksNoMatch(searched),
            ),
            if (widget.isRoot && !_context.isGutenberg) _removeRow(context),
          ]);
        }
        return _list(context);
    }
  }

  Widget _skeleton(BuildContext context) {
    final palette = context.palette;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < 8; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
            child: Row(
              children: [
                Container(width: 44, height: 66, decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6))),
                const SizedBox(width: Spacing.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(height: 14, width: 180, color: palette.onSurface.withValues(alpha: 0.08)),
                      const SizedBox(height: 6),
                      Container(height: 10, width: 90, color: palette.onSurface.withValues(alpha: 0.08)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _failure(BuildContext context, BookCatalogError error) {
    final palette = context.palette;
    final (icon, title) = switch (error.kind) {
      BookCatalogErrorKind.unauthorized => (CupertinoIcons.lock_fill, context.l10n.novelsBooksSignInNeeded),
      BookCatalogErrorKind.offline => (CupertinoIcons.wifi_slash, context.l10n.novelsBooksOffline),
      _ => (CupertinoIcons.exclamationmark_triangle, context.l10n.novelsBooksCouldntLoad),
    };
    final server = widget.isRoot ? ref.read(bookServerStoreProvider.notifier).server(_context.sourceId) : null;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xxl, 60, Spacing.xxl, Spacing.xl).plusBottomInset(context),
          child: Column(
            children: [
              Icon(icon, size: 44, color: palette.secondaryText),
              const SizedBox(height: Spacing.m),
              Text(title, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
              const SizedBox(height: Spacing.s),
              Text(error.message, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              const SizedBox(height: Spacing.l),
              if (error.kind == BookCatalogErrorKind.unauthorized && server != null) ...[
                NovelAccentButton(label: context.l10n.novelsBooksEditServer, onPressed: _editServer),
                const SizedBox(height: Spacing.s),
              ],
              CupertinoButton(
                minimumSize: const Size(44, 44),
                onPressed: _model.reload,
                child: Text(context.l10n.commonRetry, style: IosType.body.semibold.copyWith(color: context.novelsAccentText)),
              ),
            ],
          ),
        ),
        if (widget.isRoot && !_context.isGutenberg) _removeRow(context),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final palette = context.palette;
    final bottom = MediaQuery.paddingOf(context).bottom + Spacing.xl;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 800) _model.loadMore();
        return false;
      },
      child: CustomScrollView(
      controller: _scroll,
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _model.reload),
        for (final section in _model.sections)
          SliverToBoxAdapter(
            child: GroupedSection(
              header: section.title,
              children: [
                for (final link in section.navigation)
                  PressableRow(
                    onTap: () => _push(link.href, link.title),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(link.title, style: IosType.body.copyWith(color: palette.onSurface)),
                              if (link.summary != null)
                                Text(link.summary!, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                            ],
                          ),
                        ),
                        Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText),
                      ],
                    ),
                  ),
                for (final entry in section.entries)
                  BookRow(entry: entry, client: _context.client, onTap: () => _open(entry)),
                if (section.href != null && section.title != null)
                  PressableRow(
                    onTap: () => _push(section.href!, section.title!),
                    child: Text(context.l10n.novelsBooksMore, style: IosType.body.copyWith(color: context.novelsAccentText)),
                  ),
              ],
            ),
          ),
        if (_model.loadingMore)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Spacing.l), child: Center(child: CupertinoActivityIndicator()))),
        if (widget.isRoot && !_context.isGutenberg) SliverToBoxAdapter(child: _removeRow(context)),
        SliverToBoxAdapter(child: SizedBox(height: bottom)),
      ],
    ));
  }
}

/// A saved server's catalog, or "removed" when the server is gone.
class BookServerScreen extends ConsumerWidget {
  const BookServerScreen({super.key, required this.sourceId});
  final int sourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bookServerStoreProvider);
    final server = state.servers.where((s) => s.sourceId == sourceId).firstOrNull;
    if (server == null) {
      return CupertinoPageScaffold(
        navigationBar: YorinNavigationBar(middle: Text(context.l10n.novelsBooksServerTitle)),
        child: Center(child: EmptyStateView(icon: CupertinoIcons.cloud, title: context.l10n.novelsBooksServerRemoved)),
      );
    }
    final client = ref.read(bookServerStoreProvider.notifier).clientFor(server);
    return BookCatalogScreen(
      key: ValueKey('${server.sourceId}/${state.revision}'),
      context: BookCatalogContext(sourceId: server.sourceId, name: server.name, client: client),
      title: server.name,
      isRoot: true,
    );
  }
}

/// Project Gutenberg: popular books first, search on top.
class GutenbergScreen extends StatelessWidget {
  const GutenbergScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      BookCatalogScreen(context: BookCatalogContext.gutenberg(), title: 'Project Gutenberg', isRoot: true);
}
