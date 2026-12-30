/// A bottom sheet shell in the iOS look (a rounded top, a title bar with Done), for the Sources and Browse sheets.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../design/widgets/sheet_swipe_dismiss.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Shows [builder]'s content in a sheet that takes up to [heightFactor] of the screen. [floating] draws it as iOS 26
/// draws a `.medium` detent: inset from the screen's sides and bottom, with rounded bottom corners.
Future<T?> showSourcesSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  double heightFactor = 0.85,
  Widget? leading,
  String? doneLabel,
  bool floating = false,
  bool navigates = false,
}) => showCupertinoModalPopup<T>(
  context: context,
  barrierColor: const Color(0x66000000),
  builder: (sheet) => SheetFrame(
    title: title,
    heightFactor: heightFactor,
    leading: leading,
    doneLabel: doneLabel,
    floating: floating,
    navigates: navigates,
    child: builder(sheet),
  ),
);

/// Sheet metrics, measured on the native app (`design-reference/ios-sim/browse-filter-*.png`, `browse-add-*.png`).
abstract final class SheetMetrics {
  /// The bar's buttons sit this far below the sheet's top edge (iOS 26 sheet toolbars).
  static const barTop = SheetInsets.barTop;

  /// A floating (`.medium`) sheet's inset from the screen's sides and bottom.
  static const floatingMargin = 8.0;
  static const topRadius = SheetInsets.radius;

  /// A floating sheet's bottom corners follow the screen's.
  static const floatingBottomRadius = 48.0;
}

class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.heightFactor = 0.85,
    this.leading,
    this.doneLabel,
    this.floating = false,
    this.navigates = false,
  });

  final String title;
  final bool floating;

  /// The sheet has its own navigation stack (a SwiftUI `NavigationStack` in the sheet): a page pushed from [child]
  /// with `Navigator.of(context)` slides in inside the sheet, with its own bar and back button. Close the sheet with
  /// `Navigator.of(context, rootNavigator: true)`.
  final bool navigates;
  final Widget child;
  final double heightFactor;
  final Widget? leading;
  /// The trailing button's text: Done when null; an empty one leaves the trailing side empty.
  final String? doneLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final media = MediaQuery.of(context);
    final screen = media.size;
    final margin = floating ? SheetMetrics.floatingMargin : 0.0;
    // The sheet starts below the status bar, so its bar has no status bar to clear: only the sheet toolbar's own
    // inset. A floating sheet sits above the home indicator by its margin.
    final inner = media.copyWith(
      padding: media.padding.copyWith(
        top: SheetMetrics.barTop,
        bottom: (media.padding.bottom - margin).clamp(0.0, double.infinity),
      ),
      viewPadding: media.viewPadding.copyWith(top: SheetMetrics.barTop),
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(margin, 0, margin, margin),
        // `.sheet` closes with a downward swipe, from the bar or from a list scrolled to its top.
        child: SheetSwipeToDismiss(child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: screen.height * heightFactor, maxWidth: 640),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(SheetMetrics.topRadius),
              bottom: Radius.circular(floating ? SheetMetrics.floatingBottomRadius : 0),
            ),
            child: ColoredBox(
              color: palette.background,
              child: MediaQuery(
                data: inner,
                child: _stack(CupertinoPageScaffold(
                  backgroundColor: palette.background,
                  navigationBar: YorinNavigationBar(
                    automaticallyImplyLeading: false,
                    backgroundColor: palette.background,
                    leading: leading,
                    middle: Text(title),
                    // An empty [doneLabel] leaves the trailing side empty (a sheet closed by its leading button).
                    trailing: doneLabel?.isEmpty ?? false
                        ? null
                        : CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 44),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(doneLabel ?? context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
                          ),
                  ),
                  child: SafeArea(child: child),
                )),
              ),
            ),
          ),
        )),
      ),
    );
  }
}

extension on SheetFrame {
  Widget _stack(Widget root) => navigates
      ? Navigator(onGenerateRoute: (_) => YorinPageRoute<void>(builder: (_) => root))
      : root;
}

/// A switch row on a grouped card (title, optional subtitle, a [CupertinoSwitch]).
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                  if (subtitle != null) Text(subtitle!, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
            CupertinoSwitch(value: value, activeTrackColor: palette.primary, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// A footer line under a grouped section.
class SectionFooter extends StatelessWidget {
  const SectionFooter(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
    child: Text(text, style: IosType.footnote.copyWith(color: context.palette.secondaryText)),
  );
}
