/// Anime Browse › Sources: the installed anime and video sources, each opening its listing (iOS `MediaSourceView`),
/// above the add-ons and servers.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../sources/media/media_providers.dart';
import '../servers/server_widgets.dart' show ServerRow;
import 'media_source_screen.dart';
import '../../l10n/l10n.dart';

class InstalledMediaSourcesSection extends ConsumerWidget {
  const InstalledMediaSourcesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedMediaSourcesProvider).value ?? const [];
    if (installed.isEmpty) return const SizedBox.shrink();
    return GroupedSection(
      header: context.l10n.mediaSources,
      separatorIndent: Spacing.l + 36 + Spacing.m,
      children: [
        for (final source in installed)
          ServerRow(
            leading: _Icon(url: source.entry.iconUrl?.toString()),
            title: source.entry.name,
            onTap: () => pushMediaSource(context, source.id),
          ),
      ],
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon({this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: CupertinoColors.systemGrey4, borderRadius: BorderRadius.circular(8)),
      child: const Icon(CupertinoIcons.play_rectangle, size: 20, color: CupertinoColors.white),
    );
    final link = url;
    if (link == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: CachedNetworkImage(
        imageUrl: link,
        width: 36,
        height: 36,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => fallback,
        placeholder: (_, _) => fallback,
      ),
    );
  }
}
