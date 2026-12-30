/// The calmer stream picker (`docs/stream-picker.md`, port of `MediaCore/StreamPicker.swift`): filter chips, a
/// "Best match" row, and provider groups collapsed to their best few streams. Built over provider groups that grow
/// as providers answer, so every function takes what is loaded now.
library;

import 'media_language.dart';
import 'media_models.dart';
import 'media_text.dart';
import 'stream_ranker.dart';
import 'sub_dub_choice.dart';

enum PickerQuality {
  uhd('4K'),
  fullHd('1080p'),
  hd('720p'),
  other('Other');

  const PickerQuality(this.title);
  final String title;
}

enum PickerKind {
  web('Web'),
  debrid('Debrid'),
  p2p('P2P');

  const PickerKind(this.title);
  final String title;
}

enum PickerVersion {
  sub('Sub'),
  dub('Dub');

  const PickerVersion(this.title);
  final String title;
}

/// What the chips filter on, for one stream.
class StreamFacts {
  StreamFacts({
    required this.quality,
    required this.kind,
    this.languages = const [],
    this.versions = const {},
    required String text,
  }) : text = text.toLowerCase();

  final PickerQuality quality;
  final PickerKind kind;

  /// Display names ("Japanese").
  final List<String> languages;

  /// Sub, Dub, both (dual audio) or neither (not anime, raw, or can't tell).
  final Set<PickerVersion> versions;

  /// What the group search looks in, lowercased.
  final String text;
}

/// The chips switched on. Empty facet = everything.
class PickerSelection {
  PickerSelection({
    Set<PickerQuality>? qualities,
    Set<String>? languages,
    Set<PickerKind>? kinds,
    Set<PickerVersion>? versions,
  }) : qualities = qualities ?? {},
       languages = languages ?? {},
       kinds = kinds ?? {},
       versions = versions ?? {};

  final Set<PickerQuality> qualities;
  final Set<String> languages;
  final Set<PickerKind> kinds;
  final Set<PickerVersion> versions;

  bool get isEmpty => qualities.isEmpty && languages.isEmpty && kinds.isEmpty && versions.isEmpty;

  /// Chips in one facet are OR, facets are AND.
  bool allows(StreamFacts facts) =>
      (qualities.isEmpty || qualities.contains(facts.quality)) &&
      (languages.isEmpty || facts.languages.any(languages.contains)) &&
      (kinds.isEmpty || kinds.contains(facts.kind)) &&
      (versions.isEmpty || facts.versions.any(versions.contains));

  PickerSelection copyWith({
    Set<PickerQuality>? qualities,
    Set<String>? languages,
    Set<PickerKind>? kinds,
    Set<PickerVersion>? versions,
  }) => PickerSelection(
    qualities: qualities ?? this.qualities,
    languages: languages ?? this.languages,
    kinds: kinds ?? this.kinds,
    versions: versions ?? this.versions,
  );
}

/// The chip values present, each facet only when it has two values or more.
class PickerFacets {
  const PickerFacets({
    this.qualities = const [],
    this.languages = const [],
    this.kinds = const [],
    this.versions = const [],
  });

  final List<PickerQuality> qualities;
  final List<String> languages;
  final List<PickerKind> kinds;
  final List<PickerVersion> versions;

  bool get isEmpty => qualities.isEmpty && languages.isEmpty && kinds.isEmpty && versions.isEmpty;
}

/// What a group draws: its rows, how many pass the filters, and whether "Show all" / the search field show.
class PickerVisible<Item> {
  const PickerVisible({
    required this.rows,
    required this.matching,
    required this.filteredOut,
    required this.canExpand,
    required this.searchable,
  });

  final List<Item> rows;

  /// Streams passing the filters (the "Show all N").
  final int matching;

  /// The group has streams, but none pass the filters.
  final bool filteredOut;

  /// "Show all N" (collapsed) or "Show fewer" (expanded) is offered.
  final bool canExpand;
  final bool searchable;
}

abstract final class StreamPicker {
  /// Streams a collapsed group shows.
  static const previewCount = 3;

  /// A group with more streams than this gets a search field.
  static const searchThreshold = 30;

  // MARK: Facts

  /// 4K (2160p, 4K, UHD), 1080p, 720p, or Other (everything else, unknown included).
  static PickerQuality quality(String? label) {
    if (label != null && label.toLowerCase().contains('uhd')) return PickerQuality.uhd;
    final height = StreamRanker.qualityHeight(label) ?? 0;
    if (height >= 2160) return PickerQuality.uhd;
    if (height >= 1080) return PickerQuality.fullHd;
    if (height >= 720) return PickerQuality.hd;
    return PickerQuality.other;
  }

  static const _debridTags = ['rd', 'ad', 'pm', 'dl', 'tb', 'ed', 'oc', 'pkp'];

