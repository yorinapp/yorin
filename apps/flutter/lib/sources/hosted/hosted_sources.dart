/// Kotatsu parser files, Shosetsu repositories and IReader extensions (docs/sources-everywhere.md, step 4): the Dart
/// side of the `hosted.*` calls of the Android extension host (`HostedSources` in `yorin_extensions`). Once installed
/// they are extensions of the host like Mihon's: Kotatsu parsers are manga sources, Shosetsu and IReader sources are
/// novel sources (`novel: true`), so Browse, Novels, Manage Sources and the readers need nothing new. This file is what
/// the Add sheet, the repository lists and the install queue use to read a repository and install from it.
///
/// Android's host and iOS's embedded JVM (the shared Kotlin host, `LocalExtensionJVM`) answer the same `hosted.*`
/// calls; a host that does not answers `unsupported` and the Add sheet says so in words ([HostedFormats.notOnIphone]).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../data/settings/setting_keys.dart';
import '../../features/browse/browse_prefs.dart' show stringsSettingProvider;
import '../mihon/mihon_models.dart';
import '../mihon/mihon_sources.dart';

/// The formats this host runs (`format-links.json` ids).
abstract final class HostedFormats {
  static const kotatsu = 'kotatsu';
  static const shosetsu = 'shosetsu';
  static const ireader = 'ireader';
  static const all = {kotatsu, shosetsu, ireader};

  /// Whether this build runs them: Android's host and iOS's embedded shared Kotlin host both answer `hosted.*`.
  static bool get supportedHere => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  /// What a device whose host has no `hosted.*` calls says in words.
  static String notOnIphone(String name) => "$name don't run on this device.";
}

/// What installing one entry needs: its format and where it comes from.
class HostedOffer {
  const HostedOffer({required this.format, this.url, this.jarUrl, this.repoUrl, this.id});

  final String format;

  /// A Kotatsu parsers file's address, an IReader extension's APK address.
  final String? url;

  /// An IReader extension's JAR address (the JVM host on iOS lists it beside the APK's); preferred on iOS.
  final String? jarUrl;

  /// A Shosetsu extension's repository and its id in it.
  final String? repoUrl;
  final String? id;

  Map<String, Object?> get _ireaderSource =>
      defaultTargetPlatform == TargetPlatform.iOS && jarUrl != null ? {'jarUrl': jarUrl} : {'apkUrl': url ?? jarUrl};

  Map<String, Object?> get arguments => {
        'format': format,
        if (format == HostedFormats.shosetsu) ...{'repoUrl': repoUrl, 'id': id} else if (format == HostedFormats.ireader) ..._ireaderSource else 'url': url,
      };
}

/// One extension a Shosetsu or IReader repository offers.
class HostedRepoEntry {
  const HostedRepoEntry({
    required this.id,
    required this.pkg,
    required this.name,
    required this.lang,
    required this.version,
    required this.installed,
    this.installedVersion,
    this.iconUrl,
    this.apkUrl,
    this.jarUrl,
  });

  factory HostedRepoEntry.fromJson(Map<String, Object?> json) => HostedRepoEntry(
        id: '${json['id']}',
        pkg: (json['pkg'] as String?) ?? '${json['id']}',
        name: (json['name'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? 'all',
        version: (json['version'] as String?) ?? '',
        installed: json['installed'] == true,
        installedVersion: json['installedVersion'] as String?,
        iconUrl: json['iconUrl'] as String?,
        apkUrl: json['apkUrl'] as String?,
        jarUrl: json['jarUrl'] as String?,
      );

  final String id;

  /// The host's package name of it once installed (`shosetsu:<id>`, an IReader APK's own package).
  final String pkg;
  final String name;
  final String lang;
  final String version;
  final bool installed;
  final String? installedVersion;
  final String? iconUrl;
  final String? apkUrl;
  final String? jarUrl;

  bool get hasUpdate => installed && installedVersion != null && version.isNotEmpty && installedVersion != version;
}

class HostedRepoListing {
  const HostedRepoListing({required this.name, required this.entries});

  factory HostedRepoListing.fromJson(Map<String, Object?> json) => HostedRepoListing(
        name: (json['name'] as String?) ?? '',
        entries: mihonObjects(json['entries']).map(HostedRepoEntry.fromJson).toList(),
      );

  final String name;
  final List<HostedRepoEntry> entries;
}

/// A repository the user added: `<format>|<address>` in [SettingKeys.hostedSourceRepositories].
class HostedRepoRef {
  const HostedRepoRef(this.format, this.url);

  /// The setting's line, or null for one that is not ours.
  static HostedRepoRef? parse(String line) {
    final bar = line.indexOf('|');
    if (bar <= 0) return null;
    final format = line.substring(0, bar);
    return HostedFormats.all.contains(format) ? HostedRepoRef(format, line.substring(bar + 1)) : null;
  }

  final String format;
  final String url;

  String get line => '$format|$url';
}

class HostedSources {
  HostedSources(this.host, {required this.onChanged});

  final ExtensionHost host;
  final void Function() onChanged;

  /// The extensions of the repository at [url] (`shosetsu` or `ireader`), as the host reads them.
  Future<HostedRepoListing> repository(String format, String url) async =>
      HostedRepoListing.fromJson(mihonObject(await host.result('hosted.repo', {'format': format, 'url': url})));

  /// Installs [offer]; the extension is loaded when this answers.
  Future<MihonInstalledExtension> install(HostedOffer offer) async {
    final extension = MihonInstalledExtension.fromJson(mihonObject(await host.result('hosted.install', offer.arguments)));
    onChanged();
    return extension;
  }
}

final hostedSourcesProvider = Provider<HostedSources>(
  (ref) => HostedSources(ref.watch(extensionHostProvider), onChanged: () => ref.invalidate(mihonSourceInfosProvider)),
);

/// The repositories the user added, in order; empty where the host has no `hosted.*` calls.
final hostedRepoRefsProvider = Provider<List<HostedRepoRef>>((ref) {
  if (!HostedFormats.supportedHere) return const [];
  return [
    for (final line in ref.watch(stringsSettingProvider(SettingKeys.hostedSourceRepositories)))
      ?HostedRepoRef.parse(line),
  ];
});

/// A repository and what it listed (or why it could not be read).
class HostedRepoLoad {
  const HostedRepoLoad(this.repo, {this.listing, this.error});

  final HostedRepoRef repo;
  final HostedRepoListing? listing;
  final Object? error;
}

/// Every added repository read again with [Ref.invalidate]. Needs the extensions to be on.
final hostedRepositoriesProvider = FutureProvider<List<HostedRepoLoad>>((ref) async {
  if (!ref.watch(mihonEnabledProvider)) return const [];
  final sources = ref.watch(hostedSourcesProvider);
  // Installing or removing changes which entries are marked installed.
  ref.watch(mihonSourceInfosProvider);
  return Future.wait([
    for (final repo in ref.watch(hostedRepoRefsProvider))
      sources.repository(repo.format, repo.url).then<HostedRepoLoad>(
            (listing) => HostedRepoLoad(repo, listing: listing),
            onError: (Object error) => HostedRepoLoad(repo, error: error),
          ),
  ]);
});
