/// Small widgets the Books screens share: a catalog cover, a book row, the accent capsule, a format pill, a shelf cell.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../library/novel_components.dart';
import 'book_catalog_client.dart';
import '../../../design/widgets/detent_sheet.dart';
import '../../../design/widgets/page_sheet.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../l10n/l10n.dart';

/// A catalog cover: loaded with the catalog's sign-in when the cover is on its own origin only.
class BookCover extends StatelessWidget {
  const BookCover({super.key, required this.url, required this.title, this.client, this.radius = 6});
  final String? url;
  final String title;
  final BookCatalogClient? client;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final target = url;
    return NovelCover(
      title: title,
      coverUrl: target,
      radius: radius,
      headers: target == null || client == null ? const {} : client!.headersFor(target),
    );
  }
}

/// A book in a list: cover, title, authors.
class BookRow extends StatelessWidget {
  const BookRow({super.key, required this.entry, required this.client, this.onTap});
  final BookEntry entry;
  final BookCatalogClient client;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 66),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 44, child: BookCover(url: entry.thumbnail ?? entry.cover, title: entry.title, client: client)),
              const SizedBox(width: Spacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.medium.copyWith(color: palette.onSurface)),
                    if (entry.authorLine.isNotEmpty)
                      Text(entry.authorLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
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

/// The full-width accent capsule of a sheet's main action.
class BookAccentButton extends StatelessWidget {
  const BookAccentButton({super.key, required this.label, this.icon, this.busy = false, this.onPressed});
  final String label;
  final IconData? icon;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = context.novelsOnAccent;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onPressed,
        child: Opacity(
          opacity: onPressed == null && !busy ? 0.5 : 1,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: context.novelsAccent, shape: const StadiumBorder()),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy) CupertinoActivityIndicator(radius: 8, color: ink) else if (icon != null) Icon(icon, size: 16, color: ink),
                const SizedBox(width: 8),
                Text(label, style: IosType.subheadline.semibold.copyWith(color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "EPUB", "Light novel": a tinted capsule.
class BookPill extends StatelessWidget {
  const BookPill(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: ShapeDecoration(color: context.novelsAccent.withValues(alpha: 0.22), shape: const StadiumBorder()),
        child: Text(text, style: IosType.caption.semibold.copyWith(color: context.palette.onSurface)),
      );
}

/// A warning line (orange, a glyph).
class BookWarning extends StatelessWidget {
  const BookWarning(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(CupertinoIcons.exclamationmark_triangle, size: 14, color: Color(0xFFFF9500)),
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: IosType.footnote.copyWith(color: const Color(0xFFFF9500)))),
        ],
      );
}

/// One cover with its title and a line under it, in a shelf.
class BookShelfCell extends StatelessWidget {
  const BookShelfCell({super.key, required this.title, required this.subtitle, required this.coverUrl, required this.onTap, this.client});
  static const width = 104.0;

  final String title;
  final String subtitle;
  final String? coverUrl;
  final VoidCallback onTap;
  final BookCatalogClient? client;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: subtitle.isEmpty ? title : '$title, $subtitle',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              BookCover(url: coverUrl, title: title, client: client, radius: 8),
              const SizedBox(height: 4),
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.footnote.medium.copyWith(color: palette.onSurface)),
              if (subtitle.isNotEmpty)
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(color: palette.secondaryText)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sheet that is a scrollable page with a Done button (iOS `NavigationStack` in a `.sheet`, the inline title and a
/// `.confirmationAction` Done on the toolbar, 16 points below the sheet's top). With [mediumDetent] it has
/// `.presentationDetents([.medium, .large])` (`BookSheet.swift:84`, `BookPublicationSheet.swift:166`, the book
/// files): floating at half height, dragged up to large. Without, `[.large]` (`BookSheet.swift:182`, Find a copy): a
/// page sheet over the scaled-back page. Both close with a downward swipe.
Future<T?> showBookSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  bool mediumDetent = true,
  String? doneLabel,
}) {
  Widget page(BuildContext sheet) {
    final palette = sheet.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        middle: Text(title),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(sheet).pop(),
          child: Text(doneLabel ?? sheet.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: DefaultTextStyle(style: IosType.body.copyWith(color: palette.onSurface), child: builder(sheet)),
      ),
    );
  }

  return mediumDetent ? showDetentSheet<T>(context, builder: page) : showPageSheet<T>(context, page);
}
