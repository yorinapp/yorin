/// A shared folder on screen (iOS `SharesUI.swift`): one folder of a share, its folders then its video files (title, file
/// name, size, subtitles), with a search of this folder. A video plays straight away and lands in Continue watching as
/// its own title.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import '../../player/player_args.dart';
import 'jellyfin_screens.dart';
import 'server_entries.dart';
import 'server_records.dart';
import 'server_status.dart';
import 'server_widgets.dart';
import 'share_hub.dart';
import 'share_models.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';

void openShare(BuildContext context, int sourceId, {String path = '/'}) => Navigator.of(context)
    .push(YorinPageRoute<void>(builder: (_) => ShareFolderScreen(sourceId: sourceId, path: path)));

ServerTitle serverTitleOfShareEntry(int sourceId, ShareEntry entry) =>
    ServerTitle(sourceId: sourceId, url: entry.path, title: entry.title, kind: MediaKind.movie);

/// Stores the file as a title (once), then plays it from where it was left. Throws a readable message on failure.
Future<void> playShareFile(BuildContext context, WidgetRef ref, int sourceId, ShareEntry entry) async {
  final hub = ref.read(shareHubProvider.notifier);
  final share = hub.share(sourceId);
  if (share == null) throw ShareHubError.removed();
  var start = Duration.zero;
  try {
    final repo = ref.read(mediaRepositoryProvider);
    final stored = ShareEntryStore.store(
      repo,
      shareName: share.name,
      shareKind: share.kind,
      target: serverTitleOfShareEntry(sourceId, entry),
    );
    final id = stored.media.id;
    if (id != null) {
      final episode = repo.episodesOf(id).firstOrNull;
      if (episode != null && !episode.seen && episode.positionMs > 0) start = Duration(milliseconds: episode.positionMs);
    }
  } on Object {
    // Playing doesn't need the database.
  }
  final streams = await hub.browser(sourceId).streams(entry.path);
  if (streams.isEmpty) throw currentL10n().serversNoStream;
  final stream = streams.first;
  if (!context.mounted) return;
  context.push(
    Routes.player,
    extra: PlayerArgs(
      url: stream.url,
      headers: stream.headers,
      title: entry.title,
      subtitle: entry.name,
      subtitles: [for (final s in stream.subtitles) PlayerSubtitle(url: s.url, title: s.label, language: s.lang)],
      start: start,
    ),
  );
}

/// One folder of a share.
class ShareFolderScreen extends ConsumerStatefulWidget {
  const ShareFolderScreen({super.key, required this.sourceId, this.path = '/'});
  final int sourceId;
  final String path;

  @override
  ConsumerState<ShareFolderScreen> createState() => _ShareFolderScreenState();
}

class _ShareFolderScreenState extends ConsumerState<ShareFolderScreen> {
  final _query = TextEditingController();
  List<ShareEntry>? _entries;
  String? _error;
  String? _starting;

