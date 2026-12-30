/// What a repository's extension offers in the lists of available extensions, as native
/// `GetExtensionsByType.subscribe` builds them (apps/android/app/src/main/java/eu/kanade/domain/extension/interactor):
/// the extensions whose content warning is not allowed are left out, and each remaining extension is listed once per
/// source in an enabled language, named after that source with the source's language (`pkgName-sourceId`), so an
/// extension with ten languages shows only the languages the user reads.
library;

import '../../domain/sources/source_language_groups.dart';
import 'content_warnings.dart';
import 'mihon_models.dart';

/// One row of the available list.
class MihonOffer {
  const MihonOffer({required this.id, required this.name, required this.lang, required this.extension});

  /// `mihon:<pkg>`, or `mihon:<pkg>-<sourceId>` for one language of an extension not installed yet.
  final String id;
  final String name;
  final String lang;
  final MihonAvailableExtension extension;
}

/// `multi`, `all` and an empty code are all `all`; the rest compare without case.
String languageCode(String code) {
  final lowered = code.toLowerCase();
  return lowered.isEmpty || lowered == 'multi' ? 'all' : lowered;
}

/// Whether [lang] shows with [enabled]: multi-language sources always do, and no languages means no filter.
bool languageEnabled(String lang, Set<String> enabled) => SourceLanguageGroups.isVisible(lang, enabled);

/// The rows of [extension] in the available list. An installed extension keeps its one row (its update and its
/// installed state), whatever its languages and warning: native lists it under Installed, not Available.
List<MihonOffer> mihonOffers(
  MihonAvailableExtension extension, {
  required bool installed,
  required Set<String> languages,
  required Set<String> warnings,
}) {
  if (installed) {
    return [MihonOffer(id: 'mihon:${extension.pkg}', name: extension.displayName, lang: extension.lang, extension: extension)];
  }
  if (!ContentWarnings.allowed(extension.contentWarning, warnings)) return const [];
  if (extension.sources.isEmpty) {
    // A repository that lists no sources: the extension's own language decides.
    return languageEnabled(extension.lang, languages)
        ? [MihonOffer(id: 'mihon:${extension.pkg}', name: extension.displayName, lang: extension.lang, extension: extension)]
        : const [];
  }
  final offers = [
    for (final source in extension.sources)
      if (languageEnabled(source.lang, languages))
        MihonOffer(id: 'mihon:${extension.pkg}-${source.id}', name: source.name, lang: source.lang, extension: extension),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return offers;
}
