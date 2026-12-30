/// Pieces the server screens share: icon tiles, rows, the page frame, inset fields, the removal confirmation.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import 'jellyfin_hub.dart';
import 'library_servers.dart';
import 'share_hub.dart';
import 'suwayomi_hub.dart';
import 'yorin_server_hub.dart';
import '../../design/widgets/yorin_menu.dart';
import '../downloads/downloads_widgets.dart' show confirmDestructive;
import '../novels/books/book_servers.dart' show bookServerStoreProvider;

/// The orange of a warning line ("Signed out", "Can't reach").
const warningColor = Color(0xFFFF9500);
const _indigo = Color(0xFF5856D6);
const _green = Color(0xFF34C759);
const _teal = Color(0xFF30B0C7);
const _purple = Color(0xFFAF52DE);

/// Jellyfin and Emby: a server; WebDAV: a folder; SMB: a network drive.
IconData serverKindIcon(LibraryServerKind kind) => switch (kind) {
      LibraryServerKind.jellyfin || LibraryServerKind.emby => CupertinoIcons.tray_full,
      LibraryServerKind.webdav => CupertinoIcons.folder_fill,
      LibraryServerKind.smb => CupertinoIcons.desktopcomputer,
    };

Color serverKindColor(LibraryServerKind kind) => switch (kind) {
      LibraryServerKind.jellyfin => _indigo,
      LibraryServerKind.emby => _green,
      LibraryServerKind.webdav => _teal,
      LibraryServerKind.smb => warningColor,
    };

/// A server's tile: its glyph on the kind's colour.
class ServerIconTile extends StatelessWidget {
  const ServerIconTile({super.key, required this.icon, required this.color, this.size = 36});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size / 4),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color.lerp(color, const Color(0xFFFFFFFF), 0.18)!, color],
            ),
          ),
          child: Icon(icon, size: size * 0.5, color: const Color(0xFFFFFFFF)),
        ),
      );
}

class LibraryServerIcon extends StatelessWidget {
  const LibraryServerIcon({super.key, required this.kind, this.size = 36});
  final LibraryServerKind kind;
  final double size;

  @override
  Widget build(BuildContext context) => ServerIconTile(icon: serverKindIcon(kind), color: serverKindColor(kind), size: size);
}

/// A Suwayomi server's tile: the book glyph on Suwayomi's purple.
class SuwayomiIcon extends StatelessWidget {
  const SuwayomiIcon({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => ServerIconTile(icon: CupertinoIcons.book_fill, color: _purple, size: size);
}

/// The small corner badge on a library poster from a server, so those titles stand out under "All".
class LibraryServerBadge extends StatelessWidget {
  const LibraryServerBadge({super.key, required this.kind});
  final LibraryServerKind kind;

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.serversFromKind(kind.title),
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: serverKindColor(kind),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0x59FFFFFF), width: 0.5),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Icon(serverKindIcon(kind), size: 11, color: const Color(0xFFFFFFFF)),
        ),
      );
}

/// A page with an inline title over [slivers], an optional pull to refresh and room at the bottom.
class ServerPage extends StatelessWidget {
  const ServerPage({super.key, required this.title, required this.slivers, this.onRefresh, this.trailing});

  /// A page of plain rows.
  ServerPage.list({super.key, required this.title, required List<Widget> children, this.onRefresh, this.trailing})
      : slivers = [SliverList(delegate: SliverChildListDelegate(children))];

  final String title;
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => InlineTitlePage(
        title: title,
        trailing: trailing,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (onRefresh != null) CupertinoSliverRefreshControl(onRefresh: onRefresh),
            SliverSafeArea(
              sliver: SliverPadding(
                padding: const EdgeInsets.only(top: Spacing.m, bottom: Spacing.xxl),
                sliver: SliverMainAxisGroup(slivers: slivers),
              ),
            ),
          ],
        ),
      );
}

