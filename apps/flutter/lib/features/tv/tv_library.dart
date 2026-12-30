/// The library on TV (Android `TvLibrary.kt`): one tab per mode (Anime, Movies & TV, Manga), "Your servers" and the
/// Source filter under them for the media modes, the mode's categories, Continue watching, then the chosen category's
/// titles as a poster grid. A server chip shows that server's own library.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/manga_repository.dart' show LibraryManga;
import '../../data/db/repositories/media_repository.dart';
import '../../domain/library_pins.dart' show MediaCategorySection;
import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../l10n/l10n.dart';
import '../library/library_modes.dart';
import '../media_library/media_library_state.dart';
import '../servers/add_server_sheet.dart';
import '../servers/jellyfin_hub.dart';
import '../servers/jellyfin_models.dart';
import '../servers/jellyfin_screens.dart' show openJellyfinServer, openServerTitle, serverTitleOfCard;
import '../servers/library_servers.dart';
import '../servers/library_servers_ui.dart' show openLibraryServer;
import '../servers/server_status.dart';
import '../settings/settings_providers.dart';
import 'tv_items.dart';
import 'tv_models.dart';
import 'tv_rules.dart';
import 'tv_search_page.dart' show TvChip;
import 'tv_servers.dart';
import 'tv_state.dart';
import 'tv_widgets.dart';

/// The modes the tabs offer, in Android's order.
const tvLibraryModes = [LibraryMode.anime, LibraryMode.moviesTV, LibraryMode.manga];

Set<MediaKind> _kindsOf(LibraryMode mode) => switch (mode) {
      LibraryMode.anime => const {MediaKind.anime},
      _ => const {MediaKind.tv, MediaKind.movie},
    };

String _modeLabel(L10n l10n, LibraryMode mode) => switch (mode) {
      LibraryMode.anime => l10n.coreModeAnime,
      LibraryMode.moviesTV => l10n.coreModeMoviesTv,
      _ => l10n.coreModeManga,
    };

class TvLibraryPage extends ConsumerStatefulWidget {
  const TvLibraryPage({super.key});

  @override
  ConsumerState<TvLibraryPage> createState() => _TvLibraryPageState();
}

class _TvLibraryPageState extends ConsumerState<TvLibraryPage> {
  LibraryMode? _picked;
  int? _categoryId;
  List<int> _serverIds = const [];

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  void _refreshStatus() => Future.microtask(() {
        if (mounted) unawaited(ref.read(libraryServerStatusProvider.notifier).refresh());
      });

