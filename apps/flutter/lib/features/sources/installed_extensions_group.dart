/// Settings › Sources › Manga and Anime: every extension installed on this device, whatever repository it came from
/// (native `ExtensionsScreen`'s Untrusted and Installed sections, apps/android/.../ui/browse/extension/ExtensionsScreen.kt).
/// Untrusted extensions come first with Trust and Uninstall; extensions that did not load say why; the rest open
/// their sheet. The repository pages list what a repository offers; this group is how a shared extension with no known
/// repository (Mihon's, Keiyoushi's, Aniyomi's own apps) is found, trusted and removed.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'source_sheet.dart' show confirmTrust, confirmUninstall, showInstalledSourceSheet;
import 'source_widgets.dart';
import 'sources_catalog.dart';

/// The host-listed extensions of [tab], untrusted first, then the ones that did not load, then the rest by name.
List<InstalledExtensionItem> installedExtensionRows(Iterable<InstalledExtensionItem> items, SourcesTab tab) => [
      for (final e in items)
        if (e.mihon != null && e.tabs.contains(tab)) e,
    ]..sort((a, b) {
        int rank(InstalledExtensionItem e) => e.isUntrusted ? 0 : (e.mihon!.loaded ? 2 : 1);
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

class InstalledExtensionsGroup extends ConsumerWidget {
  const InstalledExtensionsGroup({super.key, required this.tab});
  final SourcesTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = installedExtensionRows(ref.watch(installedExtensionsProvider), tab);
    if (rows.isEmpty) return const SizedBox.shrink();
    final untrusted = [for (final e in rows) if (e.isUntrusted) e];
    final others = [for (final e in rows) if (!e.isUntrusted) e];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (untrusted.isNotEmpty) ...[
          SourcesSectionLabel(context.l10n.browseUntrustedExtensions.toUpperCase()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SourcesCard(children: [for (final e in untrusted) _ExtensionRow(item: e)]),
          ),
        ],
        if (others.isNotEmpty) ...[
          SourcesSectionLabel('${context.l10n.browseInstalledExtensions.toUpperCase()} · ${others.length}'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SourcesCard(children: [for (final e in others) _ExtensionRow(item: e)]),
          ),
        ],
      ],
    );
  }
}

class _ExtensionRow extends ConsumerWidget {
  const _ExtensionRow({required this.item});
  final InstalledExtensionItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final mihon = item.mihon!;
    final secondary = secondaryLabel(context);
    final String line;
    if (item.isUntrusted) {
      line = context.l10n.browseLineUntrusted;
    } else if (!mihon.loaded) {
      line = item.brokenReason ?? '';
    } else {
      line = [item.detail, if (mihon.isShared) context.l10n.browseSharedExtension].where((p) => p.isNotEmpty).join(' · ');
    }
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(showInstalledSourceSheet(context, item)),
              child: Row(
                children: [
                  SourceMark(name: item.name, url: item.iconUrl, data: item.icon == null ? null : SourceIconData(file: item.icon), showsDot: false),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(item.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                            ),
                            const SizedBox(width: 6),
                            SourceBadge(item.badge),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(line,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption.copyWith(color: item.isUntrusted || !mihon.loaded ? CupertinoColors.systemRed.resolveFrom(context) : secondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (item.isUntrusted)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(44, 32),
                      onPressed: () => unawaited(confirmUninstall(context, ref, item, 0)),
                      child: Text(context.l10n.browseUninstall, style: IosType.subheadline.copyWith(color: CupertinoColors.systemRed.resolveFrom(context))),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(44, 32),
                      onPressed: () => unawaited(confirmTrust(context, ref, item, 0)),
                      child: Text(context.l10n.browseActionTrust, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
