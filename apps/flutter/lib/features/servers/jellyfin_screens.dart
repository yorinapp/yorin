/// A Jellyfin or Emby server on screen (iOS `JellyfinUI.swift`, `JellyfinDetail.swift`): its page (a search field, Home
/// with Continue watching, Next up and Recently added per library, and a poster grid per library), a poster that opens
/// the title, and a title page that lists its episodes and plays them.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/chips.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/source_image.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import '../../player/player_args.dart';
import 'jellyfin_client.dart';
import 'jellyfin_hub.dart';
import 'jellyfin_models.dart';
import 'jellyfin_resolver.dart';
import 'server_entries.dart';
import 'server_status.dart';
import 'server_store.dart' show serverPrefsProvider;
import 'server_widgets.dart';
import 'share_hub.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';

/// Opens a server title. The app overrides it with its Movies & TV show page (iOS `Route.mediaDetail`); without an
/// override the title opens [JellyfinTitleScreen], or plays at once for a shared-folder file.
typedef ServerTitleOpener = void Function(BuildContext context, ServerTitle title);

final serverTitleOpenerProvider = Provider<ServerTitleOpener?>((ref) => null);

void openJellyfinServer(BuildContext context, int sourceId) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => MediaServerScreen(sourceId: sourceId)));

ServerTitle serverTitleOfCard(int sourceId, JellyfinCard card) => ServerTitle(
      sourceId: sourceId,
      url: card.url,
      title: card.title,
      coverUrl: card.posterUrl,
      kind: card.kind == JellyfinKind.movie ? MediaKind.movie : MediaKind.tv,
    );

void openServerTitle(BuildContext context, WidgetRef ref, ServerTitle title) {
  final opener = ref.read(serverTitleOpenerProvider);
  if (opener != null) {
    opener(context, title);
    return;
  }
  Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => JellyfinTitleScreen(title: title)));
}

/// "Add to library" from a server page or a shared folder, without opening the show page: the title is stored the way
/// its show page stores it, then marked as a library entry. Returns whether it is in the library afterwards.
abstract final class ServerLibraryAdder {
  static Future<bool> add(WidgetRef ref, ServerTitle target) async {
    try {
      final repo = ref.read(mediaRepositoryProvider);
      final StoredEntry stored;
      if (ref.read(shareHubProvider.notifier).isShare(target.sourceId)) {
        final share = ref.read(shareHubProvider.notifier).share(target.sourceId)!;
        stored = ShareEntryStore.store(repo, shareName: share.name, shareKind: share.kind, target: target);
      } else {
        stored = await loadAndStoreJellyfin(ref, target);
      }
      final id = stored.media.id;
      if (id == null) return false;
      if (!stored.media.favorite) repo.setFavorite(id, true);
      HapticFeedback.mediumImpact();
      return true;
    } on Object {
      HapticFeedback.heavyImpact();
      return false;
    }
  }

  /// Reads the item (and its episodes) from the server and writes it to the media tables.
  static Future<StoredEntry> loadAndStoreJellyfin(WidgetRef ref, ServerTitle target) async {
    final client = ref.read(jellyfinHubProvider.notifier).client(target.sourceId);
    final item = await client.item(target.url);
    final details = JellyfinMapping.details(client.base, item);
    if (details == null) throw const JellyfinHttpError(404);
    final episodes = details.kind == JellyfinKind.tv
        ? await client.episodes(target.url)
        : [?JellyfinMapping.movieEpisode(item)];
    return JellyfinEntryStore.store(ref.read(mediaRepositoryProvider), details: details, episodes: episodes, target: target);
  }
}

/// A poster in a grid: the cover, the title and a caption.
class ServerPosterCell extends StatelessWidget {
  const ServerPosterCell({super.key, required this.title, this.coverUrl, this.caption, this.inLibrary = false, this.onTap, this.onLongPress});
  final String title;
  final String? coverUrl;
  final String? caption;
  final bool inLibrary;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  static const textHeight = 46.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: title,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                CoverImage(url: coverUrl),
                if (inLibrary)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
                      child: Icon(CupertinoIcons.heart, size: 12, color: palette.onPrimary),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: textHeight - 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.semibold.copyWith(color: palette.onSurface, height: 1.2)),
                  if (caption != null)
                    Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A server title as a poster that opens its page; long-press adds it to the library.