/// A row of a grouped card: leading widget, a title and a subtitle (orange when it is a [problem]), a chevron.
class ServerRow extends StatelessWidget {
  const ServerRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.problem = false,
    this.chevron = true,
    this.badge,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.minHeight = 56,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final bool problem;
  final bool chevron;
  final String? badge;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final row = PressableRow(
      minHeight: minHeight,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: Spacing.m)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: problem ? warningColor : palette.secondaryText),
                  ),
              ],
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: Spacing.s),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(100)),
              child: Text(badge!, style: IosType.caption.bold.copyWith(color: palette.onPrimary)),
            ),
          ],
          ?trailing,
          if (chevron && onTap != null) ...[
            const SizedBox(width: Spacing.xs),
            Icon(CupertinoIcons.chevron_right, size: 14, color: palette.onSurface.withValues(alpha: 0.3)),
          ],
        ],
      ),
    );
    if (onLongPress == null) return row;
    return GestureDetector(behavior: HitTestBehavior.opaque, onLongPress: onLongPress, child: row);
  }
}

/// A short paragraph in the secondary colour, inset like a section footer.
class ServerNote extends StatelessWidget {
  const ServerNote(this.text, {super.key, this.centered = false, this.padding = const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l)});
  final String text;
  final bool centered;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Text(
          text,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: IosType.footnote.copyWith(color: context.palette.secondaryText),
        ),
      );
}

/// An orange line with a warning glyph (a failed load).
class ServerWarning extends StatelessWidget {
  const ServerWarning(this.text, {super.key, this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: warningColor),
            ),
            const SizedBox(width: Spacing.s),
            Expanded(child: Text(text, style: IosType.footnote.copyWith(color: warningColor))),
            if (onRetry != null)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 24),
                onPressed: onRetry,
                child: Text(context.l10n.serversTryAgain, style: IosType.footnote.semibold.copyWith(color: context.palette.primary)),
              ),
          ],
        ),
      );
}

/// A text field in the iOS "field box" look: 48 high, a 12-point fill at 6% of the text colour.
class ServerField extends StatelessWidget {
  const ServerField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.obscure = false,
    this.url = false,
    this.focusNode,
    this.textInputAction,
    this.onSubmitted,
    this.onChanged,
    this.autofillHints,
  });

  final TextEditingController controller;
  final String placeholder;
  final bool obscure;
  final bool url;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Iterable<String>? autofillHints;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 48,
      child: CupertinoTextField(
        controller: controller,
        focusNode: focusNode,
        placeholder: placeholder,
        obscureText: obscure,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.none,
        keyboardType: url ? TextInputType.url : TextInputType.text,
        textInputAction: textInputAction,
        autofillHints: autofillHints,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        style: IosType.body.copyWith(color: palette.onSurface),
        placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
        cursorColor: palette.primary,
        decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// A filled capsule button (SwiftUI `.borderedProminent` with a capsule shape), or a tinted one when not [prominent].
class ServerButton extends StatelessWidget {
  const ServerButton({super.key, required this.label, required this.onPressed, this.busy = false, this.prominent = true, this.height = 48});
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool prominent;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fill = prominent ? palette.primary : palette.primary.withValues(alpha: 0.14);
    final ink = prominent ? palette.onPrimary : palette.readableAccent(palette.background);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: Size(44, height),
      color: fill,
      disabledColor: fill.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(100),
      onPressed: busy ? null : onPressed,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Center(
          child: busy
              ? CupertinoActivityIndicator(color: ink)
              : Text(label, style: IosType.body.semibold.copyWith(color: ink)),
        ),
      ),
    );
  }
}

/// Small capsule buttons on a list row (Install, Update, Remove).
class ServerPill extends StatelessWidget {
  const ServerPill({super.key, required this.label, required this.onPressed, this.prominent = false, this.destructive = false});
  final String label;
  final VoidCallback onPressed;
  final bool prominent;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = destructive ? const Color(0xFFFF3B30) : palette.readableAccent(palette.background);
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      minimumSize: const Size(44, 30),
      color: prominent ? palette.primary : tint.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(100),
      onPressed: onPressed,
      child: Text(label, style: IosType.subheadline.semibold.copyWith(color: prominent ? palette.onPrimary : tint)),
    );
  }
}

/// The horizontal capsule tabs of a server page (Home, then each library).
class ServerChips extends StatelessWidget {
  const ServerChips({super.key, required this.items, required this.selected, required this.onSelected});
  final List<({String id, String title})> items;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: Spacing.s),
        itemBuilder: (context, i) {
          final item = items[i];
          final on = item.id == selected;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(item.id);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? palette.primary : palette.onSurface.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(item.title, style: IosType.subheadline.semibold.copyWith(color: on ? palette.onPrimary : palette.onSurface)),
            ),
          );
        },
      ),
    );
  }
}

