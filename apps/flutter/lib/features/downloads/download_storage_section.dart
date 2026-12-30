/// Settings, Downloads: how much space downloads take, in total and for the largest series, with delete (port of
/// `DownloadStorageSection.swift`). The download manager lists them all.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/downloads/downloaded_library.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'downloaded_manga_screen.dart';
import 'downloads_model.dart';
import 'downloads_screen.dart';
import 'downloads_widgets.dart';
import '../../design/widgets/yorin_page_route.dart';

class DownloadStorageSection extends ConsumerWidget {
  const DownloadStorageSection({super.key});

  static const shownSeries = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final library = ref.watch(downloadedLibraryProvider);
    final items = library.value ?? const <DownloadedManga>[];
    final shown = sortedDownloads(items, DownloadsSort.size).take(shownSeries).toList();
    final actions = ref.read(downloadsActionsProvider);
    final l10n = context.l10n;
    return SettingsGroup(
      header: l10n.downloadsStorage,
      hasLeading: false,
      footer: items.isEmpty ? null : l10n.downloadsStorageFooter,
      children: [
        SettingsRow(
          title: l10n.downloadsStorageUsed,
          subtitle: library.hasValue ? summaryText(items, l10n: l10n) : null,
          icon: CupertinoIcons.floppy_disk,
          symbol: 'internaldrive.fill',
          color: CupertinoColors.systemGrey,
          chevron: false,
          trailing: library.hasValue
              ? Text(sizeText(totalSize(items)), style: IosType.body.tabular.copyWith(color: palette.secondaryText))
              : const CupertinoActivityIndicator(),
        ),
        for (final item in shown)
          SwipeToDelete(
            id: 'storage-${item.id}',
            confirm: () => confirmDestructive(
              context,
              title: l10n.downloadsDeleteAllOf(item.title),
              action: l10n.downloadsDeleteSize(sizeText(item.size)),
            ),
            onDelete: () => actions.deleteManga(item),
            child: GestureDetector(
              onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => DownloadedMangaScreen(itemId: item.id))),
              child: ColoredBox(
                color: palette.surface,
                child: DownloadedMangaRow(item: item),
              ),
            ),
          ),
        if (items.length > shownSeries)
          SettingsRow(
            title: l10n.downloadsAllSeries(items.length),
            onTap: () => pushSettingsPage(context, l10n.libraryDownloads, const DownloadsScreen()),
          ),
      ],
    );
  }
}
