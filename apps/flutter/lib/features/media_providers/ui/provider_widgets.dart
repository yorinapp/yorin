import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/source_image.dart';
import '../../../design/widgets/yorin_nav_bar.dart';

/// A provider's or add-on's logo: its picture when it has one, else a tile with the first letter (`StremioAddonLogo`).
class AddonLogo extends StatelessWidget {
  const AddonLogo({super.key, required this.name, this.url, this.size = 36});

  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final radius = BorderRadius.circular(size * Radii.iconFraction);
    final letter = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.14), borderRadius: radius),
      child: Text(letter, style: IosType.headline.copyWith(color: palette.readableAccent(palette.background))),
    );
    final address = url;
    if (address == null || address.isEmpty) return ExcludeSemantics(child: fallback);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: radius,
        child: Image(
          image: sourceImageProvider(address, cacheWidth: (size * 3).ceil()),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

/// A full-width tinted action (the "Add repository" button of the iOS lists).
class TintedActionButton extends StatelessWidget {
  const TintedActionButton({super.key, required this.icon, required this.label, required this.onPressed, this.busy = false});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.s),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onPressed,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
          child: busy
              ? const CupertinoActivityIndicator()
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 18, color: palette.readableAccent(palette.background)),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: IosType.body.semibold.copyWith(color: palette.readableAccent(palette.background)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// A labelled value row (`LabeledContent`): the title leading, the value trailing in secondary.
class ValueRow extends StatelessWidget {
  const ValueRow({super.key, required this.title, required this.value, this.onTap, this.destructive = false});

  final String title;
  final String? value;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: IosType.body.copyWith(color: destructive ? const Color(0xFFFF3B30) : palette.onSurface),
                ),
              ),
              if (value != null)
                Flexible(
                  child: Text(
                    value!,
                    maxLines: 2,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.body.copyWith(color: palette.secondaryText),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A rounded text field on a faint fill, as the add sheets have it.
class FieldBox extends StatelessWidget {
  const FieldBox({
    super.key,
    required this.controller,
    required this.placeholder,
    this.obscure = false,
    this.onSubmitted,
    this.suffix,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String placeholder;
  final bool obscure;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: CupertinoTextField.borderless(
              controller: controller,
              placeholder: placeholder,
              obscureText: obscure,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: keyboardType,
              textCapitalization: TextCapitalization.none,
              onSubmitted: onSubmitted,
              padding: EdgeInsets.zero,
              style: IosType.body.copyWith(color: palette.onSurface),
              placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
            ),
          ),
          if (suffix != null) ...[const SizedBox(width: 8), suffix!],
        ],
      ),
    );
  }
}

/// A warning line: an orange triangle and the text (`Label(…, systemImage: "exclamationmark.triangle.fill")`).
class WarningLine extends StatelessWidget {
  const WarningLine(this.text, {super.key, this.padding = const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.m)});

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: Color(0xFFFF9500)),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: IosType.footnote.copyWith(color: const Color(0xFFFF9500)))),
      ],
    ),
  );
}

/// A large-title page body: back button, the title in the bar, the content scrolling under it.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, required this.children, this.previousTitle, this.trailing, this.leading});

  final String title;
  final String? previousTitle;
  final Widget? trailing;

  /// Replaces the back button (a sheet's Cancel).
  final Widget? leading;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        previousPageTitle: previousTitle,
        leading: leading,
        automaticallyImplyLeading: leading == null,
        middle: Text(title),
        trailing: trailing,
      ),
      child: Builder(
        // Inside the scaffold, the top inset is the navigation bar's height.
        builder: (inner) => ListView(
          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(inner).top + Spacing.m,
            bottom: MediaQuery.paddingOf(inner).bottom + Spacing.xxl,
          ),
          children: children,
        ),
      ),
    );
  }
}
