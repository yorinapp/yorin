/// The Library's update button (iOS `LibraryUpdateMenu(libraryExtras: true)`): a pull-down menu with "Update
/// library", "What gets updated" and "Upcoming", then Surprise me, Smart categories, Track your library, Binge queue
/// and Top lists in their own section.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../habits/habits_navigation.dart' show openBingeQueue, openTopLists;
import '../recents/library_update/library_update_views.dart' show LibraryUpdatePreviewScreen;
import '../../design/theme.dart';
import '../recents/recents_hooks.dart' show recentsActionsProvider;
import '../update_errors/update_errors_screen.dart' show openUpdateErrors;
import '../update_errors/update_errors_store.dart' show updateErrorsProvider;
import '../settings/smart_categories_screen.dart' show SmartCategoriesScreen;
import '../tracking/library_tracking/library_tracking_screen.dart' show openLibraryTracking;
import '../../l10n/l10n.dart';
import 'anchored_menu.dart';
import 'library_chrome.dart' show BarIconButton, GlassCapsule;
import 'library_hooks.dart';
import 'surprise_me.dart';
import 'upcoming/upcoming_screen.dart' show openUpcoming;
import '../../design/widgets/yorin_page_route.dart';

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));

/// The menu's rows. Upcoming and Track your library open this build's pages unless [LibraryHooks] supplies others.
List<MenuEntry> libraryUpdateMenuEntries(BuildContext context, WidgetRef ref) {
  final hooks = ref.read(libraryHooksProvider);
  final running = ref.read(libraryUpdateProgressProvider) != null;
  final upcoming = hooks.openUpcoming ?? ref.read(recentsActionsProvider).openUpcoming ?? openUpcoming;
  final track = hooks.openTrackLibrary ?? (BuildContext context) => openLibraryTracking(context);
  final l10n = context.l10n;
  final errors = ref.read(updateErrorsProvider);
  return [
    MenuAction(
      label: l10n.libraryUpdateLibrary,
      icon: CupertinoIcons.arrow_clockwise,
      symbol: 'arrow.clockwise',
      disabled: running || hooks.updateLibrary == null,
      // iOS plays no haptic here (only the pull to refresh does).
      onTap: () => hooks.updateLibrary?.call(),
    ),
    MenuAction(
      label: l10n.libraryWhatGetsUpdated,
      icon: CupertinoIcons.list_bullet_below_rectangle,
      symbol: 'list.bullet.rectangle',
      onTap: () => _push(context, const LibraryUpdatePreviewScreen()),
    ),
    MenuAction(
      label: errors.count > 0 ? l10n.updateErrorsMenuCount(errors.count) : l10n.updateErrorsTitle,
      icon: CupertinoIcons.exclamationmark_triangle,
      symbol: 'exclamationmark.triangle',
      onTap: () => openUpdateErrors(context),
    ),
    MenuAction(label: l10n.libraryUpcoming, icon: CupertinoIcons.calendar, symbol: 'calendar', onTap: () => upcoming(context)),
    const MenuDivider(),
    MenuAction(label: l10n.librarySurpriseMe, icon: CupertinoIcons.shuffle, symbol: 'dice', onTap: () => _push(context, const SurpriseMeScreen())),
    MenuAction(
      label: l10n.librarySmartCategories,
      icon: CupertinoIcons.sparkles,
      symbol: 'sparkles',
      onTap: () => _push(context, const SmartCategoriesScreen()),
    ),
    MenuAction(label: l10n.libraryTrackLibrary, icon: CupertinoIcons.link, symbol: 'link.badge.plus', onTap: () => track(context)),
    MenuAction(
      label: l10n.libraryBingeQueue,
      icon: CupertinoIcons.text_badge_plus,
      symbol: 'text.line.first.and.arrowtriangle.forward',
      onTap: () => openBingeQueue(context),
    ),
    MenuAction(label: l10n.libraryTopLists, icon: CupertinoIcons.list_number, symbol: 'list.number', onTap: () => openTopLists(context)),
  ];
}

/// The `arrow.triangle.2.circlepath` button that opens [libraryUpdateMenuEntries].
class LibraryUpdateMenuButton extends ConsumerWidget {
  const LibraryUpdateMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Builder(
        builder: (anchor) => Semantics(
          identifier: 'library-update-menu',
          child: BarIconButton(
            icon: CupertinoIcons.arrow_2_circlepath,
            label: context.l10n.libraryUpdateMenu,
            // iOS opens a toolbar item's menu from its whole glass group (its trailing edge on the group's), with
            // the icons in the tint.
            onPressed: () => showAnchoredMenu(
              anchor,
              libraryUpdateMenuEntries(anchor, ref),
              rect: _groupRect(anchor),
              iconTint: anchor.palette.primary,
            ),
          ),
        ),
      );
}

/// The global rectangle of the glass group around [context], or null outside one.
Rect? _groupRect(BuildContext context) {
  RenderBox? box;
  context.visitAncestorElements((element) {
    if (element.widget is! GlassCapsule) return true;
    box = element.renderObject as RenderBox?;
    return false;
  });
  final found = box;
  if (found == null || !found.attached || !found.hasSize) return null;
  return found.localToGlobal(Offset.zero) & found.size;
}
