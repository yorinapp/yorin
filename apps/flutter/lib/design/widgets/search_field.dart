import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens.dart';
import 'ios_type.dart';
import 'palette_extras.dart';

/// The search field of the iOS Browse screens: 44 high, a 12-point rounded fill at 8% of the text colour, a magnifier
/// and a clear button; optionally a square button beside it (view options, filters).
class SearchFieldRow extends StatelessWidget {
  const SearchFieldRow({
    super.key,
    required this.controller,
    required this.placeholder,
    this.onChanged,
    this.onSubmitted,
    this.trailing,
    this.focusNode,
    this.fieldInset = 6,
    this.placeholderColor,
  });

  /// From the field's edge to the magnifier (and the clear button); the text follows the magnifier 8 pt on.
  final double fieldInset;

  /// The placeholder's colour; the secondary text colour when null.
  final Color? placeholderColor;

  final TextEditingController controller;
  final String placeholder;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.xs),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 44,
              child: ScrollQuiet(child: CupertinoSearchTextField(
                controller: controller,
                focusNode: focusNode,
                placeholder: placeholder,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                autocorrect: false,
                style: IosType.body.copyWith(color: palette.onSurface),
                placeholderStyle: IosType.body.copyWith(color: placeholderColor ?? palette.secondaryText),
                itemColor: palette.secondaryText,
                padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 0),
                prefixInsets: EdgeInsetsDirectional.fromSTEB(fieldInset, 8, 0, 8),
                suffixInsets: EdgeInsetsDirectional.fromSTEB(0, 8, fieldInset - 1, 8),
                decoration: BoxDecoration(
                  color: palette.onSurface.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(Radii.button),
                ),
              )),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
  }
}

/// A 44-point square icon button on the same fill as the search field.
class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.label, this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: palette.onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(Radii.button),
          ),
          child: Icon(
            icon,
            size: 20,
            color: enabled ? palette.readableAccent(palette.background) : palette.secondaryText.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
  }
}

/// Keeps a `CupertinoSearchTextField` from rebuilding on every frame of a scroll: the field listens to the page's
/// [ScrollNotificationObserver] (for a fade it only uses inside a shrinking navigation bar, which Yorin's fields never
/// are) and calls setState on each scroll update of any list on the page, rebuilding a whole EditableText 60 to 120
/// times a second. Its own observer here catches only what scrolls inside the field, so its look does not change.
class ScrollQuiet extends StatelessWidget {
  const ScrollQuiet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollNotificationObserver(child: child);
}