  /// Until a tab is picked: the first mode that has titles, so the page never opens on an empty tab.
  LibraryMode? _mode(List<LibraryMode> modes, List<LibraryMedia> library) {
    if (_picked != null && modes.contains(_picked)) return _picked;
    for (final mode in modes) {
      if (mode != LibraryMode.manga && TvRules.ofKinds(library, _kindsOf(mode)).isNotEmpty) return mode;
    }
    return modes.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final items = TvItems(context, ref);
    final flags = ref.watch(modeProvider.select((s) => s.flags));
    final modes = [for (final m in tvLibraryModes) if (flags.isOn(m)) m];
    final library = ref.watch(mediaLibraryProvider).value ?? const <LibraryMedia>[];
    final mode = _mode(modes, library);
    final isMedia = mode != null && mode != LibraryMode.manga;
    final servers = ref.watch(libraryServersProvider);
    final serverIds = [for (final s in servers) s.sourceId];
    if (serverIds.length != _serverIds.length || !serverIds.every(_serverIds.contains)) {
      _serverIds = serverIds;
      _refreshStatus();
    }
    final statusStore = ref.read(libraryServerStatusProvider.notifier);
    ref.watch(libraryServerStatusProvider);
    final filter = (mode == null ? LibrarySourceFilter.all : ref.watch(mediaSourceFilterProvider(mode))).resolved(servers);
    final shownServer = isMedia ? LibraryServers.libraryServer(filter, servers) : null;
    final history = ref.watch(recentMediaHistoryProvider).value ?? const <MediaHistoryItem>[];
    final hides = ref.watch(tvContinueHiddenProvider);

    List<TvItem> titles = const [];
    var continuing = const <TvItem>[];
    var categories = const <(int?, String)>[];
    if (mode == LibraryMode.manga) {
      final manga = [...ref.watch(libraryProvider).value ?? const <LibraryManga>[]]
        ..sort((a, b) => a.manga.title.toLowerCase().compareTo(b.manga.title.toLowerCase()));
      titles = [for (final m in manga) items.manga(m)];
    } else if (isMedia && shownServer == null) {
      final entries = LibraryServers.filter(TvRules.ofKinds(library, _kindsOf(mode)), filter, servers, (e) => e.media.sourceId);
      final section = mode == LibraryMode.anime ? MediaCategorySection.anime : MediaCategorySection.movies;
      final rows = TvRules.categoryRows(
        entries,
        mediaCategoriesShownIn(ref.watch(mediaCategoriesProvider).value ?? const <MediaCategoryRecord>[], section),
        defaultName: l10n.tvLibraryRow,
      );
      categories = [
        (null, '${l10n.tvLibraryRow}  ${entries.length}'),
        if (rows.length > 1) for (final row in rows) (int.tryParse(row.key.split(':').last), '${row.name}  ${row.entries.length}'),
      ];
      final chosen = rows.where((r) => r.key == 'category:${_categoryId ?? 'default'}').firstOrNull;
      final shown = _categoryId == null || chosen == null ? TvRules.recent(entries, limit: entries.length) : chosen.entries;
      titles = [for (final e in shown) items.library(e)];
      if (_categoryId == null) {
        continuing = [
          for (final h in TvRules.continuing(history, kinds: _kindsOf(mode), hides: hides)) items.continuing(h),
        ];
      }
    }

    final width = MediaQuery.sizeOf(context).width;
    final gap = layout.px(TvRailMetrics.cardGap);
    final cell = layout.px(TvMetrics.posterWidth);
    final columns =
        ((width - layout.contentInset - layout.px(TvMetrics.safeHorizontal) - layout.px(TvSizes.rowPad) + gap) / (cell + gap))
            .floor()
            .clamp(1, 12);
    final serverEntries = [for (final s in servers) TvServerEntry(server: s, status: statusStore.status(s))];
    return TvBrowse(
      rows: [
        if (continuing.isNotEmpty)
          TvRowData(key: 'continue', title: l10n.tvContinueWatching, items: continuing, wide: true),
        if (shownServer == null)
          for (var i = 0; i * columns < titles.length; i++)
            TvRowData(
              key: 'grid:${mode?.name}:$_categoryId:$i',
              title: '',
              items: titles.sublist(i * columns, (i + 1) * columns > titles.length ? titles.length : (i + 1) * columns),
            ),
      ],
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), 0, 0, layout.px(6)),
            child: Text(
              l10n.coreTabLibrary,
              style: TextStyle(fontSize: layout.px(TvRailMetrics.headline), fontWeight: FontWeight.w600, color: TvMetrics.text),
            ),
          ),
          _TvChips<LibraryMode?>(
            options: [for (final m in modes) (m, _modeLabel(l10n, m))],
            selected: mode,
            onSelect: (m) => setState(() {
              _picked = m;
              _categoryId = null;
            }),
          ),
          if (isMedia && servers.isNotEmpty) ...[
            TvServersRow(
              servers: serverEntries,
              onOpen: (entry) => openLibraryServer(context, ref, entry.server, entry.status),
              onAdd: () => unawaited(showAddServerSheet(context)),
            ),
            _TvChips<LibrarySourceFilter>(
              options: [for (final o in LibrarySourceFilter.options(servers)) (o.filter, o.title)],
              selected: filter,
              onSelect: (f) {
                unawaited(ref.read(stringSettingProvider(MediaLibraryKeys.source(mode)).notifier).set(f.rawValue));
                setState(() => _categoryId = null);
              },
            ),
          ],
          if (categories.length > 1)
            _TvChips<int?>(options: categories, selected: _categoryId, onSelect: (id) => setState(() => _categoryId = id)),
          if (shownServer != null)
            _TvServerTitles(
              key: ValueKey('${shownServer.sourceId}-${mode!.name}'),
              server: shownServer,
              mode: mode,
              saved: {
                for (final e in library)
                  if (e.media.sourceId == shownServer.sourceId) e.media.url,
              },
            ),
        ],
      ),
      empty: shownServer != null || (mode == LibraryMode.manga && !ref.watch(libraryProvider).hasValue)
          ? null
          : Padding(
              padding: EdgeInsets.only(top: layout.px(60), left: layout.px(TvSizes.rowPad), right: layout.px(TvMetrics.safeHorizontal)),
              child: Text(
                l10n.tvLibraryEmpty,
                style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText),
              ),
            ),
    );
  }
}

/// A row of tabs as chips: the selected one tinted, the focused one white. Left and Right move along it.
class _TvChips<T> extends StatelessWidget {
  const _TvChips({required this.options, required this.selected, required this.onSelect});

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return FocusTraversalGroup(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), layout.px(10), layout.px(TvMetrics.safeHorizontal), layout.px(8)),
        child: Row(
          spacing: layout.px(12),
          children: [
            for (final (value, label) in options)
              TvChip(label: label, selected: value == selected, onSelect: () => onSelect(value)),
          ],
        ),
      ),
    );
  }
}

