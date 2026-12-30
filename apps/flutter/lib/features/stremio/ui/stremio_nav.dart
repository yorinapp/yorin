/// How the Stremio screens open other screens without importing the features that own them: the show page of a
/// title, a pushed page above the tabs and the web. The app wires the real ones (see the P16 wiring notes).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/db/repositories/media_repository.dart';
import '../../media_show/media_target.dart';
import '../../../design/widgets/yorin_page_route.dart';

abstract final class StremioPaths {
  /// The media show page, with a [MediaTarget] as `extra`.
  static const title = '/media/title';
}

/// Opens a title's show page. The default pushes [StremioPaths.title] with the [MediaTarget] as `extra`.
final stremioOpenTitleProvider = Provider<void Function(BuildContext, MediaTarget)>(
  (ref) => (context, target) => GoRouter.of(context).push(StremioPaths.title, extra: target),
);

/// Resumes a Continue watching card (plays the episode). The default opens the show page.
final stremioResumeProvider = Provider<Future<void> Function(BuildContext, MediaHistoryItem)>(
  (ref) => (context, item) async {
    final open = ref.read(stremioOpenTitleProvider);
    open(
      context,
      MediaTarget(
        sourceId: item.media.sourceId,
        url: item.media.url,
        title: item.media.title,
        coverUrl: item.media.thumbnailUrl,
        kind: item.media.kind,
      ),
    );
  },
);

/// Opens a web address outside the app.
final stremioOpenUrlProvider = Provider<Future<void> Function(String)>(
  (ref) => (url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  },
);

/// Pushes [page] above the current page (the add-on page, a See-all grid).
Future<T?> pushStremioPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(YorinPageRoute<T>(builder: (_) => page));
