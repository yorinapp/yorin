/// Native `mihon.domain.extension.model.ContentWarning` (apps/android/domain/.../ContentWarning.kt) and the filter
/// `GetExtensionsByType` applies to the extensions a repository offers.
library;

import 'mihon_models.dart';

abstract final class ContentWarnings {
  static const safe = 'SAFE';
  static const mixed = 'MIXED';
  static const nsfw = 'NSFW';
  static const all = [safe, mixed, nsfw];

  /// Native `enabledContentWarnings` default: every warning.
  static const defaults = {safe, mixed, nsfw};

  /// Whether an extension with [warning] is shown in the available list. A host that reports none (an older one)
  /// counts as SAFE, as native's `ContentWarning.SAFE` fallback does.
  static bool allowed(String? warning, Set<String> enabled) => enabled.contains(_normal(warning));

  static String _normal(String? warning) {
    final text = warning?.toUpperCase();
    return text != null && all.contains(text) ? text : safe;
  }

  /// Whether [warning] is an 18+ or mixed one (what the catalog marks as NSFW).
  static bool isFlagged(String? warning) => _normal(warning) != safe;

  /// The available extensions of [list] whose warning is [enabled] (native `GetExtensionsByType.available`).
  static List<MihonAvailableExtension> filter(List<MihonAvailableExtension> list, Set<String> enabled) => [
        for (final extension in list)
          if (allowed(extension.contentWarning, enabled)) extension,
      ];
}
