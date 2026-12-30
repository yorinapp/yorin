/// An add-on's `manifest.json` (port of `MediaCore/Stremio/StremioManifest.swift`).
library;

import 'dart:convert';

import 'stremio_json.dart';

/// A resource an add-on serves (`catalog`, `meta`, `stream`, `subtitles`, ...). The object form narrows `types` and
/// `idPrefixes` for this resource only; null means "the manifest's".
class StremioResource {
  const StremioResource({required this.name, this.types, this.idPrefixes});
  final String name;
  final List<String>? types;
  final List<String>? idPrefixes;
}

/// One `extra` a catalog takes: `search`, `genre`, `skip`, ...
class StremioExtra {
  const StremioExtra({required this.name, this.isRequired = false, this.options = const []});
  final String name;
  final bool isRequired;
  final List<String> options;

  StremioExtra copyWith({bool? isRequired, List<String>? options}) =>
      StremioExtra(name: name, isRequired: isRequired ?? this.isRequired, options: options ?? this.options);
}

/// A name and value sent with a catalog or subtitles request (`search`, `genre`, `skip`, `videoHash`, ...).
typedef StremioExtraValue = ({String name, String value});

/// A catalog in a manifest. The older `extraSupported` / `extraRequired` / `genres` fields are folded into `extra`.
class StremioCatalog {
  const StremioCatalog({required this.type, required this.id, required this.name, this.extra = const []});
  final String type;
  final String id;
  final String name;
  final List<StremioExtra> extra;

  /// `type/id`: stable across refreshes; the Discover row key and the "Show on Discover" key.
  String get key => '$type/$id';

  bool supports(String extraName) => extra.any((e) => e.name == extraName);

  /// Extras that must be given, other than those named in [except].
  List<StremioExtra> required({Set<String> except = const {}}) => [
    for (final e in extra)
      if (e.isRequired && !except.contains(e.name)) e,
  ];

  /// No required extra: can be a plain Discover row.
  bool get isDiscoverable => required().isEmpty;

  /// Has a `search` extra and nothing else required.
  bool get supportsSearch => supports('search') && required(except: {'search'}).isEmpty;

  List<String> get genreOptions {
    for (final e in extra) {
      if (e.name == 'genre') return e.options;
    }
    return const [];
  }

  /// Whether the genre extra must be given (no "Any" capsule then).
  bool get genreRequired {
    for (final e in extra) {
      if (e.name == 'genre') return e.isRequired;
    }
    return false;
  }

  /// Pages with `skip=<count so far>`.
  bool get pagesWithSkip => supports('skip');
}

/// The parts of `manifest.json` the app uses. [raw] keeps the original JSON text for storage and backups.
class StremioManifest {
  const StremioManifest({
    required this.id,
    required this.name,
    required this.version,
    this.description,
    this.logo,
    this.background,
    this.types = const [],
    this.idPrefixes,
    this.resources = const [],
    this.catalogs = const [],
    this.configurable = false,
    this.configurationRequired = false,
    this.raw = '',
  });

  final String id;
  final String name;
  final String version;
  final String? description;
  final String? logo;
  final String? background;
  final List<String> types;

  /// Null when the manifest gives none (any id).
  final List<String>? idPrefixes;
  final List<StremioResource> resources;
  final List<StremioCatalog> catalogs;
  final bool configurable;
  final bool configurationRequired;
  final String raw;

  List<String> get resourceNames => [for (final r in resources) r.name];

  bool serves(String resource) => resources.any((r) => r.name == resource);

  StremioResource? _entry(String resource) {
    for (final r in resources) {
      if (r.name == resource) return r;
    }
    return null;
  }

  /// The types this resource covers: its own list, else the manifest's. Empty means any. Null when not served.
  List<String>? typesFor(String resource) {
    final entry = _entry(resource);
    return entry == null ? null : (entry.types ?? types);
  }

  /// The id prefixes this resource covers: its own list, else the manifest's. Null means any id.
  List<String>? idPrefixesFor(String resource) {
    final entry = _entry(resource);
    return entry == null ? null : (entry.idPrefixes ?? idPrefixes);
  }

