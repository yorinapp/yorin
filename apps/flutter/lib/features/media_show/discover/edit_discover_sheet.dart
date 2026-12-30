/// Edit Discover: show, hide and reorder the rows (port of `EditDiscoverSheet`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../sources/sheet_frame.dart';
import 'discover_layout.dart';
import 'discover_model.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../l10n/l10n.dart';

Future<void> showEditDiscoverSheet(BuildContext context) => showSourcesSheet<void>(
      context,
      title: context.l10n.mediaEditDiscover,
      heightFactor: 0.8,
      leading: const _ResetButton(),
      builder: (_) => const EditDiscoverList(),
    );

class _ResetButton extends ConsumerWidget {
  const _ResetButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () => ref.read(discoverPrefsProvider.notifier).resetLayout(),
        child: Text(context.l10n.mediaReset, style: IosType.body.copyWith(color: context.palette.primary)),
      );
}

/// The rows with a switch each; drag the handle to reorder.
class EditDiscoverList extends ConsumerWidget {
  const EditDiscoverList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final prefs = ref.watch(discoverPrefsProvider);
    ref.watch(discoverModelProvider);
    final model = ref.read(discoverModelProvider.notifier);
    final notifier = ref.read(discoverPrefsProvider.notifier);
    final available = model.available;
    final card = palette.card(dark: context.isDark);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.xl).plusBottomInset(context),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(10)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ReorderableList(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: available.length,
              onReorderItem: (from, to) => notifier.setOrder(DiscoverLayout.move(available, from, to > from ? to + 1 : to)),
              itemBuilder: (context, i) {
                final id = available[i];
                return Container(
                  key: ValueKey(id),
                  color: card,
                  padding: const EdgeInsets.only(left: Spacing.l, right: Spacing.s),
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(children: [
                    Expanded(child: Text(model.title(id), style: IosType.body.copyWith(color: palette.onSurface))),
                    CupertinoSwitch(
                      value: !prefs.hidden.contains(id),
                      onChanged: (_) => notifier.setHidden(DiscoverLayout.toggle(prefs.hidden, id)),
                    ),
                    ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: palette.secondaryText),
                      ),
                    ),
                  ]),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, 0),
          child: Text(context.l10n.mediaEditDiscoverFooter,
              style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ),
      ],
    );
  }
}

/// The same list as a page of Settings (`EditDiscoverPage`).
class EditDiscoverPage extends ConsumerWidget {
  const EditDiscoverPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => CupertinoPageScaffold(
        backgroundColor: context.palette.background,
        navigationBar: YorinNavigationBar(
          middle: Text(context.l10n.mediaEditDiscover),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => ref.read(discoverPrefsProvider.notifier).resetLayout(),
            child: Text(context.l10n.mediaReset),
          ),
        ),
        child: const SafeArea(child: EditDiscoverList()),
      );
}
