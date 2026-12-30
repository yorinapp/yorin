/// Adds a Stremio add-on from a link pasted into Sources (`stremio://`, `https://.../manifest.json`).
library;

import '../../sources/repositories.dart';
import '../../sources/source_links.dart';
import '../data/stremio_hub.dart';
import '../../../l10n/l10n.dart';

class StremioLinkHandler implements SourceLinkHandler {
  const StremioLinkHandler(this.hub);
  final StremioHubNotifier hub;

  @override
  bool handles(SourceLinkKind kind) => kind == SourceLinkKind.stremioAddon;

  @override
  Future<String> add(SourceLinkKind kind, String url, String? body) async {
    final preview = await hub.preview(url);
    await hub.install(preview);
    return currentL10n().browseAddedName(preview.manifest.name);
  }
}