/// A server chip's own titles, paged as the remote moves to the last row (as the phone's server grid).
class _TvServerTitles extends ConsumerStatefulWidget {
  const _TvServerTitles({super.key, required this.server, required this.mode, required this.saved});

  final LibraryServer server;
  final LibraryMode mode;

  /// URLs of this server's titles that are in the library.
  final Set<String> saved;

  @override
  ConsumerState<_TvServerTitles> createState() => _TvServerTitlesState();
}

class _TvServerTitlesState extends ConsumerState<_TvServerTitles> {
  var _pager = ServerLibraryPager(const []);
  var _loading = true;
  var _started = false;
  String? _error;

  ServerLibrarySection get _section =>
      widget.mode == LibraryMode.anime ? ServerLibrarySection.anime : ServerLibrarySection.moviesAndShows;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final status = ref.read(libraryServerStatusProvider.notifier);
    setState(() {
      _started = false;
      _loading = true;
      _error = null;
      _pager = ServerLibraryPager(const []);
    });
    try {
      final libraries = await ref.read(jellyfinHubProvider.notifier).client(widget.server.sourceId).libraries();
      if (!mounted) return;
      _pager = ServerLibraryPager(ServerLibraryBrowse.parents(libraries, _section));
      _started = true;
      status.markReachable(widget.server.sourceId);
      await _more();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _started = true;
        _loading = false;
        _pager.stop();
        _error = '$e';
      });
      status.markFailed(widget.server.sourceId, e);
    }
  }

  /// The next page; a library that ran out moves on to the next one in the same call, so the grid keeps filling.
  Future<void> _more() async {
    if (!_started) return;
    setState(() => _loading = true);
    final before = _pager.cards.length;
    try {
      while (true) {
        final next = _pager.next;
        if (next == null || _pager.cards.length != before) break;
        try {
          final client = ref.read(jellyfinHubProvider.notifier).client(widget.server.sourceId);
          final page = await client.library(next.parent, start: next.start, types: _section.itemTypes);
          if (!mounted) return;
          _pager.receive(page.cards, page.total);
        } on Object catch (e) {
          _error = '$e';
          _pager.stop();
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  TvItem _item(JellyfinCard card) => TvItem(
        key: 'server:${card.url}',
        title: card.title,
        image: card.posterUrl,
        meta: TvRules.meta([card.caption ?? card.year?.toString(), if (widget.saved.contains(card.url)) context.l10n.coreInLibrary]),
        onSelect: () => openServerTitle(context, ref, serverTitleOfCard(widget.server.sourceId, card)),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final server = widget.server;
    final cards = _pager.cards;
    final message = _error != null && cards.isEmpty
        ? l10n.serversCouldntLoad(server.name)
        : cards.isEmpty && _pager.isComplete && _started && !_loading
            ? l10n.serversNoneOn(_section.name, server.name)
            : null;
    final width = MediaQuery.sizeOf(context).width;
    final gap = layout.px(TvRailMetrics.cardGap);
    final cell = layout.px(TvMetrics.posterWidth);
    final columns =
        ((width - layout.contentInset - layout.px(TvMetrics.safeHorizontal) - layout.px(TvSizes.rowPad) + gap) / (cell + gap))
            .floor()
            .clamp(1, 12);
    final items = [for (final c in cards) _item(c)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message != null)
          Padding(
            padding: EdgeInsets.only(left: layout.px(TvSizes.rowPad), top: layout.px(40), bottom: layout.px(24)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: layout.px(24),
              children: [
                Text(message, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText)),
                Row(
                  spacing: layout.px(20),
                  children: [
                    TvButton(label: l10n.serversOpenName(server.name), onSelect: () => openJellyfinServer(context, server.sourceId)),
                    if (_error != null) TvButton(label: l10n.serversTryAgain, onSelect: () => unawaited(_start())),
                  ],
                ),
              ],
            ),
          ),
        for (var i = 0; i * columns < items.length; i++)
          Builder(
            builder: (context) {
              final end = (i + 1) * columns > items.length ? items.length : (i + 1) * columns;
              // The last row asks for the next page.
              if (end == items.length && !_pager.isComplete && !_loading) WidgetsBinding.instance.addPostFrameCallback((_) => _more());
              return TvTitledRow(row: TvRowData(key: 'server:$i', title: '', items: items.sublist(i * columns, end)));
            },
          ),
      ],
    );
  }
}
