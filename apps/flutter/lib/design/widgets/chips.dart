import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'ios_type.dart';
import 'palette_extras.dart';
import '../../l10n/l10n.dart';

/// A genre tag (details header): caption text on a capsule tinted with the theme colour.
class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: ShapeDecoration(
          color: context.palette.primary.withValues(alpha: 0.12),
          shape: const StadiumBorder(),
        ),
        child: Text(label, style: IosType.caption.copyWith(color: context.palette.onSurface)),
      );
}

/// A small capsule button (the source row's "Latest"): semibold caption in the readable accent on a 14% tint.
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.14), shape: const StadiumBorder()),
          child: Text(label, style: IosType.caption.semibold.copyWith(color: palette.readableAccent(palette.background))),
        ),
      ),
    );
  }
}

/// A horizontally scrolling row of chips, 6 apart.
class ChipRow extends StatelessWidget {
  const ChipRow({super.key, required this.labels});
  final List<String> labels;

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.coreGenres,
        value: labels.join(', '),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                TagChip(labels[i]),
              ],
            ],
          ),
        ),
      );
}
