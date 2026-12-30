/// Library's server pieces (iOS `LibraryServers.swift`, `ServerLibraryGrid.swift`): the "Your servers" strip above the
/// titles, the poster badge, and the grid a server chip shows instead of the saved titles.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import 'add_server_sheet.dart';
import 'jellyfin_hub.dart';
import 'jellyfin_screens.dart';
import 'library_servers.dart';
import 'server_status.dart';
import 'server_widgets.dart';
import 'share_hub.dart';
import 'share_models.dart';
import 'share_screens.dart';

/// A signed-out server (or a share whose password is gone) opens Add server filled in; otherwise its page.
void openLibraryServer(BuildContext context, WidgetRef ref, LibraryServer server, LibraryServerStatus status) {
  HapticFeedback.selectionClick();
  if (status is LibrarySignedOut) {
    showAddServerSheet(context, prefill: _prefillOf(ref, server));
    return;
  }
  if (server.kind.isShare) {
    openShare(context, server.sourceId);
  } else {
    openJellyfinServer(context, server.sourceId);
  }
}

AddServerPrefill _prefillOf(WidgetRef ref, LibraryServer server) {
  final share = ref.read(shareHubProvider.notifier).share(server.sourceId);
  if (share != null) {
    return AddServerPrefill(
      kind: share.kind == ShareKind.smb ? AddServerKind.smb : AddServerKind.webdav,
      address: share.url,
      username: share.userName,
    );
  }
  final record = ref.read(jellyfinHubProvider.notifier).server(server.sourceId);
  if (record != null) return AddServerPrefill(address: record.url, username: record.userName);
  return const AddServerPrefill();
}

/// Library's "Your servers" strip: one card per server and share (icon, name, status line), then "+ Add server". Nothing
/// is drawn when there are no servers.
class LibraryServersStrip extends ConsumerStatefulWidget {
  const LibraryServersStrip({super.key});

  @override
  ConsumerState<LibraryServersStrip> createState() => _LibraryServersStripState();
}

class _LibraryServersStripState extends ConsumerState<LibraryServersStrip> {
  List<int> _lastIds = const [];

