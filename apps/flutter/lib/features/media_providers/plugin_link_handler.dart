/// Adds a Nuvio or SkyStream plugin repository from the Sources "Add" sheet (`SourceLinkHandler` for
/// `SourceLinkKind.nuvioRepo` / `skystreamRepo`). Register it in `sourceLinkHandlersProvider`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sources/repositories.dart';
import '../sources/source_links.dart';
import 'providers.dart';
import '../../l10n/l10n.dart';

class PluginLinkHandler implements SourceLinkHandler {
  PluginLinkHandler(this.ref);

  final Ref ref;

  @override
  bool handles(SourceLinkKind kind) => kind == SourceLinkKind.nuvioRepo || kind == SourceLinkKind.skystreamRepo;

  @override
  Future<String> add(SourceLinkKind kind, String url, String? body) async {
    final plugins = await ref.read(nuvioPluginsProvider.future);
    final attempts = await plugins.previews(url);
    var added = 0;
    String? failure;
    for (final attempt in attempts) {
      final preview = attempt.preview;
      if (preview == null) {
        failure ??= attempt.error?.toString();
        continue;
      }
      await plugins.add(url: preview.url, manifest: preview.manifest, text: preview.text);
      added += 1;
    }
    if (added == 0) throw Exception(failure ?? currentL10n().mediaNoPluginRepoAtLink);
    return currentL10n().mediaPluginReposAdded(added);
  }
}

/// The handler as a provider, for `sourceLinkHandlersProvider`'s override list.
final pluginLinkHandlerProvider = Provider<PluginLinkHandler>(PluginLinkHandler.new);