  /// Whether an add-on's text says the link comes through a debrid service ("[RD+]", "TB ⚡", "Debrid").
  static bool isDebrid(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('debrid') || lower.contains('torbox') || lower.contains('⚡')) return true;
    return _debridTags.any(
      (tag) =>
          lower.contains('[$tag+]') || lower.contains('[$tag]') || lower.contains('$tag+ ') || lower.endsWith('$tag+'),
    );
  }

  /// Sub, Dub, both or neither, from the stream's kind and text (`SubDubChoice`).
  static Set<PickerVersion> versions(MediaStream stream) {
    if (SubDubChoice.isMultiAudio(stream)) return {PickerVersion.sub, PickerVersion.dub};
    return switch (SubDubChoice.effectiveKind(stream)) {
      StreamKind.sub => {PickerVersion.sub},
      StreamKind.dub => {PickerVersion.dub},
      StreamKind.raw || StreamKind.unknown => {},
    };
  }

  /// A web or debrid stream's facts; `text` is everything the row shows.
  static StreamFacts facts(MediaStream stream, {List<String?> text = const [], required bool anime}) {
    final all = [stream.label, stream.quality, ...text].whereType<String>().join(' ');
    return StreamFacts(
      quality: quality(stream.quality),
      kind: isDebrid(all) ? PickerKind.debrid : PickerKind.web,
      languages: stream.audioLang == null ? const [] : [MediaLanguage.displayName(stream.audioLang)],
      versions: anime ? versions(stream) : const {},
      text: all,
    );
  }

  /// A torrent row's facts: TorBox-cached torrents are Debrid (`kind: debrid`), others P2P. The text fields are the
  /// torrent's add-on name, quality, name, detail line and file name (`StremioTorrent`).
  static StreamFacts torrentFacts({
    required PickerKind kind,
    required bool anime,
    String? addonName,
    String? quality,
    String? name,
    String? detail,
    String? filename,
  }) {
    final text = [addonName, quality, name, detail, filename].whereType<String>().join(' ');
    return StreamFacts(
      quality: StreamPicker.quality(quality),
      kind: kind,
      versions: anime ? versions(MediaStream(url: '', label: text, kind: StreamKind.sub)) : const {},
      text: text,
    );
  }

  // MARK: Lists

  /// The chip values among `facts`: qualities and kinds in their fixed order, languages by how many streams name
  /// them (then by name), Sub before Dub.
  static PickerFacets facets(List<StreamFacts> facts) {
    final qualities = PickerQuality.values.where((q) => facts.any((f) => f.quality == q)).toList();
    final kinds = PickerKind.values.where((k) => facts.any((f) => f.kind == k)).toList();
    final versions = PickerVersion.values.where((v) => facts.any((f) => f.versions.contains(v))).toList();
    final counts = <String, int>{};
    for (final fact in facts) {
      for (final language in fact.languages.toSet()) {
        counts[language] = (counts[language] ?? 0) + 1;
      }
    }
    final languages = counts.entries.toList()
      ..sort((a, b) => a.value != b.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return PickerFacets(
      qualities: qualities.length > 1 ? qualities : const [],
      languages: languages.length > 1 ? [for (final e in languages) e.key] : const [],
      kinds: kinds.length > 1 ? kinds : const [],
      versions: versions.length > 1 ? versions : const [],
    );
  }

  /// The provider a stream label names: "Source · Server" → "Source", an add-on's name as is.
  static String provider(String? label) {
    final trimmed = label == null ? '' : trimSpaces(label);
    if (trimmed.isEmpty) return 'Streams';
    return trimmed.split(' · ').first;
  }

  /// Items grouped by `key`, groups in the order their first item comes, items keeping their order.
  static List<({String name, List<Item> items})> groups<Item>(List<Item> items, String Function(Item) key) {
    final names = <String>[];
    final members = <String, List<Item>>{};
    for (final item in items) {
      final name = key(item);
      members.putIfAbsent(name, () {
        names.add(name);
        return <Item>[];
      }).add(item);
    }
    return [for (final n in names) (name: n, items: members[n]!)];
  }

  /// The first of Play's order that the chips allow: the "Best match" row.
  static Item? bestMatch<Item>(
    List<Item> playOrder,
    StreamFacts Function(Item) facts,
    PickerSelection selection,
  ) {
    for (final item in playOrder) {
      if (selection.allows(facts(item))) return item;
    }
    return null;
  }

  /// The rows of a group (streams in Play's order): the best `previewCount` when collapsed, every one when
  /// expanded, narrowed by `query` (every word must appear) when the group is searchable and expanded.
  static PickerVisible<Item> visible<Item>(
    List<Item> items, {
    required StreamFacts Function(Item) facts,
    required PickerSelection selection,
    required bool expanded,
    String query = '',
  }) {
    final searchable = items.length > searchThreshold;
    final allowed = selection.isEmpty ? items : items.where((i) => selection.allows(facts(i))).toList();
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final searched = searchable && expanded && words.isNotEmpty
        ? allowed.where((item) {
            final text = facts(item).text;
            return words.every(text.contains);
          }).toList()
        : allowed;
    return PickerVisible(
      rows: expanded ? searched : searched.take(previewCount).toList(),
      matching: allowed.length,
      filteredOut: items.isNotEmpty && allowed.isEmpty,
      canExpand: allowed.length > previewCount,
      searchable: searchable,
    );
  }
}
