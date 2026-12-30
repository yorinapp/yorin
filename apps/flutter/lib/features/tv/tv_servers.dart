/// TV Library's "Your servers" row (Android `TvServers.kt`): a focusable card per server and share, then "Add server".
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../l10n/l10n.dart';
import '../servers/library_servers.dart';
import '../servers/server_widgets.dart';
import 'tv_widgets.dart';

/// A server or share with the line under its name.
class TvServerEntry {
  const TvServerEntry({required this.server, required this.status});

  final LibraryServer server;
  final LibraryServerStatus status;
}

class TvServersRow extends StatelessWidget {
  const TvServersRow({super.key, required this.servers, required this.onOpen, required this.onAdd});

  final List<TvServerEntry> servers;
  final ValueChanged<TvServerEntry> onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final cardHeight = layout.px(124);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(left: layout.px(TvSizes.rowPad), top: layout.px(10)),
          child: Text(
            context.l10n.serversYourServers,
            style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), fontWeight: FontWeight.w600, color: TvMetrics.text),
          ),
        ),
        TvRow(
          itemCount: servers.length + 1,
          itemWidth: layout.px(TvSizes.stillWidth),
          height: cardHeight + layout.px(48),
          itemBuilder: (context, index) {
            if (index == servers.length) {
              return _TvServerCard(
                height: cardHeight,
                label: context.l10n.serversAddServer,
                icon: ServerIconTile(icon: CupertinoIcons.add, color: TvAccent.of(context), size: layout.px(72)),
                title: context.l10n.serversAddServer,
                onSelect: onAdd,
              );
            }
            final entry = servers[index];
            return _TvServerCard(
              height: cardHeight,
              label: context.l10n.serversCardLabel(entry.server.name, entry.server.kind.title, entry.status.text),
              icon: LibraryServerIcon(kind: entry.server.kind, size: layout.px(72)),
              title: entry.server.name,
              subtitle: entry.status.text,
              problem: entry.status.isProblem,
              onSelect: () => onOpen(entry),
            );
          },
        ),
      ],
    );
  }
}

class _TvServerCard extends StatelessWidget {
  const _TvServerCard({
    required this.height,
    required this.label,
    required this.icon,
    required this.title,
    this.subtitle,
    this.problem = false,
    required this.onSelect,
  });

  final double height;
  final String label;
  final Widget icon;
  final String title;
  final String? subtitle;
  final bool problem;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return SizedBox(
      height: height,
      child: TvFocusable(
        semanticLabel: label,
        focusedScale: 1.06,
        borderRadius: BorderRadius.circular(layout.px(24)),
        onSelect: onSelect,
        child: ColoredBox(
          color: TvMetrics.raised,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: layout.px(28)),
            child: Row(
              spacing: layout.px(24),
              children: [
                icon,
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), fontWeight: FontWeight.w600, color: TvMetrics.text),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: layout.px(TvSizes.small),
                            color: problem ? warningColor : TvMetrics.secondaryText,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
