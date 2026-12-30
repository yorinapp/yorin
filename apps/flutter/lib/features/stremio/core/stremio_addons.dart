/// Installed add-ons as the rules see them, which add-ons answer a request, and the placeholder for secret URLs
/// (port of `MediaCore/Stremio/StremioAddons.swift`).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'stremio_defaults.dart';
import 'stremio_manifest.dart';

/// An installed add-on. [manifestUrl] is the real manifest URL (a `stremio-secret://` placeholder when the secret
/// is missing; [needsSetup] is set then). Lower [position] = asked first.
class StremioAddonRef {
  StremioAddonRef({
    required this.manifestUrl,
    required this.manifest,
    this.enabled = true,
    bool? needsSetup,
    required this.position,
    this.paused = false,
    this.engine = false,
  }) : needsSetup = needsSetup ?? StremioSecrets.isPlaceholder(manifestUrl);

  final String manifestUrl;
  final StremioManifest manifest;
  final bool enabled;
  final bool needsSetup;
  final int position;

  /// A managed add-on whose host isn't answering (the CloudStream add-on is away): it stays listed, and nothing asks it.
  final bool paused;

  /// Served by the Yorin engine (the phone's CloudStream add-on): native `managed`, whose stream lane waits
  /// [StremioClient.engineStreamTimeout] since all-in-one extensions check dozens of sites.
  final bool engine;

  String get name => manifest.name;

  /// Enabled, not waiting to be set up again and not paused.
  bool get isUsable => enabled && !needsSetup && !paused;

  /// One of the bundled defaults (Cinemeta, OpenSubtitles v3).
  bool get isBuiltIn => StremioDefaults.isDefault(manifestUrl);

  StremioAddonRef copyWith({bool? enabled, int? position}) => StremioAddonRef(
    manifestUrl: manifestUrl,
    manifest: manifest,
    enabled: enabled ?? this.enabled,
    needsSetup: needsSetup,
    position: position ?? this.position,
    paused: paused,
    engine: engine,
  );

  @override
  bool operator ==(Object other) =>
      other is StremioAddonRef &&
      other.manifestUrl == manifestUrl &&
      other.manifest.raw == manifest.raw &&
      other.enabled == enabled &&
      other.needsSetup == needsSetup &&
      other.paused == paused &&
      other.engine == engine &&
      other.position == position;

  @override
  int get hashCode => Object.hash(manifestUrl, manifest.raw, enabled, needsSetup, position, paused);
}

/// Which add-ons answer a request.
abstract final class StremioSelection {
  /// Enabled add-ons that do not need setting up, list [resource], cover [type] and, when id prefixes are given, an
  /// id starting with one. In position order.
  static List<StremioAddonRef> answering(
    List<StremioAddonRef> addons, {
    required String resource,
    required String type,
    String? id,
  }) => ordered([
    for (final a in addons)
      if (a.isUsable && a.manifest.answers(resource: resource, type: type, id: id)) a,
  ]);

  /// The add-on whose meta the show page uses first; callers fall back to the next of [answering] on failure.
  static StremioAddonRef? metaAddon(List<StremioAddonRef> addons, {required String type, required String id}) {
    final list = answering(addons, resource: 'meta', type: type, id: id);
    return list.isEmpty ? null : list.first;
  }

  /// Catalogs that can be Discover rows: no required extra.
  static List<StremioCatalog> discoverCatalogs(StremioAddonRef addon) => [
    for (final c in addon.manifest.catalogs)
      if (c.isDiscoverable) c,
  ];

  /// Every usable add-on's catalogs that take a search query, in position order.
  static List<({StremioAddonRef addon, StremioCatalog catalog})> searchCatalogs(List<StremioAddonRef> addons) => [
    for (final addon in ordered([
      for (final a in addons)
        if (a.isUsable && a.manifest.serves('catalog')) a,
    ]))
      for (final catalog in addon.manifest.catalogs)
        if (catalog.supportsSearch) (addon: addon, catalog: catalog),
  ];

  /// Stable sort by position.
  static List<StremioAddonRef> ordered(List<StremioAddonRef> addons) {
    final indexed = addons.indexed.toList()
      ..sort((a, b) {
        final byPosition = a.$2.position.compareTo(b.$2.position);
        return byPosition != 0 ? byPosition : a.$1.compareTo(b.$1);
      });
    return [for (final (_, addon) in indexed) addon];
  }
}

/// Configured add-on URLs often carry keys or account tokens. Those URLs live in the secure store; the database and
/// backups get a placeholder `stremio-secret://<host>/<hash>`.
abstract final class StremioSecrets {
  static const scheme = 'stremio-secret://';

  /// Whether [manifestUrl] carries configuration: a query string, a path segment that looks like a token (24+
  /// URL-safe characters), or any path at all on an add-on that declares itself configurable.
  static bool isSecret({required String manifestUrl, required bool configurable}) {
    final marker = manifestUrl.indexOf('://');
    final withoutScheme = marker >= 0 ? manifestUrl.substring(marker + 3) : manifestUrl;
    if (withoutScheme.contains('?')) return true;
    final slash = withoutScheme.indexOf('/');
    var path = slash >= 0 ? withoutScheme.substring(slash + 1) : '';
    if (path.endsWith('manifest.json')) path = path.substring(0, path.length - 'manifest.json'.length);
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.any(_looksLikeToken)) return true;
    return segments.isNotEmpty && configurable;
  }

  static final _tokenChars = RegExp(r'^[A-Za-z0-9_\-%=.]+$');

  static bool _looksLikeToken(String segment) => segment.length >= 24 && _tokenChars.hasMatch(segment);

  /// `stremio-secret://<host>/<first 8 bytes of sha256(url) as hex>`, stored in place of the manifest url.
  static String placeholderKey(String manifestUrl) {
    final digest = sha256.convert(utf8.encode(manifestUrl)).bytes;
    final hex = digest.take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '$scheme${host(manifestUrl)}/$hex';
  }

  static bool isPlaceholder(String url) => url.startsWith(scheme);

  /// The host a placeholder or URL points at, for display.
  static String host(String url) {
    var rest = url;
    final marker = rest.indexOf('://');
    if (marker >= 0) rest = rest.substring(marker + 3);
    final cut = rest.indexOf(RegExp('[/?]'));
    if (cut >= 0) rest = rest.substring(0, cut);
    return rest;
  }
}
