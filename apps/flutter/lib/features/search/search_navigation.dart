import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../domain/manga.dart';
import '../details/details_screen.dart';
import '../media_show/detail/media_detail_screen.dart' show pushMediaPath;
import 'search_hit.dart';
import '../../design/widgets/yorin_page_route.dart';

/// Opens a manga's details inside the current tab (a pushed page over the Search tab, as a `NavigationLink` is).
void openMangaDetails(BuildContext context, int sourceId, SourceManga manga) {
  Navigator.of(context).push(
    YorinPageRoute<void>(builder: (_) => MangaDetailsScreen(sourceId: sourceId, manga: manga)),
  );
}

/// Opens what a hit points at: a manga's details, a media title's page, or its own action (a book's sheet).
void openSearchHit(BuildContext context, SearchHit hit) {
  if (hit.open case final open?) {
    open(context);
  } else if (hit.mangaSourceId != null && hit.manga != null) {
    openMangaDetails(context, hit.mangaSourceId!, hit.manga!);
  } else if (hit.location case final location?) {
    // A title's page goes on the tab's own stack (the tab bar stays), as a `NavigationLink`.
    if (!pushMediaPath(context, location, hit.extra)) context.push(location, extra: hit.extra);
  }
}
