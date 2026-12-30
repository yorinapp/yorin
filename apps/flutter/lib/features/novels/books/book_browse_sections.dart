/// The Books Browse list's "Book servers" section (iOS `NovelBrowseView.bookServers`): Project Gutenberg (built in)
/// and the saved OPDS servers, with Add a book server. Register [bookBrowseSection] in [novelBrowseSectionsProvider].
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../library/novel_components.dart';
import '../novels_routes.dart';
import 'book_discover.dart' show BookDiscoverSections;
import 'book_server_sheet.dart';
import 'book_servers.dart';
import '../../recents/row_swipe_actions.dart';
import '../../../l10n/l10n.dart';

/// iOS `BookServerPreset.symbol`.
String presetSymbol(BookServerPreset preset) => switch (preset) {
      BookServerPreset.calibreWeb => 'books.vertical.fill',
      BookServerPreset.kavita => 'square.stack.3d.up.fill',
      BookServerPreset.komga => 'server.rack',
      BookServerPreset.standardEbooks => 'text.book.closed.fill',
      BookServerPreset.other => 'network',
    };

/// What draws where the host has no SF Symbols (Android, tests).
IconData presetIcon(BookServerPreset preset) => switch (preset) {
      BookServerPreset.calibreWeb => CupertinoIcons.book,
      BookServerPreset.kavita => CupertinoIcons.square_stack_3d_up_fill,
      BookServerPreset.komga => CupertinoIcons.cloud,
      BookServerPreset.standardEbooks => CupertinoIcons.book_fill,
      BookServerPreset.other => CupertinoIcons.globe,
    };

Widget bookBrowseSection(BuildContext context, WidgetRef ref) => const BookServersSection();

/// iOS `BookDiscoverSections`, first in the Books Browse list.
Widget bookDiscoverSection(BuildContext context, WidgetRef ref) => const BookDiscoverSections();

/// iOS `BrowseSourcesView.serverSections` for `.novels`: "Catalogs", Project Gutenberg and the servers, without Add.
Widget bookCatalogsSection(BuildContext context, WidgetRef ref) => const BookServersSection(catalogs: true);

/// Whether a book server is saved (iOS `hasServers` for `.novels`).
final bookHasServersProvider = Provider<bool>((ref) => ref.watch(bookServerStoreProvider).servers.isNotEmpty);

class BookServersSection extends ConsumerWidget {
  const BookServersSection({super.key, this.catalogs = false});

  /// The Sources list's "Catalogs" section: no footer and no Add a book server.
  final bool catalogs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(bookServerStoreProvider).servers;
    return GroupedSection(
        header: catalogs ? context.l10n.novelsBooksCatalogs : context.l10n.novelsBooksServers,
        footer: catalogs ? null : context.l10n.novelsBooksServersFooter,
        children: [
      _Row(
        symbol: 'text.book.closed.fill',
        icon: CupertinoIcons.book_fill,
        name: 'Project Gutenberg',
        subtitle: context.l10n.novelsBooksGutenbergSubtitle,
        onTap: () => pushNovelPage(context, NovelRoutes.gutenberg),
      ),
      // iOS `.swipeActions`: Remove (destructive), then Edit tinted blue.
      for (final server in servers)
        RowSwipeActions(
          trailing: [
            RowSwipeAction(
              label: context.l10n.novelsBooksRemove,
              icon: CupertinoIcons.trash,
              color: CupertinoColors.systemRed.resolveFrom(context),
              onTap: () => ref.read(bookServerStoreProvider.notifier).remove(server),
            ),
            RowSwipeAction(
              label: context.l10n.novelsBooksEdit,
              icon: CupertinoIcons.pencil,
              color: CupertinoColors.systemBlue.resolveFrom(context),
              onTap: () => showBookServerSheet(context, editing: server),
            ),
          ],
          child: _Row(
            symbol: presetSymbol(server.preset),
            icon: presetIcon(server.preset),
            name: server.name,
            subtitle: server.preset.title,
            onTap: () => pushNovelPage(context, NovelRoutes.bookServer(server.sourceId)),
          ),
        ),
      if (!catalogs)
      PressableRow(
        onTap: () => showBookServerSheet(context),
        child: Row(children: [
          Icon(CupertinoIcons.add, size: 18, color: context.novelsAccentText),
          const SizedBox(width: 12),
          Text(context.l10n.novelsBooksAddServer, style: IosType.body.copyWith(color: context.palette.onSurface)),
        ]),
      ),
    ]);
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.symbol, required this.icon, required this.name, required this.subtitle, required this.onTap});

  /// iOS `BookServerRow.symbol`, drawn at the body size; [icon] where SF Symbols aren't available.
  final String symbol;
  final IconData icon;
  final String name;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      child: PressableRow(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: context.novelsAccent.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
            child: Center(child: SfSymbol(symbol, size: IosType.body.fontSize!, color: context.novelsAccentText, fallback: icon)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: IosType.body.copyWith(color: palette.onSurface)),
              Text(subtitle, style: IosType.caption.copyWith(color: context.novelsMuted)),
            ]),
          ),
          Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText),
        ]),
      ),
    );
  }
}