  void _refreshIfChanged(List<LibraryServer> servers) {
    final ids = [for (final s in servers) s.sourceId];
    if (ids.length == _lastIds.length && ids.every(_lastIds.contains)) return;
    _lastIds = ids;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(libraryServerStatusProvider.notifier).refresh();
    });
  }

  void _open(LibraryServer server, LibraryServerStatus status) => openLibraryServer(context, ref, server, status);

  @override
  Widget build(BuildContext context) {
    final servers = ref.watch(libraryServersProvider);
    ref.watch(libraryServerStatusProvider);
    final store = ref.read(libraryServerStatusProvider.notifier);
    if (servers.isEmpty) return const SizedBox.shrink();
    _refreshIfChanged(servers);
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ServerShelfHeader(context.l10n.serversYourServers, icon: CupertinoIcons.tray_full),
          SizedBox(
            height: 58,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              children: [
                for (final server in servers) ...[
                  _card(context, server, store.status(server)),
                  const SizedBox(width: 10),
                ],
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showAddServerSheet(context),
                  child: Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                    decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.add, size: 16, color: accent),
                        const SizedBox(width: 6),
                        Text(context.l10n.serversAddServer, style: IosType.subheadline.semibold.copyWith(color: accent)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, LibraryServer server, LibraryServerStatus status) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: context.l10n.serversCardLabel(server.name, server.kind.title, status.text),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(server, status),
        child: Container(
          width: 236,
          height: 56,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              LibraryServerIcon(kind: server.kind),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(server.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    Text(
                      status.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption.copyWith(color: status.isProblem ? warningColor : palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Library with a server chip picked: that server's own movies or shows for the section (Movies & TV follows the shelf;
/// Anime takes the server's anime libraries), paged as it scrolls like the server page. Titles already saved in Yorin
/// carry the In library mark. When the server can't be reached it says so, with an Open button for the server.
///
/// A sliver, so Library can put it in its scroll view in place of its own grid.
class ServerLibraryGrid extends ConsumerStatefulWidget {
  const ServerLibraryGrid({super.key, required this.server, required this.section, this.saved = const {}});
  final LibraryServer server;
  final ServerLibrarySection section;

  /// URLs of the titles from this server that are in the Yorin library.
  final Set<String> saved;

  @override
  ConsumerState<ServerLibraryGrid> createState() => _ServerLibraryGridState();
}

class _ServerLibraryGridState extends ConsumerState<ServerLibraryGrid> {
  var _pager = ServerLibraryPager(const []);
  var _loading = false;
  var _started = false;
  String? _error;
  var _key = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void didUpdateWidget(ServerLibraryGrid old) {
    super.didUpdateWidget(old);
    if (old.server.sourceId != widget.server.sourceId || old.section != widget.section) _start();
  }

  Future<void> _start({bool force = false}) async {
    final key = '${widget.server.sourceId}-${widget.section.name}';
    if (!force && key == _key) return;
    _key = key;
    final status = ref.read(libraryServerStatusProvider.notifier);
    setState(() {
      _started = false;
      _error = null;
      _pager = ServerLibraryPager(const []);
    });
    try {
      final client = ref.read(jellyfinHubProvider.notifier).client(widget.server.sourceId);
      final libraries = await client.libraries();
      if (!mounted || key != _key) return;
      setState(() {
        _pager = ServerLibraryPager(ServerLibraryBrowse.parents(libraries, widget.section));
        _started = true;
      });
      status.markReachable(widget.server.sourceId);
      await _loadMore();
    } on Object catch (e) {
      if (!mounted || key != _key) return;
      setState(() {
        _started = true;
        _pager.stop();
        _error = '$e';
      });
      status.markFailed(widget.server.sourceId, e);
    }
  }

  /// The next page; a library that ran out moves on to the next one in the same call, so the grid keeps filling.
  Future<void> _loadMore() async {
    if (_loading || !_started) return;
    final key = _key;
    setState(() => _loading = true);
    final before = _pager.cards.length;
    try {
      while (true) {
        final next = _pager.next;
        if (next == null || _pager.cards.length != before) break;
        try {
          final client = ref.read(jellyfinHubProvider.notifier).client(widget.server.sourceId);
          final page = await client.library(next.parent, start: next.start, types: widget.section.itemTypes);
          if (!mounted || key != _key) return;
          _pager.receive(page.cards, page.total);
        } on Object catch (e) {
          if (mounted) _error = '$e';
          _pager.stop();
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final server = widget.server;
    final cards = _pager.cards;
    if (_error != null && cards.isEmpty) {
      return _message(context.l10n.serversCouldntLoad(server.name), CupertinoIcons.wifi_exclamationmark, _error!, retry: true);
    }
    if (cards.isEmpty && _pager.isComplete && _started) {
      return _message(context.l10n.serversNoneOn(widget.section.name, server.name), CupertinoIcons.tray_full, context.l10n.serversNoneForSection, retry: false);
    }
    return SliverMainAxisGroup(
      slivers: [
        ServerPosterGrid(
          count: cards.length,
          itemBuilder: (context, i) {
            final card = cards[i];
            if (card.url == cards.last.url) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
            return JellyfinPoster(key: ValueKey(card.url), sourceId: server.sourceId, card: card, inLibrary: widget.saved.contains(card.url));
          },
        ),
        if (_loading || !_started) const SliverToBoxAdapter(child: LoadingView()),
      ],
    );
  }

  Widget _message(String title, IconData icon, String detail, {required bool retry}) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: Spacing.l),
          child: EmptyStateView(
            icon: icon,
            title: title,
            message: detail,
            actions: [
              ServerPill(label: context.l10n.serversOpenName(widget.server.name), prominent: true, onPressed: () => openJellyfinServer(context, widget.server.sourceId)),
              if (retry) ServerPill(label: context.l10n.serversTryAgain, onPressed: () => _start(force: true)),
            ],
          ),
        ),
      );
}

/// The poster badge for a title from a server: the kind of the server, nothing for sources and add-ons.
class LibraryServerBadgeFor extends ConsumerWidget {
  const LibraryServerBadgeFor({super.key, required this.sourceId});
  final int sourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = LibraryServers.badge(sourceId, ref.watch(libraryServersProvider));
    return kind == null ? const SizedBox.shrink() : LibraryServerBadge(kind: kind);
  }
}