  /// Whether this add-on answers [resource] for an item of [type] with [id]: **any** resources entry with that name
  /// matches, by its own types (else the manifest's; empty = any) and, when id prefixes are given (its own, else the
  /// manifest's), [id] starting with one of them. One add-on may list `stream` twice (movies by IMDb id, anime by
  /// Kitsu id). A null [id] (catalog requests) is not matched by prefix (`docs/streaming-reliability.md`).
  bool answers({required String resource, required String type, String? id}) {
    for (final entry in resources) {
      if (entry.name != resource) continue;
      final covered = entry.types ?? types;
      final prefixes = entry.idPrefixes ?? idPrefixes;
      // A Yorin server's extension add-on (`cs3:<name>:`, `aniyomi:<pkg>:`) answers its own ids whatever the type:
      // the extension decides movie or series only when a title loads, so a title listed as a movie can come back as
      // a series (and the reverse) with types its manifest doesn't name. iOS `StremioManifest.answers`.
      if (id != null && prefixes != null && prefixes.any((p) => isServerPrefix(p) && id.startsWith(p))) return true;
      if (covered.isNotEmpty && !covered.contains(type)) continue;
      if (id == null || prefixes == null || prefixes.isEmpty || prefixes.any(id.startsWith)) return true;
    }
    return false;
  }

  /// An id prefix a Yorin server gives one extension's add-on (`cs3:<name>:`, `aniyomi:<pkg>:`).
  static bool isServerPrefix(String prefix) =>
      (prefix.startsWith('cs3:') || prefix.startsWith('aniyomi:')) && ':'.allMatches(prefix).length >= 2;

  /// The manifest in [data], or null when it is not one (not JSON, or without `id`, `name` or any resource).
  static StremioManifest? parse(List<int> data) {
    final root = StremioJson.object(data);
    if (root == null) return null;
    final id = StremioJson.text(root, 'id');
    final name = StremioJson.text(root, 'name');
    if (id == null || name == null) return null;
    final rawResources = root['resources'];
    final resources = <StremioResource>[
      if (rawResources is List)
        for (final element in rawResources)
          ?_resource(element),
    ];
    if (resources.isEmpty) return null;
    final hintsRaw = root['behaviorHints'];
    final hints = hintsRaw is Map ? hintsRaw.cast<String, Object?>() : const <String, Object?>{};
    return StremioManifest(
      id: id,
      name: name,
      version: StremioJson.text(root, 'version') ?? '0.0.0',
      description: StremioJson.text(root, 'description'),
      logo: StremioJson.text(root, 'logo'),
      background: StremioJson.text(root, 'background'),
      types: StremioJson.strings(root, 'types') ?? const [],
      idPrefixes: StremioJson.strings(root, 'idPrefixes'),
      resources: resources,
      catalogs: [
        for (final c in StremioJson.objects(root, 'catalogs'))
          ?_catalog(c),
      ],
      configurable: StremioJson.boolean(hints, 'configurable') ?? false,
      configurationRequired: StremioJson.boolean(hints, 'configurationRequired') ?? false,
      raw: utf8.decode(data, allowMalformed: true),
    );
  }

  static StremioManifest? parseText(String text) => parse(utf8.encode(text));

  static StremioResource? _resource(Object? element) {
    if (element is String) return element.trim().isEmpty ? null : StremioResource(name: element);
    if (element is Map) {
      final obj = element.cast<String, Object?>();
      final name = StremioJson.text(obj, 'name');
      if (name == null) return null;
      return StremioResource(
        name: name,
        types: StremioJson.strings(obj, 'types'),
        idPrefixes: StremioJson.strings(obj, 'idPrefixes'),
      );
    }
    return null;
  }

  static StremioCatalog? _catalog(Map<String, Object?> obj) {
    final type = StremioJson.text(obj, 'type');
    final id = StremioJson.text(obj, 'id');
    if (type == null || id == null) return null;
    final declared = <StremioExtra>[
      for (final e in StremioJson.objects(obj, 'extra'))
        if (StremioJson.text(e, 'name') case final name?)
          StremioExtra(
            name: name,
            isRequired: StremioJson.boolean(e, 'isRequired') ?? false,
            options: StremioJson.strings(e, 'options') ?? const [],
          ),
    ];
    // The older form: extraSupported / extraRequired name lists, and genres beside them.
    final required = (StremioJson.strings(obj, 'extraRequired') ?? const []).toSet();
    final legacy = [
      for (final name in StremioJson.strings(obj, 'extraSupported') ?? const <String>[])
        if (!declared.any((d) => d.name == name)) StremioExtra(name: name, isRequired: required.contains(name)),
    ];
    final genres = StremioJson.strings(obj, 'genres') ?? const [];
    final extras = [
      for (var extra in [...declared, ...legacy])
        () {
          if (required.contains(extra.name)) extra = extra.copyWith(isRequired: true);
          if (extra.name == 'genre' && extra.options.isEmpty && genres.isNotEmpty) {
            extra = extra.copyWith(options: genres);
          }
          return extra;
        }(),
    ];
    return StremioCatalog(type: type, id: id, name: StremioJson.text(obj, 'name') ?? id, extra: extras);
  }
}