class JellyfinPoster extends ConsumerWidget {
  const JellyfinPoster({super.key, required this.sourceId, required this.card, this.inLibrary = false});
  final int sourceId;
  final JellyfinCard card;
  final bool inLibrary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = serverTitleOfCard(sourceId, card);
    return ServerPosterCell(
      title: card.title,
      coverUrl: card.posterUrl,
      caption: card.caption ?? card.year?.toString(),
      inLibrary: inLibrary,
      onTap: () => openServerTitle(context, ref, title),
      onLongPress: () => showYorinMenu(context, [
        YorinMenuAction(label: context.l10n.serversAddToLibrary, onTap: () { ServerLibraryAdder.add(ref, title); }),
      ]),
    );
  }
}

/// A grid of posters that fills the width: as many columns as fit 112-point posters, built lazily as it scrolls.
class ServerPosterGrid extends StatelessWidget {
  const ServerPosterGrid({super.key, required this.count, required this.itemBuilder});
  final int count;
  final Widget Function(BuildContext context, int index) itemBuilder;

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final columns = ((constraints.crossAxisExtent + gap) / (112 + gap)).floor().clamp(2, 8);
            final cell = (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
            return SliverGrid(
              delegate: SliverChildBuilderDelegate(itemBuilder, childCount: count),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 16,
                crossAxisSpacing: gap,
                mainAxisExtent: cell / coverAspectRatio + ServerPosterCell.textHeight,
              ),
            );
          },
        ),
      );
}

class _Row {
  const _Row(this.id, this.title, this.cards);
  final String id;
  final String title;
  final List<JellyfinCard> cards;
}

class _Page {
  _Page();
  var cards = <JellyfinCard>[];
  var total = 1 << 62;
  var loading = false;
}

/// A server's page: a search field, Home (Continue watching, Next up, Recently added per library) and a poster grid per
/// library, paged as it scrolls.
class MediaServerScreen extends ConsumerStatefulWidget {
  const MediaServerScreen({super.key, required this.sourceId});
  final int sourceId;

  @override
  ConsumerState<MediaServerScreen> createState() => _MediaServerScreenState();
}

class _MediaServerScreenState extends ConsumerState<MediaServerScreen> {
  static const _home = 'home';

