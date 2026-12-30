/// The tablet manga page's quick row (the approved redesign): Jump to Ch. N, Newest or Oldest first, Unread, and the
/// chapter options.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/adaptive_layout.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';

class MangaQuickRow extends StatelessWidget {
  const MangaQuickRow({
    super.key,
    this.jumpLabel,
    required this.onJump,
    required this.newestFirst,
    required this.onSort,
    required this.unreadOnly,
    required this.onUnread,
    required this.filtered,
    required this.onOptions,
    this.busy = false,
  });

  /// "Jump to Ch. 142", or null when there is no chapter to jump to.
  final String? jumpLabel;
  final VoidCallback onJump;
  final bool newestFirst;
  final VoidCallback onSort;
  final bool unreadOnly;
  final VoidCallback onUnread;

  /// Another filter is on (bookmarked, hidden scanlators).
  final bool filtered;
  final VoidCallback onOptions;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AdaptiveLayout.titleMargin, Spacing.l, AdaptiveLayout.titleMargin, Spacing.l),
      child: Wrap(spacing: Spacing.m, runSpacing: Spacing.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (jumpLabel != null) _Chip(icon: CupertinoIcons.chevron_down, label: jumpLabel!, onTap: onJump),
        _Chip(
          icon: CupertinoIcons.arrow_up_arrow_down,
          label: newestFirst ? l10n.detailsSortNewestFirst : l10n.detailsSortOldestFirst,
          onTap: onSort,
        ),
        _Chip(icon: CupertinoIcons.line_horizontal_3_decrease, label: l10n.detailsQuickUnread, active: unreadOnly, onTap: onUnread),
        _Chip(icon: CupertinoIcons.slider_horizontal_3, label: l10n.detailsSortFilter, active: filtered, iconOnly: true, onTap: onOptions),
        if (busy) const CupertinoActivityIndicator(radius: 8),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, required this.onTap, this.active = false, this.iconOnly = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = active ? palette.onPrimary : palette.onSurface;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: EdgeInsets.symmetric(horizontal: iconOnly ? Spacing.m : Spacing.l),
          decoration: ShapeDecoration(color: active ? palette.primary : palette.onSurface.withValues(alpha: 0.1), shape: const StadiumBorder()),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 15, color: color),
            if (!iconOnly) ...[
              const SizedBox(width: Spacing.s),
              Text(label, style: IosType.subheadline.semibold.copyWith(color: color)),
            ],
          ]),
        ),
      ),
    );
  }
}