/// A section's heading row for horizontal poster shelves.
class ServerShelfHeader extends StatelessWidget {
  const ServerShelfHeader(this.title, {super.key, this.icon});
  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.s),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: palette.readableAccent(palette.background)), const SizedBox(width: 6)],
          Expanded(child: Text(title, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
        ],
      ),
    );
  }
}

// MARK: Removal

enum ServerRemovalKind { suwayomi, yorinServer, jellyfin, share, book }

/// A server (Suwayomi, Yorin, Jellyfin/Emby, shared folder or book catalog) the user is about to remove.
class ServerRemovalTarget {
  const ServerRemovalTarget({required this.kind, required this.id, required this.name});
  final ServerRemovalKind kind;
  final int id;
  final String name;

  /// What happens to the titles that came from the server.
  String get message => switch (kind) {
        ServerRemovalKind.suwayomi =>
          currentL10n().serversRemoveSuwayomiMessage,
        ServerRemovalKind.yorinServer =>
          currentL10n().serversRemoveYorinMessage,
        _ => currentL10n().serversRemoveMessage,
      };

  Future<void> remove(WidgetRef ref) async {
    switch (kind) {
      case ServerRemovalKind.suwayomi:
        final yorin = ref.read(yorinServerHubProvider.notifier).connectionForSuwayomi(id);
        if (yorin != null) {
          await ref.read(yorinServerHubProvider.notifier).disconnect(yorin.serverId);
        } else {
          final hub = ref.read(suwayomiHubProvider.notifier);
          final server = hub.server(id);
          if (server != null) await hub.remove(server);
        }
      case ServerRemovalKind.yorinServer:
        await ref.read(yorinServerHubProvider.notifier).disconnect(id);
      case ServerRemovalKind.jellyfin:
        final hub = ref.read(jellyfinHubProvider.notifier);
        final server = hub.server(id);
        if (server != null) await hub.remove(server);
      case ServerRemovalKind.share:
        final hub = ref.read(shareHubProvider.notifier);
        final share = hub.share(id);
        if (share != null) await hub.remove(share);
      case ServerRemovalKind.book:
        final store = ref.read(bookServerStoreProvider.notifier);
        final server = store.server(id);
        if (server != null) await store.remove(server);
    }
  }
}

/// The confirmation every server removal goes through (iOS `serverRemovalDialog`, a `confirmationDialog`): "Remove
/// `name`?", what happens to its titles, a destructive Remove server and Cancel. Returns whether the server was removed.
Future<bool> confirmServerRemoval(BuildContext context, WidgetRef ref, ServerRemovalTarget target) async {
  final confirmed = await confirmDestructive(context, title: context.l10n.serversRemoveTitle(target.name), action: context.l10n.serversRemoveServer, message: target.message);
  if (!confirmed) return false;
  await target.remove(ref);
  return true;
}

/// Long-press menu on a server row: "Remove server".
Future<void> showServerRowMenu(BuildContext context, WidgetRef ref, ServerRemovalTarget target) => showYorinMenu(context, [
  YorinMenuAction(label: context.l10n.serversRemoveServer, destructive: true, onTap: () { confirmServerRemoval(context, ref, target); }),
]);

/// The last row of a server's page, like "Remove repository": a destructive card and a line on what stays.
class ServerRemoveRow extends ConsumerWidget {
  const ServerRemoveRow({super.key, required this.target, this.onRemoved, this.note});
  final ServerRemovalTarget target;
  final VoidCallback? onRemoved;

  /// The line under the button; [ServerRemovalTarget.message] when null (the Yorin server page has its own).
  final String? note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.xl),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                if (await confirmServerRemoval(context, ref, target)) onRemoved?.call();
              },
              child: Container(
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(10)),
                child: Text(context.l10n.serversRemoveServer, style: IosType.body.semibold.copyWith(color: const Color(0xFFFF3B30))),
              ),
            ),
          ),
          const SizedBox(height: Spacing.s),
          ServerNote(note ?? target.message, centered: true, padding: const EdgeInsets.symmetric(horizontal: Spacing.xl)),
        ],
      ),
    );
  }
}

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';
