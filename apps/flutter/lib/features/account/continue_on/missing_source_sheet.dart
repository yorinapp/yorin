/// "<Source> isn’t installed here" (iOS `MissingSourceSheet`, the approved board
/// `docs/design/continue-on/TitleHint.dc.html`): shown when a Continue on card's manga source is missing here.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/detent_sheet.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../l10n/l10n.dart';

/// What the user picked in the sheet.
enum MissingSourceChoice { install, find, notNow }

/// Presents the sheet with native's detents `[.height(420), .large]`; null when it was swiped away.
Future<MissingSourceChoice?> showMissingSourceSheet(
  BuildContext context, {
  required String sourceName,
  required String deviceName,
  required String? unitLabel,
  required int position,
}) => showDetentSheet<MissingSourceChoice>(
  context,
  lowHeight: 420,
  builder: (sheet) => MissingSourceSheet(
    sourceName: sourceName,
    deviceName: deviceName,
    unitLabel: unitLabel,
    position: position,
    onChoice: (choice) => Navigator.of(sheet).pop(choice),
  ),
);

class MissingSourceSheet extends StatelessWidget {
  const MissingSourceSheet({
    super.key,
    required this.sourceName,
    required this.deviceName,
    required this.unitLabel,
    required this.position,
    required this.onChoice,
  });

  final String sourceName;
  final String deviceName;
  final String? unitLabel;

  /// The other device's page index (shown 1-based).
  final int position;
  final ValueChanged<MissingSourceChoice> onChoice;

  String get _body {
    final l10n = currentL10n();
    final unit = (unitLabel ?? '').isEmpty ? l10n.accountThisChapter : unitLabel!;
    return l10n.accountMissingSourceBody(deviceName, unit, position + 1);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    return SingleChildScrollView(
      primary: true,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              context.l10n.accountSourceNotInstalled(sourceName),
              style: IosType.title3.bold.copyWith(color: palette.onSurface),
            ),
          ),
          const SizedBox(height: 12),
          Text(_body, style: IosType.subheadline.copyWith(color: secondary)),
          const SizedBox(height: 12 + 4),
          _SheetButton(
            label: context.l10n.accountInstallSource(sourceName),
            color: palette.onPrimary,
            fill: palette.primary,
            onTap: () => onChoice(MissingSourceChoice.install),
          ),
          const SizedBox(height: 12),
          _SheetButton(
            label: context.l10n.accountFindOnAnotherSource,
            color: palette.readableAccent(palette.background),
            fill: secondary.withValues(alpha: secondary.a * 0.14),
            onTap: () => onChoice(MissingSourceChoice.find),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChoice(MissingSourceChoice.notNow),
            child: Semantics(
              button: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: double.infinity),
                child: Center(child: Text(context.l10n.accountNotNow, style: IosType.subheadline.copyWith(color: secondary))),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            context.l10n.accountMissingSourceFooter,
            style: IosType.caption.copyWith(color: secondary),
          ),
        ],
      ),
    );
  }
}

/// A full-width 50-point button with a 12-point continuous-corner fill and body semibold text.
class _SheetButton extends StatelessWidget {
  const _SheetButton({required this.label, required this.color, required this.fill, required this.onTap});

  final String label;
  final Color color;
  final Color fill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        width: double.infinity,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: fill,
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label, style: IosType.body.semibold.copyWith(color: color)),
      ),
    ),
  );
}
