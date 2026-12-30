/// Pin / Unpin and Hide from Browse / Show in Browse for one source of any kind (manga, media, novel) or add-on
/// (iOS `SourceBrowseChoices`), by the keys Browse uses: decimal source ids (an extension can have several) or an
/// add-on's key. Pins and hidden sources are the shared, synced lists.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';
import 'browse_prefs.dart';

/// The two menu entries for [keys]; none when there are no keys. Unpinned is the state of "all pinned"; hidden of
/// "all hidden", as on iOS.
List<YorinMenuAction> sourceBrowseChoices(BuildContext context, WidgetRef ref, List<String> keys) {
  if (keys.isEmpty) return const [];
  final pins = ref.read(pinnedSourcesProvider);
  final hides = ref.read(hiddenSourcesProvider);
  final pinned = keys.every(pins.contains);
  final hidden = keys.every(hides.contains);
  final prefs = ref.read(sourcePrefsProvider);
  final l10n = context.l10n;
  return [
    YorinMenuAction(
      label: pinned ? l10n.browseUnpin : l10n.browsePin,
      icon: pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin,
      symbol: pinned ? 'pin.slash' : 'pin',
      onTap: () => prefs.setKeysPinned(keys, !pinned),
    ),
    YorinMenuAction(
      label: hidden ? l10n.browseShowInBrowse : l10n.browseHideFromBrowse,
      icon: hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
      symbol: hidden ? 'eye' : 'eye.slash',
      onTap: () => prefs.setKeysHidden(keys, !hidden),
    ),
  ];
}
