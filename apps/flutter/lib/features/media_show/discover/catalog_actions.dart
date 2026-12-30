/// What tapping a catalog title does: find it on the sources, open the info page, plan it (port of
/// `CatalogOpener`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../settings/settings_keys.dart' show AppSettingKeys;
import '../detail/anilist_title.dart';
import '../detail/media_detail_screen.dart' show pushTitle, pushCatalogInfo;
import '../media_widgets.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/haptics.dart';
import '../../media_tracking/media_track_toasts.dart' show MediaTrackToastStyle;
import '../../media_tracking/media_tracking_providers.dart' show mediaTrackingManagerProvider;
import '../../../l10n/l10n.dart';

/// "Add to Plan to watch" with its haptic and the app's toast (iOS `CatalogOpenerAddToPlan.run`), shared by the info
/// page and the catalog opener. Nothing blocks the screen.
Future<PlanResult> runAddToPlan(WidgetRef ref, CatalogMedia media) async {
  final result = await addToPlanToWatch(ref, media);
  final failed = result == PlanResult.notFound;
  Haptics.play(failed ? HapticEvent.failure : HapticEvent.success);
  ref.read(mediaTrackingManagerProvider)?.toasts.show(
        result.message(media.title),
        style: failed ? MediaTrackToastStyle.failure : MediaTrackToastStyle.success,
      );
  return result;
}

class CatalogActions {
  const CatalogActions({required this.open, required this.addToPlan, required this.info});

  final void Function(CatalogMedia media) open;
  final void Function(CatalogMedia media) addToPlan;
  final void Function(CatalogMedia media) info;

  static final none = CatalogActions(open: (_) {}, addToPlan: (_) {}, info: (_) {});

  static CatalogActions of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CatalogActionsScope>()?.actions ?? none;
}

class _CatalogActionsScope extends InheritedWidget {
  const _CatalogActionsScope({required this.actions, required super.child});
  final CatalogActions actions;

  @override
  bool updateShouldNotify(_CatalogActionsScope oldWidget) => false;
}

/// Wraps a screen that lists catalog titles and provides [CatalogActions].
class CatalogOpener extends ConsumerStatefulWidget {
  const CatalogOpener({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<CatalogOpener> createState() => _CatalogOpenerState();
}

class _CatalogOpenerState extends ConsumerState<CatalogOpener> {
  late final CatalogActions _actions = CatalogActions(open: _open, addToPlan: _plan, info: _info);

  /// A tap opens the AniList-backed title page exactly as Search does (iOS `AniListTitle.route`), which finds the title
  /// on the installed sources itself.
  void _open(CatalogMedia media) {
    final english = ref.read(settingsStoreProvider).value?.get(AppSettingKeys.englishTitles) ?? false;
    pushTitle(context, AniListTitle.target(media, english: english));
  }

  void _info(CatalogMedia media) => pushCatalogInfo(context, media);

  Future<void> _plan(CatalogMedia media) => runAddToPlan(ref, media);

  @override
  Widget build(BuildContext context) => _CatalogActionsScope(actions: _actions, child: widget.child);
}

/// A horizontal row of catalog posters (`CatalogPosterRow`).
class CatalogPosterRow extends StatelessWidget {
  const CatalogPosterRow({super.key, required this.items, this.caption, this.inLibrary = const {}});
  final List<CatalogMedia> items;
  final String? Function(CatalogMedia media)? caption;
  final Set<int> inLibrary;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: _rowHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) => SizedBox(
            width: 118,
            child: CatalogPosterButton(media: items[i], caption: caption?.call(items[i]), inLibrary: inLibrary.contains(items[i].id)),
          ),
        ),
      );

  static const _rowHeight = 118 / (2 / 3) + 54.0;
}

class CatalogPosterButton extends StatelessWidget {
  const CatalogPosterButton({super.key, required this.media, this.caption, this.inLibrary = false});
  final CatalogMedia media;
  final String? caption;
  final bool inLibrary;

  @override
  Widget build(BuildContext context) {
    final actions = CatalogActions.of(context);
    return _CatalogPoster(
      media: media,
      caption: caption,
      inLibrary: inLibrary,
      onTap: () => actions.open(media),
      onMenu: () => showYorinMenu(context, [
        // iOS `DiscoverComponents`: Watch (play.fill), Info (info.circle), Plan to watch (plus).
        YorinMenuAction(label: context.l10n.mediaWatch, icon: CupertinoIcons.play_fill, symbol: 'play.fill', onTap: () { actions.open(media); }),
        YorinMenuAction(label: context.l10n.mediaInfo, icon: CupertinoIcons.info_circle, symbol: 'info.circle', onTap: () { actions.info(media); }),
        YorinMenuAction(label: context.l10n.mediaPlanToWatch, icon: CupertinoIcons.plus, symbol: 'plus', onTap: () { actions.addToPlan(media); }),
      ]),
    );
  }
}

class _CatalogPoster extends StatelessWidget {
  const _CatalogPoster({
    required this.media,
    required this.caption,
    required this.inLibrary,
    required this.onTap,
    required this.onMenu,
  });
  final CatalogMedia media;
  final String? caption;
  final bool inLibrary;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) => MediaPosterCell(
        title: media.title,
        coverUrl: media.cover,
        subtitle: caption ?? media.posterCaption,
        inLibrary: inLibrary,
        onTap: onTap,
        onLongPress: onMenu,
      );
}
