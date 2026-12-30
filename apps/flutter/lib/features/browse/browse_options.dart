/// Browse's options: the "Show in Sources" sheet (the sliders button) and the ellipsis menu (iOS
/// `BrowseSourcesOptionsSheet`, `BrowseOptionsMenu`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../sources/sheet_frame.dart';
import 'browse_prefs.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../l10n/l10n.dart';

Future<void> showBrowseOptionsSheet(BuildContext context) => showSourcesSheet<void>(
  context,
  title: context.l10n.browseOptionsTitle,
  // iOS `.presentationDetents([.medium])`: a floating sheet 452 of the 874 points.
  heightFactor: 0.517,
  floating: true,
  builder: (_) => const BrowseOptionsSheet(),
);

class BrowseOptionsSheet extends ConsumerWidget {
  const BrowseOptionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget toggle(String title, String subtitle, BoolKey key) => SwitchRow(
      title: title,
      subtitle: subtitle,
      value: ref.watch(boolPrefProvider(key)),
      onChanged: (on) => ref.read(boolPrefProvider(key).notifier).set(on),
    );
    return ListView(
      padding: const EdgeInsets.only(top: 31, bottom: 16).plusBottomInset(context),
      children: [
        GroupedSection(
          children: [
            toggle(context.l10n.browseOptionLastUsed, context.l10n.browseOptionLastUsedDetail, BrowseKeys.showLastUsed),
            toggle(context.l10n.browseOptionPinned, context.l10n.browseOptionPinnedDetail, BrowseKeys.showPinned),
            toggle(context.l10n.browseOptionGetMore, context.l10n.browseOptionGetMoreDetail, BrowseKeys.showGetMore),
          ],
        ),
        // An inset-grouped list's footer, lined up with the rows' text, about 8 points under the card (the section's
        // own bottom spacing is taken back).
        Transform.translate(
          offset: const Offset(0, -Spacing.xl + 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 0),
            child: Text(
              context.l10n.browseOptionsFooter,
              style: IosType.footnote.copyWith(color: context.palette.secondaryText),
            ),
          ),
        ),
      ],
    );
  }
}
