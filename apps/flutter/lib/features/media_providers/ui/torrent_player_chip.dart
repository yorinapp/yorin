import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/widgets/ios_type.dart';
import '../providers.dart';
import '../torrent/torrent_engine.dart';
import '../../../l10n/l10n.dart';

/// The player's P2P chip while a torrent plays (the desktop's chip): "P2P · Finding peers…", "P2P · 12 peers · 3.4
/// MB/s", "P2P · VPN lost: paused". Refreshed every two seconds while the controls show.
class TorrentPlayerChip extends ConsumerStatefulWidget {
  const TorrentPlayerChip({super.key, required this.url, this.compact = false});

  final String url;
  final bool compact;

  @override
  ConsumerState<TorrentPlayerChip> createState() => _TorrentPlayerChipState();
}

class _TorrentPlayerChipState extends ConsumerState<TorrentPlayerChip> {
  TorrentStreamStatus? _status;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _look());
    _look();
  }

  @override
  void didUpdateWidget(TorrentPlayerChip old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _look();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    final status = await ref.read(torrentStreamingProvider).status(widget.url);
    if (mounted) setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final lost = status?.vpnLost ?? false;
    final showLine = status != null && (!widget.compact || lost || status.phase == TorrentPhase.findingPeers);
    return Semantics(
      label: context.l10n.mediaPeerToPeerTorrentStatus(status?.line ?? ''),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: ShapeDecoration(
          color: (lost ? const Color(0xFFFF3B30) : const Color(0xFFFF9500)).withValues(alpha: 0.4),
          shape: const StadiumBorder(),
        ),
        child: DefaultTextStyle(
          style: IosType.caption.copyWith(color: const Color(0xFFFFFFFF)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.dot_radiowaves_left_right, size: 13, color: Color(0xFFFFFFFF)),
              const SizedBox(width: 5),
              const Text('P2P', style: TextStyle(fontWeight: FontWeight.w700)),
              if (showLine) ...[
                const SizedBox(width: 5),
                Flexible(child: Text(status.line, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
