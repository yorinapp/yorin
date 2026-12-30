/// What a "Watching from" choice is, and how a source is shown everywhere (ports of `MediaCore/WatchSourceKind.swift`,
/// `WatchSourceInfo.swift`, `PlaySourceRows.swift`): its name, its kind badge (Aniyomi, CloudStream, Stremio,
/// Extension) and the icon it publishes.
library;

import '../../l10n/l10n.dart';
import 'media_text.dart';
import 'stream_provider.dart';

/// What kind of source a "Watching from" choice is, shown as a small badge beside its name.
enum WatchSourceKind {
  /// An Aniyomi extension running on this device.
  aniyomi,

  /// A CloudStream extension (a managed add-on of a Yorin Server).
  cloudStream,

  /// The Stremio add-ons.
  stremio,

  /// A media source extension (script source) installed in Yorin.
  extensionSource;

  String get label {
    final l10n = currentL10n();
    return switch (this) {
      aniyomi => 'Aniyomi',
      cloudStream => 'CloudStream',
      stremio => 'Stremio',
      extensionSource => l10n.mediaSourceKindExtension,
    };
  }

  /// The kind of a choice by its key (`addons`, `addon:<row key>`, `source:<id>`); [isLocalSource] says whether a
  /// `source:` choice is an Aniyomi extension on this device.
  static WatchSourceKind? forChoiceKey(String key, {bool isLocalSource = false}) {
    if (key == 'addons') return stremio;
    if (key.startsWith('addon:')) return cloudStream;
    if (key.startsWith('source:')) return isLocalSource ? aniyomi : extensionSource;
    return null;
  }

  /// The spoken form: "AnimeUnity, CloudStream".
  static String spoken({required String name, WatchSourceKind? kind}) => kind == null ? name : '$name, ${kind.label}';
}

/// A source as the "Watching from" chip, its menu, the player's source rows and the "Playing from" indicator show it.
class WatchSourceInfo {
  const WatchSourceInfo({required this.name, this.kind, this.iconUrl});

  final String name;
  final WatchSourceKind? kind;

  /// The icon's address, already chosen from the candidates ([icon]); null shows the kind's symbol.
  final String? iconUrl;

  /// The first usable icon address of [candidates] (best first): trimmed, http(s) or a file, never empty.
  static String? icon(List<String?> candidates) {
    for (final candidate in candidates) {
      final text = candidate == null ? '' : trimSpaces(candidate);
      if (text.isEmpty) continue;
      final uri = Uri.tryParse(text);
      final scheme = uri?.scheme.toLowerCase();
      if (uri == null || scheme == null || !const {'http', 'https', 'file'}.contains(scheme)) continue;
      if (scheme != 'file' && uri.host.isEmpty) continue;
      return text;
    }
    return null;
  }

  /// The icon addresses worth warming for a set of sources or choices: usable ones only, each once, in order.
  static List<String> prefetchUrls(List<String?> candidates) {
    final seen = <String>{};
    return [
      for (final c in candidates)
        if (icon([c]) case final url? when seen.add(url)) url,
    ];
  }

  /// The source a stream's label belongs to ([StreamProvider.name], compared without case), among [sources].
  static WatchSourceInfo? match({String? provider, required List<WatchSourceInfo> sources}) {
    final name = StreamProvider.name(provider)?.toLowerCase();
    if (name == null) return null;
    for (final s in sources) {
      if (s.name.toLowerCase() == name) return s;
    }
    return null;
  }

  /// What the indicator shows for a stream's provider: the known source, or just the provider's name.
  static WatchSourceInfo? playing({String? provider, required List<WatchSourceInfo> sources}) {
    final known = match(provider: provider, sources: sources);
    if (known != null) return known;
    final name = StreamProvider.name(provider);
    return name == null ? null : WatchSourceInfo(name: name);
  }

  /// The name shown with the kind: "AnimeUnity · CloudStream".
  String get playingLabel => kind == null ? name : '$name · ${kind!.label}';

  /// "Playing from AnimeUnity, CloudStream" (the label a screen reader reads).
  String get playingSpoken => currentL10n().mediaPlayingFromSpoken(WatchSourceKind.spoken(name: name, kind: kind));

  @override
  bool operator ==(Object other) =>
      other is WatchSourceInfo && other.name == name && other.kind == kind && other.iconUrl == iconUrl;

  @override
  int get hashCode => Object.hash(name, kind, iconUrl);
}

/// The rows of the Play sheet ("Where to watch"): the same sources as the "Watching from" menu, each as its own row.
/// The plain Stremio add-ons stay behind the one "Add-ons & plugins" row, so they are not listed here.
abstract final class PlaySourceRows {
  /// The `key` of the plain Stremio add-ons choice (`WatchChoice.addons`).
  static const addonsKey = 'addons';

  /// Every choice but the plain add-ons (and repeats of a key), the current one first, the rest in the menu's order.
  static List<PlaySourceRow> rows(List<PlaySourceChoice> choices, {String? current, bool anime = true}) {
    final seen = <String>{};
    final kept = [
      for (final c in choices)
        if (c.key != addonsKey && seen.add(c.key)) c,
    ];
    final ordered = [...kept.where((c) => c.key == current), ...kept.where((c) => c.key != current)];
    return [
      for (final c in ordered)
        PlaySourceRow(
          choice: c,
          isCurrent: c.key == current,
          caption: caption(c, isCurrent: c.key == current, anime: anime),
        ),
    ];
  }

  static String caption(PlaySourceChoice choice, {required bool isCurrent, required bool anime}) {
    final l10n = currentL10n();
    if (isCurrent) return l10n.mediaCurrentSource;
    if (choice.kind == WatchSourceKind.cloudStream || choice.key.startsWith('addon:')) return l10n.mediaFoundByTitle;
    return anime ? l10n.mediaMatchedThroughAniList : l10n.mediaSearchesForTitle;
  }
}

class PlaySourceChoice {
  const PlaySourceChoice({required this.key, required this.name, this.kind, this.iconUrl});

  final String key;
  final String name;
  final WatchSourceKind? kind;
  final String? iconUrl;
}

class PlaySourceRow {
  const PlaySourceRow({required this.choice, required this.isCurrent, required this.caption});

  final PlaySourceChoice choice;
  final bool isCurrent;
  final String caption;

  String get id => choice.key;
}
