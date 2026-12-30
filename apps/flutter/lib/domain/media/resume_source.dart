// Which source a Continue plays from (iOS `ResumeSource`, `contracts/fixtures/playback/resume-source.json`).

sealed class ResumeAction {
  const ResumeAction();
}

/// Play from this named source (a stream label such as "Seeder · Server 2", or an add-on name).
class ResumePlayFrom extends ResumeAction {
  const ResumePlayFrom(this.source);
  final String source;
}

/// The source picker for the episode, never an error.
class ResumeAsk extends ResumeAction {
  const ResumeAsk();
}

/// The title's own source, as before.
class ResumePlayBest extends ResumeAction {
  const ResumePlayBest();
}

abstract final class ResumeSource {
  /// Providers that give titles, art and episode lists, never streams.
  static const metadataProviders = {
    'anilist', 'myanimelist', 'mal', 'tmdb', 'themoviedb', 'trakt', 'simkl', 'kitsu', 'cinemeta', //
  };

  /// The provider of a source name: the part before the first " · ", trimmed.
  static String provider(String name) {
    final i = name.indexOf(' · ');
    return (i < 0 ? name : name.substring(0, i)).trim();
  }

  static bool isMetadataOnly(String? name) {
    if (name == null) return false;
    final key = provider(name).toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    return metadataProviders.contains(key);
  }

  /// The first of [played], [picked] that is not blank and not metadata-only plays; with none, a metadata-only
  /// [origin] asks and any other origin plays its own source.
  static ResumeAction decide({String? origin, String? played, String? picked}) {
    for (final s in [played, picked]) {
      if (s != null && s.trim().isNotEmpty && !isMetadataOnly(s)) return ResumePlayFrom(s);
    }
    return isMetadataOnly(origin) ? const ResumeAsk() : const ResumePlayBest();
  }
}