  final _query = TextEditingController();
  Timer? _debounce;
  var _libraries = <JellyfinLibrary>[];
  var _rows = <_Row>[];
  final _pages = <String, _Page>{};
  var _results = <JellyfinCard>[];
  var _loading = false;
  var _searching = false;
  String? _error;
  var _tab = _home;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  LibraryServerStatusStore get _status => ref.read(libraryServerStatusProvider.notifier);

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final client = ref.read(jellyfinHubProvider.notifier).client(widget.sourceId);
      final libraries = await client.libraries();
      Future<List<JellyfinCard>> safe(Future<List<JellyfinCard>> f) => f.catchError((Object _) => <JellyfinCard>[]);
      final resume = safe(client.resume());
      final nextUp = safe(client.nextUp());
      final latest = <(JellyfinLibrary, List<JellyfinCard>)>[];
      for (final library in libraries) {
        latest.add((library, await safe(client.latest(library.id))));
      }
      final l10n = currentL10n();
      final rows = [
        _Row('resume', l10n.serversContinueWatching, await resume),
        _Row('nextup', l10n.serversNextUp, await nextUp),
        for (final (library, cards) in latest) _Row('latest:${library.id}', l10n.serversRecentlyAddedIn(library.name), cards),
      ];
      if (!mounted) return;
      setState(() {
        _libraries = libraries;
        _rows = [for (final r in rows) if (r.cards.isNotEmpty) r];
        _error = null;
      });
      _status.markReachable(widget.sourceId);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
      _status.markFailed(widget.sourceId, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openLibrary(String id) async {
    if (_pages.containsKey(id)) return;
    _pages[id] = _Page();
    await _loadMore(id);
  }

  Future<void> _loadMore(String id) async {
    final page = _pages[id];
    if (page == null || page.loading || page.cards.length >= page.total) return;
    setState(() => page.loading = true);
    try {
      final client = ref.read(jellyfinHubProvider.notifier).client(widget.sourceId);
      final result = await client.library(id, start: page.cards.length);
      page.cards = [...page.cards, ...result.cards.where((c) => !page.cards.any((o) => o.url == c.url))];
      page.total = result.cards.isEmpty ? page.cards.length : result.total;
    } on Object catch (e) {
      page.total = page.cards.length;
      _error = '$e';
    }
    if (mounted) setState(() => page.loading = false);
  }

  void _onQuery(String text) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(text));
  }

  Future<void> _search(String text) async {
    final term = text.trim();
    if (term.isEmpty) {
      if (mounted) setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final found = await ref.read(jellyfinHubProvider.notifier).client(widget.sourceId).search(term);
      if (mounted && _query.text.trim() == term) setState(() => _results = found);
    } on Object {
      if (mounted) setState(() => _results = []);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Widget _grid(List<JellyfinCard> cards, {void Function(JellyfinCard)? onAppear}) => ServerPosterGrid(
        count: cards.length,
        itemBuilder: (context, i) {
          final card = cards[i];
          if (onAppear != null) WidgetsBinding.instance.addPostFrameCallback((_) => onAppear(card));
          return JellyfinPoster(key: ValueKey(card.url), sourceId: widget.sourceId, card: card);
        },
      );

  @override
  Widget build(BuildContext context) {
    ref.watch(jellyfinHubProvider);
    final palette = context.palette;
    final server = ref.read(jellyfinHubProvider.notifier).server(widget.sourceId);
    final searching = _query.text.trim().isNotEmpty;
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: SearchFieldRow(controller: _query, placeholder: context.l10n.serversSearchName(server?.name ?? context.l10n.serversThisServer), onChanged: _onQuery),
      ),
      if (_libraries.isNotEmpty && !searching)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.m),
            child: ServerChips(
              items: [(id: _home, title: context.l10n.serversHome), for (final l in _libraries) (id: l.id, title: l.name)],
              selected: _tab,
              onSelected: (id) {
                setState(() => _tab = id);
                if (id != _home) _openLibrary(id);
              },
            ),
          ),
        ),
      if (_error != null) SliverToBoxAdapter(child: ServerWarning(_error!, onRetry: _load)),
      if (searching) ...[
        _grid(_results),
        SliverToBoxAdapter(
          child: _searching
              ? const LoadingView()
              : _results.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(top: 30),
                      child: Center(
                        child: Text(context.l10n.serversNothingMatches(server?.name ?? context.l10n.serversThisServer), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                      ),
                    )
                  : null,
        ),
      ] else if (_tab == _home)
        ..._homeSlivers()
      else ...[
        _grid(_pages[_tab]?.cards ?? const [], onAppear: (card) {
          final page = _pages[_tab];
          if (page != null && card.url == page.cards.lastOrNull?.url) _loadMore(_tab);
        }),
        if (_pages[_tab] == null || _pages[_tab]!.loading) const SliverToBoxAdapter(child: LoadingView()),
      ],
      if (server != null) SliverToBoxAdapter(child: _JellyfinPlaybackSection(sourceId: widget.sourceId)),
      if (server != null)
        SliverToBoxAdapter(
          child: ServerRemoveRow(
            target: ServerRemovalTarget(kind: ServerRemovalKind.jellyfin, id: widget.sourceId, name: server.name),
            onRemoved: () => Navigator.of(context).maybePop(),
          ),
        ),
    ];
    return ServerPage(title: server?.name ?? context.l10n.serversServer, onRefresh: _load, slivers: slivers);
  }

  List<Widget> _homeSlivers() {
    if (_loading && _rows.isEmpty) return const [SliverToBoxAdapter(child: LoadingView())];
    if (_rows.isEmpty && _error == null) {
      return [
        SliverToBoxAdapter(
          child: EmptyStateView(
            icon: CupertinoIcons.tray_full,
            title: context.l10n.serversNothingHereYet,
            message: context.l10n.serversNothingHereText,
          ),
        ),
      ];
    }
    const width = 118.0;
    return [
      for (final row in _rows)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: Spacing.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ServerShelfHeader(row.title),
                SizedBox(
                  height: width / coverAspectRatio + ServerPosterCell.textHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                    itemCount: row.cards.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, i) => SizedBox(
                      width: width,
                      child: JellyfinPoster(sourceId: widget.sourceId, card: row.cards[i]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }
}

// MARK: Title page

/// A title on a Jellyfin or Emby server: its details and episodes from the server (stored like any source's entry, with
/// the server's watch state merged in), played straight from the server.
class JellyfinTitleScreen extends ConsumerStatefulWidget {
  const JellyfinTitleScreen({super.key, required this.title});
  final ServerTitle title;

  @override
  ConsumerState<JellyfinTitleScreen> createState() => _JellyfinTitleScreenState();
}

class _JellyfinTitleScreenState extends ConsumerState<JellyfinTitleScreen> {
  JellyfinDetails? _details;
  var _episodes = <JellyfinEpisode>[];
  var _loading = true;
  String? _error;
  int? _season;
  int? _mediaId;
  var _favorite = false;
  String? _starting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final client = ref.read(jellyfinHubProvider.notifier).client(widget.title.sourceId);
      final item = await client.item(widget.title.url);
      final details = JellyfinMapping.details(client.base, item);
      if (details == null) throw const JellyfinHttpError(404);
      final episodes = details.kind == JellyfinKind.tv ? await client.episodes(widget.title.url) : [?JellyfinMapping.movieEpisode(item)];
      int? mediaId;
      var favorite = false;
      try {
        final stored = JellyfinEntryStore.store(ref.read(mediaRepositoryProvider), details: details, episodes: episodes, target: widget.title);
        mediaId = stored.media.id;
        favorite = stored.media.favorite;
      } on Object {
        // The show page still works when the database isn't there.
      }
      if (!mounted) return;
      setState(() {
        _details = details;
        _episodes = episodes;
        _mediaId = mediaId;
        _favorite = favorite;
        _season = episodes.map((e) => e.season).whereType<int>().fold<int?>(null, (a, b) => a == null || b < a ? b : a);
        _error = null;
      });
      ref.read(libraryServerStatusProvider.notifier).markReachable(widget.title.sourceId);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
      ref.read(libraryServerStatusProvider.notifier).markFailed(widget.title.sourceId, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggleLibrary() {
    final id = _mediaId;
    if (id == null) return;
    final next = !_favorite;
    ref.read(mediaRepositoryProvider).setFavorite(id, next);
    HapticFeedback.selectionClick();
    setState(() => _favorite = next);
  }

  Future<void> _play(JellyfinEpisode episode) async {
    if (_starting != null) return;
    setState(() => _starting = episode.url);
    try {
      final client = ref.read(jellyfinHubProvider.notifier).client(widget.title.sourceId);
      final prefs = JellyfinPlayPrefsStore.read(ref.read(serverPrefsProvider), widget.title.sourceId);
      final resolved = await client.resolveStreams(episode.url, prefs: prefs);
      if (resolved.streams.isEmpty) {
        throw currentL10n().serversNoFileFor(_details?.kind == JellyfinKind.tv ? 'episode' : 'title');
      }
      var picked = resolved.streams.first;
      if (resolved.streams.length > 1 && mounted) {
        final chosen = await _pickVersion(resolved.streams);
        if (chosen == null) return;
        picked = chosen;
      }
      final stream = picked.stream;
      final incognito = ref.read(settingsStoreProvider).value?.get(SettingKeys.incognitoMode) ?? false;
      if (!mounted) return;
      final label = episode.season == null ? null : 'S${episode.season} · E${episode.number.toInt()}  ${episode.title}'.trim();
      context.push(
        Routes.player,
        extra: PlayerArgs(
          url: stream.url,
          headers: stream.headers.isEmpty ? client.headers : stream.headers,
          title: _details?.title ?? widget.title.title,
          subtitle: label,
          subtitles: [
            for (final s in stream.subtitles)
              PlayerSubtitle(url: s.url, title: s.label, language: s.lang, selected: s.isDefault ?? false),
          ],
          start: Duration(milliseconds: episode.played ? 0 : episode.positionMs),
          // Now playing, progress and stopped go to the server with the play session id (never in incognito).
          reporter: incognito
              ? null
              : JellyfinPlayerReporter(
                  client: client,
                  itemId: episode.url,
                  resolved: resolved,
                  mediaSourceId: picked.mediaSourceId,
                ),
        ),
      );
    } on Object catch (e) {
      HapticFeedback.heavyImpact();
      await _alert(currentL10n().serversCouldntPlay, '$e');
    } finally {
      if (mounted) setState(() => _starting = null);
    }
  }

  /// The versions and how each plays (Original, Direct stream, Transcode), with why a transcode is needed.
  Future<JellyfinResolvedStream?> _pickVersion(List<JellyfinResolvedStream> streams) =>
      showCupertinoModalPopup<JellyfinResolvedStream>(
        context: context,
        builder: (menu) => CupertinoActionSheet(
          title: Text(context.l10n.serversChooseVersion),
          actions: [
            for (final s in streams)
              CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(menu, s),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text([s.stream.label, s.stream.quality].whereType<String>().where((t) => t.isNotEmpty).join(' · ')),
                  Text(
                    [s.kind.title, for (final r in s.reasons) JellyfinResolver.describeReason(r)].join(' · '),
                    style: IosType.caption.copyWith(color: context.palette.secondaryText),
                  ),
                ]),
              ),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(menu), child: Text(context.l10n.commonCancel)),
        ),
      );

  Future<void> _alert(String title, String message) async {
    if (!mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonOk))],
      ),
    );
  }

  void _markPlayed(JellyfinEpisode episode, bool played) {
    ref.read(jellyfinHubProvider.notifier).markPlayed(widget.title.sourceId, [episode.url], played: played);
    final repo = ref.read(mediaRepositoryProvider);
    final mediaId = _mediaId;
    if (mediaId != null) {
      final row = repo.episodesOf(mediaId).where((e) => e.url == episode.url).firstOrNull;
      final rowId = row?.id;
      if (rowId != null) repo.setWatchState(rowId, seen: played, positionMs: 0, durationMs: episode.durationMs);
    }
    setState(() {
      _episodes = [
        for (final e in _episodes)
          if (e.url == episode.url)
            JellyfinEpisode(
              url: e.url,
              season: e.season,
              number: e.number,
              title: e.title,
              stillUrl: e.stillUrl,
              summary: e.summary,
              airDateMs: e.airDateMs,
              durationMs: e.durationMs,
              positionMs: 0,
              played: played,
            )
          else
            e,
      ];
    });
  }

  String _duration(int ms) {
    final m = (ms / 60000).round();
    return m >= 60 ? currentL10n().serversHoursMinutes(m ~/ 60, m % 60) : currentL10n().serversMinutes(m);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    final details = _details;
    final seasons = {for (final e in _episodes) ?e.season}.toList()..sort();
    final shown = [
      for (final e in _episodes)
        if (_season == null || e.season == null || e.season == _season) e,
    ];
    final next = _episodes.where((e) => !e.played).firstOrNull ?? _episodes.firstOrNull;
    final meta = [
      if (details?.year != null) '${details!.year}',
      if (details?.certification != null) details!.certification!,
      if (details?.runtimeMinutes != null) context.l10n.serversMinutes(details!.runtimeMinutes!),
      if (details?.rating != null) '★ ${details!.rating!.toStringAsFixed(1)}',
    ].join(' · ');
    return ServerPage.list(
      title: details?.title ?? widget.title.title,
      trailing: _mediaId == null
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: _toggleLibrary,
              child: Icon(_favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart, color: palette.primary),
            ),
      children: [
        if (_loading) const LoadingView(),
        if (_error != null) ServerWarning(_error!, onRetry: _load),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 110, child: CoverImage(url: details?.posterUrl ?? widget.title.coverUrl)),
              const SizedBox(width: Spacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(details?.title ?? widget.title.title, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                    if (meta.isNotEmpty) Text(meta, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    if (details?.studio != null) Text(details!.studio!, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    if (details?.director != null) Text(context.l10n.serversDirectedBy(details!.director!), style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    if (details?.status != null) Text(details!.status!, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    const SizedBox(height: Spacing.m),
                    if (next != null)
                      ServerButton(
                        label: next.positionMs > 0 && !next.played ? context.l10n.serversResume : context.l10n.serversPlay,
                        height: 44,
                        busy: _starting == next.url,
                        onPressed: () => _play(next),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (details != null && details.genres.isNotEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.l, Spacing.l, 0), child: ChipRow(labels: details.genres)),
        if (details?.description != null)
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: Text(details!.description!, style: IosType.subheadline.copyWith(color: palette.onSurface)),
          ),
        if (details != null && details.cast.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Text(
              context.l10n.serversCast(details.cast.take(8).map((c) => c.name).join(', ')),
              style: IosType.footnote.copyWith(color: palette.secondaryText),
            ),
          ),
        if (details?.kind == JellyfinKind.tv && _episodes.isNotEmpty) ...[
          const SizedBox(height: Spacing.l),
          if (seasons.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.m),
              child: ServerChips(
                items: [for (final s in seasons) (id: '$s', title: context.l10n.serversSeason(s))],
                selected: '${_season ?? seasons.first}',
                onSelected: (id) => setState(() => _season = int.tryParse(id)),
              ),
            ),
          GroupedSection(
            header: context.l10n.serversEpisodes,
            separatorIndent: Spacing.l + 96 + Spacing.m,
            children: [
              for (final e in shown)
                _EpisodeRow(
                  episode: e,
                  busy: _starting == e.url,
                  duration: e.durationMs == null ? null : _duration(e.durationMs!),
                  accent: accent,
                  onPlay: () => _play(e),
                  onToggle: () => _markPlayed(e, !e.played),
                ),
            ],
          ),
        ],
        const SizedBox(height: Spacing.l),
      ],
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    required this.busy,
    required this.duration,
    required this.accent,
    required this.onPlay,
    required this.onToggle,
  });

  final JellyfinEpisode episode;
  final bool busy;
  final String? duration;
  final Color accent;
  final VoidCallback onPlay;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final progress = episode.durationMs == null || episode.durationMs == 0 ? 0.0 : (episode.positionMs / episode.durationMs!).clamp(0.0, 1.0);
    final name = '${episode.number.toInt()}. ${episode.title.isEmpty ? context.l10n.serversEpisodeNumber('${episode.number.toInt()}') : episode.title}';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onToggle,
      child: PressableRow(
        minHeight: 72,
        onTap: onPlay,
        child: Row(
          children: [
            SizedBox(
              width: 96,
              height: 54,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: palette.onSurface.withValues(alpha: 0.08)),
                    if (episode.stillUrl != null)
                      Image(image: sourceImageProvider(episode.stillUrl!, cacheWidth: 300), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                    Center(child: busy ? const CupertinoActivityIndicator() : const Icon(CupertinoIcons.play_fill, size: 18, color: Color(0xCCFFFFFF))),
                    if (progress > 0 && !episode.played)
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: FractionallySizedBox(widthFactor: progress, child: Container(height: 3, color: accent)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: episode.played ? palette.secondaryText : palette.onSurface)),
                  if (duration != null) Text(duration!, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  if (episode.summary != null)
                    Text(episode.summary!, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
            if (episode.played) Icon(CupertinoIcons.checkmark_circle_fill, size: 18, color: accent),
          ],
        ),
      ),
    );
  }
}

/// The server's playback settings: how a title plays (Auto, Original only, Direct stream preferred, Transcode) and
/// the most bandwidth a stream may use.
class _JellyfinPlaybackSection extends ConsumerStatefulWidget {
  const _JellyfinPlaybackSection({required this.sourceId});
  final int sourceId;

  @override
  ConsumerState<_JellyfinPlaybackSection> createState() => _JellyfinPlaybackSectionState();
}

class _JellyfinPlaybackSectionState extends ConsumerState<_JellyfinPlaybackSection> {
  late JellyfinPlayPrefs _prefs = JellyfinPlayPrefsStore.read(ref.read(serverPrefsProvider), widget.sourceId);

  void _save(JellyfinPlayPrefs next) {
    setState(() => _prefs = next);
    unawaited(JellyfinPlayPrefsStore.write(ref.read(serverPrefsProvider), widget.sourceId, next));
  }

  Future<void> _choose<T>(String title, List<T> values, String Function(T) label, T current, void Function(T) onPick) =>
      showYorinMenu(context, [for (final v in values) YorinMenuAction(label: v == current ? '${label(v)}  ✓' : label(v), selected: false, onTap: () { onPick(v); })]);

  Widget _row(String title, String value, VoidCallback onTap) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      child: Row(children: [
        Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
        Text(value, style: IosType.body.copyWith(color: palette.secondaryText)),
        const SizedBox(width: 6),
        Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: palette.secondaryText),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Spacing.l),
        child: GroupedSection(
          header: context.l10n.serversPlayback,
          children: [
            _row(context.l10n.serversPlayMode, _prefs.mode.title, () => _choose<JellyfinPlayMode>(
                  context.l10n.serversPlayMode,
                  const [
                    JellyfinPlayMode.auto,
                    JellyfinPlayMode.directOnly,
                    JellyfinPlayMode.directStreamPreferred,
                    JellyfinPlayMode.transcodeOnly,
                  ],
                  (m) => m.title,
                  _prefs.mode,
                  (m) => _save(_prefs.copyWith(mode: m)),
                )),
            _row(context.l10n.serversMaxBitrate, JellyfinPlayPrefs.bitrateLabel(_prefs.maxBitrate), () => _choose<int?>(
                  context.l10n.serversMaxBitrate,
                  JellyfinPlayPrefs.bitratePresets,
                  JellyfinPlayPrefs.bitrateLabel,
                  _prefs.maxBitrate,
                  (b) => _save(_prefs.copyWith(maxBitrate: b)),
                )),
          ],
        ),
      );
}