  bool get _isRoot => widget.path.isEmpty || widget.path == '/';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final status = ref.read(libraryServerStatusProvider.notifier);
    try {
      final entries = await ref.read(shareHubProvider.notifier).browser(widget.sourceId).list(widget.path);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _error = null;
      });
      status.markReachable(widget.sourceId);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
      status.markFailed(widget.sourceId, e);
    }
  }

  Future<void> _play(ShareEntry entry) async {
    if (_starting != null) return;
    setState(() => _starting = entry.path);
    try {
      await playShareFile(context, ref, widget.sourceId, entry);
    } on Object catch (e) {
      HapticFeedback.heavyImpact();
      if (mounted) {
        await showCupertinoDialog<void>(
          context: context,
          builder: (dialog) => YorinAlertDialog(
            title: Text(context.l10n.serversCouldntPlayFile),
            content: Text('$e'),
            actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonOk))],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = null);
    }
  }

  String _details(ShareEntry entry) {
    final parts = [entry.name];
    final size = entry.size;
    if (size != null) parts.add(_size(size));
    if (entry.subtitles.isNotEmpty) parts.add(currentL10n().serversSubtitlesCount(entry.subtitles.length));
    return parts.join(' · ');
  }

  static String _size(int bytes) {
    if (bytes >= 1000000000) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
    if (bytes >= 1000000) return '${(bytes / 1e6).round()} MB';
    return '${(bytes / 1e3).round()} KB';
  }

  Widget _fileRow(ShareEntry entry) {
    final palette = context.palette;
    final opener = ref.watch(serverTitleOpenerProvider);
    final title = serverTitleOfShareEntry(widget.sourceId, entry);
    return ServerRow(
      leading: SizedBox(
        width: 28,
        child: _starting == entry.path
            ? const CupertinoActivityIndicator()
            : Icon(CupertinoIcons.play_rectangle_fill, color: palette.primary),
      ),
      title: entry.title,
      subtitle: _details(entry),
      chevron: false,
      onTap: _starting == null ? () => _play(entry) : null,
      onLongPress: () => showYorinMenu(context, [
        YorinMenuAction(label: context.l10n.serversAddToLibrary, onTap: () { ServerLibraryAdder.add(ref, title); }),
      ]),
      trailing: opener == null
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(36, 36),
              onPressed: () => opener(context, title),
              child: Icon(CupertinoIcons.info_circle, color: palette.primary),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(shareHubProvider);
    final palette = context.palette;
    final share = ref.read(shareHubProvider.notifier).share(widget.sourceId);
    final entries = _entries;
    final shown = entries == null ? const <ShareEntry>[] : ShareListing.search(entries, _query.text);
    return ServerPage.list(
      title: _isRoot ? (share?.name ?? context.l10n.serversSharedFolder) : ShareListing.lastSegment(widget.path),
      onRefresh: _load,
      children: [
        SearchFieldRow(controller: _query, placeholder: context.l10n.serversSearchFolder, onChanged: (_) => setState(() {})),
        const SizedBox(height: Spacing.m),
        if (_error != null) ServerWarning(_error!, onRetry: _load),
        if (entries == null && _error == null) const LoadingView(),
        if (entries != null)
          GroupedSection(
            children: [
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Text(
                    _query.text.isEmpty ? context.l10n.serversNoFolderItems : context.l10n.serversNothingMatchesQuery(_query.text),
                    style: IosType.subheadline.copyWith(color: palette.secondaryText),
                  ),
                ),
              for (final entry in shown)
                if (entry.folder)
                  ServerRow(
                    leading: Icon(CupertinoIcons.folder_fill, color: palette.primary, size: 24),
                    title: entry.name,
                    minHeight: 48,
                    onTap: () => openShare(context, widget.sourceId, path: entry.path),
                  )
                else
                  _fileRow(entry),
            ],
          ),
        if (_isRoot && share != null) ServerNote(share.subtitle),
        if (_isRoot && share != null)
          ServerRemoveRow(
            target: ServerRemovalTarget(kind: ServerRemovalKind.share, id: widget.sourceId, name: share.name),
            onRemoved: () => Navigator.of(context).maybePop(),
          ),
      ],
    );
  }
}

/// A share row: icon, name, "WebDAV · host/path · user" (or the missing-password line in orange).
class ShareRow extends ConsumerWidget {
  const ShareRow({super.key, required this.share, this.iconSize = 36, this.onTap});
  final ShareRecord share;
  final double iconSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(shareHubProvider);
    final ready = ref.read(shareHubProvider.notifier).hasPassword(share);
    return ServerRow(
      leading: ServerIconTile(
        icon: share.kind == ShareKind.smb ? CupertinoIcons.desktopcomputer : CupertinoIcons.folder_fill,
        color: share.kind == ShareKind.smb ? warningColor : const Color(0xFF30B0C7),
        size: iconSize,
      ),
      title: share.name,
      subtitle: ready ? share.subtitle : context.l10n.serversPasswordMissing,
      problem: !ready,
      onTap: onTap ?? () => openShare(context, share.sourceId),
      onLongPress: () => showServerRowMenu(
        context,
        ref,
        ServerRemovalTarget(kind: ServerRemovalKind.share, id: share.sourceId, name: share.name),
      ),
    );
  }
}
